defmodule SkillPath.Planning.PathStep do
  @moduledoc "A stored step of a learning path, with its progress."
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Planning.LearningPath

  @type t :: %__MODULE__{}

  schema "path_steps" do
    field :position, :integer
    field :title, :string
    field :kind, Ecto.Enum, values: [:learn, :project]
    field :skill_ids, {:array, :integer}, default: []
    field :from_level, :integer
    field :to_level, :integer
    field :minutes, :integer
    field :serves, {:array, :integer}, default: []
    field :notes, {:array, :string}, default: []
    field :status, Ecto.Enum, values: [:todo, :done, :skipped], default: :todo
    field :completed_on, :date
    field :actual_minutes, :integer
    field :logged_minutes, :integer, default: 0

    belongs_to :learning_path, LearningPath

    timestamps(type: :utc_datetime)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(step, attrs) do
    step
    |> cast(attrs, [
      :position,
      :title,
      :kind,
      :skill_ids,
      :from_level,
      :to_level,
      :minutes,
      :serves,
      :notes,
      :status,
      :completed_on,
      :actual_minutes,
      :logged_minutes
    ])
    |> validate_required([:position, :title, :kind, :from_level, :to_level, :minutes])
    |> validate_number(:minutes, greater_than: 0)
    |> validate_number(:actual_minutes, greater_than: 0, less_than_or_equal_to: 10_000)
    |> validate_number(:logged_minutes, greater_than_or_equal_to: 0)
    |> validate_length(:title, max: 200)
  end
end
