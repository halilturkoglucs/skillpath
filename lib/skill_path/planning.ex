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

  @doc "Starts a plan as the active path, archiving any previous one."
  @spec start_path(Profile.t(), Plan.t(), String.t() | nil, Date.t()) ::
          {:ok, LearningPath.t()} | {:error, Ecto.Changeset.t()}
  def start_path(%Profile{} = profile, %Plan{} = plan, reason \\ nil, today \\ Date.utc_today()) do
    attrs = %{
      strategy: plan.strategy,
      reason: reason,
      minutes_per_day: profile.minutes_per_day,
      days_per_week: profile.days_per_week,
      started_on: today,
      steps:
        plan.steps
        |> Enum.with_index(1)
        |> Enum.map(fn {step, position} -> step |> Map.from_struct() |> Map.put(:position, position) end)
    }

    archive_active = from(p in LearningPath, where: p.profile_id == ^profile.id and p.status == :active)

    Repo.transaction(fn ->
      Repo.update_all(archive_active, set: [status: :archived])

      case Repo.insert(LearningPath.changeset(%LearningPath{profile_id: profile.id}, attrs)) do
        {:ok, path} -> Repo.preload(path, [:steps, :revisions])
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  ## Progress

  @doc "Where the learner stands on the path today, at their current daily time."
  @spec progress(LearningPath.t(), Profile.t(), Date.t()) :: Progress.t()
  def progress(%LearningPath{} = path, %Profile{} = profile, today \\ Date.utc_today()) do
    Progress.summarize(path.steps, path.started_on, schedule(profile, today), today)
  end

  @doc """
  Marks a step done, with the minutes it took if given, and raises the
  profile's level in the step's skills to the step's level.
  """
  @spec complete_step(Profile.t(), LearningPath.t(), pos_integer(), pos_integer() | nil, Date.t()) ::
          {:ok, PathStep.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def complete_step(profile, path, step_id, actual_minutes, today \\ Date.utc_today()) do
    finish_step(profile, path, step_id, %{status: :done, actual_minutes: actual_minutes, completed_on: today})
  end

  @doc "Marks a step as already known: no time logged, the level still counts."
  @spec know_step(Profile.t(), LearningPath.t(), pos_integer(), Date.t()) ::
          {:ok, PathStep.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def know_step(profile, path, step_id, today \\ Date.utc_today()) do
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
