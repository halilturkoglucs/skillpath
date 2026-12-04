defmodule SkillPath.Repo.Migrations.CreateAiRunsAndSettings do
  use Ecto.Migration

  def change do
    create table(:ai_runs) do
      add :job, :string, null: false
      add :outcome, :string, null: false
      add :provider, :string
      add :model, :string
      add :attempts, {:array, :map}, null: false, default: []
      add :duration_ms, :integer, null: false
      add :profile_id, references(:profiles, on_delete: :nilify_all)

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:ai_runs, [:inserted_at])

    create table(:ai_settings) do
      add :enabled, :boolean, null: false, default: true
      add :chaos, :string, null: false, default: "off"

      timestamps(type: :utc_datetime)
    end
  end
end
