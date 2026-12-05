defmodule SkillPath.AI.Jobs.DraftProfile do
  @moduledoc """
  A first draft of a new learner's profile from what they wrote, a pasted
  CV and their answers to the follow-up questions: skills with levels,
  home stacks, years of experience, a goal with targets, daily time and
  what matters to them. The learner reviews every item before it is saved.

  The rule-based version reads the same text with word matching: catalog
  skill names, stack names, "5 years", "30 minutes a day", and words such
  as "build", "deep" or "testing".
  """
  @behaviour SkillPath.AI.Job

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Job
  alias SkillPath.Catalog
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.HomeStacks
  alias SkillPath.Profiles.Preferences
  alias SkillPath.Profiles.TargetSuggester

  @type draft :: %{
          skills: [%{skill_id: pos_integer(), level: atom(), evidence: String.t() | nil}],
          unmatched: [String.t()],
          home_stacks: [String.t()],
          years: non_neg_integer() | nil,
          minutes_per_day: pos_integer() | nil,
          goal: %{template: String.t() | nil, title: String.t(), description: String.t() | nil, targets: list()} | nil,
          depth: 0..100,
          hands_on: 0..100,
          weak_spots: [String.t()],
          notes: String.t() | nil
        }

  @levels ["beginner", "intermediate", "advanced", "expert"]

  @impl true
  def name, do: "draft_profile"

  @impl true
  def complexity, do: :complex

  @impl true
  def system_prompt do
    "You turn what a developer wrote about themselves into a structured learning profile. Only claim skills " <>
      "the text supports, with honest levels: beginner (tried it), intermediate (used it at work), advanced " <>
      "(years of daily use), expert (teaches it). Use catalog names exactly.\n" <> Job.data_rule()
  end

  @impl true
  def prompt(input) do
    """
    Draft this learner's profile.

    About them:
    #{Job.learner_text(input.about, 3_000)}

    Their CV or profile export (may be empty):
    #{Job.learner_text(input.cv, 8_000)}

    Their answers to follow-up questions:
    #{Job.learner_text(answers_text(input.answers), 2_000)}

    Catalog skills (use these exact names): #{Enum.map_join(input.skills, ", ", & &1.name)}
    Home stacks (pick from these): #{Enum.join(HomeStacks.names(), "; ")}
    Ready-made goals (key: title): #{Enum.map_join(GoalTemplates.all(), "; ", &"#{&1.key}: #{&1.title}")}
    Weak spots (pick from these): #{Enum.join(Preferences.weak_spot_options(), ", ")}

    Rules: skills = what they already know. goal = what they want to learn; use a ready-made goal key when one
    fits, else null and write a title. goal targets = skills the goal needs, always including every catalog skill
    they say they want to learn in their text or answers (also when you use a ready-made goal). depth 0 means fastest route,
    100 deep foundations; hands_on 0 means theory first, 100 learn by building. minutes_per_day only if stated.
    unmatched = skills they know that are not in the catalog. notes = one or two sentences on what matters to them.
    """
  end

  @impl true
  def schema do
    skill = %{
      "type" => "object",
      "properties" => %{
        "skill" => %{"type" => "string"},
        "level" => %{"type" => "string", "enum" => @levels},
        "evidence" => %{"type" => "string"}
      },
      "required" => ["skill", "level"]
    }

    %{
      "type" => "object",
      "properties" => %{
        "skills" => %{"type" => "array", "items" => skill},
        "unmatched" => %{"type" => "array", "items" => %{"type" => "string"}},
        "home_stacks" => %{"type" => "array", "items" => %{"type" => "string"}},
        "years" => %{"type" => ["integer", "null"]},
        "minutes_per_day" => %{"type" => ["integer", "null"]},
        "goal" => %{
          "type" => ["object", "null"],
          "properties" => %{
            "template" => %{"type" => ["string", "null"]},
            "title" => %{"type" => "string"},
            "description" => %{"type" => "string"},
            "targets" => %{"type" => "array", "items" => skill}
          },
          "required" => ["title", "targets"]
        },
        "depth" => %{"type" => "integer"},
        "hands_on" => %{"type" => "integer"},
        "weak_spots" => %{"type" => "array", "items" => %{"type" => "string"}},
        "notes" => %{"type" => "string"}
      },
      "required" => ["skills", "home_stacks", "goal", "depth", "hands_on", "weak_spots"]
    }
  end

  @impl true
  def cast(answer, input) do
    index = Catalog.name_index(input.skills)
    skills = cast_skills(index, answer["skills"], true)
    stated = answer["unmatched"] |> Cast.list() |> Enum.map(&Cast.text(&1, 60)) |> Enum.reject(&is_nil/1)

    draft = %{
      skills: skills,
      unmatched: (stated ++ unknown_names(index, answer["skills"])) |> Enum.uniq() |> Enum.take(10),
      home_stacks: cast_stacks(answer["home_stacks"]),
      years: Cast.int(answer["years"], 0, 50),
      minutes_per_day: Cast.int(answer["minutes_per_day"], 5, 240),
      goal: cast_goal(index, answer["goal"]),
      depth: Cast.int(answer["depth"], 0, 100) || 50,
      hands_on: Cast.int(answer["hands_on"], 0, 100) || 50,
      weak_spots: answer["weak_spots"] |> Cast.list() |> Enum.filter(&(&1 in Preferences.weak_spot_options())),
      notes: Cast.text(answer["notes"], 600)
    }

    if skills == [] and is_nil(draft.goal), do: {:error, "no skills and no goal"}, else: fill_gaps(draft, input)
  end

  # Partial answers: whatever the model left out comes from the rules, and
  # the learner is told which parts. The Sources page (`skills_only: true`)
  # keeps only the skills, so only missing skills are filled and reported.
  defp fill_gaps(draft, %{skills_only: true} = input) do
    {draft, warnings} =
      fill({draft, []}, :skills, [], fallback(input), "Skills came from word matching; the AI found none.")

    {:ok, draft, warnings}
  end

  defp fill_gaps(draft, input) do
    rules = fallback(input)

    {draft, warnings} =
      {draft, []}
      |> fill(:skills, [], rules, "Skills came from word matching; the AI found none.")
      |> fill(:goal, nil, rules, "The goal came from word matching; the AI suggested none.")
      |> fill(:home_stacks, [], rules, "Home stacks came from word matching.")
      |> fill(:years, nil, rules, nil)
      |> fill(:minutes_per_day, nil, rules, nil)
      |> add_wanted(input)

    {:ok, draft, Enum.reverse(warnings)}
  end

  # Skills the learner says they want in their answers ("Real-time features
  # (LiveView)") belong to the goal, whatever the model returned. Skills
  # they already have are left out.
  defp add_wanted({%{goal: %{targets: targets} = goal} = draft, warnings}, input) do
    have = MapSet.new(draft.skills ++ targets, & &1.skill_id)
    missing = input |> wanted(draft.skills) |> Enum.reject(&MapSet.member?(have, &1.skill_id))

    if missing == [] do
      {draft, warnings}
    else
      names = input.skills |> Enum.filter(&(&1.id in Enum.map(missing, fn t -> t.skill_id end))) |> Enum.map(& &1.name)
      message = "Added #{Enum.join(names, ", ")} to the goal: you named it in your answers."
      {%{draft | goal: %{goal | targets: targets ++ missing}}, [message | warnings]}
    end
  end

  defp add_wanted(acc, _input), do: acc

  defp wanted(input, known) do
    known = MapSet.new(known, & &1.skill_id)

    (input.answers || [])
    |> Enum.map_join("\n", fn {_question, answer} -> answer end)
    |> TargetSuggester.suggest(input.skills)
    |> Enum.reject(&MapSet.member?(known, &1.skill_id))
  end

  defp fill({draft, warnings}, key, empty, rules, message) do
    if Map.fetch!(draft, key) == empty and Map.fetch!(rules, key) != empty,
      do: {Map.put(draft, key, Map.fetch!(rules, key)), if(message, do: [message | warnings], else: warnings)},
      else: {draft, warnings}
  end

  defp unknown_names(catalog, entries) do
    for %{} = entry <- Cast.list(entries),
        name = Cast.text(entry["skill"], 60),
        is_nil(Cast.skill(catalog, name)),
        do: name
  end

  defp cast_skills(catalog, entries, evidence?) do
    entries
    |> Cast.list()
    |> Enum.flat_map(fn
      %{} = entry ->
        with %{} = skill <- Cast.skill(catalog, entry["skill"]),
             level when not is_nil(level) <- Cast.level(entry["level"]) do
          [%{skill_id: skill.id, level: level, evidence: evidence? && Cast.text(entry["evidence"], 200)}]
        else
          _invalid -> []
        end

      _other ->
        []
    end)
    |> Enum.uniq_by(& &1.skill_id)
    |> Enum.take(30)
  end

  defp cast_stacks(names) do
    ## Rule-based draft
    wanted = names |> Cast.list() |> Enum.filter(&is_binary/1) |> MapSet.new(&String.downcase/1)
    Enum.filter(HomeStacks.names(), &MapSet.member?(wanted, String.downcase(&1)))
  end

  defp cast_goal(catalog, %{} = goal) do
    template = Enum.find(GoalTemplates.all(), &(&1.key == goal["template"]))

    case {template, Cast.text(goal["title"], 120)} do
      {nil, nil} ->
        nil

      # A ready-made goal brings its own targets; these are the extra ones.
      {%{} = template, _title} ->
        %{
          template: template.key,
          title: template.title,
          description: template.description,
          targets: Enum.map(cast_skills(catalog, goal["targets"], false), &Map.delete(&1, :evidence))
        }

      {nil, title} ->
        %{
          template: nil,
          title: title,
          description: Cast.text(goal["description"], 500),
          targets: Enum.map(cast_skills(catalog, goal["targets"], false), &Map.delete(&1, :evidence))
        }
    end
  end

  defp cast_goal(_catalog, _goal), do: nil

  @impl true
  def fallback(input) do
    text = Enum.join([input.about, input.cv, answers_text(input.answers)], "\n")
    lower = String.downcase(text)
    goal = template_for(lower)

    %{
      skills: known_skills(input.about <> "\n" <> (input.cv || ""), input.skills),
      unmatched: [],
      home_stacks: home_stacks(text, goal),
      years: years_in(lower),
      minutes_per_day: minutes_in(lower),
      goal: with_targets(goal, wanted(input, known_skills(input.about <> "\n" <> (input.cv || ""), input.skills))),
      depth: lean(lower, ~w(fast quick quickly asap soon job), ~w(deep foundations understand internals thorough)),
      hands_on:
        lean(lower, ~w(theory read reading books course courses), ~w(build building project projects hands practice)),
      weak_spots: weak_spots_in(lower),
      notes: notes(input.answers)
    }
  end

  defp known_skills(text, catalog) do
    text
    |> TargetSuggester.suggest(catalog)
    |> Enum.map(&Map.put(&1, :evidence, "Named in what you wrote"))
  end

  # A stack the learner wants to learn ("become an Elixir developer") is not
  # a home stack, so stacks the goal's title names are left out.
  defp home_stacks(text, goal) do
    wanted = if goal, do: goal.title, else: ""
    Enum.reject(stacks_in(text), &TargetSuggester.mentions?(wanted, &1 |> String.split([" (", " /"]) |> hd()))
  end

  # "TypeScript (Node.js)" is mentioned when "TypeScript" is, as a whole word.
  defp stacks_in(text) do
    Enum.filter(HomeStacks.names(), &TargetSuggester.mentions?(text, &1 |> String.split([" (", " /"]) |> hd()))
  end

  defp years_in(text) do
    case Regex.run(~r/(\d{1,2})\+?\s*(?:years|yrs)/, text) do
      [_, years] -> String.to_integer(years)
      nil -> nil
    end
  end

  defp minutes_in(text) do
    cond do
      match = Regex.run(~r/(\d{1,3})\s*(?:min|minutes)\b/, text) ->
        Cast.int(String.to_integer(Enum.at(match, 1)), 5, 240)

      match = Regex.run(~r/(\d)\s*(?:h|hours?)\s*(?:a|per|each)\s*day/, text) ->
        Cast.int(String.to_integer(Enum.at(match, 1)) * 60, 5, 240)

      true ->
        nil
    end
  end

  defp template_for(text) do
    scored =
      for template <- GoalTemplates.all() do
        words = template.title |> String.downcase() |> String.split() |> Enum.reject(&(String.length(&1) < 4))
        hits = Enum.count(words, &String.contains?(text, &1))
        {hits, template}
      end

    case Enum.max_by(scored, &elem(&1, 0), fn -> {0, nil} end) do
      {hits, template} when hits >= 1 ->
        %{template: template.key, title: template.title, description: template.description, targets: []}

      _none ->
        nil
    end
  end

  defp with_targets(nil, _targets), do: nil
  defp with_targets(goal, targets), do: %{goal | targets: targets}

  defp lean(text, low_words, high_words) do
    low = Enum.count(low_words, &word?(text, &1))
    high = Enum.count(high_words, &word?(text, &1))

    cond do
      high > low -> 75
      low > high -> 30
      true -> 50
    end
  end

  @synonyms %{
    "testing" => ~w(test tests testing tdd),
    "architecture" => ~w(architecture design patterns),
    "performance" => ~w(performance speed optimization),
    "security" => ~w(security auth owasp),
    "debugging" => ~w(debugging debug),
    "databases" => ~w(sql database databases postgres),
    "devops" => ~w(devops docker kubernetes deployment ci),
    "frontend" => ~w(frontend css ui)
  }

  defp weak_spots_in(text) do
    if Enum.any?(~w(weak struggle improve better), &word?(text, &1)),
      do: for({spot, words} <- @synonyms, Enum.any?(words, &word?(text, &1)), do: spot),
      else: []
  end

  defp word?(text, word), do: text |> String.split(~r/[^a-z0-9+#]+/u, trim: true) |> Enum.member?(word)

  defp notes([]), do: nil
  defp notes(answers), do: answers |> answers_text() |> Cast.text(600)

  defp answers_text(answers), do: Enum.map_join(answers || [], "\n", fn {q, a} -> "#{q} #{a}" end)
end
