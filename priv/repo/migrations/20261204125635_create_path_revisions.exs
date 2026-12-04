defmodule SkillPath.Repo.Migrations.CreatePathRevisions do
  use Ecto.Migration

  def change do
    create table(:path_revisions) do
      add :learning_path_id, references(:learning_paths, on_delete: :delete_all), null: false
      add :summary, :string, null: false
      add :added, {:array, :string}, null: false, default: []
      add :removed, {:array, :string}, null: false, default: []

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:path_revisions, [:learning_path_id])
  end
end
