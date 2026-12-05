defmodule SkillPath.Planning.Builder do
  @moduledoc """
  Builds a learning path from gaps, rule-based, in one of three strategies.

  * `:fastest` - job-ready first: each skill only up to intermediate (higher
    targets become stretch goals), one skill at a time, parents first.
  * `:foundations` - depth first: every skill's basics before any skill's
    next level, and foundational skills one level deeper than asked (up to
    advanced).
  * `:project` - learn by building: the basics of each skill, then projects
    that combine related skills at each next level.

  A gap of several levels becomes one step per level, so steps stay small
  enough for short daily sessions. Steps on the learner's weak spots get
  extra practice time. Pure: the caller passes the tree and the date.
  """
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.Estimates
  alias SkillPath.Planning.Gaps.Gap
  alias SkillPath.Profiles.Level

  @strategies [:fastest, :foundations, :project]

  @weak_spot_skills %{
    "testing" => ["ExUnit", "Jest", "Automation Testing", "Playwright", "Cypress", "Selenium", "QA"],
    "databases" => ["SQL", "PostgreSQL", "MySQL", "MongoDB", "SQLite", "Redis", "Ecto"],
    "devops" => ["DevOps", "Docker", "Kubernetes", "GitHub Actions", "Terraform", "Linux", "Bash"],
    "frontend" => ["HTML", "CSS", "React.js", "Vue.js", "Tailwind", "Phoenix LiveView"],
    "architecture" => ["Microservices", "OTP", "API", "REST API"],
    "security" => ["JWT"],
    "performance" => ["Redis", "OTP"],
    "debugging" => []
  }
  @weak_spot_factor 1.25

  defmodule Step do
    @moduledoc "One step of a path: learn or build, for one or more skills, up to a level."
    @enforce_keys [:title, :kind, :skill_ids, :to_level, :minutes]
    defstruct [:title, :kind, :skill_ids, :from_level, :to_level, :minutes, serves: [], notes: []]

    @type t :: %__MODULE__{
            title: String.t(),
            kind: :learn | :project,
            skill_ids: [pos_integer()],
            from_level: 0..3,
            to_level: 1..4,
            minutes: pos_integer(),
            serves: [pos_integer()],
            notes: [String.t()]
          }
  end

  defmodule Plan do
    @moduledoc "A built path with its schedule."
    defstruct [:strategy, :total_minutes, :learning_days, :finish_date, steps: [], stretch: []]

    @type t :: %__MODULE__{
            strategy: SkillPath.Planning.Builder.strategy(),
            steps: [Step.t()],
            stretch: [%{skill_id: pos_integer(), level: 1..4}],
            total_minutes: non_neg_integer(),
            learning_days: non_neg_integer(),
            finish_date: Date.t()
          }
  end

  @type strategy :: :fastest | :foundations | :project
  @type schedule :: %{minutes_per_day: pos_integer(), days_per_week: 1..7, today: Date.t()}

  @doc "The strategies, in display order."
  @spec strategies() :: [strategy()]
  def strategies, do: @strategies

  @doc "Builds every strategy's plan."
  @spec build_all([Gap.t()], Tree.t(), schedule(), [String.t()]) :: [Plan.t()]
  def build_all(gaps, tree, schedule, weak_spots \\ []) do
    Enum.map(@strategies, &build(&1, gaps, tree, schedule, weak_spots))
  end

  @doc "Builds one strategy's plan."
  @spec build(strategy(), [Gap.t()], Tree.t(), schedule(), [String.t()]) :: Plan.t()
  def build(strategy, gaps, tree, schedule, weak_spots \\ []) when strategy in @strategies do
    weak_ids = weak_skill_ids(tree, weak_spots)
    {gaps, stretch} = shape(strategy, gaps)

    steps =
      strategy
      |> steps(gaps, tree)
      |> Enum.map(&weigh_weak_spots(&1, weak_ids))

    schedule_plan(%Plan{strategy: strategy, steps: steps, stretch: stretch}, schedule)
  end

  ## Shaping targets per strategy

  defp shape(:fastest, gaps) do
    gaps
    |> Enum.map_reduce([], fn gap, stretch ->
      capped = min(gap.target, max(gap.current + 1, 2))

      if capped < gap.target and gap.reason != :prerequisite,
        do: {%{gap | target: capped}, [%{skill_id: gap.skill.id, level: gap.target} | stretch]},
        else: {gap, stretch}
    end)
    |> then(fn {gaps, stretch} -> {gaps, Enum.reverse(stretch)} end)
  end

  defp shape(:foundations, gaps) do
    deeper =
      Enum.map(gaps, fn
        %Gap{reason: :prerequisite} = gap -> %{gap | target: 2}
        %Gap{skill: %{foundational: true}} = gap -> %{gap | target: max(gap.target, min(gap.target + 1, 3))}
        gap -> gap
      end)

    {deeper, []}
  end

  defp shape(:project, gaps), do: {gaps, []}

  ## Steps per strategy

  defp steps(:fastest, gaps, tree) do
    deps = dependents(gaps, tree)

    gaps
    |> Enum.sort_by(&skill_order(&1, tree, deps))
    |> Enum.flat_map(&level_steps(&1, factor: 0.85))
  end

  defp steps(:foundations, gaps, tree) do
    deps = dependents(gaps, tree)

    gaps
    |> Enum.flat_map(&level_steps(&1, factor: 1.1))
    |> Enum.sort_by(fn step -> {step.to_level, skill_order(step, tree, deps)} end)
  end

  defp steps(:project, gaps, tree) do
    deps = dependents(gaps, tree)

    basics =
      gaps
      |> Enum.sort_by(&skill_order(&1, tree, deps))
      |> Enum.filter(&(&1.current == 0))
      |> Enum.map(&level_step(&1, 1, []))

    projects =
      gaps
      |> Enum.flat_map(&level_steps(%{&1 | current: max(&1.current, 1)}, factor: 0.9))
      |> Enum.group_by(fn step -> {step.to_level, root_id(tree, hd(step.skill_ids))} end)
      |> Enum.sort_by(fn {{level, root}, steps} -> {level, -max_serves(steps), root} end)
      |> Enum.map(fn {_key, steps} -> project_step(steps, tree) end)

    basics ++ projects
  end

  defp level_steps(%Gap{current: current, target: target} = gap, opts) when target > current do
    Enum.map((current + 1)..target//1, &level_step(gap, &1, opts))
  end

  defp level_steps(_gap, _opts), do: []

  defp level_step(%Gap{} = gap, level, opts) do
    transfer? = gap.transfer_from != nil

    %Step{
      title: level_title(gap.skill.name, level),
      kind: :learn,
      skill_ids: [gap.skill.id],
      from_level: level - 1,
      to_level: level,
      minutes: Estimates.level_minutes(gap.skill, level, Keyword.put(opts, :transfer?, transfer?)),
      serves: gap.serves,
      notes: gap_notes(gap, transfer?)
    }
  end

  defp gap_notes(gap, transfer?) do
    Enum.reject(
      [
        transfer? && "Shorter: you know #{gap.transfer_from.name}",
        gap.reason == :prerequisite && "Needed for #{gap.required_by.name}"
      ],
      &(&1 == false)
    )
  end

  defp project_step([single], tree) do
    name = tree.skills[hd(single.skill_ids)].name

    %{
      single
      | title: "Build a small project with #{name} (#{level_name(single.to_level)})",
        kind: :project
    }
  end

  defp project_step(steps, tree) do
    skill_ids = Enum.flat_map(steps, & &1.skill_ids)
    names = Enum.map(skill_ids, &tree.skills[&1].name)
    level = hd(steps).to_level

    %Step{
      title: "Build a project combining #{join_names(names)} (#{level_name(level)})",
      kind: :project,
      skill_ids: skill_ids,
      from_level: level - 1,
      to_level: level,
      minutes: steps |> Enum.map(& &1.minutes) |> Enum.sum() |> Estimates.round_to_five(),
      serves: steps |> Enum.flat_map(& &1.serves) |> Enum.uniq() |> Enum.sort(),
      notes: steps |> Enum.flat_map(& &1.notes) |> Enum.uniq()
    }
  end

  defp level_title(name, 1), do: "#{name}: the basics"
  defp level_title(name, 2), do: "#{name}: get productive"
  defp level_title(name, 3), do: "#{name}: go deep"
  defp level_title(name, 4), do: "#{name}: master it"

  defp level_name(level), do: level |> Level.from_value() |> Level.label() |> String.downcase()

  defp join_names([one]), do: one
  defp join_names(names), do: Enum.join(Enum.drop(names, -1), ", ") <> " and " <> List.last(names)

  # Parents before children; then skills more of the other gaps build on
  # (Elixir before "API" when Phoenix and Ecto are also to learn); then
  # skills that serve more goals; then by name.
  defp skill_order(%Gap{skill: skill, serves: serves}, tree, deps),
    do: {Tree.depth(tree, skill.id), -Map.get(deps, skill.id, 0), -length(serves), skill.name}

  defp skill_order(%Step{skill_ids: [id | _], serves: serves}, tree, deps),
    do: {Tree.depth(tree, id), -Map.get(deps, id, 0), -length(serves), tree.skills[id].name}

  # How many of the other gaps sit under each gap skill in the tree.
  defp dependents(gaps, tree) do
    ids = MapSet.new(gaps, & &1.skill.id)

    gaps
    |> Enum.flat_map(fn gap -> tree |> Tree.ancestors(gap.skill.id) |> Enum.map(& &1.id) end)
    |> Enum.filter(&MapSet.member?(ids, &1))
    |> Enum.frequencies()
  end

  defp root_id(tree, skill_id) do
    case Tree.ancestors(tree, skill_id) do
      [] -> skill_id
      ancestors -> List.last(ancestors).id
    end
  end

  defp max_serves(steps), do: steps |> Enum.map(&length(&1.serves)) |> Enum.max()

  ## Weak spots

  defp weak_skill_ids(tree, weak_spots) do
    names = weak_spots |> Enum.flat_map(&Map.get(@weak_spot_skills, &1, [])) |> MapSet.new()
    for {id, skill} <- tree.skills, MapSet.member?(names, skill.name), into: MapSet.new(), do: id
  end

  defp weigh_weak_spots(step, weak_ids) do
    if Enum.any?(step.skill_ids, &MapSet.member?(weak_ids, &1)) do
      %{
        step
        | minutes: Estimates.round_to_five(step.minutes * @weak_spot_factor),
          notes: step.notes ++ ["Extra practice: one of your weak spots"]
      }
    else
      step
    end
  end

  ## Schedule

  defp schedule_plan(%Plan{steps: steps} = plan, %{minutes_per_day: per_day, days_per_week: per_week, today: today}) do
    total = steps |> Enum.map(& &1.minutes) |> Enum.sum()
    learning_days = ceil(total / per_day)
    calendar_days = ceil(learning_days * 7 / per_week)

    %{plan | total_minutes: total, learning_days: learning_days, finish_date: Date.add(today, calendar_days)}
  end
end
