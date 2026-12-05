defmodule SkillPathWeb.ProfileLive.Confirmations do
  @moduledoc """
  The confirmation dialogs of the profile page: every delete, removal,
  switch, re-plan, step completion and goal completion asks first. These
  build the dialog's text and its `run`; `SkillPathWeb.ProfileLive.Show`
  shows it and carries out the run on confirm.
  """
  import SkillPathWeb.ProfileLive.ClientInput
  import SkillPathWeb.SharedComponents, only: [duration_text: 1]

  alias SkillPath.Planning
  alias SkillPath.Planning.PathDiff
  alias SkillPath.Profiles.Goal
  alias SkillPathWeb.LocalTime
  alias SkillPathWeb.PlanComponents

  @doc """
  The confirmation dialog for an action, or nil when the action names
  nothing on this page. Each dialog says what will change and carries the
  `run` the page performs when the learner confirms.
  """
  @spec request(String.t(), map(), Phoenix.LiveView.Socket.t()) :: map() | nil
  def request("remove_skill", params, socket), do: remove_skills_request(chosen_ids(socket, "skills", params), socket)

  def request("remove_skills", _params, socket), do: remove_skills_request(checked_ids(socket, "skills"), socket)

  def request("exclude_gap", params, socket), do: exclude_gaps_request(chosen_ids(socket, "gaps", params), socket)

  def request("exclude_gaps", _params, socket), do: exclude_gaps_request(checked_ids(socket, "gaps"), socket)

  def request("delete_goal", params, socket), do: delete_goals_request(chosen_ids(socket, "goals", params), socket)

  def request("delete_goals", _params, socket), do: delete_goals_request(checked_ids(socket, "goals"), socket)

  def request("remove_goal_target", %{"id" => id}, socket) do
    with %Goal{} = goal <- find_goal(socket, socket.assigns.editing_goal_id),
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

  def request("switch_path", %{"strategy" => strategy}, socket) do
    strategy = parse_strategy(strategy, socket.assigns.preview.recommendation.strategy)

    %{
      title: "Switch to #{PlanComponents.strategy_name(strategy)}?",
      body:
        "Finished steps, time logged and notes carry over to the new path, and the steps they cover are left out. " <>
          "Your current path is archived, not deleted.",
      items: [],
      confirm_label: "Switch path",
      run: {:start_path, strategy}
    }
  end

  def request("complete_step", %{"id" => id}, socket) do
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

  def request("delete_step", %{"id" => id}, socket) do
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

  def request("delete_session", %{"id" => id}, socket) do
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

  def request("complete_goal", params, socket),
    do: complete_goals_request(open_goal_ids(socket, chosen_ids(socket, "goals", params)), socket)

  def request("complete_goals", _params, socket),
    do: complete_goals_request(open_goal_ids(socket, checked_ids(socket, "goals")), socket)

  def request("cancel_session", _params, %{assigns: %{session: %{}}}) do
    %{
      title: "Discard this session?",
      body: "The time on the timer is not logged.",
      items: [],
      confirm_label: "Discard",
      run: :cancel_session
    }
  end

  def request("replan", _params, %{assigns: %{changes: %{diff: diff}}}) do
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

  def request(_action, _params, _socket), do: nil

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

  @doc """
  The dialog for a timer that ran past the longest sitting: how long did
  the learner really study? Stopping logs the minutes they give.
  """
  @spec stale_session(SkillPath.Planning.StudySession.t(), integer()) :: map()
  def stale_session(session, utc_offset) do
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
end
