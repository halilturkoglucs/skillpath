defmodule SkillPath.Planning.ProgressTest do
  use ExUnit.Case, async: true

  alias SkillPath.Planning.PathStep
  alias SkillPath.Planning.Progress

  @start ~D[2026-12-07]
  @schedule %{minutes_per_day: 20, days_per_week: 7}

  defp step(id, minutes, status \\ :todo, actual \\ nil),
    do: %PathStep{id: id, position: id, title: "S#{id}", minutes: minutes, status: status, actual_minutes: actual}

  test "on day one nothing is expected yet" do
    progress = Progress.summarize([step(1, 100), step(2, 100)], @start, @schedule, @start)

    assert progress.drift.status == :not_started
    assert %{finished: 0, total: 2, percent: 0, next_step: %{id: 1}} = progress
    # 200 minutes at 20 a day, every day: 10 days.
    assert progress.finish_date == Date.add(@start, 10)
  end

  test "behind when fewer minutes are done than the schedule expected" do
    # 10 days in at 20 min a day = 200 expected; 40 done = 8 sessions behind.
    steps = [step(1, 40, :done), step(2, 400)]
    progress = Progress.summarize(steps, @start, @schedule, Date.add(@start, 10))

    assert %{status: :behind, sessions: -8} = progress.drift
    assert progress.percent == 9
  end

  test "ahead when more is done than expected, on track when close" do
    steps = [step(1, 200, :done), step(2, 200)]
    assert Progress.summarize(steps, @start, @schedule, Date.add(@start, 2)).drift.status == :ahead
    assert Progress.summarize(steps, @start, @schedule, Date.add(@start, 9)).drift.status == :on_track
  end

  test "pace from logged time rescales what is left; known steps do not count" do
    steps = [step(1, 100, :done, 150), step(2, 100, :skipped), step(3, 200)]
    progress = Progress.summarize(steps, @start, @schedule, @start)

    assert progress.pace == 1.5
    assert progress.remaining_minutes == 300
  end

  test "pace is kept between 0.5 and 2" do
    assert Progress.summarize([step(1, 10, :done, 500), step(2, 10)], @start, @schedule, @start).pace == 2.0
  end

  test "a finished path has no next step and no finish date" do
    progress = Progress.summarize([step(1, 10, :done)], @start, @schedule, Date.add(@start, 30))
    assert %{next_step: nil, finish_date: nil, percent: 100} = progress
    assert progress.drift.status == :on_track
  end
end
