defmodule SkillPath.Planning do
  @moduledoc """
  Turns a profile and its goals into gaps, and later into a learning path.
  """
  alias SkillPath.Catalog
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.Gaps
  alias SkillPath.Profiles
  alias SkillPath.Profiles.HomeStacks
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.Profile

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
end
