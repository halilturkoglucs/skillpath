defmodule SkillPath.Repo.Migrations.SessionNotesAndStepEdits do
  use Ecto.Migration

  def change do
    alter table(:study_sessions) do
      add :note, :text
      add :target_minutes, :integer
    end

    alter table(:learning_paths) do
      add :dismissed_steps, {:array, :string}, null: false, default: []
    end
  end
end
