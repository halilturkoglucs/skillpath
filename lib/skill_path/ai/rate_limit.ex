defmodule SkillPath.AI.RateLimit do
  @moduledoc """
  Counts uses per key in fixed time windows, to cap how often a learner
  can send free text to the AI (for example 20 commands an hour per
  profile). In memory only; a restart starts every count again.

  When the limiter is not running, every hit is refused: the cap fails
  closed.
  """
  use GenServer

  @doc false
  def start_link(opts) do
    opts = Keyword.put_new(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, :ok, name: opts[:name])
  end

  @doc "Counts one use of `key`; returns the uses left in this window, or `{:error, :limited}`."
  @spec hit(GenServer.server(), term(), pos_integer(), pos_integer()) :: {:ok, non_neg_integer()} | {:error, :limited}
  def hit(server \\ __MODULE__, key, limit, window_ms) do
    GenServer.call(server, {:hit, key, limit, window_ms})
  catch
    :exit, _not_running -> {:error, :limited}
  end

  @impl true
  def init(:ok), do: {:ok, %{}}

  @impl true
  def handle_call({:hit, key, limit, window_ms}, _from, counts) do
    window = div(System.monotonic_time(:millisecond), window_ms)
    counts = Map.filter(counts, fn {{_key, w, size}, _n} -> size != window_ms or w == window end)
    used = Map.get(counts, {key, window, window_ms}, 0)

    if used < limit do
      {:reply, {:ok, limit - used - 1}, Map.put(counts, {key, window, window_ms}, used + 1)}
    else
      {:reply, {:error, :limited}, counts}
    end
  end
end
