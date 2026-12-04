defmodule SkillPath.Planning.RecommenderTest do
  use ExUnit.Case, async: true

  alias SkillPath.Planning.Builder.Plan
  alias SkillPath.Planning.Recommender

  @plans [
    %Plan{strategy: :fastest, finish_date: ~D[2027-03-01]},
    %Plan{strategy: :foundations, finish_date: ~D[2027-09-01]},
    %Plan{strategy: :project, finish_date: ~D[2027-05-01]}
  ]
  @neutral %{depth: 50, hands_on: 50}

  defp recommend(prefs, opts), do: Recommender.recommend(@plans, prefs, Keyword.put_new(opts, :minutes_per_day, 20))

  test "a strong preference decides" do
    assert %{strategy: :project} = recommend(%{depth: 50, hands_on: 80}, [])
    assert %{strategy: :foundations} = recommend(%{depth: 80, hands_on: 50}, [])
    assert %{strategy: :fastest} = recommend(%{depth: 20, hands_on: 50}, [])
  end

  test "without a strong preference, session length decides" do
    assert %{strategy: :fastest, reason: reason} = recommend(@neutral, minutes_per_day: 20)
    assert reason =~ "Short daily sessions"
    assert %{strategy: :project} = recommend(@neutral, minutes_per_day: 60)
  end

  test "a deadline rules out plans that finish late" do
    assert %{strategy: :project, reason: reason} =
             recommend(%{depth: 80, hands_on: 80}, deadline: ~D[2027-06-01])

    assert reason =~ "deadline"
    assert %{strategy: :fastest, reason: "Only this plan" <> _} = recommend(@neutral, deadline: ~D[2027-04-01])
  end

  test "when no plan meets the deadline, the fastest is recommended with a warning" do
    assert %{strategy: :fastest, reason: "No plan meets your deadline" <> _} =
             recommend(@neutral, deadline: ~D[2027-01-01])
  end
end
