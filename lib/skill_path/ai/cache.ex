defmodule SkillPath.AI.Cache do
  @moduledoc """
  An exact-match cache for AI answers, in memory only.

  The key is a SHA-256 of the job, its instructions and the exact prompt, so the same
  question asked again (going back and forward in onboarding, reopening a
  step) is answered at once and costs nothing. Only real AI answers are
  stored: a rule-based fallback is never cached, so "Try AI again" always
  reaches the AI.

  Entries expire after `:ttl_ms` (one hour by default), and the table is
  kept under `:max_entries`. Reads go straight to a public ETS table, so
  they never wait on this process; writes go through it. Nothing is
  written to disk, so learner text in a prompt is gone on restart.
  """
  use GenServer

  @defaults [name: __MODULE__, ttl_ms: to_timeout(hour: 1), max_entries: 500]

  @doc false
  def start_link(opts) do
    opts = Keyword.merge(@defaults, opts)
    GenServer.start_link(__MODULE__, opts, name: opts[:name])
  end

  @doc """
  The cache key for a job and its prompt. It covers the job's system prompt
  and answer schema too, so changing either never serves an answer made
  under the old instructions.
  """
  @spec key(module(), String.t()) :: binary()
  def key(job, prompt),
    do: :crypto.hash(:sha256, [Atom.to_string(job), 0, job.system_prompt(), 0, JSON.encode!(job.schema()), 0, prompt])

  @doc "A cached value, or `:miss` (also when the cache is not running)."
  @spec get(GenServer.server(), binary()) :: {:ok, term()} | :miss
  def get(cache, key) do
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(table(cache), key) do
      [{^key, value, expires}] when expires > now -> {:ok, value}
      _missing_or_expired -> :miss
    end
  rescue
    ArgumentError -> :miss
  end

  @doc "Stores a value. Does nothing when the cache is not running."
  @spec put(GenServer.server(), binary(), term()) :: :ok
  def put(cache, key, value) do
    GenServer.call(cache, {:put, key, value})
  catch
    :exit, _not_running -> :ok
  end

  @doc "Removes every entry."
  @spec clear(GenServer.server()) :: :ok
  def clear(cache) do
    :ets.delete_all_objects(table(cache))
    :ok
  end

  @doc "How many entries are stored."
  @spec size(GenServer.server()) :: non_neg_integer()
  def size(cache), do: :ets.info(table(cache), :size)

  defp table(cache) when is_atom(cache), do: cache
  defp table(cache) when is_pid(cache), do: GenServer.call(cache, :table)

  @impl true
  def init(opts) do
    table = :ets.new(opts[:name], [:set, :public, :named_table, read_concurrency: true])
    {:ok, %{table: table, ttl: opts[:ttl_ms], max: opts[:max_entries]}}
  end

  @impl true
  def handle_call({:put, key, value}, _from, state) do
    now = System.monotonic_time(:millisecond)
    if :ets.info(state.table, :size) >= state.max, do: make_room(state.table, now)
    :ets.insert(state.table, {key, value, now + state.ttl})
    {:reply, :ok, state}
  end

  def handle_call(:table, _from, state), do: {:reply, state.table, state}

  # Drop expired entries first; if still full, drop the soonest to expire.
  defp make_room(table, now) do
    :ets.select_delete(table, [{{:_, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}])

    if :ets.info(table, :size) > 0 do
      table
      |> :ets.tab2list()
      |> Enum.min_by(fn {_key, _value, expires} -> expires end)
      |> then(fn {key, _value, _expires} -> :ets.delete(table, key) end)
    end
  end
end
