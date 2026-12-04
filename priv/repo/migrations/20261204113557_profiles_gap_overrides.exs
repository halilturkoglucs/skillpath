defmodule SkillPath.Repo.Migrations.ProfilesGapOverrides do
  use Ecto.Migration

  # The learner's own edits to the gap list: skills they removed from it and
  # skills they added to learn on top of their goals.
  def change do
    alter table(:profiles) do
      add :excluded_skill_ids, {:array, :integer}, null: false, default: []
      add :extra_targets, {:array, :map}, null: false, default: []
    end
  end
end
