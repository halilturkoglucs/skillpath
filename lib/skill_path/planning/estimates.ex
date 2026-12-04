defmodule SkillPath.Planning.Estimates do
  @moduledoc """
  How long it takes to climb one level of a skill, in minutes.

  A rough, explainable model: each level costs more than the one before, a
  foundational skill (a language, SQL) costs half as much again as a library
  or tool, and knowing a sibling skill cuts the cost by 40%. The agent can
  refine these numbers; the path always has them to fall back on.
  """
  alias SkillPath.Catalog.Skill

  # Minutes to reach each level from the one below it.
  @level_minutes %{1 => 180, 2 => 480, 3 => 960, 4 => 1920}
  @foundational_factor 1.5
  @transfer_factor 0.6

  @doc "Minutes to go from `level - 1` to `level` in a skill."
  @spec level_minutes(Skill.t(), 1..4, keyword()) :: pos_integer()
  def level_minutes(%Skill{} = skill, level, opts \\ []) do
    @level_minutes
    |> Map.fetch!(level)
    |> Kernel.*(if skill.foundational, do: @foundational_factor, else: 1.0)
    |> Kernel.*(if Keyword.get(opts, :transfer?, false), do: @transfer_factor, else: 1.0)
    |> Kernel.*(Keyword.get(opts, :factor, 1.0))
    |> round_to_five()
  end

  @doc "Rounds minutes up to the next multiple of five, at least five."
  @spec round_to_five(number()) :: pos_integer()
  def round_to_five(minutes), do: max(5, ceil(minutes / 5) * 5)
end
