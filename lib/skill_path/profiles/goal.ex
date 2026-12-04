defmodule SkillPath.Profiles.Goal do
  @moduledoc """
  Something the learner wants to reach: a role, a project or a new stack.

  `targets` lists the skills the goal needs and the level for each. A profile
  has one to three goals; `SkillPath.Profiles.PlanGoal` merges them into the
  single goal the plan is built for.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.Profile

  @type t :: %__MODULE__{}

  @kinds [:role, :project, :stack]

  schema "goals" do
    field :kind, Ecto.Enum, values: @kinds
    field :title, :string
    field :description, :string
    field :template, :string
    field :completed_on, :date

    embeds_many :targets, Target, on_replace: :delete, primary_key: false do
      field :skill_id, :integer
      field :level, Ecto.Enum, values: Level.mappings()
    end

    belongs_to :profile, Profile

    timestamps(type: :utc_datetime)
  end

  @doc "The kinds of goal the brief names."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(goal, attrs) do
    goal
    |> cast(attrs, [:kind, :title, :description, :template])
    |> cast_embed(:targets, with: &target_changeset/2)
    |> validate_required([:kind, :title])
    |> validate_length(:title, min: 1, max: 120)
    |> validate_length(:description, max: 2000)
    |> validate_unique_targets()
  end

  defp target_changeset(target, attrs) do
    target
    |> cast(attrs, [:skill_id, :level])
    |> validate_required([:skill_id, :level])
  end

  defp validate_unique_targets(changeset) do
    ids = changeset |> get_field(:targets) |> Enum.map(& &1.skill_id)

    if length(ids) == length(Enum.uniq(ids)),
      do: changeset,
      else: add_error(changeset, :targets, "lists a skill more than once")
  end
end
