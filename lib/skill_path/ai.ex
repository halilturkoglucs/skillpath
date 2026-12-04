defmodule SkillPath.AI do
  @moduledoc """
  The AI layer: settings, running jobs and the log of runs.

  Every job answers, with or without an LLM: see `SkillPath.AI.Runner` for
  retries, routing and the rule-based fallback.
  """
  import Ecto.Query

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

  @doc "The most recent runs, newest first."
  @spec recent_runs(pos_integer()) :: [Run.t()]
  def recent_runs(limit \\ 20), do: Repo.all(from r in Run, order_by: [desc: r.id], limit: ^limit)
end
