defmodule SkillPathWeb.E2E.AssistantTest do
  @moduledoc """
  Capability 5 when the LLM fails, in a real browser: with every provider
  unavailable the assistant box still proposes changes from its rules, the
  learner applies them, and the AI page lists the run in plain words.
  """
  use SkillPathWeb.FeatureCase

  alias SkillPath.Catalog
  alias SkillPath.Profiles

  setup do
    Catalog.seed!()
    {:ok, profile} = Profiles.create_profile(%{name: "Ada", minutes_per_day: 45, days_per_week: 5})
    %{profile: profile}
  end

  test "a plain-words request falls back to rules, is applied, and shows on the AI page",
       %{conn: conn, profile: profile} do
    conn
    |> visit_live(~p"/profiles/#{profile}?tab=profile")
    |> fill_in("Ask in your own words", with: "3 days a week, add Rust as beginner")
    |> click_button("#assistant-submit", "Propose changes")
    |> assert_has("#assistant-status", text: "rule-based")
    |> assert_has("#assistant-proposal", text: "3 days a week")
    |> assert_has("#assistant-proposal", text: "Rust")
    |> click_button("#assistant-apply", "Apply selected")
    |> assert_has("#flash-info", text: "Applied 2 changes.")
    |> assert_has("main", text: "3 days/week")
    |> assert_has("#profile-skills", text: "Rust")
    |> visit_live(~p"/ai")
    |> assert_has("#runs", text: "Assistant request")
    |> refute_has("#runs", text: "assistant_command")
  end
end
