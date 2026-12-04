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
  alias SkillPath.Repo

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
  """
  @spec seed!() :: non_neg_integer()
  def seed! do
    now = DateTime.truncate(DateTime.utc_now(), :second)

    rows =
      Enum.map(Graph.entries(), &Map.merge(&1, %{inserted_at: now, updated_at: now}))

    fn ->
      rows
      |> parents_first()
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
    |> Repo.transaction()
    |> then(fn {:ok, count} -> count end)
  end

  @doc false
  # Orders rows so every parent precedes its children: a depth-first walk
  # from the roots, O(n). Children go in front of the remaining rows, so
  # each step costs only the number of children (appending to the back
  # would copy the whole queue each time, O(n²) on a long chain). Rows
  # whose parent is missing are never reached, so they are dropped.
  @spec parents_first([map()]) :: [map()]
  def parents_first(rows) do
    by_parent = Enum.group_by(rows, & &1.parent_id)
    collect(Map.get(by_parent, nil, []), by_parent, [])
  end

  defp collect([], _by_parent, acc), do: Enum.reverse(acc)

  defp collect([row | rest], by_parent, acc) do
    collect(Map.get(by_parent, row.id, []) ++ rest, by_parent, [row | acc])
  end
end
