defmodule SkillPath.Profiles.Profile do
  @moduledoc "A learner: their background, available time and preferences."
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.HomeStacks
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.Preferences
  alias SkillPath.Profiles.ProfileSkill

  @type t :: %__MODULE__{}

  schema "profiles" do
    field :name, :string
    field :home_stacks, {:array, :string}, default: []
    field :years_experience, :integer, default: 0
    field :minutes_per_day, :integer, default: 20
    field :days_per_week, :integer, default: 5
    field :deadline, :date
    field :excluded_skill_ids, {:array, :integer}, default: []

    embeds_many :extra_targets, ExtraTarget, on_replace: :delete, primary_key: false do
      field :skill_id, :integer
      field :level, Ecto.Enum, values: Level.mappings()
    end

    embeds_one :preferences, Preferences, on_replace: :update, defaults_to_struct: true
    has_many :skills, ProfileSkill
    has_many :goals, Goal, preload_order: [asc: :inserted_at, asc: :id]

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for the learner's edits to the gap list."
  @spec gap_overrides_changeset(t(), [pos_integer()], [map()]) :: Ecto.Changeset.t()
  def gap_overrides_changeset(profile, excluded_skill_ids, extra_targets) do
    profile
    |> change(excluded_skill_ids: excluded_skill_ids |> Enum.uniq() |> Enum.sort())
    |> put_embed(:extra_targets, Enum.uniq_by(extra_targets, & &1.skill_id))
  end

  @doc "Learning time per week, in minutes."
  @spec weekly_minutes(t()) :: non_neg_integer()
  def weekly_minutes(%__MODULE__{minutes_per_day: minutes, days_per_week: days}), do: minutes * days

  @doc "Changeset for the profile's basics. Preferences are cast as an embed."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(profile, attrs) do
    profile
    |> cast(attrs, [:name, :home_stacks, :years_experience, :minutes_per_day, :days_per_week, :deadline])
    # Forms send an empty value so unticking every pill still submits the field.
    |> update_change(:home_stacks, fn stacks -> Enum.reject(stacks, &(&1 == "")) end)
    |> cast_embed(:preferences)
    |> validate_required([:name, :minutes_per_day, :days_per_week])
    |> validate_length(:name, min: 1, max: 80)
    |> validate_subset(:home_stacks, HomeStacks.names())
    |> validate_number(:years_experience, greater_than_or_equal_to: 0, less_than_or_equal_to: 60)
    |> validate_number(:minutes_per_day, greater_than_or_equal_to: 10, less_than_or_equal_to: 480)
    |> validate_number(:days_per_week, greater_than: 0, less_than_or_equal_to: 7)
  end
end
