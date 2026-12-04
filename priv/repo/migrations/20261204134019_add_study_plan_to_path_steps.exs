defmodule SkillPath.Repo.Migrations.AddStudyPlanToPathSteps do
  use Ecto.Migration

  def change do
    alter table(:path_steps) do
      add :study_plan, :map
    end
  end
end
