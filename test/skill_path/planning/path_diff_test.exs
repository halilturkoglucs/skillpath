defmodule SkillPath.Planning.PathDiffTest do
  use ExUnit.Case, async: true

  alias SkillPath.Planning.Builder.Step
  alias SkillPath.Planning.PathDiff
  alias SkillPath.Planning.PathStep

  defp path_step(skill_ids, level, status \\ :todo),
    do: %PathStep{title: "#{inspect(skill_ids)}@#{level}", skill_ids: skill_ids, to_level: level, status: status}

  defp plan_step(skill_ids, level),
    do: %Step{title: "#{inspect(skill_ids)}@#{level}", kind: :learn, skill_ids: skill_ids, to_level: level, minutes: 10}

  test "same skills and level is the same step; finished steps are left alone" do
    path = [path_step([1], 1, :done), path_step([1], 2), path_step([2], 1)]
    plan = [plan_step([1], 2), plan_step([3], 1)]

    diff = PathDiff.compare(path, plan)

    assert Enum.map(diff.added, & &1.skill_ids) == [[3]]
    assert Enum.map(diff.removed, & &1.skill_ids) == [[2]]
    assert diff.kept == 1
    refute PathDiff.empty?(diff)
  end

  test "skill order inside a project step does not matter" do
    assert PathDiff.empty?(PathDiff.compare([path_step([2, 1], 2)], [plan_step([1, 2], 2)]))
  end
end
