defmodule SkillPathWeb.Stories.ImportsStoryTest do
  @moduledoc """
  User stories for pre-filling a new profile from files and GitHub, and
  for not asking the AI twice for the same thing. GitHub is a stub; the
  LLM is the scripted fake.
  """
  use SkillPathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias SkillPath.AI
  alias SkillPath.AI.FakeProvider
  alias SkillPath.AI.Router
  alias SkillPath.Catalog
  alias SkillPath.Imports.GitHub

  @about "Backend developer, 5 years. I want to become an Elixir backend developer. 30 minutes a day."

  setup do
    Catalog.seed!()
    Req.Test.set_req_test_to_shared()
    previous = Application.get_env(:skill_path, Router)
    on_exit(fn -> Application.put_env(:skill_path, Router, previous) end)

    Application.put_env(:skill_path, Router,
      routes: %{simple: [{FakeProvider, :unavailable}], complex: [{FakeProvider, :unavailable}]}
    )

    %{skill: fn name -> Catalog.match_name(Catalog.list_skills(), name) end}
  end

  defp welcome(conn) do
    {:ok, index, _html} = live(conn, ~p"/profiles")

    {:ok, view, _html} =
      index
      |> form("#profile-form", profile: %{name: "Ada"})
      |> render_submit()
      |> follow_redirect(conn)

    view
  end

  defp upload(view, files) do
    input =
      file_input(view, "#about-form", :docs, Enum.map(files, fn {name, content} -> %{name: name, content: content} end))

    for {name, _content} <- files, do: render_upload(input, name)
    view
  end

  defp to_review(view, fields \\ %{}) do
    view |> form("#about-form", Map.merge(%{about: @about}, fields)) |> render_submit()
    render_async(view)
    view |> form("#answers-form") |> render_submit()
    render_async(view)
    view
  end

  test "I upload my CV and a skills file, and see both in my draft", %{conn: conn, skill: skill} do
    view =
      conn
      |> welcome()
      |> upload([
        {"cv.txt", "Six years of PostgreSQL and Docker at work."},
        {"skills.csv", "skill,level\nRust,advanced\n"}
      ])
      |> to_review()

    assert has_element?(view, "#import-summary", "cv.txt")
    assert has_element?(view, "#import-summary", "skills.csv")
    assert has_element?(view, "#review-skill-#{skill.("PostgreSQL").id}")
    assert has_element?(view, "#review-skill-#{skill.("Rust").id}", "From your skills file")
    assert view |> element("#level-#{skill.("Rust").id} option[selected]") |> render() =~ "advanced"
  end

  test "each file is read as soon as it is uploaded, and says so", %{conn: conn} do
    view = conn |> welcome() |> upload([{"cv.txt", "Six years of PostgreSQL."}, {"notes.txt", <<0, 159>>}])
    assert has_element?(view, "#upload-list", "cv.txt")
    assert has_element?(view, "#upload-list", "read, 24 characters")
    assert has_element?(view, "#upload-errors", "notes.txt is not readable text")
    refute has_element?(view, "#upload-list progress")
  end

  test "a file alone is enough to continue", %{conn: conn} do
    view = conn |> welcome() |> upload([{"cv.txt", "Six years of PostgreSQL."}])
    view |> form("#about-form", about: "") |> render_submit()
    render_async(view)
    assert has_element?(view, "#step-questions")
  end

  test "a file that can't be read is explained, and setup carries on", %{conn: conn} do
    view = conn |> welcome() |> upload([{"notes.txt", <<0, 159, 146, 150>>}]) |> to_review()
    assert has_element?(view, "#import-errors", "not readable text")
    assert has_element?(view, "#step-review")
  end

  test "files of a type we don't read are refused before upload", %{conn: conn} do
    view = welcome(conn)
    input = file_input(view, "#about-form", :docs, [%{name: "setup.exe", content: "MZ"}])
    assert {:error, [[_ref, :not_accepted]]} = render_upload(input, "setup.exe")
  end

  test "I give my GitHub name; its languages join the draft, with conflicts noted", %{conn: conn, skill: skill} do
    Req.Test.stub(GitHub, fn conn ->
      repos = for _ <- 1..4, do: %{"name" => "r", "language" => "Go", "fork" => false, "topics" => []}
      Req.Test.json(conn, repos ++ [%{"name" => "p", "language" => "PostgreSQL", "fork" => false, "topics" => []}])
    end)

    view =
      conn
      |> welcome()
      |> upload([{"skills.csv", "PostgreSQL,expert\n"}])
      |> to_review(%{github: "https://github.com/octocat"})

    assert has_element?(view, "#import-summary", "GitHub: 5 repos")
    assert has_element?(view, "#review-skill-#{skill.("Go").id}", "Used in 4 public repos")
    assert has_element?(view, "#review-skill-#{skill.("PostgreSQL").id}", "GitHub suggests Beginner")
  end

  test "a wrong GitHub name is caught before anything is sent", %{conn: conn} do
    view = welcome(conn)
    html = view |> form("#about-form", about: @about, github: "https://evil.example/x") |> render_submit()
    assert html =~ "doesn&#39;t look like a GitHub user name"
    assert has_element?(view, "#step-about")
  end

  test "GitHub being down doesn't stop setup", %{conn: conn} do
    Req.Test.stub(GitHub, &Req.Test.transport_error(&1, :econnrefused))
    view = conn |> welcome() |> to_review(%{github: "octocat"})
    assert has_element?(view, "#import-errors", "GitHub didn't answer")
    assert has_element?(view, "#step-review")
  end

  test "going back and forward without changes reuses the AI's answers", %{conn: conn} do
    start_supervised!({AI.Cache, name: :story_cache})
    Application.put_env(:skill_path, :ai_cache, :story_cache)
    on_exit(fn -> Application.put_env(:skill_path, :ai_cache, nil) end)

    questions = %{"questions" => [%{"text" => "What will you build?", "choices" => ["An API"]}]}

    Application.put_env(:skill_path, Router,
      routes: %{simple: [{FakeProvider, {:answer, questions}}], complex: [{FakeProvider, :unavailable}]}
    )

    view = welcome(conn)
    view |> form("#about-form", about: @about) |> render_submit()
    render_async(view)
    view |> element("button", "Back") |> render_click()
    view |> form("#about-form", about: @about) |> render_submit()
    render_async(view)

    assert has_element?(view, "#questions-source", "reused")
    assert 10 |> AI.recent_runs() |> Enum.map(& &1.outcome) |> Enum.sort() == [:cached, :ok]
  end
end
