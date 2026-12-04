defmodule SkillPathWeb.GapComponents do
  @moduledoc """
  The gap analysis tab: gaps grouped by skill family with prerequisites
  first, and a dependency panel for the selected skill.
  """
  use SkillPathWeb, :html

  alias SkillPath.Planning.Gaps.Gap
  alias SkillPath.Profiles.Level

  attr :result, :map, required: true, doc: "a `SkillPath.Planning.Gaps.Result`"
  attr :groups, :list, required: true, doc: "from `Gaps.grouped/2`"
  attr :labels, :map, required: true, doc: "goal id to %{label, title}"
  attr :checked, :any, required: true, doc: "MapSet of gap skill ids selected for a bulk action"
  attr :excluded, :list, required: true, doc: "skills the learner removed"
  attr :skill_names, :list, required: true, doc: "catalog names for the add field"
  attr :has_targets?, :boolean, required: true
  attr :selected, :integer, default: nil, doc: "skill id whose dependencies are shown"
  attr :context, :map, default: nil, doc: "from `Gaps.context/3`"
  attr :step_positions, :map, default: %{}, doc: "skill id to active path step numbers"

  def gaps_card(assigns) do
    ~H"""
    <section
      class="card bg-base-100 border border-base-300"
      id="gaps-card"
      aria-labelledby="gaps-title"
    >
      <div class="card-body gap-4">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
          <h2 class="card-title text-base" id="gaps-title">
            <.icon name="hero-magnifying-glass-circle" class="size-5" /> Gap analysis
          </h2>
          <p class="text-sm text-base-content/80" id="gap-summary">
            {length(@result.gaps)} to learn in {length(@groups)} areas · {length(@result.met)} already covered
          </p>
        </div>
        <p class="text-sm text-base-content/75">
          Grouped by area, prerequisites first. Select a skill to see what it depends on.
          Remove anything you don't want, or add skills of your own.
        </p>

        <.legend />
        <.goal_key goals={@labels} id="gap-goal-key" />

        <.bulk_bar list="gaps" selected={@checked} noun="skills">
          <button
            type="button"
            class="btn btn-xs btn-error"
            phx-click="ask_confirm"
            phx-value-action="exclude_gaps"
            id="bulk-exclude-gaps"
          >
            <.icon name="hero-x-mark" class="size-4" /> Remove from gaps
          </button>
        </.bulk_bar>

        <p :if={not @has_targets? and @result.gaps == []} class="text-sm text-base-content/75">
          Add a goal to see what you're missing.
        </p>

        <div :if={@result.gaps != []} class="grid gap-4 lg:grid-cols-5">
          <div class={["overflow-x-auto", if(@context, do: "lg:col-span-3", else: "lg:col-span-5")]}>
            <table class="table table-sm" id="gap-table">
              <caption class="sr-only">Skills to learn, grouped by area</caption>
              <thead>
                <tr>
                  <th scope="col" class="w-8">
                    <.select_all_box
                      list="gaps"
                      selected={@checked}
                      total={length(@result.gaps)}
                      label="Select all skills to learn"
                    />
                  </th>
                  <th scope="col">Skill</th>
                  <th scope="col">Level: now → target</th>
                  <th scope="col">Why</th>
                  <th scope="col">For</th>
                  <th scope="col"><span class="sr-only">Actions</span></th>
                </tr>
              </thead>
              <tbody :for={group <- @groups} id={"gap-group-#{group.root.id}"}>
                <tr class="bg-base-200">
                  <th scope="rowgroup" colspan="6" class="text-sm font-semibold">
                    {group.root.name}
                    <span class="font-normal text-base-content/75">· {length(group.gaps)}</span>
                  </th>
                </tr>
                <tr
                  :for={gap <- group.gaps}
                  id={"gap-#{gap.skill.id}"}
                  class={[gap.skill.id == @selected && "bg-primary/10"]}
                >
                  <td>
                    <.select_box
                      list="gaps"
                      id={gap.skill.id}
                      selected={@checked}
                      label={gap.skill.name}
                    />
                  </td>
                  <td>
                    <button
                      type="button"
                      class="link link-hover text-left font-medium"
                      phx-click="select_gap"
                      phx-value-id={gap.skill.id}
                      aria-expanded={to_string(gap.skill.id == @selected)}
                      aria-controls="gap-context"
                      id={"select-gap-#{gap.skill.id}"}
                    >
                      {gap.skill.name}
                    </button>
                    <span
                      :if={positions = @step_positions[gap.skill.id]}
                      class="block text-xs text-base-content/75"
                    >
                      Path step {Enum.join(positions, ", ")}
                    </span>
                  </td>
                  <td class="whitespace-nowrap">
                    <.level_track current={gap.current} target={gap.target} />
                  </td>
                  <td class="min-w-56">
                    <p class="text-sm">{reason_text(gap)}</p>
                    <div class="mt-1 flex flex-wrap gap-1">
                      <.reason_badge gap={gap} />
                      <span :if={gap.current_source == :implied} class="badge badge-xs badge-ghost">
                        partly known from related skills
                      </span>
                      <span :if={gap.current_source == :home_stack} class="badge badge-xs badge-ghost">
                        from your home stack
                      </span>
                      <span :if={gap.transfer_from} class="badge badge-xs badge-success badge-soft">
                        <.icon name="hero-arrow-path" class="size-3" />
                        you know {gap.transfer_from.name}
                      </span>
                    </div>
                  </td>
                  <td class="whitespace-nowrap">
                    <.goal_badge :for={goal_id <- gap.serves} info={@labels[goal_id]} />
                    <span :if={gap.serves == []} class="badge badge-xs badge-outline">added by you</span>
                  </td>
                  <td class="text-right">
                    <button
                      type="button"
                      class="btn btn-xs btn-ghost"
                      phx-click="ask_confirm"
                      phx-value-action="exclude_gap"
                      phx-value-id={gap.skill.id}
                      aria-label={"Remove #{gap.skill.name} from the gap list"}
                    >
                      <.icon name="hero-x-mark" class="size-4" />
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          <.dependency_panel :if={@context} context={@context} selected={@selected} />
        </div>

        <form id="add-gap-form" phx-submit="add_gap" class="flex flex-wrap gap-2">
          <label for="add-gap-name" class="sr-only">Skill to add</label>
          <input
            type="text"
            name="name"
            id="add-gap-name"
            list="catalog-skill-names"
            placeholder="Add a skill to learn…"
            autocomplete="off"
            class="input input-sm flex-1 min-w-48"
          />
          <datalist id="catalog-skill-names">
            <option :for={name <- @skill_names} value={name} />
          </datalist>
          <label for="add-gap-level" class="sr-only">Target level</label>
          <select name="level" id="add-gap-level" class="select select-sm w-36">
            {Phoenix.HTML.Form.options_for_select(Level.options(), :intermediate)}
          </select>
          <button class="btn btn-sm btn-primary">Add</button>
        </form>

        <details
          :if={@result.met != []}
          class="collapse collapse-arrow border border-base-300"
          id="met-list"
        >
          <summary class="collapse-title text-sm">Already covered ({length(@result.met)})</summary>
          <div class="collapse-content flex flex-wrap gap-2">
            <span :for={met <- @result.met} class="badge badge-success badge-soft">
              {met.skill.name} · {level_name(met.current)}
              <span class="opacity-80">({source_text(met.source)})</span>
            </span>
          </div>
        </details>

        <div
          :if={@excluded != []}
          class="flex flex-wrap items-center gap-2 text-sm"
          id="excluded-list"
        >
          <span class="text-base-content/75">Removed:</span>
          <button
            :for={skill <- @excluded}
            type="button"
            class="btn btn-xs btn-ghost"
            phx-click="restore_gap"
            phx-value-id={skill.id}
            aria-label={"Restore #{skill.name}"}
          >
            <.icon name="hero-arrow-uturn-left" class="size-3" /> {skill.name}
          </button>
        </div>
      </div>
    </section>
    """
  end

  attr :context, :map, required: true
  attr :selected, :integer, required: true

  defp dependency_panel(assigns) do
    ~H"""
    <aside
      id="gap-context"
      class="rounded-box border border-base-300 bg-base-200 p-4 lg:col-span-2"
      aria-labelledby="gap-context-title"
      aria-live="polite"
    >
      <div class="flex items-start justify-between gap-2">
        <h3 class="font-semibold" id="gap-context-title">Depends on</h3>
        <button
          type="button"
          class="btn btn-xs btn-ghost"
          phx-click="select_gap"
          phx-value-id={@selected}
          aria-label="Close dependencies"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
      <p class="mb-3 text-xs text-base-content/75">From the broadest skill down to this one.</p>
      <ol class="space-y-1" id="gap-chain">
        <li
          :for={{{skill, status}, depth} <- Enum.with_index(@context.chain)}
          class="flex items-center gap-2"
          style={"padding-left: #{depth * 0.75}rem"}
        >
          <.icon
            :if={depth > 0}
            name="hero-arrow-turn-down-right-mini"
            class="size-4 text-base-content/60"
          />
          <span class={["text-sm", skill.id == @selected && "font-semibold"]}>{skill.name}</span>
          <.status_badge status={status} />
        </li>
      </ol>

      <div :if={@context.below != []} class="mt-4">
        <h4 class="text-sm font-semibold">Builds towards</h4>
        <ul class="mt-1 space-y-1" id="gap-below">
          <li
            :for={{skill, depth, status} <- @context.below}
            class="flex items-center gap-2"
            style={"padding-left: #{(depth - 1) * 0.75}rem"}
          >
            <.icon name="hero-arrow-turn-down-right-mini" class="size-4 text-base-content/60" />
            <span class="text-sm">{skill.name}</span>
            <.status_badge status={status} />
          </li>
        </ul>
      </div>
    </aside>
    """
  end

  attr :status, :map, required: true

  defp status_badge(%{status: %{kind: :gap}} = assigns) do
    ~H"""
    <span class="badge badge-xs badge-warning">
      <.icon name="hero-arrow-trending-up-micro" class="size-3" />
      to learn: {from_name(@status.current)} → {level_name(@status.target)}
    </span>
    """
  end

  defp status_badge(%{status: %{kind: kind}} = assigns) when kind in [:met, :known] do
    ~H"""
    <span class="badge badge-xs badge-success">
      <.icon name="hero-check-micro" class="size-3" /> you have it: {level_name(@status.current)}
    </span>
    """
  end

  defp status_badge(assigns) do
    ~H"""
    <span class="badge badge-xs badge-ghost">not needed</span>
    """
  end

  defp legend(assigns) do
    ~H"""
    <div
      class="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-base-content/80"
      id="gap-legend"
    >
      <span>Level track: B beginner · I intermediate · A advanced · E expert.</span>
      <span class="inline-flex items-center gap-1">
        <span class={["inline-block h-2.5 w-5 rounded-sm", segment_class(:have)]} aria-hidden="true"></span>
        you have it
      </span>
      <span class="inline-flex items-center gap-1">
        <span class={["inline-block h-2.5 w-5 rounded-sm", segment_class(:learn)]} aria-hidden="true"></span>
        to learn
      </span>
      <span class="inline-flex items-center gap-1">
        <span class={["inline-block h-2.5 w-5 rounded-sm", segment_class(:next)]} aria-hidden="true"></span>
        next levels, not needed yet
      </span>
    </div>
    """
  end

  attr :gap, Gap, required: true

  defp reason_badge(%{gap: %Gap{reason: :missing}} = assigns),
    do: ~H|<span class="badge badge-xs badge-warning">new skill</span>|

  defp reason_badge(%{gap: %Gap{reason: :below_level}} = assigns),
    do: ~H|<span class="badge badge-xs badge-info">level up</span>|

  defp reason_badge(%{gap: %Gap{reason: :prerequisite}} = assigns) do
    ~H"""
    <span class="badge badge-xs badge-secondary">prerequisite</span>
    """
  end

  attr :current, :integer, required: true
  attr :target, :integer, required: true

  # A four-step track: solid for levels you have, striped for levels to learn,
  # empty for the next levels the goal does not need yet. Patterns as well as colours, and the text says it too.
  defp level_track(assigns) do
    assigns = assign(assigns, :steps, assigns.target - assigns.current)

    ~H"""
    <div class="flex flex-col gap-1">
      <span class="text-sm">
        {from_name(@current)} → <strong>{level_name(@target)}</strong>
        <span class="text-xs text-base-content/80">
          · {@steps} {if @steps == 1, do: "level", else: "levels"}
        </span>
      </span>
      <span class="grid w-32 grid-cols-4 gap-0.5" aria-hidden="true">
        <span :for={{letter, i} <- Enum.with_index(~w(B I A E), 1)} class="flex flex-col items-center">
          <span class={["h-2 w-full rounded-sm", segment_class(segment(i, @current, @target))]}></span>
          <span class="text-[10px] leading-3 text-base-content/75">{letter}</span>
        </span>
      </span>
    </div>
    """
  end

  defp segment(i, current, _target) when i <= current, do: :have
  defp segment(i, _current, target) when i <= target, do: :learn
  defp segment(_i, _current, _target), do: :next

  defp segment_class(:have), do: "bg-success"

  defp segment_class(:learn),
    do: "border border-warning bg-[repeating-linear-gradient(135deg,var(--color-warning)_0_3px,transparent_3px_6px)]"

  defp segment_class(:next), do: "border border-base-content/30"

  # "New" reads better than "None" for a skill you have not started.
  defp from_name(0), do: "New"
  defp from_name(value), do: level_name(value)

  @doc false
  # One plain sentence per row, so the badges are never the only explanation.
  def reason_text(%Gap{reason: :missing, serves: []} = gap),
    do: "Not in your profile. You added it to learn, up to #{level_name(gap.target)}."

  def reason_text(%Gap{reason: :missing} = gap),
    do: "Not in your profile yet. Your goal needs it at #{level_name(gap.target)}."

  def reason_text(%Gap{reason: :below_level} = gap),
    do: "You have it at #{level_name(gap.current)}. Your goal needs #{level_name(gap.target)}."

  def reason_text(%Gap{reason: :prerequisite} = gap),
    do: "Not a goal skill itself, but #{gap.required_by.name} builds on it. Learn its basics first."

  defp level_name(value), do: value |> Level.from_value() |> Level.label()

  defp source_text(:profile), do: "your profile"
  defp source_text(:home_stack), do: "home stack"
  defp source_text(:implied), do: "from related skills"
end
