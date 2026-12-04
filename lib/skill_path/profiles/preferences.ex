defmodule SkillPath.Profiles.Preferences do
  @moduledoc """
  What matters to the learner. Shapes which path strategy is recommended.

  * `depth` from 0 (fastest route) to 100 (deep foundations);
  * `hands_on` from 0 (theory first) to 100 (learn by building);
  * `weak_spots`: areas the learner wants extra work on;
  * `notes`: the learner's own words, which the agent can read.
  """
  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @weak_spots ~w(testing architecture performance security debugging databases devops frontend)

  @primary_key false
  embedded_schema do
    field :depth, :integer, default: 50
    field :hands_on, :integer, default: 50
    field :weak_spots, {:array, :string}, default: []
    field :notes, :string
  end

  @doc "The weak spots offered as chips in the UI."
  @spec weak_spot_options() :: [String.t()]
  def weak_spot_options, do: @weak_spots

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(preferences, attrs) do
    preferences
    |> cast(attrs, [:depth, :hands_on, :weak_spots, :notes])
    # Forms send an empty value so unticking every chip still submits the field.
    |> update_change(:weak_spots, fn spots -> Enum.reject(spots, &(&1 == "")) end)
    |> validate_number(:depth, greater_than_or_equal_to: 0, less_than_or_equal_to: 100)
    |> validate_number(:hands_on, greater_than_or_equal_to: 0, less_than_or_equal_to: 100)
    |> validate_subset(:weak_spots, @weak_spots)
    |> validate_length(:notes, max: 2000)
  end
end
