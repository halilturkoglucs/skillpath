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
      view |> element("#gap-#{kubernetes.id} button[phx-click=exclude_gap]") |> render_click()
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
  end

  defp open_tab(view, tab), do: view |> element("#tab-#{tab}") |> render_click()

  defp add_goal(view, template) do
    open_tab(view, "goals")
    view |> form("#template-goal-form", template: template) |> render_submit()
  end
end
