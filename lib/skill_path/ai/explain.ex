defmodule SkillPath.AI.Explain do
  @moduledoc """
  Plain-language versions of AI errors, each with what the learner can do
  next. The runner's raw reasons stay in the AI log for debugging.
  """

  @type t :: %{text: String.t(), action: String.t() | nil}

  @doc "What went wrong, in plain words, and what to do about it."
  @spec error(String.t() | nil) :: t()
  def error(nil), do: %{text: "The AI did not answer.", action: nil}

  def error("the claude CLI is not installed"),
    do: %{text: "Claude isn't set up on this computer.", action: "Install Claude Code and sign in, then try again."}

  def error(reason) when reason in ["Ollama is not running", "Ollama could not be reached"],
    do: %{text: "The local model (Ollama) isn't running.", action: "Start the Ollama app, then try again."}

  def error("model " <> _rest), do: %{text: "The local model isn't downloaded.", action: "Run `ollama pull gpt-oss:20b`."}
  def error("spending cap reached"), do: %{text: "This request hit its spending cap.", action: "Try again later."}

  def error("chaos switch" <> _rest),
    do: %{text: "The chaos switch is forcing AI failures.", action: "Turn chaos off on the AI page to use the AI again."}

  def error("AI is switched off"), do: %{text: "AI features are turned off.", action: "Turn them on from the AI page."}

  def error("timed out"),
    do: %{text: "The AI took too long to answer.", action: "Try again; it is often faster the second time."}

  def error("the answer was not the JSON asked for"),
    do: %{text: "The AI's answer came back garbled.", action: "Try again; answers vary from run to run."}

  def error("answer rejected: " <> _rest),
    do: %{text: "The AI's answer didn't fit what we need.", action: "Try again; answers vary from run to run."}

  def error(_other), do: %{text: "The AI couldn't be reached.", action: "Try again in a moment."}
end
