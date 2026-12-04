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
     |> assign(:checked, MapSet.new())
     |> assign(:confirm, nil)
     |> stream_profiles()}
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

  def handle_event("toggle_select", %{"list" => "profiles", "id" => id}, socket) do
    case Integer.parse(id) do
      {id, ""} -> {:noreply, update(socket, :checked, &toggle(&1, id))}
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("select_all", %{"list" => "profiles"}, socket) do
    ids = Enum.map(Profiles.list_profiles(), & &1.id)
    {:noreply, socket |> assign(:checked, MapSet.new(ids)) |> stream_profiles()}
  end

  def handle_event("clear_selection", %{"list" => "profiles"}, socket) do
    {:noreply, socket |> assign(:checked, MapSet.new()) |> stream_profiles()}
  end

  def handle_event("ask_confirm", %{"action" => "delete_profile", "id" => id}, socket) do
    case Integer.parse(id) do
      {id, ""} -> {:noreply, assign(socket, :confirm, delete_request([id]))}
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("ask_confirm", %{"action" => "delete_profiles"}, socket) do
    {:noreply, assign(socket, :confirm, delete_request(MapSet.to_list(socket.assigns.checked)))}
  end

  def handle_event("cancel_confirm", _params, socket), do: {:noreply, assign(socket, :confirm, nil)}

  def handle_event("confirm", _params, %{assigns: %{confirm: %{ids: ids}}} = socket) do
    count = Profiles.delete_profiles(ids)

    {:noreply,
     socket
     |> assign(confirm: nil, checked: MapSet.new())
     |> put_flash(:info, if(count == 1, do: "Deleted 1 profile.", else: "Deleted #{count} profiles."))
     |> stream_profiles()}
  end

  def handle_event("confirm", _params, socket), do: {:noreply, socket}

  defp delete_request(ids) do
    case Enum.filter(Profiles.list_profiles(), &(&1.id in ids)) do
      [] ->
        nil

      profiles ->
        %{
          title: if(length(profiles) == 1, do: "Delete this profile?", else: "Delete #{length(profiles)} profiles?"),
          body: "Their skills, goals and learning paths are deleted too. This cannot be undone.",
          items: Enum.map(profiles, & &1.name),
          confirm_label: "Delete",
          ids: Enum.map(profiles, & &1.id)
        }
    end
  end

  defp toggle(set, id), do: if(MapSet.member?(set, id), do: MapSet.delete(set, id), else: MapSet.put(set, id))

  defp stream_profiles(socket) do
    profiles = Profiles.list_profiles()

    socket
    |> assign(:profile_count, length(profiles))
    |> stream(:profiles, profiles, reset: true)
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
              <.input field={@form[:name]} label="Name" placeholder="e.g. Ada Lovelace" />
              <.stack_pills field={@form[:home_stacks]} />
              <.input field={@form[:years_experience]} type="number" label="Years of experience" />
              <.time_inputs form={@form} />
              <.button variant="primary" phx-disable-with="Creating..." class="btn btn-primary w-full">
                Create profile
              </.button>
            </.form>
          </div>
        </section>

        <section class="space-y-3 md:col-span-2" aria-label="Profiles">
          <label :if={@profile_count > 1} class="flex items-center gap-2 text-sm">
            <.select_all_box
              list="profiles"
              selected={@checked}
              total={@profile_count}
              label="Select all profiles"
            /> Select all
          </label>
          <.bulk_bar list="profiles" selected={@checked} noun="profiles">
            <button
              type="button"
              class="btn btn-xs btn-error"
              phx-click="ask_confirm"
              phx-value-action="delete_profiles"
              id="bulk-delete-profiles"
            >
              <.icon name="hero-trash" class="size-4" /> Delete
            </button>
          </.bulk_bar>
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
                  <.select_box
                    list="profiles"
                    id={profile.id}
                    selected={@checked}
                    label={profile.name}
                  />
                  <.link navigate={~p"/profiles/#{profile}"} class="link link-hover">{profile.name}</.link>
                </h3>
                <div class="flex flex-wrap gap-1">
                  <span
                    :for={stack <- profile.home_stacks}
                    class="badge badge-sm border-base-content/25 bg-base-100 text-base-content"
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
                    phx-click="ask_confirm"
                    phx-value-action="delete_profile"
                    phx-value-id={profile.id}
                    id={"delete-profile-#{profile.id}"}
                    aria-label={"Delete #{profile.name}"}
                  >
                    Delete
                  </button>
                </div>
              </div>
            </div>
          </div>
        </section>
      </div>
      <.confirm_modal confirm={@confirm} />
    </Layouts.app>
    """
  end
end
