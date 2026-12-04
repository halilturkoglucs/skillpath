defmodule SkillPath.Planning.Comparison do
  @moduledoc """
  How one plan differs from another: days later (positive) or earlier
  (negative) to finish, and minutes more or less study. Pure; the page
  turns it into words when the learner looks at a plan other than the
  recommended one.
  """
  alias SkillPath.Planning.Builder.Plan

  @type t :: %{finish_days: integer(), minutes: integer()}

  @doc "`plan` against `other`."
  @spec versus(Plan.t(), Plan.t()) :: t()
  def versus(%Plan{} = plan, %Plan{} = other) do
    %{finish_days: Date.diff(plan.finish_date, other.finish_date), minutes: plan.total_minutes - other.total_minutes}
  end
end
