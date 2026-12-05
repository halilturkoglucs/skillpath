defmodule SkillPath.AI do
  @moduledoc """
  The AI layer: settings, running jobs and the log of runs.

  Every job answers, with or without an LLM: see `SkillPath.AI.Runner` for
  retries, routing and the rule-based fallback.
  """
  import Ecto.Query

  alias SkillPath.AI.Cache
  alias SkillPath.AI.Providers.AnthropicAPI
  alias SkillPath.AI.Providers.ClaudeCLI
  alias SkillPath.AI.Providers.Ollama
  alias SkillPath.AI.Router
  alias SkillPath.AI.Run
  alias SkillPath.AI.Runner
  alias SkillPath.AI.Settings
  alias SkillPath.Repo

  @doc "The app-wide AI settings (created with defaults on first read)."
  @spec settings() :: Settings.t()
  def settings do
    Repo.one(from s in Settings, limit: 1) || Repo.insert!(%Settings{})
  end

  @doc "Turns AI on or off, or sets the chaos mode."
  @spec update_settings(map()) :: {:ok, Settings.t()} | {:error, Ecto.Changeset.t()}
  def update_settings(attrs), do: settings() |> Settings.changeset(attrs) |> Repo.update()

  @doc "Runs a job now, in the calling process. See `SkillPath.AI.Runner.run/3`."
  @spec run(module(), map(), keyword()) :: Runner.result()
  def run(job, input, opts \\ []) do
    Runner.run(job, input, Keyword.put_new_lazy(opts, :settings, &settings/0))
  end

  @doc "Each route's providers, in the order they are tried."
  @spec routes() :: %{simple: [String.t()], complex: [String.t()]}
  def routes do
    for complexity <- [:simple, :complex], into: %{} do
      {complexity, Enum.map(Router.route(complexity), fn {module, model} -> module.label(model) end)}
    end
  end

  @doc "Whether each provider can answer now, with what to do if not."
  @spec provider_status() :: [%{id: String.t(), label: String.t(), status: {:ok | :error, String.t()}}]
  def provider_status do
    ollama_model =
      Enum.find_value(Router.route(:simple) ++ Router.route(:complex), "gpt-oss:20b", fn
        {Ollama, model} -> model
        _other -> nil
      end)

    [
      %{id: "claude", label: "Claude (local CLI)", status: ClaudeCLI.status()},
      %{id: "anthropic-api", label: "Claude (Anthropic API)", status: AnthropicAPI.status()},
      %{id: "ollama", label: "Ollama (local)", status: Ollama.status(ollama_model)}
    ]
  end

  @doc "How many answers the cache holds, or nil when caching is off."
  @spec cache_size() :: non_neg_integer() | nil
  def cache_size do
    case Application.get_env(:skill_path, :ai_cache, Cache) do
      nil -> nil
      cache -> Cache.size(cache)
    end
  rescue
    ArgumentError -> nil
  end

  @doc "Empties the answer cache."
  @spec clear_cache() :: :ok
  def clear_cache do
    case Application.get_env(:skill_path, :ai_cache, Cache) do
      nil -> :ok
      cache -> Cache.clear(cache)
    end
  end

  @doc "A changeset for the settings form."
  @spec change_settings(Settings.t(), map()) :: Ecto.Changeset.t()
  def change_settings(settings, attrs \\ %{}), do: Settings.changeset(settings, attrs)

  @doc "The most recent runs, newest first."
  @spec recent_runs(pos_integer()) :: [Run.t()]
  def recent_runs(limit \\ 20), do: Repo.all(from r in Run, order_by: [desc: r.id], limit: ^limit)
end
