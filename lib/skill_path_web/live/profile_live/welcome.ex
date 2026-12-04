defmodule SkillPathWeb.ProfileLive.Welcome do
  @moduledoc """
  Onboarding for a new profile, in three steps like a phone app's setup:

  1. **About you:** the learner writes a few lines and may paste a CV,
     upload files (CV, LinkedIn or Proxify PDF export, a skills CSV) and
     give a GitHub name. Files are read by `SkillPath.Imports.Document`
     and never stored; GitHub is read in the background.
  2. **A few questions:** follow-up questions the AI picks from what they
     wrote (fixed questions without AI), with tap-to-answer choices.
  3. **Review:** a draft profile (skills, stacks, goal, time, preferences)
     to tick off and adjust before anything is saved.

  Every AI step shows live progress and falls back to rules, so setup
  always finishes. "Fill it in myself" skips straight to the profile.
  """
  use SkillPathWeb, :live_view

  import SkillPathWeb.AIAsync
  import SkillPathWeb.ProfileComponents, only: [stack_pills: 1, time_inputs: 1]

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Jobs.DraftProfile
  alias SkillPath.AI.Jobs.FollowUp
  alias SkillPath.Catalog
  alias SkillPath.Imports
  alias SkillPath.Imports.Document
  alias SkillPath.Imports.GitHub
  alias SkillPath.Profiles
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.HomeStacks
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.Preferences

  @steps [about: "About you", questions: "A few questions", review: "Review"]
  @max_files 3
  @max_file_bytes 5_000_000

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
       draft: nil,
       pending_draft: nil,
       basics_form: nil,
       basics_saved?: false,
       imports: %{files: [], texts: [], claims: [], unknown: [], errors: []},
       github: %{name: nil, state: :none, claims: [], summary: nil}
     )
     |> allow_upload(:docs,
       accept: ~w(.pdf .docx .txt .md .csv),
       max_entries: @max_files,
       max_file_size: @max_file_bytes
     )}
  end

  ## Step 1: about you

  @impl true
  def handle_event("open_basics", _params, socket) do
    {:noreply, assign(socket, :basics_form, to_form(Profiles.change_profile(socket.assigns.profile)))}
  end

  def handle_event("close_basics", _params, socket), do: {:noreply, assign(socket, :basics_form, nil)}

  def handle_event("validate_basics", %{"profile" => params}, socket) do
    changeset = Profiles.change_profile(socket.assigns.profile, basics(params))
    {:noreply, assign(socket, :basics_form, to_form(changeset, action: :validate))}
  end

  def handle_event("save_basics", %{"profile" => params}, socket) do
    case Profiles.update_profile(socket.assigns.profile, basics(params)) do
      {:ok, profile} -> {:noreply, assign(socket, profile: profile, basics_form: nil, basics_saved?: true)}
      {:error, changeset} -> {:noreply, assign(socket, :basics_form, to_form(changeset))}
    end
  end

  def handle_event("validate_about", params, socket) do
    {:noreply, assign(socket, about: params["about"] || "", cv: params["cv"] || "")}
  end

  def handle_event("cancel_upload", %{"ref" => ref}, socket), do: {:noreply, cancel_upload(socket, :docs, ref)}

  def handle_event("remove_import", %{"name" => name}, socket) do
    {:noreply, update(socket, :imports, &Imports.drop_file(&1, name))}
  end

  def handle_event("submit_about", %{"about" => about} = params, socket) do
    about = String.trim(about)
    socket = assign(socket, about: about, cv: String.trim(params["cv"] || ""))

    with :ok <- enough_to_go_on(about, socket),
         {:ok, socket} <- maybe_fetch_github(socket, String.trim(params["github"] || "")) do
      socket = read_uploads(socket)
      input = %{about: follow_up_text(socket.assigns)}
      {:noreply, start_ai(socket, :questions, FollowUp, input, profile_id: socket.assigns.profile.id)}
    else
      {:error, message} -> {:noreply, put_flash(socket, :error, message)}
    end
  end

  def handle_event("retry_questions", _params, socket) do
    input = %{about: follow_up_text(socket.assigns)}
    {:noreply, start_ai(socket, :questions, FollowUp, input, profile_id: socket.assigns.profile.id)}
  end

  ## Step 2: questions

  def handle_event("submit_answers", params, socket) do
    answers =
      socket.assigns.questions
      |> Enum.with_index()
      |> Enum.map(fn {question, i} -> {question.text, answer(params, i)} end)
      |> Enum.reject(fn {_q, a} -> a == "" end)

    input = %{about: socket.assigns.about, cv: cv_text(socket.assigns), answers: answers, skills: socket.assigns.catalog}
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
    {:noreply, show_draft(assign(socket, :pending_draft, draft))}
  end

  def handle_async(:github, {:ok, {:ok, claims, summary}}, socket) do
    socket = update(socket, :github, &%{&1 | state: :done, claims: claims, summary: summary})
    {:noreply, show_draft(socket)}
  end

  def handle_async(:github, result, socket) do
    message =
      case result do
        {:ok, {:error, message}} -> message
        {:exit, _reason} -> "GitHub didn't answer. Check your connection, or skip GitHub."
      end

    socket = update(socket, :github, &%{&1 | state: {:error, message}, claims: [], summary: nil})
    {:noreply, show_draft(socket)}
  end

  # Only the basics can be changed here, whatever the form sends.
  defp basics(params), do: Map.take(params, ~w(home_stacks years_experience minutes_per_day days_per_week))

  ## Imports

  defp enough_to_go_on(about, socket) do
    has_files? = socket.assigns.uploads.docs.entries != [] or socket.assigns.imports.files != []

    if String.length(about) >= 20 or has_files? or socket.assigns.cv != "",
      do: :ok,
      else: {:error, "Write a sentence or two, or add a file, so the setup has something to go on."}
  end

  defp maybe_fetch_github(socket, ""),
    do: {:ok, assign(socket, :github, %{name: nil, state: :none, claims: [], summary: nil})}

  defp maybe_fetch_github(socket, input) do
    with {:ok, name} <- GitHub.username(input) do
      if socket.assigns.github.name == name and socket.assigns.github.state != :none do
        {:ok, socket}
      else
        catalog = socket.assigns.catalog

        {:ok,
         socket
         |> assign(:github, %{name: name, state: :loading, claims: [], summary: nil})
         |> start_async(:github, fn ->
           with {:ok, repos} <- GitHub.fetch(name), do: GitHub.claims(repos, catalog)
         end)}
      end
    end
  end

  defp read_uploads(socket) do
    reads =
      consume_uploaded_entries(socket, :docs, fn %{path: path}, entry -> {:ok, Document.read(path, entry.client_name)} end)

    update(socket, :imports, &Imports.add_reads(&1, reads, socket.assigns.catalog))
  end

  defp cv_text(%{cv: cv, imports: imports}),
    do: Enum.join([cv | Enum.map(imports.texts, fn {name, text} -> "From #{name}:\n#{text}" end)], "\n\n")

  # Follow-up questions need something to ask about: the learner's words, else the start of their files.
  defp follow_up_text(%{about: about} = assigns) do
    if String.length(about) >= 20, do: about, else: String.slice(about <> "\n" <> cv_text(assigns), 0, 1_500)
  end

  # The review waits for GitHub, so its skills are in the draft the learner sees.
  defp show_draft(%{assigns: %{pending_draft: nil}} = socket), do: socket
  defp show_draft(%{assigns: %{github: %{state: :loading}}} = socket), do: socket

  defp show_draft(%{assigns: %{pending_draft: draft, imports: imports, github: github, profile: profile}} = socket) do
    draft = %{
      draft
      | skills: Imports.merge(draft.skills, imports.claims ++ github.claims),
        unmatched: Enum.uniq(draft.unmatched ++ imports.unknown),
        home_stacks: Enum.uniq(profile.home_stacks ++ draft.home_stacks)
    }

    assign(socket, draft: draft, pending_draft: nil, step: :review)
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
          do: %{skill_id: skill.skill_id, level: Cast.level(row["level"]) || skill.level, evidence: skill[:evidence]}

    %{
      basics: %{
        home_stacks: Enum.filter(HomeStacks.names(), &(&1 in List.wrap(params["home_stacks"]))),
        years_experience: Cast.int(parse_int(params["years"]), 0, 60) || profile.years_experience,
        minutes_per_day: Cast.int(parse_int(params["minutes_per_day"]), 10, 240) || profile.minutes_per_day,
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

        <.basics_banner
          :if={@step == :about}
          form={@basics_form}
          saved?={@basics_saved?}
          profile={@profile}
        />

        <section :if={@step == :about} class="card bg-base-100 border border-base-300" id="step-about">
          <form
            class="card-body gap-4"
            phx-submit="submit_about"
            phx-change="validate_about"
            id="about-form"
          >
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
            <.sources uploads={@uploads} imports={@imports} github={@github} />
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
              <.import_summary imports={@imports} github={@github} />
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
          imports={@imports}
          github={@github}
        />
      </div>
    </Layouts.app>
    """
  end

  attr :draft, :map, required: true
  attr :profile, :map, required: true
  attr :skill_names, :map, required: true
  attr :ai, :map, required: true
  attr :imports, :map, required: true
  attr :github, :map, required: true

  defp review_step(assigns) do
    ~H"""
    <section class="card bg-base-100 border border-base-300" id="step-review">
      <form class="card-body gap-6" phx-submit="save" id="review-form">
        <div>
          <h2 class="text-lg font-semibold">Review your draft</h2>
          <p class="text-sm text-base-content/80">
            Untick anything that's wrong and adjust levels. Nothing is saved until you press Save.
          </p>
          <.import_summary imports={@imports} github={@github} />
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
              <span
                :if={skill[:note]}
                class="mt-0.5 flex items-center gap-1 text-xs font-normal text-warning-content"
              >
                <.icon name="hero-arrows-right-left-mini" class="size-3" /> {skill[:note]}
              </span>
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
            min={10}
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

  attr :form, :any, required: true
  attr :saved?, :boolean, required: true
  attr :profile, :map, required: true

  # The basics (stacks, experience, time) for those who would rather set them by hand.
  defp basics_banner(assigns) do
    ~H"""
    <section class="rounded-box border border-base-300 bg-base-200/60 p-4" id="basics-banner">
      <%= if @form do %>
        <.form
          for={@form}
          id="basics-form"
          phx-change="validate_basics"
          phx-submit="save_basics"
          class="space-y-3"
        >
          <h2 class="font-semibold">Your basics</h2>
          <.stack_pills field={@form[:home_stacks]} />
          <.input
            field={@form[:years_experience]}
            type="number"
            label="Years of experience"
            min="0"
            max="60"
          />
          <.time_inputs form={@form} />
          <div class="flex justify-end gap-2">
            <button type="button" class="btn btn-ghost btn-sm" phx-click="close_basics">Cancel</button>
            <button class="btn btn-primary btn-sm" id="save-basics">Save basics</button>
          </div>
        </.form>
      <% else %>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <p :if={!@saved?} class="text-sm">
            <span class="font-medium">Rather set the basics yourself?</span>
            Home stacks, experience and daily time. Or skip this: the draft suggests them.
          </p>
          <p :if={@saved?} class="flex items-center gap-1 text-sm" id="basics-saved" role="status">
            <.icon name="hero-check-circle" class="size-5 text-success" />
            Basics saved: {Enum.join(@profile.home_stacks, ", ")}{if @profile.home_stacks != [],
              do: " · "}{@profile.minutes_per_day} min a day.
          </p>
          <button type="button" class="btn btn-sm" phx-click="open_basics" id="open-basics">
            <.icon name="hero-adjustments-horizontal" class="size-4" /> {if @saved?,
              do: "Edit basics",
              else: "Set basics"}
          </button>
        </div>
      <% end %>
    </section>
    """
  end

  attr :uploads, :map, required: true
  attr :imports, :map, required: true
  attr :github, :map, required: true

  # Files and GitHub, on the first step.
  defp sources(assigns) do
    ~H"""
    <div class="space-y-3 rounded-box border border-base-300 p-3" id="sources">
      <div>
        <h3 class="text-sm font-semibold">Add files or GitHub (optional)</h3>
        <p class="text-xs text-base-content/80">
          A CV, a LinkedIn or Proxify PDF export, notes, or a skills CSV (skill,level). Up to 3 files,
          5 MB each. Files are read once and not stored. Nothing is fetched from LinkedIn or Proxify.
        </p>
      </div>
      <label
        class="flex cursor-pointer flex-col items-center gap-1 rounded-box border-2 border-dashed border-base-content/25 p-4 text-sm transition hover:border-primary hover:bg-primary/5 focus-within:border-primary"
        phx-drop-target={@uploads.docs.ref}
      >
        <.icon name="hero-arrow-up-tray" class="size-5" />
        <span>Drop files here or <span class="link link-primary">choose files</span></span>
        <span class="text-xs text-base-content/75">PDF, Word (.docx), text, Markdown or CSV</span>
        <.live_file_input upload={@uploads.docs} class="sr-only" />
      </label>
      <p :for={err <- upload_errors(@uploads.docs)} class="text-sm text-error" role="alert">
        {upload_error(err)}
      </p>
      <ul
        :if={@uploads.docs.entries != [] or @imports.files != []}
        class="space-y-1 text-sm"
        id="upload-list"
      >
        <li
          :for={entry <- @uploads.docs.entries}
          class="flex items-center gap-2"
          id={"upload-#{entry.ref}"}
        >
          <.icon name="hero-document-text" class="size-4 shrink-0" />
          <span class="min-w-0 flex-1 truncate">{entry.client_name}</span>
          <progress
            class="progress progress-primary w-20"
            value={entry.progress}
            max="100"
            aria-label={"Uploading #{entry.client_name}"}
          ></progress>
          <span :for={err <- upload_errors(@uploads.docs, entry)} class="text-xs text-error">{upload_error(
            err
          )}</span>
          <button
            type="button"
            class="btn btn-ghost btn-xs"
            phx-click="cancel_upload"
            phx-value-ref={entry.ref}
            aria-label={"Remove #{entry.client_name}"}
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </li>
        <li :for={file <- @imports.files} class="flex items-center gap-2" id={"imported-#{file.name}"}>
          <.icon name="hero-check-circle" class="size-4 shrink-0 text-success" />
          <span class="min-w-0 flex-1 truncate">{file.name} · read, {file.detail}</span>
          <button
            type="button"
            class="btn btn-ghost btn-xs"
            phx-click="remove_import"
            phx-value-name={file.name}
            aria-label={"Remove #{file.name}"}
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </li>
      </ul>
      <label class="flex flex-col gap-1 text-sm" for="github">
        GitHub user name or profile link
        <input
          type="text"
          name="github"
          id="github"
          value={@github.name}
          maxlength="100"
          autocomplete="off"
          spellcheck="false"
          class="input input-sm w-full sm:w-80"
          placeholder="octocat or https://github.com/octocat"
        />
        <span class="text-xs text-base-content/75">
          Reads your public repos' languages and topics from api.github.com. No sign-in.
        </span>
      </label>
    </div>
    """
  end

  defp upload_error(:too_large), do: "That file is over 5 MB."
  defp upload_error(:too_many_files), do: "Up to 3 files at a time."
  defp upload_error(:not_accepted), do: "Only PDF, Word (.docx), text, Markdown or CSV files."
  defp upload_error(_other), do: "That file couldn't be uploaded. Try again."

  attr :imports, :map, required: true
  attr :github, :map, required: true

  # What was read from files and GitHub, and what couldn't be.
  defp import_summary(assigns) do
    assigns = assign(assigns, :errors, assigns.imports.errors ++ github_error(assigns.github))

    ~H"""
    <div :if={@imports.files != [] or @github.state != :none or @errors != []} class="mt-2 space-y-2">
      <p
        class="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-base-content/85"
        id="import-summary"
      >
        <span :for={file <- @imports.files} class="inline-flex items-center gap-1">
          <.icon name="hero-document-check-mini" class="size-4 text-success" /> {file.name}: {file.detail}
        </span>
        <span :if={@github.state == :loading} class="inline-flex items-center gap-1" role="status">
          <span class="loading loading-spinner loading-xs"></span> Reading your GitHub repos…
        </span>
        <span :if={@github.summary} class="inline-flex items-center gap-1">
          <.icon name="hero-code-bracket-mini" class="size-4 text-success" /> {@github.summary}
        </span>
      </p>
      <div
        :if={@errors != []}
        class="alert alert-warning alert-soft items-start text-sm"
        role="status"
        id="import-errors"
      >
        <.icon name="hero-exclamation-triangle" class="size-5" />
        <ul>
          <li :for={error <- @errors}>{error}</li>
        </ul>
      </div>
    </div>
    """
  end

  defp github_error(%{state: {:error, message}}), do: [message]
  defp github_error(_github), do: []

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
