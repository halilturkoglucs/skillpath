defmodule SkillPathWeb.Stories.OnboardingStoryTest do
  @moduledoc """
  User stories for setting up a new profile, driven through the LiveViews
  the way a learner clicks through them. The LLM is a scripted fake: each
  story says whether the AI answers, answers in part, or is unavailable.
  """
  use SkillPathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias SkillPath.AI.FakeProvider
  alias SkillPath.AI.Router
  alias SkillPath.Catalog
  alias SkillPath.Profiles

  @about "I'm a backend developer with 6 years of TypeScript and PostgreSQL. I want to become an Elixir " <>
           "backend developer. I learn best by building and I'm weak at testing. I have 30 minutes a day."

  setup do
    Catalog.seed!()
    previous = Application.get_env(:skill_path, Router)
    on_exit(fn -> Application.put_env(:skill_path, Router, previous) end)
    :ok
  end

  defp llm(simple, complex) do
    Application.put_env(:skill_path, Router,
      routes: %{simple: [{FakeProvider, simple}], complex: [{FakeProvider, complex}]}
    )
  end

  defp create_profile(conn, name) do
    {:ok, index, _html} = live(conn, ~p"/profiles")

    {:ok, view, _html} =
      index
      |> form("#profile-form", profile: %{name: name})
      |> render_submit()
      |> follow_redirect(conn)

    view
  end

  describe "as a new learner, I describe myself and get a profile to review" do
    test "with the AI offline, setup still finishes on rules and tells me why", %{conn: conn} do
      llm(:unavailable, :unavailable)
      view = create_profile(conn, "Ada")
      assert has_element?(view, "#step-about")

      view |> form("#about-form", about: @about) |> render_submit()
      render_async(view)

      # Fixed questions, with a plain-language notice and a way to retry.
      assert has_element?(view, "#step-questions")
      assert has_element?(view, "#questions-source-fallback", "rule-based version")
      assert has_element?(view, "#questions-source-retry")

      view |> form("#answers-form", %{"choice_0" => "Get a job in a new stack"}) |> render_submit()
      render_async(view)

      assert has_element?(view, "#step-review")
      postgres = Catalog.match_name(Catalog.list_skills(), "PostgreSQL")
      assert has_element?(view, "#review-skill-#{postgres.id}")
      assert has_element?(view, "#review-goal", "Elixir backend developer")

      {:ok, profile_view, _html} =
        view
        |> form("#review-form")
        |> render_submit()
        |> follow_redirect(conn)

      assert has_element?(profile_view, "#gap-table")
      [profile] = Profiles.list_profiles()
      profile = Profiles.get_profile!(profile.id)
      assert profile.minutes_per_day == 30
      assert profile.years_experience == 6
      assert "TypeScript (Node.js)" in profile.home_stacks
      assert [%{title: "Elixir backend developer"}] = profile.goals
      assert Enum.any?(profile.skills, &(&1.skill_id == postgres.id and &1.source == :onboarding))
    end

    test "with the AI answering in part, I see what to check and can keep unknown skills", %{conn: conn} do
      questions = %{"questions" => [%{"text" => "What will you build first?", "choices" => ["A chat app", "An API"]}]}

      draft = %{
        "skills" => [
          %{"skill" => "PostgreSQL", "level" => "advanced", "evidence" => "6 years at work"},
          %{"skill" => "Prisma ORM", "level" => "intermediate"}
        ],
        "home_stacks" => ["TypeScript (Node.js)"],
        "goal" => nil,
        "depth" => 30,
        "hands_on" => 90,
        "weak_spots" => ["testing"]
      }

      llm({:answer, questions}, {:answer, draft})
      view = create_profile(conn, "Grace")

      view |> form("#about-form", about: @about) |> render_submit()
      render_async(view)
      assert has_element?(view, "#question-0", "What will you build first?")
      assert has_element?(view, "#questions-source", "Written by AI")

      view |> form("#answers-form", %{"answer_0" => "A chat app with LiveView"}) |> render_submit()
      render_async(view)

      # The AI found no goal: it came from rules, and the page says so.
      assert has_element?(view, "#draft-source-partial", "goal came from word matching")
      assert has_element?(view, "#review-goal", "Elixir backend developer")
      assert has_element?(view, "#review-custom", "Prisma ORM")

      assert has_element?(
               view,
               "#review-skill-#{Catalog.match_name(Catalog.list_skills(), "PostgreSQL").id}",
               "6 years at work"
             )

      view |> form("#review-form", %{"custom" => ["Prisma ORM"]}) |> render_submit()

      [profile] = Profiles.list_profiles()
      names = Enum.map(Profiles.get_profile!(profile.id).skills, & &1.skill.name)
      assert "Prisma ORM" in names
      assert "PostgreSQL" in names
    end

    test "I can untick what the draft got wrong, and nothing is saved before I confirm", %{conn: conn} do
      llm(:unavailable, :unavailable)
      view = create_profile(conn, "Linus")
      view |> form("#about-form", about: @about) |> render_submit()
      render_async(view)
      view |> form("#answers-form") |> render_submit()
      render_async(view)

      [profile] = Profiles.list_profiles()
      assert Profiles.get_profile!(profile.id).skills == []

      postgres = Catalog.match_name(Catalog.list_skills(), "PostgreSQL")

      view
      |> form("#review-form", %{"skills" => %{to_string(postgres.id) => %{"on" => "false"}}, "goal_on" => "false"})
      |> render_submit()

      profile = Profiles.get_profile!(profile.id)
      refute Enum.any?(profile.skills, &(&1.skill_id == postgres.id))
      assert profile.goals == []
    end

    test "any one field is enough to continue, even a single word", %{conn: conn} do
      llm(:unavailable, :unavailable)
      view = create_profile(conn, "Ken")
      view |> form("#about-form", about: "dev") |> render_submit()
      render_async(view)
      assert has_element?(view, "#step-questions")
    end

    test "edge case: with nothing filled in, it asks for one thing", %{conn: conn} do
      view = create_profile(conn, "Ken")
      assert view |> form("#about-form", about: " ") |> render_submit() =~ "Fill in any one field"
      assert has_element?(view, "#step-about")
    end

    test "I can skip setup and fill in my profile myself", %{conn: conn} do
      view = create_profile(conn, "Barbara")
      {:ok, profile_view, _html} = view |> element("#skip-setup") |> render_click() |> follow_redirect(conn)
      assert has_element?(profile_view, "#skills-card")
    end
  end

  describe "as a new learner, I'd rather set the basics myself" do
    test "the basics sit behind a button in setup, and save straight to my profile", %{conn: conn} do
      view = create_profile(conn, "Edsger")
      refute has_element?(view, "#basics-form")

      view |> element("#open-basics") |> render_click()
      assert has_element?(view, "#basics-form #time-inputs")

      view
      |> form("#basics-form",
        profile: %{home_stacks: ["", "Python"], years_experience: "7", minutes_per_day: "45", days_per_week: "3"}
      )
      |> render_submit()

      assert has_element?(view, "#basics-saved")
      [profile] = Profiles.list_profiles()
      assert %{home_stacks: ["Python"], years_experience: 7, minutes_per_day: 45, days_per_week: 3} = profile
    end

    test "saved basics carry into the draft I review", %{conn: conn} do
      llm(:unavailable, :unavailable)
      view = create_profile(conn, "Barbara")
      view |> element("#open-basics") |> render_click()
      view |> form("#basics-form", profile: %{home_stacks: ["", "Go"]}) |> render_submit()

      view |> form("#about-form", about: "I want to become an Elixir backend developer, slowly.") |> render_submit()
      render_async(view)
      view |> form("#answers-form") |> render_submit()
      render_async(view)

      assert view |> element("#review-basics input[value='Go']") |> render() =~ "checked"
    end

    test "edge case: the shortest daily time in review is one the profile accepts", %{conn: conn} do
      llm(:unavailable, :unavailable)
      view = create_profile(conn, "Ken")
      view |> form("#about-form", about: @about) |> render_submit()
      render_async(view)
      view |> form("#answers-form") |> render_submit()
      render_async(view)

      # The slider stops at 10; a hand-made request with 5 must not break saving.
      {:ok, _view, _html} =
        view |> form("#review-form") |> render_submit(%{"minutes_per_day" => "5"}) |> follow_redirect(conn)

      [profile] = Profiles.list_profiles()
      assert Profiles.get_profile!(profile.id).minutes_per_day == 10
    end
  end
end
