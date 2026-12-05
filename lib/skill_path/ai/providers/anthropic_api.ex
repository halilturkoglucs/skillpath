defmodule SkillPath.AI.Providers.AnthropicAPI do
  @moduledoc """
  Claude through the Anthropic Messages API, used only when the
  `ANTHROPIC_API_KEY` environment variable is set when the service runs.

  The key is read from the environment on each call and sent only in the
  `x-api-key` header to api.anthropic.com. It is never written to the
  database, the AI cache, the run log, an error message or the logs. With
  no key the provider reports itself unavailable and the runner moves on
  at once, so the service works the same without one.

  The answer is constrained to the job's JSON schema with structured
  outputs (`output_config.format`). A refusal (`stop_reason: "refusal"`)
  counts as unavailable, so the next provider or the rules answer instead.
  Sonnet and Opus requests opt into server-side refusal fallbacks.
  """
  @behaviour SkillPath.AI.Provider

  @url "https://api.anthropic.com/v1/messages"
  @version "2026-10-21"
  @fallback_beta "server-side-fallback-2026-07-01"
  @max_tokens 16_000

  @models %{
    "claude-haiku-5-5" => "Haiku",
    "claude-sonnet-5-5" => "Sonnet",
    "claude-opus-5-5" => "Opus"
  }

  @doc "Whether a key is set. Says nothing about the key itself."
  @spec status() :: {:ok, String.t()} | {:error, String.t()}
  def status do
    if api_key(),
      do: {:ok, "ANTHROPIC_API_KEY is set; read from the environment, never stored."},
      else: {:error, "Not set. Optional: export ANTHROPIC_API_KEY before `mix phx.server` to use the API."}
  end

  @impl true
  def label(model), do: "Claude #{Map.get(@models, model, model)} (API)"

  @impl true
  def complete(model, prompt, schema, opts) do
    case api_key() do
      nil -> {:error, {:unavailable, "no ANTHROPIC_API_KEY is set"}}
      key -> model |> request(prompt, schema, opts) |> post(key, Keyword.fetch!(opts, :timeout)) |> answer()
    end
  end

  defp api_key do
    case System.get_env("ANTHROPIC_API_KEY") do
      key when is_binary(key) and byte_size(key) > 0 -> key
      _unset -> nil
    end
  end

  defp request(model, prompt, schema, opts) do
    body = %{
      model: model,
      max_tokens: @max_tokens,
      system: Keyword.fetch!(opts, :system),
      messages: [%{role: "user", content: prompt}],
      output_config: %{effort: "low", format: %{type: "json_schema", schema: strict(schema)}}
    }

    if model == "claude-haiku-5-5", do: {body, []}, else: {Map.put(body, :fallbacks, "default"), [@fallback_beta]}
  end

  defp post({body, betas}, key, timeout) do
    headers =
      [{"x-api-key", key}, {"anthropic-version", @version}] ++
        if(betas == [], do: [], else: [{"anthropic-beta", Enum.join(betas, ",")}])

    Req.post(
      [url: @url, json: body, headers: headers, receive_timeout: timeout, retry: false],
      Application.get_env(:skill_path, __MODULE__, [])
    )
  end

  defp answer({:ok, %{status: 200, body: %{"stop_reason" => "refusal"}}}),
    do: {:error, {:unavailable, "the model declined this request"}}

  defp answer({:ok, %{status: 200, body: %{"stop_reason" => "max_tokens"}}}),
    do: {:error, {:transient, "the answer was cut off"}}

  defp answer({:ok, %{status: 200, body: %{"content" => content}}}) when is_list(content) do
    content
    |> Enum.find_value(fn
      %{"type" => "text", "text" => text} -> text
      _other -> nil
    end)
    |> decode()
  end

  defp answer({:ok, %{status: status}}) when status in [401, 403], do: {:error, {:unavailable, "the API key was refused"}}

  defp answer({:ok, %{status: status}}) when status in [400, 404, 413],
    do: {:error, {:unavailable, "the API did not accept the request (#{status})"}}

  defp answer({:ok, %{status: status}}), do: {:error, {:transient, "the API answered #{status}"}}
  defp answer({:error, %Req.TransportError{reason: :timeout}}), do: {:error, {:transient, "timed out"}}
  defp answer({:error, _exception}), do: {:error, {:transient, "the API could not be reached"}}

  defp decode(text) when is_binary(text) do
    case Jason.decode(text) do
      {:ok, %{} = answer} -> {:ok, answer}
      _invalid -> {:error, {:transient, "the answer was not the JSON asked for"}}
    end
  end

  defp decode(_no_text), do: {:error, {:transient, "the answer had no text"}}

  @doc false
  # Structured outputs need every object closed to extra keys.
  def strict(%{"type" => "object"} = schema) do
    properties = Map.new(schema["properties"] || %{}, fn {key, value} -> {key, strict(value)} end)
    Map.merge(schema, %{"properties" => properties, "additionalProperties" => false})
  end

  def strict(%{"type" => types} = schema) when is_list(types) do
    if "object" in types,
      do: schema |> Map.put("type", "object") |> strict() |> Map.put("type", types),
      else: strict_items(schema)
  end

  def strict(%{} = schema), do: strict_items(schema)
  def strict(other), do: other

  defp strict_items(%{"items" => items} = schema), do: %{schema | "items" => strict(items)}
  defp strict_items(schema), do: schema
end
