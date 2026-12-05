defmodule SkillPathWeb.PathComponents do
  @moduledoc """
  The active path card on the Path tab: progress, drift, advice, pending
  re-plans and the steps. The plan options, the Today card and the step
  pane live in `SkillPathWeb.PlanComponents`, `SkillPathWeb.TodayComponents`
  and `SkillPathWeb.StepPaneComponents`.
  """
  use SkillPathWeb, :html

  import SkillPathWeb.PathFormat
  import SkillPathWeb.PlanComponents, only: [strategy_name: 1]
  import SkillPathWeb.StepPaneComponents, only: [step_pane: 1]
  import SkillPathWeb.TodayComponents, only: [today_card: 1]

  alias SkillPathWeb.LocalTime
  alias SkillPathWeb.PlanComponents

  attr :path, :map, required: true
  attr :progress, :map, required: true, doc: "from `Planning.progress/3`"
  attr :changes, :map, required: true, doc: "from `Planning.path_changes/5`"
  attr :session, :map, default: nil, doc: "the running study session, if any"
  attr :week, :map, required: true, doc: "sessions and minutes in the last 7 days"
  attr :minutes_per_day, :integer, required: true, doc: "the profile's current daily minutes"
  attr :labels, :map, required: true
  attr :logging, :integer, default: nil, doc: "id of the step whose log-time form is open"
  attr :pane, :map, required: true, doc: "the selected step, its sessions and edit state"
  attr :ai, :map, default: %{}, doc: "running and finished AI jobs, see `SkillPathWeb.AIAsync`"
  attr :utc_offset, :integer, default: 0, doc: "the learner's clock, see `SkillPathWeb.LocalTime`"

  def active_path_card(assigns) do
    assigns = assign(assigns, :status, path_status(assigns.path, assigns.progress, assigns.week, assigns.session))

    ~H"""
    <section
      class="card bg-base-100 border-2 border-primary"
      id="active-path"
      aria-labelledby="active-path-title"
    >
      <div class="card-body gap-4">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="card-title text-base" id="active-path-title">
            <.icon name="hero-rocket-launch" class="size-5" />
            Your path: {strategy_name(@path.strategy)}
            <span class={["badge badge-sm", status_class(@status)]} id="path-status">{status_label(
              @status
            )}</span>
          </h2>
          <button
            :if={@status not in [:paused, :complete]}
            type="button"
            class="btn btn-sm btn-ghost"
            phx-click="pause_path"
            id="pause-path"
          >
            <.icon name="hero-pause" class="size-4" /> Pause path
          </button>
        </div>

        <.how_it_works open?={@status == :not_started} />

        <.today_card
          path={@path}
          progress={@progress}
          session={@session}
          week={@week}
          minutes_per_day={@minutes_per_day}
          logging={@logging}
        />

        <div>
          <div class="mb-1 flex justify-between text-sm">
            <span>{@progress.finished} of {@progress.total} steps finished</span>
            <span>{@progress.percent}% of the time</span>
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
          <.stat id="stat-studied" label="Studied" value={duration_text(@progress.studied_minutes)} />
          <.stat
            id="stat-left"
            label="Study time left"
            value={PlanComponents.study_hours(@progress.remaining_minutes)}
          />
          <.stat
            id="stat-sessions"
            label={"Sessions of #{duration_text(@minutes_per_day)}"}
            value={ceil(@progress.remaining_minutes / @minutes_per_day)}
          />
          <.stat
            id="stat-finish"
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

        <.path_advice ai={@ai[:advice]} />

        <div class="grid gap-4 lg:grid-cols-5">
          <div class="lg:col-span-3">
            <h3 class="mb-2 font-semibold">All steps</h3>
            <p class="mb-2 text-xs text-base-content/75">
              Select a step to see its sessions, notes and actions.
            </p>
            <ol class="space-y-2" id="active-steps" aria-label="Steps">
              <.active_step
                :for={step <- @path.steps}
                step={step}
                next?={@progress.next_step != nil and step.id == @progress.next_step.id}
                running?={@session != nil and @session.path_step_id == step.id}
                selected?={@pane.step != nil and @pane.step.id == step.id}
                minutes_per_day={@minutes_per_day}
                labels={@labels}
              />
            </ol>
          </div>
          <div class="lg:col-span-2">
            <.step_pane
              :if={@pane.step}
              pane={@pane}
              utc_offset={@utc_offset}
              pace={@progress.pace}
              minutes_per_day={@minutes_per_day}
              can_start?={is_nil(@session) and @status != :paused}
              running?={@session != nil and @session.path_step_id == @pane.step.id}
              logging={@logging}
              coach={@ai[{:coach, @pane.step.id}]}
            />
          </div>
        </div>

        <details
          class="collapse collapse-arrow border border-base-300"
          id="path-settings"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <summary class="collapse-title text-sm">Path settings and history</summary>
          <div class="collapse-content space-y-3 text-sm">
            <form
              phx-submit="set_start_date"
              id="start-date-form"
              class="flex flex-wrap items-center gap-2"
            >
              <label for="path-started-on">Started on</label>
              <input
                type="date"
                name="started_on"
                id="path-started-on"
                value={Date.to_iso8601(@path.started_on)}
                max={Date.to_iso8601(LocalTime.today(@utc_offset))}
                class="input input-sm w-40"
              />
              <button class="btn btn-sm">Save</button>
              <span class="text-xs text-base-content/75">If you began earlier, set the real date so the schedule is fair.</span>
            </form>
            <p :if={@path.paused_days > 0} class="text-base-content/80">
              Paused for {@path.paused_days} days in total; those days are left out of the schedule.
            </p>
            <p :if={@path.dismissed_steps != []} class="text-base-content/80">
              {length(@path.dismissed_steps)} deleted {if length(@path.dismissed_steps) == 1,
                do: "step is",
                else: "steps are"} kept out of re-plans.
            </p>
            <div :if={@path.revisions != []} id="path-revisions">
              <p class="font-medium">Path changes ({length(@path.revisions)})</p>
              <ul class="mt-1 space-y-2">
                <li :for={revision <- @path.revisions}>
                  <p>
                    {LocalTime.format(revision.inserted_at, @utc_offset, "%d %b %Y %H:%M")}: {revision.summary}
                  </p>
                  <p :if={revision.added != []} class="text-base-content/80">
                    Added: {Enum.join(revision.added, "; ")}
                  </p>
                  <p :if={revision.removed != []} class="text-base-content/80">
                    Dropped: {Enum.join(revision.removed, "; ")}
                  </p>
                </li>
              </ul>
            </div>
          </div>
        </details>
      </div>
    </section>
    """
  end

  attr :open?, :boolean, required: true

  defp how_it_works(assigns) do
    ~H"""
    <details
      class="rounded-box border border-base-300 bg-base-200 px-4 py-2 text-sm"
      id="how-it-works"
      open={@open?}
    >
      <summary class="cursor-pointer font-medium">How progress works</summary>
      <ol class="mt-2 list-decimal space-y-1 pl-5">
        <li>
          <strong>Start a session</strong>
          on the step up next. A timer runs while you study; add notes as you go.
        </li>
        <li>
          <strong>Stop</strong>
          when you finish for the day. The time is logged on the step. Forgot the timer? Use <em>Log time</em>.
        </li>
        <li>
          <strong>Mark the step done</strong>
          when you can do what it says, or <em>I know this</em>
          to skip it. Your skill level goes up.
        </li>
        <li>Select any step to see its sessions and notes, or to edit or delete it.</li>
        <li>
          Your logged time is compared with the schedule: on track, behind or ahead, and the finish date adjusts.
        </li>
        <li>
          Going on holiday? <strong>Pause the path</strong>; paused days don't count as falling behind.
        </li>
      </ol>
    </details>
    """
  end

  attr :step, :map, required: true
  attr :next?, :boolean, required: true
  attr :running?, :boolean, required: true
  attr :selected?, :boolean, required: true
  attr :minutes_per_day, :integer, required: true
  attr :labels, :map, required: true

  defp active_step(assigns) do
    assigns = assign(assigns, :state, step_state(assigns.step, assigns.running?))

    ~H"""
    <li
      class={[
        "flex gap-3 rounded-box border p-3 transition",
        @selected? && "border-primary ring-2 ring-primary/30",
        not @selected? && @running? && "border-primary bg-primary/5",
        (not @selected? and not @running? and @step.status != :todo) && "border-base-300 bg-base-200",
        (not @selected? and not @running? and @step.status == :todo) && "border-base-300"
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
          <button
            type="button"
            class={[
              "link link-hover text-left font-medium",
              @step.status != :todo && "line-through decoration-1"
            ]}
            phx-click="select_step"
            phx-value-id={@step.id}
            aria-pressed={to_string(@selected?)}
            aria-controls="step-pane"
            id={"select-step-#{@step.id}"}
          >
            {@step.title}
          </button>
          <span class={["badge badge-xs", state_class(@state)]}>{state_label(@state)}</span>
          <span :if={@next? and @state != :running} class="badge badge-xs badge-primary badge-outline">up next</span>
          <.goal_badge :for={goal_id <- @step.serves} info={@labels[goal_id]} />
        </div>
        <p class="text-xs text-base-content/80">
          <%= case @step.status do %>
            <% :done -> %>
              Done {Calendar.strftime(@step.completed_on, "%d %b")}
              {if @step.actual_minutes, do: "· took #{duration_text(@step.actual_minutes)}"}
            <% :skipped -> %>
              Already known
            <% :todo -> %>
              <%= if @step.logged_minutes > 0 do %>
                {duration_text(@step.logged_minutes)} done of about {duration_text(@step.minutes)}
              <% else %>
                About {duration_text(@step.minutes)} · {sessions(@step.minutes, @minutes_per_day)}
              <% end %>
          <% end %>
        </p>
      </div>
    </li>
    """
  end

  defp path_status(%{paused_on: %Date{}}, _progress, _week, _session), do: :paused
  defp path_status(_path, %{next_step: nil}, _week, _session), do: :complete
  defp path_status(_path, %{done_minutes: 0}, %{sessions: 0}, nil), do: :not_started
  defp path_status(_path, _progress, _week, _session), do: :in_progress

  defp status_label(:paused), do: "Paused"
  defp status_label(:complete), do: "Complete"
  defp status_label(:not_started), do: "Not started"
  defp status_label(:in_progress), do: "In progress"

  defp status_class(:paused), do: "badge-warning"
  defp status_class(:complete), do: "badge-success"
  defp status_class(:not_started), do: "badge-ghost"
  defp status_class(:in_progress), do: "badge-info"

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
        @progress.drift.status in [:on_track, :not_started, :paused] && "alert-info"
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

  attr :ai, :map, default: nil

  # "How am I doing?": the AI (or the rules) reads progress and pending changes.
  defp path_advice(assigns) do
    ~H"""
    <div class="space-y-2" id="path-advice-box">
      <button
        type="button"
        class="btn btn-sm btn-outline btn-primary"
        phx-click="explain_path"
        id="explain-path"
        disabled={match?(%{state: :running}, @ai)}
      >
        <.icon name="hero-sparkles" class="size-4" /> How am I doing?
      </button>
      <.ai_status id="advice-status" status={@ai} label="advice on your path" retry="explain_path" />
      <div
        :if={match?(%{state: :done, value: %{}}, @ai)}
        class="rounded-box border border-primary/40 bg-primary/5 p-3 text-sm"
        id="path-advice"
        role="status"
      >
        <p>{@ai.value.summary}</p>
        <ul class="mt-2 space-y-1">
          <li :for={action <- @ai.value.actions} class="flex flex-wrap items-center gap-2">
            <.icon name={advice_icon(action.kind)} class="size-4 shrink-0" />
            <span class="flex-1">{action.text}</span>
            <button
              :if={action.kind == :replan}
              type="button"
              class="btn btn-xs btn-primary"
              phx-click="ask_confirm"
              phx-value-action="replan"
              id="advice-replan"
            >
              Update my path
            </button>
            <button
              :if={action.kind == :resume}
              type="button"
              class="btn btn-xs btn-primary"
              phx-click="resume_path"
              id="advice-resume"
            >
              Resume
            </button>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  defp advice_icon(:replan), do: "hero-arrows-right-left"
  defp advice_icon(:resume), do: "hero-play"
  defp advice_icon(:more_time), do: "hero-clock"
  defp advice_icon(:less_time), do: "hero-clock"
  defp advice_icon(:keep_going), do: "hero-check"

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
        <p :if={@diff.added != []}>+ {length(@diff.added)} new: {titles(@diff.added)}</p>
        <p :if={@diff.removed != []}>
          − {length(@diff.removed)} no longer needed: {titles(@diff.removed)}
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

  defp titles(steps) do
    shown = steps |> Enum.take(4) |> Enum.map_join("; ", & &1.title)
    if length(steps) > 4, do: shown <> "…", else: shown
  end

  defp drift_icon(:behind), do: "hero-exclamation-triangle"
  defp drift_icon(:paused), do: "hero-pause-circle"
  defp drift_icon(:ahead), do: "hero-bolt"
  defp drift_icon(_status), do: "hero-information-circle"

  defp drift_title(:behind), do: "Behind schedule."
  defp drift_title(:paused), do: "Paused."
  defp drift_title(:ahead), do: "Ahead of schedule."
  defp drift_title(:not_started), do: "Just started."
  defp drift_title(:on_track), do: "On track."

  defp pace_text(pace) when pace > 1.05, do: "#{round((pace - 1) * 100)}% longer than"
  defp pace_text(pace) when pace < 0.95, do: "#{round((1 - pace) * 100)}% less time than"
  defp pace_text(_pace), do: "about as long as"

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :value, :any, required: true

  defp stat(assigns) do
    ~H"""
    <div class="rounded-box bg-base-200 px-3 py-2" id={@id}>
      <dt class="text-xs text-base-content/80">{@label}</dt>
      <dd class="text-lg font-semibold">{@value}</dd>
    </div>
    """
  end
end
