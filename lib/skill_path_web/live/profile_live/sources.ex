defmodule SkillPathWeb.ProfileLive.Sources do
  @moduledoc """
  Adds sources to a profile after setup: uploaded files, pasted text and
  public GitHub repos, read the same way as in onboarding.

  Text (pasted or from files) goes to the profile draft job for its skills
  (AI, or word matching without it); CSV rows and GitHub add claims. The
  review offers only what is new or at a different level than the profile
  says, and nothing is saved until the learner confirms.
  """
  use SkillPathWeb, :live_view

  import SkillPathWeb.AIAsync
  import SkillPathWeb.ImportComponents
  import SkillPathWeb.ImportFlow

  alias SkillPath.AI.Jobs.DraftProfile
  alias SkillPath.Catalog
  alias SkillPath.Imports
  alias SkillPath.Profiles
  alias SkillPath.Profiles.Level

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    profile = Profiles.get_profile!(id)
    skills = Catalog.list_skills()

    {:ok,
     socket
     |> init_ai()
     |> init_imports()
     |> assign(
       page_title: "Add sources · #{profile.name}",
       profile: profile,
       catalog: skills,
       skill_names: Map.new(skills, &{&1.id, &1.name}),
       text: "",
       found: nil,
       review: nil
     )}
  end

  @impl true
  def handle_event("validate", params, socket), do: {:noreply, assign(socket, :text, params["text"] || "")}

  def handle_event("cancel_upload", %{"ref" => ref}, socket), do: {:noreply, cancel_upload(socket, :docs, ref)}

  def handle_event("remove_import", %{"name" => name}, socket),
    do: {:noreply, update(socket, :imports, &Imports.drop_file(&1, name))}

  def handle_event("read", params, socket) do
    text = String.trim(params["text"] || "")
    github = String.trim(params["github"] || "")

    with :ok <- something_given(socket, text, github),
         {:ok, socket} <- fetch_github(socket, github) do
      socket = socket |> assign(text: text, review: nil) |> read_uploads()
      {:noreply, find_skills(socket, source_text(socket.assigns, text))}
    else
      {:error, message} -> {:noreply, put_flash(socket, :error, message)}
    end
  end

  def handle_event("retry_draft", _params, socket),
    do: {:noreply, find_skills(socket, source_text(socket.assigns, socket.assigns.text))}

  def handle_event("save", params, %{assigns: %{review: review}} = socket) when is_map(review) do
    choices = %{
      skills: picked_skills(params, review.skills),
      custom: Enum.filter(review.unmatched, &(&1 in List.wrap(params["custom"])))
    }

    case Profiles.apply_import(socket.assigns.profile, choices) do
      {:ok, profile} ->
        Profiles.broadcast_change(profile.id)
        count = length(choices.skills) + length(choices.custom)

        {:noreply,
         socket
         |> put_flash(:info, "Added #{count} #{if count == 1, do: "skill", else: "skills"} from your sources.")
         |> push_navigate(to: ~p"/profiles/#{profile}?tab=profile")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not save these skills. Try again.")}
    end
  end

  def handle_event("save", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:ai_event, key, event}, socket), do: {:noreply, put_ai_event(socket, key, event)}

  @impl true
  def handle_async({:ai, :draft}, result, socket) do
    {draft, _source, socket} = finish_ai(socket, :draft, result)
    {:noreply, socket |> assign(:found, Map.take(draft, [:skills, :unmatched])) |> show_review()}
  end

  def handle_async(:github, result, socket), do: {:noreply, socket |> put_github(result) |> show_review()}

  defp something_given(socket, text, github) do
    if text != "" or github != "" or socket.assigns.uploads.docs.entries != [] or socket.assigns.imports.files != [],
      do: :ok,
      else: {:error, "Add a file, some text or a GitHub name first."}
  end

  # Text goes to the draft job for its skills; with no text there is nothing to ask.
  defp find_skills(socket, ""), do: socket |> assign(:found, %{skills: [], unmatched: []}) |> show_review()

  defp find_skills(socket, text) do
    input = %{about: "", cv: text, answers: [], skills: socket.assigns.catalog, skills_only: true}

    socket
    |> assign(:found, nil)
    |> start_ai(:draft, DraftProfile, input, profile_id: socket.assigns.profile.id)
  end

  # The review waits for both the text and GitHub.
  defp show_review(%{assigns: %{found: nil}} = socket), do: socket
  defp show_review(%{assigns: %{github: %{state: :loading}}} = socket), do: socket

  defp show_review(%{assigns: %{found: found, profile: profile}} = socket) do
    have = Map.new(profile.skills, &{&1.skill_id, &1.level})
    names = MapSet.new(profile.skills, &String.downcase(&1.skill.name))

    skills =
      found.skills
      |> Imports.merge(claims(socket.assigns))
      |> Enum.reject(&(have[&1.skill_id] == &1.level))
      |> Enum.map(&against_profile(&1, have[&1.skill_id]))

    unmatched = Enum.reject(Enum.uniq(found.unmatched ++ socket.assigns.imports.unknown), &(String.downcase(&1) in names))
    assign(socket, :review, %{skills: skills, unmatched: unmatched})
  end

  defp against_profile(skill, nil), do: skill

  defp against_profile(skill, level) do
    note = Enum.join(Enum.reject([skill[:note], "Your profile says #{Level.label(level)}."], &is_nil/1), " ")
    Map.put(skill, :note, note)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mx-auto max-w-3xl space-y-6">
        <header class="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h1 class="text-2xl font-semibold">Add sources</h1>
            <p class="text-sm text-base-content/80">
              Files, text or GitHub for {@profile.name}. You choose what to keep.
            </p>
          </div>
          <.link
            navigate={~p"/profiles/#{@profile}?tab=profile"}
            class="btn btn-sm btn-ghost"
            id="back-to-profile"
          >
            <.icon name="hero-arrow-left" class="size-4" /> Back to profile
          </.link>
        </header>

        <section class="card bg-base-100 border border-base-300">
          <form class="card-body gap-4" id="sources-form" phx-change="validate" phx-submit="read">
            <label class="flex flex-col gap-1 text-sm" for="sources-text">
              Paste text (optional): a CV, a LinkedIn or Proxify export, notes <textarea
                name="text"
                id="sources-text"
                rows="5"
                maxlength="20000"
                class="textarea w-full"
              >{@text}</textarea>
            </label>
            <.sources uploads={@uploads} imports={@imports} github={@github} />
            <.ai_status
              id="draft-status"
              status={@ai[:draft]}
              label="skills from your text"
              retry="retry_draft"
            />
            <div class="flex justify-end">
              <button
                class="btn btn-primary"
                id="read-sources"
                disabled={match?(%{state: :running}, @ai[:draft]) or @github.state == :loading}
              >
                <.icon name="hero-magnifying-glass" class="size-4" /> Find skills
              </button>
            </div>
          </form>
        </section>

        <section
          :if={@review}
          class="card bg-base-100 border border-base-300"
          aria-labelledby="review-title"
        >
          <form class="card-body gap-4" id="sources-review" phx-submit="save">
            <div>
              <h2 class="text-lg font-semibold" id="review-title">What we found</h2>
              <.import_summary imports={@imports} github={@github} />
            </div>
            <%= if @review.skills == [] and @review.unmatched == [] do %>
              <p class="text-sm text-base-content/80" id="sources-nothing-new">
                Nothing new: your profile already has these skills at these levels.
              </p>
            <% else %>
              <p class="text-sm text-base-content/80">
                Untick anything that's wrong and adjust levels. Skills you already have show what your profile says.
              </p>
              <.claim_row
                :for={skill <- @review.skills}
                id={"source-skill-#{skill.skill_id}"}
                skill={skill}
                name={@skill_names[skill.skill_id]}
              />
              <fieldset :if={@review.unmatched != []} class="space-y-2" id="sources-custom">
                <legend class="font-semibold">Not in our catalog</legend>
                <label :for={name <- @review.unmatched} class="label cursor-pointer gap-2">
                  <input type="checkbox" class="checkbox checkbox-sm" name="custom[]" value={name} /> {name}
                </label>
              </fieldset>
              <div class="flex justify-end">
                <button class="btn btn-primary" id="save-sources" phx-disable-with="Saving…">
                  <.icon name="hero-check" class="size-4" /> Add to my profile
                </button>
              </div>
            <% end %>
          </form>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
