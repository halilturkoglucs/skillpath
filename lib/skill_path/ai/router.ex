defmodule SkillPath.AI.Router do
  @moduledoc """
  Which providers a job tries, in order, by how hard the job is (decisions
  D8 and D16). Simple jobs start on Claude Haiku, then the local Ollama
  model (works offline), then Sonnet. Complex jobs start on Sonnet, then
  Opus, then the local model. Haiku comes first because the local model
  took about 39 s for a step plan where Haiku took about 3 s.
  The Anthropic API comes right after the CLI for each model; it is only
  used when `ANTHROPIC_API_KEY` is set and is skipped at once otherwise.
  The rule-based answer comes after the whole chain.

  The routes can be replaced in config (tests use a fake provider).
  """
  alias SkillPath.AI.Providers.AnthropicAPI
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

  defp default(:simple) do
    [
      {ClaudeCLI, "haiku"},
      {AnthropicAPI, "claude-haiku-5-5"},
      {Ollama, ollama_model()},
      {ClaudeCLI, "sonnet"},
      {AnthropicAPI, "claude-sonnet-5-5"}
    ]
  end

  defp default(:complex) do
    [
      {ClaudeCLI, "sonnet"},
      {AnthropicAPI, "claude-sonnet-5-5"},
      {ClaudeCLI, "opus"},
      {AnthropicAPI, "claude-opus-5-5"},
      {Ollama, ollama_model()}
    ]
  end

  defp ollama_model, do: Application.get_env(:skill_path, __MODULE__, [])[:ollama_model] || "gpt-oss:20b"
end
