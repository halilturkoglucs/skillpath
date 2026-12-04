defmodule SkillPath.Profiles.HomeStacks do
  @moduledoc """
  The home stacks a learner can pick, from the starter kit's stack tiers table,
  and the catalog skills each one implies.

  The implied skills let gap analysis credit what a learner already knows
  from their home stack, for example Node.js for "TypeScript (Node.js)".
  """

  @stacks [
    {"TypeScript (Node.js)", ["TypeScript", "JavaScript", "Node.js"]},
    {"JavaScript (Node.js)", ["JavaScript", "Node.js"]},
    {"Python", ["Python"]},
    {"PHP", ["PHP"]},
    {"Ruby", []},
    {"Java", ["Java"]},
    {"C# (.NET)", ["C#", ".NET"]},
    {"Kotlin", ["Kotlin"]},
    {"Scala", []},
    {"Swift", ["iOS"]},
    {"Dart", ["Dart"]},
    {"Go", ["Golang"]},
    {"Rust", ["Rust"]},
    {"C / C++", ["C++"]},
    {"Elixir", ["Elixir"]},
    {"Clojure", []}
  ]

  @names Enum.map(@stacks, &elem(&1, 0))

  @doc "Stack names, in the order of the tiers table."
  @spec names() :: [String.t()]
  def names, do: @names

  @doc "Catalog skill names implied by the given home stacks, without duplicates."
  @spec implied_skill_names([String.t()]) :: [String.t()]
  def implied_skill_names(stacks) do
    @stacks
    |> Enum.filter(fn {name, _} -> name in stacks end)
    |> Enum.flat_map(&elem(&1, 1))
    |> Enum.uniq()
  end
end
