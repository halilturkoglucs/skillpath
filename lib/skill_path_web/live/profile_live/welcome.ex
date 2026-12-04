defmodule SkillPathWeb.ProfileLive.Welcome do
  @moduledoc """
  Onboarding for a new profile, in three steps like a phone app's setup:

  1. **About you:** the learner writes a few lines and may paste a CV or
     profile export.
  2. **A few questions:** follow-up questions the AI picks from what they
     wrote (fixed questions without AI), with tap-to-answer choices.
  3. **Review:** a draft profile (skills, stacks, goal, time, preferences)
     to tick off and adjust before anything is saved.

  Every AI step shows live progress and falls back to rules, so setup
  always finishes. "Fill it in myself" skips straight to the profile.
  """
  use SkillPathWeb, :live_view

  import SkillPathWeb.AIAsync

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Jobs.DraftProfile
  alias SkillPath.AI.Jobs.FollowUp
  alias SkillPath.Catalog
  alias SkillPath.Profiles
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.HomeStacks
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.Preferences

  @steps [about: "About you", questions: "A few questions", review: "Review"]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    profile = Profiles.get_profile!(id)
    skills = Catalog.list_skills()

    {:ok,
     socket
     |> init_ai()
     |> assign(
       page_title: "Set up #{profile.name}",
       profile: profile,
       catalog: skills,
       skill_names: Map.new(skills, &{&1.id, &1.name}),
       step: :about,
       about: "",
       cv: "",
       questions: [],
       draft: nil
     )}
  end

  ## Step 1: about you

  @impl true
  def handle_event("submit_about", %{"about" => about} = params, socket) do
    about = String.trim(about)

    if String.length(about) < 20 do
      {:noreply, put_flash(socket, :error, "Write a sentence or two, so the setup has something to go on.")}
    else
      {:noreply,
       socket
       |> assign(about: about, cv: String.trim(params["cv"] || ""))
       |> start_ai(:questions, FollowUp, %{about: about}, profile_id: socket.assigns.profile.id)}
    end
  end

  def handle_event("retry_questions", _params, socket) do
    {:noreply,
     start_ai(socket, :questions, FollowUp, %{about: socket.assigns.about}, profile_id: socket.assigns.profile.id)}
  end

  ## Step 2: questions

  def handle_event("submit_answers", params, socket) do
    answers =
      socket.assigns.questions
      |> Enum.with_index()
      |> Enum.map(fn {question, i} -> {question.text, answer(params, i)} end)
      |> Enum.reject(fn {_q, a} -> a == "" end)

    input = %{about: socket.assigns.about, cv: socket.assigns.cv, answers: answers, skills: socket.assigns.catalog}
    {:noreply, start_ai(socket, :draft, DraftProfile, input, profile_id: socket.assigns.profile.id)}
  end

  # Runs the draft again on the same text and answers, keeping the learner on the review step.
  def handle_event("retry_draft", _params, socket) do
    input = socket.assigns.ai[:draft].input
    {:noreply, start_ai(socket, :draft, DraftProfile, input, profile_id: socket.assigns.profile.id)}
  end

  ## Step 3: review and save

  def handle_event("save", params, socket) do
    choices = choices(params, socket.assigns)

    case Profiles.apply_onboarding(socket.assigns.profile, choices) do
      {:ok, profile} ->
        {:noreply,
         socket
         |> put_flash(:info, "You're set up. Here is what you need to learn for your goal.")
         |> push_navigate(to: ~p"/profiles/#{profile}?tab=#{if choices.goal, do: "gaps", else: "profile"}")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not save the draft. Check the values and try again.")}
    end
  end

  def handle_event("back", %{"to" => "about"}, socket), do: {:noreply, assign(socket, :step, :about)}
  def handle_event("back", %{"to" => "questions"}, socket), do: {:noreply, assign(socket, :step, :questions)}

  @impl true
  def handle_info({:ai_event, key, event}, socket), do: {:noreply, put_ai_event(socket, key, event)}

  @impl true
  def handle_async({:ai, :questions}, result, socket) do
    {questions, _source, socket} = finish_ai(socket, :questions, result)
    {:noreply, assign(socket, questions: questions, step: :questions)}
  end

  def handle_async({:ai, :draft}, result, socket) do
    {draft, _source, socket} = finish_ai(socket, :draft, result)
    {:noreply, assign(socket, draft: draft, step: :review)}
  end

  defp answer(params, i) do
    typed = String.trim(params["answer_#{i}"] || "")
    if typed == "", do: String.trim(params["choice_#{i}"] || ""), else: typed
  end

  # Only what the draft offered can be saved; values are re-checked here.
  defp choices(params, %{draft: draft, profile: profile}) do
    picked = Map.get(params, "skills", %{})

    skills =
      for skill <- draft.skills,
          %{"on" => "true"} = row <- [picked[to_string(skill.skill_id)] || %{}],
          do: %{skill_id: skill.skill_id, level: Cast.level(row["level"]) || skill.level, evidence: skill.evidence}

    %{
      basics: %{
        home_stacks: Enum.filter(HomeStacks.names(), &(&1 in List.wrap(params["home_stacks"]))),
        years_experience: Cast.int(parse_int(params["years"]), 0, 60) || profile.years_experience,
        minutes_per_day: Cast.int(parse_int(params["minutes_per_day"]), 5, 240) || profile.minutes_per_day,
        preferences: %{
          depth: Cast.int(parse_int(params["depth"]), 0, 100) || 50,
          hands_on: Cast.int(parse_int(params["hands_on"]), 0, 100) || 50,
          weak_spots: Enum.filter(Preferences.weak_spot_options(), &(&1 in List.wrap(params["weak_spots"]))),
          notes: Cast.text(params["notes"], 2_000)
        }
      },
      skills: skills,
      custom: Enum.filter(draft.unmatched, &(&1 in List.wrap(params["custom"]))),
      goal: if(params["goal_on"] == "true", do: draft.goal)
    }
  end

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> int
      _invalid -> nil
    end
  end

  defp parse_int(_value), do: nil

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mx-auto max-w-3xl space-y-6">
        <header class="space-y-3">
          <div class="flex flex-wrap items-center justify-between gap-2">
            <h1 class="text-2xl font-semibold">Let's set up {@profile.name}</h1>
            <.link navigate={~p"/profiles/#{@profile}"} class="btn btn-sm btn-ghost" id="skip-setup">
              Fill it in myself
            </.link>
          </div>
          <ol class="grid grid-cols-3 gap-2" aria-label="Setup steps">
            <li
              :for={{{key, label}, i} <- Enum.with_index(steps(), 1)}
              class="flex flex-col gap-1"
              aria-current={key == @step && "step"}
            >
              <span class={[
                "h-1.5 rounded-full",
                step_done?(key, @step) && "bg-primary",
                not step_done?(key, @step) && "bg-base-300"
              ]}></span>
              <span class={[
                "text-xs",
                key == @step && "font-semibold",
                key != @step && "text-base-content/80"
              ]}>
                {i}. {label}
              </span>
            </li>
          </ol>
        </header>

        <section :if={@step == :about} class="card bg-base-100 border border-base-300" id="step-about">
          <form class="card-body gap-4" phx-submit="submit_about" id="about-form">
            <div>
              <h2 class="text-lg font-semibold">Tell us about yourself</h2>
              <p class="text-sm text-base-content/80">
                What you work with, how long, and what you want to learn. Plain words are fine.
                This draft is a starting point: you review everything before it is saved.
              </p>
            </div>
            <label class="flex flex-col gap-1 text-sm" for="about">
              About you <textarea
                name="about"
                id="about"
                rows="5"
                maxlength="3000"
                required
                class="textarea w-full"
                placeholder="I'm a backend developer with 6 years of TypeScript and PostgreSQL. I want to move to Elixir and Phoenix. I learn best by building, I'm weak at testing, and I have about 30 minutes a day."
                phx-mounted={JS.focus()}
              >{@about}</textarea>
            </label>
            <details class="collapse collapse-arrow border border-base-300" open={@cv != ""}>
              <summary class="collapse-title text-sm">
                Paste a CV or LinkedIn / Proxify export (optional)
              </summary>
              <div class="collapse-content">
                <label for="cv" class="sr-only">CV or profile export text</label>
                <textarea name="cv" id="cv" rows="8" maxlength="20000" class="textarea w-full">{@cv}</textarea>
                <p class="mt-1 text-xs text-base-content/75">
                  Copy the text from the PDF export. Nothing is fetched from LinkedIn or Proxify.
                </p>
              </div>
            </details>
            <.ai_status
              id="questions-status"
              status={@ai[:questions]}
              label="a few questions for you"
            />
            <div class="flex justify-end">
              <button
                class="btn btn-primary"
                id="submit-about"
                disabled={match?(%{state: :running}, @ai[:questions])}
              >
                Continue <.icon name="hero-arrow-right" class="size-4" />
              </button>
            </div>
          </form>
        </section>

        <section
          :if={@step == :questions}
          class="card bg-base-100 border border-base-300"
          id="step-questions"
        >
          <form class="card-body gap-5" phx-submit="submit_answers" id="answers-form">
            <div>
              <h2 class="text-lg font-semibold">A few questions</h2>
              <p class="text-sm text-base-content/80">
                Tap an answer or write your own. Skip any you like.
              </p>
            </div>
            <.ai_status
              :if={match?(%{state: :done}, @ai[:questions])}
              id="questions-source"
              status={@ai[:questions]}
              label="questions"
              retry="retry_questions"
            />
            <fieldset
              :for={{question, i} <- Enum.with_index(@questions)}
              class="space-y-2"
              id={"question-#{i}"}
            >
              <legend class="font-medium">{question.text}</legend>
              <div :if={question.choices != []} class="flex flex-wrap gap-2">
                <label :for={choice <- question.choices} class="cursor-pointer">
                  <input type="radio" name={"choice_#{i}"} value={choice} class="peer sr-only" />
                  <span class="badge badge-lg border-base-content/25 bg-base-100 peer-checked:border-primary peer-checked:bg-primary/20 peer-focus-visible:ring-2 peer-focus-visible:ring-primary">
                    {choice}
                  </span>
                </label>
              </div>
              <label class="sr-only" for={"answer-#{i}"}>Your own answer</label>
              <input
                type="text"
                name={"answer_#{i}"}
                id={"answer-#{i}"}
                maxlength="300"
                class="input input-sm w-full"
                placeholder="Or in your own words"
              />
            </fieldset>
            <.ai_status id="draft-status" status={@ai[:draft]} label="your profile draft" />
            <div class="flex justify-between">
              <button type="button" class="btn btn-ghost" phx-click="back" phx-value-to="about">Back</button>
              <button
                class="btn btn-primary"
                id="submit-answers"
                disabled={match?(%{state: :running}, @ai[:draft])}
              >
                <.icon name="hero-sparkles" class="size-4" /> Draft my profile
              </button>
            </div>
          </form>
        </section>

        <.review_step
          :if={@step == :review}
          draft={@draft}
          profile={@profile}
          skill_names={@skill_names}
          ai={@ai}
        />
      </div>
    </Layouts.app>
    """
  end

  attr :draft, :map, required: true
  attr :profile, :map, required: true
  attr :skill_names, :map, required: true
  attr :ai, :map, required: true

  defp review_step(assigns) do
    ~H"""
    <section class="card bg-base-100 border border-base-300" id="step-review">
      <form class="card-body gap-6" phx-submit="save" id="review-form">
        <div>
          <h2 class="text-lg font-semibold">Review your draft</h2>
          <p class="text-sm text-base-content/80">
            Untick anything that's wrong and adjust levels. Nothing is saved until you press Save.
          </p>
          <div class="mt-2">
            <.ai_status
              id="draft-source"
              status={@ai[:draft]}
              label="your profile draft"
              retry="retry_draft"
            />
          </div>
        </div>

        <fieldset class="space-y-2" id="review-skills">
          <legend class="font-semibold">Skills you have ({length(@draft.skills)})</legend>
          <p :if={@draft.skills == []} class="text-sm text-base-content/80">
            No skills found. You can add them on your profile.
          </p>
          <div
            :for={skill <- @draft.skills}
            class="flex flex-wrap items-center gap-3 rounded-box border border-base-300 p-2"
            id={"review-skill-#{skill.skill_id}"}
          >
            <input type="hidden" name={"skills[#{skill.skill_id}][on]"} value="false" />
            <input
              type="checkbox"
              class="checkbox checkbox-sm"
              name={"skills[#{skill.skill_id}][on]"}
              value="true"
              checked
              id={"keep-skill-#{skill.skill_id}"}
            />
            <label for={"keep-skill-#{skill.skill_id}"} class="min-w-32 flex-1 font-medium">
              {@skill_names[skill.skill_id]}
              <span :if={skill.evidence} class="block text-xs font-normal text-base-content/75">{skill.evidence}</span>
            </label>
            <label class="sr-only" for={"level-#{skill.skill_id}"}>Level for {@skill_names[
              skill.skill_id
            ]}</label>
            <select
              name={"skills[#{skill.skill_id}][level]"}
              id={"level-#{skill.skill_id}"}
              class="select select-sm w-36"
            >
              {Phoenix.HTML.Form.options_for_select(Level.options(), skill.level)}
            </select>
          </div>
        </fieldset>

        <fieldset :if={@draft.unmatched != []} class="space-y-2" id="review-custom">
          <legend class="font-semibold">Not in our catalog</legend>
          <p class="text-sm text-base-content/80">Tick to add them as your own skills.</p>
          <label :for={name <- @draft.unmatched} class="label cursor-pointer gap-2">
            <input type="checkbox" class="checkbox checkbox-sm" name="custom[]" value={name} /> {name}
          </label>
        </fieldset>

        <fieldset class="space-y-2" id="review-goal">
          <legend class="font-semibold">Your goal</legend>
          <%= if @draft.goal do %>
            <label class="flex items-start gap-3 rounded-box border border-base-300 p-3">
              <input type="hidden" name="goal_on" value="false" />
              <input
                type="checkbox"
                class="checkbox checkbox-sm mt-0.5"
                name="goal_on"
                value="true"
                checked
                id="keep-goal"
              />
              <span>
                <span class="font-medium">{@draft.goal.title}</span>
                <span :if={@draft.goal.description} class="block text-sm text-base-content/80">{@draft.goal.description}</span>
                <span class="mt-1 flex flex-wrap gap-1">
                  <span
                    :for={t <- goal_targets(@draft.goal)}
                    class="badge badge-sm border-base-content/25 bg-base-100"
                  >
                    {@skill_names[t.skill_id]} · {Level.label(t.level)}
                  </span>
                </span>
              </span>
            </label>
          <% else %>
            <p class="text-sm text-base-content/80">
              No goal found. You can pick one on the Goals tab.
            </p>
          <% end %>
        </fieldset>

        <fieldset class="grid gap-4 sm:grid-cols-2" id="review-basics">
          <legend class="mb-2 font-semibold">Basics</legend>
          <div class="sm:col-span-2 flex flex-wrap gap-2">
            <label :for={stack <- HomeStacks.names()} class="cursor-pointer">
              <input
                type="checkbox"
                name="home_stacks[]"
                value={stack}
                checked={stack in @draft.home_stacks}
                class="peer sr-only"
              />
              <span class="badge border-base-content/25 bg-base-100 peer-checked:border-primary peer-checked:bg-primary/20 peer-focus-visible:ring-2 peer-focus-visible:ring-primary">
                {stack}
              </span>
            </label>
          </div>
          <label class="flex flex-col gap-1 text-sm" for="review-years">
            Years of experience
            <input
              type="number"
              name="years"
              id="review-years"
              min="0"
              max="60"
              value={@draft.years || @profile.years_experience}
              class="input input-sm w-28"
            />
          </label>
          <.duration_slider
            id="review-minutes"
            name="minutes_per_day"
            label="Time to learn each day"
            value={@draft.minutes_per_day || @profile.minutes_per_day}
            min={5}
            max={240}
          />
        </fieldset>

        <fieldset class="space-y-3" id="review-preferences">
          <legend class="font-semibold">What matters to you</legend>
          <.range_pair
            id="review-depth"
            name="depth"
            value={@draft.depth}
            left="Fastest route"
            right="Deep foundations"
          />
          <.range_pair
            id="review-hands-on"
            name="hands_on"
            value={@draft.hands_on}
            left="Theory first"
            right="Learn by building"
          />
          <div class="flex flex-wrap gap-2">
            <label :for={spot <- Preferences.weak_spot_options()} class="label cursor-pointer gap-1">
              <input
                type="checkbox"
                class="checkbox checkbox-xs"
                name="weak_spots[]"
                value={spot}
                checked={spot in @draft.weak_spots}
              /> {spot}
            </label>
          </div>
          <label class="flex flex-col gap-1 text-sm" for="review-notes">
            In your own words <textarea
              name="notes"
              id="review-notes"
              rows="3"
              maxlength="2000"
              class="textarea w-full"
            >{@draft.notes}</textarea>
          </label>
        </fieldset>

        <div class="flex justify-between">
          <button type="button" class="btn btn-ghost" phx-click="back" phx-value-to="questions">Back</button>
          <button class="btn btn-primary" id="save-draft" phx-disable-with="Saving…">
            <.icon name="hero-check" class="size-4" /> Save and see my gaps
          </button>
        </div>
      </form>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :value, :integer, required: true
  attr :left, :string, required: true
  attr :right, :string, required: true

  defp range_pair(assigns) do
    ~H"""
    <div class="flex flex-col gap-1">
      <label for={@id} class="sr-only">{@left} to {@right}</label>
      <input
        type="range"
        min="0"
        max="100"
        id={@id}
        name={@name}
        value={@value}
        class="range range-sm range-primary w-full"
      />
      <div class="flex justify-between text-xs text-base-content/80" aria-hidden="true">
        <span>{@left}</span><span>{@right}</span>
      </div>
    </div>
    """
  end

  defp steps, do: @steps

  defp step_done?(key, current) do
    order = Keyword.keys(@steps)
    Enum.find_index(order, &(&1 == key)) <= Enum.find_index(order, &(&1 == current))
  end

  defp goal_targets(%{template: key}) when is_binary(key) do
    case GoalTemplates.fetch(key) do
      {:ok, template} -> GoalTemplates.targets(template, Catalog.list_skills())
      :error -> []
    end
  end

  defp goal_targets(goal), do: goal.targets
end
