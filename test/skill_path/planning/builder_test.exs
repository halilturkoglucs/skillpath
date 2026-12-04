defmodule SkillPath.Planning.BuilderTest do
  use ExUnit.Case, async: true

  alias SkillPath.Catalog.Skill
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.Builder
  alias SkillPath.Planning.Estimates
  alias SkillPath.Planning.Gaps.Gap

  @elixir %Skill{id: 1, name: "Elixir", parent_id: nil, foundational: true}
  @phoenix %Skill{id: 2, name: "Phoenix", parent_id: 1}
  @ecto %Skill{id: 3, name: "Ecto", parent_id: 1}
  @exunit %Skill{id: 4, name: "ExUnit", parent_id: 1}
  @tree Tree.new([@elixir, @phoenix, @ecto, @exunit])
  @schedule %{minutes_per_day: 20, days_per_week: 5, today: ~D[2026-12-07]}

  defp gap(skill, current, target, extra \\ []) do
    struct!(%Gap{skill: skill, current: current, target: target, reason: :missing, serves: [1]}, extra)
  end

  defp gaps do
    [
      gap(@phoenix, 0, 3),
      gap(@elixir, 0, 3),
      gap(@ecto, 1, 2, reason: :below_level)
    ]
  end

  defp titles(plan), do: Enum.map(plan.steps, & &1.title)

  describe "estimates" do
    test "foundational skills cost more and a known sibling cuts the cost" do
      assert Estimates.level_minutes(@elixir, 1) > Estimates.level_minutes(@phoenix, 1)
      assert Estimates.level_minutes(@phoenix, 2, transfer?: true) < Estimates.level_minutes(@phoenix, 2)
    end

    test "minutes are multiples of five" do
      assert rem(Estimates.level_minutes(@phoenix, 3, factor: 0.87), 5) == 0
    end
  end

  describe "fastest" do
    setup do: %{plan: Builder.build(:fastest, gaps(), @tree, @schedule)}

    test "caps targets at intermediate and keeps the rest as stretch goals", %{plan: plan} do
      assert Enum.all?(plan.steps, &(&1.to_level <= 2))
      assert Enum.sort(Enum.map(plan.stretch, & &1.skill_id)) == [1, 2]
    end

    test "one skill at a time, parents before children", %{plan: plan} do
      assert titles(plan) == [
               "Elixir: the basics",
               "Elixir: get productive",
               "Ecto: get productive",
               "Phoenix: the basics",
               "Phoenix: get productive"
             ]
    end
  end

  test "foundations: every basics step before any next level, foundational skills deeper" do
    plan = Builder.build(:foundations, gaps(), @tree, @schedule)
    levels = Enum.map(plan.steps, & &1.to_level)

    assert levels == Enum.sort(levels)
    # Elixir is foundational with target advanced (3); deepening stops at advanced.
    assert Enum.count(plan.steps, &(&1.skill_ids == [1])) == 3
  end

  test "project: basics first, then projects that combine related skills" do
    plan = Builder.build(:project, gaps(), @tree, @schedule)
    [first, second | rest] = plan.steps

    assert {first.title, second.title} == {"Elixir: the basics", "Phoenix: the basics"}
    assert Enum.all?(rest, &(&1.kind == :project))
    assert Enum.any?(rest, &(length(&1.skill_ids) > 1 and &1.title =~ "Build a project combining"))
  end

  test "multi-level gaps become one step per level" do
    plan = Builder.build(:project, [gap(@phoenix, 0, 4)], @tree, @schedule)
    assert Enum.map(plan.steps, & &1.to_level) == [1, 2, 3, 4]
  end

  test "a known sibling shortens the step and says why" do
    [step] = Builder.build(:fastest, [gap(@ecto, 0, 1, transfer_from: @phoenix)], @tree, @schedule).steps
    assert step.notes == ["Shorter: you know Phoenix"]
    assert step.minutes == Estimates.level_minutes(@ecto, 1, transfer?: true, factor: 0.85)
  end

  test "weak spots add practice time" do
    plain = Builder.build(:fastest, [gap(@exunit, 0, 1)], @tree, @schedule)
    weak = Builder.build(:fastest, [gap(@exunit, 0, 1)], @tree, @schedule, ["testing"])

    assert hd(weak.steps).minutes > hd(plain.steps).minutes
    assert "Extra practice: one of your weak spots" in hd(weak.steps).notes
  end

  test "schedules in daily sessions over the learning days of the week" do
    plan = Builder.build(:fastest, [gap(@phoenix, 0, 1)], @tree, @schedule)
    # 155 minutes at 20 a day is 8 sessions; at 5 days a week that is 12 calendar days.
    assert plan.total_minutes == 155
    assert plan.learning_days == 8
    assert plan.finish_date == ~D[2026-12-19]
  end

  test "no gaps, no steps" do
    plan = Builder.build(:project, [], @tree, @schedule)
    assert plan.steps == [] and plan.total_minutes == 0 and plan.finish_date == @schedule.today
  end
end
