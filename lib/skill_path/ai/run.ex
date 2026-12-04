defmodule SkillPath.AI.Run do
  @moduledoc """
  One AI job as it happened: which provider and model answered, every
  attempt on the way (with the error, if any) and how long it took. A run
  whose outcome is `:fallback` was answered by the rule-based version;
  `:cached` was answered from `SkillPath.AI.Cache` without calling a model.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "ai_runs" do
    field :job, :string
    field :outcome, Ecto.Enum, values: [:ok, :cached, :fallback, :disabled]
    field :provider, :string
    field :model, :string
    field :attempts, {:array, :map}, default: []
    field :duration_ms, :integer
    field :profile_id, :id

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
