defmodule SkillPath.AI.RateLimitTest do
  use ExUnit.Case, async: true

  alias SkillPath.AI.RateLimit

  test "allows up to the limit per key in a window, then refuses" do
    limiter = start_supervised!({RateLimit, name: :"limit_#{System.unique_integer([:positive])}"})
    assert {:ok, 2} = RateLimit.hit(limiter, :a, 3, 60_000)
    assert {:ok, 1} = RateLimit.hit(limiter, :a, 3, 60_000)
    assert {:ok, 0} = RateLimit.hit(limiter, :a, 3, 60_000)
    assert {:error, :limited} = RateLimit.hit(limiter, :a, 3, 60_000)
    assert {:ok, 2} = RateLimit.hit(limiter, :b, 3, 60_000)
  end
end
