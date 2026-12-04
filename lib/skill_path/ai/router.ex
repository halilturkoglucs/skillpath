defmodule SkillPath.AI.Router do
  @moduledoc """
  Which providers a job tries, in order, by how hard the job is (decision
  D8). Simple jobs start on the small local model, then Claude Haiku, then
  Sonnet. Complex jobs start on Sonnet, then Opus, then the local model.
  The rule-based answer comes after the whole chain.

  The routes can be replaced in config (tests use a fake provider).
  """
  alias SkillPath.AI.Providers.ClaudeCLI
  alias SkillPath.AI.Providers.Ollama

  @type route :: [{module(), term()}]

  @doc "The providers to try for a job of this complexity."
  @spec route(:simple | :complex) :: route()
  def route(complexity) do
    case Application.get_env(:skill_path, __MODULE__, [])[:routes] do
      %{^complexity => route} -> route
      _default -> default(complexity)
    end
  end

  defp default(:simple), do: [{Ollama, ollama_model()}, {ClaudeCLI, "haiku"}, {ClaudeCLI, "sonnet"}]
  defp default(:complex), do: [{ClaudeCLI, "sonnet"}, {ClaudeCLI, "opus"}, {Ollama, ollama_model()}]

  defp ollama_model, do: Application.get_env(:skill_path, __MODULE__, [])[:ollama_model] || "gpt-oss:20b"
end
