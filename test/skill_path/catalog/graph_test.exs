defmodule SkillPath.Catalog.GraphTest do
  @moduledoc "A skills.json of the right shape but with bad rows must still load, with a warning per fix."
  use ExUnit.Case, async: true

  alias SkillPath.Catalog.Graph

  @moduletag :tmp_dir

  defp load(rows, %{tmp_dir: dir}) do
    path = Path.join(dir, "skills.json")
    File.write!(path, if(is_binary(rows), do: rows, else: Jason.encode!(rows)))
    Graph.load(path)
  end

  defp graph(entries), do: Enum.filter(entries, &(&1.source == :graph))
  defp by_name(entries, name), do: Enum.find(entries, &(&1.name == name))

  test "the real file loads with no warnings and no orphans" do
    assert {:ok, entries, []} = Graph.load(Path.expand("skills.json"))
    ids = MapSet.new(entries, & &1.id)
    assert Enum.all?(entries, &(is_nil(&1.parent_id) or MapSet.member?(ids, &1.parent_id)))
    assert length(graph(entries)) == 100
  end

  test "a missing file, a non-list and broken JSON are errors, not crashes", ctx do
    assert {:error, "the file could not be read" <> _} = Graph.load(Path.join(ctx.tmp_dir, "nope.json"))
    assert {:error, "the file is not a JSON list of skills"} = load(%{"id" => 1}, ctx)
    assert {:error, "the file is not valid JSON"} = load("[{", ctx)
  end

  test "bad rows are skipped and repeated ids or names keep the first row", ctx do
    rows = [
      %{"id" => 1, "name" => "Root", "parent_id" => nil},
      %{"id" => 1, "name" => "Same id", "parent_id" => nil},
      %{"id" => 2, "name" => "root", "parent_id" => nil},
      %{"id" => 0, "name" => "Zero id"},
      %{"id" => "3", "name" => "  Text id  ", "parent_id" => "1"},
      %{"id" => 4, "name" => ""},
      %{"id" => 5, "name" => 12},
      %{"name" => "No id"},
      "not an object",
      %{"id" => 6, "name" => "Bad parent", "parent_id" => -2}
    ]

    assert {:ok, entries, warnings} = load(rows, ctx)
    assert [%{id: 1, name: "Root"}, %{id: 3, name: "Text id", parent_id: 1}] = graph(entries)
    assert length(warnings) == 8
    assert Enum.any?(warnings, &(&1 =~ "row 2: id 1 repeats"))
    assert Enum.any?(warnings, &(&1 =~ ~s(row 3: name "root" repeats)))
  end

  test "an orphan becomes a root", ctx do
    assert {:ok, entries, [warning]} = load([%{"id" => 7, "name" => "Orphan", "parent_id" => 99}], ctx)
    assert %{parent_id: nil} = by_name(entries, "Orphan")
    assert warning =~ "parent 99 does not exist"
  end

  test "parent loops are broken, a self-parent too, and the rest of the chain is kept", ctx do
    rows = [
      %{"id" => 1, "name" => "A", "parent_id" => 3},
      %{"id" => 2, "name" => "B", "parent_id" => 1},
      %{"id" => 3, "name" => "C", "parent_id" => 2},
      %{"id" => 4, "name" => "D", "parent_id" => 3},
      %{"id" => 5, "name" => "Self", "parent_id" => 5}
    ]

    assert {:ok, entries, warnings} = load(rows, ctx)
    assert %{parent_id: nil} = by_name(entries, "A")
    assert %{parent_id: 1} = by_name(entries, "B")
    assert %{parent_id: 3} = by_name(entries, "D")
    assert %{parent_id: nil} = by_name(entries, "Self")
    assert length(warnings) == 2
    assert entries |> graph() |> SkillPath.Catalog.parents_first() |> length() == 5
  end

  test "a custom skill the file already has is left out, and its children follow the file's skill", ctx do
    assert {:ok, entries, []} = load([%{"id" => 9, "name" => "elixir", "parent_id" => nil}], ctx)
    refute Enum.any?(entries, &(&1.source == :custom and &1.name == "Elixir"))
    assert %{parent_id: 9} = by_name(entries, "Phoenix")
  end

  test "a file row using a custom skill's id keeps the row and leaves the custom skill out", ctx do
    assert {:ok, entries, [warning]} = load([%{"id" => 100_007, "name" => "Zig", "parent_id" => nil}], ctx)
    assert %{source: :graph} = by_name(entries, "Zig")
    refute by_name(entries, "Rust")
    assert warning =~ "Rust left out"
  end
end
