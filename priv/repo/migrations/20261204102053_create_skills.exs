defmodule SkillPath.Repo.Migrations.CreateSkills do
  use Ecto.Migration

  def change do
    create table(:skills) do
      add :name, :string, null: false
      add :parent_id, references(:skills, on_delete: :nilify_all)
      add :source, :string, null: false, default: "graph"
      add :aliases, {:array, :string}, null: false, default: []
      add :foundational, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create index(:skills, [:parent_id])

    # Names are unique regardless of case, so "react.js" and "React.js" collide.
    execute "CREATE UNIQUE INDEX skills_lower_name_index ON skills (lower(name))",
            "DROP INDEX skills_lower_name_index"
  end
end
