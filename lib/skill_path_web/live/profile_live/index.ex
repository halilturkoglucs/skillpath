defmodule SkillPathWeb.ProfileLive.Index do
  @moduledoc "Lists learner profiles and creates new ones."
  use SkillPathWeb, :live_view

  import SkillPathWeb.ProfileComponents, only: [stack_pills: 1, time_inputs: 1, time_text: 1]

  alias SkillPath.Profiles
  alias SkillPath.Profiles.Profile

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Profiles")
     |> assign(:form, to_form(Profiles.change_profile(%Profile{})))
     |> stream(:profiles, Profiles.list_profiles())}
  end

  @impl true
  def handle_event("validate", %{"profile" => params}, socket) do
    changeset = Profiles.change_profile(%Profile{}, params)
    {:noreply, assign(socket, :form, to_form(changeset, action: :validate))}
  end

  def handle_event("create", %{"profile" => params}, socket) do
    case Profiles.create_profile(params) do
      {:ok, profile} ->
        {:noreply,
         socket
         |> put_flash(:info, "Profile created. Add your skills and a goal.")
         |> push_navigate(to: ~p"/profiles/#{profile}")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    profile = Profiles.get_profile!(id)
    {:ok, _} = Profiles.delete_profile(profile)
    {:noreply, stream_delete(socket, :profiles, profile)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>
        Learning profiles
        <:subtitle>
          Each profile holds a developer's skills, what matters to them and up to three goals.
        </:subtitle>
      </.header>

      <div class="grid gap-6 md:grid-cols-3">
        <section class="card bg-base-200 md:col-span-1">
          <div class="card-body">
            <h2 class="card-title text-base">New profile</h2>
            <.form for={@form} id="profile-form" phx-change="validate" phx-submit="create">
              <.input field={@form[:name]} label="Name" placeholder="Ada" />
              <.stack_pills field={@form[:home_stacks]} />
              <.input field={@form[:years_experience]} type="number" label="Years of experience" />
              <.time_inputs form={@form} />
              <.button variant="primary" phx-disable-with="Creating..." class="btn btn-primary w-full">
                Create profile
              </.button>
            </.form>
          </div>
        </section>

        <section class="md:col-span-2">
          <div id="profiles" phx-update="stream" class="grid gap-4 sm:grid-cols-2">
            <div id="profiles-empty" class="hidden only:block text-base-content/75">
              No profiles yet. Create one to start.
            </div>
            <div
              :for={{dom_id, profile} <- @streams.profiles}
              id={dom_id}
              class="card bg-base-100 border border-base-300"
            >
              <div class="card-body">
                <h3 class="card-title">
                  <.link navigate={~p"/profiles/#{profile}"} class="link link-hover">{profile.name}</.link>
                </h3>
                <div class="flex flex-wrap gap-1">
                  <span
                    :for={stack <- profile.home_stacks}
                    class="badge badge-sm badge-primary badge-soft"
                  >
                    {stack}
                  </span>
                  <span :if={profile.home_stacks == []} class="text-sm text-base-content/75">No home stack set</span>
                </div>
                <p class="text-sm text-base-content/80">
                  {profile.years_experience} years · {time_text(profile)}
                </p>
                <div class="card-actions justify-end">
                  <.link navigate={~p"/profiles/#{profile}"} class="btn btn-sm btn-primary">Open</.link>
                  <button
                    type="button"
                    class="btn btn-sm btn-ghost"
                    phx-click="delete"
                    phx-value-id={profile.id}
                    data-confirm={"Delete #{profile.name}?"}
                  >
                    Delete
                  </button>
                </div>
              </div>
            </div>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
