defmodule SkillPath.AssistantCapTest do
  @moduledoc "The assistant's hourly caps hold across restarts, per profile and for all profiles together."
  # Sets the limiter in the application env, so not async.
  use SkillPath.DataCase, async: false

  alias SkillPath.AI.Jobs
  alias SkillPath.AI.RateLimit
  alias SkillPath.AI.Run
  alias SkillPath.Assistant
  alias SkillPath.Profiles

  setup do
    # A fresh in-memory limiter stands for a restarted service.
    name = :"assistant_cap_#{System.unique_integer([:positive])}"
    start_supervised!({RateLimit, name: name})
    Application.put_env(:skill_path, :assistant_limiter, name)
    on_exit(fn -> Application.put_env(:skill_path, :assistant_limiter, nil) end)
    {:ok, profile} = Profiles.create_profile(%{name: "Ada"})
    %{profile: profile}
  end

  defp log_runs(count, profile_id, ago \\ 0) do
    at = DateTime.utc_now() |> DateTime.shift(minute: -ago) |> DateTime.truncate(:second)

    run = %{
      job: Jobs.Command.name(),
      outcome: :fallback,
      attempts: [],
      duration_ms: 5,
      profile_id: profile_id,
      inserted_at: at
    }

    Repo.insert_all(Run, List.duplicate(run, count))
  end

  test "a profile's logged commands count after a restart", %{profile: profile} do
    log_runs(Assistant.per_hour() - 1, profile.id)
    assert Assistant.allow?(profile.id)
    log_runs(1, profile.id)
    refute Assistant.allow?(profile.id)
  end

  test "all profiles together have a cap", %{profile: profile} do
    {:ok, other} = Profiles.create_profile(%{name: "Bob"})
    log_runs(120, other.id)
    refute Assistant.allow?(profile.id)
  end

  test "commands older than an hour no longer count", %{profile: profile} do
    log_runs(Assistant.per_hour(), profile.id, 61)
    assert Assistant.allow?(profile.id)
  end
end
