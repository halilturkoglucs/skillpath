defmodule SkillPath.Catalog.TreeTest do
  use ExUnit.Case, async: true

  alias SkillPath.Catalog.Skill
  alias SkillPath.Catalog.Tree

  defp skill(id, name, parent_id \\ nil), do: %Skill{id: id, name: name, parent_id: parent_id}

  setup do
    tree =
      Tree.new([
        skill(1, "JavaScript"),
        skill(2, "Node.js", 1),
        skill(3, "React.js", 1),
        skill(4, "Vue.js", 1),
        skill(5, "Next.js", 2),
        skill(6, "SQL")
      ])

    %{tree: tree}
  end

  test "ancestors/2 lists parents nearest first", %{tree: tree} do
    assert tree |> Tree.ancestors(5) |> Enum.map(& &1.id) == [2, 1]
    assert Tree.ancestors(tree, 1) == []
    assert Tree.ancestors(tree, 999) == []
  end

  test "children/2 lists direct children, or roots for nil", %{tree: tree} do
    assert tree |> Tree.children(1) |> Enum.map(& &1.id) == [2, 3, 4]
    assert tree |> Tree.children(nil) |> Enum.map(& &1.id) == [1, 6]
  end

  test "siblings/2 excludes the skill itself and treats roots as having none", %{tree: tree} do
    assert tree |> Tree.siblings(3) |> Enum.map(& &1.id) == [2, 4]
    assert Tree.siblings(tree, 1) == []
  end

  test "descendants/2 finds every level below", %{tree: tree} do
    assert tree |> Tree.descendants(1) |> Enum.map(& &1.id) |> Enum.sort() == [2, 3, 4, 5]
  end

  test "depth/2 counts ancestors", %{tree: tree} do
    assert Tree.depth(tree, 5) == 2
    assert Tree.depth(tree, 6) == 0
  end

  test "traversals stop on a parent loop instead of hanging" do
    tree = Tree.new([skill(1, "A", 2), skill(2, "B", 1)])
    assert tree |> Tree.ancestors(1) |> Enum.map(& &1.id) == [2]
    assert tree |> Tree.descendants(1) |> Enum.map(& &1.id) == [2]
  end

  describe "precomputed depth and root (O(1) lookups)" do
    test "depth and root match a walk up the tree", %{tree: tree} do
      for id <- 1..6 do
        assert Tree.depth(tree, id) == length(Tree.ancestors(tree, id))
        assert Tree.root(tree, id).id == (tree |> Tree.ancestors(id) |> List.last() || tree.skills[id]).id
      end

      assert Tree.depth(tree, 5) == 2
      assert Tree.root(tree, 5).name == "JavaScript"
    end

    test "edge cases: unknown ids, orphans and parent loops do not hang or crash" do
      tree =
        Tree.new([
          skill(1, "Loop A", 2),
          skill(2, "Loop B", 1),
          skill(3, "Orphan", 99),
          skill(4, "Self", 4)
        ])

      assert Tree.depth(tree, 404) == 0
      assert Tree.root(tree, 404) == nil
      assert Tree.depth(tree, 3) == 0
      assert Tree.root(tree, 3).id == 3
      assert Tree.depth(tree, 4) == 0
      assert Tree.depth(tree, 1) in 0..1
      assert %Skill{} = Tree.root(tree, 1)
    end

    test "edge case: an empty catalog" do
      tree = Tree.new([])
      assert Tree.depth(tree, 1) == 0
      assert Tree.root(tree, 1) == nil
      assert Tree.children(tree, nil) == []
    end
  end
end
