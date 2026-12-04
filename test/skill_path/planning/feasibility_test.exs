defmodule SkillPath.Planning.FeasibilityTest do
  use ExUnit.Case, async: true

  alias SkillPath.Planning.Builder.Plan
  alias SkillPath.Planning.Feasibility

  @today ~D[2026-12-07]
  @schedule %{minutes_per_day: 20, days_per_week: 5}

  defp plan(total, finish_in_days),
    do: %Plan{strategy: :fastest, total_minutes: total, finish_date: Date.add(@today, finish_in_days)}

  test "a plan within a few months is realistic" do
    assert %{level: :ok, suggested_minutes: nil} = Feasibility.assess(plan(1200, 84), @schedule, nil, @today)
  end

  test "a plan past the deadline is an alert with the daily minutes needed" do
    # 6000 minutes over 70 days at 5 days a week = 50 learning days = 120 min a day.
    assert %{level: :alert, suggested_minutes: 120, message: message} =
             Feasibility.assess(plan(6000, 420), @schedule, Date.add(@today, 70), @today)

    assert message =~ "after your deadline"
  end

  test "a passed deadline asks for a new one" do
    assert %{level: :alert, suggested_minutes: nil, message: message} =
             Feasibility.assess(plan(6000, 420), @schedule, Date.add(@today, -1), @today)

    assert message =~ "pick a new one"
  end

  test "no button for more than three hours a day" do
    assert %{level: :alert, suggested_minutes: nil, message: message} =
             Feasibility.assess(plan(60_000, 4200), @schedule, Date.add(@today, 70), @today)

    assert message =~ "would not make it"
  end

  test "more than a year without a deadline is a warning with a six-month suggestion" do
    assert %{level: :warning, suggested_minutes: minutes} = Feasibility.assess(plan(12_000, 840), @schedule, nil, @today)
    assert minutes > 20 and rem(minutes, 5) == 0
  end

  test "very long days get a gentle warning" do
    assert %{level: :warning, suggested_minutes: nil} =
             Feasibility.assess(plan(1200, 10), %{minutes_per_day: 240, days_per_week: 5}, nil, @today)
  end

  test "an empty plan is fine" do
    assert %{level: :ok} = Feasibility.assess(plan(0, 0), @schedule, nil, @today)
  end
end
