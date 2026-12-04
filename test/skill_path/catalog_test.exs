defmodule SkillPath.CatalogTest do
  use SkillPath.DataCase, async: true

  alias SkillPath.Catalog
  alias SkillPath.Catalog.Skill
  alias SkillPath.Catalog.Tree

  setup do
    Catalog.seed!()
    %{skills: Catalog.list_skills()}
  end

  describe "seed!/0" do
    test "loads all 100 graph skills and the custom skills", %{skills: skills} do
      assert Enum.count(skills, &(&1.source == :graph)) == 100
      assert Enum.any?(skills, &(&1.name == "Elixir" and &1.source == :custom))
    end

    test "is idempotent" do
      before = Catalog.list_skills()
      Catalog.seed!()
      assert length(Catalog.list_skills()) == length(before)
    end

    test "keeps the kit's ids and parent links" do
      next = Catalog.get_skill!(113)
      assert next.name == "Next.js"
      assert next.parent_id == 33
    end

    test "leaves user-added custom skills alone" do
      {:ok, custom} = Catalog.create_custom_skill(%{name: "Gleam"})
      Catalog.seed!()
      assert Catalog.get_skill!(custom.id).name == "Gleam"
    end
  end

  describe "match_name/2" do
    test "matches names and aliases case-insensitively", %{skills: skills} do
      assert %Skill{name: "PostgreSQL"} = Catalog.match_name(skills, "  postgres ")
      assert %Skill{name: "Golang"} = Catalog.match_name(skills, "Go")
      assert %Skill{name: "React.js"} = Catalog.match_name(skills, "REACT")
    end

    test "returns nil for unknown text", %{skills: skills} do
      assert Catalog.match_name(skills, "COBOL") == nil
    end
  end

  describe "search/3" do
    test "ranks exact, then prefix, then substring matches", %{skills: skills} do
      assert ["Java", "JavaScript"] = skills |> Catalog.search("java") |> Enum.map(& &1.name)
      assert ["PostgreSQL" | _] = skills |> Catalog.search("postgres") |> Enum.map(& &1.name)
      assert "Next.js" in (skills |> Catalog.search("js") |> Enum.map(& &1.name))
    end

    test "returns nothing for a blank query", %{skills: skills} do
      assert Catalog.search(skills, "   ") == []
    end
  end

  describe "create_custom_skill/1" do
    test "rejects a duplicate name in any case" do
      assert {:error, changeset} = Catalog.create_custom_skill(%{name: "elixir"})
      assert "already exists" in errors_on(changeset).name
    end

    test "rejects markup and control characters" do
      assert {:error, changeset} = Catalog.create_custom_skill(%{name: "<script>alert(1)</script>"})
      assert "has unsupported characters" in errors_on(changeset).name
    end

    test "trims and collapses whitespace, and is always custom" do
      assert {:ok, skill} = Catalog.create_custom_skill(%{name: "  Gleam   Lang ", source: "graph"})
      assert skill.name == "Gleam Lang"
      assert skill.source == :custom
    end
  end

  describe "tree/0" do
    test "walks ancestors nearest first" do
      tree = Catalog.tree()
      assert tree |> Tree.ancestors(113) |> Enum.map(& &1.name) == ["Node.js", "JavaScript"]
    end
  end

  describe "seed order" do
    test "a deep chain seeds parents before children, whatever the input order" do
      chain = for id <- 1..500, do: %{id: id, parent_id: if(id == 1, do: nil, else: id - 1)}
      ordered = Catalog.parents_first(Enum.shuffle(chain))
      positions = ordered |> Enum.with_index() |> Map.new(fn {row, i} -> {row.id, i} end)
      assert length(ordered) == 500
      assert Enum.all?(chain, &(is_nil(&1.parent_id) or positions[&1.parent_id] < positions[&1.id]))
    end

    test "edge cases: no rows, and rows whose parent is missing are dropped" do
      assert Catalog.parents_first([]) == []
      assert Catalog.parents_first([%{id: 2, parent_id: 99}]) == []
    end
  end

  describe "name_index/1 and lookup/2" do
    setup do
      Catalog.seed!()
      %{skills: Catalog.list_skills()}
    end

    test "finds the same skill as match_name/2 for every name and alias", %{skills: skills} do
      index = Catalog.name_index(skills)

      for skill <- skills, name <- [skill.name | skill.aliases] do
        assert Catalog.lookup(index, name).id == Catalog.match_name(skills, name).id
      end
    end

    test "edge cases: case, padding, blank, unknown, non-text", %{skills: skills} do
      index = Catalog.name_index(skills)
      assert Catalog.lookup(index, "  postgresql \n").name == "PostgreSQL"
      assert Catalog.lookup(index, "") == nil
      assert Catalog.lookup(index, "   ") == nil
      assert Catalog.lookup(index, "No Such Skill") == nil
      assert Catalog.lookup(index, nil) == nil
      assert Catalog.lookup(index, 42) == nil
    end
  end
end
