defmodule SkillPath.Repo.Migrations.CreateProfiles do
  use Ecto.Migration

  def change do
    create table(:profiles) do
      add :name, :string, null: false
      add :home_stack, :string
      add :years_experience, :integer, null: false, default: 0
      add :hours_per_week, :integer, null: false, default: 5
      add :deadline, :date
      add :preferences, :map, null: false, default: %{}

      timestamps(type: :utc_datetime)
    end

    create table(:profile_skills) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :skill_id, references(:skills, on_delete: :delete_all), null: false
      add :level, :integer, null: false
      add :years, :float
      add :source, :string, null: false, default: "manual"
      add :evidence, :text

      timestamps(type: :utc_datetime)
    end

    create unique_index(:profile_skills, [:profile_id, :skill_id])

    create table(:goals) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :kind, :string, null: false
      add :title, :string, null: false
      add :description, :text
      add :template, :string
      add :targets, {:array, :map}, null: false, default: []

      timestamps(type: :utc_datetime)
    end

    create index(:goals, [:profile_id])
  end
end
