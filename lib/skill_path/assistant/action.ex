defmodule SkillPath.Assistant.Action do
  @moduledoc """
  One change the assistant proposes, already checked against the catalog
  and the learner's own profile: `args` holds ids, never names.
  `destructive?` marks removals, which start unticked.
  """
  @enforce_keys [:kind, :label, :args]
  defstruct [:kind, :label, :args, destructive?: false]

  @type kind ::
          :add_skill
          | :remove_skill
          | :set_time
          | :add_goal
          | :add_target
          | :remove_target
          | :skip_gap
          | :learn_extra
          | :replan
          | :pause
          | :resume

  @type t :: %__MODULE__{kind: kind(), label: String.t(), args: map(), destructive?: boolean()}
end
