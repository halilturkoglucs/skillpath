defmodule SkillPath.Imports do
  @moduledoc """
  Sources that pre-fill a profile at onboarding: uploaded files (CV,
  LinkedIn or Proxify PDF export, notes, a skills CSV) and public GitHub
  repositories.

  Text sources go to the profile draft (AI or rules) as extra text. CSV
  rows and GitHub repositories become claims (skill, level, evidence,
  source) merged into the draft by `merge/2`:

  * the learner's own CSV wins over everything;
  * GitHub only adds skills the draft lacks, since repository counts are
    weak evidence;
  * whenever sources disagree on a level, the skill carries a note naming
    the other level, so the review screen shows the conflict.
  """
  alias SkillPath.AI.Cast
  alias SkillPath.Catalog
  alias SkillPath.Profiles.Level

  @headers ~w(skill name level)

  @type claim :: %{
          required(:skill_id) => pos_integer(),
          required(:level) => Level.t(),
          required(:evidence) => String.t() | nil,
          required(:source) => :csv | :github,
          optional(atom()) => any()
        }

  @doc """
  Claims from skills CSV rows (`skill,level`; the level is optional and
  defaults to beginner). Returns the claims and the names not in the catalog.
  """
  @spec csv_claims([[String.t()]], [Catalog.Skill.t()]) :: {[claim()], [String.t()]}
  def csv_claims(rows, skills) do
    index = Catalog.name_index(skills)

    rows
    |> Enum.reject(fn row -> row in [[], [""]] or header?(row) end)
    |> Enum.reduce({[], []}, fn [name | rest], {claims, unknown} ->
      case Catalog.lookup(index, name) do
        nil ->
          {claims, [name | unknown]}

        skill ->
          level = rest |> List.first() |> Cast.level() || :beginner
          {[%{skill_id: skill.id, level: level, evidence: "From your skills file", source: :csv} | claims], unknown}
      end
    end)
    |> then(fn {claims, unknown} ->
      {claims |> Enum.reverse() |> Enum.uniq_by(& &1.skill_id), Enum.reverse(unknown)}
    end)
  end

  defp header?([first | _]), do: String.downcase(first) in @headers

  @doc "Merges claims into the draft's skills; see the module doc for the rules."
  @spec merge([map()], [claim()]) :: [map()]
  def merge(draft_skills, claims) do
    Enum.reduce(claims, draft_skills, &merge_claim/2)
  end

  defp merge_claim(claim, skills) do
    if Enum.any?(skills, &(&1.skill_id == claim.skill_id)),
      do: Enum.map(skills, &combine_if_same(&1, claim)),
      else: skills ++ [Map.take(claim, [:skill_id, :level, :evidence])]
  end

  defp combine_if_same(%{skill_id: id} = skill, %{skill_id: id} = claim), do: combine(skill, claim)
  defp combine_if_same(skill, _claim), do: skill

  defp combine(existing, %{level: level}) when existing.level == level, do: existing

  defp combine(existing, %{source: :csv} = claim),
    do: %{
      skill_id: claim.skill_id,
      level: claim.level,
      evidence: claim.evidence,
      note: "Your CV or answers suggest #{Level.label(existing.level)}."
    }

  defp combine(existing, %{source: :github} = claim),
    do: Map.put(existing, :note, "GitHub suggests #{Level.label(claim.level)} (#{String.downcase(claim.evidence)}).")

  @typedoc "What onboarding has read so far."
  @type state :: %{
          files: [%{name: String.t(), detail: String.t()}],
          texts: [{String.t(), String.t()}],
          claims: [claim()],
          unknown: [String.t()],
          errors: [String.t()]
        }

  @doc """
  Adds the results of `SkillPath.Imports.Document.read/2` to the state. A
  file with the same name as one already read replaces it. Errors add up
  until the file is read again or removed.
  """
  @spec add_reads(state(), [{:ok, map()} | {:error, String.t()}], [Catalog.Skill.t()]) :: state()
  def add_reads(state, reads, skills) do
    Enum.reduce(reads, state, fn
      {:error, message}, acc -> %{acc | errors: Enum.uniq(acc.errors ++ [message])}
      {:ok, read}, acc -> acc |> drop_file(read.name) |> add_read(read, skills)
    end)
  end

  defp add_read(state, %{kind: :csv} = read, skills) do
    {claims, unknown} = csv_claims(read.rows, skills)

    %{
      state
      | files: state.files ++ [%{name: read.name, detail: count(length(claims), "skill")}],
        claims: state.claims ++ Enum.map(claims, &Map.put(&1, :file, read.name)),
        unknown: Enum.uniq(state.unknown ++ unknown)
    }
  end

  defp add_read(state, read, _skills) do
    detail =
      count(String.length(read.text), "character") <> if(read.truncated?, do: ", cut to the first 20,000", else: "")

    %{state | files: state.files ++ [%{name: read.name, detail: detail}], texts: state.texts ++ [{read.name, read.text}]}
  end

  defp count(1, noun), do: "1 #{noun}"
  defp count(n, noun), do: "#{n} #{noun}s"

  @doc "Forgets a file read earlier, with its text and claims."
  @spec drop_file(state(), String.t()) :: state()
  def drop_file(state, name) do
    %{
      state
      | files: Enum.reject(state.files, &(&1.name == name)),
        texts: Enum.reject(state.texts, &(elem(&1, 0) == name)),
        claims: Enum.reject(state.claims, &(&1[:file] == name)),
        errors: Enum.reject(state.errors, &String.starts_with?(&1, name))
    }
  end
end
