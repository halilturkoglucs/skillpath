defmodule SkillPathWeb.E2E.ProgressTest do
  @moduledoc """
  Capability 4 in a real browser, including what LiveView tests cannot
  reach: the session timer and the duration sliders are JavaScript hooks,
  and times show in the browser's own clock (Tokyo here, UTC+9 all year).
  """
  use SkillPathWeb.FeatureCase

  alias SkillPath.Catalog
  alias SkillPath.Planning
  alias SkillPath.Planning.StudySession
  alias SkillPath.Profiles
  alias SkillPath.Repo
  alias SkillPathWeb.LocalTime

  @moduletag browser_context_opts: [timezone_id: "Asia/Tokyo"]
  @tokyo 9 * 60

  setup do
    Catalog.seed!()
    {:ok, profile} = Profiles.create_profile(%{name: "Ada", minutes_per_day: 45, days_per_week: 5})
    {:ok, _goal} = Profiles.create_goal_from_template(profile, "elixir_backend")
    profile = Profiles.get_profile!(profile.id)
    tree = Catalog.tree()
    %{plans: plans} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree)
    {:ok, path} = Planning.start_path(profile, Enum.find(plans, &(&1.strategy == :project)))
    %{profile: profile, path: path}
  end

  test "a timed session runs, stops and shows in the learner's clock", %{conn: conn, profile: profile} do
    conn =
      conn
      |> visit_live(~p"/profiles/#{profile}?tab=path")
      |> click_button("#start-session", "Start a 45 min session")
      |> assert_has("[data-role=elapsed]", text: "0:02")
      |> fill_in("Notes for this session (saved as you type)", with: "Read about HTTP verbs")
      |> click_button("#stop-session", "Stop and log time")
      |> assert_has("#flash-info", text: "Logged 1 min.")

    session = Repo.one!(StudySession)
    assert session.note == "Read about HTTP verbs"

    conn
    |> assert_has("#step-sessions", text: LocalTime.format(session.started_at, @tokyo, "%a %d %b, %H:%M"))
    |> assert_has("#step-sessions", text: "Read about HTTP verbs")
  end

  test "log time with the slider, then mark the step done; Studied shows the real time",
       %{conn: conn, profile: profile} do
    conn
    |> visit_live(~p"/profiles/#{profile}?tab=path")
    |> click_button("#open-log", "Log time")
    |> assert_has("#log-form-minutes [data-role=readout]", text: "45 min")
    |> press("#log-form-minutes-range", "End")
    |> assert_has("#log-form-minutes [data-role=readout]", text: "4 h")
    |> click_button("#log-form button", "Log")
    |> assert_has("#flash-info", text: "Logged 4 h.")
    |> assert_has("#stat-studied", text: "4 h")
    |> click_button("#today-complete", "Mark done")
    |> assert_has("#confirm-modal", text: "Mark the whole step done?")
    |> assert_has("#confirm-input [data-role=readout]", text: "4 h")
    |> click_button("#confirm-ok", "Mark step done")
    |> assert_has("#flash-info", text: "Done:")
    |> assert_has("#stat-studied", text: "4 h")
    |> refute_has("#stat-studied", text: "4 h 30 min")
  end

  test "pause and resume the path", %{conn: conn, profile: profile} do
    conn
    |> visit_live(~p"/profiles/#{profile}?tab=path")
    |> click_button("#pause-path", "Pause path")
    |> assert_has("#resume-path")
    |> refute_has("#start-session")
    |> click_button("#resume-path", "Resume path")
    |> assert_has("#start-session")
  end

  test "comparing plans: the followed path has no switch button, others do", %{conn: conn, profile: profile} do
    conn
    |> visit_live(~p"/profiles/#{profile}?tab=path")
    |> click("summary", "Compare or switch plans")
    |> assert_has("#current-project", text: "Your path")
    |> assert_has("#current-path-note", text: "You follow this path")
    |> refute_has("#start-path")
    |> click_button("#plan-fastest", "Fastest to job-ready")
    |> assert_has("#start-path", text: "Switch to this path")
  end
end
