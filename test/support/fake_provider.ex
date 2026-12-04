defmodule SkillPath.AI.FakeProvider do
  @moduledoc """
  A scripted LLM for tests. The model is `:unavailable`, `{:answer, map}`
  (always this answer) or `{:script, %{attempt => reply}}`, where a reply
  is `{:ok, map}` or `{:error, {kind, reason}}`.
  """
  @behaviour SkillPath.AI.Provider

  @impl true
  def label(:unavailable), do: "Fake (offline)"
  def label(_model), do: "Fake"

  @impl true
  def complete(:unavailable, _prompt, _schema, _opts), do: {:error, {:unavailable, "fake provider is offline"}}
  def complete({:answer, answer}, _prompt, _schema, _opts), do: {:ok, answer}

  def complete({:script, replies}, _prompt, _schema, opts),
    do: Map.get(replies, opts[:attempt], {:error, {:transient, "no scripted reply"}})
end
