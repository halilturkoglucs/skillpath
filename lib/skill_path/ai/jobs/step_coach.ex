defmodule SkillPath.AI.Jobs.StepCoach do
  @moduledoc """
  A study plan for one path step (levels as numbers, 0 to 4): a few concrete tasks that fit the time,
  a question to check yourself, and a tip that builds on the learner's home
  stack. The rule-based version gives the same shape from the step's level.
  """
  @behaviour SkillPath.AI.Job

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Job
  alias SkillPath.Profiles.Level

  @type plan :: %{
          summary: String.t(),
          tasks: [%{title: String.t(), minutes: pos_integer()}],
          check: String.t(),
          tip: String.t() | nil
        }

  @impl true
  def name, do: "step_coach"

  @impl true
  def complexity, do: :simple

  @impl true
  def system_prompt do
    "You are a senior developer coaching a colleague through a learning plan. Be concrete: name real " <>
      "exercises, docs sections and small things to build. No links. Plain sentences.\n" <> Job.data_rule()
  end

  @impl true
  def prompt(input) do
    """
    Plan the study for this learning step.
    Step: #{input.title}
    Skills: #{Enum.join(input.skill_names, ", ")}
    From level: #{level(input.from_level)} to level: #{level(input.to_level)}
    Estimated total time: #{input.minutes} minutes, studied in sessions of #{input.minutes_per_day} minutes.
    Learner's home stacks: #{Enum.join(input.home_stacks, ", ")}
    Learner's notes from earlier sessions:
    #{Job.learner_text(Enum.join(input.notes, "\n"), 2_000)}

    Give 3 to 5 tasks in order, each fitting in one or two sessions, a summary of one sentence,
    one question the learner should be able to answer when the step is done, and one tip that
    compares it with their home stack. Keep each task under 300 characters and the tip under 400.
    """
  end

  @impl true
  def schema do
    %{
      "type" => "object",
      "properties" => %{
        "summary" => %{"type" => "string"},
        "tasks" => %{
          "type" => "array",
          "items" => %{
            "type" => "object",
            "properties" => %{"title" => %{"type" => "string"}, "minutes" => %{"type" => "integer"}},
            "required" => ["title", "minutes"]
          }
        },
        "check" => %{"type" => "string"},
        "tip" => %{"type" => "string"}
      },
      "required" => ["summary", "tasks", "check", "tip"]
    }
  end

  @impl true
  def cast(answer, _input) do
    raw = Cast.list(answer["tasks"])

    tasks =
      for task <- raw,
          is_map(task),
          title = Cast.text(task["title"], 400),
          minutes = Cast.int(task["minutes"], 5, 240),
          do: %{title: title, minutes: minutes}

    summary = Cast.text(answer["summary"], 600)
    check = Cast.text(answer["check"], 500)

    cond do
      length(tasks) < 2 ->
        {:error, "fewer than 2 tasks"}

      is_nil(summary) or is_nil(check) ->
        {:error, "summary or check missing"}

      true ->
        {:ok, %{summary: summary, tasks: Enum.take(tasks, 6), check: check, tip: Cast.text(answer["tip"], 600)},
         warnings(raw, tasks)}
    end
  end

  defp warnings(raw, tasks) when length(raw) > length(tasks),
    do: ["#{length(raw) - length(tasks)} task(s) in the answer were incomplete and left out."]

  defp warnings(_raw, _tasks), do: []

  @impl true
  def fallback(input) do
    skills = Enum.join(input.skill_names, ", ")
    session = input.minutes_per_day

    %{
      summary: summary(skills, input.from_level, input.to_level),
      tasks: tasks(input.to_level, skills, session),
      check: check(input.to_level, skills),
      tip: tip(input.home_stacks, skills)
    }
  end

  defp tasks(1, skills, session) do
    [
      %{
        title: "Read the official getting-started guide for #{skills} and take notes on the key ideas.",
        minutes: session
      },
      %{title: "Follow a small tutorial end to end, typing the code yourself.", minutes: session * 2},
      %{title: "Change the tutorial project: add one feature of your own.", minutes: session}
    ]
  end

  defp tasks(2, skills, session) do
    [
      %{title: "Pick a small real task and build it with #{skills}, without a tutorial.", minutes: session * 3},
      %{title: "Write tests for what you built.", minutes: session},
      %{title: "Read how an established open-source project uses #{skills}.", minutes: session}
    ]
  end

  defp tasks(_level, skills, session) do
    [
      %{title: "Study the internals or advanced guides of #{skills}.", minutes: session * 2},
      %{title: "Build something with a hard requirement: performance, failure handling or scale.", minutes: session * 4},
      %{title: "Explain one advanced topic in writing, as if teaching a colleague.", minutes: session}
    ]
  end

  defp check(1, skills), do: "Can you explain what #{skills} is for and set up a small project from scratch?"
  defp check(_level, skills), do: "Could you build and debug a real feature with #{skills} without a tutorial?"

  defp summary(skills, from, to) when from <= 0, do: "Start #{skills} from scratch and reach #{level(to)}."
  defp summary(skills, from, to), do: "Take #{skills} from #{level(from)} to #{level(to)}."

  defp level(value), do: value |> Level.from_value() |> Level.label()

  defp tip([], _skills), do: nil

  defp tip([stack | _], skills),
    do: "Map each new idea in #{skills} to its closest equivalent in #{stack}, and note where they differ."
end
