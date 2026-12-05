defmodule SkillPath.Planning.ProgressTest do
  use ExUnit.Case, async: true

  alias SkillPath.Planning.PathStep
  alias SkillPath.Planning.Progress

  @start ~D[2026-12-07]
  @dates %{started_on: ~D[2026-12-07]}
  @schedule %{minutes_per_day: 20, days_per_week: 7}

  defp step(id, minutes, status \\ :todo, actual \\ nil, logged \\ 0),
    do: %PathStep{
      id: id,
      position: id,
      title: "S#{id}",
      minutes: minutes,
      status: status,
      actual_minutes: actual,
      logged_minutes: logged
    }

  test "on day one nothing is expected yet" do
    progress = Progress.summarize([step(1, 100), step(2, 100)], @dates, @schedule, @start)

    assert progress.drift.status == :not_started
    assert %{finished: 0, total: 2, percent: 0, next_step: %{id: 1}} = progress
    # 200 minutes at 20 a day, every day: 10 days.
    assert progress.finish_date == Date.add(@start, 10)
  end

  test "behind when fewer minutes are done than the schedule expected" do
    # 10 days in at 20 min a day = 200 expected; 40 done = 8 sessions behind.
    steps = [step(1, 40, :done), step(2, 400)]
    progress = Progress.summarize(steps, @dates, @schedule, Date.add(@start, 10))

    assert %{status: :behind, sessions: -8} = progress.drift
    assert progress.percent == 9
  end

  test "ahead when more is done than expected, on track when close" do
    steps = [step(1, 200, :done), step(2, 200)]
    assert Progress.summarize(steps, @dates, @schedule, Date.add(@start, 2)).drift.status == :ahead
    assert Progress.summarize(steps, @dates, @schedule, Date.add(@start, 9)).drift.status == :on_track
  end

  test "pace from logged time rescales what is left; known steps do not count" do
    steps = [step(1, 600, :done, 900), step(2, 100, :skipped), step(3, 200)]
    progress = Progress.summarize(steps, @dates, @schedule, @start)

    assert progress.pace == 1.5
    assert progress.remaining_minutes == 300
  end

  test "pace is kept between 0.5 and 2" do
    assert Progress.summarize([step(1, 600, :done, 6000), step(2, 10)], @dates, @schedule, @start).pace == 2.0
    assert Progress.summarize([step(1, 600, :done, 6), step(2, 10)], @dates, @schedule, @start).pace == 0.5
  end

  test "one quick short step barely moves the pace; more timed work moves it further" do
    # 10 of 60 estimated minutes: raw pace 0.17, but on 1 h of evidence only a tenth of the way.
    assert Progress.summarize([step(1, 60, :done, 10), step(2, 600)], @dates, @schedule, @start).pace == 0.92
    assert Progress.summarize([step(1, 300, :done, 50), step(2, 600)], @dates, @schedule, @start).pace == 0.58
  end

  test "a finished path has no next step and no finish date" do
    progress = Progress.summarize([step(1, 10, :done)], @dates, @schedule, Date.add(@start, 30))
    assert %{next_step: nil, finish_date: nil, percent: 100} = progress
    assert progress.drift.status == :on_track
  end

  test "time logged on an unfinished step counts, up to its estimate" do
    progress =
      Progress.summarize([step(1, 100, :todo, nil, 40), step(2, 100, :todo, nil, 500)], @dates, @schedule, @start)

    assert progress.done_minutes == 140
    assert progress.remaining_minutes == 60
  end

  test "a paused path is not behind; paused days do not count afterwards" do
    steps = [step(1, 400)]
    paused = %{started_on: @start, paused_on: Date.add(@start, 1), paused_days: 0}
    assert Progress.summarize(steps, paused, @schedule, Date.add(@start, 20)).drift.status == :paused

    resumed = %{started_on: @start, paused_on: nil, paused_days: 19}
    assert Progress.summarize(steps, resumed, @schedule, Date.add(@start, 20)).drift.status == :on_track
  end
end
