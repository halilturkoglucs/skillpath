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
end
