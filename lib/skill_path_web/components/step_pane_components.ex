defmodule SkillPathWeb.StepPaneComponents do
  @moduledoc """
  The step detail pane: one step's sessions, notes, time left, study plan and edit form.
  """
  use SkillPathWeb, :html

  import SkillPathWeb.PathFormat
  import SkillPathWeb.TodayComponents, only: [log_form: 1, step_meter: 1]

  alias SkillPath.Planning.Progress
  alias SkillPath.Planning.StudySession
  alias SkillPathWeb.LocalTime

  attr :pane, :map, required: true
  attr :pace, :any, default: nil
  attr :minutes_per_day, :integer, required: true
  attr :can_start?, :boolean, required: true
  attr :running?, :boolean, required: true
  attr :logging, :integer, default: nil
  attr :coach, :map, default: nil, doc: "the step coach job for this step, if one ran"
  attr :utc_offset, :integer, default: 0

  @doc "The pane for the selected step."
  def step_pane(assigns) do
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
end
