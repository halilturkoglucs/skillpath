defmodule SkillPath.Planning.StudySession do
  @moduledoc """
  One sitting on a step. Running while `ended_at` is nil; stopping it
  records the minutes and adds them to the step's logged time.
  """
  use Ecto.Schema

  alias SkillPath.Planning.LearningPath
  alias SkillPath.Planning.PathStep

  @type t :: %__MODULE__{}

  schema "study_sessions" do
    field :started_at, :utc_datetime
    field :ended_at, :utc_datetime
    field :minutes, :integer

    belongs_to :learning_path, LearningPath
    belongs_to :path_step, PathStep

    timestamps(type: :utc_datetime)
  end
end
