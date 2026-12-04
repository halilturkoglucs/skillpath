defmodule SkillPath.AssistantTest do
  use SkillPath.DataCase, async: true

  alias SkillPath.Assistant
  alias SkillPath.Assistant.Action
  alias SkillPath.Catalog
  alias SkillPath.Planning
  alias SkillPath.Profiles

  setup do
    Catalog.seed!()
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    {:ok, _goal} = Profiles.create_goal_from_template(profile, "elixir_backend")
    %{profile: Profiles.get_profile!(profile.id)}
  end

  defp context(profile), do: Assistant.context(Profiles.get_profile!(profile.id))

  describe "resolve/3" do
    test "turns raw actions into actions on this profile", %{profile: profile} do
      raw = [
        %{"kind" => "add_skill", "skill" => "postgres", "level" => "advanced"},
        %{"kind" => "set_time", "minutes_per_day" => 45}
      ]

      assert %{actions: [add, time], rejected: []} = Assistant.resolve(raw, :profile, context(profile))
      assert %Action{kind: :add_skill, label: "Add PostgreSQL at Advanced", destructive?: false} = add
      assert %Action{kind: :set_time, args: %{minutes_per_day: 45}} = time
    end

    test "removals are marked so they start unticked", %{profile: profile} do
      Profiles.put_skill(profile, %{skill_id: Catalog.match_name(Catalog.list_skills(), "Docker").id, level: :beginner})
      raw = [%{"kind" => "remove_skill", "skill" => "Docker"}]
      assert %{actions: [%Action{destructive?: true}]} = Assistant.resolve(raw, :profile, context(profile))
    end

    test "edge cases: unknown kinds, other tabs' kinds, unknown skills and junk are rejected with a reason", %{
      profile: profile
    } do
      raw = [
        %{"kind" => "delete_profile"},
        %{"kind" => "replan"},
        %{"kind" => "add_skill", "skill" => "Made Up Lang"},
        %{"kind" => "add_skill", "skill" => "Rust", "profile_id" => 999},
        "drop table",
        42
      ]

      %{actions: [action], rejected: rejected} = Assistant.resolve(raw, :profile, context(profile))
      assert action.label =~ "Rust"
      assert "I can't do that here." in rejected
      assert "That change is made on the Path tab." in rejected
      assert Enum.any?(rejected, &(&1 =~ "Made Up Lang"))
    end

    test "edge case: at most 6 actions, duplicates once", %{profile: profile} do
      raw =
        for name <- ~w(Rust Docker Java Python TypeScript Kotlin Elixir Rust),
            do: %{"kind" => "add_skill", "skill" => name}

      %{actions: actions, rejected: rejected} = Assistant.resolve(raw, :profile, context(profile))
      assert length(actions) == 6
      assert Enum.any?(rejected, &(&1 =~ "at most 6"))
    end

    test "goal targets go to the named goal, or the only open one", %{profile: profile} do
      raw = [%{"kind" => "add_target", "skill" => "Kubernetes", "level" => "beginner"}]
      assert %{actions: [%Action{args: %{goal_id: goal_id}}]} = Assistant.resolve(raw, :goals, context(profile))
      assert goal_id == hd(profile.goals).id
    end
  end

  describe "apply/2" do
    test "runs each picked action through the context and reports per action", %{profile: profile} do
      raw = [
        %{"kind" => "add_skill", "skill" => "Rust", "level" => "beginner"},
        %{"kind" => "set_time", "minutes_per_day" => 40, "days_per_week" => 4}
      ]

      %{actions: actions} = Assistant.resolve(raw, :profile, context(profile))
      assert %{applied: [_, _], failed: []} = Assistant.apply(profile.id, actions)

      profile = Profiles.get_profile!(profile.id)
      assert Enum.any?(profile.skills, &(&1.skill.name == "Rust"))
      assert {profile.minutes_per_day, profile.days_per_week} == {40, 4}
    end

    test "goals: add from a template or a title; gaps: skip one", %{profile: profile} do
      goals = [
        %{"kind" => "add_goal", "template" => "rust_systems"},
        %{"kind" => "add_goal", "title" => "Learn Docker"},
        %{"kind" => "add_goal", "template" => "devops"}
      ]

      %{actions: actions} = Assistant.resolve(goals, :goals, context(profile))
      assert %{failed: [failed]} = Assistant.apply(profile.id, actions)
      assert failed =~ "at most"

      %{actions: [skip]} = Assistant.resolve([%{"kind" => "skip_gap", "skill" => "OTP"}], :gaps, context(profile))
      assert %{applied: [_]} = Assistant.apply(profile.id, [skip])
      assert skip.args.skill_id in Profiles.get_profile!(profile.id).excluded_skill_ids
    end

    test "path: pause, resume and re-plan the active path", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [plan | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, _path} = Planning.start_path(profile, plan)

      %{actions: [pause]} = Assistant.resolve([%{"kind" => "pause"}], :path, context(profile))
      assert %{applied: [_]} = Assistant.apply(profile.id, [pause])
      assert Planning.active_path(profile).paused_on

      %{actions: [resume, replan]} =
        Assistant.resolve([%{"kind" => "resume"}, %{"kind" => "replan"}], :path, context(profile))

      assert %{applied: [_, _]} = Assistant.apply(profile.id, [resume, replan])
      refute Planning.active_path(profile).paused_on
    end

    test "edge case: a goal that is gone by the time it is applied fails alone", %{profile: profile} do
      %{actions: [target]} =
        Assistant.resolve([%{"kind" => "add_target", "skill" => "Rust"}], :goals, context(profile))

      Profiles.delete_goal(hd(profile.goals))
      assert %{applied: [], failed: [message]} = Assistant.apply(profile.id, [target])
      assert message =~ "Rust"
    end
  end
end
