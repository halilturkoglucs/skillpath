defmodule SkillPath.Demo do
  @moduledoc """
  A sample learner for trying the app and recording the demo: a TypeScript
  backend developer moving to Elixir, 12 days into a path, with one step
  done and some time logged on the next. Made-up data only.

  `seed!/1` is run by `priv/repo/seeds.exs` (so by `mix setup`) and does
  nothing when the sample profile already exists.
  """
  alias SkillPath.Catalog
  alias SkillPath.Planning
  alias SkillPath.Profiles

  @name "Sample learner"

  @skills [
    {"TypeScript", :advanced},
    {"Node.js", :advanced},
    {"PostgreSQL", :intermediate},
    {"React.js", :intermediate},
    {"Docker", :beginner}
  ]

  @doc "The sample profile's name."
  @spec name() :: String.t()
  def name, do: @name

  @doc "Creates the sample learner as of `today`, unless it exists."
  @spec seed!(Date.t()) :: {:ok, Profiles.Profile.t()} | {:exists, Profiles.Profile.t()}
  def seed!(today \\ Date.utc_today()) do
    case Enum.find(Profiles.list_profiles(), &(&1.name == @name)) do
      nil -> {:ok, create!(today)}
      profile -> {:exists, profile}
    end
  end

  defp create!(today) do
    started = Date.add(today, -12)

    {:ok, profile} =
      Profiles.create_profile(%{
        name: @name,
        home_stacks: ["TypeScript (Node.js)"],
        years_experience: 6,
        minutes_per_day: 30,
        days_per_week: 5,
        preferences: %{depth: 40, hands_on: 80, weak_spots: ["testing"], notes: "Learns best by building small services."}
      })

    catalog = Catalog.list_skills()

    for {name, level} <- @skills, skill = Catalog.match_name(catalog, name) do
      {:ok, _} = Profiles.put_skill(profile, %{skill_id: skill.id, level: level, source: :manual})
    end

    {:ok, _goal} = Profiles.create_goal_from_template(profile, "elixir_backend")
    profile = Profiles.get_profile!(profile.id)

    tree = Catalog.tree()
    %{plans: plans} = Planning.preview_plans(profile, Planning.gap_analysis(profile, tree), tree, started)
    plan = Enum.find(plans, &(&1.strategy == :fastest))
    {:ok, path} = Planning.start_path(profile, plan, "Sample data", started)

    [first, second | _rest] = path.steps
    {:ok, _} = Planning.complete_step(profile, path, first.id, first.minutes + 20, Date.add(started, 4))
    at = DateTime.new!(Date.add(today, -2), ~T[18:30:00], "Etc/UTC")
    {:ok, _} = Planning.log_minutes(path, second.id, 25, "Read the guide, stopped at pattern matching.", at)

    Profiles.get_profile!(profile.id)
  end
end
