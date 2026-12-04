defmodule SkillPathWeb.Stories.SourcesStoryTest do
  @moduledoc """
  User stories for adding sources after setup: files, pasted text and
  GitHub, reviewed against the skills the profile already has.
  """
  use SkillPathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias SkillPath.AI.FakeProvider
  alias SkillPath.AI.Router
  alias SkillPath.Catalog
  alias SkillPath.Imports.GitHub
  alias SkillPath.Profiles

  setup do
    Catalog.seed!()
    Req.Test.set_req_test_to_shared()
    previous = Application.get_env(:skill_path, Router)
    on_exit(fn -> Application.put_env(:skill_path, Router, previous) end)

    Application.put_env(:skill_path, Router,
      routes: %{simple: [{FakeProvider, :unavailable}], complex: [{FakeProvider, :unavailable}]}
    )

    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    skill = fn name -> Catalog.match_name(Catalog.list_skills(), name) end
    %{profile: profile, skill: skill}
  end

  defp read_sources(view, fields, files \\ []) do
    if files != [] do
      input =
        file_input(
          view,
          "#sources-form",
          :docs,
          Enum.map(files, fn {name, content} -> %{name: name, content: content} end)
        )

      for {name, _content} <- files, do: render_upload(input, name)
    end

    view |> form("#sources-form", fields) |> render_submit()
    render_async(view)
    view
  end

  test "from my profile I add a CV, a skills file and GitHub, and keep what I tick", %{
    conn: conn,
    profile: profile,
    skill: skill
  } do
    {:ok, _} = Profiles.put_skill(profile, %{skill_id: skill.("PostgreSQL").id, level: :beginner})
    Req.Test.stub(GitHub, &Req.Test.json(&1, [%{"name" => "r", "language" => "Go", "fork" => false, "topics" => []}]))

    {:ok, page, _html} = live(conn, ~p"/profiles/#{profile}?tab=profile")
    {:ok, view, _html} = page |> element("#add-sources") |> render_click() |> follow_redirect(conn)

    view =
      read_sources(view, %{text: "I have run Docker in production for years.", github: "octocat"}, [
        {"skills.csv", "PostgreSQL,expert\nRust,intermediate\n"}
      ])

    assert has_element?(view, "#sources-review")
    assert has_element?(view, "#source-skill-#{skill.("PostgreSQL").id}", "Your profile says Beginner")
    assert has_element?(view, "#source-skill-#{skill.("Go").id}", "Used in 1 public repo")
    assert has_element?(view, "#source-skill-#{skill.("Docker").id}")

    rust = to_string(skill.("Rust").id)

    {:ok, _profile_view, _html} =
      view
      |> form("#sources-review", %{"skills" => %{rust => %{"on" => "false"}}})
      |> render_submit()
      |> follow_redirect(conn)

    by_name = Map.new(Profiles.get_profile!(profile.id).skills, &{&1.skill.name, &1})
    assert %{level: :expert, source: :import} = by_name["PostgreSQL"]
    assert %{source: :import} = by_name["Golang"]
    refute Map.has_key?(by_name, "Rust")
  end

  test "skills I already have at the same level are not offered again", %{conn: conn, profile: profile, skill: skill} do
    {:ok, _} = Profiles.put_skill(profile, %{skill_id: skill.("Rust").id, level: :intermediate})
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}/sources")
    view = read_sources(view, %{text: ""}, [{"skills.csv", "Rust,intermediate\n"}])

    refute has_element?(view, "#source-skill-#{skill.("Rust").id}")
    assert has_element?(view, "#sources-nothing-new")
  end

  test "edge case: nothing given asks for a source", %{conn: conn, profile: profile} do
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}/sources")
    assert view |> form("#sources-form", %{text: "  "}) |> render_submit() =~ "Add a file, some text or a GitHub name"
    refute has_element?(view, "#sources-review")
  end

  test "edge case: GitHub down still shows what the files found", %{conn: conn, profile: profile, skill: skill} do
    Req.Test.stub(GitHub, &Req.Test.transport_error(&1, :timeout))
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}/sources")
    view = read_sources(view, %{github: "octocat"}, [{"skills.csv", "Rust,advanced\n"}])

    assert has_element?(view, "#import-errors", "GitHub didn't answer")
    assert has_element?(view, "#source-skill-#{skill.("Rust").id}")
  end
end
