defmodule SkillPath.Planning.Recommender do
  @moduledoc """
  Picks which of the three plans to recommend, and says why.

  Rules, in order:

  1. With a deadline, a plan that finishes in time beats one that does not.
  2. A strong preference decides: learning by building picks `:project`,
     deep foundations picks `:foundations`, the fastest route picks `:fastest`.
  3. Otherwise short daily sessions (30 minutes or less) pick `:fastest`, and
     longer ones pick `:project`.
  """
  alias SkillPath.Planning.Builder.Plan

  @strong 65
  @weak 35

  @type recommendation :: %{strategy: atom(), reason: String.t()}

  @doc "Recommends one of the plans."
  @spec recommend([Plan.t()], map(), keyword()) :: recommendation()
  def recommend(plans, preferences, opts) do
    deadline = Keyword.get(opts, :deadline)
    minutes_per_day = Keyword.fetch!(opts, :minutes_per_day)
    by_strategy = Map.new(plans, &{&1.strategy, &1})
    in_time = if deadline, do: Enum.filter(plans, &(Date.compare(&1.finish_date, deadline) != :gt)), else: plans

    cond do
      deadline && in_time == [] ->
        %{strategy: :fastest, reason: "No plan meets your deadline; this one gets closest. Consider more time a day."}

      deadline && length(in_time) < length(plans) ->
        pick_within(in_time, preferences, "it finishes before your deadline")

      true ->
        by_preference(by_strategy, preferences, minutes_per_day)
    end
  end

  defp pick_within([only], _preferences, why), do: %{strategy: only.strategy, reason: "Only this plan #{tail(why)}."}

  defp pick_within(plans, preferences, why) do
    strategies = Enum.map(plans, & &1.strategy)
    preferred = preferred(preferences)

    strategy = if preferred in strategies, do: preferred, else: hd(strategies)
    %{strategy: strategy, reason: "Fits your preferences and #{why}."}
  end

  defp by_preference(_by_strategy, preferences, minutes_per_day) do
    case preferred(preferences) do
      :project ->
        %{strategy: :project, reason: "You learn best by building."}

      :foundations ->
        %{strategy: :foundations, reason: "You asked for deep foundations."}

      :fastest ->
        %{strategy: :fastest, reason: "You want the fastest route."}

      nil when minutes_per_day <= 30 ->
        %{strategy: :fastest, reason: "Short daily sessions suit one focused skill at a time."}

      nil ->
        %{strategy: :project, reason: "Longer sessions leave room to build while you learn."}
    end
  end

  defp preferred(%{hands_on: hands_on}) when hands_on >= @strong, do: :project
  defp preferred(%{depth: depth}) when depth >= @strong, do: :foundations
  defp preferred(%{depth: depth}) when depth <= @weak, do: :fastest
  defp preferred(_preferences), do: nil

  defp tail("it " <> rest), do: rest
end
