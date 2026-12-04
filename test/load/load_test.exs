defmodule SkillPath.LoadTest do
  @moduledoc """
  Load scenarios. Excluded from `mix test`; run them with `mix test.load`.

  Each scenario has a time budget far above what a laptop needs, so it
  fails on a complexity regression (an O(n²) step on a large catalog), not
  on a slow machine. Scaling checks double the input and expect the time to
  roughly double, not quadruple.
  """
  use SkillPathWeb.ConnCase, async: false

  alias SkillPath.AI
  alias SkillPath.AI.FakeProvider
  alias SkillPath.AI.Jobs.FollowUp
  alias SkillPath.AI.Settings
  alias SkillPath.Catalog
  alias SkillPath.Catalog.Skill
  alias SkillPath.Catalog.Tree
  alias SkillPath.Planning.Builder
  alias SkillPath.Planning.Gaps
  alias SkillPath.Profiles

  @moduletag :load
  @moduletag timeout: 300_000

  # A catalog of `n` skills, ten children per parent, so the height is log10(n).
  defp catalog(n) do
    for id <- 1..n do
      %Skill{
        id: id,
        name: "Skill #{id}",
        aliases: ["alias #{id}"],
        parent_id: if(id > 1, do: div(id - 2, 10) + 1),
        foundational: id <= 11
      }
    end
  end

  defp learner(n) do
    levels = for id <- 1..n//7, into: %{}, do: {id, :intermediate}
    targets = for id <- 3..n//5, do: %{skill_id: id, level: :advanced, serves: [1]}
    {levels, targets}
  end

  # Best of three runs, in milliseconds, to cut noise.
  defp time_ms(fun) do
    1..3 |> Enum.map(fn _ -> fun |> :timer.tc() |> elem(0) end) |> Enum.min() |> Kernel./(1000)
  end

  defp full_analysis(skills) do
    tree = Tree.new(skills)
    {levels, targets} = learner(length(skills))
    result = Gaps.compute(tree, levels, targets)
    Gaps.grouped(result, tree)
    for gap <- Enum.take(result.gaps, 200), do: Gaps.context(result, tree, gap.skill.id)
    Builder.build_all(result.gaps, tree, %{minutes_per_day: 30, days_per_week: 5, today: ~D[2026-12-04]})
    result
  end

  test "gap analysis and three plans on a 10,000-skill catalog stay fast and scale linearly" do
    small = time_ms(fn -> full_analysis(catalog(5_000)) end)
    large = time_ms(fn -> full_analysis(catalog(10_000)) end)
    IO.puts("\n  analysis + plans: 5k skills #{small} ms, 10k skills #{large} ms")

    assert large < 5_000
    assert large / max(small, 1) < 3.0, "doubling the catalog grew the time #{Float.round(large / small, 1)}x"
    assert length(full_analysis(catalog(10_000)).gaps) > 1_000
  end

  test "matching 10,000 names against a 10,000-skill catalog uses the index" do
    skills = catalog(10_000)
    names = for id <- 1..10_000, do: if(rem(id, 2) == 0, do: "ALIAS #{id}", else: " skill #{id} ")

    indexed =
      time_ms(fn ->
        index = Catalog.name_index(skills)
        Enum.each(names, &Catalog.lookup(index, &1))
      end)

    scanned = time_ms(fn -> Enum.each(Enum.take(names, 500), &Catalog.match_name(skills, &1)) end)
    IO.puts("  name matching: 10k with index #{indexed} ms; 500 by scanning #{scanned} ms")

    assert indexed < 2_000
    index = Catalog.name_index(skills)
    assert Enum.all?(names, &match?(%Skill{}, Catalog.lookup(index, &1)))
  end

  test "seeding order for a 20,000-deep parent chain is linear" do
    chain = for id <- 1..20_000, do: %{id: id, parent_id: if(id > 1, do: id - 1)}
    shuffled = Enum.shuffle(chain)
    ms = time_ms(fn -> Catalog.parents_first(shuffled) end)
    IO.puts("  parents first, 20k chain: #{ms} ms")
    assert ms < 1_000
  end

  test "50 AI requests at once, each failing once then answering, all finish and are logged" do
    answer = %{"questions" => [%{"text" => "What will you build?", "choices" => ["An API"]}]}
    script = {:script, %{1 => {:error, {:transient, "timed out"}}, 2 => {:ok, answer}}}

    results =
      1..50
      |> Task.async_stream(
        fn i ->
          AI.run(FollowUp, %{about: "Learner #{i} writes TypeScript."},
            routes: [{FakeProvider, script}],
            settings: %Settings{enabled: true, chaos: "off"},
            sleep: fn _ms -> :ok end
          )
        end,
        max_concurrency: 50,
        timeout: 30_000
      )
      |> Enum.map(fn {:ok, result} -> result end)

    assert length(results) == 50
    assert Enum.all?(results, &(&1.source == :ai and length(&1.run.attempts) == 2))
    assert length(AI.recent_runs(100)) == 50
  end

  test "30 learners opening their gap and path pages at once" do
    Catalog.seed!()

    profiles =
      for i <- 1..30 do
        {:ok, profile} = Profiles.create_profile(%{name: "Learner #{i}", years_experience: 3})

        {:ok, profile} =
          Profiles.apply_onboarding(profile, %{basics: %{}, skills: [], custom: [], goal: %{template: "elixir_backend"}})

        profile
      end

    # Plain HTTP requests run the same mount and render a first visit does,
    # and, unlike the LiveView test helpers, they can run in parallel.
    {micros, pages} =
      :timer.tc(fn ->
        profiles
        |> Task.async_stream(
          fn profile ->
            gaps = build_conn() |> get(~p"/profiles/#{profile}?tab=gaps") |> html_response(200)
            path = build_conn() |> get(~p"/profiles/#{profile}?tab=path") |> html_response(200)
            gaps =~ ~s(id="gap-table") and path =~ ~s(id="plan-options")
          end,
          max_concurrency: 30,
          timeout: 60_000
        )
        |> Enum.map(fn {:ok, ok?} -> ok? end)
      end)

    IO.puts("  30 learners x 2 pages: #{div(micros, 1000)} ms")
    assert Enum.all?(pages)
    assert micros < 30_000_000
  end
end
