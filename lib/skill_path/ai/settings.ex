defmodule SkillPath.AI.Settings do
  @moduledoc """
  App-wide AI switches: `enabled` turns every AI job off (the rule-based
  versions answer instead), and `chaos` forces failures for demos:

  * `"off"`: calls run normally;
  * `"flaky"`: the first two attempts at each provider fail, so retries
    and backoff show;
  * `"down"`: every LLM call fails, so the rule-based fallback shows.
  """
  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @chaos ~w(off flaky down)

  schema "ai_settings" do
    field :enabled, :boolean, default: true
    field :chaos, :string, default: "off"

    timestamps(type: :utc_datetime)
  end

  @doc "The chaos modes offered in the UI."
  @spec chaos_modes() :: [String.t()]
  def chaos_modes, do: @chaos

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(settings, attrs) do
    settings
    |> cast(attrs, [:enabled, :chaos])
    |> validate_inclusion(:chaos, @chaos)
  end
end
