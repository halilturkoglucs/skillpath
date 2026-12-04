defmodule SkillPath.PlanningTest do
  use SkillPath.DataCase, async: true

  alias SkillPath.Catalog
  alias SkillPath.Planning
  alias SkillPath.Profiles

  setup do
    Catalog.seed!()
    skills = Catalog.list_skills()
    id = fn name -> Catalog.match_name(skills, name).id end

    {:ok, profile} = Profiles.create_profile(%{name: "Ada", home_stacks: ["TypeScript (Node.js)"]})
    {:ok, _} = Profiles.put_skill(profile, %{skill_id: id.("PostgreSQL"), level: :advanced})
    {:ok, _} = Profiles.create_goal_from_template(profile, "elixir_backend")

    %{profile: Profiles.get_profile!(profile.id), id: id}
  end

  defp gap_names(profile), do: profile |> Planning.gap_analysis() |> Map.fetch!(:gaps) |> Enum.map(& &1.skill.name)

  test "lists the goal's missing skills and credits the profile", %{profile: profile} do
    result = Planning.gap_analysis(profile)
    names = Enum.map(result.gaps, & &1.skill.name)

    assert "Elixir" in names
    refute "PostgreSQL" in names
    assert Enum.any?(result.met, &(&1.skill.name == "PostgreSQL" and &1.source == :profile))
  end

  test "removed skills disappear and can be restored", %{profile: profile, id: id} do
    {:ok, profile} = Profiles.exclude_gap_skill(profile, id.("Docker"))
    profile = Profiles.get_profile!(profile.id)
    refute "Docker" in gap_names(profile)

    {:ok, profile} = Profiles.restore_gap_skill(profile, id.("Docker"))
    assert "Docker" in gap_names(Profiles.get_profile!(profile.id))
  end

  test "added skills join the list, and the higher level wins over a goal's", %{profile: profile, id: id} do
    {:ok, profile} = Profiles.include_gap_skill(profile, id.("Kubernetes"), :beginner)
    {:ok, profile} = Profiles.include_gap_skill(profile, id.("Elixir"), :expert)
    result = Planning.gap_analysis(Profiles.get_profile!(profile.id))

    assert %{serves: []} = Enum.find(result.gaps, &(&1.skill.name == "Kubernetes"))
    assert %{target: 4, serves: [_]} = Enum.find(result.gaps, &(&1.skill.name == "Elixir"))
  end

  describe "learning paths" do
    test "previews three plans and recommends one", %{profile: profile} do
      tree = Catalog.tree()
      preview = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree, ~D[2026-12-07])

      assert Enum.map(preview.plans, & &1.strategy) == [:fastest, :foundations, :project]
      assert preview.recommendation.strategy in [:fastest, :foundations, :project]
    end

    test "starting a path stores its steps and archives the previous path", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest, _, project]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)

      assert {:ok, first} = Planning.start_path(profile, fastest, "why")
      assert length(first.steps) == length(fastest.steps)
      assert Enum.map(first.steps, & &1.position) == Enum.to_list(1..length(fastest.steps))

      assert {:ok, second} = Planning.start_path(profile, project)
      assert Planning.active_path(profile).id == second.id
      assert SkillPath.Repo.get!(SkillPath.Planning.LearningPath, first.id).status == :archived
    end

    test "the active path reschedules at the profile's current daily minutes", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)

      slow = Planning.path_schedule(path, %{profile | minutes_per_day: 20}, ~D[2026-12-07])
      fast = Planning.path_schedule(path, %{profile | minutes_per_day: 60}, ~D[2026-12-07])

      assert slow.remaining_minutes == fastest.total_minutes
      assert fast.remaining_sessions < slow.remaining_sessions
      assert Date.before?(fast.finish_date, slow.finish_date)
    end
  end
end
