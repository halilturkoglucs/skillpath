defmodule SkillPath.AI.Jobs.PathAdvice do
  @moduledoc """
  Explains where a learning path stands and what to do next: when the
  learner is behind or ahead, paused, or their goals changed so the path
  no longer fits. Each piece of advice has a kind the page can act on
  (update the path, resume) or that stays as text (more time, keep going).

  The rule-based version reads the same facts: path changes first, then
  pace.
  """
  @behaviour SkillPath.AI.Job

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Job
  alias SkillPath.Planning.PathDiff
  alias SkillPath.Planning.Progress

  @kinds %{
    "replan" => :replan,
    "resume" => :resume,
    "more_time" => :more_time,
    "less_time" => :less_time,
    "keep_going" => :keep_going
  }

  @type action :: %{text: String.t(), kind: :replan | :resume | :more_time | :less_time | :keep_going}
  @type t :: %{summary: String.t(), actions: [action()]}

  @doc "The facts the advice is based on, from a path's progress and its pending changes."
  @spec input(Progress.t(), PathDiff.t(), map()) :: map()
  def input(%Progress{} = progress, %PathDiff{} = diff, profile) do
    %{
      status: progress.drift.status,
      message: progress.drift.message,
      pace: progress.pace,
      added: Enum.map(diff.added, & &1.title),
      removed: Enum.map(diff.removed, & &1.title),
      steps_left: progress.total - progress.finished,
      remaining_minutes: progress.remaining_minutes,
      minutes_per_day: profile.minutes_per_day,
      days_per_week: profile.days_per_week,
      finish_date: progress.finish_date
    }
  end

  @impl true
  def name, do: "path_advice"

  @impl true
  def complexity, do: :simple

  @impl true
  def system_prompt do
    "You coach a developer through a learning path. Be brief, concrete and kind. Use only the facts given. " <>
      "Each action has a kind: replan (update the path to the changed goals), resume (a paused path), " <>
      "more_time or less_time (daily minutes), keep_going.\n" <> Job.data_rule()
  end

  @impl true
  def prompt(input) do
    """
    Status: #{input.status}. #{input.message}
    Pace: #{pace_text(input.pace)}
    Steps left: #{input.steps_left}, about #{hours_text(input.remaining_minutes)} of study, at #{input.minutes_per_day} min a day, #{input.days_per_week} days a week; expected finish #{date_text(input.finish_date)}.
    Steps a re-plan would add (titles written from the learner's goals):
    #{Job.learner_text(Enum.join(input.added, "\n"), 1_500)}
    Steps it would remove:
    #{Job.learner_text(Enum.join(input.removed, "\n"), 1_500)}

    Write a one or two sentence summary and one to three actions. Quote times and dates as written above.
    """
  end

  @impl true
  def schema do
    %{
      "type" => "object",
      "properties" => %{
        "summary" => %{"type" => "string"},
        "actions" => %{
          "type" => "array",
          "items" => %{
            "type" => "object",
            "properties" => %{
              "text" => %{"type" => "string"},
              "kind" => %{"type" => "string", "enum" => Map.keys(@kinds)}
            },
            "required" => ["text", "kind"]
          }
        }
      },
      "required" => ["summary", "actions"]
    }
  end

  @impl true
  def cast(answer, _input) do
    raw = Cast.list(answer["actions"])

    actions =
      for %{} = action <- raw,
          kind = @kinds[action["kind"]],
          text = Cast.text(action["text"], 200),
          do: %{text: text, kind: kind}

    case {Cast.text(answer["summary"], 400), Enum.take(actions, 3)} do
      {nil, _actions} -> {:error, "no summary"}
      {_summary, []} -> {:error, "no usable actions"}
      {summary, actions} -> {:ok, %{summary: summary, actions: actions}, dropped(raw, actions)}
    end
  end

  defp dropped(raw, kept) when length(raw) > length(kept),
    do: ["Left out #{length(raw) - length(kept)} suggestion(s) the page can't act on."]

  defp dropped(_raw, _kept), do: []

  @impl true
  def fallback(input) do
    changes = change_advice(input)
    pace = pace_advice(input)
    summary = Enum.map_join(changes ++ pace, " ", & &1.summary)
    %{summary: summary, actions: Enum.map(changes ++ pace, &Map.delete(&1, :summary))}
  end

  defp change_advice(%{added: [], removed: []}), do: []

  defp change_advice(input) do
    summary =
      "Your goals or skills changed: #{count(length(input.added), "new step")} and " <>
        "#{count(length(input.removed), "step")} no longer needed."

    [%{summary: summary, kind: :replan, text: "Update the path. Finished steps are kept."}]
  end

  defp pace_advice(%{status: :paused} = input),
    do: [%{summary: input.message, kind: :resume, text: "Resume when you're ready; the dates move with the pause."}]

  defp pace_advice(%{status: :behind} = input) do
    [
      %{
        summary: "You're behind schedule. #{input.message}",
        kind: :more_time,
        text: "Add 10 to 15 minutes a day for a couple of weeks, or accept the later finish date."
      }
    ]
  end

  defp pace_advice(%{status: :ahead} = input),
    do: [%{summary: "You're ahead. #{input.message}", kind: :keep_going, text: "Keep going, or take a step further."}]

  defp pace_advice(%{added: [], removed: []} = input),
    do: [%{summary: input.message, kind: :keep_going, text: "Keep going at your current pace."}]

  defp pace_advice(_input), do: []

  defp count(1, noun), do: "1 #{noun}"
  defp count(n, noun), do: "#{n} #{noun}s"

  defp hours_text(minutes) when minutes < 90, do: "#{minutes} minutes"
  defp hours_text(minutes), do: "#{round(minutes / 60)} hours"

  defp date_text(nil), do: "unknown"
  defp date_text(date), do: Calendar.strftime(date, "%-d %B %Y")

  defp pace_text(nil), do: "not known yet"
  defp pace_text(pace), do: "steps take #{round(pace * 100)}% of their estimate"
end
