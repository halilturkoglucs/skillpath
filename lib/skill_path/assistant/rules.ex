defmodule SkillPath.Assistant.Rules do
  @moduledoc """
  The assistant without AI: reads short commands such as "add Rust as
  advanced", "45 minutes a day", "I don't need OTP" or "pause", several
  per sentence. Returns the same raw actions the AI returns, so both go
  through `SkillPath.Assistant.resolve/3`. What it can't read comes back
  as an `"unknown"` action, which resolve turns into a note.
  """

  @level ~S"(?:\s+(?:as|at)\s+(?:an?\s+)?(beginner|intermediate|advanced|expert)(?:\s+level)?)?"

  @patterns [
    {~r/^(?:please\s+)?pause\b/, :pause},
    {~r/^(?:please\s+)?(?:resume|unpause|continue)\b/, :resume},
    {~r/\b(?:re-?plan|update\s+(?:my\s+|the\s+)?path|rebuild\s+(?:my\s+|the\s+)?path)\b/, :replan},
    {~r/^(\d{1,3})\s*(?:min|mins|minutes)\s*(?:a|per|each)\s*day$/, :minutes},
    {~r/^(\d)\s*days?\s*(?:a|per|each)\s*week$/, :days},
    {~r/^add\s+(?:a\s+)?(?:new\s+)?goal:?\s+(.+)$/, :add_goal},
    {~r/^(?:i\s+)?(?:already\s+)?know\s+(.+?)#{@level}$/, :known},
    {~r/^(?:i\s+)?(?:don't|dont|do not)\s+need\s+(.+)$/, :skip},
    {~r/^skip\s+(.+)$/, :skip},
    {~r/^(?:remove|delete|drop)\s+(.+)$/, :remove},
    {~r/^(?:add|learn)\s+(.+?)#{@level}$/, :add}
  ]

  @doc "Raw actions read from `text`, for the tab `section`."
  @spec parse(String.t(), atom()) :: [map()]
  def parse(text, section) do
    text
    |> String.downcase()
    |> String.split(~r/[,;\n]|\band\b|\bthen\b|\.(?=\s|$)/)
    |> Enum.map(&clause/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(&read(&1, section))
  end

  defp clause(text), do: text |> String.trim() |> String.trim_trailing(".") |> String.trim()

  defp read(text, section) do
    Enum.find_value(@patterns, %{"kind" => "unknown", "text" => text}, fn {regex, kind} ->
      case Regex.run(regex, text, capture: :all_but_first) do
        nil -> nil
        captures -> action(kind, captures, section)
      end
    end)
  end

  defp action(:pause, _captures, _section), do: %{"kind" => "pause"}
  defp action(:resume, _captures, _section), do: %{"kind" => "resume"}
  defp action(:replan, _captures, _section), do: %{"kind" => "replan"}
  defp action(:minutes, [n], _section), do: %{"kind" => "set_time", "minutes_per_day" => String.to_integer(n)}
  defp action(:days, [n], _section), do: %{"kind" => "set_time", "days_per_week" => String.to_integer(n)}
  defp action(:add_goal, [title], _section), do: %{"kind" => "add_goal", "title" => title}
  defp action(:known, captures, _section), do: skill_action("add_skill", captures, "intermediate")
  defp action(:skip, [name], _section), do: %{"kind" => "skip_gap", "skill" => name}
  defp action(:remove, [name], :goals), do: %{"kind" => "remove_target", "skill" => name}
  defp action(:remove, [name], :gaps), do: %{"kind" => "skip_gap", "skill" => name}
  defp action(:remove, [name], _section), do: %{"kind" => "remove_skill", "skill" => name}
  defp action(:add, captures, :goals), do: skill_action("add_target", captures, "intermediate")
  defp action(:add, captures, :gaps), do: skill_action("learn_extra", captures, "intermediate")
  defp action(:add, captures, _section), do: skill_action("add_skill", captures, "beginner")

  defp skill_action(kind, [name], default), do: skill_action(kind, [name, ""], default)

  defp skill_action(kind, [name, level], default),
    do: %{"kind" => kind, "skill" => name, "level" => if(level == "", do: default, else: level)}
end
