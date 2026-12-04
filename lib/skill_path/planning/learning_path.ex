defmodule SkillPath.Planning.LearningPath do
  @moduledoc """
  A path the learner started: the strategy, the schedule it was built for,
  and its steps. A profile has at most one active path; starting another
  archives the previous one.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Planning.PathRevision
  alias SkillPath.Planning.PathStep
  alias SkillPath.Planning.StudySession
  alias SkillPath.Profiles.Profile

  @type t :: %__MODULE__{}

  schema "learning_paths" do
    field :strategy, Ecto.Enum, values: [:fastest, :foundations, :project]
    field :status, Ecto.Enum, values: [:active, :archived], default: :active
    field :reason, :string
    field :minutes_per_day, :integer
    field :days_per_week, :integer
    field :started_on, :date
    field :paused_on, :date
    field :paused_days, :integer, default: 0
    field :dismissed_steps, {:array, :string}, default: []

    belongs_to :profile, Profile
    has_many :steps, PathStep, preload_order: [asc: :position]
    has_many :revisions, PathRevision, preload_order: [desc: :id]
    has_many :sessions, StudySession, preload_order: [desc: :started_at]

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

  @doc "Changes the date the learner started, never into the future."
  @spec start_date_changeset(t(), Date.t() | String.t(), Date.t()) :: Ecto.Changeset.t()
  def start_date_changeset(path, started_on, today) do
    path
    |> cast(%{started_on: started_on}, [:started_on])
    |> validate_required([:started_on])
    |> validate_change(:started_on, fn :started_on, date ->
      if Date.after?(date, today), do: [started_on: "can't be in the future"], else: []
    end)
  end
end
