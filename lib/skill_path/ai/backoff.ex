defmodule SkillPath.AI.Backoff do
  @moduledoc """
  Exponential backoff with full jitter: before retry `n` the runner waits a
  random time between 0 and `min(cap, base * 2^(n - 1))`. Jitter spreads
  retries out; the cap keeps a demo from stalling.
  """

  @base_ms 500
  @cap_ms 8_000

  @doc "The longest wait before retry `attempt` (1 is the first retry)."
  @spec ceiling(pos_integer()) :: pos_integer()
  def ceiling(attempt) when attempt >= 1, do: min(@cap_ms, @base_ms * Integer.pow(2, attempt - 1))

  @doc "A random wait in milliseconds before retry `attempt`."
  @spec delay(pos_integer()) :: non_neg_integer()
  def delay(attempt), do: :rand.uniform(ceiling(attempt) + 1) - 1
end
