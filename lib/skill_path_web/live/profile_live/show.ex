defmodule SkillPathWeb.ProfileLive.Show do
  @moduledoc """
  One learner's profile: skills, what matters to them, goals and the merged
  plan goal.
  """
  use SkillPathWeb, :live_view

  import SkillPathWeb.AIAsync
  import SkillPathWeb.AssistantComponents
  import SkillPathWeb.GapComponents
  import SkillPathWeb.PathComponents
  import SkillPathWeb.ProfileComponents

  alias SkillPath.AI.Jobs.Command
  alias SkillPath.AI.Jobs.GoalTargets
  alias SkillPath.AI.Jobs.PathAdvice
  alias SkillPath.AI.Jobs.StepCoach
  alias SkillPath.Assistant
  alias SkillPath.Catalog
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning
  alias SkillPath.Planning.PathDiff
  alias SkillPath.Profiles
  alias SkillPath.Profiles.Checklist
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.PlanGoal
  alias SkillPathWeb.LocalTime
  alias SkillPathWeb.PathComponents

  @lists ~w(skills gaps goals)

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
     |> assign(:selected_gap_id, nil)
     |> assign(:tab, "profile")
     |> assign(:checked, Map.new(@lists, &{&1, MapSet.new()}))
     |> assign(:confirm, nil)
     |> assign(:editing_goal_id, nil)
     |> assign(:goal_edit_form, nil)
     |> assign(:goal_suggestions, [])
     |> assign(:custom_suggestions, [])
     |> assign(:logging_step_id, nil)
     |> assign(:pane_step_id, nil)
     |> assign(:step_form, nil)
     |> assign(:editing_session_id, nil)
     |> init_ai()
     |> assign(:goal_form, to_form(Goal.changeset(%Goal{}, %{kind: :role})))
     |> assign_profile(id)
     |> subscribe()}
  end

  defp subscribe(socket) do
    if connected?(socket), do: Profiles.subscribe(socket.assigns.profile.id)
    socket
  end

  @tabs ~w(profile goals gaps path)

  @impl true
  ## Confirmation: every delete asks first
  def handle_params(params, _uri, socket) do
    tab = if params["tab"] in @tabs, do: params["tab"], else: "profile"
    {:noreply, assign(socket, :tab, tab)}
  end

  @impl true
  ## Selection for bulk actions
  def handle_info({:ai_event, key, event}, socket), do: {:noreply, put_ai_event(socket, key, event)}

  # Another tab changed this profile: show the same data here.
  def handle_info({:profile_changed, id}, socket), do: {:noreply, assign_profile(socket, id)}

  @impl true
  def handle_async({:ai, {:assistant, _section} = key}, result, socket) do
    {_proposal, _source, socket} = finish_ai(socket, key, result)
    {:noreply, socket}
  end

  def handle_async({:ai, :advice}, result, socket) do
    {_advice, _source, socket} = finish_ai(socket, :advice, result)
    {:noreply, socket}
  end

  def handle_async({:ai, {:targets, goal_id} = key}, result, socket) do
    {targets, _source, socket} = finish_ai(socket, key, result)

    case editing_goal(socket) do
      %{id: ^goal_id} = goal ->
        taken = MapSet.new(goal.targets, & &1.skill_id)
        {:noreply, assign(socket, :goal_suggestions, Enum.reject(targets, &MapSet.member?(taken, &1.skill_id)))}

      _closed_or_other ->
        {:noreply, socket}
    end
  end

  def handle_async({:ai, {:coach, step_id} = key}, result, socket) do
    {plan, source, socket} = finish_ai(socket, key, result)
    provider = socket.assigns.ai[key].provider

    case socket.assigns.active_path &&
           Planning.save_study_plan(socket.assigns.active_path, step_id, plan, source, provider) do
      {:ok, _step} -> {:noreply, load_profile(socket, socket.assigns.profile.id)}
      _gone -> {:noreply, socket}
    end
  end

  @impl true

  def handle_event("select_gap", %{"id" => skill_id}, socket) do
    selected =
      case Integer.parse(skill_id) do
        {id, ""} when id != socket.assigns.selected_gap_id -> id
        _same_or_invalid -> nil
      end

    {:noreply, socket |> assign(:selected_gap_id, selected) |> assign_gap_context()}
  end

  def handle_event("toggle_select", %{"list" => list, "id" => id}, socket) when list in @lists do
    case Integer.parse(id) do
      {id, ""} -> {:noreply, update(socket, :checked, &Map.update!(&1, list, fn set -> toggle(set, id) end))}
      _invalid -> {:noreply, socket}
    end

    ## Step pane: select, edit, notes

    ## Goal editing
  end

  def handle_event("select_all", %{"list" => list}, socket) when list in @lists do
    {:noreply, update(socket, :checked, &Map.put(&1, list, MapSet.new(selectable_ids(socket, list))))}
  end

  def handle_event("clear_selection", %{"list" => list}, socket) when list in @lists do
    {:noreply, update(socket, :checked, &Map.put(&1, list, MapSet.new()))}
  end

  def handle_event("ask_confirm", %{"action" => action} = params, socket) do
    {:noreply, assign(socket, :confirm, confirm_request(action, params, socket))}
  end

  def handle_event("cancel_confirm", _params, socket), do: {:noreply, assign(socket, :confirm, nil)}

  def handle_event("confirm", _params, %{assigns: %{confirm: nil}} = socket), do: {:noreply, socket}

  def handle_event("confirm", params, socket) do
    socket.assigns.confirm.run
    |> run_confirmed(assign(socket, :confirm, nil), params)
    |> noreply()
  end

  def handle_event("edit_goal", %{"id" => goal_id}, socket) do
    case find_goal(socket, goal_id) do
      nil -> {:noreply, socket}
      goal -> {:noreply, open_goal_editor(socket, goal)}
    end
  end

  def handle_event("cancel_edit_goal", _params, socket), do: {:noreply, close_goal_editor(socket)}

  def handle_event("validate_goal", %{"goal" => params}, socket) do
    with %Goal{} = goal <- editing_goal(socket) do
      changeset = Goal.changeset(goal, Map.take(params, ~w(kind title description)))
      {:noreply, assign(socket, :goal_edit_form, to_form(changeset, action: :validate, id: "goal-edit"))}
    end
  end

  def handle_event("save_goal", %{"goal" => params}, socket) do
    with %Goal{} = goal <- editing_goal(socket) do
      case Profiles.update_goal(goal, Map.take(params, ~w(kind title description))) do
        {:ok, goal} ->
          {:noreply, socket |> put_flash(:info, "Goal saved.") |> load_profile(goal.profile_id)}

        {:error, changeset} ->
          {:noreply, assign(socket, :goal_edit_form, to_form(changeset, id: "goal-edit"))}
      end

      ## Assistant box: propose, then apply what the learner picks
    end

    ## Progress
  end

  def handle_event("set_goal_target", %{"skill_id" => skill_id, "level" => level}, socket) do
    put_goal_target(socket, skill_id, parse_level(level))
  end

  def handle_event("add_goal_target", %{"skill_id" => skill_id, "level" => level}, socket) do
    put_goal_target(socket, skill_id, parse_level(level))
  end

  def handle_event("add_all_goal_suggestions", _params, socket) do
    with %Goal{} = goal <- editing_goal(socket) do
      targets = goal.targets ++ socket.assigns.goal_suggestions
      {:ok, _goal} = Profiles.update_goal(goal, %{targets: Enum.map(targets, &Map.take(&1, [:skill_id, :level]))})
      {:noreply, load_profile(socket, socket.assigns.profile.id)}
    end
  end

  def handle_event("add_goal_target_by_name", %{"name" => name, "level" => level}, socket) do
    case Catalog.match_name(socket.assigns.catalog, name) do
      nil -> {:noreply, put_flash(socket, :error, "No skill named \"#{String.slice(name, 0, 60)}\".")}
      skill -> put_goal_target(socket, Integer.to_string(skill.id), parse_level(level))
    end
  end

  def handle_event("assistant", %{"assistant" => %{"section" => name, "text" => text}}, socket) do
    with {:ok, section} <- Map.fetch(Assistant.sections(), name),
         text when text != "" <- String.trim(text),
         true <- Assistant.allow?(socket.assigns.profile.id) || :limited do
      {:noreply, start_assistant(socket, section, text)}
    else
      :limited ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "That's #{Assistant.per_hour()} requests in an hour. Use the forms, or try again later."
         )}

      _empty_or_unknown ->
        {:noreply, socket}
    end
  end

  def handle_event("assistant_retry", %{"id" => name}, socket) do
    with {:ok, section} <- Map.fetch(Assistant.sections(), name),
         %{input: %{text: text}} <- socket.assigns.ai[{:assistant, section}],
         true <- Assistant.allow?(socket.assigns.profile.id) do
      {:noreply, start_assistant(socket, section, text)}
    else
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("assistant_apply", %{"section" => name} = params, socket) do
    with {:ok, section} <- Map.fetch(Assistant.sections(), name),
         %{state: :done, value: %{actions: actions}} <- socket.assigns.ai[{:assistant, section}] do
      picked = picked_actions(actions, params["pick"])
      result = Assistant.apply(socket.assigns.profile.id, picked)

      {:noreply,
       socket
       |> clear_ai({:assistant, section})
       |> load_profile(socket.assigns.profile.id)
       |> assistant_flash(result)}
    else
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("assistant_discard", %{"id" => name}, socket) do
    case Map.fetch(Assistant.sections(), name) do
      {:ok, section} -> {:noreply, clear_ai(socket, {:assistant, section})}
      :error -> {:noreply, socket}
    end
  end

  def handle_event("explain_path", _params, %{assigns: %{active_path: %{}}} = socket) do
    %{progress: progress, changes: changes, profile: profile} = socket.assigns
    input = PathAdvice.input(progress, changes.diff, profile)
    {:noreply, start_ai(socket, :advice, PathAdvice, input, profile_id: profile.id)}
  end

  def handle_event("explain_path", _params, socket), do: {:noreply, socket}

  def handle_event("suggest_targets_ai", _params, socket) do
    case editing_goal(socket) do
      nil ->
        {:noreply, socket}

      goal ->
        input = %{
          text: goal_text(%{"title" => goal.title, "description" => goal.description}),
          skills: socket.assigns.catalog
        }

        {:noreply, start_ai(socket, {:targets, goal.id}, GoalTargets, input, profile_id: socket.assigns.profile.id)}
    end
  end

  def handle_event("preview_custom_goal", %{"goal" => params}, socket) do
    {:noreply,
     socket
     |> assign(:goal_form, to_form(Goal.changeset(%Goal{}, params)))
     |> assign(:custom_suggestions, Profiles.suggest_targets(goal_text(params)))}
  end

  def handle_event("open_log", %{"id" => id}, socket) do
    {:noreply, assign(socket, :logging_step_id, step_id(socket, id))}
  end

  def handle_event("coach_step", _params, %{assigns: %{pane: %{step: %{} = step}}} = socket) do
    %{profile: profile, skill_names: names, pane: pane} = socket.assigns

    input = %{
      title: step.title,
      skill_names: Enum.map(step.skill_ids, &names[&1]),
      from_level: step.from_level,
      to_level: step.to_level,
      minutes: step.minutes,
      minutes_per_day: profile.minutes_per_day,
      home_stacks: profile.home_stacks,
      notes: pane.sessions |> Enum.map(& &1.note) |> Enum.reject(&(&1 in [nil, ""]))
    }

    {:noreply, start_ai(socket, {:coach, step.id}, StepCoach, input, profile_id: profile.id)}
  end

  def handle_event("select_step", %{"id" => id}, socket) do
    {:noreply,
     socket
     |> assign(pane_step_id: step_id(socket, id), step_form: nil, editing_session_id: nil, logging_step_id: nil)
     |> assign_pane()}
  end

  def handle_event("edit_step", _params, %{assigns: %{pane: %{step: %{} = step}}} = socket) do
    {:noreply, socket |> assign(:step_form, to_form(Planning.change_step(step), as: :step)) |> assign_pane()}
  end

  def handle_event("validate_step", %{"step" => params}, %{assigns: %{pane: %{step: %{} = step}}} = socket) do
    changeset = step |> Planning.change_step(params) |> Map.put(:action, :validate)
    {:noreply, socket |> assign(:step_form, to_form(changeset, as: :step)) |> assign_pane()}
  end

  def handle_event("save_step", %{"step" => params}, %{assigns: %{pane: %{step: %{} = step}}} = socket) do
    case Planning.update_step(socket.assigns.active_path, step.id, params) do
      {:ok, step} ->
        {:noreply,
         socket
         |> assign(:step_form, nil)
         |> put_flash(:info, "Saved: #{step.title}.")
         |> load_profile(socket.assigns.profile.id)}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, socket |> assign(:step_form, to_form(changeset, as: :step)) |> assign_pane()}

      {:error, :not_found} ->
        {:noreply, load_profile(socket, socket.assigns.profile.id)}
    end
  end

  def handle_event("cancel_edit_step", _params, socket) do
    {:noreply, socket |> assign(:step_form, nil) |> assign_pane()}
  end

  def handle_event("session_note", %{"note" => note}, %{assigns: %{session: %{} = session}} = socket) do
    case Planning.update_session_note(socket.assigns.active_path, session.id, note) do
      {:ok, session} -> {:noreply, assign(socket, :session, session)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Notes can be up to 2,000 characters.")}
    end
  end

  def handle_event("session_note", _params, socket), do: {:noreply, socket}

  def handle_event("edit_session_note", %{"id" => id}, socket) do
    {:noreply, socket |> assign(:editing_session_id, pane_session_id(socket, id)) |> assign_pane()}
  end

  def handle_event("cancel_session_note", _params, socket) do
    {:noreply, socket |> assign(:editing_session_id, nil) |> assign_pane()}
  end

  def handle_event("save_session_note", %{"session_id" => id, "note" => note}, socket) do
    with session_id when is_integer(session_id) <- pane_session_id(socket, id),
         {:ok, _session} <- Planning.update_session_note(socket.assigns.active_path, session_id, note) do
      {:noreply, socket |> assign(:editing_session_id, nil) |> put_flash(:info, "Note saved.") |> assign_pane()}
    else
      _invalid -> {:noreply, put_flash(socket, :error, "Could not save that note. Notes can be up to 2,000 characters.")}
    end
  end

  def handle_event("cancel_log", _params, socket), do: {:noreply, assign(socket, :logging_step_id, nil)}

  def handle_event("log_minutes", %{"step_id" => id, "minutes" => minutes} = params, socket) do
    with step_id when is_integer(step_id) <- step_id(socket, id),
         {:ok, session} <-
           Planning.log_minutes(socket.assigns.active_path, step_id, parse_minutes(minutes), params["note"]) do
      {:noreply,
       socket
       |> assign(:logging_step_id, nil)
       |> put_flash(:info, "Logged #{duration_text(session.minutes)}.")
       |> load_profile(socket.assigns.profile.id)}
    else
      _invalid ->
        {:noreply, put_flash(socket, :error, "Log between 1 and #{Planning.max_session_minutes()} minutes at a time.")}
    end
  end

  def handle_event("start_session", %{"id" => id}, socket) do
    with step_id when is_integer(step_id) <- step_id(socket, id),
         {:ok, _session} <-
           Planning.start_session(
             socket.assigns.active_path,
             step_id,
             DateTime.utc_now(),
             socket.assigns.profile.minutes_per_day
           ) do
      {:noreply, socket |> assign(:logging_step_id, nil) |> load_profile(socket.assigns.profile.id)}
    else
      {:error, :already_running} -> {:noreply, put_flash(socket, :error, "A session is already running. Stop it first.")}
      {:error, :paused} -> {:noreply, put_flash(socket, :error, "Resume the path to start a session.")}
      _invalid -> {:noreply, socket}
    end
  end

  # A timer left running past the cap asks how long the learner studied
  # instead of logging the cap.
  def handle_event("stop_session", _params, %{assigns: %{session: %{} = session}} = socket) do
    if Planning.overran?(session),
      do: {:noreply, assign(socket, :confirm, overran_request(session, socket.assigns.utc_offset))},
      else: {:noreply, stop_session(socket, nil)}
  end

  def handle_event("stop_session", _params, socket), do: {:noreply, load_profile(socket, socket.assigns.profile.id)}

  def handle_event("pause_path", _params, socket) do
    with %{} = path <- socket.assigns.active_path,
         {:ok, _path} <- Planning.pause_path(path, today(socket)) do
      {:noreply,
       socket |> put_flash(:info, "Path paused. Resume when you're back.") |> load_profile(socket.assigns.profile.id)}
    else
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("resume_path", _params, socket) do
    with %{} = path <- socket.assigns.active_path,
         {:ok, _path} <- Planning.resume_path(path, today(socket)) do
      {:noreply,
       socket
       |> put_flash(:info, "Welcome back. The paused days don't count against you.")
       |> load_profile(socket.assigns.profile.id)}
    else
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("reopen_goal", %{"id" => _id} = params, socket) do
    case chosen_ids(socket, "goals", params) do
      [goal_id] ->
        case Profiles.reopen_goal(socket.assigns.profile, goal_id) do
          :ok ->
            {:noreply, socket |> put_flash(:info, "Goal reopened.") |> load_profile(socket.assigns.profile.id)}

          {:error, :too_many_goals} ->
            {:noreply,
             put_flash(
               socket,
               :error,
               "You already have #{Profiles.max_goals()} open goals. Complete or delete one first."
             )}

          {:error, :not_found} ->
            {:noreply, socket}
        end

      _invalid ->
        {:noreply, socket}
    end
  end

  def handle_event("know_step", %{"id" => id}, socket) do
    %{profile: profile, active_path: path} = socket.assigns

    with step_id when is_integer(step_id) <- step_id(socket, id),
         {:ok, step} <- Planning.know_step(profile, path, step_id, today(socket)) do
      {:noreply, socket |> put_flash(:info, "Marked as known: #{step.title}.") |> load_profile(profile.id)}
    else
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("reopen_step", %{"id" => id}, socket) do
    with step_id when is_integer(step_id) <- step_id(socket, id),
         {:ok, _step} <- Planning.reopen_step(socket.assigns.active_path, step_id) do
      {:noreply, load_profile(socket, socket.assigns.profile.id)}
    else
      _invalid -> {:noreply, socket}
    end
  end

  def handle_event("set_start_date", %{"started_on" => date}, socket) do
    case socket.assigns.active_path && Planning.set_start_date(socket.assigns.active_path, date, today(socket)) do
      {:ok, _path} ->
        {:noreply, socket |> put_flash(:info, "Start date updated.") |> load_profile(socket.assigns.profile.id)}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, "Start date #{error_text(changeset)}")}

      nil ->
        {:noreply, socket}
    end
  end

  def handle_event("apply_minutes", %{"minutes" => minutes}, socket) do
    with {minutes, ""} <- Integer.parse(minutes),
         {:ok, _profile} <- Profiles.update_profile(socket.assigns.profile, %{minutes_per_day: minutes}) do
      {:noreply,
       socket
       |> put_flash(:info, "Daily time set to #{minutes} min. Plans and finish dates updated.")
       |> load_profile(socket.assigns.profile.id)}
    else
      _invalid -> {:noreply, put_flash(socket, :error, "That daily time is out of range (10 to 480 minutes).")}
    end
  end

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
    {:noreply, assign_skill_search(socket, query, level)}
  end

  # Enter or the Add button: the skill the words name exactly, else the best
  # search match, else a new custom skill.
  def handle_event("submit_skill", %{"q" => query} = params, socket) do
    socket = assign_skill_search(socket, query, params["level"])
    owned = MapSet.new(socket.assigns.profile.skills, & &1.skill_id)

    case {String.trim(query), Catalog.match_name(socket.assigns.catalog, query), socket.assigns.skill_results} do
      {"", _match, _results} -> {:noreply, socket}
      {_query, %{id: id}, _results} -> add_found_skill(socket, id, owned)
      {_query, nil, [best | _rest]} -> add_found_skill(socket, best.id, owned)
      {_query, nil, []} -> handle_event("add_custom_skill", %{}, socket)
    end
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

  def handle_event("add_template_goal", %{"template" => ""}, socket), do: {:noreply, socket}

  def handle_event("add_template_goal", %{"template" => key}, socket) do
    case Profiles.create_goal_from_template(socket.assigns.profile, key) do
      {:ok, _goal} -> {:noreply, load_profile(socket, socket.assigns.profile.id)}
      {:error, :unknown_template} -> {:noreply, put_flash(socket, :error, "Unknown template.")}
      {:error, changeset} -> {:noreply, put_flash(socket, :error, error_text(changeset))}
    end
  end

  def handle_event("add_custom_goal", %{"goal" => params}, socket) do
    targets =
      params
      |> goal_text()
      |> Profiles.suggest_targets()
      |> Enum.map(&%{"skill_id" => &1.skill_id, "level" => Atom.to_string(&1.level)})

    case Profiles.create_goal(socket.assigns.profile, Map.put(params, "targets", targets)) do
      {:ok, goal} ->
        message =
          if targets == [],
            do: "Goal added. Add its target skills below.",
            else: "Goal added with #{length(targets)} target skills from your words. Check them below."

        {:noreply,
         socket
         |> assign(:goal_form, to_form(Goal.changeset(%Goal{}, %{kind: :role})))
         |> assign(:custom_suggestions, [])
         |> put_flash(:info, message)
         |> load_profile(socket.assigns.profile.id)
         |> open_goal_editor(goal)}

      {:error, changeset} ->
        {:noreply, assign(socket, :goal_form, to_form(changeset))}
    end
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

    case Planning.start_path(profile, plan, reason, today(socket)) do
      {:ok, _path} ->
        {:noreply,
         socket
         |> assign(:selected_strategy, strategy)
         |> put_flash(:info, "Path started. Your first step is ready.")
         |> load_profile(profile.id)}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, "Could not start the path: #{error_text(changeset)}")}
    end
  end

  # A step id from the client, only if it is a step of the active path.
  defp step_id(%{assigns: %{active_path: nil}}, _id), do: nil

  defp step_id(socket, id) do
    with {int, ""} <- Integer.parse(to_string(id)),
         true <- Enum.any?(socket.assigns.active_path.steps, &(&1.id == int)) do
      int
    else
      _invalid -> nil
    end
  end

  defp parse_minutes(""), do: nil

  defp parse_minutes(value) do
    case Integer.parse(value) do
      {minutes, ""} -> minutes
      _invalid -> -1
    end
  end

  defp next_text(socket, done_step) do
    case Enum.find(socket.assigns.active_path.steps, &(&1.status == :todo and &1.id != done_step.id)) do
      nil -> " That was the last step."
      next -> " Next: #{next.title}."
    end
  end

  defp assign_skill_search(socket, query, level) do
    owned = MapSet.new(socket.assigns.profile.skills, & &1.skill_id)

    results =
      socket.assigns.catalog
      |> Catalog.search(query, 12)
      |> Enum.reject(&MapSet.member?(owned, &1.id))
      |> Enum.take(8)

    socket
    |> assign(:skill_query, query)
    |> assign(:skill_results, results)
    |> assign(:exact_match?, Catalog.match_name(socket.assigns.catalog, query) != nil)
    |> assign(:new_level, parse_level(level))
  end

  defp add_found_skill(socket, skill_id, owned) do
    if MapSet.member?(owned, skill_id) do
      {:noreply, put_flash(socket, :info, "That skill is already on your profile. Change its level in the table.")}
    else
      socket |> put_skill(%{skill_id: skill_id, level: socket.assigns.new_level}) |> noreply()
    end
  end

  defp toggle(set, id), do: if(MapSet.member?(set, id), do: MapSet.delete(set, id), else: MapSet.put(set, id))

  defp selectable_ids(socket, "skills"), do: Enum.map(socket.assigns.profile.skills, & &1.skill_id)
  defp selectable_ids(socket, "gaps"), do: Enum.map(socket.assigns.gaps.gaps, & &1.skill.id)
  defp selectable_ids(socket, "goals"), do: Enum.map(socket.assigns.profile.goals, & &1.id)

  # Ids from the client, kept only if they are on this page.
  defp chosen_ids(socket, list, %{"id" => id}), do: chosen_ids(socket, list, [id])

  defp chosen_ids(socket, list, ids) when is_list(ids) do
    allowed = MapSet.new(selectable_ids(socket, list))

    for id <- ids, {int, ""} <- [Integer.parse(to_string(id))], MapSet.member?(allowed, int), uniq: true, do: int
  end

  defp checked_ids(socket, list), do: chosen_ids(socket, list, MapSet.to_list(socket.assigns.checked[list]))

  defp confirm_request("remove_skill", params, socket),
    do: remove_skills_request(chosen_ids(socket, "skills", params), socket)

  defp confirm_request("remove_skills", _params, socket), do: remove_skills_request(checked_ids(socket, "skills"), socket)

  defp confirm_request("exclude_gap", params, socket),
    do: exclude_gaps_request(chosen_ids(socket, "gaps", params), socket)

  defp confirm_request("exclude_gaps", _params, socket), do: exclude_gaps_request(checked_ids(socket, "gaps"), socket)

  defp confirm_request("delete_goal", params, socket),
    do: delete_goals_request(chosen_ids(socket, "goals", params), socket)

  defp confirm_request("delete_goals", _params, socket), do: delete_goals_request(checked_ids(socket, "goals"), socket)

  defp confirm_request("remove_goal_target", %{"id" => id}, socket) do
    with %Goal{} = goal <- editing_goal(socket),
         {skill_id, ""} <- Integer.parse(id),
         true <- Enum.any?(goal.targets, &(&1.skill_id == skill_id)) do
      %{
        title: "Remove this target skill?",
        body: "It leaves the goal \"#{goal.title}\", so gaps and plans no longer include it for this goal.",
        items: [socket.assigns.skill_names[skill_id]],
        confirm_label: "Remove",
        run: {:remove_goal_target, goal, skill_id}
      }
    else
      _invalid -> nil
    end
  end

  defp confirm_request("switch_path", %{"strategy" => strategy}, socket) do
    strategy = parse_strategy(strategy, socket.assigns.preview.recommendation.strategy)

    %{
      title: "Switch to #{PathComponents.strategy_name(strategy)}?",
      body:
        "Finished steps, time logged and notes carry over to the new path, and the steps they cover are left out. " <>
          "Your current path is archived, not deleted.",
      items: [],
      confirm_label: "Switch path",
      run: {:start_path, strategy}
    }
  end

  defp confirm_request("complete_step", %{"id" => id}, socket) do
    with step_id when is_integer(step_id) <- step_id(socket, id),
         %{status: :todo} = step <- Enum.find(socket.assigns.active_path.steps, &(&1.id == step_id)) do
      %{
        title: "Mark the whole step done?",
        body:
          "This finishes \"#{step.title}\" as a whole, not just today's session: your level in its skills goes up " <>
            "and the next step comes up. Only stopping for today? Use Stop or Log time instead. You can undo it later.",
        items: [],
        confirm_label: "Mark step done",
        tone: :primary,
        input: %{
          label: "How long did the whole step take?",
          name: "minutes",
          value: if(step.logged_minutes > 0, do: step.logged_minutes, else: step.minutes),
          min: 1,
          max: 10_000,
          hint:
            "Pre-filled with #{if step.logged_minutes > 0, do: "the time you logged", else: "the estimate"}. " <>
              "It sets your pace for the steps left."
        },
        run: {:complete_step, step_id}
      }
    else
      _invalid -> nil
    end
  end

  defp confirm_request("delete_step", %{"id" => id}, socket) do
    with step_id when is_integer(step_id) <- step_id(socket, id),
         %{} = step <- Enum.find(socket.assigns.active_path.steps, &(&1.id == step_id)) do
      sessions = Planning.step_sessions(socket.assigns.active_path, step_id)

      %{
        title: "Delete this step?",
        body:
          "The step and its #{length(sessions)} logged #{if length(sessions) == 1, do: "session", else: "sessions"} " <>
            "(#{duration_text(Enum.sum_by(sessions, &(&1.minutes || 0)))}) are deleted. A re-plan will not add it back. " <>
            "This cannot be undone.",
        items: [step.title],
        confirm_label: "Delete step",
        run: {:delete_step, step_id}
      }
    else
      _invalid -> nil
    end
  end

  defp confirm_request("delete_session", %{"id" => id}, socket) do
    with session_id when is_integer(session_id) <- pane_session_id(socket, id),
         %{} = session <- Enum.find(socket.assigns.pane.sessions, &(&1.id == session_id)) do
      %{
        title: "Delete this session?",
        body:
          "#{duration_text(session.minutes)} comes off \"#{socket.assigns.pane.step.title}\", and its note is lost. " <>
            "This cannot be undone.",
        items: [],
        confirm_label: "Delete session",
        run: {:delete_session, session_id}
      }
    else
      _invalid -> nil
    end
  end

  defp confirm_request("complete_goal", params, socket),
    do: complete_goals_request(open_goal_ids(socket, chosen_ids(socket, "goals", params)), socket)

  defp confirm_request("complete_goals", _params, socket),
    do: complete_goals_request(open_goal_ids(socket, checked_ids(socket, "goals")), socket)

  defp confirm_request("cancel_session", _params, %{assigns: %{session: %{}}}) do
    %{
      title: "Discard this session?",
      body: "The time on the timer is not logged.",
      items: [],
      confirm_label: "Discard",
      run: :cancel_session
    }
  end

  defp confirm_request("replan", _params, %{assigns: %{changes: %{diff: diff}}}) do
    if PathDiff.empty?(diff) do
      nil
    else
      %{
        title: "Update your path?",
        body:
          "Finished steps stay. Steps left to do are replaced: #{length(diff.added)} added, " <>
            "#{length(diff.removed)} no longer needed.",
        items: Enum.map(diff.added, &"New: #{&1.title}") ++ Enum.map(diff.removed, &"No longer needed: #{&1.title}"),
        confirm_label: "Update path",
        run: :replan
      }
    end
  end

  defp confirm_request(_action, _params, _socket), do: nil

  defp complete_goals_request([], _socket), do: nil

  defp complete_goals_request(ids, socket) do
    %{active_path: path, gaps: gaps, profile: profile} = socket.assigns
    serves? = fn serves -> Enum.any?(serves, &(&1 in ids)) end
    open_steps = if path, do: Enum.filter(path.steps, &(&1.status == :todo and serves?.(&1.serves))), else: []
    open_gaps = Enum.count(gaps.gaps, &serves?.(&1.serves))
    titles = for goal <- profile.goals, goal.id in ids, do: goal.title

    %{
      title: count_title("Mark", ids, "goal", "complete?"),
      body: complete_goals_body(open_steps, open_gaps),
      items: Enum.map(titles, &"Goal: #{&1}") ++ Enum.map(open_steps, &"Unfinished step: #{&1.title}"),
      confirm_label: "Mark complete",
      tone: if(open_steps == [] and open_gaps == 0, do: :primary),
      run: {:complete_goals, ids}
    }
  end

  defp complete_goals_body([], 0),
    do: "Every target is reached. The goal keeps its label and can be reopened at any time."

  defp complete_goals_body(open_steps, open_gaps) do
    "Not everything is done yet: #{length(open_steps)} unfinished path " <>
      "#{if length(open_steps) == 1, do: "step", else: "steps"} and #{open_gaps} skill " <>
      "#{if open_gaps == 1, do: "gap", else: "gaps"} still serve it. Completing it takes its targets out of your gaps; " <>
      "the path then offers to drop steps no other goal needs. Finished steps and logged time stay. You can reopen it."
  end

  defp open_goal_ids(socket, ids) do
    open = for goal <- socket.assigns.profile.goals, is_nil(goal.completed_on), into: MapSet.new(), do: goal.id
    Enum.filter(ids, &MapSet.member?(open, &1))
  end

  # A session id from the client, only if it is listed in the step pane.
  defp pane_session_id(socket, id) do
    with {int, ""} <- Integer.parse(to_string(id)),
         true <- Enum.any?(socket.assigns.pane.sessions, &(&1.id == int)) do
      int
    else
      _invalid -> nil
    end
  end

  defp remove_skills_request([], _socket), do: nil

  defp remove_skills_request(ids, socket) do
    names = for ps <- socket.assigns.profile.skills, ps.skill_id in ids, do: ps.skill.name

    %{
      title: count_title("Remove", ids, "skill", "from your profile?"),
      body: "Gap analysis and plans update straight away. You can add a skill again at any time.",
      items: names,
      confirm_label: "Remove",
      run: {:remove_skills, ids}
    }
  end

  defp exclude_gaps_request([], _socket), do: nil

  defp exclude_gaps_request(ids, socket) do
    names = for gap <- socket.assigns.gaps.gaps, gap.skill.id in ids, do: gap.skill.name

    %{
      title: count_title("Remove", ids, "skill", "from your gaps?"),
      body: "They stay out of your plans even if a goal needs them. You can restore them below the table.",
      items: names,
      confirm_label: "Remove from gaps",
      run: {:exclude_gaps, ids}
    }
  end

  defp delete_goals_request([], _socket), do: nil

  defp delete_goals_request(ids, socket) do
    names = for goal <- socket.assigns.profile.goals, goal.id in ids, do: goal.title

    %{
      title: count_title("Delete", ids, "goal", "?"),
      body:
        if(length(ids) == 1, do: "Its", else: "Their") <>
          " target skills leave your combined goal. This cannot be undone.",
      items: names,
      confirm_label: "Delete",
      run: {:delete_goals, ids}
    }
  end

  defp count_title(verb, [_one], noun, rest), do: String.replace("#{verb} this #{noun} #{rest}", " ?", "?")
  defp count_title(verb, ids, noun, rest), do: String.replace("#{verb} #{length(ids)} #{noun}s #{rest}", " ?", "?")

  defp run_confirmed({:complete_step, step_id}, socket, params) do
    %{profile: profile, active_path: path} = socket.assigns

    case Planning.complete_step(profile, path, step_id, parse_minutes(params["minutes"] || ""), today(socket)) do
      {:ok, step} ->
        socket
        |> assign(:pane_step_id, nil)
        |> put_flash(:info, "Done: #{step.title}.#{next_text(socket, step)}")
        |> load_profile(profile.id)

      _invalid ->
        put_flash(socket, :error, "Could not save that step. Minutes must be between 1 and 10,000.")
    end
  end

  defp run_confirmed({:stop_session, _session_id}, socket, params),
    do: stop_session(socket, parse_minutes(params["minutes"] || ""))

  defp run_confirmed(run, socket, _params), do: run_confirmed(run, socket)

  defp stop_session(socket, minutes) do
    case socket.assigns.active_path && Planning.stop_session(socket.assigns.active_path, DateTime.utc_now(), minutes) do
      {:ok, session} ->
        socket
        |> put_flash(:info, "Logged #{duration_text(session.minutes)}. When you can do what the step says, mark it done.")
        |> load_profile(socket.assigns.profile.id)

      {:error, :invalid_minutes} ->
        put_flash(socket, :error, "Could not log that. Minutes must be between 1 and #{Planning.max_session_minutes()}.")

      _not_running ->
        socket |> put_flash(:info, "That session was already stopped.") |> load_profile(socket.assigns.profile.id)
    end
  end

  defp overran_request(session, utc_offset) do
    max = Planning.max_session_minutes()

    %{
      title: "Still studying?",
      body:
        "This timer has run since #{LocalTime.format(session.started_at, utc_offset, "%a %d %b, %H:%M")}, longer than one sitting " <>
          "can log (#{duration_text(max)}). It was most likely left running. How long did you study?",
      items: [],
      confirm_label: "Stop and log",
      tone: :primary,
      input: %{
        label: "Time you studied",
        name: "minutes",
        value: min(session.target_minutes || 30, max),
        min: 1,
        max: max,
        hint: "Pre-filled with this session's target. Cancel keeps the timer running."
      },
      run: {:stop_session, session.id}
    }
  end

  defp run_confirmed({:remove_skills, ids}, socket) do
    :ok = Profiles.remove_skills(socket.assigns.profile, ids)
    done(socket, "skills", "Removed #{plural(ids, "skill")}.")
  end

  defp run_confirmed({:exclude_gaps, ids}, socket) do
    {:ok, _profile} = Profiles.exclude_gap_skills(socket.assigns.profile, ids)
    done(socket, "gaps", "Removed #{plural(ids, "skill")} from your gaps.")
  end

  defp run_confirmed({:delete_goals, ids}, socket) do
    count = Profiles.delete_goals(socket.assigns.profile, ids)

    socket
    |> then(&if(&1.assigns.editing_goal_id in ids, do: close_goal_editor(&1), else: &1))
    |> done("goals", "Deleted #{plural(List.duplicate(nil, count), "goal")}.")
  end

  defp run_confirmed({:remove_goal_target, goal, skill_id}, socket) do
    {:ok, _goal} = Profiles.remove_goal_target(goal, skill_id)
    load_profile(socket, socket.assigns.profile.id)
  end

  defp run_confirmed({:delete_step, step_id}, socket) do
    case Planning.delete_step(socket.assigns.active_path, step_id) do
      {:ok, _path} ->
        socket
        |> assign(pane_step_id: nil, step_form: nil)
        |> put_flash(:info, "Step deleted.")
        |> load_profile(socket.assigns.profile.id)

      {:error, _reason} ->
        load_profile(socket, socket.assigns.profile.id)
    end
  end

  defp run_confirmed({:delete_session, session_id}, socket) do
    {:ok, _session} = Planning.delete_session(socket.assigns.active_path, session_id)
    socket |> put_flash(:info, "Session deleted.") |> load_profile(socket.assigns.profile.id)
  end

  defp run_confirmed({:complete_goals, ids}, socket) do
    count = Profiles.complete_goals(socket.assigns.profile, ids, today(socket))

    socket
    |> update(:checked, &Map.put(&1, "goals", MapSet.new()))
    |> load_profile(socket.assigns.profile.id)
    |> then(fn socket ->
      hint =
        if socket.assigns.changes && not PathDiff.empty?(socket.assigns.changes.diff),
          do: " Your path can now drop the steps it no longer needs.",
          else: ""

      put_flash(socket, :info, "#{count} #{if count == 1, do: "goal", else: "goals"} marked complete.#{hint}")
    end)
  end

  defp run_confirmed(:cancel_session, socket) do
    :ok = Planning.cancel_session(socket.assigns.active_path)
    socket |> put_flash(:info, "Session discarded.") |> load_profile(socket.assigns.profile.id)
  end

  defp run_confirmed(:replan, socket) do
    %{active_path: path, profile: profile, changes: %{plan: plan, diff: diff}} = socket.assigns
    {:ok, _path} = Planning.replan(path, profile, plan, diff)
    socket |> put_flash(:info, "Path updated. Finished steps kept.") |> load_profile(profile.id)
  end

  defp run_confirmed({:start_path, strategy}, socket) do
    {:noreply, socket} = handle_event("start_path", %{"strategy" => Atom.to_string(strategy)}, socket)
    socket
  end

  defp done(socket, list, message) do
    socket
    |> update(:checked, &Map.put(&1, list, MapSet.new()))
    |> put_flash(:info, message)
    |> load_profile(socket.assigns.profile.id)
  end

  defp plural([_one], noun), do: "1 #{noun}"
  defp plural(items, noun), do: "#{length(items)} #{noun}s"

  defp find_goal(socket, goal_id) do
    case Integer.parse(to_string(goal_id)) do
      {id, ""} -> Enum.find(socket.assigns.profile.goals, &(&1.id == id))
      _invalid -> nil
    end
  end

  defp start_assistant(socket, section, text) do
    profile = socket.assigns.profile
    input = Command.input(section, text, Assistant.context(profile))
    start_ai(socket, {:assistant, section}, Command, input, profile_id: profile.id)
  end

  # Only indexes come from the page; the actions themselves never leave the server.
  defp picked_actions(actions, picks) when is_list(picks) do
    picks
    |> Enum.flat_map(fn pick ->
      case Integer.parse(pick) do
        {i, ""} when i >= 0 -> List.wrap(Enum.at(actions, i))
        _invalid -> []
      end
    end)
    |> Enum.uniq()
  end

  defp picked_actions(_actions, _picks), do: []

  defp assistant_flash(socket, %{applied: [], failed: []}),
    do: put_flash(socket, :info, "Nothing was picked, so nothing changed.")

  defp assistant_flash(socket, %{applied: applied, failed: failed}) do
    socket = if applied == [], do: socket, else: put_flash(socket, :info, "Applied #{count_text(length(applied))}.")
    if failed == [], do: socket, else: put_flash(socket, :error, "Not applied: " <> Enum.join(failed, " "))
  end

  defp count_text(1), do: "1 change"
  defp count_text(n), do: "#{n} changes"

  defp editing_goal(socket), do: find_goal(socket, socket.assigns.editing_goal_id)

  defp open_goal_editor(socket, goal) do
    socket
    |> assign(:editing_goal_id, goal.id)
    |> assign(:goal_edit_form, to_form(Goal.changeset(goal, %{}), id: "goal-edit"))
    |> assign_goal_suggestions()
  end

  defp close_goal_editor(socket) do
    socket
    |> assign(:editing_goal_id, nil)
    |> assign(:goal_edit_form, nil)
    |> assign(:goal_suggestions, [])
  end

  defp assign_goal_suggestions(socket) do
    case editing_goal(socket) do
      nil ->
        close_goal_editor(socket)

      goal ->
        taken = MapSet.new(goal.targets, & &1.skill_id)
        text = goal_text(%{"title" => goal.title, "description" => goal.description})

        assign(
          socket,
          :goal_suggestions,
          Enum.reject(Profiles.suggest_targets(text), &MapSet.member?(taken, &1.skill_id))
        )
    end
  end

  defp put_goal_target(socket, skill_id, level) do
    with %Goal{} = goal <- editing_goal(socket),
         {skill_id, ""} <- Integer.parse(skill_id),
         true <- Map.has_key?(socket.assigns.skill_names, skill_id) do
      {:ok, _goal} = Profiles.put_goal_target(goal, skill_id, level)
      {:noreply, load_profile(socket, socket.assigns.profile.id)}
    else
      _invalid -> {:noreply, socket}
    end
  end

  defp goal_text(params), do: Enum.join([params["title"] || "", params["description"] || ""], ". ")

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

  # Dates follow the learner's clock, sent by the browser (see LocalTime).
  defp today(socket), do: LocalTime.today(socket.assigns.utc_offset)

  # After a change made on this page: other open tabs reload too.
  defp load_profile(socket, id) do
    Profiles.broadcast_change(socket.assigns.profile.id)
    assign_profile(socket, id)
  end

  defp assign_profile(socket, id) do
    profile = Profiles.get_profile!(id)
    plan_goal = Profiles.plan_goal(profile)

    socket
    # Advice describes the path as it was; any change makes it stale.
    |> clear_ai(:advice)
    |> assign(:page_title, profile.name)
    |> assign(:profile, profile)
    |> assign(:plan_goal, plan_goal)
    |> assign_gaps_and_plans(profile)
    |> assign_pane()
    |> assign(:excluded_skills, Enum.flat_map(profile.excluded_skill_ids, &List.wrap(socket.assigns.tree.skills[&1])))
    |> assign(:labels, PlanGoal.goal_info(plan_goal))
    |> assign_gap_context()
    |> assign_stats()
    |> assign_goal_suggestions()
    |> assign(:basics_form, to_form(Profiles.change_profile(profile)))
    |> assign(:preferences_form, to_form(Profiles.change_profile(profile)))
  end

  defp assign_gaps_and_plans(socket, profile) do
    gaps = Planning.gap_analysis(profile, socket.assigns.tree)
    preview = Planning.preview_plans(profile, gaps, socket.assigns.tree, today(socket))
    active_path = Planning.active_path(profile)

    socket
    |> assign(:gaps, gaps)
    |> assign(:gap_groups, Planning.Gaps.grouped(gaps, socket.assigns.tree))
    |> assign(:preview, preview)
    |> assign(:active_path, active_path)
    |> assign(:progress, active_path && Planning.progress(active_path, profile, today(socket)))
    |> assign(:session, active_path && Planning.running_session(active_path))
    |> assign(:week, if(active_path, do: Planning.week_summary(active_path), else: %{sessions: 0, minutes: 0}))
    |> assign(
      :changes,
      active_path && Planning.path_changes(active_path, profile, gaps, socket.assigns.tree, today(socket))
    )
    |> assign(:step_positions, step_positions(active_path))
    |> update(:selected_strategy, &(&1 || (active_path && active_path.strategy) || preview.recommendation.strategy))
  end

  # The step shown in the right-hand pane: the one the learner picked, or
  # the step up next.
  defp assign_pane(%{assigns: %{active_path: nil}} = socket),
    do: assign(socket, :pane, %{step: nil, sessions: [], form: nil, editing_session_id: nil})

  defp assign_pane(socket) do
    %{active_path: path, progress: progress, pane_step_id: id} = socket.assigns
    step = Enum.find(path.steps, &(&1.id == id)) || progress.next_step || List.last(path.steps)

    assign(socket, :pane, %{
      step: step,
      sessions: if(step, do: Planning.step_sessions(path, step.id), else: []),
      form: socket.assigns.step_form,
      editing_session_id: socket.assigns.editing_session_id
    })
  end

  defp assign_gap_context(%{assigns: %{selected_gap_id: nil}} = socket), do: assign(socket, :gap_context, nil)

  defp assign_gap_context(socket) do
    %{gaps: gaps, tree: tree, selected_gap_id: skill_id} = socket.assigns
    assign(socket, :gap_context, Planning.Gaps.context(gaps, tree, skill_id))
  end

  # Header numbers: skills, goals, gaps and when the learner finishes.
  defp assign_stats(socket) do
    %{profile: profile, gaps: gaps, preview: preview, progress: progress} = socket.assigns
    recommended = Enum.find(preview.plans, &(&1.strategy == preview.recommendation.strategy))

    finish =
      cond do
        progress && progress.finish_date -> {:path, progress.finish_date}
        progress -> {:complete, today(socket)}
        gaps.gaps != [] -> {:estimate, recommended.finish_date}
        true -> nil
      end

    assign(socket, :stats, %{
      skills: length(profile.skills),
      goals: Profiles.open_goal_count(profile),
      gaps: length(gaps.gaps),
      finish: finish
    })
  end

  # Skill id to the positions of the active path's steps that teach it.
  defp step_positions(nil), do: %{}

  defp step_positions(path) do
    for step <- path.steps, skill_id <- step.skill_ids, reduce: %{} do
      acc -> Map.update(acc, skill_id, [step.position], &(&1 ++ [step.position]))
    end
  end

  defp noreply(socket), do: {:noreply, socket}

  # Maps a strategy name from the client to a known strategy, without creating atoms.
  defp parse_strategy(value, default),
    do: Enum.find(Planning.Builder.strategies(), default, &(Atom.to_string(&1) == value))

  # Maps form input to a known level without creating atoms from user input.
  defp parse_level(value), do: Enum.find(Level.all(), :intermediate, &(Atom.to_string(&1) == value))

  defp goals_phrase(1), do: "your goal"
  defp goals_phrase(count), do: "your #{count} goals"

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
      <.profile_header
        profile={@profile}
        form={@basics_form}
        editing={@editing_basics}
        stats={@stats}
      />

      <nav
        class="tabs tabs-box flex-nowrap overflow-x-auto sm:w-fit"
        id="profile-tabs"
        aria-label="Profile sections"
      >
        <.link
          :for={{tab, label, count} <- tabs(assigns)}
          patch={~p"/profiles/#{@profile}?tab=#{tab}"}
          id={"tab-#{tab}"}
          aria-current={@tab == tab && "page"}
          class={["tab gap-2 whitespace-nowrap", @tab == tab && "tab-active"]}
        >
          {label}
          <span :if={count} class="badge badge-sm" aria-hidden="true">{elem(count, 0)}</span>
          <span :if={count} class="sr-only">({elem(count, 0)} {elem(count, 1)})</span>
        </.link>
      </nav>

      <.getting_started profile={@profile} items={Checklist.items(@profile, @active_path)} />

      <.assistant_box section={@tab} ai={@ai[{:assistant, Assistant.sections()[@tab]}]} />

      <.today_card
        :if={@active_path && @tab != "path"}
        path={@active_path}
        progress={@progress}
        session={@session}
        week={@week}
        minutes_per_day={@profile.minutes_per_day}
        logging={@logging_step_id}
        link_to_path={~p"/profiles/#{@profile}?tab=path"}
      />

      <div :if={@tab == "profile"} class="grid gap-6 lg:grid-cols-5" id="tab-panel-profile">
        <div class="lg:col-span-3">
          <.skills_card
            profile={@profile}
            query={@skill_query}
            results={@skill_results}
            new_level={@new_level}
            exact_match?={@exact_match?}
            checked={@checked["skills"]}
          />
        </div>
        <div class="space-y-4 lg:col-span-2">
          <.next_card
            :if={@profile.goals == []}
            title="Next: set your goals"
            text="Pick up to three goals: a role, a project or a new stack."
            tab="goals"
            profile={@profile}
          />
          <.preferences_card form={@preferences_form} />
        </div>
      </div>

      <div :if={@tab == "goals"} class="grid gap-6 lg:grid-cols-5" id="tab-panel-goals">
        <div class="lg:col-span-3">
          <.goals_card
            profile={@profile}
            plan_goal={@plan_goal}
            skill_names={@skill_names}
            goal_form={@goal_form}
            checked={@checked["goals"]}
            editing_goal_id={@editing_goal_id}
            goal_edit_form={@goal_edit_form}
            goal_suggestions={@goal_suggestions}
            targets_ai={@editing_goal_id && @ai[{:targets, @editing_goal_id}]}
            custom_suggestions={@custom_suggestions}
            catalog_names={Enum.map(@catalog, & &1.name)}
          />
        </div>
        <div class="space-y-4 lg:col-span-2">
          <.plan_goal_card plan_goal={@plan_goal} skill_names={@skill_names} />
          <.next_card
            :if={@gaps.gaps != []}
            title="Next: see your gaps"
            text={"#{length(@gaps.gaps)} skills to learn for #{goals_phrase(Profiles.open_goal_count(@profile))}."}
            tab="gaps"
            profile={@profile}
          />
        </div>
      </div>

      <div :if={@tab == "gaps"} id="tab-panel-gaps" class="space-y-4">
        <.gaps_card
          result={@gaps}
          groups={@gap_groups}
          labels={@labels}
          checked={@checked["gaps"]}
          excluded={@excluded_skills}
          skill_names={Enum.map(@catalog, & &1.name)}
          has_targets?={@plan_goal.targets != [] or @profile.extra_targets != []}
          selected={@selected_gap_id}
          context={@gap_context}
          step_positions={@step_positions}
        />
        <.next_card
          :if={@gaps.gaps != [] and is_nil(@active_path)}
          title="Next: choose your path"
          text="Three ways through these gaps, in your daily sessions."
          tab="path"
          profile={@profile}
        />
      </div>

      <div :if={@tab == "path"} id="tab-panel-path" class="space-y-6">
        <p :if={@gaps.gaps == [] and is_nil(@active_path)} class="text-base-content/75">
          No gaps to plan for yet. Add a goal first.
        </p>
        <.active_path_card
          :if={@active_path}
          path={@active_path}
          progress={@progress}
          changes={@changes}
          pane={@pane}
          ai={@ai}
          utc_offset={@utc_offset}
          logging={@logging_step_id}
          session={@session}
          week={@week}
          minutes_per_day={@profile.minutes_per_day}
          labels={@labels}
        />
        <details
          :if={@active_path && @gaps.gaps != []}
          class="collapse collapse-arrow border border-base-300"
          id="switch-plans"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <summary class="collapse-title text-sm font-medium">Compare or switch plans</summary>
          <div class="collapse-content">
            <.plans_card
              preview={@preview}
              selected={@selected_strategy}
              current={@active_path.strategy}
              minutes_per_day={@profile.minutes_per_day}
              deadline={@profile.deadline}
              labels={@labels}
              skill_names={@skill_names}
              has_active?={true}
              profile={@profile}
              framed={false}
            />
          </div>
        </details>
        <.plans_card
          :if={is_nil(@active_path) and @gaps.gaps != []}
          preview={@preview}
          selected={@selected_strategy}
          minutes_per_day={@profile.minutes_per_day}
          deadline={@profile.deadline}
          labels={@labels}
          skill_names={@skill_names}
          has_active?={@active_path != nil}
          profile={@profile}
        />
      </div>
      <.confirm_modal confirm={@confirm} />
    </Layouts.app>
    """
  end

  defp tabs(assigns) do
    [
      {"profile", "Profile", nil},
      {"goals", "Goals", {Profiles.open_goal_count(assigns.profile), "open"}},
      {"gaps", "Gaps", {length(assigns.gaps.gaps), "to learn"}},
      {"path", "Path", nil}
    ]
  end
end
