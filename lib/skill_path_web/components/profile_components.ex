defmodule SkillPathWeb.ProfileComponents do
  @moduledoc "Sections of the profile page."
  use SkillPathWeb, :html

  alias Phoenix.HTML.FormField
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
            <div class="mt-2 flex flex-wrap items-center gap-1">
              <span
                :for={stack <- @profile.home_stacks}
                class="badge badge-sm border-base-content/25 bg-base-100 text-base-content"
              >{stack}</span>
              <span :if={@profile.home_stacks == []} class="text-sm text-base-content/80">No home stack set</span>
            </div>
            <p class="mt-1 text-sm text-base-content/80">
              {@profile.years_experience} years · {time_text(@profile)}{deadline_text(
                @profile.deadline
              )}
            </p>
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
            value={@stats.goals}
            hint={"up to #{Profiles.max_goals()} goals"}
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
  attr :hint, :string, default: nil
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
      <dd :if={@hint} class="text-xs text-base-content/75">{@hint}</dd>
    </.link>
    """
  end

  defp finish_label({:complete, _date}), do: "Path"
  defp finish_label({:path, _date}), do: "Path finishes"
  defp finish_label({:estimate, _date}), do: "Could finish"
  defp finish_label(nil), do: "Finish"

  defp finish_value({:complete, _date}), do: "Complete"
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
  attr :field, FormField, required: true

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

  defp minutes_hint(minutes) when minutes <= 15, do: "A quick daily habit. Small steps still add up."
  defp minutes_hint(minutes) when minutes <= 25, do: "20 minutes before standup goes a long way."
  defp minutes_hint(minutes) when minutes <= 45, do: "A focused session most days. Steady progress."
  defp minutes_hint(minutes) when minutes <= 90, do: "Room for hands-on practice every day."
  defp minutes_hint(_minutes), do: "Deep-work sessions. Pace yourself."

  attr :id, :string, required: true
  attr :field, FormField, required: true
  attr :question, :string, required: true
  attr :left, :string, required: true
  attr :right, :string, required: true

  # A slider between two choices, each end labelled under the track so the
  # labels never collide.
  defp preference_slider(assigns) do
    ~H"""
    <div class="flex flex-col gap-1">
      <label for={@id} class="text-sm font-medium">{@question}</label>
      <input
        type="range"
        min="0"
        max="100"
        id={@id}
        name={@field.name}
        value={@field.value}
        class="range range-sm range-primary w-full"
        aria-valuetext={"#{@field.value} out of 100, from #{@left} to #{@right}"}
      />
      <div class="flex justify-between gap-4 text-xs text-base-content/80" aria-hidden="true">
        <span>{@left}</span>
        <span class="text-right">{@right}</span>
      </div>
    </div>
    """
  end

  defp source_label(:manual), do: "Added by you"
  defp source_label(:path), do: "From your path"
  defp source_label(:onboarding), do: "From setup"
  defp source_label(:import), do: "From your sources"
  defp source_label(source), do: source |> to_string() |> String.capitalize()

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
  attr :checked, :any, required: true, doc: "MapSet of skill ids selected for a bulk action"

  def skills_card(assigns) do
    ~H"""
    <section class="card bg-base-100 border border-base-300" id="skills-card">
      <div class="card-body">
        <h2 class="card-title text-base">
          <.icon name="hero-academic-cap" class="size-5" /> Current skills
          <span class="badge badge-ghost">{length(@profile.skills)}</span>
          <.link
            navigate={~p"/profiles/#{@profile}/sources"}
            class="btn btn-sm ms-auto"
            id="add-sources"
          >
            <.icon name="hero-document-arrow-up" class="size-4" /> Add from files or GitHub
          </.link>
        </h2>

        <form
          id="skill-search"
          phx-change="search_skill"
          phx-submit="submit_skill"
          class="rounded-box border border-dashed border-base-300 p-3"
          aria-labelledby="add-skill-title"
        >
          <p class="mb-2 text-sm font-medium" id="add-skill-title">
            <.icon name="hero-plus-circle" class="size-4" /> Add a skill you have
          </p>
          <div class="flex flex-wrap items-end gap-2">
            <label class="flex flex-1 flex-col text-xs" for="skill-search-q">
              Skill
              <input
                type="search"
                name="q"
                id="skill-search-q"
                value={@query}
                placeholder="e.g. postgres, react, k8s"
                phx-debounce="200"
                autocomplete="off"
                class="input input-sm w-full min-w-48"
              />
            </label>
            <label class="flex flex-col text-xs" for="skill-search-level">
              Your level
              <select name="level" id="skill-search-level" class="select select-sm w-36">
                {Phoenix.HTML.Form.options_for_select(Level.options(), @new_level)}
              </select>
            </label>
            <button
              class="btn btn-sm btn-primary"
              id="submit-skill"
              disabled={String.trim(@query) == ""}
            >
              <.icon name="hero-plus" class="size-4" /> Add
            </button>
          </div>
          <p class="mt-1 text-xs text-base-content/75">
            Type to search the catalog, then pick a match below or press Add for the best match.
          </p>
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
          No skills yet. Add them above; import from a CV, CSV or GitHub is coming next.
        </div>

        <.bulk_bar list="skills" selected={@checked} noun="skills">
          <button
            type="button"
            class="btn btn-xs btn-error"
            phx-click="ask_confirm"
            phx-value-action="remove_skills"
            id="bulk-remove-skills"
          >
            <.icon name="hero-trash" class="size-4" /> Remove
          </button>
        </.bulk_bar>

        <table :if={@profile.skills != []} class="table table-sm" id="profile-skills">
          <caption class="sr-only">Your current skills</caption>
          <thead>
            <tr>
              <th scope="col" class="w-8">
                <.select_all_box
                  list="skills"
                  selected={@checked}
                  total={length(@profile.skills)}
                  label="Select all skills"
                />
              </th>
              <th scope="col">Skill</th>
              <th scope="col">Level</th>
              <th scope="col">Source</th>
              <th scope="col"><span class="sr-only">Actions</span></th>
            </tr>
          </thead>
          <tbody>
            <tr :for={ps <- @profile.skills} id={"profile-skill-#{ps.skill_id}"}>
              <td>
                <.select_box list="skills" id={ps.skill_id} selected={@checked} label={ps.skill.name} />
              </td>
              <td class="font-medium">
                {ps.skill.name}
                <span :if={ps.skill.source == :custom} class="badge badge-xs badge-ghost">custom</span>
              </td>
              <td>
                <form phx-change="set_level" id={"level-form-#{ps.skill_id}"}>
                  <input type="hidden" name="skill_id" value={ps.skill_id} />
                  <label for={"level-select-#{ps.skill_id}"} class="sr-only">Level for {ps.skill.name}</label>
                  <select name="level" id={"level-select-#{ps.skill_id}"} class="select select-xs">
                    {Phoenix.HTML.Form.options_for_select(Level.options(), ps.level)}
                  </select>
                </form>
              </td>
              <td class="text-sm text-base-content/80">{source_label(ps.source)}</td>
              <td class="text-right">
                <button
                  type="button"
                  class="btn btn-xs btn-ghost"
                  phx-click="ask_confirm"
                  phx-value-action="remove_skill"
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
            <div class="space-y-4">
              <.preference_slider
                id="pref-depth"
                field={pf[:depth]}
                question="How should the path go?"
                left="Fastest route"
                right="Deep foundations"
              />
              <.preference_slider
                id="pref-hands-on"
                field={pf[:hands_on]}
                question="How do you like to learn?"
                left="Theory first"
                right="Learn by building"
              />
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
  attr :checked, :any, required: true, doc: "MapSet of goal ids selected for a bulk action"
  attr :editing_goal_id, :integer, default: nil
  attr :goal_edit_form, :map, default: nil
  attr :goal_suggestions, :list, default: [], doc: "targets suggested by the edited goal's words"
  attr :targets_ai, :map, default: nil, doc: "status of the AI target suggestion for the edited goal"
  attr :custom_suggestions, :list, default: [], doc: "targets the new custom goal will start with"
  attr :catalog_names, :list, required: true

  def goals_card(assigns) do
    assigns =
      assigns
      |> assign(:labels, PlanGoal.goal_info(assigns.plan_goal))
      |> assign(:open_count, Profiles.open_goal_count(assigns.profile))
      |> assign(:full?, Profiles.open_goal_count(assigns.profile) >= Profiles.max_goals())

    ~H"""
    <section
      class="card bg-base-100 border border-base-300"
      id="goals-card"
      aria-labelledby="goals-title"
    >
      <div class="card-body gap-4">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="card-title text-base" id="goals-title">
            <.icon name="hero-flag" class="size-5" /> Goals
            <span class="badge badge-ghost">
              {@open_count} open {if @open_count == 1, do: "goal", else: "goals"} · up to {Profiles.max_goals()}
            </span>
          </h2>
          <label :if={length(@profile.goals) > 1} class="flex items-center gap-2 text-sm">
            <.select_all_box
              list="goals"
              selected={@checked}
              total={length(@profile.goals)}
              label="Select all goals"
            /> Select all
          </label>
        </div>

        <.bulk_bar list="goals" selected={@checked} noun="goals">
          <button
            type="button"
            class="btn btn-xs btn-success"
            phx-click="ask_confirm"
            phx-value-action="complete_goals"
            id="bulk-complete-goals"
          >
            <.icon name="hero-check-badge" class="size-4" /> Mark complete
          </button>
          <button
            type="button"
            class="btn btn-xs btn-error"
            phx-click="ask_confirm"
            phx-value-action="delete_goals"
            id="bulk-delete-goals"
          >
            <.icon name="hero-trash" class="size-4" /> Delete
          </button>
        </.bulk_bar>

        <datalist id="goal-skill-names">
          <option :for={name <- @catalog_names} value={name} />
        </datalist>

        <article
          :for={goal <- @profile.goals}
          class={[
            "rounded-box border p-3",
            goal.id == @editing_goal_id && "border-primary",
            goal.id != @editing_goal_id && "border-base-300",
            goal.completed_on && "bg-base-200"
          ]}
          id={"goal-#{goal.id}"}
          aria-labelledby={"goal-title-#{goal.id}"}
        >
          <div class="flex items-start gap-3">
            <.select_box list="goals" id={goal.id} selected={@checked} label={goal.title} />
            <div class="flex-1">
              <div class="flex flex-wrap items-center gap-1">
                <.goal_badge info={@labels[goal.id]} size="badge-sm" />
                <span class="badge badge-outline badge-sm">{kind_label(goal.kind)}</span>
                <span
                  :if={goal.completed_on}
                  class="badge badge-success badge-sm"
                  id={"goal-completed-#{goal.id}"}
                >
                  <.icon name="hero-check-badge-mini" class="size-3" />
                  Completed {Calendar.strftime(goal.completed_on, "%d %b %Y")}
                </span>
              </div>
              <h3 class="mt-1 font-medium" id={"goal-title-#{goal.id}"}>{goal.title}</h3>
              <p :if={goal.description not in [nil, ""]} class="text-sm text-base-content/80">
                {goal.description}
              </p>
            </div>
            <div class="flex gap-1">
              <button
                :if={is_nil(goal.completed_on)}
                type="button"
                class="btn btn-xs btn-ghost"
                phx-click="ask_confirm"
                phx-value-action="complete_goal"
                phx-value-id={goal.id}
                id={"complete-goal-#{goal.id}"}
              >
                <.icon name="hero-check-badge" class="size-4" /> Mark complete
              </button>
              <button
                :if={goal.completed_on}
                type="button"
                class="btn btn-xs btn-ghost"
                phx-click="reopen_goal"
                phx-value-id={goal.id}
                id={"reopen-goal-#{goal.id}"}
              >
                <.icon name="hero-arrow-uturn-left" class="size-4" /> Reopen
              </button>
              <button
                :if={goal.id != @editing_goal_id}
                type="button"
                class="btn btn-xs btn-ghost"
                phx-click="edit_goal"
                phx-value-id={goal.id}
                id={"edit-goal-#{goal.id}"}
              >
                <.icon name="hero-pencil-square" class="size-4" /> Edit
              </button>
              <button
                type="button"
                class="btn btn-xs btn-ghost"
                phx-click="ask_confirm"
                phx-value-action="delete_goal"
                phx-value-id={goal.id}
                aria-label={"Delete goal #{goal.title}"}
                id={"delete-goal-#{goal.id}"}
              >
                <.icon name="hero-trash" class="size-4" />
              </button>
            </div>
          </div>

          <div :if={goal.id != @editing_goal_id} class="mt-2 flex flex-wrap gap-1">
            <span :for={t <- goal.targets} class="badge badge-sm badge-ghost">
              {@skill_names[t.skill_id]} · {Level.label(t.level)}
            </span>
            <button
              :if={goal.targets == []}
              type="button"
              class="btn btn-xs btn-outline btn-primary"
              phx-click="edit_goal"
              phx-value-id={goal.id}
            >
              <.icon name="hero-plus" class="size-4" /> No target skills yet: add some
            </button>
          </div>

          <.goal_editor
            :if={goal.id == @editing_goal_id}
            goal={goal}
            form={@goal_edit_form}
            skill_names={@skill_names}
            suggestions={@goal_suggestions}
            ai={@targets_ai}
          />
        </article>

        <div :if={not @full?} class="space-y-3">
          <form id="template-goal-form" phx-submit="add_template_goal" class="flex gap-2">
            <label for="template-goal-select" class="sr-only">Ready-made goal</label>
            <select name="template" id="template-goal-select" class="select select-sm flex-1">
              <option value="">Pick a ready-made goal…</option>
              {Phoenix.HTML.Form.options_for_select(
                Enum.map(GoalTemplates.all(), &{&1.title, &1.key}),
                nil
              )}
            </select>
            <button class="btn btn-sm btn-primary">Add</button>
          </form>

          <details
            class="collapse collapse-arrow border border-base-300"
            id="custom-goal"
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <summary class="collapse-title text-sm">Or describe your own goal</summary>
            <div class="collapse-content">
              <.form
                for={@goal_form}
                id="custom-goal-form"
                phx-change="preview_custom_goal"
                phx-submit="add_custom_goal"
              >
                <.input
                  field={@goal_form[:kind]}
                  type="select"
                  label="Kind"
                  options={Enum.map(Goal.kinds(), &{kind_label(&1), &1})}
                />
                <.input
                  field={@goal_form[:title]}
                  label="Title"
                  placeholder="Senior Rust engineer working with Docker"
                  phx-debounce="300"
                />
                <.input
                  field={@goal_form[:description]}
                  type="textarea"
                  label="Description"
                  phx-debounce="300"
                />
                <div class="mb-3 text-sm" id="custom-goal-suggestions" aria-live="polite">
                  <p :if={@custom_suggestions == []} class="text-base-content/75">
                    Name the skills in your own words and they become target skills.
                    You can add or change them after.
                  </p>
                  <div :if={@custom_suggestions != []}>
                    <p class="text-base-content/80">Starts with these target skills:</p>
                    <div class="mt-1 flex flex-wrap gap-1">
                      <span
                        :for={t <- @custom_suggestions}
                        class="badge badge-sm badge-primary badge-soft"
                      >
                        {@skill_names[t.skill_id]} · {Level.label(t.level)}
                      </span>
                    </div>
                  </div>
                </div>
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

  attr :goal, Goal, required: true
  attr :form, :map, required: true
  attr :skill_names, :map, required: true
  attr :suggestions, :list, required: true
  attr :ai, :map, default: nil

  defp goal_editor(assigns) do
    ~H"""
    <div class="mt-3 space-y-4 border-t border-base-300 pt-3" id="goal-editor">
      <.form for={@form} id="goal-edit-form" phx-change="validate_goal" phx-submit="save_goal">
        <div class="grid gap-x-4 sm:grid-cols-3">
          <.input
            field={@form[:kind]}
            type="select"
            label="Kind"
            options={Enum.map(Goal.kinds(), &{kind_label(&1), &1})}
          />
          <div class="sm:col-span-2"><.input field={@form[:title]} label="Title" /></div>
        </div>
        <.input field={@form[:description]} type="textarea" label="Description" />
        <div class="flex gap-2">
          <.button variant="primary" phx-disable-with="Saving...">Save</.button>
          <button type="button" class="btn" phx-click="cancel_edit_goal" id="cancel-edit-goal">Done</button>
        </div>
      </.form>

      <div>
        <h4 class="text-sm font-semibold" id="goal-targets-title">Target skills</h4>
        <p class="text-xs text-base-content/75">
          What this goal needs, and how well. Gap analysis and the path are built from these.
        </p>
        <ul class="mt-2 space-y-1" id="goal-targets" aria-labelledby="goal-targets-title">
          <li
            :for={t <- @goal.targets}
            class="flex items-center gap-2"
            id={"goal-target-#{t.skill_id}"}
          >
            <span class="flex-1 text-sm">{@skill_names[t.skill_id]}</span>
            <form phx-change="set_goal_target" id={"goal-target-level-#{t.skill_id}"}>
              <input type="hidden" name="skill_id" value={t.skill_id} />
              <label for={"goal-target-level-select-#{t.skill_id}"} class="sr-only">
                Level for {@skill_names[t.skill_id]}
              </label>
              <select
                name="level"
                id={"goal-target-level-select-#{t.skill_id}"}
                class="select select-xs"
              >
                {Phoenix.HTML.Form.options_for_select(Level.options(), t.level)}
              </select>
            </form>
            <button
              type="button"
              class="btn btn-xs btn-ghost"
              phx-click="ask_confirm"
              phx-value-action="remove_goal_target"
              phx-value-id={t.skill_id}
              aria-label={"Remove target #{@skill_names[t.skill_id]}"}
            >
              <.icon name="hero-x-mark" class="size-4" />
            </button>
          </li>
          <li :if={@goal.targets == []} class="text-sm text-base-content/75">None yet.</li>
        </ul>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-xs btn-outline btn-primary"
          phx-click="suggest_targets_ai"
          id="suggest-targets-ai"
          disabled={match?(%{state: :running}, @ai)}
        >
          <.icon name="hero-sparkles-mini" class="size-3" /> Suggest targets with AI
        </button>
        <span class="text-xs text-base-content/75">Reads the goal's title and description.</span>
      </div>
      <.ai_status
        id="targets-status"
        status={@ai}
        label="target suggestions"
        retry="suggest_targets_ai"
      />

      <div :if={@suggestions != []} id="goal-suggestions">
        <p class="text-sm text-base-content/80">
          {if match?(%{state: :done, source: :ai}, @ai),
            do: "Suggested by AI:",
            else: "Suggested from the goal's words:"}
        </p>
        <div class="mt-1 flex flex-wrap gap-1">
          <button
            :for={t <- @suggestions}
            type="button"
            class="btn btn-xs btn-outline btn-primary"
            phx-click="add_goal_target"
            phx-value-skill_id={t.skill_id}
            phx-value-level={t.level}
          >
            <.icon name="hero-plus-micro" class="size-3" /> {@skill_names[t.skill_id]} · {Level.label(
              t.level
            )}
          </button>
          <button
            :if={length(@suggestions) > 1}
            type="button"
            class="btn btn-xs btn-primary"
            phx-click="add_all_goal_suggestions"
            id="add-all-suggestions"
          >
            Add all
          </button>
        </div>
      </div>

      <form
        id="add-goal-target-form"
        phx-submit="add_goal_target_by_name"
        class="flex flex-wrap gap-2"
      >
        <label for="goal-target-name" class="sr-only">Skill to add as a target</label>
        <input
          type="text"
          name="name"
          id="goal-target-name"
          list="goal-skill-names"
          placeholder="Add a target skill…"
          autocomplete="off"
          class="input input-sm min-w-48 flex-1"
        />
        <label for="goal-target-new-level" class="sr-only">Target level</label>
        <select name="level" id="goal-target-new-level" class="select select-sm w-36">
          {Phoenix.HTML.Form.options_for_select(Level.options(), :intermediate)}
        </select>
        <button class="btn btn-sm btn-primary">Add target</button>
      </form>
    </div>
    """
  end

  defp kind_label(:role), do: "Role"
  defp kind_label(:project), do: "Project"
  defp kind_label(:stack), do: "New stack"

  attr :plan_goal, PlanGoal, required: true
  attr :skill_names, :map, required: true

  def plan_goal_card(assigns) do
    assigns =
      assigns
      |> assign(:labels, PlanGoal.goal_info(assigns.plan_goal))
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
        <ul class="divide-y divide-base-300">
          <li
            :for={t <- @plan_goal.targets}
            class="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 py-1.5 text-sm"
          >
            <span class="whitespace-nowrap">
              {@skill_names[t.skill_id]}
              <span class="text-base-content/80">· {Level.label(t.level)}</span>
            </span>
            <span class="flex flex-wrap justify-end gap-1">
              <.goal_badge :for={goal_id <- t.serves} info={@labels[goal_id]} />
            </span>
          </li>
        </ul>
      </div>
    </section>
    """
  end

  attr :profile, :map, required: true
  attr :items, :list, required: true

  @doc "The getting-started checklist; hidden once every step is done."
  def getting_started(assigns) do
    assigns = assign(assigns, :done, Enum.count(assigns.items, & &1.done?))

    ~H"""
    <section
      :if={@done < length(@items)}
      class="card bg-base-100 border border-primary/40"
      id="getting-started"
      aria-labelledby="getting-started-title"
    >
      <div class="card-body gap-3 py-4">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="card-title text-base" id="getting-started-title">
            <.icon name="hero-rocket-launch" class="size-5" /> Getting started
          </h2>
          <span class="text-sm text-base-content/80">{@done} of {length(@items)} done</span>
        </div>
        <progress
          class="progress progress-primary w-full"
          value={@done}
          max={length(@items)}
          aria-hidden="true"
        ></progress>
        <ol class="grid gap-2 sm:grid-cols-5">
          <li
            :for={{item, i} <- Enum.with_index(@items, 1)}
            id={"checklist-#{item.key}"}
            data-done={item.done? && "true"}
            class={[
              "rounded-box border p-2 text-sm",
              item.done? && "border-success/40 bg-success/10",
              !item.done? && "border-base-300"
            ]}
          >
            <span class="flex items-center gap-1 font-medium">
              <.icon :if={item.done?} name="hero-check-circle-mini" class="size-4 text-success" />
              <span :if={!item.done?} class="text-base-content/70">{i}.</span>
              <%= if item.done? do %>
                {item.label}<span class="sr-only"> (done)</span>
              <% else %>
                <.link navigate={checklist_link(@profile, item.key)} class="link link-hover">{item.label}</.link>
              <% end %>
            </span>
            <span :if={!item.done?} class="mt-0.5 block text-xs text-base-content/75">{item.hint}</span>
          </li>
        </ol>
      </div>
    </section>
    """
  end

  defp checklist_link(profile, :basics), do: ~p"/profiles/#{profile}/welcome"
  defp checklist_link(profile, :skills), do: ~p"/profiles/#{profile}/sources"
  defp checklist_link(profile, :goal), do: ~p"/profiles/#{profile}?tab=goals"
  defp checklist_link(profile, _path_or_session), do: ~p"/profiles/#{profile}?tab=path"
end
