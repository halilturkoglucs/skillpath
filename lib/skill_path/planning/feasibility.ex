defmodule SkillPath.Planning.Feasibility do
  @moduledoc """
  Says whether a plan is realistic for the learner's time and deadline, and
  how many minutes a day would make it realistic.

  * With a deadline: a plan that finishes after it is an `:alert`, with the
    daily minutes needed to make it.
  * Without one: a plan longer than a year is a `:warning`, with the daily
    minutes that would finish it in six months.
  * Very long days (over two and a half hours) get a gentle `:warning`.
  * Anything else is `:ok`.
  """
  alias SkillPath.Planning.Builder.Plan

  @long_plan_days 365
  @target_days 182
  @heavy_minutes 150
  # Above this a suggestion is not a fix: move the deadline or drop a goal.
  @max_suggested 180

  @type level :: :ok | :warning | :alert
  @type t :: %{level: level(), message: String.t(), suggested_minutes: pos_integer() | nil}

  @doc "Assesses a plan for a schedule and an optional deadline."
  @spec assess(
          Plan.t(),
          %{:minutes_per_day => pos_integer(), :days_per_week => 1..7, optional(atom()) => any()},
          Date.t() | nil,
          Date.t()
        ) :: t()
  def assess(%Plan{total_minutes: 0}, _schedule, _deadline, _today) do
    %{level: :ok, message: "Nothing to learn yet: add a goal to build a plan.", suggested_minutes: nil}
  end

  def assess(%Plan{} = plan, schedule, deadline, today) do
    days = Date.diff(plan.finish_date, today)

    cond do
      deadline && Date.after?(plan.finish_date, deadline) ->
        needed = minutes_needed(plan.total_minutes, Date.diff(deadline, today), schedule.days_per_week)

        %{
          level: :alert,
          message:
            "This plan finishes #{duration(days)} from now, after your deadline in #{duration(Date.diff(deadline, today))}. " <>
              needed_text(needed),
          suggested_minutes: realistic(needed)
        }

      days > @long_plan_days ->
        needed = minutes_needed(plan.total_minutes, @target_days, schedule.days_per_week)

        %{
          level: :warning,
          message: "At #{schedule.minutes_per_day} min a day this takes #{duration(days)}. " <> six_months_text(needed),
          suggested_minutes: realistic(needed)
        }

      schedule.minutes_per_day > @heavy_minutes ->
        %{
          level: :warning,
          message: "#{schedule.minutes_per_day} min a day is a lot next to work. Plan rest days so you keep going.",
          suggested_minutes: nil
        }

      true ->
        %{level: :ok, message: "Realistic: you finish in about #{duration(days)}.", suggested_minutes: nil}
    end
  end

  defp minutes_needed(_total, calendar_days, _per_week) when calendar_days <= 0, do: nil

  defp minutes_needed(total, calendar_days, per_week) do
    learning_days = max(1, floor(calendar_days * per_week / 7))
    total |> Kernel./(learning_days) |> ceil() |> then(&(ceil(&1 / 5) * 5))
  end

  defp realistic(needed) when is_integer(needed) and needed <= @max_suggested, do: needed
  defp realistic(_needed), do: nil

  defp six_months_text(needed) when needed > @max_suggested,
    do: "Finishing in six months would need #{needed} min a day: drop a goal or plan for longer."

  defp six_months_text(needed), do: "About #{needed} min a day would finish in six months, or drop a goal to shorten it."

  defp needed_text(nil), do: "The deadline has passed; pick a new one."

  defp needed_text(needed) when needed > @max_suggested,
    do: "Even #{needed} min a day would not make it: move the deadline or drop a goal."

  defp needed_text(needed), do: "About #{needed} min a day would make it, or drop a goal."

  defp duration(days) when days < 14, do: "#{max(days, 0)} days"
  defp duration(days) when days < 61, do: "#{round(days / 7)} weeks"
  defp duration(days) when days < 730, do: "#{round(days / 30.4)} months"
  defp duration(days), do: "#{Float.round(days / 365, 1)} years"
end
