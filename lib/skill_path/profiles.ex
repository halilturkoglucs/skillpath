defmodule SkillPath.Profiles do
  @moduledoc """
  Learners, the skills they have, what matters to them, and their goals.
  """
  import Ecto.Query

  alias SkillPath.Catalog
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.Level
  ## Profiles
  alias SkillPath.Profiles.PlanGoal
  alias SkillPath.Profiles.Profile
  alias SkillPath.Profiles.ProfileSkill
  alias SkillPath.Profiles.TargetSuggester
  alias SkillPath.Repo

  @max_goals 3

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
  ## Skills
  @spec update_profile(Profile.t(), map()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def update_profile(%Profile{} = profile, attrs) do
    profile
    |> Profile.changeset(attrs)
    |> Repo.update()
  end

  @doc "Deletes a profile with its skills and goals."
  @spec delete_profile(Profile.t()) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def delete_profile(%Profile{} = profile), do: Repo.delete(profile)

  @doc "Deletes several profiles with their skills, goals and paths."
  @spec delete_profiles([pos_integer()]) :: non_neg_integer()
  def delete_profiles(ids) when is_list(ids) do
    {count, _} = Repo.delete_all(from p in Profile, where: p.id in ^ids)
    count
  end

  @doc """
  Subscribes the caller to changes of one profile, so a page open in
  another tab can reload when this one changes something.
  """
  @spec subscribe(pos_integer()) :: :ok | {:error, term()}
  def subscribe(profile_id), do: Phoenix.PubSub.subscribe(SkillPath.PubSub, topic(profile_id))

  @doc "Tells every other subscriber that the profile, its goals or its path changed."
  @spec broadcast_change(pos_integer()) :: :ok | {:error, term()}
  def broadcast_change(profile_id),
    do: Phoenix.PubSub.broadcast_from(SkillPath.PubSub, self(), topic(profile_id), {:profile_changed, profile_id})

  defp topic(profile_id), do: "profile:#{profile_id}"

  @doc "A changeset for profile forms."
  @spec change_profile(Profile.t(), map()) :: Ecto.Changeset.t()
  def change_profile(%Profile{} = profile, attrs \\ %{}), do: Profile.changeset(profile, attrs)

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
  def remove_skill(%Profile{} = profile, skill_id), do: remove_skills(profile, [skill_id])

  @doc "Removes several skills from a profile at once."
  @spec remove_skills(Profile.t(), [pos_integer()]) :: :ok
  def remove_skills(%Profile{id: profile_id}, skill_ids) when is_list(skill_ids) do
    Repo.delete_all(from ps in ProfileSkill, where: ps.profile_id == ^profile_id and ps.skill_id in ^skill_ids)
    :ok
  end

  @doc "The most goals a profile can have."
  @spec max_goals() :: pos_integer()
  def max_goals, do: @max_goals

  @doc """
  Saves what the learner kept from the onboarding draft, all or nothing:
  basics and preferences, skills (source `:onboarding`), skills missing from
  the catalog as custom skills, and at most one goal (a template key, or a
  title with targets).
  """
  @spec apply_onboarding(Profile.t(), map()) :: {:ok, Profile.t()} | {:error, term()}
  def apply_onboarding(%Profile{} = profile, choices) do
    Repo.transaction(fn ->
      with {:ok, profile} <- update_profile(profile, choices.basics),
           :ok <- put_skills(profile, choices.skills, :onboarding),
           :ok <- put_custom_skills(profile, choices.custom, :onboarding),
           :ok <- put_onboarding_goal(profile, choices.goal) do
        get_profile!(profile.id)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Saves skills the learner kept from sources added after setup (files,
  pasted text, GitHub), all or nothing, with source `:import`. Names missing
  from the catalog become custom skills.
  """
  @spec apply_import(Profile.t(), %{skills: [map()], custom: [String.t()]}) :: {:ok, Profile.t()} | {:error, term()}
  def apply_import(%Profile{} = profile, choices) do
    Repo.transaction(fn ->
      with :ok <- put_skills(profile, choices.skills, :import),
           :ok <- put_custom_skills(profile, choices.custom, :import) do
        get_profile!(profile.id)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # SQLite does not name a broken foreign key, so Ecto cannot turn it into a
  # changeset error: unknown skill ids are caught here, in one query.
  defp put_skills(profile, skills, source) do
    ids = skills |> Enum.map(& &1.skill_id) |> Enum.uniq()
    known = Repo.aggregate(from(s in Catalog.Skill, where: s.id in ^ids), :count)
    if known == length(ids), do: insert_skills(profile, skills, source), else: {:error, :unknown_skill}
  end

  defp insert_skills(profile, skills, source) do
    Enum.reduce_while(skills, :ok, fn skill, :ok ->
      case put_skill(profile, Map.put(skill, :source, source)) do
        {:ok, _} -> {:cont, :ok}
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp put_custom_skills(profile, names, source) do
    catalog = Catalog.list_skills()

    Enum.reduce_while(names, :ok, fn name, :ok ->
      with nil <- Catalog.match_name(catalog, name),
           {:ok, skill} <- Catalog.create_custom_skill(%{name: name}),
           {:ok, _} <- put_skill(profile, %{skill_id: skill.id, level: :intermediate, source: source}) do
        {:cont, :ok}
      else
        %{id: id} -> put_known(profile, id, source)
        {:error, changeset} -> {:halt, {:error, changeset}}
      end
    end)
  end

  defp put_known(profile, skill_id, source) do
    case put_skill(profile, %{skill_id: skill_id, level: :intermediate, source: source}) do
      {:ok, _} -> {:cont, :ok}
      {:error, changeset} -> {:halt, {:error, changeset}}
    end
  end

  defp put_onboarding_goal(_profile, nil), do: :ok

  defp put_onboarding_goal(profile, %{template: key} = goal) when is_binary(key) do
    with {:ok, _goal} <- create_goal_from_template(profile, key, Map.get(goal, :targets, [])), do: :ok
  end

  defp put_onboarding_goal(profile, goal) do
    attrs = %{
      kind: :role,
      title: goal.title,
      description: goal.description,
      targets: Enum.map(goal.targets, &%{skill_id: &1.skill_id, level: &1.level})
    }

    with {:ok, _goal} <- create_goal(profile, attrs), do: :ok
  end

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

  @doc """
  Adds a goal from a template, resolving its targets through the catalog.
  `extra` targets (skills the learner asked for on top) are added; for a
  skill in both, the template's level stays.
  """
  @spec create_goal_from_template(Profile.t(), String.t(), [%{skill_id: pos_integer(), level: atom()}]) ::
          {:ok, Goal.t()} | {:error, Ecto.Changeset.t() | :unknown_template}
  def create_goal_from_template(%Profile{} = profile, key, extra \\ []) do
    case GoalTemplates.fetch(key) do
      {:ok, template} ->
        targets = GoalTemplates.targets(template, Catalog.list_skills())
        extra = Enum.map(extra, &%{skill_id: &1.skill_id, level: &1.level})

        create_goal(profile, %{
          kind: template.kind,
          title: template.title,
          description: template.description,
          template: template.key,
          targets: Enum.uniq_by(targets ++ extra, & &1.skill_id)
        })

      :error ->
        {:error, :unknown_template}
    end
  end

  @doc "Updates a goal."
  @spec update_goal(Goal.t(), map()) :: {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  ## Gap list edits
  def update_goal(%Goal{} = goal, attrs) do
    goal
    |> Goal.changeset(attrs)
    |> Repo.update()
  end

  @doc "Deletes a goal."
  @spec delete_goal(Goal.t()) :: {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  def delete_goal(%Goal{} = goal), do: Repo.delete(goal)

  @doc "Deletes several of a profile's goals; ids of other profiles' goals are ignored."
  @spec delete_goals(Profile.t(), [pos_integer()]) :: non_neg_integer()
  def delete_goals(%Profile{id: profile_id}, goal_ids) when is_list(goal_ids) do
    {count, _} = Repo.delete_all(from g in Goal, where: g.profile_id == ^profile_id and g.id in ^goal_ids)
    count
  end

  @doc """
  Marks goals complete. They keep their label but stop adding targets, so
  their gaps leave the plan; a re-plan then offers to drop their steps.
  """
  @spec complete_goals(Profile.t(), [pos_integer()], Date.t()) :: non_neg_integer()
  def complete_goals(%Profile{id: profile_id}, goal_ids, today \\ Date.utc_today()) when is_list(goal_ids) do
    {count, _} =
      Repo.update_all(
        from(g in Goal, where: g.profile_id == ^profile_id and g.id in ^goal_ids and is_nil(g.completed_on)),
        set: [completed_on: today]
      )

    count
  end

  @doc "Reopens a completed goal, unless that would make more than the maximum open goals."
  @spec reopen_goal(Profile.t(), pos_integer()) :: :ok | {:error, :too_many_goals | :not_found}
  def reopen_goal(%Profile{id: profile_id}, goal_id) do
    cond do
      goal_count(profile_id) >= @max_goals ->
        {:error, :too_many_goals}

      reopen(profile_id, goal_id) == {0, nil} ->
        {:error, :not_found}

      true ->
        :ok
    end
  end

  defp reopen(profile_id, goal_id) do
    query = from(g in Goal, where: g.profile_id == ^profile_id and g.id == ^goal_id)
    Repo.update_all(query, set: [completed_on: nil])
  end

  @doc "How many goals are still open (not completed)."
  @spec open_goal_count(Profile.t()) :: non_neg_integer()
  def open_goal_count(%Profile{goals: goals}) when is_list(goals), do: Enum.count(goals, &is_nil(&1.completed_on))

  @doc "Adds a target skill to a goal, or changes its level."
  @spec put_goal_target(Goal.t(), pos_integer(), Level.t()) ::
          {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  def put_goal_target(%Goal{} = goal, skill_id, level) do
    others = Enum.reject(goal.targets, &(&1.skill_id == skill_id))
    update_targets(goal, others ++ [%{skill_id: skill_id, level: level}])
  end

  @doc "Removes a target skill from a goal."
  @spec remove_goal_target(Goal.t(), pos_integer()) :: {:ok, Goal.t()} | {:error, Ecto.Changeset.t()}
  def remove_goal_target(%Goal{} = goal, skill_id),
    do: update_targets(goal, Enum.reject(goal.targets, &(&1.skill_id == skill_id)))

  defp update_targets(goal, targets) do
    update_goal(goal, %{targets: Enum.map(targets, &%{skill_id: &1.skill_id, level: &1.level})})
  end

  @doc """
  Target skills suggested by a goal's own title and description, rule-based.
  Used to pre-fill a goal the learner describes in their own words.
  """
  @spec suggest_targets(String.t() | nil) :: [TargetSuggester.suggestion()]
  def suggest_targets(text), do: TargetSuggester.suggest(text, Catalog.list_skills())

  @doc "Fetches a goal that belongs to the profile."
  @spec get_goal!(Profile.t(), pos_integer()) :: Goal.t()
  def get_goal!(%Profile{id: profile_id}, goal_id), do: Repo.get_by!(Goal, id: goal_id, profile_id: profile_id)

  @doc "The single merged goal the plan is built for."
  @spec plan_goal(Profile.t()) :: PlanGoal.t()
  def plan_goal(%Profile{goals: goals}) when is_list(goals), do: PlanGoal.merge(goals)

  @doc "Removes several skills from the gap list at once."
  @spec exclude_gap_skills(Profile.t(), [pos_integer()]) :: {:ok, Profile.t()} | {:error, Ecto.Changeset.t()}
  def exclude_gap_skills(%Profile{} = profile, skill_ids) when is_list(skill_ids) do
    update_gap_overrides(
      profile,
      Enum.uniq(skill_ids ++ profile.excluded_skill_ids),
      Enum.reject(profile.extra_targets, &(&1.skill_id in skill_ids))
    )
  end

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
  @spec include_gap_skill(Profile.t(), pos_integer(), Level.t()) ::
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

  # Completed goals do not count towards the limit.
  defp goal_count(profile_id),
    do: Repo.aggregate(from(g in Goal, where: g.profile_id == ^profile_id and is_nil(g.completed_on)), :count)
end
