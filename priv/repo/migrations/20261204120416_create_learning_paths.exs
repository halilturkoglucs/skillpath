defmodule SkillPath.Repo.Migrations.CreateLearningPaths do
  use Ecto.Migration

  def change do
    create table(:learning_paths) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :strategy, :string, null: false
      add :status, :string, null: false, default: "active"
      add :reason, :string
      add :minutes_per_day, :integer, null: false
      add :days_per_week, :integer, null: false
      add :started_on, :date, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:learning_paths, [:profile_id, :status])

    create table(:path_steps) do
      add :learning_path_id, references(:learning_paths, on_delete: :delete_all), null: false
      add :position, :integer, null: false
      add :title, :string, null: false
      add :kind, :string, null: false
      add :skill_ids, {:array, :integer}, null: false, default: []
      add :from_level, :integer, null: false
      add :to_level, :integer, null: false
      add :minutes, :integer, null: false
      add :serves, {:array, :integer}, null: false, default: []
      add :notes, {:array, :string}, null: false, default: []
      add :status, :string, null: false, default: "todo"
      add :completed_on, :date
      add :actual_minutes, :integer

      timestamps(type: :utc_datetime)
    end

    create unique_index(:path_steps, [:learning_path_id, :position])
  end
end
