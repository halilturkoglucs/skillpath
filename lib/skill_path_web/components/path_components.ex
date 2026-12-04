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
              phx-click="start_path"
              phx-value-strategy={@plan.strategy}
              id="start-path"
              data-confirm={@has_active? && "Switch paths? Your current path will be archived."}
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
  attr :schedule, :map, required: true, doc: "from `Planning.path_schedule/3`"
  attr :minutes_per_day, :integer, required: true, doc: "the profile's current daily minutes"
  attr :labels, :map, required: true
  attr :skill_names, :map, required: true

  def active_path_card(assigns) do
    ~H"""
    <section
      class="card bg-base-100 border-2 border-primary"
      id="active-path"
      aria-labelledby="active-path-title"
    >
      <div class="card-body">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
          <h2 class="card-title text-base" id="active-path-title">
            <.icon name="hero-rocket-launch" class="size-5" />
            Your path: {strategy_name(@path.strategy)}
          </h2>
          <span class="text-sm text-base-content/80">
            Started {Calendar.strftime(@path.started_on, "%d %b %Y")}
          </span>
        </div>
        <dl class="grid grid-cols-2 gap-3 sm:grid-cols-4" id="path-stats">
          <.stat label="Steps" value={length(@path.steps)} />
          <.stat label="Left to learn" value={duration_text(@schedule.remaining_minutes)} />
          <.stat
            label={"Sessions of #{duration_text(@minutes_per_day)}"}
            value={@schedule.remaining_sessions}
          />
          <.stat label="Finish" value={Calendar.strftime(@schedule.finish_date, "%d %b %Y")} />
        </dl>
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
        <.step_list
          id="active-steps"
          steps={@path.steps}
          minutes_per_day={@minutes_per_day}
          labels={@labels}
          skill_names={@skill_names}
        />
      </div>
    </section>
    """
  end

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
            <span :for={goal_id <- step.serves} class="badge badge-xs badge-primary">{@labels[goal_id]}</span>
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
