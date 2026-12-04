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
  attr :session, :map, default: nil, doc: "the running study session, if any"
  attr :week, :map, required: true, doc: "sessions and minutes in the last 7 days"
  attr :minutes_per_day, :integer, required: true, doc: "the profile's current daily minutes"
  attr :labels, :map, required: true
  attr :completing, :integer, default: nil, doc: "id of the step whose done form is open"
  attr :logging, :integer, default: nil, doc: "id of the step whose log-time form is open"

  def active_path_card(assigns) do
    assigns =
      assigns
      |> assign(:status, path_status(assigns.path, assigns.progress, assigns.week, assigns.session))
      |> assign(:session_step, assigns.session && Enum.find(assigns.path.steps, &(&1.id == assigns.session.path_step_id)))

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

        <.today_panel
          status={@status}
          path={@path}
          progress={@progress}
          session={@session}
          session_step={@session_step}
          week={@week}
          minutes_per_day={@minutes_per_day}
          completing={@completing}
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
          <.stat label="Studied" value={duration_text(@progress.done_minutes)} />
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

        <div>
          <h3 class="mb-2 font-semibold">All steps</h3>
          <ol class="space-y-2" id="active-steps" aria-label="Steps">
            <.active_step
              :for={step <- @path.steps}
              step={step}
              next?={@progress.next_step != nil and step.id == @progress.next_step.id}
              running?={@session != nil and @session.path_step_id == step.id}
              can_start?={is_nil(@session) and @status != :paused}
              completing?={step.id == @completing}
              minutes_per_day={@minutes_per_day}
              labels={@labels}
            />
          </ol>
        </div>

        <details class="collapse collapse-arrow border border-base-300" id="path-settings">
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
                max={Date.to_iso8601(Date.utc_today())}
                class="input input-sm w-40"
              />
              <button class="btn btn-sm">Save</button>
              <span class="text-xs text-base-content/75">If you began earlier, set the real date so the schedule is fair.</span>
            </form>
            <p :if={@path.paused_days > 0} class="text-base-content/80">
              Paused for {@path.paused_days} days in total; those days are left out of the schedule.
            </p>
            <div :if={@path.revisions != []} id="path-revisions">
              <p class="font-medium">Path changes ({length(@path.revisions)})</p>
              <ul class="mt-1 space-y-2">
                <li :for={revision <- @path.revisions}>
                  <p>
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
        <li><strong>Start a session</strong> on the step up next. A timer runs while you study.</li>
        <li>
          <strong>Stop</strong>
          when you finish for the day. The time is logged on the step. Forgot the timer? Use <em>Log time</em>.
        </li>
        <li>
          <strong>Mark the step done</strong>
          when you can do what it says, or <em>I know this</em>
          to skip it. Your skill level goes up.
        </li>
        <li>
          Your logged time is compared with the schedule: you see if you are on track, behind or ahead, and the finish date adjusts.
        </li>
        <li>
          Going on holiday? <strong>Pause the path</strong>; paused days don't count as falling behind.
        </li>
      </ol>
    </details>
    """
  end

  attr :status, :atom, required: true
  attr :path, :map, required: true
  attr :progress, :map, required: true
  attr :session, :map, default: nil
  attr :session_step, :map, default: nil
  attr :week, :map, required: true
  attr :minutes_per_day, :integer, required: true
  attr :completing, :integer, default: nil
  attr :logging, :integer, default: nil

  defp today_panel(%{status: :paused} = assigns) do
    ~H"""
    <div class="rounded-box border border-warning bg-warning/10 p-4" id="today">
      <p class="font-semibold">
        <.icon name="hero-pause-circle" class="size-5" />
        Paused since {Calendar.strftime(@path.paused_on, "%d %b %Y")}
      </p>
      <p class="text-sm text-base-content/80">
        Your schedule waits. Nothing counts as behind while the path is paused.
      </p>
      <button
        type="button"
        class="btn btn-sm btn-primary mt-3"
        phx-click="resume_path"
        id="resume-path"
      >
        <.icon name="hero-play" class="size-4" /> Resume path
      </button>
    </div>
    """
  end

  defp today_panel(%{status: :complete} = assigns) do
    ~H"""
    <div class="rounded-box border border-success bg-success/10 p-4" id="today">
      <p class="text-lg font-semibold"><.icon name="hero-trophy" class="size-5" /> Path complete</p>
      <p class="text-sm text-base-content/80">
        Every step is finished. Add a goal to plan what comes next.
      </p>
    </div>
    """
  end

  defp today_panel(%{session: %{}} = assigns) do
    ~H"""
    <div class="rounded-box border-2 border-primary bg-primary/10 p-4" id="today">
      <p class="text-xs font-semibold uppercase tracking-wide text-base-content/80">
        Session running
      </p>
      <p class="text-lg font-semibold">{@session_step && @session_step.title}</p>
      <div
        id={"session-timer-#{@session.id}"}
        phx-hook=".SessionTimer"
        phx-update="ignore"
        data-started={DateTime.to_iso8601(@session.started_at)}
        data-target={@minutes_per_day * 60}
        class="mt-2"
      >
        <p class="text-3xl font-semibold tabular-nums">
          <span data-role="elapsed" role="timer" aria-label="Time studied in this session">0:00</span>
          <span class="text-base font-normal text-base-content/75">of {duration_text(@minutes_per_day)} today</span>
        </p>
        <progress
          class="progress progress-primary w-full"
          data-role="bar"
          value="0"
          max={@minutes_per_day * 60}
          aria-label="Session progress"
        ></progress>
        <p data-role="done" hidden class="text-sm text-success" aria-live="polite">
          Today's time is in. Stop now, or keep going if you're in the flow.
        </p>
      </div>
      <div class="mt-3 flex flex-wrap gap-2">
        <button type="button" class="btn btn-primary" phx-click="stop_session" id="stop-session">
          <.icon name="hero-stop" class="size-4" /> Stop and log time
        </button>
        <button
          type="button"
          class="btn btn-ghost"
          phx-click="ask_confirm"
          phx-value-action="cancel_session"
          id="cancel-session"
        >
          Discard session
        </button>
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".SessionTimer">
      export default {
        mounted() {
          this.tick()
          this.interval = setInterval(() => this.tick(), 1000)
        },
        destroyed() {
          clearInterval(this.interval)
        },
        tick() {
          const started = Date.parse(this.el.dataset.started)
          const target = parseInt(this.el.dataset.target, 10)
          const seconds = Math.max(0, Math.floor((Date.now() - started) / 1000))
          const minutes = Math.floor(seconds / 60)
          const rest = String(seconds % 60).padStart(2, "0")
          this.el.querySelector("[data-role=elapsed]").textContent = `${minutes}:${rest}`
          this.el.querySelector("[data-role=bar]").value = Math.min(seconds, target)
          this.el.querySelector("[data-role=done]").hidden = seconds < target
        }
      }
    </script>
    """
  end

  defp today_panel(assigns) do
    assigns = assign(assigns, :step, assigns.progress.next_step)

    ~H"""
    <div class="rounded-box border border-primary bg-primary/5 p-4" id="today">
      <div class="flex flex-wrap items-baseline justify-between gap-2">
        <p class="text-xs font-semibold uppercase tracking-wide text-base-content/80">Up next</p>
        <p class="text-xs text-base-content/80" id="week-summary">
          Last 7 days: {@week.sessions} {if @week.sessions == 1, do: "session", else: "sessions"} · {duration_text(
            @week.minutes
          )}
        </p>
      </div>
      <p class="text-lg font-semibold" id="next-step">{@step.title}</p>
      <.step_meter step={@step} />
      <div class="mt-3 flex flex-wrap gap-2">
        <button
          type="button"
          class="btn btn-primary"
          phx-click="start_session"
          phx-value-id={@step.id}
          id="start-session"
        >
          <.icon name="hero-play" class="size-4" /> Start a {duration_text(@minutes_per_day)} session
        </button>
        <button type="button" class="btn" phx-click="open_log" phx-value-id={@step.id} id="open-log">
          <.icon name="hero-clock" class="size-4" /> Log time
        </button>
        <button
          type="button"
          class="btn"
          phx-click="open_complete"
          phx-value-id={@step.id}
          id="today-complete"
        >
          <.icon name="hero-check" class="size-4" /> Mark done
        </button>
        <button
          type="button"
          class="btn btn-ghost"
          phx-click="know_step"
          phx-value-id={@step.id}
          id="today-know"
        >
          I know this
        </button>
      </div>
      <.log_form :if={@logging == @step.id} step={@step} />
      <.complete_form :if={@completing == @step.id} step={@step} />
    </div>
    """
  end

  attr :step, :map, required: true

  defp step_meter(assigns) do
    ~H"""
    <div class="mt-1 text-sm text-base-content/80">
      <%= if @step.logged_minutes > 0 do %>
        {duration_text(@step.logged_minutes)} logged of about {duration_text(@step.minutes)}
        <progress
          class="progress progress-success w-full"
          value={min(@step.logged_minutes, @step.minutes)}
          max={@step.minutes}
          aria-label={"Time logged on #{@step.title}"}
        ></progress>
      <% else %>
        About {duration_text(@step.minutes)} · not started yet
      <% end %>
    </div>
    """
  end

  attr :step, :map, required: true

  defp log_form(assigns) do
    ~H"""
    <form phx-submit="log_minutes" class="mt-3 flex flex-wrap items-end gap-2" id="log-form">
      <input type="hidden" name="step_id" value={@step.id} />
      <label class="flex flex-col text-xs" for="log-minutes">
        Minutes you studied
        <input
          type="number"
          name="minutes"
          id="log-minutes"
          min="1"
          max="240"
          value="20"
          required
          class="input input-sm w-32"
          phx-mounted={JS.focus()}
        />
      </label>
      <button class="btn btn-sm btn-primary">Log</button>
      <button type="button" class="btn btn-sm btn-ghost" phx-click="cancel_log">Cancel</button>
    </form>
    """
  end

  attr :step, :map, required: true

  defp complete_form(assigns) do
    ~H"""
    <form
      phx-submit="complete_step"
      class="mt-3 flex flex-wrap items-end gap-2"
      id="complete-step-form"
    >
      <input type="hidden" name="step_id" value={@step.id} />
      <label class="flex flex-col text-xs" for="complete-step-minutes">
        Total time this step took (minutes, optional)
        <input
          type="number"
          name="minutes"
          id="complete-step-minutes"
          min="1"
          max="10000"
          value={if @step.logged_minutes > 0, do: @step.logged_minutes, else: @step.minutes}
          class="input input-sm w-40"
          phx-mounted={JS.focus()}
        />
      </label>
      <button class="btn btn-sm btn-primary">Mark done</button>
      <button type="button" class="btn btn-sm btn-ghost" phx-click="cancel_complete">Cancel</button>
    </form>
    """
  end

  attr :step, :map, required: true
  attr :next?, :boolean, required: true
  attr :running?, :boolean, required: true
  attr :can_start?, :boolean, required: true
  attr :completing?, :boolean, required: true
  attr :minutes_per_day, :integer, required: true
  attr :labels, :map, required: true

  defp active_step(assigns) do
    assigns = assign(assigns, :state, step_state(assigns.step, assigns.running?))

    ~H"""
    <li
      class={[
        "flex gap-3 rounded-box border p-3",
        @running? && "border-primary bg-primary/5",
        @step.status != :todo && "border-base-300 bg-base-200",
        (@step.status == :todo and not @running?) && "border-base-300"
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
          <span class={["badge badge-xs", state_class(@state)]}>{state_label(@state)}</span>
          <span :if={@next? and @state != :running} class="badge badge-xs badge-primary badge-outline">up next</span>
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
              <%= if @step.logged_minutes > 0 do %>
                {duration_text(@step.logged_minutes)} logged of about {duration_text(@step.minutes)}
              <% else %>
                About {duration_text(@step.minutes)} · {sessions(@step.minutes, @minutes_per_day)}
              <% end %>
          <% end %>
        </p>
        <p :for={note <- @step.notes} :if={@step.status == :todo} class="text-xs text-success">
          {note}
        </p>
        <.complete_form :if={@completing? and not @next?} step={@step} />
      </div>
      <div class="flex flex-col items-end gap-1">
        <button
          :if={@step.status == :todo and @can_start? and not @next?}
          type="button"
          class="btn btn-xs btn-ghost"
          phx-click="start_session"
          phx-value-id={@step.id}
          id={"start-#{@step.id}"}
          aria-label={"Start a session on #{@step.title}"}
        >
          <.icon name="hero-play" class="size-4" /> Start
        </button>
        <button
          :if={@step.status == :todo and not @completing?}
          type="button"
          class="btn btn-xs btn-ghost"
          phx-click="open_complete"
          phx-value-id={@step.id}
          id={"complete-#{@step.id}"}
          aria-label={"Mark #{@step.title} done"}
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
          aria-label={"I already know #{@step.title}"}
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

  defp step_state(_step, true), do: :running
  defp step_state(%{status: :done}, _running), do: :done
  defp step_state(%{status: :skipped}, _running), do: :known
  defp step_state(%{logged_minutes: logged}, _running) when logged > 0, do: :in_progress
  defp step_state(_step, _running), do: :not_started

  defp state_label(:running), do: "session running"
  defp state_label(:done), do: "done"
  defp state_label(:known), do: "already known"
  defp state_label(:in_progress), do: "in progress"
  defp state_label(:not_started), do: "not started"

  defp state_class(:running), do: "badge-primary"
  defp state_class(:done), do: "badge-success"
  defp state_class(:known), do: "badge-success badge-outline"
  defp state_class(:in_progress), do: "badge-info"
  defp state_class(:not_started), do: "badge-ghost"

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
