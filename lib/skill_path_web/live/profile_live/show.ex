defmodule SkillPathWeb.ProfileLive.Show do
  @moduledoc """
  One learner's profile: skills, what matters to them, goals and the merged
  plan goal.
  """
  use SkillPathWeb, :live_view

  import SkillPathWeb.GapComponents
  import SkillPathWeb.PathComponents
  import SkillPathWeb.ProfileComponents

  alias SkillPath.Catalog
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning
  alias SkillPath.Profiles
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.PlanGoal

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    {:ok,
     socket
     |> assign_catalog()
     |> assign(:skill_query, "")
     |> assign(:skill_results, [])
     |> assign(:exact_match?, false)
     |> assign(:new_level, :intermediate)
     |> assign(:editing_basics, false)
     |> assign(:selected_strategy, nil)
     |> assign(:goal_form, to_form(Goal.changeset(%Goal{}, %{kind: :role})))
     |> load_profile(id)}
  end

  @impl true
  def handle_event("toggle_basics", _params, socket) do
    {:noreply, update(socket, :editing_basics, &(!&1))}
  end

  def handle_event("validate_basics", %{"profile" => params}, socket) do
    changeset = Profiles.change_profile(socket.assigns.profile, params)
    {:noreply, assign(socket, :basics_form, to_form(changeset, action: :validate))}
  end

  def handle_event("save_basics", %{"profile" => params}, socket) do
    case Profiles.update_profile(socket.assigns.profile, params) do
      {:ok, profile} ->
        {:noreply, socket |> assign(:editing_basics, false) |> load_profile(profile.id)}

      {:error, changeset} ->
        {:noreply, assign(socket, :basics_form, to_form(changeset))}
    end
  end

  def handle_event("save_preferences", %{"profile" => params}, socket) do
    case Profiles.update_profile(socket.assigns.profile, params) do
      {:ok, profile} ->
        {:noreply, socket |> put_flash(:info, "Preferences saved.") |> load_profile(profile.id)}

      {:error, changeset} ->
        {:noreply, assign(socket, :preferences_form, to_form(changeset))}
    end
  end

  def handle_event("search_skill", %{"q" => query, "level" => level}, socket) do
    owned = MapSet.new(socket.assigns.profile.skills, & &1.skill_id)

    results =
      socket.assigns.catalog
      |> Catalog.search(query, 12)
      |> Enum.reject(&MapSet.member?(owned, &1.id))
      |> Enum.take(8)

    {:noreply,
     socket
     |> assign(:skill_query, query)
     |> assign(:skill_results, results)
     |> assign(:exact_match?, Catalog.match_name(socket.assigns.catalog, query) != nil)
     |> assign(:new_level, parse_level(level))}
  end

  def handle_event("add_skill", %{"id" => skill_id}, socket) do
    socket |> put_skill(%{skill_id: skill_id, level: socket.assigns.new_level}) |> noreply()
  end

  def handle_event("add_custom_skill", _params, socket) do
    case Catalog.create_custom_skill(%{name: socket.assigns.skill_query}) do
      {:ok, skill} ->
        socket
        |> assign_catalog()
        |> put_skill(%{skill_id: skill.id, level: socket.assigns.new_level})
        |> noreply()

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, "Could not add skill: #{error_text(changeset)}")}
    end
  end

  def handle_event("set_level", %{"skill_id" => skill_id, "level" => level}, socket) do
    socket |> put_skill(%{skill_id: skill_id, level: level}) |> noreply()
  end

  def handle_event("remove_skill", %{"id" => skill_id}, socket) do
    :ok = Profiles.remove_skill(socket.assigns.profile, String.to_integer(skill_id))
    {:noreply, load_profile(socket, socket.assigns.profile.id)}
  end

  def handle_event("add_template_goal", %{"template" => ""}, socket), do: {:noreply, socket}

  def handle_event("add_template_goal", %{"template" => key}, socket) do
    case Profiles.create_goal_from_template(socket.assigns.profile, key) do
      {:ok, _goal} -> {:noreply, load_profile(socket, socket.assigns.profile.id)}
      {:error, :unknown_template} -> {:noreply, put_flash(socket, :error, "Unknown template.")}
      {:error, changeset} -> {:noreply, put_flash(socket, :error, error_text(changeset))}
    end
  end

  def handle_event("add_custom_goal", %{"goal" => params}, socket) do
    case Profiles.create_goal(socket.assigns.profile, params) do
      {:ok, _goal} ->
        {:noreply,
         socket
         |> assign(:goal_form, to_form(Goal.changeset(%Goal{}, %{kind: :role})))
         |> load_profile(socket.assigns.profile.id)}

      {:error, changeset} ->
        {:noreply, assign(socket, :goal_form, to_form(changeset))}
    end
  end

  def handle_event("exclude_gap", %{"id" => skill_id}, socket) do
    socket.assigns.profile
    |> Profiles.exclude_gap_skill(String.to_integer(skill_id))
    |> after_gap_edit(socket)
  end

  def handle_event("restore_gap", %{"id" => skill_id}, socket) do
    socket.assigns.profile
    |> Profiles.restore_gap_skill(String.to_integer(skill_id))
    |> after_gap_edit(socket)
  end

  def handle_event("add_gap", %{"name" => name, "level" => level}, socket) do
    case Catalog.match_name(socket.assigns.catalog, name) do
      nil ->
        {:noreply,
         put_flash(socket, :error, "No skill named \"#{String.slice(name, 0, 60)}\". Add it under Current skills first.")}

      skill ->
        socket.assigns.profile
        |> Profiles.include_gap_skill(skill.id, parse_level(level))
        |> after_gap_edit(socket)
    end
  end

  def handle_event("select_strategy", %{"strategy" => strategy}, socket) do
    {:noreply, assign(socket, :selected_strategy, parse_strategy(strategy, socket.assigns.selected_strategy))}
  end

  def handle_event("start_path", %{"strategy" => strategy}, socket) do
    %{preview: preview, profile: profile} = socket.assigns
    strategy = parse_strategy(strategy, preview.recommendation.strategy)
    plan = Enum.find(preview.plans, &(&1.strategy == strategy))
    reason = if strategy == preview.recommendation.strategy, do: preview.recommendation.reason

    case Planning.start_path(profile, plan, reason) do
      {:ok, _path} ->
        {:noreply, socket |> put_flash(:info, "Path started. Your first step is ready.") |> load_profile(profile.id)}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, "Could not start the path: #{error_text(changeset)}")}
    end
  end

  def handle_event("delete_goal", %{"id" => goal_id}, socket) do
    goal = Profiles.get_goal!(socket.assigns.profile, String.to_integer(goal_id))
    {:ok, _} = Profiles.delete_goal(goal)
    {:noreply, load_profile(socket, socket.assigns.profile.id)}
  end

  defp after_gap_edit({:ok, profile}, socket), do: {:noreply, load_profile(socket, profile.id)}

  defp after_gap_edit({:error, changeset}, socket) do
    {:noreply, put_flash(socket, :error, "Could not update the gap list: #{error_text(changeset)}")}
  end

  defp assign_catalog(socket) do
    catalog = Catalog.list_skills()

    socket
    |> assign(:catalog, catalog)
    |> assign(:tree, Tree.new(catalog))
    |> assign(:skill_names, Map.new(catalog, &{&1.id, &1.name}))
  end

  defp put_skill(socket, attrs) do
    case Profiles.put_skill(socket.assigns.profile, attrs) do
      {:ok, _} ->
        socket
        |> assign(:skill_query, "")
        |> assign(:skill_results, [])
        |> load_profile(socket.assigns.profile.id)

      {:error, changeset} ->
        put_flash(socket, :error, "Could not save skill: #{error_text(changeset)}")
    end
  end

  defp load_profile(socket, id) do
    profile = Profiles.get_profile!(id)
    plan_goal = Profiles.plan_goal(profile)

    socket
    |> assign(:page_title, profile.name)
    |> assign(:profile, profile)
    |> assign(:plan_goal, plan_goal)
    |> assign_gaps_and_plans(profile)
    |> assign(:excluded_skills, Enum.flat_map(profile.excluded_skill_ids, &List.wrap(socket.assigns.tree.skills[&1])))
    |> assign(:basics_form, to_form(Profiles.change_profile(profile)))
    |> assign(:preferences_form, to_form(Profiles.change_profile(profile)))
  end

  defp assign_gaps_and_plans(socket, profile) do
    gaps = Planning.gap_analysis(profile, socket.assigns.tree)
    preview = Planning.preview_plans(profile, gaps, socket.assigns.tree)

    socket
    |> assign(:gaps, gaps)
    |> assign(:preview, preview)
    |> assign(:active_path, Planning.active_path(profile))
    |> update(:selected_strategy, &(&1 || preview.recommendation.strategy))
  end

  defp noreply(socket), do: {:noreply, socket}

  # Maps a strategy name from the client to a known strategy, without creating atoms.
  defp parse_strategy(value, default),
    do: Enum.find(Planning.Builder.strategies(), default, &(Atom.to_string(&1) == value))

  # Maps form input to a known level without creating atoms from user input.
  defp parse_level(value), do: Enum.find(Level.all(), :intermediate, &(Atom.to_string(&1) == value))

  defp error_text(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc -> String.replace(acc, "%{#{key}}", to_string(value)) end)
    end)
    |> Enum.map_join("; ", fn {field, messages} -> "#{field} #{Enum.join(messages, ", ")}" end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.profile_header profile={@profile} form={@basics_form} editing={@editing_basics} />

      <div class="grid gap-6 lg:grid-cols-5">
        <div class="space-y-6 lg:col-span-3">
          <.skills_card
            profile={@profile}
            query={@skill_query}
            results={@skill_results}
            new_level={@new_level}
            exact_match?={@exact_match?}
          />
          <.preferences_card form={@preferences_form} />
        </div>
        <div class="space-y-6 lg:col-span-2">
          <.goals_card
            profile={@profile}
            plan_goal={@plan_goal}
            skill_names={@skill_names}
            goal_form={@goal_form}
          />
          <.plan_goal_card plan_goal={@plan_goal} skill_names={@skill_names} />
        </div>
      </div>

      <.gaps_card
        result={@gaps}
        labels={PlanGoal.labels(@plan_goal)}
        excluded={@excluded_skills}
        skill_names={Enum.map(@catalog, & &1.name)}
        has_targets?={@plan_goal.targets != [] or @profile.extra_targets != []}
      />

      <.active_path_card
        :if={@active_path}
        path={@active_path}
        labels={PlanGoal.labels(@plan_goal)}
        skill_names={@skill_names}
      />

      <.plans_card
        :if={@gaps.gaps != []}
        preview={@preview}
        selected={@selected_strategy}
        minutes_per_day={@profile.minutes_per_day}
        deadline={@profile.deadline}
        labels={PlanGoal.labels(@plan_goal)}
        skill_names={@skill_names}
        has_active?={@active_path != nil}
      />
    </Layouts.app>
    """
  end
end
