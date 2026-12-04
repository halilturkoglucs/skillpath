defmodule SkillPath.Profiles do
  @moduledoc """
  Learners, the skills they have, what matters to them, and their goals.
  """
  import Ecto.Query

  alias SkillPath.Catalog
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.PlanGoal
  alias SkillPath.Profiles.Profile
  alias SkillPath.Profiles.ProfileSkill
  alias SkillPath.Repo

  @max_goals 3

  ## Profiles

  @doc "All profiles, newest first."
  @spec list_profiles() :: [Profile.t()]
  def list_profiles, do: Repo.all(from p in Profile, order_by: [desc: p.inserted_at, desc: p.id])

  @doc "A profile with its skills (and their catalog entries) and goals."
  @spec get_profile!(pos_integer()) :: Profile.t()
  def get_profile!(id) do
    Profile
    |> Repo.get!(id)
    |> Repo.preload(skills: {from(ps in ProfileSkill, order_by: [desc: ps.level, asc: ps.id]), :skill}, goals: [])
  end

  @doc "Creates a profile."
  @spec create_profile(map()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def create_profile(attrs) do
    %Profile{}
    |> Profile.changeset(attrs)
    |> Repo.insert()
  end

  @doc "Updates a profile's basics and preferences."
  @spec update_profile(Profile.t(), map()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def update_profile(%Profile{} = profile, attrs) do
    profile
    |> Profile.changeset(attrs)
    |> Repo.update()
  end

  @doc "Deletes a profile with its skills and goals."
  @spec delete_profile(Profile.t()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def delete_profile(%Profile{} = profile), do: Repo.delete(profile)

  @doc "A changeset for profile forms."
  @spec change_profile(Profile.t(), map()) :: Ecto.Changeset.t()
  def change_profile(%Profile{} = profile, attrs \\ %{}), do: Profile.changeset(profile, attrs)

  ## Skills

  @doc """
  Adds a skill to a profile, or updates it if the profile already has it.

  The latest claim wins for level, years, source and evidence; merging
  claims from several sources happens before this, in onboarding.
  """
  @spec put_skill(Profile.t(), map()) :: {:ok, ProfileSkill.t()} | {:error, Ecto.Changeset.t()}
  def put_skill(%Profile{id: profile_id}, attrs) do
    %ProfileSkill{profile_id: profile_id}
    |> ProfileSkill.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:level, :years, :source, :evidence, :updated_at]},
      conflict_target: [:profile_id, :skill_id],
      returning: true
    )
  end

  @doc "Removes a skill from a profile."
  @spec remove_skill(Profile.t(), pos_integer()) :: :ok
  def remove_skill(%Profile{id: profile_id}, skill_id) do
    Repo.delete_all(from ps in ProfileSkill, where: ps.profile_id == ^profile_id and ps.skill_id == ^skill_id)
    :ok
  end

  ## Goals

  @doc "The most goals a profile can have."
  @spec max_goals() :: pos_integer()
  def max_goals, do: @max_goals

  @doc "Adds a goal, refusing a fourth one."
  @spec create_goal(Profile.t(), map()) :: {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  def create_goal(%Profile{id: profile_id}, attrs) do
    changeset = Goal.changeset(%Goal{profile_id: profile_id}, attrs)

    if goal_count(profile_id) >= @max_goals do
      {:error, Ecto.Changeset.add_error(changeset, :base, "a profile can have at most #{@max_goals} goals")}
    else
      Repo.insert(changeset)
    end
  end

  @doc "Adds a goal from a template, resolving its targets through the catalog."
  @spec create_goal_from_template(Profile.t(), String.t()) ::
          {:ok, Goal.t()} | {:error, Ecto.Changeset.t() | :unknown_template}
  def create_goal_from_template(%Profile{} = profile, key) do
    case GoalTemplates.fetch(key) do
      {:ok, template} ->
        create_goal(profile, %{
          kind: template.kind,
          title: template.title,
          description: template.description,
          template: template.key,
          targets: GoalTemplates.targets(template, Catalog.list_skills())
        })

      :error ->
        {:error, :unknown_template}
    end
  end

  @doc "Updates a goal."
  @spec update_goal(Goal.t(), map()) :: {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  def update_goal(%Goal{} = goal, attrs) do
    goal
    |> Goal.changeset(attrs)
    |> Repo.update()
  end

  @doc "Deletes a goal."
  @spec delete_goal(Goal.t()) :: {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  def delete_goal(%Goal{} = goal), do: Repo.delete(goal)

  @doc "Fetches a goal that belongs to the profile."
  @spec get_goal!(Profile.t(), pos_integer()) :: Goal.t()
  def get_goal!(%Profile{id: profile_id}, goal_id), do: Repo.get_by!(Goal, id: goal_id, profile_id: profile_id)

  @doc "The single merged goal the plan is built for."
  @spec plan_goal(Profile.t()) :: PlanGoal.t()
  def plan_goal(%Profile{goals: goals}) when is_list(goals), do: PlanGoal.merge(goals)

  ## Gap list edits

  @doc "Removes a skill from the gap list. It stays out even if a goal needs it."
  @spec exclude_gap_skill(Profile.t(), pos_integer()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def exclude_gap_skill(%Profile{} = profile, skill_id) do
    update_gap_overrides(
      profile,
      [skill_id | profile.excluded_skill_ids],
      Enum.reject(profile.extra_targets, &(&1.skill_id == skill_id))
    )
  end

  @doc "Adds a skill to learn on top of the goals, or puts a removed one back."
  @spec include_gap_skill(Profile.t(), pos_integer(), SkillPath.Profiles.Level.t()) ::
          {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def include_gap_skill(%Profile{} = profile, skill_id, level) do
    extra = Enum.reject(profile.extra_targets, &(&1.skill_id == skill_id)) ++ [%{skill_id: skill_id, level: level}]
    update_gap_overrides(profile, List.delete(profile.excluded_skill_ids, skill_id), extra)
  end

  @doc "Puts a removed skill back without adding it as an extra target."
  @spec restore_gap_skill(Profile.t(), pos_integer()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def restore_gap_skill(%Profile{} = profile, skill_id) do
    update_gap_overrides(profile, List.delete(profile.excluded_skill_ids, skill_id), profile.extra_targets)
  end

  defp update_gap_overrides(profile, excluded, extra) do
    extra = Enum.map(extra, &Map.take(&1, [:skill_id, :level]))

    profile
    |> Profile.gap_overrides_changeset(excluded, extra)
    |> Repo.update()
  end

  defp goal_count(profile_id), do: Repo.aggregate(from(g in Goal, where: g.profile_id == ^profile_id), :count)
end
