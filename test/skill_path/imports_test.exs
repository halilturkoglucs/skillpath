defmodule SkillPath.ImportsTest do
  use SkillPath.DataCase, async: true

  alias SkillPath.Catalog
  alias SkillPath.Imports

  setup do
    Catalog.seed!()
    skills = Catalog.list_skills()
    id = fn name -> Catalog.match_name(skills, name).id end
    %{skills: skills, id: id}
  end

  describe "csv_claims/2" do
    test "rows become claims; header, blank and unknown rows are skipped", %{skills: skills, id: id} do
      rows = [["Skill", "Level"], ["PostgreSQL", "Advanced"], [""], ["Haskell-ish", "expert"], ["Rust"]]
      assert {claims, ["Haskell-ish"]} = Imports.csv_claims(rows, skills)

      assert [%{skill_id: pg, level: :advanced, source: :csv}, %{level: :beginner}] = claims
      assert pg == id.("PostgreSQL")
    end

    test "edge case: a bad level falls back to beginner, never an error", %{skills: skills} do
      assert {[%{level: :beginner}], []} = Imports.csv_claims([["Rust", "wizard"]], skills)
    end
  end

  describe "merge/2" do
    test "the learner's CSV wins; a different level elsewhere is noted", %{id: id} do
      pg = id.("PostgreSQL")
      draft = [%{skill_id: pg, level: :intermediate, evidence: "Named in your CV"}]
      claims = [%{skill_id: pg, level: :expert, evidence: "Your skills file", source: :csv}]

      assert [%{skill_id: ^pg, level: :expert, note: note}] = Imports.merge(draft, claims)
      assert note =~ "Intermediate"
    end

    test "GitHub only adds skills, or lowers nothing; it notes a disagreement", %{id: id} do
      pg = id.("PostgreSQL")
      rust = id.("Rust")
      draft = [%{skill_id: pg, level: :advanced, evidence: "CV"}]

      claims = [
        %{skill_id: pg, level: :beginner, evidence: "1 public repo", source: :github},
        %{skill_id: rust, level: :beginner, evidence: "1 public repo", source: :github}
      ]

      merged = Imports.merge(draft, claims)
      assert %{level: :advanced, note: "GitHub suggests Beginner" <> _} = Enum.find(merged, &(&1.skill_id == pg))
      assert %{level: :beginner, evidence: "1 public repo"} = Enum.find(merged, &(&1.skill_id == rust))
    end

    test "edge case: nothing to merge" do
      assert Imports.merge([], []) == []
    end
  end

  describe "add_reads/3 and drop_file/2" do
    @empty %{files: [], texts: [], claims: [], unknown: [], errors: []}

    test "text, CSV and failed reads each land in their place", %{skills: skills, id: id} do
      reads = [
        {:ok, %{name: "cv.pdf", kind: :text, text: "Elixir dev", rows: [], truncated?: false}},
        {:ok, %{name: "s.csv", kind: :csv, text: "", rows: [["Rust", "advanced"], ["Nope"]], truncated?: false}},
        {:error, "x.txt is not readable text."}
      ]

      imports = Imports.add_reads(@empty, reads, skills)
      assert [%{name: "cv.pdf", detail: "10 characters"}, %{name: "s.csv", detail: "1 skill"}] = imports.files
      assert imports.texts == [{"cv.pdf", "Elixir dev"}]
      rust = id.("Rust")
      assert [%{skill_id: ^rust, file: "s.csv"}] = imports.claims
      assert imports.unknown == ["Nope"]
      assert imports.errors == ["x.txt is not readable text."]
    end

    test "edge cases: a file uploaded again replaces the old one; removing a file removes its claims", %{skills: skills} do
      read = fn text -> [{:ok, %{name: "s.csv", kind: :csv, text: "", rows: [[text]], truncated?: false}}] end
      imports = @empty |> Imports.add_reads(read.("Rust"), skills) |> Imports.add_reads(read.("Go"), skills)
      assert [%{name: "s.csv"}] = imports.files
      assert [_one_claim] = imports.claims

      assert Imports.drop_file(imports, "s.csv") == %{imports | files: [], claims: []}
      assert Imports.drop_file(imports, "missing.txt") == imports
    end

    test "a cut-off file says so", %{skills: skills} do
      read = [{:ok, %{name: "long.txt", kind: :text, text: "x", rows: [], truncated?: true}}]
      assert [%{detail: "1 character, cut to the first 20,000"}] = Imports.add_reads(@empty, read, skills).files
    end
  end
end
