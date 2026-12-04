defmodule SkillPath.Profiles.TargetSuggesterTest do
  use ExUnit.Case, async: true

  alias SkillPath.Catalog.Skill
  alias SkillPath.Profiles.TargetSuggester

  @skills [
    %Skill{id: 1, name: "Phoenix", aliases: []},
    %Skill{id: 2, name: "Phoenix LiveView", aliases: ["LiveView"]},
    %Skill{id: 3, name: "PostgreSQL", aliases: ["Postgres"]},
    %Skill{id: 4, name: "Golang", aliases: ["Go"]},
    %Skill{id: 5, name: "C#", aliases: []}
  ]

  defp suggest(text), do: TargetSuggester.suggest(text, @skills)

  test "finds skills and aliases as whole words, in the order written" do
    assert suggest("A LiveView app on Postgres") == [
             %{skill_id: 2, level: :intermediate},
             %{skill_id: 3, level: :intermediate}
           ]
  end

  test "a name inside a longer match is not suggested twice" do
    assert [%{skill_id: 2}] = suggest("Build with Phoenix LiveView")
  end

  test "short names match only with their exact case" do
    assert suggest("go beyond my stack") == []
    assert [%{skill_id: 4}] = suggest("Learn Go")
    assert [%{skill_id: 5}] = suggest("Move to C# at work")
  end

  test "level words set the level" do
    assert [%{level: :advanced}] = suggest("Senior PostgreSQL engineer")
    assert [%{level: :beginner}] = suggest("PostgreSQL basics")
  end

  test "no text, no suggestions" do
    assert suggest(nil) == [] and suggest("") == []
  end
end
