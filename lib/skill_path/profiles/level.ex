defmodule SkillPath.Profiles.Level do
  @moduledoc """
  The four-step skill level scale, stored as integers 1 to 4.

  Level 0 means "does not have the skill" and is never stored; it appears
  only in gap analysis, where a missing skill counts as level 0.
  """

  @levels [beginner: 1, intermediate: 2, advanced: 3, expert: 4]

  @type t :: :beginner | :intermediate | :advanced | :expert

  @doc "The keyword list used by `Ecto.Enum`."
  @spec mappings() :: keyword(pos_integer())
  def mappings, do: @levels

  @doc "All levels, lowest first."
  @spec all() :: [t()]
  def all, do: Keyword.keys(@levels)

  @doc "Numeric value of a level; `nil` (no skill) is 0."
  @spec value(t() | nil) :: 0..4
  def value(nil), do: 0
  def value(level), do: Keyword.fetch!(@levels, level)

  @doc "The level for a numeric value, clamped to the scale. 0 or less is `nil`."
  @spec from_value(integer()) :: t() | nil
  def from_value(value) when value <= 0, do: nil
  def from_value(value), do: @levels |> Enum.find(fn {_, v} -> v == min(value, 4) end) |> elem(0)

  @doc "Human label, for example \"Advanced\"."
  @spec label(t() | nil) :: String.t()
  def label(nil), do: "None"
  def label(level), do: level |> Atom.to_string() |> String.capitalize()

  @doc "Options for a select input."
  @spec options() :: [{String.t(), t()}]
  def options, do: Enum.map(all(), &{label(&1), &1})
end
