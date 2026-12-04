defmodule SkillPath.Profiles.TargetSuggester do
  @moduledoc """
  Suggests target skills for a goal from its own words, without AI: catalog
  skills (or their aliases) named in the title or description, at a level
  read from words such as "senior" or "basics".

  "Build a Phoenix LiveView app with PostgreSQL" suggests Phoenix LiveView
  and PostgreSQL at intermediate. A name inside a longer match ("Phoenix" in
  "Phoenix LiveView") is not suggested twice. Names of three letters or
  fewer must match case exactly, so "go" in a sentence is not Go. Matching
  is plain substring search with word-boundary checks, never a regex built
  from catalog or user text.
  """
  alias SkillPath.Catalog.Skill

  @max_targets 12
  @advanced ~w(senior expert lead staff principal advanced deep master)
  @beginner ~w(basics basic beginner intro introduction first start starting try)

  @type suggestion :: %{skill_id: pos_integer(), level: :beginner | :intermediate | :advanced}

  @doc "Target suggestions for a goal's text, best first."
  @spec suggest(String.t() | nil, [Skill.t()]) :: [suggestion()]
  def suggest(text, skills) when is_binary(text) and text != "" do
    level = level_for(text)

    skills
    |> Enum.flat_map(&matches(&1, text))
    |> drop_contained()
    |> Enum.sort_by(fn {_skill, position, _name} -> position end)
    |> Enum.uniq_by(fn {skill, _position, _name} -> skill.id end)
    |> Enum.take(@max_targets)
    |> Enum.map(fn {skill, _position, _name} -> %{skill_id: skill.id, level: level} end)
  end

  def suggest(_text, _skills), do: []

  @doc "True when `name` appears in `text` as a whole word (short names: same case)."
  @spec mentions?(String.t(), String.t()) :: boolean()
  def mentions?(text, name) when is_binary(text) and is_binary(name) and name != "",
    do: first_whole_word(text, name) != nil

  defp matches(%Skill{} = skill, text) do
    [skill.name | skill.aliases || []]
    |> Enum.filter(&(&1 != ""))
    |> Enum.flat_map(fn name ->
      case first_whole_word(text, name) do
        nil -> []
        position -> [{skill, position, name}]
      end
    end)
  end

  # The first place `name` appears as a whole word. Plain substring search
  # with boundary checks: no regex is built from catalog or user text.
  # Short names are case-sensitive.
  defp first_whole_word(text, name) do
    {haystack, needle} =
      if String.length(name) <= 3, do: {text, name}, else: {String.downcase(text), String.downcase(name)}

    haystack
    |> :binary.matches(needle)
    |> Enum.find_value(fn {position, length} ->
      if boundary?(haystack, position - 1, ~c"+#.") and boundary?(haystack, position + length, ~c"+#"),
        do: position
    end)
  end

  defp boundary?(_text, index, _extra) when index < 0, do: true

  defp boundary?(text, index, _extra) when index >= byte_size(text), do: true

  defp boundary?(text, index, extra) do
    <<char>> = binary_part(text, index, 1)
    not (char in ?a..?z or char in ?A..?Z or char in ?0..?9 or char == ?_ or char >= 128 or char in extra)
  end

  defp drop_contained(found) do
    Enum.reject(found, fn {_skill, _position, name} ->
      Enum.any?(found, fn {_other, _p, longer} ->
        String.length(longer) > String.length(name) and
          String.contains?(String.downcase(longer), String.downcase(name))
      end)
    end)
  end

  defp level_for(text) do
    words = text |> String.downcase() |> String.split(~r/[^\p{L}]+/u, trim: true) |> MapSet.new()

    cond do
      Enum.any?(@advanced, &MapSet.member?(words, &1)) -> :advanced
      Enum.any?(@beginner, &MapSet.member?(words, &1)) -> :beginner
      true -> :intermediate
    end
  end
end
