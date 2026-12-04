defmodule SkillPath.Profiles.ChecklistTest do
  use ExUnit.Case, async: true

  alias SkillPath.Planning.LearningPath
  alias SkillPath.Planning.PathStep
  alias SkillPath.Profiles.Checklist
  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.Profile
  alias SkillPath.Profiles.ProfileSkill

  defp done(profile, path), do: profile |> Checklist.items(path) |> Enum.filter(& &1.done?) |> Enum.map(& &1.key)

  test "a new profile has everything left to do, in order" do
    items = Checklist.items(%Profile{home_stacks: [], years_experience: 0, skills: [], goals: []}, nil)
    assert Enum.map(items, & &1.key) == [:basics, :skills, :goal, :path, :session]
    assert done(%Profile{home_stacks: [], years_experience: 0, skills: [], goals: []}, nil) == []
  end

  test "each step counts once it is done" do
    profile = %Profile{
      home_stacks: ["Go"],
      years_experience: 0,
      skills: [%ProfileSkill{}],
      goals: [%Goal{completed_on: nil}]
    }

    path = %LearningPath{steps: [%PathStep{status: :todo, logged_minutes: 15}]}
    assert done(profile, path) == [:basics, :skills, :goal, :path, :session]
    assert Checklist.complete?(Checklist.items(profile, path))
  end

  test "edge cases: years alone count as basics; a finished goal is not an open goal; a started path with no time logged" do
    profile = %Profile{home_stacks: [], years_experience: 3, skills: [], goals: [%Goal{completed_on: ~D[2026-12-01]}]}
    path = %LearningPath{steps: [%PathStep{status: :todo, logged_minutes: 0}]}
    assert done(profile, path) == [:basics, :path]
    refute Checklist.complete?(Checklist.items(profile, path))
  end

  test "edge case: a step marked done counts as studying, even without logged time" do
    path = %LearningPath{steps: [%PathStep{status: :done, logged_minutes: 0}]}
    assert :session in done(%Profile{home_stacks: [], years_experience: 0, skills: [], goals: []}, path)
  end
end
