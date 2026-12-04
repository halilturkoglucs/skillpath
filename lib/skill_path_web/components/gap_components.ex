defmodule SkillPathWeb.GapComponents do
  @moduledoc "The gap analysis section of the profile page."
  use SkillPathWeb, :html

  alias SkillPath.Planning.Gaps.Gap
  alias SkillPath.Profiles.Level

  attr :result, :map, required: true, doc: "a `SkillPath.Planning.Gaps.Result`"
  attr :labels, :map, required: true, doc: "goal id to label, for example G1"
  attr :excluded, :list, required: true, doc: "skills the learner removed"
  attr :skill_names, :list, required: true, doc: "catalog names for the add field"
  attr :has_targets?, :boolean, required: true

  def gaps_card(assigns) do
    ~H"""
    <section class="card bg-base-100 border border-base-300" id="gaps-card">
      <div class="card-body">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
          <h2 class="card-title text-base">
            <.icon name="hero-magnifying-glass-circle" class="size-5" /> Gap analysis
          </h2>
          <p class="text-sm text-base-content/70" id="gap-summary">
            {length(@result.gaps)} to learn · {length(@result.met)} already covered
          </p>
        </div>
        <p class="text-xs text-base-content/60">
          Rule-based: from the skill graph, your skills, your home stacks and your goals.
          Remove anything you don't want, or add skills of your own.
        </p>

        <p :if={not @has_targets? and @result.gaps == []} class="text-sm text-base-content/60">
          Add a goal to see what you're missing.
        </p>

        <div :if={@result.gaps != []} class="overflow-x-auto">
          <table class="table table-sm" id="gap-table">
            <thead>
              <tr>
                <th>Skill</th>
                <th>Now → target</th>
                <th>Why</th>
                <th>For</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={gap <- @result.gaps} id={"gap-#{gap.skill.id}"}>
                <td class="font-medium">{gap.skill.name}</td>
                <td class="whitespace-nowrap">
                  <.level_dots current={gap.current} target={gap.target} />
                  <span class="text-xs text-base-content/70">
                    {Level.label(Level.from_value(gap.current))} → {Level.label(
                      Level.from_value(gap.target)
                    )}
                  </span>
                </td>
                <td>
                  <div class="flex flex-wrap gap-1">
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
                  <span :for={goal_id <- gap.serves} class="badge badge-xs badge-primary mr-1">{@labels[
                    goal_id
                  ]}</span>
                  <span :if={gap.serves == []} class="badge badge-xs badge-outline">added by you</span>
                </td>
                <td class="text-right">
                  <button
                    type="button"
                    class="btn btn-xs btn-ghost"
                    phx-click="exclude_gap"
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

        <form id="add-gap-form" phx-submit="add_gap" class="flex flex-wrap gap-2">
          <input
            type="text"
            name="name"
            list="catalog-skill-names"
            placeholder="Add a skill to learn…"
            autocomplete="off"
            class="input input-sm flex-1 min-w-48"
          />
          <datalist id="catalog-skill-names">
            <option :for={name <- @skill_names} value={name} />
          </datalist>
          <select name="level" class="select select-sm w-36">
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
              {met.skill.name} · {Level.label(Level.from_value(met.current))}
              <span class="opacity-70">({source_text(met.source)})</span>
            </span>
          </div>
        </details>

        <div
          :if={@excluded != []}
          class="flex flex-wrap items-center gap-2 text-sm"
          id="excluded-list"
        >
          <span class="text-base-content/60">Removed:</span>
          <button
            :for={skill <- @excluded}
            type="button"
            class="btn btn-xs btn-ghost"
            phx-click="restore_gap"
            phx-value-id={skill.id}
          >
            <.icon name="hero-arrow-uturn-left" class="size-3" /> {skill.name}
          </button>
        </div>
      </div>
    </section>
    """
  end

  attr :gap, Gap, required: true

  defp reason_badge(%{gap: %Gap{reason: :missing}} = assigns),
    do: ~H|<span class="badge badge-xs badge-warning">missing</span>|

  defp reason_badge(%{gap: %Gap{reason: :below_level}} = assigns),
    do: ~H|<span class="badge badge-xs badge-info">level up</span>|

  defp reason_badge(%{gap: %Gap{reason: :prerequisite}} = assigns) do
    ~H"""
    <span class="badge badge-xs badge-secondary">prerequisite for {@gap.required_by.name}</span>
    """
  end

  attr :current, :integer, required: true
  attr :target, :integer, required: true

  defp level_dots(assigns) do
    ~H"""
    <span class="mr-1 inline-flex gap-0.5 align-middle" aria-hidden="true">
      <span
        :for={i <- 1..4}
        class={[
          "inline-block size-2 rounded-full",
          cond do
            i <= @current -> "bg-success"
            i <= @target -> "bg-warning"
            true -> "bg-base-300"
          end
        ]}
      />
    </span>
    """
  end

  defp source_text(:profile), do: "your profile"
  defp source_text(:home_stack), do: "home stack"
  defp source_text(:implied), do: "from related skills"
end
