defmodule SkillPathWeb.AILiveTest do
  use SkillPathWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias SkillPath.AI
  alias SkillPath.AI.FakeProvider
  alias SkillPath.AI.Jobs.FollowUp
  alias SkillPath.AI.Providers.Ollama

  @good %{"questions" => [%{"text" => "What will you build?", "choices" => ["An API"]}]}

  setup do
    Req.Test.set_req_test_to_shared()
    :ok
  end

  defp run(routes), do: AI.run(FollowUp, %{about: "I write Go."}, routes: routes, sleep: fn _ -> :ok end)

  test "shows the switches and how jobs are routed by complexity", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/ai")
    assert has_element?(view, "#ai-enabled[checked]")
    assert has_element?(view, "#route-simple")
    assert has_element?(view, "#route-complex")
  end

  test "the header links to the AI page", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profiles")
    assert has_element?(view, "header a[href='/ai']")
  end

  test "turning AI off and on is saved", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/ai")
    view |> form("#ai-settings", settings: %{enabled: "false", chaos: "off"}) |> render_change()
    refute AI.settings().enabled
    assert has_element?(view, "#ai-off-notice")

    view |> form("#ai-settings", settings: %{enabled: "true", chaos: "off"}) |> render_change()
    assert AI.settings().enabled
  end

  test "the chaos switch is saved and its effect is shown", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/ai")
    view |> form("#ai-settings", settings: %{enabled: "true", chaos: "down"}) |> render_change()
    assert AI.settings().chaos == "down"
    assert has_element?(view, "#chaos-notice", "fail")
  end

  test "edge case: an unknown chaos mode is refused", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/ai")
    render_change(view, "save_settings", %{"settings" => %{"enabled" => "true", "chaos" => "meltdown"}})
    assert AI.settings().chaos == "off"
    assert has_element?(view, "#ai-settings", "is invalid")
  end

  test "recent runs list each attempt", %{conn: conn} do
    run([{FakeProvider, {:script, %{1 => {:error, {:transient, "timed out"}}, 2 => {:ok, @good}}}}])
    run([{FakeProvider, :unavailable}])

    {:ok, view, _html} = live(conn, ~p"/ai")
    assert has_element?(view, "#runs tr", "Answered by AI")
    assert has_element?(view, "#runs tr", "Rule-based")
    assert has_element?(view, "#runs", "The AI took too long to answer.")
  end

  test "edge case: no runs yet", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/ai")
    assert has_element?(view, "#runs-empty")
  end

  test "the cache can be emptied", %{conn: conn} do
    start_supervised!({AI.Cache, name: :page_cache})
    Application.put_env(:skill_path, :ai_cache, :page_cache)
    on_exit(fn -> Application.put_env(:skill_path, :ai_cache, nil) end)
    AI.Cache.put(:page_cache, "k", {:v, %{}})

    {:ok, view, _html} = live(conn, ~p"/ai")
    assert has_element?(view, "#cache-size", "1")
    view |> element("#clear-cache") |> render_click()
    assert AI.Cache.size(:page_cache) == 0
    assert has_element?(view, "#cache-size", "0")
  end

  test "checking the providers says which ones can answer", %{conn: conn} do
    Req.Test.stub(Ollama, &Req.Test.json(&1, %{"models" => [%{"name" => "gpt-oss:20b"}]}))
    {:ok, view, _html} = live(conn, ~p"/ai")
    view |> element("#check-providers") |> render_click()
    render_async(view)
    assert has_element?(view, "#provider-ollama", "Ready")
    assert has_element?(view, "#provider-claude")
  end

  test "edge case: Ollama not running, or the model not pulled", %{conn: conn} do
    Req.Test.stub(Ollama, &Req.Test.transport_error(&1, :econnrefused))
    {:ok, view, _html} = live(conn, ~p"/ai")
    view |> element("#check-providers") |> render_click()
    render_async(view)
    assert has_element?(view, "#provider-ollama", "Start the Ollama app")

    Req.Test.stub(Ollama, &Req.Test.json(&1, %{"models" => [%{"name" => "llama3"}]}))
    view |> element("#check-providers") |> render_click()
    render_async(view)
    assert has_element?(view, "#provider-ollama", "ollama pull gpt-oss:20b")
  end
end
