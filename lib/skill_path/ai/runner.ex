defmodule SkillPath.AI.Runner do
  @moduledoc """
  Runs one job down its provider chain (decision D8):

  1. Each provider gets up to #{3} attempts. Transient errors (timeouts,
     crashes, answers that fail the job's checks) are retried after a
     backoff with full jitter; an unavailable provider is skipped.
  2. The whole chain has a #{90} second budget.
  3. When no provider gives a valid answer, the job's rule-based fallback
     answers, and the result says so.

  Every step is sent to `opts[:notify]` as `{:ai_event, ref, event}` so the
  page can show it live, and the run is stored in the AI log.
  """
  alias SkillPath.AI.Backoff
  alias SkillPath.AI.Cache
  alias SkillPath.AI.Router
  alias SkillPath.AI.Run
  alias SkillPath.AI.Settings
  alias SkillPath.Repo

  @attempts 3
  @budget_ms 90_000
  @call_timeout_ms 45_000

  @type result :: %{
          value: term(),
          source: :ai | :rules,
          provider: String.t() | nil,
          warnings: [String.t()],
          cached?: boolean(),
          last_error: String.t() | nil,
          run: Run.t()
        }

  @doc """
  Runs `job` on `input`. Options: `:notify` (a pid), `:ref` (any term, sent
  back with each event), `:settings`, `:profile_id`, and for tests `:routes`
  and `:sleep` (a function given the wait in milliseconds). `:cache` names
  the `SkillPath.AI.Cache` to use (nil for none); it is skipped while the
  chaos switch is on, so failure drills still fail.
  """
  @spec run(module(), map(), keyword()) :: result()
  def run(job, input, opts) do
    started = System.monotonic_time(:millisecond)
    settings = Keyword.fetch!(opts, :settings)
    ctx = %{job: job, input: input, opts: opts, settings: settings, started: started}

    {outcome, {value, warnings}, provider, attempts} =
      if settings.enabled, do: cached_or_chain(ctx), else: {:disabled, {job.fallback(input), []}, nil, []}

    run = log(ctx, outcome, provider, attempts)
    source = if outcome in [:ok, :cached], do: :ai, else: :rules
    notify(ctx, {:done, %{source: source, provider: provider && provider.label, outcome: outcome}})

    %{
      value: value,
      source: source,
      provider: provider && provider.label,
      warnings: warnings,
      cached?: outcome == :cached,
      last_error: last_error(outcome, attempts),
      run: run
    }
  end

  defp cached_or_chain(ctx) do
    cache = Keyword.get_lazy(ctx.opts, :cache, fn -> Application.get_env(:skill_path, :ai_cache, Cache) end)
    prompt = ctx.job.prompt(ctx.input)

    if is_nil(cache) or ctx.settings.chaos != "off",
      do: chain(ctx, prompt),
      else: through_cache(ctx, cache, prompt)
  end

  defp through_cache(ctx, cache, prompt) do
    key = Cache.key(ctx.job, prompt)

    case Cache.get(cache, key) do
      {:ok, {answer, provider}} -> {:cached, answer, provider, []}
      :miss -> ctx |> chain(prompt) |> store(cache, key)
    end
  end

  defp store({:ok, answer, provider, _attempts} = result, cache, key) do
    Cache.put(cache, key, {answer, Map.take(provider, [:label, :model])})
    result
  end

  defp store(result, _cache, _key), do: result

  defp chain(ctx, prompt) do
    routes = Keyword.get_lazy(ctx.opts, :routes, fn -> Router.route(ctx.job.complexity()) end)

    result =
      Enum.reduce_while(routes, {:fallback, []}, fn {module, model}, {_status, attempts} ->
        provider = %{module: module, model: model, label: module.label(model)}

        case try_provider(ctx, provider, prompt, 1, attempts) do
          {:ok, value, attempts} -> {:halt, {:ok, value, provider, attempts}}
          {:next, attempts} -> {:cont, {:fallback, attempts}}
          {:out_of_time, attempts} -> {:halt, {:fallback, attempts}}
        end
      end)

    case result do
      {:ok, value, provider, attempts} ->
        {:ok, value, provider, Enum.reverse(attempts)}

      {:fallback, attempts} ->
        notify(ctx, {:fallback, "No AI answer, so the rule-based version answered."})
        {:fallback, {ctx.job.fallback(ctx.input), []}, nil, Enum.reverse(attempts)}
    end
  end

  defp try_provider(ctx, provider, prompt, attempt, log) do
    if over_budget?(ctx) do
      {:out_of_time, log}
    else
      notify(ctx, {:attempt, %{provider: provider.label, attempt: attempt}})
      t0 = System.monotonic_time(:millisecond)
      outcome = call(ctx, provider, prompt, attempt)
      entry = %{"provider" => provider.label, "attempt" => attempt, "ms" => System.monotonic_time(:millisecond) - t0}
      handle(outcome, ctx, provider, prompt, attempt, entry, log)
    end
  end

  defp handle({:ok, value}, ctx, provider, _prompt, attempt, entry, log) do
    notify(ctx, {:success, %{provider: provider.label, attempt: attempt}})
    {:ok, value, [Map.put(entry, "ok", true) | log]}
  end

  defp handle({:error, {:unavailable, reason}}, ctx, provider, _prompt, attempt, entry, log) do
    notify(ctx, {:failure, %{provider: provider.label, attempt: attempt, error: reason, retry_in: nil}})
    {:next, [Map.merge(entry, %{"ok" => false, "error" => reason}) | log]}
  end

  defp handle({:error, {:transient, reason}}, ctx, provider, prompt, attempt, entry, log) do
    entry = Map.merge(entry, %{"ok" => false, "error" => reason})

    if attempt < @attempts do
      wait = Backoff.delay(attempt)
      notify(ctx, {:failure, %{provider: provider.label, attempt: attempt, error: reason, retry_in: wait}})
      Keyword.get(ctx.opts, :sleep, &Process.sleep/1).(wait)
      try_provider(ctx, provider, prompt, attempt + 1, [Map.put(entry, "wait_ms", wait) | log])
    else
      notify(ctx, {:failure, %{provider: provider.label, attempt: attempt, error: reason, retry_in: nil}})
      {:next, [entry | log]}
    end
  end

  defp call(%{settings: %Settings{chaos: "down"}}, _provider, _prompt, _attempt),
    do: {:error, {:transient, "chaos switch: forced failure"}}

  defp call(%{settings: %Settings{chaos: "flaky"}}, _provider, _prompt, attempt) when attempt <= 2,
    do: {:error, {:transient, "chaos switch: forced failure"}}

  defp call(ctx, provider, prompt, attempt) do
    timeout = min(@call_timeout_ms, max(@budget_ms - elapsed(ctx), 1_000))
    opts = [timeout: timeout, attempt: attempt, system: ctx.job.system_prompt()]

    with {:ok, answer} <- provider.module.complete(provider.model, prompt, ctx.job.schema(), opts) do
      case ctx.job.cast(answer, ctx.input) do
        {:ok, value} -> {:ok, {value, []}}
        {:ok, value, warnings} -> {:ok, {value, warnings}}
        {:error, reason} -> {:error, {:transient, "answer rejected: #{reason}"}}
      end
    end
  end

  defp last_error(:disabled, _attempts), do: "AI is switched off"
  defp last_error(outcome, _attempts) when outcome in [:ok, :cached], do: nil

  defp last_error(:fallback, attempts) do
    # The most telling failure: one that says what to fix beats a generic one.
    errors = for %{"ok" => false, "error" => error} <- attempts, do: error
    Enum.find(errors, &actionable?/1) || List.last(errors)
  end

  defp actionable?(error),
    do: String.starts_with?(error, ["chaos", "the claude CLI", "Ollama is not", "spending", "model "])

  defp over_budget?(ctx), do: elapsed(ctx) >= @budget_ms

  defp elapsed(ctx), do: System.monotonic_time(:millisecond) - ctx.started

  defp notify(ctx, event) do
    case ctx.opts[:notify] do
      pid when is_pid(pid) -> send(pid, {:ai_event, ctx.opts[:ref], event})
      nil -> :ok
    end
  end

  defp model_name(model) when is_binary(model) or is_atom(model), do: to_string(model)
  defp model_name(_model), do: nil

  defp log(ctx, outcome, provider, attempts) do
    Repo.insert!(%Run{
      job: ctx.job.name(),
      outcome: outcome,
      provider: provider && provider.label,
      model: provider && model_name(provider.model),
      attempts: attempts,
      duration_ms: elapsed(ctx),
      profile_id: ctx.opts[:profile_id]
    })
  end
end
