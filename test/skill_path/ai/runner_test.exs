defmodule SkillPath.AI.RunnerTest do
  use SkillPath.DataCase, async: false

  alias SkillPath.AI
  alias SkillPath.AI.Backoff
  alias SkillPath.AI.FakeProvider
  alias SkillPath.AI.Jobs.FollowUp
  alias SkillPath.AI.Settings

  @good %{"questions" => [%{"text" => "What will you build?", "choices" => ["A game", "An API"]}]}
  @on %Settings{enabled: true, chaos: "off"}

  defp run(routes, settings \\ @on) do
    AI.run(FollowUp, %{about: "I write TypeScript."},
      routes: routes,
      settings: settings,
      notify: self(),
      ref: :test,
      sleep: fn ms -> send(self(), {:slept, ms}) end
    )
  end

  test "a valid answer on the first try is used and logged" do
    result = run([{FakeProvider, {:answer, @good}}])
    assert %{source: :ai, provider: "Fake", value: [%{text: "What will you build?"}]} = result
    assert %{outcome: :ok, attempts: [%{"ok" => true, "attempt" => 1}]} = result.run
    assert_received {:ai_event, :test, {:attempt, %{attempt: 1}}}
    assert_received {:ai_event, :test, {:done, %{source: :ai}}}
  end

  test "transient failures are retried with backoff, then succeed" do
    script = %{1 => {:error, {:transient, "timed out"}}, 2 => {:ok, %{"questions" => "nope"}}, 3 => {:ok, @good}}
    result = run([{FakeProvider, {:script, script}}])

    assert result.source == :ai

    assert [%{"ok" => false, "error" => "timed out"}, %{"error" => "answer rejected: " <> _}, %{"ok" => true}] =
             result.run.attempts

    assert_received {:slept, first} when first <= 500
    assert_received {:slept, second} when second <= 1_000
    assert_received {:ai_event, :test, {:failure, %{error: "timed out", retry_in: ^first}}}
  end

  test "an unavailable provider is skipped without retries; the next one answers" do
    result = run([{FakeProvider, :unavailable}, {FakeProvider, {:answer, @good}}])
    assert result.source == :ai
    assert [%{"ok" => false, "attempt" => 1}, %{"ok" => true}] = result.run.attempts
    refute_received {:slept, _}
  end

  test "when every provider fails, the rule-based fallback answers" do
    result = run([{FakeProvider, {:script, %{}}}, {FakeProvider, :unavailable}])
    assert %{source: :rules, provider: nil} = result
    assert result.value == FollowUp.fallback(%{})
    assert %{outcome: :fallback} = result.run
    assert length(result.run.attempts) == 4
    assert_received {:ai_event, :test, {:fallback, _}}
  end

  test "chaos: flaky fails the first two attempts, down fails them all" do
    flaky = run([{FakeProvider, {:answer, @good}}], %Settings{enabled: true, chaos: "flaky"})
    assert %{source: :ai, run: %{attempts: [_, _, %{"ok" => true}]}} = flaky

    down = run([{FakeProvider, {:answer, @good}}], %Settings{enabled: true, chaos: "down"})
    assert %{source: :rules} = down
  end

  test "with AI switched off, no provider is called" do
    result = run([{FakeProvider, {:answer, @good}}], %Settings{enabled: false, chaos: "off"})
    assert %{source: :rules, run: %{outcome: :disabled, attempts: []}} = result
  end

  test "backoff: full jitter under an exponential ceiling capped at 8 s" do
    assert Enum.map(1..6, &Backoff.ceiling/1) == [500, 1_000, 2_000, 4_000, 8_000, 8_000]
    assert Enum.all?(1..200, fn _ -> Backoff.delay(3) in 0..2_000 end)
  end

  test "settings: chaos must be a known mode" do
    assert {:ok, %{chaos: "flaky"}} = AI.update_settings(%{chaos: "flaky"})
    assert {:error, _} = AI.update_settings(%{chaos: "explode"})
  end

  describe "cache" do
    setup do
      start_supervised!({AI.Cache, name: :test_cache, ttl_ms: 60_000, max_entries: 3})

      %{
        cached: fn routes, about ->
          AI.run(FollowUp, %{about: about}, routes: routes, settings: @on, cache: :test_cache)
        end
      }
    end

    test "the same input is answered from the cache, without calling the AI", %{cached: cached} do
      first = cached.([{FakeProvider, {:answer, @good}}], "I write TypeScript.")
      assert %{source: :ai, cached?: false} = first

      # The provider is now offline: only the cache can answer.
      again = cached.([{FakeProvider, :unavailable}], "I write TypeScript.")
      assert %{source: :ai, cached?: true, value: value} = again
      assert value == first.value
      assert again.run.outcome == :cached
    end

    test "different input misses the cache", %{cached: cached} do
      cached.([{FakeProvider, {:answer, @good}}], "I write TypeScript.")
      assert %{source: :rules} = cached.([{FakeProvider, :unavailable}], "I write Go.")
    end

    test "rule-based answers are never cached, so trying again reaches the AI", %{cached: cached} do
      assert %{source: :rules} = cached.([{FakeProvider, :unavailable}], "I write Rust.")
      assert %{source: :ai, cached?: false} = cached.([{FakeProvider, {:answer, @good}}], "I write Rust.")
    end

    test "edge cases: entries expire, and the cache stays within its size" do
      cache = start_supervised!({AI.Cache, name: :tiny_cache, ttl_ms: 0, max_entries: 2}, id: :tiny)
      AI.Cache.put(cache, "a", 1)
      assert AI.Cache.get(cache, "a") == :miss

      cache = start_supervised!({AI.Cache, name: :small_cache, ttl_ms: 60_000, max_entries: 2}, id: :small)
      for key <- ~w(a b c d), do: AI.Cache.put(cache, key, key)
      assert AI.Cache.size(cache) <= 2
      assert AI.Cache.get(cache, "d") == {:ok, "d"}
    end

    test "edge case: no cache running means no caching, not a crash" do
      result =
        AI.run(FollowUp, %{about: "x"}, routes: [{FakeProvider, {:answer, @good}}], settings: @on, cache: :not_started)

      assert %{source: :ai, cached?: false} = result
    end
  end
end
