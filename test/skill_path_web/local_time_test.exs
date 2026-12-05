defmodule SkillPathWeb.LocalTimeTest do
  use ExUnit.Case, async: true

  alias SkillPathWeb.LocalTime

  doctest LocalTime

  test "naive and negative offsets" do
    assert LocalTime.format(~N[2026-12-05 00:30:00], -60, "%d %b %H:%M") == "04 Dec 23:30"
  end
end
