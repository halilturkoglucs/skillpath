defmodule SkillPath.Planning.StudySession do
  @moduledoc """
  One sitting on a step. Running while `ended_at` is nil; stopping it
  records the minutes and adds them to the step's logged time.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Planning.LearningPath
  alias SkillPath.Planning.PathStep

  @type t :: %__MODULE__{}

  schema "study_sessions" do
    field :started_at, :utc_datetime
    field :ended_at, :utc_datetime
    field :minutes, :integer
    field :note, :string
    field :target_minutes, :integer

    belongs_to :learning_path, LearningPath
    belongs_to :path_step, PathStep

    timestamps(type: :utc_datetime)
  end

  @doc "Changes a session's note."
  @spec note_changeset(t(), map()) :: Ecto.Changeset.t()
  def note_changeset(session, attrs) do
    session
    |> cast(attrs, [:note])
    |> update_change(:note, &(&1 && String.trim(&1)))
    |> validate_length(:note, max: 2000)
  end

  @doc "True when the session ended before the daily time it was started with."
  @spec stopped_early?(t()) :: boolean()
  def stopped_early?(%__MODULE__{minutes: minutes, target_minutes: target})
      when is_integer(minutes) and is_integer(target), do: minutes < target

  def stopped_early?(%__MODULE__{}), do: false
end
