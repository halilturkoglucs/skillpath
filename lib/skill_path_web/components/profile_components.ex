defmodule SkillPathWeb.ProfileComponents do
  @moduledoc "Sections of the profile page."
  use SkillPathWeb, :html

  alias SkillPath.Profiles
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.HomeStacks
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.PlanGoal
  alias SkillPath.Profiles.Preferences

  attr :profile, :map, required: true
  attr :form, :map, required: true
  attr :editing, :boolean, required: true
  attr :stats, :map, required: true, doc: "skills, goals, gaps and finish for the summary tiles"

  def profile_header(assigns) do
    ~H"""
    <section class="card bg-base-200">
      <div class="card-body">
        <div class="flex items-start justify-between gap-4">
          <div>
            <h1 class="text-2xl font-semibold">{@profile.name}</h1>
            <div class="mt-1 flex flex-wrap items-center gap-1 text-sm text-base-content/80">
              <span
                :for={stack <- @profile.home_stacks}
                class="badge badge-sm badge-primary badge-soft"
              >{stack}</span>
              <span :if={@profile.home_stacks == []}>No home stack set</span>
              <span>· {@profile.years_experience} years · {time_text(@profile)}{deadline_text(
                @profile.deadline
              )}</span>
            </div>
          </div>
          <button
            type="button"
            class="btn btn-sm btn-ghost"
            phx-click="toggle_basics"
            id="toggle-basics"
          >
            <.icon name="hero-pencil-square" class="size-4" /> {if @editing, do: "Close", else: "Edit"}
          </button>
        </div>
        <dl class="grid grid-cols-2 gap-3 sm:grid-cols-4" id="summary-tiles">
          <.summary_tile
            icon="hero-academic-cap"
            label="Skills"
            value={@stats.skills}
            tab="profile"
            profile={@profile}
          />
          <.summary_tile
            icon="hero-flag"
            label="Goals"
            value={"#{@stats.goals} of 3"}
            tab="goals"
            profile={@profile}
          />
          <.summary_tile
            icon="hero-puzzle-piece"
            label="To learn"
            value={@stats.gaps}
            tab="gaps"
            profile={@profile}
          />
          <.summary_tile
            icon="hero-calendar-days"
            label={finish_label(@stats.finish)}
            value={finish_value(@stats.finish)}
            tab="path"
            profile={@profile}
          />
        </dl>
        <.form
          :if={@editing}
          for={@form}
          id="basics-form"
          phx-change="validate_basics"
          phx-submit="save_basics"
          class="grid gap-x-4 sm:grid-cols-2"
        >
          <.input field={@form[:name]} label="Name" />
          <.input field={@form[:years_experience]} type="number" label="Years of experience" />
          <.time_inputs form={@form} />
          <div class="sm:col-span-2"><.stack_pills field={@form[:home_stacks]} /></div>
          <.input field={@form[:deadline]} type="date" label="Deadline (optional)" />
          <div class="flex items-end pb-2">
            <.button variant="primary" phx-disable-with="Saving...">Save</.button>
          </div>
        </.form>
      </div>
    </section>
    """
  end

  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :tab, :string, required: true
  attr :profile, :map, required: true

  defp summary_tile(assigns) do
    ~H"""
    <.link
      patch={~p"/profiles/#{@profile}?tab=#{@tab}"}
      class="rounded-box border border-base-300 bg-base-100 px-3 py-2 transition hover:border-primary"
      id={"tile-#{@tab}"}
    >
      <dt class="flex items-center gap-1 text-xs text-base-content/80">
        <.icon name={@icon} class="size-4" /> {@label}
      </dt>
      <dd class="text-xl font-semibold">{@value}</dd>
    </.link>
    """
  end

  defp finish_label({:path, _date}), do: "Path finishes"
  defp finish_label({:estimate, _date}), do: "Could finish"
  defp finish_label(nil), do: "Finish"

  defp finish_value({_kind, date}), do: Calendar.strftime(date, "%b %Y")
  defp finish_value(nil), do: "—"

  @doc "A prompt that points to the next tab."
  attr :title, :string, required: true
  attr :text, :string, required: true
  attr :tab, :string, required: true
  attr :profile, :map, required: true

  def next_card(assigns) do
    ~H"""
    <.link
      patch={~p"/profiles/#{@profile}?tab=#{@tab}"}
      class="flex items-center gap-3 rounded-box border border-primary bg-primary/5 p-4 transition hover:bg-primary/10"
      id={"next-#{@tab}"}
    >
      <div class="flex-1">
        <p class="font-semibold">{@title}</p>
        <p class="text-sm text-base-content/80">{@text}</p>
      </div>
      <.icon name="hero-arrow-right" class="size-5" />
    </.link>
    """
  end

  @doc "Pills to pick one or more home stacks."
  attr :field, Phoenix.HTML.FormField, required: true

  def stack_pills(assigns) do
    ~H"""
    <fieldset class="fieldset" id={"#{@field.id}-pills"}>
      <legend class="label mb-1">Home stacks (pick all that apply)</legend>
      <input type="hidden" name={@field.name <> "[]"} value="" />
      <div class="flex flex-wrap gap-2">
        <label
          :for={stack <- HomeStacks.names()}
          class="btn btn-xs rounded-full border-base-300 bg-base-100 has-[:checked]:border-primary has-[:checked]:bg-primary has-[:checked]:text-primary-content"
        >
          <input
            type="checkbox"
            name={@field.name <> "[]"}
            value={stack}
            checked={stack in (@field.value || [])}
            class="hidden"
          />
          {stack}
        </label>
      </div>
    </fieldset>
    """
  end

  @doc "Daily session length and days per week."
  attr :form, Phoenix.HTML.Form, required: true

  def time_inputs(assigns) do
    minutes = to_int(assigns.form[:minutes_per_day].value, 20)
    days = to_int(assigns.form[:days_per_week].value, 5)
    assigns = assign(assigns, minutes: minutes, days: days, weekly: minutes * days)

    ~H"""
    <div class="fieldset sm:col-span-2" id="time-inputs">
      <label for={@form[:minutes_per_day].id} class="label mb-1">Time to learn each day</label>
      <input
        type="range"
        id={@form[:minutes_per_day].id}
        name={@form[:minutes_per_day].name}
        value={@minutes}
        min="10"
        max="180"
        step="5"
        class="range range-sm range-primary w-full"
      />
      <div class="mt-2 flex flex-wrap items-baseline gap-2">
        <span class="text-2xl font-semibold text-primary" id="minutes-value">{duration_text(@minutes)}</span>
        <span class="text-sm text-base-content/80">{minutes_hint(@minutes)}</span>
      </div>
      <p
        :for={msg <- Enum.map(@form[:minutes_per_day].errors, &translate_error/1)}
        class="mt-1 text-sm text-error"
      >
        {msg}
      </p>
    </div>
    <.input
      field={@form[:days_per_week]}
      type="select"
      label="Days per week"
      options={Enum.to_list(1..7)}
    />
    <div class="flex items-end pb-3 text-sm text-base-content/80" id="weekly-total">
      ≈ {duration_text(@weekly)} a week
    </div>
    """
  end

  defp to_int(value, _default) when is_integer(value), do: value

  defp to_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {int, _} -> int
      :error -> default
    end
  end

  defp to_int(_value, default), do: default

  @doc ~s(Minutes as text, for example "20 min" or "1 h 30 min".)
  @spec duration_text(non_neg_integer()) :: String.t()
  def duration_text(minutes) when minutes < 60, do: "#{minutes} min"
  def duration_text(minutes) when rem(minutes, 60) == 0, do: "#{div(minutes, 60)} h"
  def duration_text(minutes), do: "#{div(minutes, 60)} h #{rem(minutes, 60)} min"

  defp minutes_hint(minutes) when minutes <= 15, do: "A quick daily habit. Small steps still add up."
  defp minutes_hint(minutes) when minutes <= 25, do: "20 minutes before standup goes a long way."
  defp minutes_hint(minutes) when minutes <= 45, do: "A focused session most days. Steady progress."
  defp minutes_hint(minutes) when minutes <= 90, do: "Room for hands-on practice every day."
  defp minutes_hint(_minutes), do: "Deep-work sessions. Pace yourself."

  @doc "A profile's learning time, for example \"20 min/day · 5 days/week\"."
  @spec time_text(map()) :: String.t()
  def time_text(profile), do: "#{duration_text(profile.minutes_per_day)}/day · #{profile.days_per_week} days/week"

  defp deadline_text(nil), do: ""
  defp deadline_text(date), do: " · deadline #{Calendar.strftime(date, "%d %b %Y")}"

  attr :profile, :map, required: true
  attr :query, :string, required: true
  attr :results, :list, required: true
  attr :new_level, :atom, required: true
  attr :exact_match?, :boolean, required: true, doc: "the query already names a catalog skill or alias"

  def skills_card(assigns) do
    ~H"""
    <section class="card bg-base-100 border border-base-300" id="skills-card">
      <div class="card-body">
        <h2 class="card-title text-base">
          <.icon name="hero-academic-cap" class="size-5" /> Current skills
          <span class="badge badge-ghost">{length(@profile.skills)}</span>
        </h2>

        <form id="skill-search" phx-change="search_skill" phx-submit="search_skill" class="flex gap-2">
          <input
            type="search"
            name="q"
            value={@query}
            placeholder="Search skills, e.g. postgres, react, k8s"
            phx-debounce="200"
            autocomplete="off"
            class="input input-sm flex-1"
          />
          <select name="level" class="select select-sm w-36">
            {Phoenix.HTML.Form.options_for_select(Level.options(), @new_level)}
          </select>
        </form>

        <div :if={@query != ""} id="skill-results" class="flex flex-wrap gap-2">
          <button
            :for={skill <- @results}
            type="button"
            class="btn btn-xs btn-outline"
            phx-click="add_skill"
            phx-value-id={skill.id}
            id={"add-skill-#{skill.id}"}
          >
            <.icon name="hero-plus" class="size-3" /> {skill.name}
          </button>
          <button
            :if={not @exact_match?}
            type="button"
            class="btn btn-xs btn-ghost"
            phx-click="add_custom_skill"
            id="add-custom-skill"
          >
            <.icon name="hero-sparkles" class="size-3" /> Add "{String.trim(@query)}" as a new skill
          </button>
        </div>

        <div :if={@profile.skills == []} class="text-sm text-base-content/75">
          No skills yet. Search above to add them; import from a CV, CSV or GitHub is coming next.
        </div>

        <table :if={@profile.skills != []} class="table table-sm" id="profile-skills">
          <thead>
            <tr>
              <th>Skill</th>
              <th>Level</th>
              <th>Source</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            <tr :for={ps <- @profile.skills} id={"profile-skill-#{ps.skill_id}"}>
              <td class="font-medium">
                {ps.skill.name}
                <span :if={ps.skill.source == :custom} class="badge badge-xs badge-ghost">custom</span>
              </td>
              <td>
                <form phx-change="set_level" id={"level-form-#{ps.skill_id}"}>
                  <input type="hidden" name="skill_id" value={ps.skill_id} />
                  <select name="level" class="select select-xs">
                    {Phoenix.HTML.Form.options_for_select(Level.options(), ps.level)}
                  </select>
                </form>
              </td>
              <td><span class="badge badge-sm badge-outline">{ps.source}</span></td>
              <td class="text-right">
                <button
                  type="button"
                  class="btn btn-xs btn-ghost"
                  phx-click="remove_skill"
                  phx-value-id={ps.skill_id}
                  aria-label={"Remove #{ps.skill.name}"}
                >
                  <.icon name="hero-x-mark" class="size-4" />
                </button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>
    """
  end

  attr :form, :map, required: true

  def preferences_card(assigns) do
    assigns = assign(assigns, :prefs, assigns.form[:preferences].value || %Preferences{})

    ~H"""
    <section class="card bg-base-100 border border-base-300" id="preferences-card">
      <div class="card-body">
        <h2 class="card-title text-base">
          <.icon name="hero-heart" class="size-5" /> What matters to you
        </h2>
        <.form for={@form} id="preferences-form" phx-submit="save_preferences">
          <.inputs_for :let={pf} field={@form[:preferences]}>
            <div class="grid gap-4 sm:grid-cols-2">
              <label class="fieldset">
                <span class="label">Fastest route ↔ deep foundations</span>
                <input
                  type="range"
                  min="0"
                  max="100"
                  name={pf[:depth].name}
                  value={pf[:depth].value}
                  class="range range-sm range-primary"
                />
              </label>
              <label class="fieldset">
                <span class="label">Theory first ↔ learn by building</span>
                <input
                  type="range"
                  min="0"
                  max="100"
                  name={pf[:hands_on].name}
                  value={pf[:hands_on].value}
                  class="range range-sm range-primary"
                />
              </label>
            </div>
            <div class="fieldset">
              <span class="label">Weak spots to work on</span>
              <input type="hidden" name={pf[:weak_spots].name <> "[]"} value="" />
              <div class="flex flex-wrap gap-2">
                <label
                  :for={spot <- Preferences.weak_spot_options()}
                  class="label cursor-pointer gap-1"
                >
                  <input
                    type="checkbox"
                    name={pf[:weak_spots].name <> "[]"}
                    value={spot}
                    checked={spot in (pf[:weak_spots].value || [])}
                    class="checkbox checkbox-xs"
                  />
                  <span class="text-sm">{spot}</span>
                </label>
              </div>
            </div>
            <.input
              field={pf[:notes]}
              type="textarea"
              label="In your own words: goals, shortcomings, how you like to learn"
              placeholder="I want an Elixir job in 3 months. I'm weak at testing and learn best by building."
            />
          </.inputs_for>
          <.button variant="primary" phx-disable-with="Saving...">Save preferences</.button>
        </.form>
      </div>
    </section>
    """
  end

  attr :profile, :map, required: true
  attr :plan_goal, PlanGoal, required: true
  attr :skill_names, :map, required: true
  attr :goal_form, :map, required: true

  def goals_card(assigns) do
    assigns =
      assigns
      |> assign(:labels, PlanGoal.labels(assigns.plan_goal))
      |> assign(:full?, length(assigns.profile.goals) >= Profiles.max_goals())

    ~H"""
    <section class="card bg-base-100 border border-base-300" id="goals-card">
      <div class="card-body">
        <h2 class="card-title text-base">
          <.icon name="hero-flag" class="size-5" /> Goals
          <span class="badge badge-ghost">{length(@profile.goals)}/{Profiles.max_goals()}</span>
        </h2>

        <div
          :for={goal <- @profile.goals}
          class="rounded-box border border-base-300 p-3"
          id={"goal-#{goal.id}"}
        >
          <div class="flex items-start justify-between gap-2">
            <div>
              <span class="badge badge-primary badge-sm">{@labels[goal.id]}</span>
              <span class="badge badge-outline badge-sm">{goal.kind}</span>
              <p class="mt-1 font-medium">{goal.title}</p>
            </div>
            <button
              type="button"
              class="btn btn-xs btn-ghost"
              phx-click="delete_goal"
              phx-value-id={goal.id}
              aria-label={"Delete goal #{goal.title}"}
            >
              <.icon name="hero-trash" class="size-4" />
            </button>
          </div>
          <div class="mt-2 flex flex-wrap gap-1">
            <span :for={t <- goal.targets} class="badge badge-sm badge-ghost">
              {@skill_names[t.skill_id]} · {Level.label(t.level)}
            </span>
            <span :if={goal.targets == []} class="text-xs text-base-content/75">
              No target skills yet.
            </span>
          </div>
        </div>

        <div :if={not @full?} class="space-y-3">
          <form id="template-goal-form" phx-submit="add_template_goal" class="flex gap-2">
            <select name="template" class="select select-sm flex-1">
              <option value="">Pick a ready-made goal…</option>
              {Phoenix.HTML.Form.options_for_select(
                Enum.map(GoalTemplates.all(), &{&1.title, &1.key}),
                nil
              )}
            </select>
            <button class="btn btn-sm btn-primary">Add</button>
          </form>

          <details class="collapse collapse-arrow border border-base-300">
            <summary class="collapse-title text-sm">Or describe your own goal</summary>
            <div class="collapse-content">
              <.form for={@goal_form} id="custom-goal-form" phx-submit="add_custom_goal">
                <.input
                  field={@goal_form[:kind]}
                  type="select"
                  label="Kind"
                  options={Enum.map(Goal.kinds(), &{Phoenix.Naming.humanize(&1), &1})}
                />
                <.input
                  field={@goal_form[:title]}
                  label="Title"
                  placeholder="Contribute to Phoenix open source"
                />
                <.input field={@goal_form[:description]} type="textarea" label="Description" />
                <.button variant="primary">Add goal</.button>
              </.form>
            </div>
          </details>
        </div>
        <p :if={@full?} class="text-sm text-base-content/75">
          Three goals is the maximum. Delete one to add another.
        </p>
      </div>
    </section>
    """
  end

  attr :plan_goal, PlanGoal, required: true
  attr :skill_names, :map, required: true

  def plan_goal_card(assigns) do
    assigns =
      assigns
      |> assign(:labels, PlanGoal.labels(assigns.plan_goal))
      |> assign(:shared, length(PlanGoal.shared_targets(assigns.plan_goal)))

    ~H"""
    <section :if={@plan_goal.targets != []} class="card bg-base-200" id="plan-goal-card">
      <div class="card-body">
        <h2 class="card-title text-base">
          <.icon name="hero-squares-plus" class="size-5" /> Combined goal
        </h2>
        <p :if={length(@plan_goal.goals) > 1} class="text-sm text-base-content/80">
          {length(@plan_goal.goals)} goals merged into {length(@plan_goal.targets)} target skills; {@shared} serve more than one goal.
        </p>
        <ul class="space-y-1">
          <li :for={t <- @plan_goal.targets} class="flex items-center justify-between text-sm">
            <span>{@skill_names[t.skill_id]}
            <span class="text-base-content/75">· {Level.label(t.level)}</span></span>
            <span class="flex gap-1">
              <span :for={goal_id <- t.serves} class="badge badge-xs badge-primary">{@labels[goal_id]}</span>
            </span>
          </li>
        </ul>
      </div>
    </section>
    """
  end
end
