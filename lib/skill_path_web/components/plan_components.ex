defmodule SkillPathWeb.PlanComponents do
  @moduledoc """
  The plan options: one card per strategy, the recommendation, the realism check and
  each plan's steps.
  """
  use SkillPathWeb, :html

  import SkillPathWeb.PathFormat

  alias SkillPath.Planning.Comparison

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

  @doc """
  Total study time in hours, so it never reads like calendar days.

      iex> SkillPathWeb.PlanComponents.study_hours(5_290)
      "88 h"
      iex> SkillPathWeb.PlanComponents.study_hours(45)
      "45 min"
  """
  @spec study_hours(non_neg_integer()) :: String.t()
  def study_hours(minutes) when minutes < 60, do: "#{minutes} min"
  def study_hours(minutes), do: "#{round(minutes / 60)} h"
end
