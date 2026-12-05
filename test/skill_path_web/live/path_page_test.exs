defmodule SkillPathWeb.PathPageTest do
  @moduledoc "Problems found in a browser walkthrough of the path tab, goals tab and AI page."
  use SkillPathWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias SkillPath.AI.Jobs
  alias SkillPath.Catalog
  alias SkillPath.Planning
  alias SkillPath.Profiles
  alias SkillPathWeb.AILive

  setup %{conn: conn} do
    Catalog.seed!()
    {:ok, profile} = Profiles.create_profile(%{name: "Ada", minutes_per_day: 45, days_per_week: 5})
    {:ok, _goal} = Profiles.create_goal_from_template(profile, "elixir_backend")
    profile = Profiles.get_profile!(profile.id)
    tree = Catalog.tree()
    %{plans: plans} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
    {:ok, path} = Planning.start_path(profile, Enum.find(plans, &(&1.strategy == :project)))
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}?tab=path")
    %{view: view, profile: profile, path: path}
  end

  test "Studied shows the time logged, not the estimate of finished steps", %{view: view, path: path} do
    log(view, path, 61)
    view |> element("#today-complete") |> render_click()
    # The minutes come from the confirm dialog's slider, a hidden input the hook sets.
    render_submit(view, "confirm", %{"minutes" => "61"})

    assert view |> element("#stat-studied dd") |> render() =~ "1 h 1 min"
  end

  test "the flash after logging time reads like every other duration", %{view: view, path: path} do
    log(view, path, 60)
    assert render(view) =~ "Logged 1 h."
    refute render(view) =~ "Logged 60 min."
  end

  test "comparing plans offers no switch to the path already followed", %{view: view} do
    assert has_element?(view, "#plan-project[aria-pressed=true]")
    refute has_element?(view, "#start-path")
    assert has_element?(view, "#plan-preview", "You follow this path")

    view |> element("#plan-fastest") |> render_click()
    assert has_element?(view, "#start-path", "Switch to this path")
  end

  test "the re-plan confirmation lists steps without a second marker", %{profile: profile} do
    {:ok, _goal} = Profiles.create_goal_from_template(profile, "rust_systems")
    {:ok, view, _html} = live(build_conn(), ~p"/profiles/#{profile}?tab=path")
    view |> element("#replan") |> render_click()

    items = view |> element("#confirm-modal ul") |> render()
    refute items =~ ~r/<li[^>]*>\s*[+−]/
    assert items =~ "New:"
  end

  test "the gaps link on the goals tab speaks of every open goal", %{view: view, profile: profile} do
    view |> element("#tab-goals") |> render_click()
    assert has_element?(view, "#tab-panel-goals", "skills to learn for your goal.")

    {:ok, _goal} = Profiles.create_goal_from_template(profile, "rust_systems")
    {:ok, view, _html} = live(build_conn(), ~p"/profiles/#{profile}?tab=goals")
    assert has_element?(view, "#tab-panel-goals", "skills to learn for your 2 goals.")
  end

  test "every AI job has a plain name on the AI page" do
    jobs = [Jobs.Command, Jobs.DraftProfile, Jobs.FollowUp, Jobs.GoalTargets, Jobs.PathAdvice, Jobs.StepCoach]
    for job <- jobs, do: refute(AILive.job_label(job.name()) == job.name(), "#{job.name()} has no plain name")
  end

  test "a timer left running asks how long the learner studied", %{conn: conn, profile: profile, path: path} do
    step = hd(path.steps)
    {:ok, _} = Planning.start_session(path, step.id, DateTime.shift(DateTime.utc_now(), hour: -5))
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}?tab=path")

    view |> element("#stop-session") |> render_click()
    assert has_element?(view, "#confirm-modal", "Still studying?")

    render_submit(view, "confirm", %{"minutes" => "50"})
    assert render(view) =~ "Logged 50 min."
    assert view |> element("#stat-studied dd") |> render() =~ "50 min"
  end

  test "a change in one tab shows in another tab of the same profile", %{
    conn: conn,
    view: view,
    profile: profile,
    path: path
  } do
    {:ok, other, _html} = live(conn, ~p"/profiles/#{profile}?tab=path")
    log(view, path, 60)
    assert other |> element("#stat-studied dd") |> render() =~ "1 h"
  end

  test "today follows the learner's clock", %{conn: conn, profile: profile} do
    conn = put_connect_params(conn, %{"utc_offset" => 14 * 60})
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}?tab=path")
    today = SkillPathWeb.LocalTime.today(14 * 60)
    assert has_element?(view, ~s(#path-started-on[max="#{Date.to_iso8601(today)}"]))
  end

  # The log form's minutes come from a slider hook, so the event is sent as the hook would.
  defp log(view, path, minutes) do
    step = hd(path.steps)
    render_submit(view, "log_minutes", %{"step_id" => to_string(step.id), "minutes" => to_string(minutes)})
  end
end
