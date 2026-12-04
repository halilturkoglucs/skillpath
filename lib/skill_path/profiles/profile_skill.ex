defmodule SkillPath.Profiles.ProfileSkill do
  @moduledoc """
  A skill a learner has, at a level, with where that knowledge came from.

  `source` and `evidence` keep the provenance: a quote from a CV, a GitHub
  repo, a CSV row, or nothing for manual entry.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias SkillPath.Catalog.Skill
  alias SkillPath.Profiles.Level
  alias SkillPath.Profiles.Profile

  @type t :: %__MODULE__{}

  @sources [:manual, :csv, :cv, :github, :profile_export, :path, :onboarding, :import]

  schema "profile_skills" do
    field :level, Ecto.Enum, values: Level.mappings()
    field :years, :float
    field :source, Ecto.Enum, values: @sources, default: :manual
    field :evidence, :string

    belongs_to :profile, Profile
    belongs_to :skill, Skill

    timestamps(type: :utc_datetime)
  end

  @doc "Where a skill claim can come from."
  @spec sources() :: [atom()]
  def sources, do: @sources

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(profile_skill, attrs) do
    profile_skill
    |> cast(attrs, [:skill_id, :level, :years, :source, :evidence])
    |> validate_required([:skill_id, :level])
    |> validate_number(:years, greater_than_or_equal_to: 0, less_than_or_equal_to: 60)
    |> validate_length(:evidence, max: 500)
    |> foreign_key_constraint(:skill_id)
    |> unique_constraint([:profile_id, :skill_id], message: "is already in the profile")
  end
end
