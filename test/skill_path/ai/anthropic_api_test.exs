defmodule SkillPath.AI.Providers.AnthropicAPITest do
  # Changes the ANTHROPIC_API_KEY environment variable, so not async.
  use ExUnit.Case, async: false

  alias SkillPath.AI.Providers.AnthropicAPI

  @key "sk-ant-test-not-a-real-key"
  @schema %{
    "type" => "object",
    "properties" => %{
      "items" => %{"type" => "array", "items" => %{"type" => "object", "properties" => %{"x" => %{"type" => "string"}}}},
      "goal" => %{"type" => ["object", "null"], "properties" => %{"title" => %{"type" => "string"}}}
    },
    "required" => ["items"]
  }
  @opts [timeout: 1_000, attempt: 1, system: "You answer in JSON."]

  setup do
    previous = System.get_env("ANTHROPIC_API_KEY")
    System.put_env("ANTHROPIC_API_KEY", @key)

    on_exit(fn ->
      if previous, do: System.put_env("ANTHROPIC_API_KEY", previous), else: System.delete_env("ANTHROPIC_API_KEY")
    end)

    Req.Test.set_req_test_to_shared()
    :ok
  end

  defp stub(fun), do: Req.Test.stub(AnthropicAPI, fun)
  defp text(json), do: %{"stop_reason" => "end_turn", "content" => [%{"type" => "text", "text" => json}]}

  test "sends the key only as a header and asks for the job's schema; parses the answer" do
    stub(fn conn ->
      assert Plug.Conn.get_req_header(conn, "x-api-key") == [@key]
      assert Plug.Conn.get_req_header(conn, "anthropic-version") == ["2026-10-21"]
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      refute raw =~ @key
      body = Jason.decode!(raw)
      assert body["model"] == "claude-haiku-5-5"
      assert body["system"] == "You answer in JSON."
      assert %{"type" => "json_schema", "schema" => schema} = body["output_config"]["format"]
      assert schema["additionalProperties"] == false
      assert schema["properties"]["items"]["items"]["additionalProperties"] == false
      assert schema["properties"]["goal"]["additionalProperties"] == false
      refute Map.has_key?(body, "fallbacks")
      Req.Test.json(conn, text(~s({"items": []})))
    end)

    assert {:ok, %{"items" => []}} = AnthropicAPI.complete("claude-haiku-5-5", "hi", @schema, @opts)
  end

  test "Sonnet and Opus opt into server-side refusal fallbacks" do
    stub(fn conn ->
      assert Plug.Conn.get_req_header(conn, "anthropic-beta") == ["server-side-fallback-2026-07-01"]
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      assert Jason.decode!(raw)["fallbacks"] == "default"
      Req.Test.json(conn, text(~s({"items": []})))
    end)

    assert {:ok, _} = AnthropicAPI.complete("claude-sonnet-5-5", "hi", @schema, @opts)
  end

  test "without a key it is unavailable and makes no request" do
    System.delete_env("ANTHROPIC_API_KEY")
    stub(fn _conn -> flunk("no request without a key") end)
    assert {:error, {:unavailable, _}} = AnthropicAPI.complete("claude-haiku-5-5", "hi", @schema, @opts)
    assert {:error, "Not set." <> _} = AnthropicAPI.status()
  end

  test "edge cases: refusal, cut off, bad JSON, refused key, overload, network down; the key is never in a message" do
    cases = [
      {fn conn -> Req.Test.json(conn, %{"stop_reason" => "refusal", "content" => []}) end, :unavailable},
      {fn conn -> Req.Test.json(conn, %{"stop_reason" => "max_tokens", "content" => []}) end, :transient},
      {fn conn -> Req.Test.json(conn, text("not json")) end, :transient},
      {fn conn -> Req.Test.json(conn, %{"stop_reason" => "end_turn", "content" => []}) end, :transient},
      {fn conn -> conn |> Plug.Conn.put_status(401) |> Req.Test.json(%{"error" => %{"message" => @key}}) end,
       :unavailable},
      {fn conn -> conn |> Plug.Conn.put_status(529) |> Req.Test.json(%{}) end, :transient},
      {fn conn -> Req.Test.transport_error(conn, :econnrefused) end, :transient},
      {fn conn -> Req.Test.transport_error(conn, :timeout) end, :transient}
    ]

    for {fun, kind} <- cases do
      stub(fun)
      assert {:error, {^kind, message}} = AnthropicAPI.complete("claude-haiku-5-5", "hi", @schema, @opts)
      refute message =~ @key
    end
  end

  test "status says a key is set without showing it" do
    assert {:ok, message} = AnthropicAPI.status()
    refute message =~ @key
  end
end
