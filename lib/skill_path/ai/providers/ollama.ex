defmodule SkillPath.AI.Providers.Ollama do
  @moduledoc """
  A model served by a local Ollama on `localhost:11434`, asked for JSON in
  the job's schema. Nothing leaves the machine. When Ollama is not running
  the runner moves straight on to the next provider.
  """
  @behaviour SkillPath.AI.Provider

  @url "http://localhost:11434/api/chat"

  @impl true
  def label(model), do: "Ollama #{model}"

  @impl true
  def complete(model, prompt, schema, opts) do
    body = %{
      model: model,
      stream: false,
      format: schema,
      think: false,
      options: %{temperature: 0.2},
      messages: [%{role: "system", content: Keyword.fetch!(opts, :system)}, %{role: "user", content: prompt}]
    }

    case Req.post(@url, json: body, receive_timeout: Keyword.fetch!(opts, :timeout), retry: false) do
      {:ok, %{status: 200, body: %{"message" => %{"content" => content}}}} -> decode(content)
      {:ok, %{status: 404}} -> {:error, {:unavailable, "model #{model} is not pulled"}}
      {:ok, %{status: status}} -> {:error, {:transient, "Ollama answered #{status}"}}
      {:error, %Req.TransportError{reason: :econnrefused}} -> {:error, {:unavailable, "Ollama is not running"}}
      {:error, %Req.TransportError{reason: :timeout}} -> {:error, {:transient, "timed out"}}
      {:error, _exception} -> {:error, {:transient, "Ollama could not be reached"}}
    end
  end

  defp decode(content) do
    case Jason.decode(content) do
      {:ok, %{} = answer} -> {:ok, answer}
      _invalid -> {:error, {:transient, "the answer was not the JSON asked for"}}
    end
  end
end
