defmodule SkillPathWeb.PathComponents do
  @moduledoc "The learning path section of the profile page."
  use SkillPathWeb, :html

  import SkillPathWeb.ProfileComponents, only: [duration_text: 1]

  @strategy_names %{
    fastest: "Fastest to job-ready",
    foundations: "Foundations first",
    project: "Learn by building"
  }

  @strategy_blurbs %{
    fastest: "One skill at a time, up to intermediate. Higher targets become stretch goals.",
    foundations: "All the basics first, then each next level. Core skills go one level deeper.",
    project: "Learn the basics, then build projects that combine related skills."
  }

  @doc "Display name of a strategy."
  @spec strategy_name(atom()) :: String.t()
  def strategy_name(strategy), do: Map.fetch!(@strategy_names, strategy)

  attr :preview, :map, required: true, doc: "plans and recommendation from `Planning.preview_plans/4`"
  attr :selected, :atom, required: true
  attr :minutes_per_day, :integer, required: true
  attr :deadline, Date, default: nil
  attr :labels, :map, required: true
  attr :skill_names, :map, required: true
  attr :has_active?, :boolean, required: true
  attr :profile, :map, required: true

  def plans_card(assigns) do
    plan = Enum.find(assigns.preview.plans, &(&1.strategy == assigns.selected))

    assigns =
      assigns
      |> assign(:plan, plan)
      |> assign(:feasibility, plan && assigns.preview.feasibility[plan.strategy])

    ~H"""
    <section
      class="card bg-base-100 border border-base-300"
      id="plans-card"
      aria-labelledby="plans-title"
    >
      <div class="card-body">
        <h2 class="card-title text-base" id="plans-title">
          <.icon name="hero-map" class="size-5" />
          {if @has_active?, do: "Compare or switch plans", else: "Choose your learning path"}
        </h2>
        <p class="text-xs text-base-content/75">
          Three ways through the same gaps, estimated in your daily sessions of {duration_text(
            @minutes_per_day
          )}.
        </p>

        <div class="grid gap-3 md:grid-cols-3" id="plan-options" role="group" aria-label="Plans">
          <button
            :for={plan <- @preview.plans}
            type="button"
            id={"plan-#{plan.strategy}"}
            phx-click="select_strategy"
            phx-value-strategy={plan.strategy}
            aria-pressed={to_string(plan.strategy == @selected)}
            class={[
              "rounded-box border p-4 text-left transition hover:border-primary",
              plan.strategy == @selected && "border-primary ring-2 ring-primary/30",
              plan.strategy != @selected && "border-base-300"
            ]}
          >
            <div class="flex items-center justify-between gap-2">
              <span class="font-semibold">{strategy_name(plan.strategy)}</span>
              <span
                :if={plan.strategy == @preview.recommendation.strategy}
                class="badge badge-sm badge-primary"
              >
                Recommended
              </span>
            </div>
            <p class="mt-1 text-xs text-base-content/80">{blurb(plan.strategy)}</p>
            <dl class="mt-3 grid grid-cols-2 gap-1 text-sm">
              <dt class="text-base-content/75">Total</dt>
              <dd>{duration_text(plan.total_minutes)}</dd>
              <dt class="text-base-content/75">Steps</dt>
              <dd>{length(plan.steps)}</dd>
              <dt class="text-base-content/75">Sessions</dt>
              <dd>{plan.learning_days}</dd>
              <dt class="text-base-content/75">Finish</dt>
              <dd class={late?(plan, @deadline) && "text-error font-medium"}>
                {Calendar.strftime(plan.finish_date, "%d %b %Y")}
                <span :if={late?(plan, @deadline)} class="sr-only">(after your deadline)</span>
                <.icon
                  :if={late?(plan, @deadline)}
                  name="hero-exclamation-triangle-mini"
                  class="size-4"
                />
              </dd>
            </dl>
            <p :if={plan.stretch != []} class="mt-2 text-xs text-base-content/75">
              {length(plan.stretch)} stretch goals for later
            </p>
          </button>
        </div>

        <div class="alert alert-info alert-soft text-sm" id="recommendation">
          <.icon name="hero-light-bulb" class="size-5" />
          <span>
            <strong>{strategy_name(@preview.recommendation.strategy)}</strong>
            is recommended: {@preview.recommendation.reason}
          </span>
        </div>

        <.feasibility_alert :if={@feasibility} feasibility={@feasibility} profile={@profile} />

        <div :if={@plan && @plan.steps != []} id="plan-preview">
          <div class="mb-2 flex items-center justify-between">
            <h3 class="font-medium">{strategy_name(@plan.strategy)}: first steps</h3>
            <button
              type="button"
              class="btn btn-sm btn-primary"
              phx-click={if @has_active?, do: "ask_confirm", else: "start_path"}
              phx-value-action="switch_path"
              phx-value-strategy={@plan.strategy}
              id="start-path"
            >
              {if @has_active?, do: "Switch to this path", else: "Start this path"}
            </button>
          </div>
          <.step_list
            id="preview-steps"
            steps={Enum.take(@plan.steps, 6)}
            minutes_per_day={@minutes_per_day}
            labels={@labels}
            skill_names={@skill_names}
          />
          <p :if={length(@plan.steps) > 6} class="mt-2 text-xs text-base-content/75">
            …and {length(@plan.steps) - 6} more steps.
          </p>
        </div>
      </div>
    </section>
    """
  end

  attr :path, :map, required: true
  attr :progress, :map, required: true, doc: "from `Planning.progress/3`"
  attr :changes, :map, required: true, doc: "from `Planning.path_changes/5`"
  attr :minutes_per_day, :integer, required: true, doc: "the profile's current daily minutes"
  attr :labels, :map, required: true
  attr :completing, :integer, default: nil, doc: "id of the step whose done form is open"

  def active_path_card(assigns) do
    ~H"""
    <section
      class="card bg-base-100 border-2 border-primary"
      id="active-path"
      aria-labelledby="active-path-title"
    >
      <div class="card-body gap-4">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
          <h2 class="card-title text-base" id="active-path-title">
            <.icon name="hero-rocket-launch" class="size-5" />
            Your path: {strategy_name(@path.strategy)}
          </h2>
          <form
            phx-submit="set_start_date"
            id="start-date-form"
            class="flex items-center gap-2 text-sm"
          >
            <label for="path-started-on" class="text-base-content/80">Started</label>
            <input
              type="date"
              name="started_on"
              id="path-started-on"
              value={Date.to_iso8601(@path.started_on)}
              max={Date.to_iso8601(Date.utc_today())}
              class="input input-xs w-36"
            />
            <button class="btn btn-xs">Set</button>
          </form>
        </div>

        <div>
          <div class="mb-1 flex justify-between text-sm">
            <span>{@progress.finished} of {@progress.total} steps</span>
            <span>{@progress.percent}%</span>
          </div>
          <progress
            class="progress progress-primary w-full"
            value={@progress.percent}
            max="100"
            aria-label="Path progress"
            aria-valuetext={"#{@progress.percent} percent, #{@progress.finished} of #{@progress.total} steps"}
          ></progress>
        </div>

        <dl class="grid grid-cols-2 gap-3 sm:grid-cols-4" id="path-stats">
          <.stat label="Done" value={duration_text(@progress.done_minutes)} />
          <.stat label="Left to learn" value={duration_text(@progress.remaining_minutes)} />
          <.stat
            label={"Sessions of #{duration_text(@minutes_per_day)}"}
            value={ceil(@progress.remaining_minutes / @minutes_per_day)}
          />
          <.stat
            label="Finish"
            value={
              if @progress.finish_date,
                do: Calendar.strftime(@progress.finish_date, "%d %b %Y"),
                else: "Done"
            }
          />
        </dl>

        <.drift_alert progress={@progress} />

        <p
          :if={@minutes_per_day != @path.minutes_per_day}
          class="text-xs text-base-content/80"
          id="path-rescheduled"
        >
          <.icon name="hero-arrow-path-mini" class="size-4" />
          Rescheduled for {duration_text(@minutes_per_day)} a day (built for {duration_text(
            @path.minutes_per_day
          )}).
        </p>

        <.changes_banner diff={@changes.diff} />

        <div :if={@progress.next_step} class="rounded-box bg-primary/10 p-4" id="next-step">
          <p class="text-xs font-semibold uppercase tracking-wide text-base-content/80">Up next</p>
          <p class="text-lg font-semibold">{@progress.next_step.title}</p>
          <p class="text-sm text-base-content/80">
            {duration_text(@progress.next_step.minutes)} · {sessions(
              @progress.next_step.minutes,
              @minutes_per_day
            )}
          </p>
        </div>

        <ol class="space-y-2" id="active-steps" aria-label="Steps">
          <.active_step
            :for={step <- @path.steps}
            step={step}
            next?={@progress.next_step && step.id == @progress.next_step.id}
            completing?={step.id == @completing}
            minutes_per_day={@minutes_per_day}
            labels={@labels}
          />
        </ol>

        <details
          :if={@path.revisions != []}
          class="collapse collapse-arrow border border-base-300"
          id="path-revisions"
        >
          <summary class="collapse-title text-sm">Path changes ({length(@path.revisions)})</summary>
          <ul class="collapse-content space-y-2 text-sm">
            <li :for={revision <- @path.revisions}>
              <p class="font-medium">
                {Calendar.strftime(revision.inserted_at, "%d %b %Y %H:%M")}: {revision.summary}
              </p>
              <p :if={revision.added != []} class="text-base-content/80">
                Added: {Enum.join(revision.added, "; ")}
              </p>
              <p :if={revision.removed != []} class="text-base-content/80">
                Dropped: {Enum.join(revision.removed, "; ")}
              </p>
            </li>
          </ul>
        </details>
      </div>
    </section>
    """
  end

  attr :step, :map, required: true
  attr :next?, :boolean, required: true
  attr :completing?, :boolean, required: true
  attr :minutes_per_day, :integer, required: true
  attr :labels, :map, required: true

  defp active_step(assigns) do
    ~H"""
    <li
      class={[
        "flex gap-3 rounded-box border p-3",
        @next? && "border-primary",
        @step.status != :todo && "border-base-300 bg-base-200",
        (@step.status == :todo and not @next?) && "border-base-300"
      ]}
      id={"active-steps-#{@step.position}"}
    >
      <span
        :if={@step.status == :todo}
        class="badge badge-neutral badge-sm mt-0.5"
        aria-label={"Step #{@step.position}"}
      >
        {@step.position}
      </span>
      <.icon
        :if={@step.status != :todo}
        name="hero-check-circle-solid"
        class="mt-0.5 size-5 text-success"
      />
      <div class="flex-1">
        <div class="flex flex-wrap items-center gap-2">
          <span class={["font-medium", @step.status != :todo && "line-through decoration-1"]}>{@step.title}</span>
          <span class={[
            "badge badge-xs",
            @step.kind == :project && "badge-accent",
            @step.kind == :learn && "badge-ghost"
          ]}>
            {if @step.kind == :project, do: "build", else: "learn"}
          </span>
          <.goal_badge :for={goal_id <- @step.serves} info={@labels[goal_id]} />
        </div>
        <p class="text-xs text-base-content/80">
          <%= case @step.status do %>
            <% :done -> %>
              Done {Calendar.strftime(@step.completed_on, "%d %b")}
              {if @step.actual_minutes,
                do:
                  "· took #{duration_text(@step.actual_minutes)} (estimate #{duration_text(@step.minutes)})"}
            <% :skipped -> %>
              Already known · marked {Calendar.strftime(@step.completed_on, "%d %b")}
            <% :todo -> %>
              {duration_text(@step.minutes)} · {sessions(@step.minutes, @minutes_per_day)}
          <% end %>
        </p>
        <p :for={note <- @step.notes} :if={@step.status == :todo} class="text-xs text-success">
          {note}
        </p>

        <form
          :if={@completing?}
          phx-submit="complete_step"
          class="mt-2 flex flex-wrap items-end gap-2"
          id="complete-step-form"
        >
          <input type="hidden" name="step_id" value={@step.id} />
          <label class="flex flex-col text-xs" for="complete-step-minutes">
            How long did it take? (minutes, optional)
            <input
              type="number"
              name="minutes"
              id="complete-step-minutes"
              min="1"
              max="10000"
              value={@step.minutes}
              class="input input-sm w-40"
              phx-mounted={JS.focus()}
            />
          </label>
          <button class="btn btn-sm btn-primary">Save</button>
          <button type="button" class="btn btn-sm btn-ghost" phx-click="cancel_complete">Cancel</button>
        </form>
      </div>
      <div class="flex flex-col items-end gap-1">
        <button
          :if={@step.status == :todo and not @completing?}
          type="button"
          class={["btn btn-xs", @next? && "btn-primary"]}
          phx-click="open_complete"
          phx-value-id={@step.id}
          id={"complete-#{@step.id}"}
        >
          <.icon name="hero-check" class="size-4" /> Done
        </button>
        <button
          :if={@step.status == :todo and not @completing?}
          type="button"
          class="btn btn-xs btn-ghost"
          phx-click="know_step"
          phx-value-id={@step.id}
          id={"know-#{@step.id}"}
        >
          I know this
        </button>
        <button
          :if={@step.status != :todo}
          type="button"
          class="btn btn-xs btn-ghost"
          phx-click="reopen_step"
          phx-value-id={@step.id}
          id={"reopen-#{@step.id}"}
          aria-label={"Undo: mark #{@step.title} as not done"}
        >
          <.icon name="hero-arrow-uturn-left" class="size-4" /> Undo
        </button>
      </div>
    </li>
    """
  end

  attr :progress, :map, required: true

  defp drift_alert(assigns) do
    ~H"""
    <div
      id="drift"
      role={if @progress.drift.status == :behind, do: "alert", else: "status"}
      class={[
        "alert alert-soft text-sm",
        @progress.drift.status == :behind && "alert-warning",
        @progress.drift.status == :ahead && "alert-success",
        @progress.drift.status in [:on_track, :not_started] && "alert-info"
      ]}
    >
      <.icon name={drift_icon(@progress.drift.status)} class="size-5" />
      <div>
        <p><strong>{drift_title(@progress.drift.status)}</strong> {@progress.drift.message}</p>
        <p :if={@progress.pace} class="text-xs">
          Your pace: steps take you {pace_text(@progress.pace)} the estimate, so the time left is adjusted.
        </p>
      </div>
    </div>
    """
  end

  attr :diff, :map, required: true

  defp changes_banner(assigns) do
    ~H"""
    <div
      :if={@diff.added != [] or @diff.removed != []}
      class="alert alert-warning alert-soft text-sm"
      id="path-changes"
      role="status"
    >
      <.icon name="hero-arrows-right-left" class="size-5" />
      <div class="flex-1">
        <p>
          <strong>Your goals, skills or gaps changed since this path was built.</strong>
          Re-planning keeps every finished step.
        </p>
        <p :if={@diff.added != []}>
          + {length(@diff.added)} new: {@diff.added |> Enum.take(4) |> Enum.map_join("; ", & &1.title)}{if length(
                                                                                                             @diff.added
                                                                                                           ) >
                                                                                                             4,
                                                                                                           do:
                                                                                                             "…"}
        </p>
        <p :if={@diff.removed != []}>
          − {length(@diff.removed)} no longer needed: {@diff.removed
          |> Enum.take(4)
          |> Enum.map_join("; ", & &1.title)}{if length(@diff.removed) > 4, do: "…"}
        </p>
      </div>
      <button
        type="button"
        class="btn btn-sm btn-primary"
        phx-click="ask_confirm"
        phx-value-action="replan"
        id="replan"
      >
        Update my path
      </button>
    </div>
    """
  end

  defp drift_icon(:behind), do: "hero-exclamation-triangle"
  defp drift_icon(:ahead), do: "hero-bolt"
  defp drift_icon(_status), do: "hero-information-circle"

  defp drift_title(:behind), do: "Behind schedule."
  defp drift_title(:ahead), do: "Ahead of schedule."
  defp drift_title(:not_started), do: "Just started."
  defp drift_title(:on_track), do: "On track."

  defp pace_text(pace) when pace > 1.05, do: "#{round((pace - 1) * 100)}% longer than"
  defp pace_text(pace) when pace < 0.95, do: "#{round((1 - pace) * 100)}% less time than"
  defp pace_text(_pace), do: "about as long as"

  attr :label, :string, required: true
  attr :value, :any, required: true

  defp stat(assigns) do
    ~H"""
    <div class="rounded-box bg-base-200 px-3 py-2">
      <dt class="text-xs text-base-content/80">{@label}</dt>
      <dd class="text-lg font-semibold">{@value}</dd>
    </div>
    """
  end

  attr :feasibility, :map, required: true
  attr :profile, :map, required: true

  defp feasibility_alert(assigns) do
    ~H"""
    <div
      id="feasibility"
      role={if @feasibility.level == :ok, do: "status", else: "alert"}
      class={[
        "alert alert-soft text-sm",
        @feasibility.level == :ok && "alert-success",
        @feasibility.level == :warning && "alert-warning",
        @feasibility.level == :alert && "alert-error"
      ]}
    >
      <.icon
        name={
          if @feasibility.level == :ok, do: "hero-check-circle", else: "hero-exclamation-triangle"
        }
        class="size-5"
      />
      <div>
        <p>
          <strong>{feasibility_title(@feasibility.level)}</strong>
          {@feasibility.message}
        </p>
      </div>
      <button
        :if={@feasibility.suggested_minutes}
        type="button"
        class="btn btn-sm"
        phx-click="apply_minutes"
        phx-value-minutes={@feasibility.suggested_minutes}
        id="apply-minutes"
      >
        Use {@feasibility.suggested_minutes} min a day
      </button>
    </div>
    """
  end

  defp feasibility_title(:ok), do: "Realistic."
  defp feasibility_title(:warning), do: "Check your time."
  defp feasibility_title(:alert), do: "Not realistic."

  attr :id, :string, required: true, doc: "prefix for step ids, unique per list"
  attr :steps, :list, required: true
  attr :minutes_per_day, :integer, required: true
  attr :labels, :map, required: true
  attr :skill_names, :map, required: true

  def step_list(assigns) do
    ~H"""
    <ol class="space-y-2" id={@id} aria-label="Steps">
      <li
        :for={{step, i} <- Enum.with_index(@steps, 1)}
        class="flex gap-3 rounded-box border border-base-300 p-3"
        id={"#{@id}-#{i}"}
      >
        <span
          class="badge badge-neutral badge-sm mt-0.5"
          aria-label={"Step #{Map.get(step, :position) || i}"}
        >
          {Map.get(step, :position) || i}
        </span>
        <div class="flex-1">
          <div class="flex flex-wrap items-center gap-2">
            <span class="font-medium">{step.title}</span>
            <span class={[
              "badge badge-xs",
              step.kind == :project && "badge-accent",
              step.kind == :learn && "badge-ghost"
            ]}>
              {if step.kind == :project, do: "build", else: "learn"}
            </span>
            <.goal_badge :for={goal_id <- step.serves} info={@labels[goal_id]} />
          </div>
          <p class="text-xs text-base-content/80">
            {duration_text(step.minutes)} · {sessions(step.minutes, @minutes_per_day)}
          </p>
          <p :for={note <- step.notes} class="text-xs text-success">{note}</p>
        </div>
      </li>
    </ol>
    """
  end

  defp blurb(strategy), do: Map.fetch!(@strategy_blurbs, strategy)

  defp late?(_plan, nil), do: false
  defp late?(plan, deadline), do: Date.after?(plan.finish_date, deadline)

  defp sessions(minutes, per_day) do
    case ceil(minutes / per_day) do
      1 -> "1 session"
      n -> "#{n} sessions of #{duration_text(per_day)}"
    end
  end
end
