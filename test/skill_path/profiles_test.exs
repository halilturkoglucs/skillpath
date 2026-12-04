defmodule SkillPath.ProfilesTest do
  use SkillPath.DataCase, async: true

  alias SkillPath.Catalog
  alias SkillPath.Profiles
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.PlanGoal
  alias SkillPath.Profiles.Profile

  setup do
    Catalog.seed!()
    {:ok, profile} = Profiles.create_profile(%{name: "Ada", home_stacks: ["TypeScript (Node.js)"], years_experience: 6})
    %{profile: profile}
  end

  describe "create_profile/1" do
    test "validates daily minutes, days per week and home stacks" do
      assert {:error, changeset} =
               Profiles.create_profile(%{name: "Bo", minutes_per_day: 5, days_per_week: 8, home_stacks: ["COBOL"]})

      errors = errors_on(changeset)
      assert "must be greater than or equal to 10" in errors.minutes_per_day
      assert "must be less than or equal to 7" in errors.days_per_week
      assert "has an invalid entry" in errors.home_stacks
    end

    test "defaults to 20 minutes a day, 5 days a week", %{profile: profile} do
      assert Profile.weekly_minutes(profile) == 100
    end

    test "starts with default preferences", %{profile: profile} do
      assert %{depth: 50, hands_on: 50, weak_spots: []} = profile.preferences
    end
  end

  describe "update_profile/2 preferences" do
    test "drops the empty value forms send and rejects unknown weak spots", %{profile: profile} do
      assert {:ok, updated} =
               Profiles.update_profile(profile, %{preferences: %{weak_spots: ["", "testing"], depth: 80}})

      assert updated.preferences.weak_spots == ["testing"]
      assert updated.preferences.depth == 80

      assert {:error, changeset} = Profiles.update_profile(profile, %{preferences: %{weak_spots: ["juggling"]}})
      assert %{preferences: %{weak_spots: [_]}} = errors_on(changeset)
    end
  end

  describe "put_skill/2" do
    test "adds a skill, then updates the same skill instead of duplicating it", %{profile: profile} do
      assert {:ok, _} = Profiles.put_skill(profile, %{skill_id: 14, level: :intermediate})

      assert {:ok, _} =
               Profiles.put_skill(profile, %{skill_id: 14, level: :advanced, source: :cv, evidence: "5y Postgres"})

      assert [%{skill_id: 14, level: :advanced, source: :cv, evidence: "5y Postgres"}] =
               Profiles.get_profile!(profile.id).skills
    end

    test "rejects an unknown level", %{profile: profile} do
      assert {:error, changeset} = Profiles.put_skill(profile, %{skill_id: 14, level: "guru"})
      assert "is invalid" in errors_on(changeset).level
    end

    test "remove_skill/2 removes it", %{profile: profile} do
      {:ok, _} = Profiles.put_skill(profile, %{skill_id: 14, level: :beginner})
      assert :ok = Profiles.remove_skill(profile, 14)
      assert Profiles.get_profile!(profile.id).skills == []
    end
  end

  describe "goals" do
    test "a template goal resolves its targets through the catalog", %{profile: profile} do
      assert {:ok, %Goal{targets: targets, template: "elixir_backend"}} =
               Profiles.create_goal_from_template(profile, "elixir_backend")

      elixir = Catalog.match_name(Catalog.list_skills(), "Elixir")
      assert Enum.any?(targets, &(&1.skill_id == elixir.id and &1.level == :advanced))
    end

    test "an unknown template is an error", %{profile: profile} do
      assert {:error, :unknown_template} = Profiles.create_goal_from_template(profile, "astronaut")
    end

    test "refuses a fourth goal", %{profile: profile} do
      for key <- ["elixir_backend", "devops", "react_frontend"] do
        assert {:ok, _} = Profiles.create_goal_from_template(profile, key)
      end

      assert {:error, changeset} = Profiles.create_goal(profile, %{kind: :role, title: "Fourth"})
      assert ["a profile can have at most 3 goals"] = errors_on(changeset).base
    end

    test "completed goals free a slot, add no targets, and reopen only when a slot is free", %{profile: profile} do
      {:ok, done} = Profiles.create_goal_from_template(profile, "elixir_backend")

      for key <- ["devops", "react_frontend"] do
        {:ok, _} = Profiles.create_goal_from_template(profile, key)
      end

      assert Profiles.complete_goals(profile, [done.id, -1], ~D[2026-12-04]) == 1
      profile = Profiles.get_profile!(profile.id)
      assert Profiles.open_goal_count(profile) == 2
      refute Enum.any?(Profiles.plan_goal(profile).targets, &(done.id in &1.serves))

      {:ok, _} = Profiles.create_goal(profile, %{kind: :role, title: "Fourth"})
      assert {:error, :too_many_goals} = Profiles.reopen_goal(profile, done.id)
    end

    test "rejects the same target skill twice", %{profile: profile} do
      targets = [%{skill_id: 14, level: :beginner}, %{skill_id: 14, level: :expert}]
      assert {:error, changeset} = Profiles.create_goal(profile, %{kind: :project, title: "X", targets: targets})
      assert "lists a skill more than once" in errors_on(changeset).targets
    end
  end

  describe "plan_goal/1" do
    test "merges goals: union of targets, highest level wins, shared skills first", %{profile: profile} do
      {:ok, g1} = Profiles.create_goal_from_template(profile, "elixir_backend")
      {:ok, g2} = Profiles.create_goal_from_template(profile, "liveview_fullstack")

      plan = profile.id |> Profiles.get_profile!() |> Profiles.plan_goal()
      elixir = Catalog.match_name(Catalog.list_skills(), "Elixir")

      assert %{level: :advanced, serves: serves} = Enum.find(plan.targets, &(&1.skill_id == elixir.id))
      assert serves == Enum.sort([g1.id, g2.id])

      shared = PlanGoal.shared_targets(plan)
      assert Enum.take(plan.targets, length(shared)) == shared
      assert PlanGoal.labels(plan) == %{g1.id => "G1", g2.id => "G2"}
    end

    test "is empty without goals", %{profile: profile} do
      assert %PlanGoal{targets: []} = profile.id |> Profiles.get_profile!() |> Profiles.plan_goal()
    end
  end

  describe "bulk and goal target edits" do
    test "delete_goals only touches the profile's own goals" do
      {:ok, mine} = Profiles.create_profile(%{name: "Mine"})
      {:ok, theirs} = Profiles.create_profile(%{name: "Theirs"})
      {:ok, my_goal} = Profiles.create_goal(mine, %{kind: :role, title: "A"})
      {:ok, their_goal} = Profiles.create_goal(theirs, %{kind: :role, title: "B"})

      assert Profiles.delete_goals(mine, [my_goal.id, their_goal.id]) == 1
      assert [%{id: id}] = Profiles.get_profile!(theirs.id).goals
      assert id == their_goal.id
    end

    test "put and remove goal targets" do
      {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
      {:ok, goal} = Profiles.create_goal(profile, %{kind: :project, title: "P"})

      {:ok, goal} = Profiles.put_goal_target(goal, 1, :beginner)
      {:ok, goal} = Profiles.put_goal_target(goal, 1, :advanced)
      assert [%{skill_id: 1, level: :advanced}] = goal.targets

      {:ok, goal} = Profiles.remove_goal_target(goal, 1)
      assert goal.targets == []
    end

    test "remove_skills and exclude_gap_skills work on several ids" do
      {:ok, profile} = Profiles.create_profile(%{name: "Bo"})
      ids = Catalog.list_skills() |> Enum.take(2) |> Enum.map(& &1.id)
      for id <- ids, do: {:ok, _} = Profiles.put_skill(profile, %{skill_id: id, level: :beginner})

      :ok = Profiles.remove_skills(profile, ids)
      assert Profiles.get_profile!(profile.id).skills == []

      {:ok, profile} = Profiles.exclude_gap_skills(profile, [3, 4])
      assert Enum.sort(profile.excluded_skill_ids) == [3, 4]
    end
  end

  describe "apply_onboarding/2" do
    test "saves basics, skills, custom skills and a template goal together", %{profile: profile} do
      pg = Catalog.match_name(Catalog.list_skills(), "PostgreSQL")

      choices = %{
        basics: %{minutes_per_day: 30},
        skills: [%{skill_id: pg.id, level: :advanced, evidence: "CV"}],
        custom: ["Prisma ORM"],
        goal: %{template: "elixir_backend"}
      }

      assert {:ok, profile} = Profiles.apply_onboarding(profile, choices)
      assert profile.minutes_per_day == 30
      assert Enum.any?(profile.skills, &(&1.skill_id == pg.id and &1.source == :onboarding))
      assert Enum.any?(profile.skills, &(&1.skill.name == "Prisma ORM"))
      assert [%{template: "elixir_backend"}] = profile.goals
    end

    test "edge case: one bad value saves nothing", %{profile: profile} do
      pg = Catalog.match_name(Catalog.list_skills(), "PostgreSQL")
      choices = %{basics: %{minutes_per_day: 5}, skills: [%{skill_id: pg.id, level: :advanced}], custom: [], goal: nil}
      assert {:error, _} = Profiles.apply_onboarding(profile, choices)
      assert Profiles.get_profile!(profile.id).skills == []
    end
  end

  describe "apply_import/2" do
    test "adds and updates skills marked as from the learner's sources", %{profile: profile} do
      [pg, rust] = for name <- ["PostgreSQL", "Rust"], do: Catalog.match_name(Catalog.list_skills(), name)
      {:ok, _} = Profiles.put_skill(profile, %{skill_id: pg.id, level: :beginner})

      choices = %{
        skills: [%{skill_id: pg.id, level: :advanced, evidence: "CV"}, %{skill_id: rust.id, level: :beginner}],
        custom: ["Zig-ish"]
      }

      assert {:ok, profile} = Profiles.apply_import(profile, choices)

      by_name = Map.new(profile.skills, &{&1.skill.name, &1})
      assert %{level: :advanced, source: :import, evidence: "CV"} = by_name["PostgreSQL"]
      assert %{source: :import} = by_name["Rust"]
      assert %{source: :import} = by_name["Zig-ish"]
      assert profile.goals == []
    end

    test "edge cases: nothing chosen changes nothing; an unknown skill id saves nothing", %{profile: profile} do
      assert {:ok, %{skills: []}} = Profiles.apply_import(profile, %{skills: [], custom: []})

      assert {:error, _} =
               Profiles.apply_import(profile, %{skills: [%{skill_id: 999_999, level: :beginner}], custom: ["Zig-ish"]})

      assert Profiles.get_profile!(profile.id).skills == []
    end
  end
end
