defmodule SkillPath.Catalog.Tree do
  @moduledoc """
  An in-memory view of the skill tree for pure, fast traversal.

  Gap analysis walks parents and siblings many times per request; building
  this struct once from the catalog avoids a query per step. Traversals stop
  on a repeated id, so a malformed parent loop cannot hang them.
  """
  alias SkillPath.Catalog.Skill

  defstruct skills: %{}, children: %{}

  @type t :: %__MODULE__{
          skills: %{pos_integer() => Skill.t()},
          children: %{(pos_integer() | nil) => [pos_integer()]}
        }

  @doc "Builds a tree from a list of skills."
  @spec new([Skill.t()]) :: t()
  def new(skills) do
    %__MODULE__{
      skills: Map.new(skills, &{&1.id, &1}),
      children: skills |> Enum.group_by(& &1.parent_id, & &1.id) |> Map.new(fn {k, ids} -> {k, Enum.sort(ids)} end)
    }
  end

  @doc "Fetches a skill by id."
  @spec fetch(t(), pos_integer()) :: {:ok, Skill.t()} | :error
  def fetch(%__MODULE__{skills: skills}, id), do: Map.fetch(skills, id)

  @doc "Parent, grandparent and so on, nearest first."
  @spec ancestors(t(), pos_integer()) :: [Skill.t()]
  def ancestors(tree, id), do: walk_up(tree, id, MapSet.new([id]), [])

  defp walk_up(tree, id, seen, acc) do
    with {:ok, %Skill{parent_id: parent_id}} when not is_nil(parent_id) <- fetch(tree, id),
         false <- MapSet.member?(seen, parent_id),
         {:ok, parent} <- fetch(tree, parent_id) do
      walk_up(tree, parent_id, MapSet.put(seen, parent_id), [parent | acc])
    else
      _ -> Enum.reverse(acc)
    end
  end

  @doc "Direct children of a skill, or the roots when given `nil`."
  @spec children(t(), pos_integer() | nil) :: [Skill.t()]
  def children(%__MODULE__{children: children} = tree, id) do
    children |> Map.get(id, []) |> Enum.map(&tree.skills[&1])
  end

  @doc "Skills that share the same parent, excluding the skill itself. Roots have no siblings."
  @spec siblings(t(), pos_integer()) :: [Skill.t()]
  def siblings(tree, id) do
    case fetch(tree, id) do
      {:ok, %Skill{parent_id: nil}} -> []
      {:ok, %Skill{parent_id: parent_id}} -> tree |> children(parent_id) |> Enum.reject(&(&1.id == id))
      :error -> []
    end
  end

  @doc "All skills below a skill, at any depth."
  @spec descendants(t(), pos_integer()) :: [Skill.t()]
  def descendants(tree, id), do: walk_down(tree, [id], MapSet.new([id]), [])

  defp walk_down(_tree, [], _seen, acc), do: Enum.reverse(acc)

  defp walk_down(tree, [id | rest], seen, acc) do
    kids = tree |> children(id) |> Enum.reject(&MapSet.member?(seen, &1.id))
    seen = Enum.reduce(kids, seen, &MapSet.put(&2, &1.id))
    walk_down(tree, Enum.map(kids, & &1.id) ++ rest, seen, Enum.reverse(kids, acc))
  end

  @doc "Distance from the root: 0 for a root skill."
  @spec depth(t(), pos_integer()) :: non_neg_integer()
  def depth(tree, id), do: tree |> ancestors(id) |> length()
end
