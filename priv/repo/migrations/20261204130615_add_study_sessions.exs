defmodule SkillPath.Repo.Migrations.AddStudySessions do
  use Ecto.Migration

  def change do
    alter table(:path_steps) do
      add :logged_minutes, :integer, null: false, default: 0
    end

    alter table(:learning_paths) do
      add :paused_on, :date
      add :paused_days, :integer, null: false, default: 0
    end

    create table(:study_sessions) do
      add :learning_path_id, references(:learning_paths, on_delete: :delete_all), null: false
      add :path_step_id, references(:path_steps, on_delete: :delete_all), null: false
      add :started_at, :utc_datetime, null: false
      add :ended_at, :utc_datetime
      add :minutes, :integer

      timestamps(type: :utc_datetime)
    end

    create index(:study_sessions, [:learning_path_id, :ended_at])
  end
end
