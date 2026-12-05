defmodule SkillPathWeb.E2E.OnboardingTest do
  @moduledoc """
  Capabilities 1 to 3 in a real browser: a learner creates a profile,
  describes themselves in plain words, answers the follow-up questions,
  saves the reviewed draft, sees their gaps and starts a learning path.
  The AI is offline (as in every test), so each step uses its rules.
  """
  use SkillPathWeb.FeatureCase

  alias SkillPath.Catalog

  setup do
    Catalog.seed!()
    :ok
  end

  test "from a name to a started path", %{conn: conn} do
    conn
    |> visit_live(~p"/profiles")
    |> fill_in("Name", with: "Ada")
    |> click_button("Create and set up")
    |> assert_has("h1", text: "Let's set up Ada")
    |> assert_has("[data-phx-main].phx-connected")
    |> fill_in("About you",
      with:
        "I'm a backend developer with 5 years of Python and PostgreSQL. I want to become an Elixir backend " <>
          "developer. I learn best by building and have 45 minutes a day."
    )
    |> click_button("#submit-about", "Continue")
    |> assert_has("#step-questions")
    |> click_button("#submit-answers", "Draft my profile")
    |> assert_has("#step-review")
    |> assert_has("#review-skills", text: "PostgreSQL")
    |> assert_has("#review-goal", text: "Elixir")
    |> click_button("#save-draft", "Save and see my gaps")
    |> assert_has("#tab-panel-gaps")
    |> assert_has("#gap-table", text: "Phoenix")
    |> click_link("#tab-path", "Path")
    |> assert_has("#plan-options button", count: 3)
    |> click_button("#start-path", "Start this path")
    |> assert_has("#active-path")
    |> assert_has("#today #next-step")
  end
end
