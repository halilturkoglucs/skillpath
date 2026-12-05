defmodule SkillPathWeb.AILive do
  @moduledoc """
  The AI page: switch AI on or off, set the chaos switch for failure
  drills, see how jobs are routed by complexity, check which providers can
  answer, empty the answer cache, and read recent runs attempt by attempt.
  """
  use SkillPathWeb, :live_view

  alias SkillPath.AI
  alias SkillPath.AI.Explain
  alias SkillPath.AI.Settings
  alias SkillPathWeb.LocalTime

  @chaos_help %{
    "off" => "Normal: every call goes to the model.",
    "flaky" => "Each attempt fails about half the time, so you can watch retries and backoff.",
    "down" => "Every call fails, so every feature falls back to its rule-based version."
  }

  @impl true
  def mount(_params, _session, socket) do
    settings = AI.settings()

    {:ok,
     socket
     |> assign(
       page_title: "AI",
       settings: settings,
       form: to_form(AI.change_settings(settings)),
       routes: AI.routes(),
       providers: nil,
       checking?: false
     )
     |> load_runs()}
  end

  @impl true
  def handle_event("save_settings", %{"settings" => params}, socket) do
    case AI.update_settings(Map.take(params, ["enabled", "chaos"])) do
      {:ok, settings} ->
        {:noreply, assign(socket, settings: settings, form: to_form(AI.change_settings(settings)))}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset, action: :validate))}
    end
  end

  def handle_event("check_providers", _params, socket) do
    {:noreply, socket |> assign(:checking?, true) |> start_async(:providers, &AI.provider_status/0)}
  end

  def handle_event("clear_cache", _params, socket) do
    :ok = AI.clear_cache()
    {:noreply, socket |> put_flash(:info, "Cache emptied. The next questions go to the model.") |> load_runs()}
  end

  def handle_event("refresh", _params, socket), do: {:noreply, load_runs(socket)}

  @impl true
  def handle_async(:providers, {:ok, providers}, socket),
    do: {:noreply, assign(socket, providers: providers, checking?: false)}

  def handle_async(:providers, {:exit, _reason}, socket) do
    {:noreply, socket |> assign(:checking?, false) |> put_flash(:error, "The check didn't finish. Try again.")}
  end

  defp load_runs(socket), do: assign(socket, runs: AI.recent_runs(25), cache_size: AI.cache_size())

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :chaos_help, @chaos_help)

    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mx-auto max-w-5xl space-y-6">
        <.header>
          AI
          <:subtitle>
            How the AI features run, and what they did. Every feature also works without AI.
          </:subtitle>
        </.header>

        <div class="grid gap-6 md:grid-cols-2">
          <section class="card bg-base-100 border border-base-300">
            <div class="card-body gap-4">
              <h2 class="card-title text-base">Settings</h2>
              <.form for={@form} id="ai-settings" phx-change="save_settings" class="space-y-4">
                <label class="flex items-center gap-3">
                  <input type="hidden" name={@form[:enabled].name} value="false" />
                  <input
                    type="checkbox"
                    class="toggle toggle-primary"
                    name={@form[:enabled].name}
                    value="true"
                    id="ai-enabled"
                    checked={@settings.enabled}
                  />
                  <span>Use AI</span>
                </label>
                <.input
                  field={@form[:chaos]}
                  type="select"
                  label="Chaos switch (for failure drills)"
                  options={Enum.map(Settings.chaos_modes(), &{String.capitalize(&1), &1})}
                />
                <p class="text-sm text-base-content/80">{@chaos_help[@settings.chaos]}</p>
              </.form>
              <div
                :if={!@settings.enabled}
                class="alert alert-info alert-soft text-sm"
                id="ai-off-notice"
                role="status"
              >
                <.icon name="hero-information-circle" class="size-5" />
                AI is off. Every feature uses its rule-based version, and pages say so.
              </div>
              <div
                :if={@settings.enabled and @settings.chaos != "off"}
                class="alert alert-warning alert-soft text-sm"
                id="chaos-notice"
                role="status"
              >
                <.icon name="hero-exclamation-triangle" class="size-5" />
                Chaos is on: AI calls fail on purpose{if @settings.chaos == "flaky",
                  do: " about half the time",
                  else: ""}, and the answer cache is skipped.
              </div>
            </div>
          </section>

          <section class="card bg-base-100 border border-base-300">
            <div class="card-body gap-4">
              <h2 class="card-title text-base">Routing by complexity</h2>
              <p class="text-sm text-base-content/80">
                Each job tries these in order. A provider gets up to 3 attempts with backoff and jitter; an unavailable one is skipped at once.
              </p>
              <div
                :for={
                  {complexity, label} <- [
                    simple: "Simple jobs (questions, targets, study plans)",
                    complex: "Complex jobs (profile draft)"
                  ]
                }
                id={"route-#{complexity}"}
              >
                <h3 class="text-sm font-medium">{label}</h3>
                <ol class="mt-1 flex flex-wrap items-center gap-1 text-sm">
                  <li
                    :for={{provider, i} <- Enum.with_index(@routes[complexity], 1)}
                    class="flex items-center gap-1"
                  >
                    <span class="badge border-base-content/25 bg-base-100">{i}. {provider}</span>
                    <.icon name="hero-chevron-right-mini" class="size-4 text-base-content/60" />
                  </li>
                  <li><span class="badge badge-ghost">Rule-based</span></li>
                </ol>
              </div>
              <div class="space-y-2">
                <button
                  type="button"
                  class="btn btn-sm"
                  phx-click="check_providers"
                  id="check-providers"
                  disabled={@checking?}
                >
                  <span :if={@checking?} class="loading loading-spinner loading-xs"></span>
                  <.icon :if={!@checking?} name="hero-signal" class="size-4" /> Check providers
                </button>
                <ul :if={@providers} class="space-y-1 text-sm">
                  <li
                    :for={provider <- @providers}
                    id={"provider-#{provider.id}"}
                    class="flex items-start gap-2"
                  >
                    <.icon
                      name={
                        if(elem(provider.status, 0) == :ok,
                          do: "hero-check-circle",
                          else: "hero-x-circle"
                        )
                      }
                      class={[
                        "mt-0.5 size-4 shrink-0",
                        elem(provider.status, 0) == :ok && "text-success",
                        elem(provider.status, 0) == :error && "text-error"
                      ]}
                    />
                    <span><span class="font-medium">{provider.label}:</span> {elem(provider.status, 1)}</span>
                  </li>
                </ul>
              </div>
              <div class="flex items-center gap-3 text-sm">
                <span>
                  Cached answers:
                  <span id="cache-size" class="font-medium">{if @cache_size,
                    do: @cache_size,
                    else: "caching off"}</span>
                </span>
                <button
                  :if={@cache_size}
                  type="button"
                  class="btn btn-xs"
                  phx-click="clear_cache"
                  id="clear-cache"
                >
                  Empty cache
                </button>
              </div>
            </div>
          </section>
        </div>

        <section class="card bg-base-100 border border-base-300">
          <div class="card-body gap-3">
            <div class="flex items-center justify-between">
              <h2 class="card-title text-base">Recent runs</h2>
              <button type="button" class="btn btn-ghost btn-xs" phx-click="refresh" id="refresh-runs">
                <.icon name="hero-arrow-path" class="size-4" /> Refresh
              </button>
            </div>
            <p :if={@runs == []} class="text-sm text-base-content/80" id="runs-empty">
              No AI runs yet. They appear here as you use setup, study plans and goal suggestions.
            </p>
            <div :if={@runs != []} class="overflow-x-auto">
              <table class="table table-sm" id="runs">
                <thead>
                  <tr>
                    <th>When</th><th>Job</th><th>Result</th><th>By</th><th>Attempts</th><th>Time</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={run <- @runs} id={"run-#{run.id}"} class="align-top">
                    <td class="whitespace-nowrap">
                      {LocalTime.format(run.inserted_at, @utc_offset, "%d %b %H:%M")}
                    </td>
                    <td>{job_label(run.job)}</td>
                    <td>
                      <span class={["badge badge-sm", outcome_class(run.outcome)]}>{outcome_label(
                        run.outcome
                      )}</span>
                    </td>
                    <td>{run.provider || "Rules"}</td>
                    <td>
                      <span :if={run.attempts == []}>–</span>
                      <details :if={run.attempts != []} phx-mounted={JS.ignore_attributes(["open"])}>
                        <summary class="cursor-pointer">{length(run.attempts)}</summary>
                        <ol class="mt-1 space-y-0.5 text-xs">
                          <li :for={attempt <- run.attempts}>
                            {attempt["provider"]} #{attempt["attempt"]}: {if attempt["ok"],
                              do: "answered",
                              else: Explain.error(attempt["error"]).text} ({attempt["ms"]} ms)
                          </li>
                        </ol>
                      </details>
                    </td>
                    <td class="whitespace-nowrap">{format_ms(run.duration_ms)}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end

  defp outcome_label(:ok), do: "Answered by AI"
  defp outcome_label(:cached), do: "Reused from cache"
  defp outcome_label(:fallback), do: "Rule-based (AI failed)"
  defp outcome_label(:disabled), do: "Rule-based (AI off)"

  defp outcome_class(:ok), do: "border-success/60 bg-success/15 text-base-content"
  defp outcome_class(:cached), do: "border-info/60 bg-info/15 text-base-content"
  defp outcome_class(_rules), do: "border-warning/60 bg-warning/15 text-base-content"

  @job_labels %{
    "follow_up_questions" => "Setup questions",
    "draft_profile" => "Profile draft",
    "goal_targets" => "Goal targets",
    "step_coach" => "Study plan",
    "path_advice" => "Path advice",
    "assistant_command" => "Assistant request"
  }

  @doc "The plain name of an AI job, from the name its runs are logged under."
  @spec job_label(String.t()) :: String.t()
  def job_label(name), do: Map.get(@job_labels, name, name)

  defp format_ms(nil), do: "–"
  defp format_ms(ms) when ms < 1_000, do: "#{ms} ms"
  defp format_ms(ms), do: "#{Float.round(ms / 1000, 1)} s"
end
