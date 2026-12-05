defmodule SkillPath.Planning.Progress do
  @moduledoc """
  Where the learner stands on a path, from its steps and the calendar. Pure.

  * **Done and next:** steps done or already known, and the first step left.
  * **Pace:** time the learner logged against the estimate for the same
    steps. At 1.5 steps take half again as long, so what is left is scaled
    the same way. The pace trusts the evidence in proportion: until 10 h of
    estimated work is timed it moves only part of the way from 1, so one
    quick step cannot halve the rest of the path; it stays between 0.5 and 2.
  * **Drift:** minutes finished compared with the minutes the schedule
    expected since the start date, not counting days the path was paused.
    More than three sessions either way is behind or ahead; anything closer
    is on track.
  * **Partial credit:** time logged on a step not yet finished counts, up
    to that step's estimate.
  * **Studied:** the time the learner actually spent: logged sessions, or
    the time they gave when marking a step done if that is more. Progress
    and drift count estimates instead, so a step finished fast still counts
    in full.
  """
  alias SkillPath.Planning.PathStep

  @drift_sessions 3
  @min_pace 0.5
  @max_pace 2.0
  # Minutes of timed estimate at which the measured pace counts in full.
  @full_evidence 600

  defstruct [
    :total,
    :finished,
    :next_step,
    :done_minutes,
    :studied_minutes,
    :remaining_minutes,
    :pace,
    :drift,
    :finish_date,
    :percent
  ]

  @type drift :: %{
          status: :not_started | :on_track | :behind | :ahead | :paused,
          sessions: integer(),
          message: String.t()
        }
  @type dates :: %{
          :started_on => Date.t(),
          optional(:paused_on) => Date.t() | nil,
          optional(:paused_days) => non_neg_integer(),
          optional(atom()) => any()
        }
  @type t :: %__MODULE__{
          total: non_neg_integer(),
          finished: non_neg_integer(),
          next_step: PathStep.t() | nil,
          done_minutes: non_neg_integer(),
          studied_minutes: non_neg_integer(),
          remaining_minutes: non_neg_integer(),
          pace: float() | nil,
          drift: drift(),
          finish_date: Date.t() | nil,
          percent: 0..100
        }

  @doc """
  Progress for steps ordered by position, at the learner's current daily
  minutes and days per week.
  """
  @spec summarize(
          [PathStep.t()],
          dates(),
          %{:minutes_per_day => pos_integer(), :days_per_week => 1..7, optional(atom()) => any()},
          Date.t()
        ) :: t()
  def summarize(steps, dates, schedule, today) do
    {finished, todo} = Enum.split_with(steps, &(&1.status in [:done, :skipped]))
    logged = todo |> Enum.map(&min(&1.logged_minutes || 0, &1.minutes)) |> Enum.sum()
    done_minutes = sum_minutes(finished) + logged
    estimated_left = sum_minutes(todo) - logged
    pace = pace(finished)
    remaining = round(estimated_left * (pace || 1.0))

    %__MODULE__{
      total: length(steps),
      finished: length(finished),
      next_step: List.first(todo),
      done_minutes: done_minutes,
      studied_minutes: steps |> Enum.map(&studied/1) |> Enum.sum(),
      remaining_minutes: remaining,
      pace: pace,
      drift: drift(done_minutes, dates, schedule, today, todo == []),
      finish_date: if(todo != [], do: finish_date(remaining, schedule, today)),
      percent: percent(done_minutes, done_minutes + estimated_left)
    }
  end

  @doc "Learning days between two dates for a number of learning days a week."
  @spec learning_days(Date.t(), Date.t(), 1..7) :: non_neg_integer()
  def learning_days(from, to, days_per_week), do: max(0, floor(Date.diff(to, from) * days_per_week / 7))

  defp sum_minutes(steps), do: steps |> Enum.map(& &1.minutes) |> Enum.sum()

  defp studied(%PathStep{status: :done, actual_minutes: actual, logged_minutes: logged}),
    do: max(actual || 0, logged || 0)

  defp studied(%PathStep{logged_minutes: logged}), do: logged || 0

  # Only steps the learner did and timed count: "already knew it" says
  # nothing about their speed.
  defp pace(finished) do
    timed = Enum.filter(finished, &(&1.status == :done and is_integer(&1.actual_minutes)))

    case sum_minutes(timed) do
      0 ->
        nil

      estimated ->
        actual = timed |> Enum.map(& &1.actual_minutes) |> Enum.sum()
        weight = min(1.0, estimated / @full_evidence)
        clamp(1 + (actual / estimated - 1) * weight)
    end
  end

  defp clamp(value) do
    value |> max(@min_pace) |> min(@max_pace) |> Float.round(2)
  end

  defp drift(_done, _started_on, _schedule, _today, true = _all_done),
    do: %{status: :on_track, sessions: 0, message: "Path complete. Well done."}

  defp drift(_done, %{paused_on: %Date{} = paused_on}, _schedule, _today, _all_done) do
    %{
      status: :paused,
      sessions: 0,
      message: "Paused since #{Calendar.strftime(paused_on, "%d %b")}. Your schedule waits until you resume."
    }
  end

  defp drift(done_minutes, dates, schedule, today, _all_done) do
    paused = floor(Map.get(dates, :paused_days, 0) * schedule.days_per_week / 7)
    days = max(learning_days(dates.started_on, today, schedule.days_per_week) - paused, 0)
    expected = days * schedule.minutes_per_day
    sessions = round((done_minutes - expected) / schedule.minutes_per_day)

    cond do
      expected == 0 and done_minutes == 0 ->
        %{status: :not_started, sessions: 0, message: "Your first session is today."}

      sessions < -@drift_sessions ->
        %{
          status: :behind,
          sessions: sessions,
          message: "About #{-sessions} sessions behind your schedule. The finish date has moved; re-plan or add time."
        }

      sessions > @drift_sessions ->
        %{status: :ahead, sessions: sessions, message: "About #{sessions} sessions ahead of your schedule."}

      true ->
        %{status: :on_track, sessions: sessions, message: "On track with your schedule."}
    end
  end

  defp finish_date(remaining, schedule, today) do
    sessions = ceil(remaining / schedule.minutes_per_day)
    Date.add(today, ceil(sessions * 7 / schedule.days_per_week))
  end

  defp percent(_done, 0), do: 100
  defp percent(done, total), do: floor(done * 100 / total)

  @doc """
  What is left of one step: minutes at the learner's pace (logged time taken
  off the estimate first) and how many sessions that is.
  """
  @spec step_left(PathStep.t(), float() | nil, pos_integer()) :: %{
          minutes: non_neg_integer(),
          sessions: non_neg_integer(),
          percent: 0..100
        }
  def step_left(%PathStep{minutes: estimate, logged_minutes: logged}, pace, minutes_per_day) do
    logged = logged || 0
    left = round(max(estimate - logged, 0) * (pace || 1.0))

    %{
      minutes: left,
      sessions: ceil(left / minutes_per_day),
      percent: min(floor(logged * 100 / estimate), 100)
    }
  end
end
