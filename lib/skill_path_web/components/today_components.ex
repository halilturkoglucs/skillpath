defmodule SkillPathWeb.TodayComponents do
  @moduledoc """
  The Today card shown above every tab: the running session, or the next step with
  ways to start, log time or mark it done.
  """
  use SkillPathWeb, :html

  import SkillPathWeb.PathFormat

  alias SkillPath.Planning.Progress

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

  @doc "How much of a step is done and left, as a bar."
  def step_meter(assigns) do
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

  @doc "The form to log time on a step by hand."
  def log_form(assigns) do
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
end
