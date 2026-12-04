defmodule SkillPath.AI.CacheKeyTest do
  use ExUnit.Case, async: true

  alias SkillPath.AI.Cache

  defmodule Job do
    @moduledoc false
    def system_prompt, do: Process.get(:system_prompt, "Be brief.")
    def schema, do: %{"type" => "object"}
  end

  test "the same job and prompt give the same key; new instructions give a new one" do
    key = Cache.key(Job, "hello")
    assert Cache.key(Job, "hello") == key
    refute Cache.key(Job, "hello!") == key

    Process.put(:system_prompt, "Be brief. Never say a change is done.")
    refute Cache.key(Job, "hello") == key
  end
end
