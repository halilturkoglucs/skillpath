defmodule SkillPath.PlanningTest do
  use SkillPath.DataCase, async: true

  alias Ecto.Adapters.SQL.Sandbox
  alias SkillPath.Catalog
  alias SkillPath.Planning
  alias SkillPath.Planning.PathDiff
  alias SkillPath.Planning.PathStep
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
    test "switching plans keeps finished steps, and time logged on steps both plans share", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: plans} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree, ~D[2026-11-01])
      fastest = Enum.find(plans, &(&1.strategy == :fastest))
      {:ok, path} = Planning.start_path(profile, fastest, nil, ~D[2026-11-01])

      [first, second | _rest] = path.steps
      {:ok, _} = Planning.complete_step(profile, path, first.id, 90, ~D[2026-11-05])
      {:ok, _} = Planning.log_minutes(path, second.id, 25, "halfway", ~U[2026-11-06 18:00:00Z])

      # The other plan, built after the first step raised the profile's level.
      profile = Profiles.get_profile!(profile.id)
      %{plans: plans} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree, ~D[2026-11-10])
      key = &PathStep.key/1

      other =
        Enum.find(plans, &(&1.strategy != :fastest and Enum.any?(&1.steps, fn step -> key.(step) == key.(second) end)))

      assert other, "another plan shares the second step"
      {:ok, switched} = Planning.start_path(profile, other, nil, ~D[2026-11-10])

      [kept | rest] = switched.steps
      assert {kept.title, kept.status, kept.actual_minutes, kept.position} == {first.title, :done, 90, 1}
      assert switched.started_on == ~D[2026-11-01], "finished work keeps the original start date"
      refute Enum.any?(rest, &(key.(&1) == key.(first)))

      shared = Enum.find(rest, &(key.(&1) == key.(second)))
      assert shared.logged_minutes == 25
      assert [%{note: "halfway"}] = Planning.step_sessions(switched, shared.id)
    end

    test "edge case: switching with nothing finished starts fresh today", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [a, b | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree, ~D[2026-11-01])
      {:ok, _path} = Planning.start_path(profile, a, nil, ~D[2026-11-01])
      {:ok, switched} = Planning.start_path(profile, b, nil, ~D[2026-11-10])
      assert switched.started_on == ~D[2026-11-10]
      assert Enum.all?(switched.steps, &(&1.status == :todo and &1.logged_minutes == 0))
    end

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

      slow = Planning.progress(path, %{profile | minutes_per_day: 20}, Date.utc_today())
      fast = Planning.progress(path, %{profile | minutes_per_day: 60}, Date.utc_today())

      assert slow.remaining_minutes == fastest.total_minutes
      assert Date.before?(fast.finish_date, slow.finish_date)
    end

    test "completing a step credits its level; undo keeps the level; know counts without time", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      [first, second | _] = path.steps

      assert {:ok, %{status: :done, actual_minutes: 45}} = Planning.complete_step(profile, path, first.id, 45)
      profile = Profiles.get_profile!(profile.id)
      [skill_id] = first.skill_ids
      assert %{source: :path} = Enum.find(profile.skills, &(&1.skill_id == skill_id))

      path = Planning.active_path(profile)
      assert {:ok, %{status: :skipped, actual_minutes: nil}} = Planning.know_step(profile, path, second.id)

      path = Planning.active_path(profile)
      assert Planning.progress(path, profile).finished == 2
      assert {:ok, %{status: :todo}} = Planning.reopen_step(path, first.id)
      assert {:error, :not_found} = Planning.complete_step(profile, path, -1, nil)
    end

    test "a step's actual minutes must be sensible", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      assert {:error, %Ecto.Changeset{}} = Planning.complete_step(profile, path, hd(path.steps).id, -5)
    end

    test "the start date cannot be in the future", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest, nil, ~D[2026-12-07])

      assert {:ok, %{started_on: ~D[2026-11-01]}} = Planning.set_start_date(path, "2026-11-01", ~D[2026-12-07])
      assert {:error, _} = Planning.set_start_date(path, "2027-01-01", ~D[2026-12-07])
    end

    test "re-plan after a goal change keeps finished steps and records a revision", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      {:ok, done} = Planning.complete_step(profile, path, hd(path.steps).id, nil)

      {:ok, _goal} = Profiles.create_goal_from_template(profile, "rust_systems")
      profile = Profiles.get_profile!(profile.id)
      path = Planning.active_path(profile)
      %{diff: diff, plan: plan} = Planning.path_changes(path, profile, Planning.gap_analysis(profile, tree), tree)

      assert diff.added != []
      assert {:ok, path} = Planning.replan(path, profile, plan, diff)
      assert Enum.find(path.steps, &(&1.id == done.id)).status == :done
      assert [%{summary: summary}] = path.revisions
      assert summary =~ "added"
      assert path.steps |> Enum.map(& &1.position) |> Enum.uniq() |> length() == length(path.steps)

      %{diff: after_diff} = Planning.path_changes(path, profile, Planning.gap_analysis(profile, tree), tree)
      assert PathDiff.empty?(after_diff)
    end

    test "sessions: one at a time, stop logs rounded-up minutes, capped; cancel logs nothing", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      [first, second | _] = path.steps
      t0 = ~U[2026-12-07 08:00:00Z]

      assert {:ok, _} = Planning.start_session(path, first.id, t0)
      assert {:error, :already_running} = Planning.start_session(path, second.id, t0)
      assert {:ok, %{minutes: 21}} = Planning.stop_session(path, DateTime.shift(t0, second: 20 * 60 + 5))
      assert {:error, :not_running} = Planning.stop_session(path, t0)

      {:ok, _} = Planning.start_session(path, first.id, t0)
      assert {:ok, %{minutes: 240}} = Planning.stop_session(path, DateTime.shift(t0, hour: 10))

      {:ok, _} = Planning.start_session(path, first.id, t0)
      :ok = Planning.cancel_session(path)
      assert Planning.running_session(path) == nil

      path = Planning.active_path(profile)
      assert Enum.find(path.steps, &(&1.id == first.id)).logged_minutes == 261
      assert Planning.progress(path, profile).done_minutes > 0
    end

    test "learn by building starts with the language the other gaps build on", %{profile: _profile} do
      {:ok, learner} = Profiles.create_profile(%{name: "New to Elixir"})
      {:ok, _goal} = Profiles.create_goal_from_template(learner, "elixir_backend")
      learner = Profiles.get_profile!(learner.id)
      tree = Catalog.tree()
      %{plans: plans} = Planning.preview_plans(learner, Planning.gap_analysis(learner, tree), tree)

      for strategy <- [:project, :fastest] do
        [first | _] = Enum.find(plans, &(&1.strategy == strategy)).steps
        assert first.title =~ "Elixir", "#{strategy} starts with #{first.title}"
      end
    end

    test "sessions: a timer left running asks; the learner's minutes count, within limits", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      [first | _] = path.steps
      t0 = ~U[2026-12-07 08:00:00Z]

      {:ok, session} = Planning.start_session(path, first.id, t0)
      refute Planning.overran?(session, DateTime.shift(t0, hour: 4))
      assert Planning.overran?(session, DateTime.shift(t0, hour: 4, minute: 1))

      later = DateTime.shift(t0, hour: 30)
      assert {:error, :invalid_minutes} = Planning.stop_session(path, later, 0)
      assert {:error, :invalid_minutes} = Planning.stop_session(path, later, 241)
      assert {:ok, %{minutes: 45}} = Planning.stop_session(path, later, 45)
      assert Enum.find(Planning.active_path(profile).steps, &(&1.id == first.id)).logged_minutes == 45
    end

    test "sessions: two tabs stopping the same session log its time once", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      [first | _] = path.steps
      t0 = ~U[2026-12-07 08:00:00Z]
      {:ok, _} = Planning.start_session(path, first.id, t0)

      # Both tabs loaded the running session before either stopped it.
      parent = self()

      for_result =
        for _tab <- 1..2 do
          Task.async(fn ->
            Sandbox.allow(SkillPath.Repo, parent, self())
            Planning.stop_session(path, DateTime.shift(t0, minute: 30))
          end)
        end

      results = Task.await_many(for_result)

      assert Enum.count(results, &match?({:ok, %{minutes: 30}}, &1)) == 1
      assert Enum.count(results, &(&1 == {:error, :not_running})) == 1
      assert Enum.find(Planning.active_path(profile).steps, &(&1.id == first.id)).logged_minutes == 30
    end

    test "log time: within limits, only on steps left to do", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      [first | _] = path.steps

      assert {:ok, %{minutes: 30}} = Planning.log_minutes(path, first.id, 30)
      assert {:error, :invalid_minutes} = Planning.log_minutes(path, first.id, 0)
      assert {:error, :invalid_minutes} = Planning.log_minutes(path, first.id, 999)
      assert %{sessions: 1, minutes: 30} = Planning.week_summary(path)

      {:ok, _} = Planning.complete_step(profile, path, first.id, nil)
      path = Planning.active_path(profile)
      assert {:error, :finished} = Planning.log_minutes(path, first.id, 10)
    end

    test "pause stops the timer and blocks sessions; resume adds the paused days", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest, nil, ~D[2026-11-01])
      [first | _] = path.steps

      {:ok, _} = Planning.start_session(path, first.id)
      {:ok, path} = Planning.pause_path(path, ~D[2026-11-10])
      assert Planning.running_session(path) == nil
      assert {:error, :paused} = Planning.start_session(path, first.id)
      assert {:error, :already_paused} = Planning.pause_path(path)

      {:ok, path} = Planning.resume_path(path, ~D[2026-11-20])
      assert %{paused_on: nil, paused_days: 10} = path
      assert {:error, :not_paused} = Planning.resume_path(path)
    end

    test "deleting a step renumbers the rest and keeps it out of re-plans", %{profile: profile} do
      tree = Catalog.tree()
      gaps = Planning.gap_analysis(profile, tree)
      %{plans: [fastest | _]} = Planning.preview_plans(profile, gaps, tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      [first | rest] = path.steps
      {:ok, _} = Planning.log_minutes(path, first.id, 30)

      {:ok, path} = Planning.delete_step(path, first.id)
      assert Enum.map(path.steps, & &1.position) == Enum.to_list(1..length(rest))
      assert Planning.step_sessions(path, first.id) == []
      assert %{diff: diff} = Planning.path_changes(path, profile, gaps, tree)
      assert PathDiff.empty?(diff)
    end

    test "editing a step validates title and estimate", %{profile: profile} do
      tree = Catalog.tree()
      %{plans: [fastest | _]} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
      {:ok, path} = Planning.start_path(profile, fastest)
      [first | _] = path.steps

      assert {:ok, %{title: "Mine", minutes: 60}} = Planning.update_step(path, first.id, %{title: "Mine", minutes: 60})
      assert {:error, %Ecto.Changeset{}} = Planning.update_step(path, first.id, %{minutes: 0})
      assert {:error, :not_found} = Planning.update_step(path, -1, %{title: "X"})
    end
  end
end
