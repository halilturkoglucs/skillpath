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
      view |> form("#template-goal-form", template: "devops") |> render_submit()
      assert has_element?(view, "#gap-table", "Kubernetes")

      kubernetes = Catalog.match_name(Catalog.list_skills(), "Kubernetes")
      view |> element("#gap-#{kubernetes.id} button") |> render_click()
      refute has_element?(view, "#gap-table", "Kubernetes")
      assert has_element?(view, "#excluded-list", "Kubernetes")

      view |> element("#excluded-list button", "Kubernetes") |> render_click()
      assert has_element?(view, "#gap-table", "Kubernetes")

      view |> form("#add-gap-form", name: "postgres", level: "advanced") |> render_submit()
      assert has_element?(view, "#gap-table", "PostgreSQL")
      assert has_element?(view, "#gap-table", "added by you")
    end

    test "gap analysis: an unknown skill name shows an error", %{view: view} do
      assert view |> form("#add-gap-form", name: "COBOL", level: "beginner") |> render_submit() =~ "No skill named"
    end
  end
end
