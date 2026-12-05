defmodule SkillPathWeb.PathComponents do
  @moduledoc "The learning path section of the profile page."
  use SkillPathWeb, :html

  alias SkillPath.Planning.Comparison
  alias SkillPath.Planning.Progress
  alias SkillPath.Planning.StudySession
  alias SkillPathWeb.LocalTime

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
  attr :current, :atom, default: nil, doc: "the active path's strategy, if any"
  attr :framed, :boolean, default: true, doc: "false inside a collapse that already has the title and border"

  def plans_card(assigns) do
    plan = Enum.find(assigns.preview.plans, &(&1.strategy == assigns.selected))

    assigns =
      assigns
      |> assign(:plan, plan)
      |> assign(:feasibility, plan && assigns.preview.feasibility[plan.strategy])
      |> assign(:recommended, Enum.find(assigns.preview.plans, &(&1.strategy == assigns.preview.recommendation.strategy)))

    ~H"""
    <section
      class={[@framed && "card bg-base-100 border border-base-300"]}
      id="plans-card"
      aria-labelledby={@framed && "plans-title"}
      aria-label={!@framed && "Compare or switch plans"}
    >
      <div class={["flex flex-col gap-4", @framed && "card-body"]}>
        <h2 :if={@framed} class="card-title text-base" id="plans-title">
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
              "flex flex-col justify-start rounded-box border p-4 text-left transition hover:border-primary",
              plan.strategy == @selected && "border-primary ring-2 ring-primary/30",
              plan.strategy != @selected && "border-base-300"
            ]}
          >
            <div class="flex items-center justify-between gap-2">
              <span class="font-semibold">{strategy_name(plan.strategy)}</span>
              <span class="flex flex-wrap justify-end gap-1">
                <span
                  :if={plan.strategy == @current}
                  class="badge badge-sm badge-success"
                  id={"current-#{plan.strategy}"}
                >
                  Your path
                </span>
                <span
                  :if={plan.strategy == @preview.recommendation.strategy}
                  class="badge badge-sm badge-primary"
                >
                  Recommended
                </span>
              </span>
            </div>
            <p class="mt-1 text-xs text-base-content/80">{blurb(plan.strategy)}</p>
            <dl class="mt-3 grid grid-cols-2 gap-1 text-sm">
              <dt class="text-base-content/75">Study time</dt>
              <dd title="Hours of study in total, spread over the sessions below; not calendar time">
                {study_hours(plan.total_minutes)}
              </dd>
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
            <p class="mt-2 flex items-center gap-1 text-xs" id={"plan-fit-#{plan.strategy}"}>
              <.icon
                name={fit_icon(@preview.feasibility[plan.strategy].level)}
                class={["size-4", fit_class(@preview.feasibility[plan.strategy].level)]}
              />
              {fit_text(@preview.feasibility[plan.strategy].level)}
            </p>
            <p :if={plan.stretch != []} class="mt-1 text-xs text-base-content/75">
              {length(plan.stretch)} stretch {if length(plan.stretch) == 1, do: "goal", else: "goals"} for later
            </p>
          </button>
        </div>

        <.recommendation_box
          plan={@plan}
          recommended={@recommended}
          reason={@preview.recommendation.reason}
        />

        <.feasibility_alert
          :if={@feasibility}
          feasibility={@feasibility}
          profile={@profile}
          plan={@plan}
        />

        <div :if={@plan && @plan.steps != []} id="plan-preview">
          <div class="mb-2 flex items-center justify-between">
            <h3 class="font-medium">{strategy_name(@plan.strategy)}: first steps</h3>
            <span
              :if={@plan.strategy == @current}
              class="flex items-center gap-1 text-sm text-base-content/80"
              id="current-path-note"
            >
              <.icon name="hero-check-circle" class="size-4 text-success" /> You follow this path
            </span>
            <button
              :if={@plan.strategy != @current}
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
            label="Left to learn"
            value={duration_text(@progress.remaining_minutes)}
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

  @doc """
  The Today card: the running session with its timer and notes, or the
  step up next with Start, Log time, Mark done and I know this. Shown at the
  top of the path and above the other tabs.
  """
  attr :path, :map, required: true
  attr :progress, :map, required: true
  attr :session, :map, default: nil
  attr :week, :map, required: true
  attr :minutes_per_day, :integer, required: true
  attr :logging, :integer, default: nil
  attr :link_to_path, :string, default: nil, doc: "when set, a link to the Path tab"

  def today_card(%{path: %{paused_on: %Date{}}} = assigns) do
    ~H"""
    <div class="rounded-box border border-warning bg-warning/10 p-4" id="today">
      <p class="font-semibold">
        <.icon name="hero-pause-circle" class="size-5" />
        Path paused since {Calendar.strftime(@path.paused_on, "%d %b %Y")}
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

  def today_card(%{progress: %{next_step: nil}} = assigns) do
    ~H"""
    <div class="rounded-box border border-success bg-success/10 p-4" id="today">
      <p class="text-lg font-semibold"><.icon name="hero-trophy" class="size-5" /> Path complete</p>
      <p class="text-sm text-base-content/80">
        Every step is finished. Add a goal to plan what comes next.
      </p>
    </div>
    """
  end

  def today_card(%{session: %{}} = assigns) do
    assigns = assign(assigns, :step, Enum.find(assigns.path.steps, &(&1.id == assigns.session.path_step_id)))

    ~H"""
    <div class="rounded-box border-2 border-primary bg-primary/10 p-4" id="today">
      <div class="flex flex-wrap items-baseline justify-between gap-2">
        <p class="text-xs font-semibold uppercase tracking-wide text-base-content/80">
          Session running
        </p>
        <.link :if={@link_to_path} patch={@link_to_path} class="link text-xs" id="today-open-path">Open path</.link>
      </div>
      <p class="text-lg font-semibold">{@step && @step.title}</p>
      <div
        id={"session-timer-#{@session.id}"}
        phx-hook=".SessionTimer"
        phx-update="ignore"
        data-started={DateTime.to_iso8601(@session.started_at)}
        data-target={(@session.target_minutes || @minutes_per_day) * 60}
        class="mt-2"
      >
        <p class="text-3xl font-semibold tabular-nums">
          <span data-role="elapsed" role="timer" aria-label="Time studied in this session">0:00</span>
          <span class="text-base font-normal text-base-content/75">
            of {duration_text(@session.target_minutes || @minutes_per_day)} today
          </span>
        </p>
        <progress
          class="progress progress-primary w-full"
          data-role="bar"
          value="0"
          max={(@session.target_minutes || @minutes_per_day) * 60}
          aria-label="Session progress"
        ></progress>
        <p data-role="done" hidden class="text-sm text-success" aria-live="polite">
          Today's time is in. Stop now, or keep going if you're in the flow.
        </p>
      </div>
      <form phx-change="session_note" phx-submit="session_note" class="mt-3" id="session-note-form">
        <label for="session-note" class="text-xs text-base-content/80">Notes for this session (saved as you type)</label>
        <textarea
          name="note"
          id="session-note"
          rows="2"
          maxlength="2000"
          phx-debounce="600"
          class="textarea textarea-sm w-full"
          placeholder="What you covered, what to look at next…"
        >{@session.note}</textarea>
      </form>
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

  def today_card(assigns) do
    assigns =
      assigns
      |> assign(:step, assigns.progress.next_step)
      |> assign(:left, Progress.step_left(assigns.progress.next_step, assigns.progress.pace, assigns.minutes_per_day))

    ~H"""
    <div class="rounded-box border border-primary bg-primary/5 p-4" id="today">
      <div class="flex flex-wrap items-baseline justify-between gap-2">
        <p class="text-xs font-semibold uppercase tracking-wide text-base-content/80">
          Today · up next
        </p>
        <p class="text-xs text-base-content/80" id="week-summary">
          Last 7 days: {@week.sessions} {if @week.sessions == 1, do: "session", else: "sessions"} · {duration_text(
            @week.minutes
          )}
          <.link :if={@link_to_path} patch={@link_to_path} class="link ml-2" id="today-open-path">Open path</.link>
        </p>
      </div>
      <p class="text-lg font-semibold" id="next-step">{@step.title}</p>
      <.step_meter
        id="today-meter"
        step={@step}
        left={@left}
        minutes_per_day={@minutes_per_day}
        pace={@progress.pace}
      />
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
          phx-click="ask_confirm"
          phx-value-action="complete_step"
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
      <.log_form
        :if={@logging == @step.id}
        step={@step}
        id="log-form"
        minutes_per_day={@minutes_per_day}
      />
    </div>
    """
  end

  attr :id, :string, required: true
  attr :step, :map, required: true
  attr :left, :map, required: true
  attr :minutes_per_day, :integer, required: true
  attr :pace, :any, default: nil

  defp step_meter(assigns) do
    ~H"""
    <div class="mt-1 text-sm text-base-content/80" id={@id}>
      <p>
        <strong>{duration_text(@step.logged_minutes)}</strong>
        done of about {duration_text(@step.minutes)} ({@left.percent}%)
      </p>
      <progress
        class="progress progress-success w-full"
        value={min(@step.logged_minutes, @step.minutes)}
        max={@step.minutes}
        aria-label={"Time done on #{@step.title}: #{@left.percent} percent"}
      ></progress>
      <p :if={@left.minutes > 0}>
        About {@left.sessions} more {if @left.sessions == 1, do: "session", else: "sessions"} of {duration_text(
          @minutes_per_day
        )}
        {if @pace, do: "at your pace (#{pace_short(@pace)})", else: "at the estimated pace"}.
      </p>
      <p :if={@left.minutes == 0} class="text-success">
        You've put in the estimated time. Mark it done when you can do what it says.
      </p>
    </div>
    """
  end

  attr :step, :map, required: true
  attr :id, :string, required: true
  attr :minutes_per_day, :integer, required: true

  defp log_form(assigns) do
    ~H"""
    <form phx-submit="log_minutes" class="mt-3 space-y-2" id={@id}>
      <input type="hidden" name="step_id" value={@step.id} />
      <.duration_slider
        id={"#{@id}-minutes"}
        name="minutes"
        label="Time studied"
        value={@minutes_per_day}
        min={1}
        max={240}
      />
      <label class="flex flex-col text-xs" for={"#{@id}-note"}>
        Note (optional)
        <input
          type="text"
          name="note"
          id={"#{@id}-note"}
          maxlength="2000"
          class="input input-sm w-full"
        />
      </label>
      <div class="flex items-end gap-2">
        <button class="btn btn-sm btn-primary">Log</button>
        <button type="button" class="btn btn-sm btn-ghost" phx-click="cancel_log">Cancel</button>
      </div>
    </form>
    """
  end

  attr :pane, :map, required: true
  attr :pace, :any, default: nil
  attr :minutes_per_day, :integer, required: true
  attr :can_start?, :boolean, required: true
  attr :running?, :boolean, required: true
  attr :logging, :integer, default: nil
  attr :coach, :map, default: nil, doc: "the step coach job for this step, if one ran"
  attr :utc_offset, :integer, default: 0

  defp step_pane(assigns) do
    assigns =
      assign(assigns, :left, Progress.step_left(assigns.pane.step, assigns.pace, assigns.minutes_per_day))

    ~H"""
    <aside
      class="rounded-box border border-base-300 bg-base-200 p-4 lg:sticky lg:top-4"
      id="step-pane"
      aria-labelledby="step-pane-title"
    >
      <p class="text-xs text-base-content/80">Step {@pane.step.position}</p>

      <%= if @pane.form do %>
        <.form for={@pane.form} id="step-edit-form" phx-change="validate_step" phx-submit="save_step">
          <.input field={@pane.form[:title]} label="Title" />
          <.duration_slider
            id={"step-edit-minutes-#{@pane.step.id}"}
            name={@pane.form[:minutes].name}
            label="Estimate"
            value={form_minutes(@pane.form[:minutes].value, @pane.step.minutes)}
            max={10_000}
            hint="Drag or use the arrow keys. Big steps take longer to adjust: about an hour per notch above a day."
          />
          <div class="flex gap-2">
            <.button variant="primary">Save</.button>
            <button type="button" class="btn" phx-click="cancel_edit_step">Cancel</button>
          </div>
        </.form>
      <% else %>
        <h3 class="text-lg font-semibold" id="step-pane-title">{@pane.step.title}</h3>
        <p :for={note <- @pane.step.notes} class="text-xs text-success">{note}</p>
        <%= case @pane.step.status do %>
          <% :done -> %>
            <p class="mt-1 text-sm">
              Done {Calendar.strftime(@pane.step.completed_on, "%d %b %Y")}
              {if @pane.step.actual_minutes,
                do:
                  "· took #{duration_text(@pane.step.actual_minutes)} (estimate #{duration_text(@pane.step.minutes)})"}
            </p>
          <% :skipped -> %>
            <p class="mt-1 text-sm">
              Marked as already known on {Calendar.strftime(@pane.step.completed_on, "%d %b %Y")}.
            </p>
          <% :todo -> %>
            <.step_meter
              id="pane-meter"
              step={@pane.step}
              left={@left}
              minutes_per_day={@minutes_per_day}
              pace={@pace}
            />
        <% end %>

        <div class="mt-3 flex flex-wrap gap-2">
          <button
            :if={@pane.step.status == :todo and @can_start?}
            type="button"
            class="btn btn-sm btn-primary"
            phx-click="start_session"
            phx-value-id={@pane.step.id}
            id="pane-start"
          >
            <.icon name="hero-play" class="size-4" /> Start session
          </button>
          <span :if={@running?} class="badge badge-primary">session running</span>
          <button
            :if={@pane.step.status == :todo}
            type="button"
            class="btn btn-sm"
            phx-click="open_log"
            phx-value-id={@pane.step.id}
            id="pane-log"
          >
            <.icon name="hero-clock" class="size-4" /> Log time
          </button>
          <button
            :if={@pane.step.status == :todo}
            type="button"
            class="btn btn-sm"
            phx-click="ask_confirm"
            phx-value-action="complete_step"
            phx-value-id={@pane.step.id}
            id="pane-complete"
          >
            <.icon name="hero-check" class="size-4" /> Mark done
          </button>
          <button
            :if={@pane.step.status == :todo}
            type="button"
            class="btn btn-sm btn-ghost"
            phx-click="know_step"
            phx-value-id={@pane.step.id}
            id="pane-know"
          >
            I know this
          </button>
          <button
            :if={@pane.step.status != :todo}
            type="button"
            class="btn btn-sm btn-ghost"
            phx-click="reopen_step"
            phx-value-id={@pane.step.id}
            id="pane-reopen"
          >
            <.icon name="hero-arrow-uturn-left" class="size-4" /> Undo
          </button>
        </div>
        <.log_form
          :if={@logging == @pane.step.id}
          step={@pane.step}
          id="pane-log-form"
          minutes_per_day={@minutes_per_day}
        />

        <div class="mt-3 flex gap-2 border-t border-base-300 pt-3">
          <button type="button" class="btn btn-xs btn-ghost" phx-click="edit_step" id="edit-step">
            <.icon name="hero-pencil-square" class="size-4" /> Edit step
          </button>
          <button
            type="button"
            class="btn btn-xs btn-ghost text-error"
            phx-click="ask_confirm"
            phx-value-action="delete_step"
            phx-value-id={@pane.step.id}
            id="delete-step"
          >
            <.icon name="hero-trash" class="size-4" /> Delete step
          </button>
        </div>
      <% end %>

      <.study_plan step={@pane.step} coach={@coach} />

      <h4 class="mt-4 font-semibold">Sessions ({length(@pane.sessions)})</h4>
      <p :if={@pane.sessions == []} class="text-sm text-base-content/75">
        No time logged on this step yet.
      </p>
      <ul class="mt-2 space-y-2" id="step-sessions">
        <li
          :for={session <- @pane.sessions}
          class="rounded-box border border-base-300 bg-base-100 p-3 text-sm"
          id={"session-#{session.id}"}
        >
          <div class="flex flex-wrap items-center justify-between gap-2">
            <span class="font-medium">
              {LocalTime.format(session.started_at, @utc_offset, "%a %d %b, %H:%M")}–{LocalTime.format(
                session.ended_at,
                @utc_offset,
                "%H:%M"
              )}
            </span>
            <span class="font-semibold">{duration_text(session.minutes)}</span>
          </div>
          <div class="mt-1 flex flex-wrap gap-1">
            <span :if={StudySession.stopped_early?(session)} class="badge badge-xs badge-warning">
              stopped early: {session.minutes} of {session.target_minutes} min
            </span>
            <span :if={is_nil(session.target_minutes)} class="badge badge-xs badge-ghost">logged by hand</span>
          </div>
          <%= if @pane.editing_session_id == session.id do %>
            <form phx-submit="save_session_note" class="mt-2 space-y-2" id="session-note-edit">
              <input type="hidden" name="session_id" value={session.id} />
              <label for="session-note-edit-text" class="sr-only">Note</label>
              <textarea
                name="note"
                id="session-note-edit-text"
                rows="3"
                maxlength="2000"
                class="textarea textarea-sm w-full"
                phx-mounted={JS.focus()}
              >{session.note}</textarea>
              <div class="flex gap-2">
                <button class="btn btn-xs btn-primary">Save note</button>
                <button type="button" class="btn btn-xs" phx-click="cancel_session_note">Cancel</button>
              </div>
            </form>
          <% else %>
            <p
              :if={session.note not in [nil, ""]}
              class="mt-1 whitespace-pre-line text-base-content/90"
            >
              {session.note}
            </p>
            <div class="mt-1 flex gap-1">
              <button
                type="button"
                class="btn btn-xs btn-ghost"
                phx-click="edit_session_note"
                phx-value-id={session.id}
                id={"edit-note-#{session.id}"}
              >
                <.icon name="hero-pencil" class="size-3" /> {if session.note in [nil, ""],
                  do: "Add note",
                  else: "Edit note"}
              </button>
              <button
                type="button"
                class="btn btn-xs btn-ghost"
                phx-click="ask_confirm"
                phx-value-action="delete_session"
                phx-value-id={session.id}
                id={"delete-session-#{session.id}"}
                aria-label="Delete this session"
              >
                <.icon name="hero-trash" class="size-3" /> Delete
              </button>
            </div>
          <% end %>
        </li>
      </ul>
    </aside>
    """
  end

  attr :step, :map, required: true
  attr :coach, :map, default: nil

  defp study_plan(assigns) do
    assigns = assign(assigns, :busy?, match?(%{state: :running}, assigns.coach))

    ~H"""
    <section
      class="mt-4 border-t border-base-300 pt-3"
      id="study-plan"
      aria-labelledby="study-plan-title"
    >
      <div class="flex items-center justify-between gap-2">
        <h4 class="font-semibold" id="study-plan-title">
          <.icon name="hero-light-bulb" class="size-4" /> Study plan
        </h4>
        <button
          :if={@step.study_plan && not @busy?}
          type="button"
          class="btn btn-xs btn-ghost"
          phx-click="coach_step"
          id="coach-step-again"
        >
          <.icon name="hero-arrow-path" class="size-3" /> New plan
        </button>
      </div>

      <div class="mt-2 space-y-2">
        <.ai_status id="coach-status" status={@coach} label="your study plan" retry="coach_step" />
      </div>

      <%= cond do %>
        <% @busy? -> %>
        <% plan = @step.study_plan -> %>
          <div class="mt-2 space-y-2 text-sm" id="study-plan-body">
            <p>{plan["summary"]}</p>
            <ol class="list-decimal space-y-1 pl-5">
              <li :for={task <- plan["tasks"]}>
                {task["title"]}
                <span class="text-base-content/75">· {duration_text(task["minutes"])}</span>
              </li>
            </ol>
            <p><span class="font-medium">Check yourself:</span> {plan["check"]}</p>
            <p :if={plan["tip"]} class="text-base-content/90">
              <span class="font-medium">Tip:</span> {plan["tip"]}
            </p>
            <p :if={is_nil(@coach)} class="text-xs text-base-content/75">
              {if plan["source"] == "ai",
                do: "Written by AI · #{plan["provider"]}",
                else: "Rule-based plan"}
            </p>
          </div>
        <% true -> %>
          <p class="mt-1 text-sm text-base-content/80">
            Get concrete tasks for this step, sized to your sessions, with a tip that builds on what you know.
          </p>
          <button
            type="button"
            class="btn btn-sm btn-primary mt-2"
            phx-click="coach_step"
            id="coach-step"
            phx-disable-with="Starting…"
          >
            <.icon name="hero-sparkles" class="size-4" /> Plan this step
          </button>
      <% end %>
    </section>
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

  defp form_minutes(value, _fallback) when is_integer(value), do: value

  defp form_minutes(value, fallback) when is_binary(value) do
    case Integer.parse(value) do
      {minutes, ""} when minutes > 0 -> minutes
      _invalid -> fallback
    end
  end

  defp form_minutes(_value, fallback), do: fallback

  defp pace_short(pace) when pace > 1.05, do: "#{round((pace - 1) * 100)}% slower than estimated"
  defp pace_short(pace) when pace < 0.95, do: "#{round((1 - pace) * 100)}% faster than estimated"
  defp pace_short(_pace), do: "as estimated"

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

  attr :plan, :map, default: nil, doc: "the plan being looked at"
  attr :recommended, :map, default: nil
  attr :reason, :string, required: true

  # Follows the selected plan: confirms it when it is the recommended one,
  # otherwise says how it differs from the recommended one and offers it.
  defp recommendation_box(%{plan: %{strategy: same}, recommended: %{strategy: same}} = assigns) do
    ~H"""
    <div class="alert alert-info alert-soft text-sm" id="recommendation" role="status">
      <.icon name="hero-light-bulb" class="size-5" />
      <span><strong>Recommended for you.</strong> {@reason}</span>
    </div>
    """
  end

  defp recommendation_box(%{plan: %{}, recommended: %{}} = assigns) do
    assigns = assign(assigns, :versus, Comparison.versus(assigns.plan, assigns.recommended))

    ~H"""
    <div class="alert alert-info alert-soft text-sm" id="recommendation" role="status">
      <.icon name="hero-light-bulb" class="size-5" />
      <span class="flex-1">
        {strategy_name(@plan.strategy)} {versus_text(@versus)} than {strategy_name(
          @recommended.strategy
        )}, which is
        recommended: {@reason}
      </span>
      <button
        type="button"
        class="btn btn-sm"
        phx-click="select_strategy"
        phx-value-strategy={@recommended.strategy}
        id="view-recommended"
      >
        See {strategy_name(@recommended.strategy)}
      </button>
    </div>
    """
  end

  defp recommendation_box(assigns), do: ~H""

  defp versus_text(%{finish_days: days, minutes: minutes}) do
    finish =
      cond do
        days > 0 -> "finishes #{days_text(days)} later"
        days < 0 -> "finishes #{days_text(-days)} sooner"
        true -> "finishes on the same day"
      end

    study =
      cond do
        minutes > 0 -> "takes #{duration_text(minutes)} more study"
        minutes < 0 -> "takes #{duration_text(-minutes)} less study"
        true -> "takes the same study time"
      end

    "#{finish} and #{study}"
  end

  defp days_text(1), do: "1 day"
  defp days_text(days) when days < 14, do: "#{days} days"
  defp days_text(days) when days < 61, do: "#{round(days / 7)} weeks"
  defp days_text(days), do: "#{round(days / 30)} months"

  defp fit_icon(:ok), do: "hero-check-circle-mini"
  defp fit_icon(_level), do: "hero-exclamation-triangle-mini"
  defp fit_class(:ok), do: "text-success"
  defp fit_class(:warning), do: "text-warning"
  defp fit_class(:alert), do: "text-error"
  defp fit_text(:ok), do: "Fits your time"
  defp fit_text(:warning), do: "Long at your pace"
  defp fit_text(:alert), do: "Misses your deadline"

  attr :feasibility, :map, required: true
  attr :profile, :map, required: true
  attr :plan, :map, default: nil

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
          <strong>{@plan && strategy_name(@plan.strategy) <> ": "}{feasibility_title(
            @feasibility.level
          )}</strong>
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

  @doc """
  Total study time in hours, so it never reads like calendar days.

      iex> SkillPathWeb.PathComponents.study_hours(5_290)
      "88 h"
      iex> SkillPathWeb.PathComponents.study_hours(45)
      "45 min"
  """
  @spec study_hours(non_neg_integer()) :: String.t()
  def study_hours(minutes) when minutes < 60, do: "#{minutes} min"
  def study_hours(minutes), do: "#{round(minutes / 60)} h"
end
