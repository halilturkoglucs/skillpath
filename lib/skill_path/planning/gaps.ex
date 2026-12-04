defmodule SkillPath.Planning.Gaps do
  @moduledoc """
  Rule-based gap analysis: which skills the learner is missing for their goal.

  Pure functions over the skill tree, so every rule is testable and every gap
  carries the reason it exists. The steps:

  1. **Known levels.** Skills in the profile at their level. Skills implied by
     a home stack count as intermediate unless the profile says otherwise.
  2. **Implied parents.** Knowing a skill implies its parents one level lower
     per step up the tree, never below beginner: Next.js at advanced implies
     Node.js at intermediate and JavaScript at beginner.
  3. **Prerequisites.** A target's foundational ancestors (a language, SQL, an
     API style) that the learner lacks become gaps at beginner level. Other
     parent links in the graph are grouping only and add nothing.
  4. **Compare.** A target is a gap when the known level is below it.
  5. **Transfer.** A sibling under the same parent known at intermediate or
     above is recorded as `transfer_from`, so the path can shorten the step.

  Skills the learner removed from the list are left out, including as
  prerequisites.
  """
  alias SkillPath.Catalog.Skill
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.Gaps
  alias SkillPath.Profiles.Level

  defmodule Gap do
    @moduledoc "One skill to learn, with why it is on the list."
    @enforce_keys [:skill, :current, :target, :reason]
    defstruct [:skill, :current, :target, :reason, :required_by, :transfer_from, :current_source, serves: []]

    @type reason :: :missing | :below_level | :prerequisite
    @type t :: %__MODULE__{
            skill: Skill.t(),
            current: 0..4,
            target: 1..4,
            reason: reason(),
            serves: [pos_integer()],
            required_by: Skill.t() | nil,
            transfer_from: Skill.t() | nil,
            current_source: Gaps.source() | nil
          }

    @doc "How many levels the learner has to climb."
    @spec size(t()) :: pos_integer()
    def size(%__MODULE__{current: current, target: target}), do: target - current
  end

  defmodule Result do
    @moduledoc "Gaps to close, targets already met, and every known level with its source."
    defstruct gaps: [], met: [], known: %{}, by_skill: %{}

    @type t :: %__MODULE__{
            gaps: [Gap.t()],
            met: [%{skill: Skill.t(), current: 1..4, target: 1..4, source: Gaps.source()}],
            known: %{pos_integer() => Gaps.known()},
            by_skill: %{pos_integer() => {:gap, Gap.t()} | {:met, map()}}
          }
  end

  @type source :: :profile | :home_stack | :implied
  @type known :: %{level: 1..4, source: source(), via: pos_integer() | nil}
  @type target :: %{
          required(:skill_id) => pos_integer(),
          required(:level) => Level.t(),
          optional(:serves) => [pos_integer()]
        }

  @home_stack_level 2
  @transfer_min_level 2

  @doc """
  Computes the gaps.

  * `profile_levels` maps skill id to the level in the profile;
  * `targets` are the merged goal's targets plus the learner's additions;
  * options: `:home_skill_ids` (skills implied by home stacks) and
    `:excluded` (skill ids the learner removed).
  """
  @spec compute(Tree.t(), %{pos_integer() => Level.t()}, [target()], keyword()) :: Result.t()
  def compute(%Tree{} = tree, profile_levels, targets, opts \\ []) do
    excluded = opts |> Keyword.get(:excluded, []) |> MapSet.new()
    known = known_levels(tree, profile_levels, Keyword.get(opts, :home_skill_ids, []))

    targets =
      targets
      |> Enum.reject(&MapSet.member?(excluded, &1.skill_id))
      |> Enum.filter(&match?({:ok, _}, Tree.fetch(tree, &1.skill_id)))

    all_targets = targets ++ prerequisites(tree, targets, known, excluded)

    {gaps, met} =
      Enum.reduce(all_targets, {[], []}, fn target, {gaps, met} ->
        {:ok, skill} = Tree.fetch(tree, target.skill_id)
        current = known |> Map.get(skill.id, %{level: 0}) |> Map.fetch!(:level)
        wanted = Level.value(target.level)

        if current < wanted do
          {[build_gap(tree, skill, current, wanted, target, known) | gaps], met}
        else
          {gaps, [%{skill: skill, current: current, target: wanted, source: known[skill.id].source} | met]}
        end
      end)

    by_skill =
      Map.merge(Map.new(met, &{&1.skill.id, {:met, &1}}), Map.new(gaps, &{&1.skill.id, {:gap, &1}}))

    %Result{gaps: Enum.reverse(gaps), met: Enum.reverse(met), known: known, by_skill: by_skill}
  end

  @doc "Known levels after home stacks and implied parents are applied."
  @spec known_levels(Tree.t(), %{pos_integer() => Level.t()}, [pos_integer()]) :: %{pos_integer() => known()}
  def known_levels(tree, profile_levels, home_skill_ids) do
    explicit =
      for {skill_id, level} <- profile_levels, into: %{} do
        {skill_id, %{level: Level.value(level), source: :profile, via: nil}}
      end

    with_home =
      Enum.reduce(home_skill_ids, explicit, fn skill_id, acc ->
        Map.put_new(acc, skill_id, %{level: @home_stack_level, source: :home_stack, via: nil})
      end)

    Enum.reduce(with_home, with_home, fn {skill_id, %{level: level}}, acc ->
      tree
      |> Tree.ancestors(skill_id)
      |> Enum.with_index(1)
      |> Enum.reduce(acc, fn {ancestor, steps_up}, acc -> imply(acc, ancestor.id, max(level - steps_up, 1), skill_id) end)
    end)
  end

  defp imply(known, skill_id, level, via) do
    case known do
      %{^skill_id => %{level: existing}} when existing >= level -> known
      _ -> Map.put(known, skill_id, %{level: level, source: :implied, via: via})
    end
  end

  # Foundational ancestors the learner lacks, needed before the targets below them.
  defp prerequisites(tree, targets, known, excluded) do
    target_ids = MapSet.new(targets, & &1.skill_id)

    targets
    |> Enum.flat_map(fn target ->
      tree
      |> Tree.ancestors(target.skill_id)
      |> Enum.filter(&(&1.foundational and not Map.has_key?(known, &1.id)))
      |> Enum.reject(&(MapSet.member?(target_ids, &1.id) or MapSet.member?(excluded, &1.id)))
      |> Enum.map(
        &%{skill_id: &1.id, level: :beginner, serves: Map.get(target, :serves, []), required_by: target.skill_id}
      )
    end)
    |> Enum.group_by(& &1.skill_id)
    |> Enum.map(fn {_id, [first | _] = entries} ->
      %{first | serves: entries |> Enum.flat_map(& &1.serves) |> Enum.uniq() |> Enum.sort()}
    end)
    |> Enum.sort_by(& &1.skill_id)
  end

  defp build_gap(tree, skill, current, wanted, target, known) do
    required_by =
      case Map.get(target, :required_by) do
        nil -> nil
        id -> tree |> Tree.fetch(id) |> elem(1)
      end

    %Gap{
      skill: skill,
      current: current,
      target: wanted,
      reason: reason(current, required_by),
      serves: Map.get(target, :serves, []),
      required_by: required_by,
      transfer_from: transfer_from(tree, skill, known),
      current_source: known |> Map.get(skill.id, %{}) |> Map.get(:source)
    }
  end

  defp reason(_current, %Skill{}), do: :prerequisite
  defp reason(0, nil), do: :missing
  defp reason(_current, nil), do: :below_level

  # The best-known sibling at intermediate or above, if any.
  defp transfer_from(tree, skill, known) do
    tree
    |> Tree.siblings(skill.id)
    |> Enum.map(&{&1, known |> Map.get(&1.id, %{level: 0}) |> Map.fetch!(:level)})
    |> Enum.filter(fn {_sibling, level} -> level >= @transfer_min_level end)
    |> Enum.max_by(fn {sibling, level} -> {level, -sibling.id} end, fn -> nil end)
    |> case do
      nil -> nil
      {sibling, _level} -> sibling
    end
  end

  ## Presentation helpers

  @type status :: %{
          kind: :gap | :met | :known | :none,
          current: 0..4,
          target: 0..4 | nil,
          source: source() | nil
        }

  @doc """
  Gaps grouped by skill family (the root of each skill's branch), parents
  before children inside each group so prerequisites come first. Groups that
  serve more goals come first.
  """
  @spec grouped(Result.t(), Tree.t()) :: [%{root: Skill.t(), gaps: [Gap.t()]}]
  def grouped(%Result{gaps: gaps}, %Tree{} = tree) do
    gaps
    |> Enum.group_by(&root(tree, &1.skill.id))
    |> Enum.map(fn {root, gaps} ->
      %{root: root, gaps: Enum.sort_by(gaps, &{Tree.depth(tree, &1.skill.id), &1.reason != :prerequisite, &1.skill.name})}
    end)
    |> Enum.sort_by(fn %{root: root, gaps: gaps} ->
      {-(gaps |> Enum.map(&length(&1.serves)) |> Enum.max()), -length(gaps), root.name}
    end)
  end

  @doc """
  The dependency context of a skill: its chain from the root of its branch
  down to the skill, and the skills below it that the goal involves, each
  with the learner's status.
  """
  @spec context(Result.t(), Tree.t(), pos_integer()) ::
          %{chain: [{Skill.t(), status()}], below: [{Skill.t(), non_neg_integer(), status()}]} | nil
  def context(%Result{} = result, %Tree{} = tree, skill_id) do
    case Tree.fetch(tree, skill_id) do
      {:ok, skill} ->
        chain = tree |> Tree.ancestors(skill_id) |> Enum.reverse([skill])
        base_depth = Tree.depth(tree, skill_id)

        below =
          tree
          |> Tree.descendants(skill_id)
          |> Enum.map(&{&1, Tree.depth(tree, &1.id) - base_depth, status(result, &1.id)})
          |> Enum.filter(fn {_skill, _depth, status} -> status.kind in [:gap, :met] end)

        %{chain: Enum.map(chain, &{&1, status(result, &1.id)}), below: below}

      :error ->
        nil
    end
  end

  @doc "The learner's status for one skill: a map lookup, O(log n)."
  @spec status(Result.t(), pos_integer()) :: status()
  def status(%Result{} = result, skill_id) do
    case {Map.get(result.by_skill, skill_id), Map.get(result.known, skill_id)} do
      {{:gap, gap}, _known} -> %{kind: :gap, current: gap.current, target: gap.target, source: gap.current_source}
      {{:met, met}, _known} -> %{kind: :met, current: met.current, target: met.target, source: met.source}
      {nil, %{} = known} -> %{kind: :known, current: known.level, target: nil, source: known.source}
      {nil, nil} -> %{kind: :none, current: 0, target: nil, source: nil}
    end
  end

  defp root(tree, skill_id), do: Tree.root(tree, skill_id)
end
