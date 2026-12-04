defmodule SkillPath.Planning.GapsTest do
  use ExUnit.Case, async: true

  alias SkillPath.Catalog.Skill
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.Gaps
  alias SkillPath.Planning.Gaps.Gap

  # JavaScript (foundational)
  # ├── Node.js
  # │   └── Next.js
  # ├── React.js
  # └── Vue.js
  # Project Management (grouping only)
  # └── Jira
  @tree Tree.new([
          %Skill{id: 1, name: "JavaScript", parent_id: nil, foundational: true},
          %Skill{id: 2, name: "Node.js", parent_id: 1},
          %Skill{id: 3, name: "Next.js", parent_id: 2},
          %Skill{id: 4, name: "React.js", parent_id: 1},
          %Skill{id: 5, name: "Vue.js", parent_id: 1},
          %Skill{id: 6, name: "Project Management", parent_id: nil},
          %Skill{id: 7, name: "Jira", parent_id: 6}
        ])

  defp names(gaps), do: Enum.map(gaps, & &1.skill.name)

  describe "known levels" do
    test "a known skill implies its parents one level lower per step" do
      known = Gaps.known_levels(@tree, %{3 => :expert}, [])
      assert %{level: 3, source: :implied, via: 3} = known[2]
      assert %{level: 2, source: :implied} = known[1]
    end

    test "a home stack counts as intermediate, but the profile's own level wins" do
      assert %{level: 2, source: :home_stack} = Gaps.known_levels(@tree, %{}, [4])[4]
      assert %{level: 1, source: :profile} = Gaps.known_levels(@tree, %{4 => :beginner}, [4])[4]
    end

    test "any known child implies at least beginner in every ancestor" do
      known = Gaps.known_levels(@tree, %{3 => :beginner}, [])
      assert %{level: 1} = known[2]
      assert %{level: 1} = known[1]
    end

    test "an implied level never lowers a higher known level" do
      known = Gaps.known_levels(@tree, %{1 => :expert, 2 => :beginner}, [])
      assert %{level: 4, source: :profile} = known[1]
    end
  end

  describe "compute/4" do
    test "a missing target is a gap; a met target is listed as met" do
      result =
        Gaps.compute(@tree, %{4 => :advanced}, [%{skill_id: 2, level: :advanced}, %{skill_id: 4, level: :intermediate}])

      assert [%Gap{reason: :missing, current: 0, target: 3}] = result.gaps
      assert [%{skill: %{name: "React.js"}, current: 3, target: 2, source: :profile}] = result.met
    end

    test "a target known at a lower level is below_level, with the gap size" do
      assert %{gaps: [%Gap{reason: :below_level} = gap]} =
               Gaps.compute(@tree, %{2 => :beginner}, [%{skill_id: 2, level: :expert}])

      assert Gap.size(gap) == 3
    end

    test "implied knowledge closes a parent target: a Next.js expert does not relearn JavaScript" do
      result = Gaps.compute(@tree, %{3 => :expert}, [%{skill_id: 1, level: :intermediate}])
      assert result.gaps == []
      assert [%{source: :implied}] = result.met
    end

    test "a missing foundational ancestor becomes a prerequisite, serving the same goals" do
      result = Gaps.compute(@tree, %{}, [%{skill_id: 3, level: :intermediate, serves: [10]}])

      assert names(result.gaps) == ["Next.js", "JavaScript"]
      assert [_, %Gap{reason: :prerequisite, target: 1, serves: [10], required_by: %{name: "Next.js"}}] = result.gaps
    end

    test "grouping parents are not prerequisites" do
      assert names(Gaps.compute(@tree, %{}, [%{skill_id: 7, level: :beginner}]).gaps) == ["Jira"]
    end

    test "a known sibling at intermediate or above is a transfer source" do
      [gap] = Gaps.compute(@tree, %{5 => :advanced}, [%{skill_id: 4, level: :advanced}]).gaps
      assert gap.transfer_from.name == "Vue.js"

      [gap] = Gaps.compute(@tree, %{5 => :beginner}, [%{skill_id: 4, level: :advanced}]).gaps
      assert gap.transfer_from == nil
    end

    test "excluded skills are left out, as targets and as prerequisites" do
      result =
        Gaps.compute(@tree, %{}, [%{skill_id: 3, level: :beginner}, %{skill_id: 4, level: :beginner}], excluded: [1, 4])

      assert names(result.gaps) == ["Next.js"]
    end

    test "targets for skills not in the tree are ignored" do
      assert Gaps.compute(@tree, %{}, [%{skill_id: 999, level: :expert}]).gaps == []
    end
  end

  describe "grouped/2 and context/3" do
    setup do
      %{
        result:
          Gaps.compute(@tree, %{}, [
            %{skill_id: 3, level: :intermediate, serves: [1, 2]},
            %{skill_id: 2, level: :intermediate, serves: [1]},
            %{skill_id: 7, level: :beginner, serves: [2]}
          ])
      }
    end

    test "groups by branch root, parents before children", %{result: result} do
      assert [%{root: %{name: "JavaScript"}, gaps: js}, %{root: %{name: "Project Management"}, gaps: pm}] =
               Gaps.grouped(result, @tree)

      assert names(js) == ["JavaScript", "Node.js", "Next.js"]
      assert names(pm) == ["Jira"]
    end

    test "context shows the chain down to the skill and what it builds towards", %{result: result} do
      %{chain: chain, below: []} = Gaps.context(result, @tree, 3)

      assert Enum.map(chain, fn {skill, status} -> {skill.name, status.kind} end) ==
               [{"JavaScript", :gap}, {"Node.js", :gap}, {"Next.js", :gap}]

      %{below: below} = Gaps.context(result, @tree, 1)
      assert Enum.map(below, fn {skill, depth, _status} -> {skill.name, depth} end) == [{"Node.js", 1}, {"Next.js", 2}]
      assert Gaps.context(result, @tree, 999) == nil
    end
  end

  describe "status/2" do
    test "gap, met, known and none, each found by id" do
      result =
        Gaps.compute(@tree, %{2 => :beginner, 4 => :advanced}, [
          %{skill_id: 2, level: :advanced},
          %{skill_id: 4, level: :intermediate}
        ])

      assert %{kind: :gap, current: 1, target: 3} = Gaps.status(result, 2)
      assert %{kind: :met, current: 3, target: 2} = Gaps.status(result, 4)
      assert %{kind: :known, source: :implied} = Gaps.status(result, 1)
      assert %{kind: :none, current: 0} = Gaps.status(result, 7)
    end

    test "edge cases: unknown id, empty result" do
      assert %{kind: :none} = Gaps.status(%Gaps.Result{}, 404)
      assert %{kind: :none} = Gaps.status(Gaps.compute(@tree, %{}, []), 1)
    end
  end
end
