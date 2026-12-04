defmodule SkillPath.Planning.ComparisonTest do
  use ExUnit.Case, async: true

  alias SkillPath.Planning.Builder.Plan
  alias SkillPath.Planning.Comparison

  defp plan(finish, minutes), do: %Plan{strategy: :fastest, steps: [], finish_date: finish, total_minutes: minutes}

  test "days and study minutes against another plan" do
    assert %{finish_days: 21, minutes: 1020} = Comparison.versus(plan(~D[2027-04-15], 5600), plan(~D[2027-03-25], 4580))
    assert %{finish_days: -21, minutes: -1020} = Comparison.versus(plan(~D[2027-03-25], 4580), plan(~D[2027-04-15], 5600))
  end

  test "edge case: the same plan differs by nothing" do
    p = plan(~D[2027-03-25], 4580)
    assert %{finish_days: 0, minutes: 0} = Comparison.versus(p, p)
  end
end
