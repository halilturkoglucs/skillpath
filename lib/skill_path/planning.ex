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
    |> preload(:steps)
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
        {:ok, path} -> Repo.preload(path, :steps)
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  @doc """
  The active path's schedule at the profile's current daily minutes, so a
  change of daily time reschedules the path without rebuilding it.
  """
  @spec path_schedule(LearningPath.t(), Profile.t(), Date.t()) :: %{
          total_minutes: non_neg_integer(),
          remaining_minutes: non_neg_integer(),
          remaining_sessions: non_neg_integer(),
          finish_date: Date.t()
        }
  def path_schedule(%LearningPath{steps: steps}, %Profile{} = profile, today \\ Date.utc_today()) do
    remaining = steps |> Enum.filter(&(&1.status == :todo)) |> Enum.map(& &1.minutes) |> Enum.sum()
    sessions = ceil(remaining / profile.minutes_per_day)

    %{
      total_minutes: steps |> Enum.map(& &1.minutes) |> Enum.sum(),
      remaining_minutes: remaining,
      remaining_sessions: sessions,
      finish_date: Date.add(today, ceil(sessions * 7 / profile.days_per_week))
    }
  end

  defp schedule(profile, today),
    do: %{minutes_per_day: profile.minutes_per_day, days_per_week: profile.days_per_week, today: today}
end
