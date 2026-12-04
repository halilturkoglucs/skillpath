defmodule SkillPath.Profiles.Checklist do
  @moduledoc """
  The getting-started checklist on a profile: five steps from a new profile
  to the first study session. Pure: it reads a profile (with skills and
  goals loaded) and its active path, if any.
  """
  alias SkillPath.Planning.LearningPath
  alias SkillPath.Profiles.Profile

  @type item :: %{key: atom(), label: String.t(), hint: String.t(), done?: boolean()}

  @doc "The checklist items, in the order to do them."
  @spec items(Profile.t(), LearningPath.t() | nil) :: [item()]
  def items(%Profile{} = profile, path) do
    [
      item(:basics, "Add your background", "Home stacks or years of experience.", basics?(profile)),
      item(:skills, "Add your skills", "From files, GitHub or by hand.", profile.skills != []),
      item(:goal, "Set a goal", "A role, a project or a new stack.", Enum.any?(profile.goals, &is_nil(&1.completed_on))),
      item(:path, "Start a learning path", "Pick one of the suggested paths.", path != nil),
      item(:session, "Study for the first time", "Start a session or log some time.", studied?(path))
    ]
  end

  @doc "True when every item is done."
  @spec complete?([item()]) :: boolean()
  def complete?(items), do: Enum.all?(items, & &1.done?)

  defp item(key, label, hint, done?), do: %{key: key, label: label, hint: hint, done?: done?}

  defp basics?(profile), do: profile.home_stacks != [] or (profile.years_experience || 0) > 0

  defp studied?(nil), do: false
  defp studied?(%LearningPath{steps: steps}), do: Enum.any?(steps, &(&1.logged_minutes > 0 or &1.status == :done))
end
