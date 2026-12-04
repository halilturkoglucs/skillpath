defmodule SkillPath.AI.Cast do
  @moduledoc """
  Turns untrusted model output into safe values: levels only from the
  known list (never `String.to_atom/1`), skills only from the catalog,
  text trimmed and capped, numbers clamped.
  """
  alias SkillPath.Catalog
  alias SkillPath.Profiles.Level

  @level_names Map.new(Level.all(), &{Atom.to_string(&1), &1})

  @doc "A level atom from a level name, or nil."
  @spec level(term()) :: Level.t() | nil
  def level(name) when is_binary(name), do: @level_names[name |> String.trim() |> String.downcase()]
  def level(_name), do: nil

  @doc """
  The catalog skill a name refers to, or nil. Give a `Catalog.name_index/1`
  when matching many names: each lookup is then a map access, not a scan.
  """
  @spec skill([Catalog.Skill.t()] | Catalog.name_index(), term()) :: Catalog.Skill.t() | nil
  def skill(%{} = index, name), do: Catalog.lookup(index, name)
  def skill(skills, name) when is_binary(name), do: Catalog.match_name(skills, name)
  def skill(_skills, _name), do: nil

  @doc "Trimmed text capped at `max` characters, or nil when empty or not text."
  @spec text(term(), pos_integer()) :: String.t() | nil
  def text(value, max) when is_binary(value) do
    case value |> String.trim() |> String.slice(0, max) do
      "" -> nil
      text -> text
    end
  end

  def text(_value, _max), do: nil

  @doc "An integer clamped to `min..max`, or nil."
  @spec int(term(), integer(), integer()) :: integer() | nil
  def int(value, min, max) when is_integer(value), do: value |> max(min) |> min(max)
  def int(value, min, max) when is_float(value), do: int(round(value), min, max)
  def int(_value, _min, _max), do: nil

  @doc "A list, or an empty list for anything else."
  @spec list(term()) :: list()
  def list(value) when is_list(value), do: value
  def list(_value), do: []
end
