defmodule SkillPath.Assistant.RulesTest do
  use ExUnit.Case, async: true

  alias SkillPath.Assistant.Rules

  test "reads short commands, several per sentence" do
    assert [
             %{"kind" => "add_skill", "skill" => "rust", "level" => "advanced"},
             %{"kind" => "set_time", "minutes_per_day" => 45}
           ] = Rules.parse("Add Rust as advanced, and 45 minutes a day", :profile)

    assert [%{"kind" => "set_time", "days_per_week" => 3}] = Rules.parse("3 days a week", :path)
    assert [%{"kind" => "pause"}] = Rules.parse("pause my path", :path)
    assert [%{"kind" => "replan"}] = Rules.parse("update the path", :path)
    assert [%{"kind" => "add_skill", "skill" => "docker"}] = Rules.parse("I already know Docker", :gaps)
    assert [%{"kind" => "skip_gap", "skill" => "otp"}] = Rules.parse("I don't need OTP", :gaps)
    assert [%{"kind" => "remove_target", "skill" => "rust"}] = Rules.parse("remove rust", :goals)
    assert [%{"kind" => "add_goal", "title" => "ship a cli tool"}] = Rules.parse("add goal: ship a CLI tool", :goals)
    assert [%{"kind" => "add_target", "skill" => "kubernetes"}] = Rules.parse("add kubernetes", :goals)
  end

  test "edge case: what it can't read comes back as unknown" do
    assert [%{"kind" => "unknown", "text" => "the gaps are wrong"}] = Rules.parse("The gaps are wrong", :gaps)
    assert [] = Rules.parse("   ", :profile)
  end
end
