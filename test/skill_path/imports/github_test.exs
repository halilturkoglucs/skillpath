defmodule SkillPath.Imports.GitHubTest do
  use SkillPath.DataCase, async: true

  alias SkillPath.Catalog
  alias SkillPath.Imports.GitHub

  setup do
    Catalog.seed!()
    %{skills: Catalog.list_skills()}
  end

  defp repo(language, opts \\ []) do
    %{
      "name" => "repo",
      "language" => language,
      "fork" => Keyword.get(opts, :fork, false),
      "topics" => Keyword.get(opts, :topics, []),
      "pushed_at" => Keyword.get(opts, :pushed, "2026-11-01T10:00:00Z")
    }
  end

  describe "username/1" do
    test "accepts a name or a profile link" do
      assert GitHub.username("octocat") == {:ok, "octocat"}
      assert GitHub.username(" https://github.com/octo-cat/ ") == {:ok, "octo-cat"}
      assert GitHub.username("github.com/octocat?tab=repositories") == {:ok, "octocat"}
    end

    test "edge cases: refuses anything that is not a GitHub user name" do
      for bad <- [
            "",
            "-octo",
            "octo--cat",
            "a/b",
            "https://evil.example/octocat",
            "octo cat",
            String.duplicate("a", 40),
            "../users"
          ] do
        assert {:error, _} = GitHub.username(bad), "accepted #{inspect(bad)}"
      end
    end
  end

  describe "claims/2" do
    test "languages become skills, with a level from how many repos use them", %{skills: skills} do
      repos = List.duplicate(repo("Python"), 4) ++ [repo("Rust"), repo("Elixir", fork: true)]
      assert {:ok, claims, summary} = GitHub.claims(repos, skills)

      python = Enum.find(claims, &(&1.name == "Python"))
      assert python.level == :intermediate
      assert python.evidence =~ "4 public repos"
      assert Enum.find(claims, &(&1.name == "Rust")).level == :beginner
      refute Enum.any?(claims, &(&1.name == "Elixir")), "forks are someone else's code"
      assert summary =~ "5 repos"
    end

    test "topics that name catalog skills count too", %{skills: skills} do
      assert {:ok, claims, _} = GitHub.claims([repo("JavaScript", topics: ["react", "nodejs"])], skills)
      assert Enum.any?(claims, &(&1.name == "React.js"))
    end

    test "edge case: no repos", %{skills: skills} do
      assert {:ok, [], summary} = GitHub.claims([], skills)
      assert summary =~ "no public repos"
    end
  end

  describe "fetch/1 against a stubbed GitHub" do
    test "calls only the GitHub API with the validated name" do
      Req.Test.stub(GitHub, fn conn ->
        assert conn.host == "api.github.com"
        assert conn.request_path == "/users/octocat/repos"
        Req.Test.json(conn, [%{"name" => "x", "language" => "Go", "fork" => false, "topics" => [], "pushed_at" => nil}])
      end)

      assert {:ok, [%{"language" => "Go"}]} = GitHub.fetch("octocat")
    end

    test "failures read in plain words" do
      Req.Test.stub(GitHub, &Plug.Conn.send_resp(&1, 404, "{}"))
      assert {:error, "No GitHub user called octocat."} = GitHub.fetch("octocat")

      Req.Test.stub(GitHub, &Plug.Conn.send_resp(&1, 403, "{}"))
      assert {:error, message} = GitHub.fetch("octocat")
      assert message =~ "rate limit"

      Req.Test.stub(GitHub, &Req.Test.transport_error(&1, :timeout))
      assert {:error, message} = GitHub.fetch("octocat")
      assert message =~ "didn't answer"

      Req.Test.stub(GitHub, &Req.Test.json(&1, %{"unexpected" => true}))
      assert {:error, _} = GitHub.fetch("octocat")
    end
  end
end
