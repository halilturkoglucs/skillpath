defmodule SkillPath.Repo.Migrations.GoalsCompletedOn do
  use Ecto.Migration

  def change do
    alter table(:goals) do
      add :completed_on, :date
    end
  end
end
