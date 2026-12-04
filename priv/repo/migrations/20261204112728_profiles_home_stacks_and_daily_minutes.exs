defmodule SkillPath.Repo.Migrations.ProfilesHomeStacksAndDailyMinutes do
  use Ecto.Migration

  # A learner can have several home stacks, and plans in short daily sessions
  # (for example 20 minutes before standup) rather than hours per week.
  def up do
    alter table(:profiles) do
      add :home_stacks, {:array, :string}, null: false, default: []
      add :minutes_per_day, :integer, null: false, default: 20
      add :days_per_week, :integer, null: false, default: 5
    end

    execute "UPDATE profiles SET home_stacks = json_array(home_stack) WHERE home_stack IS NOT NULL AND home_stack <> ''"

    execute "UPDATE profiles SET minutes_per_day = MIN(240, MAX(10, (hours_per_week * 60) / 5))"

    alter table(:profiles) do
      remove :home_stack
      remove :hours_per_week
    end
  end

  def down do
    alter table(:profiles) do
      add :home_stack, :string
      add :hours_per_week, :integer, null: false, default: 5
    end

    execute "UPDATE profiles SET home_stack = json_extract(home_stacks, '$[0]')"
    execute "UPDATE profiles SET hours_per_week = MAX(1, (minutes_per_day * days_per_week) / 60)"

    alter table(:profiles) do
      remove :home_stacks
      remove :minutes_per_day
      remove :days_per_week
    end
  end
end
