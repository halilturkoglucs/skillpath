defmodule SkillPath.Planning.PathDiff do
  @moduledoc """
  What a re-plan would change: the active path's steps still to do against
  a fresh plan built from today's gaps. A step is the same step when it
  teaches the same skills up to the same level. Pure.
  """
  alias SkillPath.Planning.Builder.Step
  alias SkillPath.Planning.PathStep

  defstruct added: [], removed: [], kept: 0

  @type t :: %__MODULE__{added: [Step.t()], removed: [PathStep.t()], kept: non_neg_integer()}

  @doc """
  Compares the path's steps left to do with a fresh plan's steps. Steps the
  learner deleted (`dismissed`, as `PathStep.key/1`) are not offered again.
  """
  @spec compare([PathStep.t()], [Step.t()], [String.t()]) :: t()
  def compare(path_steps, plan_steps, dismissed \\ []) do
    dismissed = MapSet.new(dismissed)
    plan_steps = Enum.reject(plan_steps, &MapSet.member?(dismissed, PathStep.key(&1)))
    todo = Enum.filter(path_steps, &(&1.status == :todo))
    todo_keys = MapSet.new(todo, &key/1)
    plan_keys = MapSet.new(plan_steps, &key/1)

    %__MODULE__{
      added: Enum.reject(plan_steps, &MapSet.member?(todo_keys, key(&1))),
      removed: Enum.reject(todo, &MapSet.member?(plan_keys, key(&1))),
      kept: Enum.count(todo, &MapSet.member?(plan_keys, key(&1)))
    }
  end

  @doc "True when a re-plan would change nothing."
  @spec empty?(t()) :: boolean()
  def empty?(%__MODULE__{added: [], removed: []}), do: true
  def empty?(%__MODULE__{}), do: false

  defp key(step), do: PathStep.key(step)
end
