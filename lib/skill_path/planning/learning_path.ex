defmodule SkillPath.Planning.LearningPath do
  @moduledoc """
  A path the learner started: the strategy, the schedule it was built for,
  and its steps. A profile has at most one active path; starting another
  archives the previous one.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Planning.PathStep
  alias SkillPath.Profiles.Profile

  @type t :: %__MODULE__{}

  schema "learning_paths" do
    field :strategy, Ecto.Enum, values: [:fastest, :foundations, :project]
    field :status, Ecto.Enum, values: [:active, :archived], default: :active
    field :reason, :string
    field :minutes_per_day, :integer
    field :days_per_week, :integer
    field :started_on, :date

    belongs_to :profile, Profile
    has_many :steps, PathStep, preload_order: [asc: :position]

    timestamps(type: :utc_datetime)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(path, attrs) do
    path
    |> cast(attrs, [:strategy, :status, :reason, :minutes_per_day, :days_per_week, :started_on])
    |> cast_assoc(:steps, with: &PathStep.changeset/2)
    |> validate_required([:strategy, :minutes_per_day, :days_per_week, :started_on])
  end
end
