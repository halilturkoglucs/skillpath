defmodule SkillPath.AI.Jobs.FollowUp do
  @moduledoc """
  Two or three questions to ask a new learner after reading what they
  wrote about themselves, each with optional quick answers. The rule-based
  version asks the same useful questions every time.
  """
  @behaviour SkillPath.AI.Job

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Job

  @type question :: %{text: String.t(), choices: [String.t()]}

  @impl true
  def name, do: "follow_up_questions"

  @impl true
  def complexity, do: :simple

  @impl true
  def system_prompt do
    "You help a developer set up a learning plan. Ask short, friendly questions that change the plan: " <>
      "what they want to achieve, by when, how they like to learn, what they already know. " <>
      "Do not ask what they already told you.\n" <> Job.data_rule()
  end

  @impl true
  def prompt(input) do
    """
    The learner wrote this about themselves:
    #{Job.learner_text(input.about, 4_000)}

    Ask 2 or 3 questions. For each, offer up to 4 short quick answers they can tap (or none for open questions).
    """
  end

  @impl true
  def schema do
    %{
      "type" => "object",
      "properties" => %{
        "questions" => %{
          "type" => "array",
          "items" => %{
            "type" => "object",
            "properties" => %{
              "text" => %{"type" => "string"},
              "choices" => %{"type" => "array", "items" => %{"type" => "string"}}
            },
            "required" => ["text", "choices"]
          }
        }
      },
      "required" => ["questions"]
    }
  end

  @impl true
  def cast(answer, _input) do
    questions =
      for q <- Cast.list(answer["questions"]),
          is_map(q),
          text = Cast.text(q["text"], 200),
          do: %{
            text: text,
            choices: q["choices"] |> Cast.list() |> Enum.map(&Cast.text(&1, 60)) |> Enum.reject(&is_nil/1) |> Enum.take(4)
          }

    if length(questions) in 1..4, do: {:ok, Enum.take(questions, 3)}, else: {:error, "expected 1 to 3 questions"}
  end

  @impl true
  def fallback(_input) do
    [
      %{
        text: "What do you want to be able to do when you finish?",
        choices: ["Get a job in a new stack", "Ship a project", "Grow in my current role"]
      },
      %{text: "How do you learn best?", choices: ["By building things", "Reading first, then building", "Video courses"]},
      %{
        text: "Is there a date you are working towards?",
        choices: ["Within 3 months", "Within 6 months", "No fixed date"]
      }
    ]
  end
end
