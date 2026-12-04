defmodule SkillPath.DemoTest do
  use SkillPath.DataCase, async: true

  alias SkillPath.Catalog
  alias SkillPath.Demo
  alias SkillPath.Planning
  alias SkillPath.Profiles

  setup do
    Catalog.seed!()
    :ok
  end

  test "creates a sample learner mid-way through a path" do
    today = ~D[2026-12-04]
    assert {:ok, profile} = Demo.seed!(today)

    assert profile.name == Demo.name()
    assert profile.skills != []
    assert [%{template: "elixir_backend"}] = profile.goals

    path = Planning.active_path(profile)
    assert path.started_on == Date.add(today, -12)
    assert Enum.count(path.steps, &(&1.status == :done)) == 1
    assert Enum.any?(path.steps, &(&1.status == :todo and &1.logged_minutes > 0))
  end

  test "edge case: running it again changes nothing" do
    {:ok, first} = Demo.seed!(~D[2026-12-04])
    assert {:exists, again} = Demo.seed!(~D[2026-12-05])
    assert again.id == first.id
    assert length(Enum.filter(Profiles.list_profiles(), &(&1.name == Demo.name()))) == 1
  end
end
