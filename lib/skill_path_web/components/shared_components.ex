defmodule SkillPathWeb.SharedComponents do
  @moduledoc """
  Small components used across pages: goal badges with their full title,
  row selection for bulk actions, and the confirmation dialog every delete
  goes through, durations as text and the duration slider.
  """
  use Phoenix.Component

  import SkillPathWeb.CoreComponents, only: [icon: 1]

  alias Phoenix.LiveView.JS
  alias SkillPath.AI.Explain

  @doc """
  A goal chip: the goal's name, shortened if long, with the full title on
  hover and for screen readers. Chips keep a gap between them.
  """
  attr :info, :map, required: true, doc: ~s(%{label: "G1", title: "Elixir backend developer"}, or nil)
  attr :size, :string, default: "badge-xs"

  def goal_badge(%{info: nil} = assigns), do: ~H""

  def goal_badge(assigns) do
    assigns = assign(assigns, :short, short_title(assigns.info.title))

    ~H"""
    <span class="tooltip tooltip-top me-1 inline-flex last:me-0" data-tip={@info.title}>
      <span
        class={["badge whitespace-nowrap border-primary/60 bg-primary/15 text-base-content", @size]}
        aria-hidden="true"
      >
        <.icon name="hero-flag-mini" class="size-3" />{@short}
      </span>
      <span class="sr-only">Goal: {@info.title}</span>
    </span>
    """
  end

  @short_title 22

  defp short_title(title) do
    if String.length(title) <= @short_title,
      do: title,
      else: title |> String.slice(0, @short_title - 1) |> String.trim_trailing() |> Kernel.<>("…")
  end

  @doc "A checkbox that selects one row for a bulk action."
  attr :list, :string, required: true, doc: "which selection: skills, gaps or goals"
  attr :id, :integer, required: true
  attr :selected, :any, required: true, doc: "MapSet of selected ids"
  attr :label, :string, required: true

  def select_box(assigns) do
    ~H"""
    <input
      type="checkbox"
      class="checkbox checkbox-sm"
      checked={MapSet.member?(@selected, @id)}
      phx-click="toggle_select"
      phx-value-list={@list}
      phx-value-id={@id}
      aria-label={"Select #{@label}"}
      id={"select-#{@list}-#{@id}"}
    />
    """
  end

  @doc "A checkbox that selects or clears every row of a list."
  attr :list, :string, required: true
  attr :selected, :any, required: true
  attr :total, :integer, required: true
  attr :label, :string, required: true

  def select_all_box(assigns) do
    ~H"""
    <input
      type="checkbox"
      class="checkbox checkbox-sm"
      checked={@total > 0 and MapSet.size(@selected) == @total}
      phx-click={if MapSet.size(@selected) == @total, do: "clear_selection", else: "select_all"}
      phx-value-list={@list}
      aria-label={@label}
      id={"select-all-#{@list}"}
    />
    """
  end

  @doc "The bar that appears while rows are selected, with the bulk actions."
  attr :list, :string, required: true
  attr :selected, :any, required: true
  attr :noun, :string, required: true, doc: "plural noun, for example \"skills\""
  slot :inner_block, required: true, doc: "the bulk action buttons"

  def bulk_bar(assigns) do
    ~H"""
    <div
      :if={MapSet.size(@selected) > 0}
      class="flex flex-wrap items-center gap-2 rounded-box bg-base-200 px-3 py-2 text-sm"
      id={"bulk-#{@list}"}
      role="region"
      aria-label={"Bulk actions for #{@noun}"}
    >
      <span class="font-medium" aria-live="polite">{MapSet.size(@selected)} {@noun} selected</span>
      <span class="flex-1"></span>
      {render_slot(@inner_block)}
      <button
        type="button"
        class="btn btn-xs btn-ghost"
        phx-click="clear_selection"
        phx-value-list={@list}
      >
        Clear selection
      </button>
    </div>
    """
  end

  @doc """
  The confirmation dialog. `confirm` is nil (closed) or a map with
  `title`, `body`, `items` (names to list) and `confirm_label`, and
  optionally `input` (a duration in minutes, set with a slider and
  submitted with the confirmation: name, label, value, max, min, hint) and
  `tone: :primary` for a non-destructive action. Escape,
  the backdrop and Cancel close it; focus stays inside while it is open.
  """
  attr :confirm, :map, default: nil

  def confirm_modal(%{confirm: nil} = assigns), do: ~H""

  def confirm_modal(assigns) do
    ~H"""
    <div
      id="confirm-modal"
      class="modal modal-open"
      role="dialog"
      aria-modal="true"
      aria-labelledby="confirm-title"
      aria-describedby="confirm-body"
      phx-window-keydown="cancel_confirm"
      phx-key="Escape"
    >
      <.focus_wrap
        id="confirm-wrap"
        class="modal-box"
        phx-mounted={JS.focus_first(to: "#confirm-wrap")}
      >
        <h2 class="flex items-center gap-2 text-lg font-semibold" id="confirm-title">
          <.icon name="hero-exclamation-triangle" class="size-5 text-error" /> {@confirm.title}
        </h2>
        <p class="mt-2 text-sm" id="confirm-body">{@confirm.body}</p>
        <ul
          :if={@confirm.items != []}
          class="mt-3 max-h-48 list-disc space-y-0.5 overflow-y-auto pl-6 text-sm"
        >
          <li :for={item <- Enum.take(@confirm.items, 12)}>{item}</li>
          <li :if={length(@confirm.items) > 12} class="list-none text-base-content/75">
            …and {length(@confirm.items) - 12} more
          </li>
        </ul>
        <form phx-submit="confirm" id="confirm-form">
          <div :if={@confirm[:input]} class="mt-4">
            <.duration_slider
              id="confirm-input"
              name={@confirm.input.name}
              label={@confirm.input.label}
              value={@confirm.input.value}
              min={@confirm.input[:min] || 1}
              max={@confirm.input.max}
              hint={@confirm.input[:hint]}
            />
          </div>
          <div class="modal-action">
            <button type="button" class="btn btn-ghost" phx-click="cancel_confirm" id="confirm-cancel">Cancel</button>
            <button
              type="submit"
              class={[
                "btn",
                @confirm[:tone] == :primary && "btn-primary",
                @confirm[:tone] != :primary && "btn-error"
              ]}
              id="confirm-ok"
            >
              {@confirm.confirm_label}
            </button>
          </div>
        </form>
      </.focus_wrap>
      <div class="modal-backdrop" phx-click="cancel_confirm" aria-hidden="true"></div>
    </div>
    """
  end

  @day 24 * 60

  @doc """
  Minutes as text: "20 min", "1 h 30 min", "6 d 22 h 40 min", and from 60
  days on rounded to whole days, "~101 d". The slider hook mirrors this.
  """
  @spec duration_text(non_neg_integer()) :: String.t()
  def duration_text(minutes) when minutes >= 60 * @day, do: "~#{round(minutes / @day)} d"
  def duration_text(0), do: "0 min"

  def duration_text(minutes) do
    [{div(minutes, @day), "d"}, {minutes |> rem(@day) |> div(60), "h"}, {rem(minutes, 60), "min"}]
    |> Enum.reject(fn {n, _unit} -> n == 0 end)
    |> Enum.map_join(" ", fn {n, unit} -> "#{n} #{unit}" end)
  end

  @doc """
  A slider for a duration in minutes. It snaps to steps that suit the size:
  5 minutes up to an hour, 15 up to 8 hours, 30 up to a day, then an hour.
  The value reads as "3 h 50 min", also for screen readers. The minutes are
  sent in a hidden field named `name`; without JavaScript it keeps `value`.
  """
  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :min, :integer, default: 5
  attr :max, :integer, required: true
  attr :hint, :string, default: nil

  def duration_slider(assigns) do
    value = assigns.value |> max(assigns.min) |> min(assigns.max)
    steps = duration_steps(assigns.min, assigns.max, value)

    assigns =
      assign(assigns,
        value: value,
        steps: steps,
        index: Enum.find_index(steps, &(&1 == value)),
        steps_json: Jason.encode!(steps)
      )

    ~H"""
    <div
      id={@id}
      phx-hook=".DurationSlider"
      phx-update="ignore"
      data-steps={@steps_json}
      class="flex flex-col gap-1 text-sm"
    >
      <div class="flex items-baseline justify-between gap-2">
        <label for={"#{@id}-range"}>{@label}</label>
        <output for={"#{@id}-range"} data-role="readout" class="font-semibold tabular-nums">
          {duration_text(@value)}
        </output>
      </div>
      <input
        type="range"
        id={"#{@id}-range"}
        min="0"
        max={length(@steps) - 1}
        value={@index}
        step="1"
        class="range range-primary range-sm w-full"
        aria-valuetext={duration_text(@value)}
      />
      <input type="hidden" name={@name} value={@value} data-role="minutes" />
      <div class="flex justify-between text-xs text-base-content/75" aria-hidden="true">
        <span>{duration_text(@min)}</span>
        <span>{duration_text(@max)}</span>
      </div>
      <span :if={@hint} class="text-xs text-base-content/75">{@hint}</span>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".DurationSlider">
      const DAY = 24 * 60
      const text = (m) => {
        if (m >= 60 * DAY) return `~${Math.round(m / DAY)} d`
        if (m === 0) return "0 min"
        return [[Math.floor(m / DAY), "d"], [Math.floor((m % DAY) / 60), "h"], [m % 60, "min"]]
          .filter(([n]) => n > 0).map(([n, unit]) => `${n} ${unit}`).join(" ")
      }
      export default {
        mounted() {
          this.steps = JSON.parse(this.el.dataset.steps)
          this.range = this.el.querySelector("input[type=range]")
          this.minutes = this.el.querySelector("[data-role=minutes]")
          this.readout = this.el.querySelector("[data-role=readout]")
          this.range.addEventListener("input", () => {
            const minutes = this.steps[parseInt(this.range.value, 10)]
            this.minutes.value = minutes
            this.readout.textContent = text(minutes)
            this.range.setAttribute("aria-valuetext", text(minutes))
            this.minutes.dispatchEvent(new Event("input", {bubbles: true}))
          })
        }
      }
    </script>
    """
  end

  @doc "The values a duration slider snaps to, always including min, max and the current value."
  @spec duration_steps(pos_integer(), pos_integer(), pos_integer()) :: [pos_integer()]
  def duration_steps(min, max, value) do
    grid =
      Enum.concat([
        5..60//5,
        75..480//15,
        510..1440//30,
        1500..max(max, 1500)//60
      ])

    [min, max, value | Enum.filter(grid, &(&1 > min and &1 < max))]
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc """
  What an AI job is doing: while it runs, a spinner, the seconds so far and
  every attempt (with failures and the wait before each retry); when it is
  done, who answered, or that the rule-based version did.
  """
  attr :id, :string, required: true
  attr :status, :map, default: nil, doc: "an entry of `@ai`, see `SkillPathWeb.AIAsync`"
  attr :label, :string, required: true, doc: "what is being made, for example \"your study plan\""
  attr :retry, :string, default: nil, doc: "event that runs the job again, shown when the AI did not answer"
  attr :retry_value, :string, default: nil

  def ai_status(%{status: nil} = assigns), do: ~H""

  def ai_status(%{status: %{state: :running}} = assigns) do
    ~H"""
    <div
      id={@id}
      class="rounded-box border border-primary/40 bg-primary/5 p-3 text-sm"
      role="status"
      aria-live="polite"
    >
      <div class="flex items-center gap-2">
        <span class="loading loading-spinner loading-sm text-primary" aria-hidden="true"></span>
        <span class="font-medium">Writing {@label}…</span>
        <span
          id={"#{@id}-elapsed"}
          phx-hook=".Elapsed"
          phx-update="ignore"
          data-started={@status.started_at}
          class="ms-auto tabular-nums text-xs text-base-content/80"
        ></span>
      </div>
      <ol class="mt-2 space-y-0.5 text-xs text-base-content/80">
        <li :for={line <- event_lines(@status.events)} class="flex gap-1">
          <.icon name={line.icon} class={["size-4 shrink-0", line.class]} />
          <span>{line.text}</span>
        </li>
      </ol>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".Elapsed">
      export default {
        mounted() {
          const tick = () => {
            const seconds = Math.floor((Date.now() - parseInt(this.el.dataset.started, 10)) / 1000)
            this.el.textContent = `${seconds} s`
          }
          tick()
          this.interval = setInterval(tick, 1000)
        },
        destroyed() { clearInterval(this.interval) }
      }
    </script>
    """
  end

  def ai_status(assigns) do
    assigns = assign(assigns, :explain, Explain.error(assigns.status[:last_error]))

    ~H"""
    <div
      :if={@status.source == :rules}
      class="alert alert-warning alert-soft items-start text-sm"
      role="status"
      id={"#{@id}-fallback"}
    >
      <.icon name="hero-exclamation-triangle" class="size-5" />
      <div class="flex-1">
        <p class="font-medium">
          {@explain.text} This is the rule-based version, so you can carry on.
        </p>
        <p :if={@explain.action} class="text-base-content/90">
          Next: {@explain.action}
          <.link navigate="/ai" class="link ms-1" id={"#{@id}-ai-page"}>AI page</.link>
        </p>
      </div>
      <button
        :if={@retry}
        type="button"
        class="btn btn-sm"
        phx-click={@retry}
        phx-value-id={@retry_value}
        id={"#{@id}-retry"}
      >
        <.icon name="hero-arrow-path" class="size-4" /> Try AI again
      </button>
    </div>
    <div
      :if={@status.source == :ai and @status[:warnings] not in [nil, []]}
      class="alert alert-info alert-soft items-start text-sm"
      role="status"
      id={"#{@id}-partial"}
    >
      <.icon name="hero-information-circle" class="size-5" />
      <div>
        <p class="font-medium">The AI's answer was partly usable. Please check these parts:</p>
        <ul class="list-disc pl-5">
          <li :for={warning <- @status.warnings}>{warning}</li>
        </ul>
      </div>
    </div>
    <details
      id={@id}
      class="text-xs text-base-content/80"
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary class="flex cursor-pointer list-none flex-wrap items-center gap-2">
        <span
          :if={@status.source == :ai}
          class="badge badge-sm border-primary/60 bg-primary/15 text-base-content"
        >
          <.icon name="hero-sparkles-mini" class="size-3" /> Written by AI · {@status.provider}
          <span :if={@status[:cached?]}>· reused, same input as before</span>
        </span>
        <span :if={@status.source == :rules} class="badge badge-sm badge-ghost">
          <.icon name="hero-cog-6-tooth-mini" class="size-3" /> Rule-based
        </span>
        <span :if={@status.events != []} class="link">How it was made</span>
      </summary>
      <ol class="mt-2 space-y-0.5">
        <li :for={line <- event_lines(@status.events)} class="flex gap-1">
          <.icon name={line.icon} class={["size-4 shrink-0", line.class]} />
          <span>{line.text}</span>
        </li>
      </ol>
    </details>
    """
  end

  defp friendly(error), do: Explain.error(error).text

  defp event_lines(events) do
    Enum.flat_map(events, fn
      {:attempt, %{provider: p, attempt: 1}} ->
        [%{icon: "hero-arrow-right-circle", class: "text-primary", text: "Asking #{p}"}]

      {:attempt, %{provider: p, attempt: n}} ->
        [%{icon: "hero-arrow-path", class: "text-primary", text: "Asking #{p} again (attempt #{n})"}]

      {:failure, %{provider: p, error: e, retry_in: nil}} ->
        [%{icon: "hero-x-circle", class: "text-error", text: "#{p}: #{friendly(e)} Trying the next option."}]

      {:failure, %{provider: p, error: e, retry_in: ms}} ->
        [
          %{
            icon: "hero-x-circle",
            class: "text-error",
            text: "#{p}: #{friendly(e)} Retrying in #{Float.round(ms / 1000, 1)} s."
          }
        ]

      {:success, %{provider: p}} ->
        [%{icon: "hero-check-circle", class: "text-success", text: "#{p} answered."}]

      {:fallback, text} ->
        [%{icon: "hero-cog-6-tooth", class: "text-warning", text: text}]

      _other ->
        []
    end)
  end
end
