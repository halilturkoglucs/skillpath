defmodule SkillPath.AI.Jobs.Command do
  @moduledoc """
  Reads what the learner typed into a tab's assistant box and proposes
  changes from that tab's short list of actions (see `SkillPath.Assistant`).
  The answer is data only: actions are resolved against the catalog and
  this profile, and nothing changes until the learner applies them. The
  rule-based version reads the same commands with
  `SkillPath.Assistant.Rules`.
  """
  @behaviour SkillPath.AI.Job

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Job
  alias SkillPath.Assistant
  alias SkillPath.Assistant.Rules
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.Level

  @fields %{
    "add_skill" => "skill, level (they already know it, or know it better now)",
    "remove_skill" => "skill",
    "set_time" => "minutes_per_day (10-480) and/or days_per_week (1-7)",
    "add_goal" => "template (one of the keys below) or title",
    "add_target" => "goal (title words), skill, level",
    "remove_target" => "goal (title words), skill",
    "skip_gap" => "skill (they don't need to learn it; not for skills they already know)",
    "learn_extra" => "skill, level (learn it on top of the goals)",
    "replan" => "nothing (rebuild the path for the current goals)",
    "pause" => "nothing",
    "resume" => "nothing"
  }

  @doc "The job's input for a tab, the learner's text (cut to the cap) and `Assistant.context/1`."
  @spec input(Assistant.section(), String.t(), Assistant.context()) :: map()
  def input(section, text, context),
    do: %{section: section, text: String.slice(String.trim(text), 0, Assistant.max_text()), context: context}

  @impl true
  def name, do: "assistant_command"

  @impl true
  def complexity, do: :simple

  @impl true
  def system_prompt do
    "You turn a learner's request into changes to their learning profile. Use only the actions listed, " <>
      "only exact skill names from their profile or well-known technologies, and at most 6 actions. " <>
      "If the request is unclear or not possible with these actions, return no actions and a short message " <>
      "saying what you need or what they can do instead. Nothing changes until the learner confirms, so the " <>
      "message describes what you propose (\"I suggest…\"), never says a change is done. Keep the message to " <>
      "one or two short sentences.\n" <> Job.data_rule()
  end

  @impl true
  def prompt(%{section: section, text: text, context: %{profile: profile, path: path, gaps: gaps}}) do
    """
    Tab: #{section}. Actions allowed here (kind: fields):
    #{Enum.map_join(Assistant.allowed(section), "\n", &"- #{&1}: #{@fields[&1]}")}
    Levels: beginner, intermediate, advanced, expert.

    Their skills: #{skills_text(profile)}
    Their open goals: #{goals_text(profile)}
    Skills still to learn (their gaps): #{if gaps == [], do: "none", else: Enum.join(gaps, ", ")}
    Ready-made goal keys: #{Enum.map_join(GoalTemplates.all(), ", ", &"#{&1.key} (#{&1.title})")}
    Time: #{profile.minutes_per_day} min a day, #{profile.days_per_week} days a week. Path: #{path_text(path)}.

    The learner asks:
    #{Job.learner_text(text, Assistant.max_text())}
    """
  end

  @impl true
  def schema do
    action = %{
      "type" => "object",
      "properties" => %{
        "kind" => %{"type" => "string", "enum" => Map.keys(@fields)},
        "skill" => %{"type" => "string"},
        "level" => %{"type" => "string"},
        "goal" => %{"type" => "string"},
        "title" => %{"type" => "string"},
        "template" => %{"type" => "string"},
        "minutes_per_day" => %{"type" => "integer"},
        "days_per_week" => %{"type" => "integer"}
      },
      "required" => ["kind"]
    }

    %{
      "type" => "object",
      "properties" => %{"message" => %{"type" => "string"}, "actions" => %{"type" => "array", "items" => action}},
      "required" => ["actions"]
    }
  end

  @impl true
  def cast(answer, input) do
    proposal = Assistant.resolve(Cast.list(answer["actions"]), input.section, input.context)
    message = answer["message"] |> Cast.text(400) |> whole_sentences(300)

    case {proposal.actions, message} do
      {[], nil} -> {:error, "no usable actions"}
      _usable -> {:ok, Map.put(proposal, :message, message)}
    end
  end

  @impl true
  def fallback(input) do
    input.text
    |> Rules.parse(input.section)
    |> Assistant.resolve(input.section, input.context)
    |> Map.put(:message, nil)
  end

  # Cuts a long message at the last full sentence within `max`, never mid-word.
  defp whole_sentences(nil, _max), do: nil
  defp whole_sentences(text, max) when byte_size(text) <= max, do: text

  defp whole_sentences(text, max) do
    head = String.slice(text, 0, max)

    case Regex.run(~r/^.*[.!?](?=\s|$)/s, head) do
      [sentences] -> sentences
      nil -> String.replace(head, ~r/\s+\S*$/, "") <> "…"
    end
  end

  defp skills_text(%{skills: []}), do: "none yet"
  defp skills_text(%{skills: skills}), do: Enum.map_join(skills, ", ", &"#{&1.skill.name} (#{Level.label(&1.level)})")

  defp goals_text(profile) do
    case Enum.filter(profile.goals, &is_nil(&1.completed_on)) do
      [] -> "none"
      goals -> Enum.map_join(goals, "; ", & &1.title)
    end
  end

  defp path_text(nil), do: "not started"
  defp path_text(%{paused_on: %Date{}}), do: "paused"
  defp path_text(_path), do: "active"
end
