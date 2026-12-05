defmodule SkillPath.Catalog do
  @moduledoc """
  The skill catalog: the starter kit's skill graph plus custom skills.

  Reading is cheap and pure once a `SkillPath.Catalog.Tree` is built with
  `tree/0`. Writing is limited to seeding the graph and adding custom skills.
  """
  import Ecto.Query

  alias SkillPath.Catalog.Graph
  alias SkillPath.Catalog.Skill
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.PathStep
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.Profile
  alias SkillPath.Repo

  require Logger

  @doc "All skills, ordered by name."
  @spec list_skills() :: [Skill.t()]
  def list_skills, do: Repo.all(from s in Skill, order_by: [asc: fragment("lower(?)", s.name)])

  @doc "Fetches a skill by id, raising if it does not exist."
  @spec get_skill!(pos_integer()) :: Skill.t()
  def get_skill!(id), do: Repo.get!(Skill, id)

  @doc "Builds the in-memory tree used by gap analysis and path building."
  @spec tree() :: Tree.t()
  def tree, do: Tree.new(Repo.all(Skill))

  @doc """
  Finds the skill whose name or alias equals `text`, ignoring case and
  surrounding whitespace. Used to map CSV rows and extracted names to skills.
  """
  @spec match_name([Skill.t()], String.t()) :: Skill.t() | nil
  def match_name(skills, text) when is_binary(text) do
    wanted = text |> String.trim() |> String.downcase()
    Enum.find(skills, fn skill -> wanted in names_of(skill) end)
  end

  @typedoc "Lower-cased names and aliases to skills, for O(1) lookups."
  @type name_index :: %{String.t() => Skill.t()}

  @doc """
  An index of every name and alias, built once (O(S·a) for S skills with a
  aliases) so each lookup is a map access instead of a scan of the catalog.
  Use it when matching many names, for example a CV or a model's answer.
  When two skills share a name, the first in the list wins, as with
  `match_name/2`.
  """
  @spec name_index([Skill.t()]) :: name_index()
  def name_index(skills) do
    skills
    |> Enum.reverse()
    |> Enum.flat_map(fn skill -> Enum.map(names_of(skill), &{&1, skill}) end)
    |> Map.new()
  end

  @doc "The skill a name or alias refers to, from `name_index/1`; nil when unknown or not text."
  @spec lookup(name_index(), term()) :: Skill.t() | nil
  def lookup(index, text) when is_binary(text), do: Map.get(index, text |> String.trim() |> String.downcase())
  def lookup(_index, _text), do: nil

  @doc """
  Skills whose name or an alias contains `query`, ignoring case.

  Exact matches come first, then prefix matches, then the rest by name.
  """
  @spec search([Skill.t()], String.t(), pos_integer()) :: [Skill.t()]
  def search(skills, query, limit \\ 10) do
    case query |> String.trim() |> String.downcase() do
      "" ->
        []

      wanted ->
        skills
        |> Enum.flat_map(fn skill -> rank(skill, wanted) end)
        |> Enum.sort()
        |> Enum.take(limit)
        |> Enum.map(fn {_rank, _name, skill} -> skill end)
    end
  end

  defp rank(skill, wanted) do
    names = names_of(skill)

    cond do
      wanted in names -> [{0, String.downcase(skill.name), skill}]
      Enum.any?(names, &String.starts_with?(&1, wanted)) -> [{1, String.downcase(skill.name), skill}]
      Enum.any?(names, &String.contains?(&1, wanted)) -> [{2, String.downcase(skill.name), skill}]
      true -> []
    end
  end

  defp names_of(%Skill{name: name, aliases: aliases}), do: Enum.map([name | aliases], &String.downcase/1)

  @doc "Adds a custom skill, for example one the graph lacks."
  @spec create_custom_skill(map()) :: {:ok, Skill.t()} | {:error, Ecto.Changeset.t()}
  def create_custom_skill(attrs) do
    %Skill{}
    |> Skill.custom_changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Writes the graph and the built-in custom skills to the database.

  Idempotent: rerunning updates names, parents, aliases and flags in place
  and leaves user-added custom skills alone. Parents are written before
  children, so the foreign key holds at every step.

  When the graph file changes, a graph skill the file no longer has is
  removed if nothing uses it (no profile, goal, path step or gap override)
  and kept otherwise. A file row whose id belongs to a user-added skill, or
  whose name another kept skill already has, is skipped. Each such case is
  logged as a warning; the seed never fails on file content.

  Returns how many skills were written; 0 when the catalog was current.
  """
  @spec seed!() :: non_neg_integer()
  def seed! do
    now = DateTime.truncate(DateTime.utc_now(), :second)
    entries = Graph.entries()

    fn ->
      remove_stale(entries)
      existing = Repo.all(from s in Skill, select: {s.id, s.name, s.source})
      stored = Skill |> Repo.all() |> Map.new(&{&1.id, stored_fields(&1)})
      rows = entries |> writable(existing) |> Enum.reject(&(Map.get(stored, &1.id) == stored_fields(&1)))
      free_names(Enum.filter(rows, &(Map.has_key?(stored, &1.id) and stored[&1.id].name != &1.name)))

      rows
      |> Enum.map(&Map.merge(&1, %{inserted_at: now, updated_at: now}))
      |> parents_first(MapSet.new(existing, &elem(&1, 0)))
      |> Enum.chunk_every(200)
      |> Enum.reduce(0, fn chunk, count ->
        {inserted, _} =
          Repo.insert_all(Skill, chunk,
            on_conflict: {:replace, [:name, :parent_id, :source, :aliases, :foundational, :updated_at]},
            conflict_target: :id
          )

        count + inserted
      end)
    end
    # Immediate: the seed reads before it writes, and a deferred SQLite
    # transaction cannot wait for the write lock once it has read.
    |> Repo.transaction(mode: :immediate)
    |> then(fn {:ok, count} -> count end)
  end

  defp stored_fields(skill), do: Map.take(skill, [:name, :parent_id, :source, :aliases, :foundational])

  defp remove_stale(entries) do
    ids = Enum.map(entries, & &1.id)
    stale = Repo.all(from s in Skill, where: s.source == :graph and s.id not in ^ids, select: {s.id, s.name})

    if stale != [] do
      used = used_skill_ids()
      {keep, drop} = Enum.split_with(stale, fn {id, _name} -> MapSet.member?(used, id) end)
      Repo.delete_all(from s in Skill, where: s.id in ^Enum.map(drop, &elem(&1, 0)))
      Enum.each(drop, fn {_id, name} -> Logger.warning("skills.json: #{name} is no longer in the file; removed") end)

      Enum.each(keep, fn {_id, name} ->
        Logger.warning("skills.json: #{name} is no longer in the file but a profile uses it; kept")
      end)
    end
  end

  # Every skill id a profile, goal, path step or gap override refers to.
  defp used_skill_ids do
    [
      Repo.all(from ps in "profile_skills", select: ps.skill_id),
      from(g in Goal, select: g.targets) |> Repo.all() |> List.flatten() |> Enum.map(& &1.skill_id),
      from(s in PathStep, select: s.skill_ids) |> Repo.all() |> List.flatten(),
      from(p in Profile, select: p.excluded_skill_ids) |> Repo.all() |> List.flatten()
    ]
    |> List.flatten()
    |> MapSet.new()
  end

  # Drops rows that would overwrite a user-added skill or take the name of a
  # skill this seed does not rewrite.
  defp writable(entries, existing) do
    source_by_id = Map.new(existing, fn {id, _name, source} -> {id, source} end)

    {entries, own} =
      Enum.split_with(entries, &(&1.source == :custom or Map.get(source_by_id, &1.id) != :custom))

    Enum.each(own, &Logger.warning("skills.json: #{&1.name} skipped; id #{&1.id} belongs to a skill added in the app"))

    entry_ids = MapSet.new(entries, & &1.id)

    taken =
      for {id, name, _source} <- existing,
          not MapSet.member?(entry_ids, id),
          into: MapSet.new(),
          do: String.downcase(name)

    {entries, clashes} = Enum.split_with(entries, &(not MapSet.member?(taken, String.downcase(&1.name))))
    Enum.each(clashes, &Logger.warning("skills.json: #{&1.name} skipped; another skill already has that name"))

    # A skipped row's children become roots rather than being dropped.
    known = MapSet.union(MapSet.new(entries, & &1.id), MapSet.new(existing, &elem(&1, 0)))
    Enum.map(entries, &if(&1.parent_id && not MapSet.member?(known, &1.parent_id), do: %{&1 | parent_id: nil}, else: &1))
  end

  # Two skills may swap names between files; renaming the rows this seed
  # rewrites to a unique placeholder first keeps the unique name index happy.
  defp free_names([]), do: :ok

  defp free_names(rows) do
    ids = Enum.map(rows, & &1.id)
    Repo.update_all(from(s in Skill, where: s.id in ^ids, update: [set: [name: fragment("'#' || ?", s.id)]]), [])
  end

  @doc false
  # Orders rows so every parent precedes its children: a depth-first walk
  # from the roots, O(n). Children go in front of the remaining rows, so
  # each step costs only the number of children (appending to the back
  # would copy the whole queue each time, O(n²) on a long chain). Rows
  # whose parent is missing are never reached, so they are dropped.
  # `stored` holds ids already in the database: a row whose parent is one of
  # them is a root here, since its parent needs no writing first.
  @spec parents_first([map()], MapSet.t()) :: [map()]
  def parents_first(rows, stored \\ MapSet.new()) do
    ids = MapSet.new(rows, & &1.id)
    by_parent = Enum.group_by(rows, & &1.parent_id)

    roots =
      Enum.filter(rows, fn %{parent_id: parent} ->
        is_nil(parent) or (MapSet.member?(stored, parent) and not MapSet.member?(ids, parent))
      end)

    collect(roots, by_parent, [])
  end

  defp collect([], _by_parent, acc), do: Enum.reverse(acc)

  defp collect([row | rest], by_parent, acc) do
    collect(Map.get(by_parent, row.id, []) ++ rest, by_parent, [row | acc])
  end
end
