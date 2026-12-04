defmodule SkillPath.Planning.PathRevision do
  @moduledoc "A record of one re-plan: what was added to the path and what was dropped."
  use Ecto.Schema

  alias SkillPath.Planning.LearningPath

  @type t :: %__MODULE__{}

  schema "path_revisions" do
    field :summary, :string
    field :added, {:array, :string}, default: []
    field :removed, {:array, :string}, default: []

    belongs_to :learning_path, LearningPath

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
