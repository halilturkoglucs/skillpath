defmodule SkillPath.Catalog.ReseedTest do
  @moduledoc "Seeding again from a changed skills.json keeps every profile's data intact."
  # Points the graph path at a temporary file, so not async.
  use SkillPath.DataCase, async: false

  import ExUnit.CaptureLog

  alias SkillPath.Catalog
  alias SkillPath.Catalog.Skill
  alias SkillPath.Profiles

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    previous = Application.get_env(:skill_path, Catalog.Graph)
    path = Path.join(dir, "skills.json")
    Application.put_env(:skill_path, Catalog.Graph, path: path)
    on_exit(fn -> Application.put_env(:skill_path, Catalog.Graph, previous) end)
    %{path: path}
  end

  defp seed(path, rows) do
    File.write!(path, Jason.encode!(rows))
    capture_log(fn -> Catalog.seed!() end)
  end

  defp name(id), do: Repo.get(Skill, id) && Repo.get(Skill, id).name

  test "a skill dropped from the file is removed unless a profile uses it", %{path: path} do
    seed(path, [%{"id" => 1, "name" => "Old", "parent_id" => nil}, %{"id" => 2, "name" => "Used", "parent_id" => nil}])
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    {:ok, _} = Profiles.put_skill(profile, %{skill_id: 2, level: 2})

    log = seed(path, [%{"id" => 3, "name" => "New", "parent_id" => nil}])

    assert name(1) == nil
    assert name(2) == "Used"
    assert name(3) == "New"
    assert log =~ "Old is no longer in the file; removed"
    assert log =~ "Used is no longer in the file but a profile uses it; kept"
  end

  test "two skills can swap names between files", %{path: path} do
    seed(path, [%{"id" => 1, "name" => "A", "parent_id" => nil}, %{"id" => 2, "name" => "B", "parent_id" => nil}])
    seed(path, [%{"id" => 1, "name" => "B", "parent_id" => nil}, %{"id" => 2, "name" => "A", "parent_id" => 1}])

    assert name(1) == "B"
    assert %{name: "A", parent_id: 1} = Repo.get(Skill, 2)
  end

  test "a file row never overwrites a skill added in the app", %{path: path} do
    seed(path, [%{"id" => 1, "name" => "A", "parent_id" => nil}])
    {:ok, mine} = Catalog.create_custom_skill(%{name: "My skill"})

    log = seed(path, [%{"id" => mine.id, "name" => "Theirs", "parent_id" => nil}, %{"id" => 5, "name" => "my skill"}])

    assert name(mine.id) == "My skill"
    refute Repo.get(Skill, 5)
    assert log =~ "belongs to a skill added in the app"
    assert log =~ "another skill already has that name"
  end
end
