defmodule SkillPath.Profiles.PlanGoal do
  @moduledoc """
  The single goal a plan is built for, merged from one to three goals.

  Completed goals keep their label (G1, G2…) but add no targets.

  Rule-based merge: the union of all targets; when goals ask for the same
  skill, the higher level wins and the skill is counted once. Each target
  records which goals it serves, so a step can show `[G1][G2]` and skills
  that serve more goals come first.
  """
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.Level

  defstruct goals: [], targets: []

  @type target :: %{skill_id: pos_integer(), level: Level.t(), serves: [pos_integer()]}
  @type t :: %__MODULE__{goals: [Goal.t()], targets: [target()]}

  @doc "Merges goals into one plan goal."
  @spec merge([Goal.t()]) :: t()
  def merge(goals) do
    targets =
      goals
      |> Enum.filter(&is_nil(&1.completed_on))
      |> Enum.flat_map(fn goal -> Enum.map(goal.targets, &{&1.skill_id, &1.level, goal.id}) end)
      |> Enum.group_by(fn {skill_id, _, _} -> skill_id end)
      |> Enum.map(fn {skill_id, entries} ->
        %{
          skill_id: skill_id,
          level: entries |> Enum.map(fn {_, level, _} -> level end) |> Enum.max_by(&Level.value/1),
          serves: entries |> Enum.map(fn {_, _, goal_id} -> goal_id end) |> Enum.uniq() |> Enum.sort()
        }
      end)
      |> Enum.sort_by(&{-length(&1.serves), &1.skill_id})

    %__MODULE__{goals: goals, targets: targets}
  end

  @doc "Short labels for goals, in order: G1, G2, G3."
  @spec labels(t()) :: %{pos_integer() => String.t()}
  def labels(%__MODULE__{goals: goals}) do
    goals |> Enum.with_index(1) |> Map.new(fn {goal, i} -> {goal.id, "G#{i}"} end)
  end

  @doc "Each goal's label and full title, by goal id: for badges with a tooltip."
  @spec goal_info(t()) :: %{pos_integer() => %{label: String.t(), title: String.t()}}
  def goal_info(%__MODULE__{goals: goals}) do
    goals |> Enum.with_index(1) |> Map.new(fn {goal, i} -> {goal.id, %{label: "G#{i}", title: goal.title}} end)
  end

  @doc "Targets that serve more than one goal: where the goals overlap."
  @spec shared_targets(t()) :: [target()]
  def shared_targets(%__MODULE__{targets: targets}), do: Enum.filter(targets, &(length(&1.serves) > 1))
end
