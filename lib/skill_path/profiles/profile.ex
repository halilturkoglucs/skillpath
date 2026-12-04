defmodule SkillPath.Profiles.Profile do
  @moduledoc "A learner: their background, available time and preferences."
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Profiles.Goal
  alias SkillPath.Profiles.Preferences
  alias SkillPath.Profiles.ProfileSkill

  @type t :: %__MODULE__{}

  schema "profiles" do
    field :name, :string
    field :home_stack, :string
    field :years_experience, :integer, default: 0
    field :hours_per_week, :integer, default: 5
    field :deadline, :date

    embeds_one :preferences, Preferences, on_replace: :update, defaults_to_struct: true
    has_many :skills, ProfileSkill
    has_many :goals, Goal, preload_order: [asc: :inserted_at, asc: :id]

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for the profile's basics. Preferences are cast as an embed."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(profile, attrs) do
    profile
    |> cast(attrs, [:name, :home_stack, :years_experience, :hours_per_week, :deadline])
    |> cast_embed(:preferences)
    |> validate_required([:name, :hours_per_week])
    |> validate_length(:name, min: 1, max: 80)
    |> validate_length(:home_stack, max: 60)
    |> validate_number(:years_experience, greater_than_or_equal_to: 0, less_than_or_equal_to: 60)
    |> validate_number(:hours_per_week, greater_than: 0, less_than_or_equal_to: 80)
  end
end
