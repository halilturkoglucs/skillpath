defmodule SkillPath.Planning do
  @moduledoc """
  Turns a profile and its goals into gaps, and later into a learning path.
  """
  import Ecto.Query

  alias SkillPath.Catalog
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.Builder
  alias SkillPath.Planning.Builder.Plan
  alias SkillPath.Planning.Feasibility
  alias SkillPath.Planning.Gaps
  alias SkillPath.Planning.LearningPath
  alias SkillPath.Planning.PathDiff
  alias SkillPath.Planning.PathRevision
  alias SkillPath.Planning.PathStep
  alias SkillPath.Planning.Progress
  alias SkillPath.Planning.Recommender
  alias SkillPath.Planning.StudySession
  alias SkillPath.Profiles
  alias SkillPath.Profiles.HomeStacks
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.Profile
  alias SkillPath.Repo

  @doc """
  Gap analysis for a profile loaded with `Profiles.get_profile!/1`.

  Targets are the merged goal's targets plus the skills the learner added;
  when both name a skill, the higher level wins.
  """
  @spec gap_analysis(Profile.t(), Tree.t()) :: Gaps.Result.t()
  def gap_analysis(%Profile{} = profile, %Tree{} = tree \\ Catalog.tree()) do
    profile_levels = Map.new(profile.skills, &{&1.skill_id, &1.level})

    Gaps.compute(tree, profile_levels, targets(profile),
      home_skill_ids: home_skill_ids(profile, tree),
      excluded: profile.excluded_skill_ids
    )
  end

  defp targets(profile) do
    goal_targets = Profiles.plan_goal(profile).targets
    extra = Enum.map(profile.extra_targets, &%{skill_id: &1.skill_id, level: &1.level, serves: []})

    (goal_targets ++ extra)
    |> Enum.group_by(& &1.skill_id)
    |> Enum.map(fn {_id, [first | _] = entries} ->
      %{first | level: entries |> Enum.map(& &1.level) |> Enum.max_by(&Level.value/1)}
    end)
    |> Enum.sort_by(&{-length(&1.serves), &1.skill_id})
  end

  defp home_skill_ids(profile, tree) do
    skills = Map.values(tree.skills)

    for name <- HomeStacks.implied_skill_names(profile.home_stacks),
        %{id: id} <- [Catalog.match_name(skills, name)],
        do: id
  end

  ## Learning paths

  @doc """
  The three candidate plans for the profile's gaps, each with its schedule,
  and which one is recommended.
  """
  @spec preview_plans(Profile.t(), Gaps.Result.t(), Tree.t(), Date.t()) :: %{
          plans: [Plan.t()],
          recommendation: Recommender.recommendation(),
          feasibility: %{Builder.strategy() => Feasibility.t()}
        }
  def preview_plans(%Profile{} = profile, %Gaps.Result{gaps: gaps}, %Tree{} = tree, today \\ Date.utc_today()) do
    schedule = schedule(profile, today)
    plans = Builder.build_all(gaps, tree, schedule, profile.preferences.weak_spots)

    %{
      plans: plans,
      feasibility: Map.new(plans, &{&1.strategy, Feasibility.assess(&1, schedule, profile.deadline, today)}),
      recommendation:
        Recommender.recommend(plans, profile.preferences,
          deadline: profile.deadline,
          minutes_per_day: profile.minutes_per_day
        )
    }
  end

  @doc "The profile's active path with its steps, or nil."
  @spec active_path(Profile.t()) :: LearningPath.t() | nil
  def active_path(%Profile{id: profile_id}) do
    LearningPath
    |> where(profile_id: ^profile_id, status: :active)
    |> order_by(desc: :id)
    |> limit(1)
    |> preload([:steps, :revisions])
    |> Repo.one()
  end

  @doc """
  Starts a plan as the active path, archiving any previous one.

  Switching keeps what was done: the old path's finished steps come first,
  unchanged, and the plan's steps they cover are left out; a step both
  paths share keeps its logged time, notes and study plan, and the
  sessions of carried steps move along. With finished work the path keeps
  its original start date, so progress still compares against the right
  schedule. Steps the learner deleted stay deleted.
  """
  @spec start_path(Profile.t(), Plan.t(), String.t() | nil, Date.t()) ::
          {:ok, LearningPath.t()} | {:error, Ecto.Changeset.t()}
  def start_path(%Profile{} = profile, %Plan{} = plan, reason \\ nil, today \\ Date.utc_today()) do
    previous = active_path(profile)
    {carried, steps} = carry_over(previous, plan.steps)

    attrs = %{
      strategy: plan.strategy,
      reason: reason,
      minutes_per_day: profile.minutes_per_day,
      days_per_week: profile.days_per_week,
      started_on: if(Enum.any?(carried, &finished?/1), do: previous.started_on, else: today),
      steps: steps |> Enum.with_index(1) |> Enum.map(fn {step, position} -> Map.put(step, :position, position) end)
    }

    archive_active = from(p in LearningPath, where: p.profile_id == ^profile.id and p.status == :active)

    Repo.transaction(fn ->
      Repo.update_all(archive_active, set: [status: :archived])

      dismissed = if previous, do: previous.dismissed_steps, else: []

      case Repo.insert(LearningPath.changeset(%LearningPath{profile_id: profile.id, dismissed_steps: dismissed}, attrs)) do
        {:ok, path} ->
          move_sessions(carried, path)
          Repo.preload(path, [:steps, :revisions])

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  @carried_fields [:status, :completed_on, :actual_minutes, :logged_minutes, :notes, :study_plan]

  # Finished steps of the old path first, then the plan's steps not already
  # finished; a plan step matching an old step with time logged keeps it.
  # Returns the old steps whose work moves, and the new steps as attribute maps.
  defp carry_over(nil, plan_steps), do: {[], Enum.map(plan_steps, &Map.from_struct/1)}

  defp carry_over(%LearningPath{steps: old_steps, dismissed_steps: dismissed}, plan_steps) do
    finished = old_steps |> Enum.filter(&finished?/1) |> Enum.sort_by(& &1.position)
    finished_keys = MapSet.new(finished, &PathStep.key/1)
    started = Map.new(Enum.filter(old_steps, &(&1.status == :todo and &1.logged_minutes > 0)), &{PathStep.key(&1), &1})
    dismissed = MapSet.new(dismissed)

    fresh =
      plan_steps
      |> Enum.reject(&(MapSet.member?(finished_keys, PathStep.key(&1)) or MapSet.member?(dismissed, PathStep.key(&1))))
      |> Enum.map(fn step -> {Map.get(started, PathStep.key(step)), Map.from_struct(step)} end)

    carried = finished ++ for {%PathStep{} = old, _attrs} <- fresh, do: old
    finished_attrs = Enum.map(finished, &(&1 |> step_attrs() |> Map.merge(Map.take(&1, @carried_fields))))

    fresh_attrs =
      Enum.map(fresh, fn {old, attrs} -> if old, do: Map.merge(attrs, Map.take(old, @carried_fields)), else: attrs end)

    {carried, finished_attrs ++ fresh_attrs}
  end

  defp finished?(%PathStep{status: status}), do: status in [:done, :skipped]

  defp step_attrs(step),
    do: Map.take(step, [:title, :kind, :skill_ids, :from_level, :to_level, :minutes, :serves, :notes])

  defp move_sessions([], _path), do: :ok

  defp move_sessions(carried, path) do
    new_ids = Map.new(path.steps, &{PathStep.key(&1), &1.id})

    for old <- carried, new_id = new_ids[PathStep.key(old)] do
      Repo.update_all(from(s in StudySession, where: s.path_step_id == ^old.id),
        set: [path_step_id: new_id, learning_path_id: path.id]
      )
    end

    :ok
  end

  ## Progress

  @doc "Where the learner stands on the path today, at their current daily time."
  @spec progress(LearningPath.t(), Profile.t(), Date.t()) :: Progress.t()
  def progress(%LearningPath{} = path, %Profile{} = profile, today \\ Date.utc_today()) do
    Progress.summarize(path.steps, Map.from_struct(path), schedule(profile, today), today)
  end

  @doc """
  Marks a step done, with the minutes it took if given, and raises the
  profile's level in the step's skills to the step's level.
  """
  @spec complete_step(Profile.t(), LearningPath.t(), pos_integer(), pos_integer() | nil, Date.t()) ::
          {:ok, PathStep.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def complete_step(profile, path, step_id, actual_minutes, today \\ Date.utc_today()) do
    stop_session_on(path, step_id)
    finish_step(profile, path, step_id, %{status: :done, actual_minutes: actual_minutes, completed_on: today})
  end

  @doc "Marks a step as already known: no time logged, the level still counts."
  @spec know_step(Profile.t(), LearningPath.t(), pos_integer(), Date.t()) ::
          {:ok, PathStep.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def know_step(profile, path, step_id, today \\ Date.utc_today()) do
    stop_session_on(path, step_id)
    finish_step(profile, path, step_id, %{status: :skipped, actual_minutes: nil, completed_on: today})
  end

  @doc "Puts a finished step back on the to-do list. Levels already credited stay."
  @spec reopen_step(LearningPath.t(), pos_integer()) :: {:ok, PathStep.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def reopen_step(path, step_id) do
    with {:ok, step} <- fetch_step(path, step_id) do
      step |> PathStep.changeset(%{status: :todo, actual_minutes: nil, completed_on: nil}) |> Repo.update()
    end
  end

  @doc "Changes the date the learner started the path."
  @spec set_start_date(LearningPath.t(), Date.t() | String.t(), Date.t()) ::
          {:ok, LearningPath.t()} | {:error, Ecto.Changeset.t()}
  def set_start_date(%LearningPath{} = path, date, today \\ Date.utc_today()) do
    path |> LearningPath.start_date_changeset(date, today) |> Repo.update()
  end

  defp finish_step(profile, path, step_id, attrs) do
    with {:ok, step} <- fetch_step(path, step_id) do
      Repo.transaction(fn -> update_and_credit(profile, step, attrs) end)
    end
  end

  defp update_and_credit(profile, step, attrs) do
    with {:ok, step} <- step |> PathStep.changeset(attrs) |> Repo.update(),
         :ok <- credit_levels(profile, step) do
      step
    else
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  # Finishing a step while its timer runs logs the time first.
  defp stop_session_on(path, step_id) do
    case running_session(path) do
      %StudySession{path_step_id: ^step_id} -> stop_session(path)
      _other -> :ok
    end
  end

  defp fetch_step(%LearningPath{steps: steps}, step_id) do
    case Enum.find(steps, &(&1.id == step_id)) do
      nil -> {:error, :not_found}
      step -> {:ok, step}
    end
  end

  # A finished step means the learner now has its skills at its level, unless
  # the profile already says more.
  defp credit_levels(profile, step) do
    current = Map.new(profile.skills, &{&1.skill_id, Level.value(&1.level)})

    step.skill_ids
    |> Enum.filter(&(Map.get(current, &1, 0) < step.to_level))
    |> Enum.reduce_while(:ok, fn skill_id, :ok ->
      attrs = %{
        skill_id: skill_id,
        level: Level.from_value(step.to_level),
        source: :path,
        evidence: "Path: #{step.title}"
      }

      case Profiles.put_skill(profile, attrs) do
        {:ok, _} -> {:cont, :ok}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  ## Study sessions

  # One sitting longer than this is almost surely a timer left running.
  @max_session_minutes 240

  @doc "The longest a single session can log."
  @spec max_session_minutes() :: pos_integer()
  def max_session_minutes, do: @max_session_minutes

  @doc "The session running on the path, if any."
  @spec running_session(LearningPath.t()) :: StudySession.t() | nil
  def running_session(%LearningPath{id: path_id}) do
    Repo.one(from s in StudySession, where: s.learning_path_id == ^path_id and is_nil(s.ended_at), limit: 1)
  end

  @doc "Starts a timed session on a step. One at a time, and not while the path is paused."
  @spec start_session(LearningPath.t(), pos_integer(), DateTime.t(), pos_integer() | nil) ::
          {:ok, StudySession.t()} | {:error, :paused | :already_running | :not_found | :finished}
  def start_session(path, step_id, now \\ DateTime.utc_now(), target_minutes \\ nil) do
    with :ok <- not_paused(path),
         {:ok, step} <- fetch_step(path, step_id),
         :ok <- todo(step),
         nil <- running_session(path) do
      Repo.insert(%StudySession{
        learning_path_id: path.id,
        path_step_id: step.id,
        started_at: DateTime.truncate(now, :second),
        target_minutes: target_minutes || path.minutes_per_day
      })
    else
      %StudySession{} -> {:error, :already_running}
      error -> error
    end
  end

  @doc """
  Whether a session has run past the longest one sitting can log
  (#{@max_session_minutes} minutes): most likely a timer left running, so
  the learner is asked how long they really studied.
  """
  @spec overran?(StudySession.t(), DateTime.t()) :: boolean()
  def overran?(%StudySession{started_at: started_at}, now \\ DateTime.utc_now()),
    do: DateTime.diff(now, started_at, :minute) > @max_session_minutes

  @doc """
  Stops the running session and adds its minutes to the step's logged time.

  Without `minutes`, the time since the start counts (at least 1, at most
  #{@max_session_minutes}); with them, the learner's own figure counts, from
  1 to #{@max_session_minutes}. The stop is a conditional update, so two
  tabs stopping the same session log its time once; the second gets
  `{:error, :not_running}`.
  """
  @spec stop_session(LearningPath.t(), DateTime.t(), pos_integer() | nil) ::
          {:ok, StudySession.t()} | {:error, :not_running | :invalid_minutes}
  def stop_session(path, now \\ DateTime.utc_now(), minutes \\ nil) do
    now = DateTime.truncate(now, :second)

    with %StudySession{} = session <- running_session(path) || {:error, :not_running},
         {:ok, minutes} <- session_minutes(session, now, minutes) do
      Repo.transaction(fn -> close_session(session, now, minutes) end)
    end
  end

  # Only a session still open is closed, so a second stop changes nothing.
  defp close_session(session, now, minutes) do
    query = from s in StudySession, where: s.id == ^session.id and is_nil(s.ended_at), select: s

    case Repo.update_all(query, set: [ended_at: now, minutes: minutes, updated_at: now]) do
      {1, [stopped]} ->
        add_logged(session.path_step_id, minutes)
        stopped

      {0, _none} ->
        Repo.rollback(:not_running)
    end
  end

  defp session_minutes(session, now, nil) do
    minutes = now |> DateTime.diff(session.started_at, :second) |> Kernel./(60) |> ceil()
    {:ok, minutes |> max(1) |> min(@max_session_minutes)}
  end

  defp session_minutes(_session, _now, minutes) when is_integer(minutes) and minutes in 1..@max_session_minutes,
    do: {:ok, minutes}

  defp session_minutes(_session, _now, _minutes), do: {:error, :invalid_minutes}

  @doc "Throws away the running session without logging time."
  @spec cancel_session(LearningPath.t()) :: :ok
  def cancel_session(%LearningPath{id: path_id}) do
    Repo.delete_all(from s in StudySession, where: s.learning_path_id == ^path_id and is_nil(s.ended_at))
    :ok
  end

  @doc "Logs time on a step after the fact, for a session without the timer."
  @spec log_minutes(LearningPath.t(), pos_integer(), integer(), String.t() | nil, DateTime.t()) ::
          {:ok, StudySession.t()} | {:error, :invalid_minutes | :not_found | :finished | Ecto.Changeset.t()}
  def log_minutes(path, step_id, minutes, note \\ nil, now \\ DateTime.utc_now())

  def log_minutes(path, step_id, minutes, note, now) when is_integer(minutes) and minutes in 1..@max_session_minutes do
    with {:ok, step} <- fetch_step(path, step_id),
         :ok <- todo(step) do
      now = DateTime.truncate(now, :second)

      session = %StudySession{
        learning_path_id: path.id,
        path_step_id: step.id,
        started_at: DateTime.shift(now, minute: -minutes),
        ended_at: now,
        minutes: minutes
      }

      Repo.transaction(fn ->
        add_logged(step.id, minutes)
        session |> StudySession.note_changeset(%{note: note}) |> insert_or_rollback()
      end)
    end
  end

  def log_minutes(_path, _step_id, _minutes, _note, _now), do: {:error, :invalid_minutes}

  @doc "A step's finished sessions, newest first."
  @spec step_sessions(LearningPath.t(), pos_integer()) :: [StudySession.t()]
  def step_sessions(%LearningPath{id: path_id}, step_id) do
    Repo.all(
      from s in StudySession,
        where: s.learning_path_id == ^path_id and s.path_step_id == ^step_id and not is_nil(s.ended_at),
        order_by: [desc: s.started_at, desc: s.id]
    )
  end

  @doc "Sets the note on one of the path's sessions, running or finished."
  @spec update_session_note(LearningPath.t(), pos_integer(), String.t()) ::
          {:ok, StudySession.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def update_session_note(%LearningPath{} = path, session_id, note) do
    with {:ok, session} <- fetch_session(path, session_id) do
      session |> StudySession.note_changeset(%{note: note}) |> Repo.update()
    end
  end

  @doc "Deletes a logged session and takes its minutes off the step."
  @spec delete_session(LearningPath.t(), pos_integer()) :: {:ok, StudySession.t()} | {:error, :not_found}
  def delete_session(%LearningPath{} = path, session_id) do
    with {:ok, session} <- fetch_session(path, session_id) do
      Repo.transaction(fn ->
        minutes = session.minutes || 0

        Repo.update_all(
          from(s in PathStep,
            where: s.id == ^session.path_step_id,
            update: [set: [logged_minutes: fragment("MAX(? - ?, 0)", s.logged_minutes, ^minutes)]]
          ),
          []
        )

        Repo.delete!(session)
      end)
    end
  end

  defp insert_or_rollback(changeset) do
    case Repo.insert(changeset) do
      {:ok, record} -> record
      {:error, changeset} -> Repo.rollback(changeset)
    end
  end

  # One row at a time, lowest first, so the unique position index never
  # sees two steps on the same number.
  defp close_gap_after(steps, position) do
    for later <- steps, later.position > position do
      Repo.update_all(from(s in PathStep, where: s.id == ^later.id), set: [position: later.position - 1])
    end
  end

  defp fetch_session(%LearningPath{id: path_id}, session_id) do
    case Repo.get_by(StudySession, id: session_id, learning_path_id: path_id) do
      nil -> {:error, :not_found}
      session -> {:ok, session}
    end
  end

  ## Editing steps

  @doc "Changes a step's title or estimate."
  @spec update_step(LearningPath.t(), pos_integer(), map()) ::
          {:ok, PathStep.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def update_step(path, step_id, attrs) do
    with {:ok, step} <- fetch_step(path, step_id) do
      step |> PathStep.edit_changeset(attrs) |> Repo.update()
    end
  end

  @doc """
  Saves a study plan on a step: `summary`, `tasks` (title and minutes),
  `check` and `tip`, plus who wrote it (`source`, `provider`).
  """
  @spec save_study_plan(LearningPath.t(), pos_integer(), map(), :ai | :rules, String.t() | nil) ::
          {:ok, PathStep.t()} | {:error, :not_found}
  def save_study_plan(path, step_id, plan, source, provider) do
    with {:ok, step} <- fetch_step(path, step_id) do
      stored = %{
        "summary" => plan.summary,
        "tasks" => Enum.map(plan.tasks, &%{"title" => &1.title, "minutes" => &1.minutes}),
        "check" => plan.check,
        "tip" => plan.tip,
        "source" => Atom.to_string(source),
        "provider" => provider
      }

      step |> Ecto.Changeset.change(study_plan: stored) |> Repo.update()
    end
  end

  @doc "A changeset for the step edit form."
  @spec change_step(PathStep.t(), map()) :: Ecto.Changeset.t()
  def change_step(%PathStep{} = step, attrs \\ %{}), do: PathStep.edit_changeset(step, attrs)

  @doc """
  Deletes a step and its sessions, closes the gap in the numbering, and
  remembers the step so a re-plan does not add it back.
  """
  @spec delete_step(LearningPath.t(), pos_integer()) :: {:ok, LearningPath.t()} | {:error, :not_found}
  def delete_step(%LearningPath{} = path, step_id) do
    with {:ok, step} <- fetch_step(path, step_id) do
      Repo.transaction(fn ->
        Repo.delete!(step)
        close_gap_after(path.steps, step.position)

        path
        |> Ecto.Changeset.change(dismissed_steps: Enum.uniq([PathStep.key(step) | path.dismissed_steps]))
        |> Repo.update!()
        |> Repo.preload([:steps, :revisions], force: true)
      end)
    end
  end

  @doc "Minutes and sessions logged in the 7 days up to now."
  @spec week_summary(LearningPath.t(), DateTime.t()) :: %{sessions: non_neg_integer(), minutes: non_neg_integer()}
  def week_summary(%LearningPath{id: path_id}, now \\ DateTime.utc_now()) do
    since = DateTime.shift(now, week: -1)

    {sessions, minutes} =
      Repo.one(
        from s in StudySession,
          where: s.learning_path_id == ^path_id and not is_nil(s.ended_at) and s.ended_at >= ^since,
          select: {count(s.id), coalesce(sum(s.minutes), 0)}
      )

    %{sessions: sessions, minutes: minutes}
  end

  @doc "Pauses the path: the schedule stops counting until it is resumed."
  @spec pause_path(LearningPath.t(), Date.t()) :: {:ok, LearningPath.t()} | {:error, :already_paused}
  def pause_path(path, today \\ Date.utc_today())
  def pause_path(%LearningPath{paused_on: %Date{}}, _today), do: {:error, :already_paused}

  def pause_path(%LearningPath{} = path, today) do
    cancel_session(path)
    path |> Ecto.Changeset.change(paused_on: today) |> Repo.update()
  end

  @doc "Resumes a paused path; the paused days are left out of the schedule."
  @spec resume_path(LearningPath.t(), Date.t()) :: {:ok, LearningPath.t()} | {:error, :not_paused}
  def resume_path(path, today \\ Date.utc_today())
  def resume_path(%LearningPath{paused_on: nil}, _today), do: {:error, :not_paused}

  def resume_path(%LearningPath{paused_on: paused_on, paused_days: days} = path, today) do
    path
    |> Ecto.Changeset.change(paused_on: nil, paused_days: days + max(Date.diff(today, paused_on), 0))
    |> Repo.update()
  end

  defp not_paused(%LearningPath{paused_on: nil}), do: :ok
  defp not_paused(%LearningPath{}), do: {:error, :paused}

  defp todo(%PathStep{status: :todo}), do: :ok
  defp todo(%PathStep{}), do: {:error, :finished}

  defp add_logged(step_id, minutes) do
    Repo.update_all(from(s in PathStep, where: s.id == ^step_id), inc: [logged_minutes: minutes])
  end

  ## Re-planning

  @doc """
  What re-planning would change: the path's steps left to do against a fresh
  plan of the same strategy, built from today's gaps.
  """
  @spec path_changes(LearningPath.t(), Profile.t(), Gaps.Result.t(), Tree.t(), Date.t()) :: %{
          diff: PathDiff.t(),
          plan: Plan.t()
        }
  def path_changes(
        %LearningPath{} = path,
        %Profile{} = profile,
        %Gaps.Result{gaps: gaps},
        %Tree{} = tree,
        today \\ Date.utc_today()
      ) do
    plan = Builder.build(path.strategy, gaps, tree, schedule(profile, today), profile.preferences.weak_spots)
    dismissed = MapSet.new(path.dismissed_steps)
    plan = %{plan | steps: Enum.reject(plan.steps, &MapSet.member?(dismissed, PathStep.key(&1)))}
    %{diff: PathDiff.compare(path.steps, plan.steps), plan: plan}
  end

  @doc """
  Replaces the steps left to do with the fresh plan's steps, keeping every
  finished step, and records what changed.
  """
  @spec replan(LearningPath.t(), Profile.t(), Plan.t(), PathDiff.t()) ::
          {:ok, LearningPath.t()} | {:error, Ecto.Changeset.t()}
  def replan(%LearningPath{} = path, %Profile{} = profile, %Plan{} = plan, %PathDiff{} = diff) do
    finished = Enum.reject(path.steps, &(&1.status == :todo))
    first_position = finished |> Enum.map(& &1.position) |> Enum.max(fn -> 0 end)

    Repo.transaction(fn ->
      Repo.delete_all(from s in PathStep, where: s.learning_path_id == ^path.id and s.status == :todo)

      plan.steps
      |> Enum.with_index(first_position + 1)
      |> Enum.each(fn {step, position} ->
        attrs = step |> Map.from_struct() |> Map.put(:position, position)
        {:ok, _} = Repo.insert(PathStep.changeset(%PathStep{learning_path_id: path.id}, attrs))
      end)

      Repo.insert!(%PathRevision{
        learning_path_id: path.id,
        summary: revision_summary(diff),
        added: Enum.map(diff.added, & &1.title),
        removed: Enum.map(diff.removed, & &1.title)
      })

      path
      |> Ecto.Changeset.change(minutes_per_day: profile.minutes_per_day, days_per_week: profile.days_per_week)
      |> Repo.update!()
      |> Repo.preload([:steps, :revisions], force: true)
    end)
  end

  defp revision_summary(%PathDiff{added: added, removed: removed}) do
    "#{length(added)} #{noun(added, "step")} added, #{length(removed)} no longer needed"
  end

  defp noun([_one], word), do: word
  defp noun(_items, word), do: word <> "s"

  defp schedule(profile, today),
    do: %{minutes_per_day: profile.minutes_per_day, days_per_week: profile.days_per_week, today: today}
end
