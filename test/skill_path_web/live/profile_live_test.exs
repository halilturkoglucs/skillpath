defmodule SkillPathWeb.ProfileLiveTest do
  use SkillPathWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias SkillPath.Catalog
  alias SkillPath.Profiles

  setup do
    Catalog.seed!()
    :ok
  end

  test "creates a profile and opens it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profiles")

    assert {:error, {:live_redirect, %{to: "/profiles/" <> _}}} =
             view
             |> form("#profile-form",
               profile: %{name: "Ada", home_stacks: ["", "TypeScript (Node.js)", "Python"], minutes_per_day: 20}
             )
             |> render_submit()
  end

  test "profiles: delete one after confirming, and bulk delete", %{conn: conn} do
    {:ok, a} = Profiles.create_profile(%{name: "Ada"})
    {:ok, _b} = Profiles.create_profile(%{name: "Grace"})
    {:ok, _c} = Profiles.create_profile(%{name: "Linus"})
    {:ok, view, _html} = live(conn, ~p"/profiles")

    view |> element("#delete-profile-#{a.id}") |> render_click()
    assert has_element?(view, "#confirm-modal", "Ada")
    view |> element("#confirm-ok") |> render_click()
    refute has_element?(view, "#delete-profile-#{a.id}")

    view |> element("#select-all-profiles") |> render_click()
    view |> element("#bulk-delete-profiles") |> render_click()
    assert has_element?(view, "#confirm-modal", "Delete 2 profiles?")
    view |> element("#confirm-ok") |> render_click()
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
      view |> element("#confirm-ok") |> render_click()
      refute has_element?(view, "#gap-table", "Kubernetes")
      assert has_element?(view, "#excluded-list", "Kubernetes")

      view |> element("#excluded-list button", "Kubernetes") |> render_click()
      assert has_element?(view, "#gap-table", "Kubernetes")

      view |> form("#add-gap-form", name: "postgres", level: "advanced") |> render_submit()
      assert has_element?(view, "#gap-table", "PostgreSQL")
      assert has_element?(view, "#gap-table", "added by you")
    end

    test "gap analysis: an unknown skill name shows an error", %{view: view} do
      open_tab(view, "gaps")
      assert view |> form("#add-gap-form", name: "COBOL", level: "beginner") |> render_submit() =~ "No skill named"
    end

    test "learning path: compares plans, starts one and shows it", %{view: view} do
      add_goal(view, "elixir_backend")
      open_tab(view, "path")
      assert has_element?(view, "#plan-options #plan-project")
      assert has_element?(view, "#recommendation", "recommended")

      view |> element("#plan-foundations") |> render_click()
      assert has_element?(view, "#plan-preview", "Foundations first: first steps")

      view |> element("#start-path") |> render_click()
      assert has_element?(view, "#active-path", "Your path: Foundations first")
      assert has_element?(view, "#plans-card", "Compare or switch plans")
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

      view |> element("#complete-#{first.id}") |> render_click()
      view |> form("#complete-step-form", minutes: "90") |> render_submit()
      assert has_element?(view, "#next-step", second.title)
      assert has_element?(view, "#active-steps", "took 1 h 30 min")
      assert has_element?(view, "#reopen-#{first.id}")

      view |> element("#know-#{second.id}") |> render_click()
      assert has_element?(view, "#active-steps", "Already known")
      view |> element("#reopen-#{second.id}") |> render_click()
      assert has_element?(view, "#know-#{second.id}")

      # Started a month ago with one step done: behind schedule.
      view |> form("#start-date-form", started_on: Date.to_iso8601(Date.add(Date.utc_today(), -30))) |> render_submit()
      assert has_element?(view, "#drift[role=alert]", "behind")

      # A new goal changes the gaps: the path offers to re-plan.
      add_goal(view, "rust_systems")
      open_tab(view, "path")
      assert has_element?(view, "#path-changes", "new")
      view |> element("#replan") |> render_click()
      assert has_element?(view, "#confirm-modal", "Update your path?")
      view |> element("#confirm-ok") |> render_click()
      refute has_element?(view, "#path-changes")
      assert has_element?(view, "#path-revisions", "Path changes (1)")
      assert has_element?(view, "#reopen-#{first.id}")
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
      assert has_element?(view, "[phx-hook='SkillPathWeb.PathComponents.SessionTimer']")
      view |> element("#stop-session") |> render_click()
      assert has_element?(view, "#today", "logged of about")
      assert has_element?(view, "#path-status", "In progress")

      view |> element("#open-log") |> render_click()
      view |> form("#log-form", minutes: "25") |> render_submit()
      assert has_element?(view, "#week-summary", "2 sessions")

      view |> element("#start-session") |> render_click()
      view |> element("#cancel-session") |> render_click()
      assert has_element?(view, "#confirm-modal", "Discard this session?")
      view |> element("#confirm-ok") |> render_click()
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
      assert render_submit(view, "complete_step", %{"step_id" => "999999", "minutes" => "10"}) =~ "Could not save"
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
      view |> element("#confirm-ok") |> render_click()
      refute has_element?(view, "#goal-#{goal.id}")
    end

    test "bulk: select gaps and remove them together", %{view: view} do
      add_goal(view, "devops")
      open_tab(view, "gaps")
      view |> element("#select-all-gaps") |> render_click()
      assert has_element?(view, "#bulk-gaps")

      view |> element("#bulk-exclude-gaps") |> render_click()
      assert has_element?(view, "#confirm-modal", "from your gaps?")
      view |> element("#confirm-ok") |> render_click()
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
      view |> element("#confirm-ok") |> render_click()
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
      view |> element("#confirm-ok") |> render_click()
      refute has_element?(view, "#goal-target-#{rust.id}")
    end

    test "gaps explain each reason in words and goal badges carry the full title", %{view: view} do
      add_goal(view, "devops")
      open_tab(view, "gaps")
      assert has_element?(view, "#gap-table", "Not in your profile yet. Your goal needs it at")
      assert has_element?(view, "#gap-goal-key", "G1")
      assert has_element?(view, "#gap-table .tooltip[data-tip]")
    end
  end

  defp open_tab(view, tab), do: view |> element("#tab-#{tab}") |> render_click()

  defp add_goal(view, template) do
    open_tab(view, "goals")
    view |> form("#template-goal-form", template: template) |> render_submit()
  end
end
