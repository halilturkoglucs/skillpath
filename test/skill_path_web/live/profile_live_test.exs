defmodule SkillPathWeb.ProfileLiveTest do
  use SkillPathWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias SkillPath.Catalog
  alias SkillPath.Profiles

  setup do
    Catalog.seed!()
    :ok
  end

  test "creates a profile from just a name and opens its setup", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profiles")
    refute has_element?(view, "#profile-form #time-inputs")

    assert {:error, {:live_redirect, %{to: "/profiles/" <> rest}}} =
             view |> form("#profile-form", profile: %{name: "Ada"}) |> render_submit()

    assert rest =~ "/welcome"
  end

  test "a blank name is refused", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profiles")
    assert view |> form("#profile-form", profile: %{name: " "}) |> render_submit() =~ "can&#39;t be blank"
  end

  test "profiles: delete one after confirming, and bulk delete", %{conn: conn} do
    {:ok, a} = Profiles.create_profile(%{name: "Ada"})
    {:ok, _b} = Profiles.create_profile(%{name: "Grace"})
    {:ok, _c} = Profiles.create_profile(%{name: "Linus"})
    {:ok, view, _html} = live(conn, ~p"/profiles")

    view |> element("#delete-profile-#{a.id}") |> render_click()
    assert has_element?(view, "#confirm-modal", "Ada")
    view |> form("#confirm-form") |> render_submit()
    refute has_element?(view, "#delete-profile-#{a.id}")

    view |> element("#select-all-profiles") |> render_click()
    view |> element("#bulk-delete-profiles") |> render_click()
    assert has_element?(view, "#confirm-modal", "Delete 2 profiles?")
    view |> form("#confirm-form") |> render_submit()
    assert Profiles.list_profiles() == []
  end

  describe "profile page" do
    setup %{conn: conn} do
      {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      %{view: view, profile: profile}
    end

    test "searches by alias and adds a skill at the chosen level", %{view: view} do
      html = view |> form("#skill-search", q: "postgres", level: "advanced") |> render_change()
      assert html =~ "PostgreSQL"
      refute has_element?(view, "#add-custom-skill")

      view |> element("#add-skill-14") |> render_click()
      assert has_element?(view, ~s(#level-form-14 option[selected][value="advanced"]))
    end

    test "offers a new custom skill when nothing matches, and escapes it", %{view: view} do
      view |> form("#skill-search", q: "Gleam", level: "beginner") |> render_change()
      view |> element("#add-custom-skill") |> render_click()
      assert render(view) =~ "Gleam"

      view |> form("#skill-search", q: "<b>x</b>", level: "beginner") |> render_change()
      view |> element("#add-custom-skill") |> render_click()
      refute render(view) =~ "<b>x</b>"
    end

    test "the Add button adds the best match, or a new skill when nothing matches", %{view: view} do
      view |> form("#skill-search", q: "postgres", level: "advanced") |> render_submit()
      assert has_element?(view, ~s(#level-form-14 option[selected][value="advanced"]))

      view |> form("#skill-search", q: "postgres", level: "beginner") |> render_submit()
      assert has_element?(view, ~s(#level-form-14 option[selected][value="advanced"]))

      view |> form("#skill-search", q: "Zig", level: "beginner") |> render_submit()
      assert has_element?(view, "#profile-skills", "Zig")
    end

    test "ignores an unknown level without crashing", %{view: view} do
      # Sent as a raw event, as a tampered client would, bypassing the form's options.
      assert render_change(view, "search_skill", %{"q" => "react", "level" => "nonexistent_level"}) =~ "React.js"
    end

    test "adds two template goals and shows the combined goal", %{view: view} do
      open_tab(view, "goals")
      view |> form("#template-goal-form", template: "elixir_backend") |> render_submit()
      view |> form("#template-goal-form", template: "liveview_fullstack") |> render_submit()

      assert has_element?(view, "#plan-goal-card", "2 goals merged")
      assert has_element?(view, "#goals-card", "Ship a Phoenix LiveView product")
    end

    test "saves preferences", %{view: view, profile: profile} do
      view
      |> form("#preferences-form", profile: %{preferences: %{depth: 90, weak_spots: ["", "testing"], notes: "fast"}})
      |> render_submit()

      assert %{depth: 90, weak_spots: ["testing"], notes: "fast"} = Profiles.get_profile!(profile.id).preferences
    end

    test "gap analysis: shows gaps, removes one, restores it and adds a skill by alias", %{view: view} do
      add_goal(view, "devops")
      open_tab(view, "gaps")
      assert has_element?(view, "#gap-table", "Kubernetes")

      kubernetes = Catalog.match_name(Catalog.list_skills(), "Kubernetes")
      view |> element("#gap-#{kubernetes.id} button[phx-value-action=exclude_gap]") |> render_click()
      assert has_element?(view, "#confirm-modal", "Kubernetes")
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#gap-table", "Kubernetes")
      assert has_element?(view, "#excluded-list", "Kubernetes")

      view |> element("#excluded-list button", "Kubernetes") |> render_click()
      assert has_element?(view, "#gap-table", "Kubernetes")

      view |> form("#add-gap-form", name: "postgres", level: "advanced") |> render_submit()
      assert has_element?(view, "#gap-table", "PostgreSQL")
      assert has_element?(view, "#gap-table", "Added by you")
    end

    test "gap analysis: an unknown skill name shows an error", %{view: view} do
      open_tab(view, "gaps")
      assert view |> form("#add-gap-form", name: "COBOL", level: "beginner") |> render_submit() =~ "No skill named"
    end

    test "learning path: compares plans, starts one and shows it", %{view: view} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      assert has_element?(view, "#plan-options #plan-project")
      assert has_element?(view, "#recommendation", "Recommended for you")
      assert has_element?(view, "#feasibility", "Fastest to job-ready")
      assert has_element?(view, "#plan-fit-foundations")

      # Another plan: the box compares it with the recommended one and offers the way back.
      view |> element("#plan-foundations") |> render_click()
      assert has_element?(view, "#plan-preview", "Foundations first: first steps")
      assert has_element?(view, "#recommendation", "than Fastest to job-ready")
      assert has_element?(view, "#feasibility", "Foundations first")
      view |> element("#view-recommended") |> render_click()
      assert has_element?(view, "#plan-preview", "Fastest to job-ready: first steps")
      view |> element("#plan-foundations") |> render_click()

      view |> element("#start-path") |> render_click()
      assert has_element?(view, "#active-path", "Your path: Foundations first")
      assert has_element?(view, "#plan-foundations[aria-pressed=true]")
      assert has_element?(view, "#current-foundations", "Your path")
      assert has_element?(view, "#switch-plans summary", "Compare or switch plans")
      # Inside the collapse the plans sit flat: no second card or title.
      assert has_element?(view, "#switch-plans #plan-options")
      refute has_element?(view, "#switch-plans #plans-title")
      refute has_element?(view, "#switch-plans .card")
    end

    test "learning path: a tampered strategy falls back safely", %{view: view} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      assert render_click(view, "select_strategy", %{"strategy" => "nope"}) =~ "Choose your learning path"
    end

    test "tabs: summary tiles link to each tab and an unknown tab falls back", %{view: view, profile: profile} do
      assert has_element?(view, "#tab-profile[aria-current=page]")
      assert has_element?(view, "#summary-tiles #tile-gaps")
      view |> element("#tile-goals") |> render_click()
      assert_patch(view, ~p"/profiles/#{profile}?tab=goals")
      assert has_element?(view, "#tab-panel-goals")

      render_patch(view, ~p"/profiles/#{profile}?tab=../../etc")
      assert has_element?(view, "#tab-panel-profile")
    end

    test "gap analysis: groups by area, prerequisites first, and shows dependencies", %{view: view} do
      add_goal(view, "elixir_backend")
      open_tab(view, "gaps")

      elixir = Catalog.match_name(Catalog.list_skills(), "Elixir")
      phoenix = Catalog.match_name(Catalog.list_skills(), "Phoenix")
      assert has_element?(view, "#gap-group-#{elixir.id} #gap-#{phoenix.id}")

      view |> element("#select-gap-#{phoenix.id}") |> render_click()
      assert has_element?(view, "#gap-context #gap-chain", "Elixir")
      assert has_element?(view, "#select-gap-#{phoenix.id}[aria-expanded=true]")

      view |> element("#select-gap-#{phoenix.id}") |> render_click()
      refute has_element?(view, "#gap-context")
      assert render_click(view, "select_gap", %{"id" => "x"}) =~ "Gap analysis"
    end

    test "learning path: warns when the time is unrealistic and applies the suggestion", %{view: view} do
      for template <- ~w(elixir_backend rust_systems devops), do: add_goal(view, template)
      open_tab(view, "path")

      assert has_element?(view, "#feasibility[role=alert]")
      view |> element("#apply-minutes") |> render_click()
      assert has_element?(view, "#feasibility[role=status]", "Realistic")
    end

    test "learning path: the active path follows a change of daily minutes", %{conn: conn, view: view, profile: profile} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()

      {:ok, _} = Profiles.update_profile(profile, %{minutes_per_day: profile.minutes_per_day + 30})
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}?tab=path")
      assert has_element?(view, "#path-rescheduled")
      assert has_element?(view, "#path-stats", "Sessions of #{profile.minutes_per_day + 30} min")
    end

    test "progress: done, already known, undo, drift and re-plan after a goal change", %{view: view, profile: profile} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()
      assert has_element?(view, "#drift", "Just started")

      [first, second | _] = SkillPath.Planning.active_path(profile).steps
      assert has_element?(view, "#next-step", first.title)

      view |> element("#today-complete") |> render_click()
      assert has_element?(view, "#confirm-modal", "Mark the whole step done?")
      assert has_element?(view, "#confirm-input input[name=minutes][value='#{first.minutes}']")
      view |> form("#confirm-form") |> render_submit(%{minutes: "90"})
      assert has_element?(view, "#next-step", second.title)
      assert has_element?(view, "#active-steps", "took 1 h 30 min")
      view |> element("#select-step-#{first.id}") |> render_click()
      assert has_element?(view, "#pane-reopen")

      view |> element("#today-know") |> render_click()
      assert has_element?(view, "#active-steps", "Already known")
      view |> element("#select-step-#{second.id}") |> render_click()
      view |> element("#pane-reopen") |> render_click()
      assert has_element?(view, "#next-step", second.title)

      # Started a month ago with one step done: behind schedule.
      view |> form("#start-date-form", started_on: Date.to_iso8601(Date.add(Date.utc_today(), -30))) |> render_submit()
      assert has_element?(view, "#drift[role=alert]", "behind")

      # A new goal changes the gaps: the path offers to re-plan.
      add_goal(view, "rust_systems")
      open_tab(view, "path")
      assert has_element?(view, "#path-changes", "new")

      # Asking for advice explains the change and the pace, with actions to take (AI offline: rules).
      view |> element("#explain-path") |> render_click()
      render_async(view)
      assert has_element?(view, "#path-advice", "goals or skills changed")
      assert has_element?(view, "#path-advice", "behind")
      assert has_element?(view, "#advice-status-fallback")
      view |> element("#advice-replan") |> render_click()
      assert has_element?(view, "#confirm-modal", "Update your path?")
      view |> element("#confirm-cancel") |> render_click()

      view |> element("#replan") |> render_click()
      assert has_element?(view, "#confirm-modal", "Update your path?")
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#path-changes")
      refute has_element?(view, "#path-advice"), "advice about the old path is cleared"
      assert has_element?(view, "#path-revisions", "Path changes (1)")
      assert has_element?(view, "#active-steps", "took 1 h 30 min")
    end

    test "step pane: sessions with notes and early stops, edit and delete a session", %{view: view, profile: profile} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()
      path = SkillPath.Planning.active_path(profile)
      [first | _] = path.steps

      assert has_element?(view, "#step-pane", first.title)
      assert has_element?(view, "#step-pane", "No time logged")

      # A timed session stopped after 5 of 20 minutes, with a note.
      view |> element("#start-session") |> render_click()
      five_minutes_ago = DateTime.utc_now() |> DateTime.shift(minute: -5) |> DateTime.truncate(:second)
      SkillPath.Repo.update_all(SkillPath.Planning.StudySession, set: [started_at: five_minutes_ago])
      view |> form("#session-note-form", note: "Read the intro") |> render_change()
      view |> element("#stop-session") |> render_click()
      assert has_element?(view, "#step-sessions", "stopped early")
      assert has_element?(view, "#step-sessions", "Read the intro")
      assert has_element?(view, "#pane-meter", "done of about")

      view |> element("#pane-log") |> render_click()
      view |> form("#pane-log-form", note: "Exercises") |> render_submit(%{minutes: "15"})
      assert has_element?(view, "#step-sessions", "logged by hand")
      [hand, timed] = SkillPath.Planning.step_sessions(path, first.id)

      view |> element("#edit-note-#{timed.id}") |> render_click()
      view |> form("#session-note-edit", note: "Read the intro twice") |> render_submit()
      assert has_element?(view, "#session-#{timed.id}", "twice")

      view |> element("#delete-session-#{hand.id}") |> render_click()
      assert has_element?(view, "#confirm-modal", "Delete this session?")
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#session-#{hand.id}")

      assert Enum.find(SkillPath.Planning.active_path(profile).steps, &(&1.id == first.id)).logged_minutes ==
               timed.minutes
    end

    test "step pane: edit a step and delete one for good", %{view: view, profile: profile} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()
      [first, second | _] = SkillPath.Planning.active_path(profile).steps

      view |> element("#edit-step") |> render_click()
      view |> form("#step-edit-form", step: %{title: ""}) |> render_change()
      assert has_element?(view, "#step-edit-form", "can't be blank")
      view |> form("#step-edit-form", step: %{title: "My own title"}) |> render_submit(%{step: %{minutes: "45"}})
      assert has_element?(view, "#active-steps", "My own title")

      view |> element("#delete-step") |> render_click()
      assert has_element?(view, "#confirm-modal", "Delete this step?")
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#select-step-#{first.id}")
      assert has_element?(view, "#next-step", second.title)
      # The re-plan does not bring the deleted step back.
      refute has_element?(view, "#path-changes")
    end

    test "goals: mark complete warns about unfinished steps; reopen", %{view: view, profile: profile} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()
      [goal] = Profiles.get_profile!(profile.id).goals

      open_tab(view, "goals")
      view |> element("#complete-goal-#{goal.id}") |> render_click()
      assert has_element?(view, "#confirm-modal", "Not everything is done yet")
      assert has_element?(view, "#confirm-modal", "Unfinished step")
      view |> form("#confirm-form") |> render_submit()
      assert has_element?(view, "#goal-completed-#{goal.id}")

      open_tab(view, "path")
      assert has_element?(view, "#path-changes")

      open_tab(view, "goals")
      view |> element("#reopen-goal-#{goal.id}") |> render_click()
      refute has_element?(view, "#goal-completed-#{goal.id}")
    end

    test "step coach: a study plan for the step, rule-based when no AI answers", %{view: view} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()

      view |> element("#coach-step") |> render_click()
      render_async(view)
      assert has_element?(view, "#study-plan-body li")
      assert has_element?(view, "#coach-status", "Rule-based")
      assert has_element?(view, "#coach-status-fallback", "This is the rule-based version")
      assert has_element?(view, "#coach-status-retry")
      assert has_element?(view, "#coach-step-again")
    end

    test "today card shows above the other tabs once a path runs", %{view: view} do
      add_goal(view, "elixir_backend")
      refute has_element?(view, "#today")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()
      open_tab(view, "profile")
      assert has_element?(view, "#today #start-session")
      assert has_element?(view, "#today-open-path")
    end

    test "progress: start and stop a session, log time, discard, pause and resume", %{view: view} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()
      assert has_element?(view, "#path-status", "Not started")
      assert has_element?(view, "#how-it-works[open]")

      view |> element("#start-session") |> render_click()
      assert has_element?(view, "#today", "Session running")
      assert has_element?(view, "#path-status", "In progress")
      assert has_element?(view, "[phx-hook='SkillPathWeb.TodayComponents.SessionTimer']")
      view |> element("#stop-session") |> render_click()
      assert has_element?(view, "#today", "done of about")
      assert has_element?(view, "#path-status", "In progress")

      view |> element("#open-log") |> render_click()
      view |> form("#log-form") |> render_submit(%{minutes: "25"})
      assert has_element?(view, "#week-summary", "2 sessions")

      view |> element("#start-session") |> render_click()
      view |> element("#cancel-session") |> render_click()
      assert has_element?(view, "#confirm-modal", "Discard this session?")
      view |> form("#confirm-form") |> render_submit()
      assert has_element?(view, "#start-session")

      view |> element("#pause-path") |> render_click()
      assert has_element?(view, "#path-status", "Paused")
      assert has_element?(view, "#resume-path")
      refute has_element?(view, "#start-session")
      view |> element("#resume-path") |> render_click()
      assert has_element?(view, "#start-session")
    end

    test "progress: tampered step ids and minutes are refused", %{view: view} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      view |> element("#start-path") |> render_click()

      render_click(view, "know_step", %{"id" => "999999"})
      render_click(view, "start_session", %{"id" => "999999"})
      refute has_element?(view, "#stop-session")
      assert render_submit(view, "log_minutes", %{"step_id" => "999999", "minutes" => "10"}) =~ "Log between"
      render_click(view, "ask_confirm", %{"action" => "complete_step", "id" => "999999"})
      render_click(view, "ask_confirm", %{"action" => "delete_step", "id" => "999999"})
      render_click(view, "ask_confirm", %{"action" => "delete_session", "id" => "999999"})
      refute has_element?(view, "#confirm-modal")
      render_click(view, "edit_session_note", %{"id" => "999999"})
      refute has_element?(view, "#session-note-edit")
      assert render_click(view, "ask_confirm", %{"action" => "replan"}) =~ "Your path"
      refute has_element?(view, "#confirm-modal")
    end

    test "deletes ask first; cancel keeps the goal, confirm deletes it", %{view: view, profile: profile} do
      add_goal(view, "devops")
      [goal] = Profiles.get_profile!(profile.id).goals

      view |> element("#delete-goal-#{goal.id}") |> render_click()
      assert has_element?(view, "#confirm-modal[role=dialog][aria-modal=true]", "Delete this goal?")
      view |> element("#confirm-cancel") |> render_click()
      refute has_element?(view, "#confirm-modal")
      assert has_element?(view, "#goal-#{goal.id}")

      view |> element("#delete-goal-#{goal.id}") |> render_click()
      render_keydown(view, "cancel_confirm", %{"key" => "Escape"})
      refute has_element?(view, "#confirm-modal")

      view |> element("#delete-goal-#{goal.id}") |> render_click()
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#goal-#{goal.id}")
    end

    test "bulk: select gaps and remove them together", %{view: view} do
      add_goal(view, "devops")
      open_tab(view, "gaps")
      view |> element("#select-all-gaps") |> render_click()
      assert has_element?(view, "#bulk-gaps")

      view |> element("#bulk-exclude-gaps") |> render_click()
      assert has_element?(view, "#confirm-modal", "from your gaps?")
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#gap-table")
      assert has_element?(view, "#excluded-list")
    end

    test "bulk: select skills and remove them; a tampered id is ignored", %{view: view} do
      for q <- ["elixir", "docker"] do
        render_change(view, "search_skill", %{"q" => q, "level" => "beginner"})
        view |> element("#skill-results button", ~r/^\s*#{String.capitalize(q)}/i) |> render_click()
      end

      view |> element("#select-all-skills") |> render_click()
      render_click(view, "toggle_select", %{"list" => "skills", "id" => "999999"})
      view |> element("#bulk-remove-skills") |> render_click()
      assert has_element?(view, "#confirm-modal", "Remove 2 skills")
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#profile-skills")
    end

    test "goals: edit title and targets; suggestions come from the goal's words", %{view: view} do
      open_tab(view, "goals")

      view
      |> form("#custom-goal-form", goal: %{kind: "project", title: "Senior Rust service with Docker"})
      |> render_change()

      assert has_element?(view, "#custom-goal-suggestions", "Rust")

      view
      |> form("#custom-goal-form", goal: %{kind: "project", title: "Senior Rust service with Docker"})
      |> render_submit()

      assert has_element?(view, "#goal-editor #goal-targets", "Rust")
      assert has_element?(view, "#goal-editor #goal-targets", "Docker")

      view |> form("#add-goal-target-form", name: "kubernetes", level: "beginner") |> render_submit()
      assert has_element?(view, "#goal-targets", "Kubernetes")

      view |> form("#goal-edit-form", goal: %{title: "Rust platform work"}) |> render_submit()
      assert has_element?(view, "#goals-card", "Rust platform work")

      rust = Catalog.match_name(Catalog.list_skills(), "Rust")
      view |> element("#goal-target-#{rust.id} button") |> render_click()
      view |> form("#confirm-form") |> render_submit()
      refute has_element?(view, "#goal-target-#{rust.id}")
    end

    test "gaps explain each reason in words and goal chips name the goal", %{view: view} do
      add_goal(view, "devops")
      open_tab(view, "gaps")
      assert has_element?(view, "#gap-table", "Not in your profile yet. Your goal needs it at")
      refute has_element?(view, "#gap-table", "G1")
      assert has_element?(view, "#gap-table .tooltip[data-tip]")
    end
  end

  describe "assistant box" do
    setup %{conn: conn} do
      {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
      {:ok, _goal} = Profiles.create_goal_from_template(profile, "elixir_backend")
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      %{view: view, profile: profile}
    end

    defp ask(view, section, text) do
      view |> form("#assistant-form", assistant: %{section: section, text: text}) |> render_submit()
      render_async(view)
    end

    test "rules read the command; the learner ticks and applies", %{view: view, profile: profile} do
      open_tab(view, "goals")
      ask(view, "goals", "add kubernetes as beginner, and fly to the moon")

      assert has_element?(view, "#assistant-proposal", "Kubernetes")
      assert has_element?(view, "#assistant-rejected", "fly to the moon")
      assert has_element?(view, "#assistant-status-fallback")

      view |> form("#assistant-apply-form", %{"section" => "goals", "pick" => ["0"]}) |> render_submit()
      assert has_element?(view, "#flash-info", "1 change")
      refute has_element?(view, "#assistant-proposal")
      [goal] = Profiles.get_profile!(profile.id).goals
      assert Enum.any?(goal.targets, &(&1.skill_id == Catalog.match_name(Catalog.list_skills(), "Kubernetes").id))
    end

    test "removals start unticked; a tampered pick index is ignored", %{view: view, profile: profile} do
      docker = Catalog.match_name(Catalog.list_skills(), "Docker")
      {:ok, _} = Profiles.put_skill(profile, %{skill_id: docker.id, level: :beginner})
      ask(view, "profile", "add rust, remove docker")
      assert has_element?(view, "#assistant-pick-0[checked]")
      refute has_element?(view, "#assistant-pick-1[checked]")

      render_submit(view, "assistant_apply", %{"section" => "profile", "pick" => ["0", "99", "x", "-1"]})
      names = Enum.map(Profiles.get_profile!(profile.id).skills, & &1.skill.name)
      assert Enum.sort(names) == ["Docker", "Rust"]
    end

    test "edge case: empty text does nothing", %{view: view} do
      ask(view, "profile", "   ")
      refute has_element?(view, "#assistant-status")
    end

    test "edge case: an unknown section from the client is ignored", %{view: view} do
      render_submit(view, "assistant", %{"assistant" => %{"section" => "admin", "text" => "add rust"}})
      refute has_element?(view, "#assistant-status")
    end
  end

  defp open_tab(view, tab), do: view |> element("#tab-#{tab}") |> render_click()

  defp add_goal(view, template) do
    open_tab(view, "goals")
    view |> form("#template-goal-form", template: template) |> render_submit()
  end

  describe "getting started" do
    test "a new profile shows what to do first, each with a link", %{conn: conn} do
      {:ok, profile} = Profiles.create_profile(%{name: "Nova"})
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      assert has_element?(view, "#getting-started", "0 of 5 done")
      assert has_element?(view, "#checklist-skills a[href='/profiles/#{profile.id}/sources']")
      assert has_element?(view, "#checklist-goal a[href='/profiles/#{profile.id}?tab=goals']")
    end

    test "steps tick off as they are done", %{conn: conn} do
      {:ok, profile} = Profiles.create_profile(%{name: "Nova", home_stacks: ["Go"]})
      {:ok, _} = Profiles.put_skill(profile, %{skill_id: hd(Catalog.list_skills()).id, level: :beginner})
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      assert has_element?(view, "#getting-started", "2 of 5 done")
      assert has_element?(view, "#checklist-basics[data-done]")
    end
  end
end
