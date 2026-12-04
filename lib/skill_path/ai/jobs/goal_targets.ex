defmodule SkillPath.AI.Jobs.GoalTargets do
  @moduledoc """
  The target skills a goal written in the learner's own words needs, from
  the catalog only. The rule-based version finds skills the text names.
  """
  @behaviour SkillPath.AI.Job

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Job
  alias SkillPath.Catalog
  alias SkillPath.Profiles.TargetSuggester

  @impl true
  def name, do: "goal_targets"

  @impl true
  def complexity, do: :simple

  @impl true
  def system_prompt do
    "You map a developer's learning goal to the skills it needs, choosing only from a given catalog.\n" <>
      Job.data_rule()
  end

  @impl true
  def prompt(input) do
    """
    Which catalog skills does this goal need, and at what level?
    Goal:
    #{Job.learner_text(input.text, 2_000)}

    Catalog skills (use these exact names): #{Enum.map_join(input.skills, ", ", & &1.name)}
    Levels: beginner, intermediate, advanced, expert.
    Give 3 to 12 skills, the most important first, including ones the goal implies but does not name.
    """
  end

  @impl true
  def schema do
    %{
      "type" => "object",
      "properties" => %{
        "targets" => %{
          "type" => "array",
          "items" => %{
            "type" => "object",
            "properties" => %{
              "skill" => %{"type" => "string"},
              "level" => %{"type" => "string", "enum" => ["beginner", "intermediate", "advanced", "expert"]}
            },
            "required" => ["skill", "level"]
          }
        }
      },
      "required" => ["targets"]
    }
  end

  @impl true
  def cast(answer, input) do
    entries = answer["targets"] |> Cast.list() |> Enum.filter(&is_map/1)
    index = Catalog.name_index(input.skills)
    {found, missing} = Enum.split_with(entries, &(target_for(index, &1) != []))

    targets =
      found
      |> Enum.flat_map(&target_for(index, &1))
      |> Enum.uniq_by(& &1.skill_id)
      |> Enum.take(12)

    case {targets, missing} do
      {[], _missing} -> {:error, "no catalog skills"}
      {targets, []} -> {:ok, targets}
      {targets, missing} -> {:ok, targets, [left_out(missing)]}
    end
  end

  defp left_out(missing) do
    names = missing |> Enum.map(&Cast.text(&1["skill"], 40)) |> Enum.reject(&is_nil/1) |> Enum.take(5)
    "Left out #{length(missing)} suggestion(s) not in the skill catalog: #{Enum.join(names, ", ")}."
  end

  defp target_for(skills, target) do
    with %{} = skill <- Cast.skill(skills, target["skill"]),
         level when not is_nil(level) <- Cast.level(target["level"]) do
      [%{skill_id: skill.id, level: level}]
    else
      _invalid -> []
    end
  end

  @impl true
  def fallback(input), do: TargetSuggester.suggest(input.text, input.skills)
end
