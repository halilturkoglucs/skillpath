defmodule SkillPathWeb.SharedComponentsTest do
  use ExUnit.Case, async: true

  import SkillPathWeb.SharedComponents, only: [duration_text: 1]

  test "minutes, then hours, then days, then rounded days" do
    assert duration_text(0) == "0 min"
    assert duration_text(45) == "45 min"
    assert duration_text(60) == "1 h"
    assert duration_text(90) == "1 h 30 min"
    assert duration_text(24 * 60) == "1 d"
    assert duration_text(10_000) == "6 d 22 h 40 min"
    assert duration_text(2 * 24 * 60 + 30) == "2 d 30 min"
    assert duration_text(59 * 24 * 60 + 60) == "59 d 1 h"
  end

  test "edge case: 60 days and more round to whole days" do
    assert duration_text(60 * 24 * 60) == "~60 d"
    assert duration_text(100 * 24 * 60 + 13 * 60) == "~101 d"
  end
end
