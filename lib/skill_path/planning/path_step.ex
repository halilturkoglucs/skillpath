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
    # A study plan from the step coach (AI or rule-based), with string keys.
    field :study_plan, :map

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
      :logged_minutes,
      :study_plan
    ])
    |> validate_required([:position, :title, :kind, :from_level, :to_level, :minutes])
    |> validate_number(:minutes, greater_than: 0)
    |> validate_number(:actual_minutes, greater_than: 0, less_than_or_equal_to: 10_000)
    |> validate_number(:logged_minutes, greater_than_or_equal_to: 0)
    |> validate_length(:title, max: 200)
  end

  @doc "What the learner may edit on a step: its title and its estimate."
  @spec edit_changeset(t(), map()) :: Ecto.Changeset.t()
  def edit_changeset(step, attrs) do
    step
    |> cast(attrs, [:title, :minutes])
    |> validate_required([:title, :minutes])
    |> validate_length(:title, min: 1, max: 200)
    |> validate_number(:minutes, greater_than: 0, less_than_or_equal_to: 10_000)
  end

  @doc "The identity of a step across re-plans: its skills and level."
  @spec key(%{:skill_ids => [pos_integer()], :to_level => 1..4, optional(atom()) => any()}) :: String.t()
  def key(%{skill_ids: ids, to_level: level}), do: "#{ids |> Enum.sort() |> Enum.join(",")}@#{level}"
end
