defmodule SkillPath.Assistant do
  @moduledoc """
  Plain-words changes on each tab: "add Rust as advanced", "I don't need
  OTP", "pause my path".

  The AI (or `SkillPath.Assistant.Rules`) only proposes raw actions.
  `resolve/3` keeps those allowed on the tab, looks names up in the
  catalog and this profile, and caps them at #{6}; `apply/2` runs the
  ones the learner ticked through the same context functions as the
  forms. Nothing here can delete a profile, goal, path or session, so even
  a hijacked answer can at most propose an allowed change to the
  learner's own data, which they see before it happens.
  """
  import Ecto.Query

  alias SkillPath.AI.Cast
  alias SkillPath.AI.Jobs
  alias SkillPath.AI.RateLimit
  alias SkillPath.AI.Run
  alias SkillPath.Assistant.Action
  alias SkillPath.Catalog
  alias SkillPath.Planning
  alias SkillPath.Planning.PathDiff
  alias SkillPath.Profiles
  alias SkillPath.Profiles.GoalTemplates
  alias SkillPath.Profiles.Level
  alias SkillPath.Repo

  @max_actions 6
  @max_text 500
  @per_hour 20
  @all_per_hour 120

  @allowed %{
    profile: [:add_skill, :remove_skill, :set_time],
    goals: [:add_goal, :add_target, :remove_target],
    gaps: [:add_skill, :skip_gap, :learn_extra],
    path: [:replan, :pause, :resume, :set_time]
  }

  @kinds Map.new(Enum.uniq(Enum.concat(Map.values(@allowed))), &{Atom.to_string(&1), &1})

  @type section :: :profile | :goals | :gaps | :path
  @type context :: %{
          profile: Profiles.Profile.t(),
          index: map(),
          path: Planning.LearningPath.t() | nil,
          gaps: [String.t()]
        }
  @type proposal :: %{actions: [Action.t()], rejected: [String.t()]}

  @doc "The tabs that have an assistant, by the name the page sends."
  @spec sections() :: %{String.t() => section()}
  def sections, do: Map.new(Map.keys(@allowed), &{Atom.to_string(&1), &1})

  @doc "The action kinds allowed on a tab, as the AI names them."
  @spec allowed(section()) :: [String.t()]
  def allowed(section), do: Enum.map(@allowed[section], &Atom.to_string/1)

  @doc "The most characters a command may have."
  @spec max_text() :: pos_integer()
  def max_text, do: @max_text

  @doc """
  Counts one command for the profile; false once it has sent #{@per_hour}
  in the last hour, or all profiles together have sent #{@all_per_hour}.

  Two checks: the in-memory limiter `SkillPath.AI.RateLimit` (unless
  `config :skill_path, :assistant_limiter` names another; nil turns both
  checks off, as in most tests), and the run log in the database, so a
  restart does not reset the caps.
  """
  @spec allow?(pos_integer()) :: boolean()
  def allow?(profile_id) do
    case Application.get_env(:skill_path, :assistant_limiter, RateLimit) do
      nil ->
        true

      limiter ->
        under_logged_caps?(profile_id) and
          match?({:ok, _left}, RateLimit.hit(limiter, {:assistant, profile_id}, @per_hour, to_timeout(hour: 1)))
    end
  end

  defp under_logged_caps?(profile_id) do
    since = DateTime.shift(DateTime.utc_now(), hour: -1)

    {all, mine} =
      Repo.one(
        from r in Run,
          where: r.job == ^Jobs.Command.name() and r.inserted_at > ^since,
          select: {count(r.id), filter(count(r.id), r.profile_id == ^profile_id)}
      )

    all < @all_per_hour and mine < @per_hour
  end

  @doc "How many commands a profile may send an hour."
  @spec per_hour() :: pos_integer()
  def per_hour, do: @per_hour

  @doc """
  What resolving needs: the profile (skills and goals loaded), a catalog
  name index, the active path, and the names of the skills still to learn
  (so the AI can name gaps exactly).
  """
  @spec context(Profiles.Profile.t()) :: context()
  def context(profile) do
    %{
      profile: profile,
      index: Catalog.name_index(Catalog.list_skills()),
      path: Planning.active_path(profile),
      gaps: Enum.map(Planning.gap_analysis(profile).gaps, & &1.skill.name)
    }
  end

  @doc """
  Turns raw actions (maps from the AI or the rules) into actions on this
  profile. Anything not allowed on the tab, unknown, or past the cap comes
  back in `rejected` as a sentence for the learner.
  """
  @spec resolve(list(), section(), context()) :: proposal()
  def resolve(raw, section, context) when is_list(raw) do
    {actions, rejected} =
      Enum.reduce(raw, {[], []}, fn entry, {actions, rejected} ->
        case resolve_one(entry, section, context) do
          {:ok, action} -> {add_unique(actions, action), rejected}
          {:error, message} -> {actions, [message | rejected]}
        end
      end)

    actions = Enum.reverse(actions)

    capped =
      if length(actions) > @max_actions,
        do: ["One command can make at most #{@max_actions} changes; the rest were left out."],
        else: []

    %{actions: Enum.take(actions, @max_actions), rejected: rejected |> Enum.reverse() |> Enum.uniq() |> Kernel.++(capped)}
  end

  def resolve(_raw, _section, _context), do: %{actions: [], rejected: []}

  defp add_unique(actions, action) do
    if Enum.any?(actions, &(&1.kind == action.kind and &1.args == action.args)), do: actions, else: [action | actions]
  end

  defp resolve_one(%{"kind" => "unknown", "text" => text}, _section, _context),
    do: {:error, "Couldn't read \"#{Cast.text(text, 60)}\". Try for example \"add Rust as beginner\"."}

  defp resolve_one(%{"kind" => kind} = entry, section, context) when is_binary(kind) do
    case @kinds[kind] do
      nil -> {:error, "I can't do that here."}
      kind -> if kind in @allowed[section], do: build(kind, entry, context), else: {:error, elsewhere(kind)}
    end
  end

  defp resolve_one(_entry, _section, _context), do: {:error, "I can't do that here."}

  defp elsewhere(kind) do
    tabs = for {section, kinds} <- @allowed, kind in kinds, do: String.capitalize(Atom.to_string(section))
    "That change is made on the #{Enum.join(Enum.sort(tabs), " or ")} tab."
  end

  defp build(:add_skill, entry, context) do
    with {:ok, skill} <- skill(entry, context) do
      level = Cast.level(entry["level"]) || :beginner
      verb = if has_skill?(context.profile, skill.id), do: "Set", else: "Add"
      {:ok, action(:add_skill, "#{verb} #{skill.name} at #{Level.label(level)}", %{skill_id: skill.id, level: level})}
    end
  end

  defp build(:remove_skill, entry, context) do
    with {:ok, skill} <- skill(entry, context),
         true <- has_skill?(context.profile, skill.id) || {:error, "#{skill.name} isn't in your skills."} do
      {:ok, action(:remove_skill, "Remove #{skill.name} from your skills", %{skill_id: skill.id}, true)}
    end
  end

  defp build(:set_time, entry, _context) do
    args =
      Map.reject(
        %{
          minutes_per_day: Cast.int(entry["minutes_per_day"], 10, 480),
          days_per_week: Cast.int(entry["days_per_week"], 1, 7)
        },
        fn {_key, value} -> is_nil(value) end
      )

    case args do
      empty when map_size(empty) == 0 -> {:error, "Say how many minutes a day or days a week."}
      args -> {:ok, action(:set_time, time_label(args), args)}
    end
  end

  defp build(:add_goal, %{"template" => key}, _context) when is_binary(key) do
    case GoalTemplates.fetch(key) do
      {:ok, template} -> {:ok, action(:add_goal, "Add goal: #{template.title}", %{template: template.key})}
      :error -> {:error, "There is no ready-made goal called \"#{Cast.text(key, 40)}\"."}
    end
  end

  defp build(:add_goal, entry, _context) do
    case Cast.text(entry["title"], 120) do
      nil -> {:error, "Say what the goal is."}
      title -> {:ok, action(:add_goal, "Add goal: #{title}", %{title: title})}
    end
  end

  defp build(:add_target, entry, context) do
    with {:ok, goal} <- goal(entry, context),
         {:ok, skill} <- skill(entry, context) do
      level = Cast.level(entry["level"]) || :intermediate
      label = "Add #{skill.name} (#{Level.label(level)}) to \"#{goal.title}\""
      {:ok, action(:add_target, label, %{goal_id: goal.id, skill_id: skill.id, level: level})}
    end
  end

  defp build(:remove_target, entry, context) do
    with {:ok, goal} <- goal(entry, context),
         {:ok, skill} <- skill(entry, context),
         true <-
           Enum.any?(goal.targets, &(&1.skill_id == skill.id)) ||
             {:error, "#{skill.name} isn't a target of \"#{goal.title}\"."} do
      {:ok,
       action(
         :remove_target,
         "Remove #{skill.name} from \"#{goal.title}\"",
         %{goal_id: goal.id, skill_id: skill.id},
         true
       )}
    end
  end

  defp build(:skip_gap, entry, context) do
    with {:ok, skill} <- skill(entry, context) do
      {:ok, action(:skip_gap, "Leave #{skill.name} out of your gaps", %{skill_id: skill.id}, true)}
    end
  end

  defp build(:learn_extra, entry, context) do
    with {:ok, skill} <- skill(entry, context) do
      level = Cast.level(entry["level"]) || :intermediate

      {:ok,
       action(:learn_extra, "Also learn #{skill.name} to #{Level.label(level)}", %{skill_id: skill.id, level: level})}
    end
  end

  defp build(kind, _entry, %{path: nil}) when kind in [:replan, :pause, :resume], do: {:error, "Start a path first."}

  defp build(:pause, _entry, %{path: %{paused_on: %Date{}}}), do: {:error, "Your path is already paused."}
  defp build(:pause, _entry, _context), do: {:ok, action(:pause, "Pause your path", %{})}
  defp build(:resume, _entry, %{path: %{paused_on: nil}}), do: {:error, "Your path isn't paused."}
  defp build(:resume, _entry, _context), do: {:ok, action(:resume, "Resume your path", %{})}

  defp build(:replan, _entry, _context),
    do: {:ok, action(:replan, "Update your path to your goals (finished steps stay)", %{})}

  defp action(kind, label, args, destructive? \\ false),
    do: %Action{kind: kind, label: label, args: args, destructive?: destructive?}

  defp skill(entry, context) do
    name = Cast.text(entry["skill"], 60)

    case name && Catalog.lookup(context.index, name) do
      nil when is_nil(name) -> {:error, "Say which skill."}
      nil -> {:error, "\"#{name}\" isn't in the skill catalog."}
      skill -> {:ok, skill}
    end
  end

  defp goal(entry, context) do
    open = Enum.filter(context.profile.goals, &is_nil(&1.completed_on))
    wanted = entry["goal"] |> Cast.text(120) |> then(&(&1 && String.downcase(&1)))

    case {wanted, open} do
      {_wanted, []} -> {:error, "Add a goal first."}
      {nil, [goal]} -> {:ok, goal}
      {nil, goals} -> {:error, "Say which goal: #{Enum.map_join(goals, ", ", & &1.title)}."}
      {wanted, goals} -> find_goal(goals, wanted)
    end
  end

  defp find_goal(goals, wanted) do
    case Enum.find(goals, &String.contains?(String.downcase(&1.title), wanted)) do
      nil -> {:error, "No open goal matches \"#{wanted}\"."}
      goal -> {:ok, goal}
    end
  end

  defp has_skill?(profile, skill_id), do: Enum.any?(profile.skills, &(&1.skill_id == skill_id))

  defp time_label(args) do
    [
      args[:minutes_per_day] && "#{args.minutes_per_day} min a day",
      args[:days_per_week] && "#{args.days_per_week} days a week"
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(", ")
    |> then(&"Study #{&1}")
  end

  @doc """
  Applies the picked actions in order (a re-plan last, so it sees the other
  changes), each on a freshly loaded profile. One failing action does not
  stop the rest.
  """
  @spec apply(pos_integer(), [Action.t()]) :: %{applied: [String.t()], failed: [String.t()]}
  def apply(profile_id, actions) do
    {replans, others} = Enum.split_with(actions, &(&1.kind == :replan))

    (others ++ replans)
    |> Enum.reduce(%{applied: [], failed: []}, fn action, acc ->
      profile = Profiles.get_profile!(profile_id)

      case run(action, profile) do
        :ok -> %{acc | applied: [action.label | acc.applied]}
        {:error, reason} -> %{acc | failed: ["#{action.label}: #{reason_text(reason)}" | acc.failed]}
      end
    end)
    |> Map.new(fn {key, list} -> {key, Enum.reverse(list)} end)
  end

  defp run(%Action{kind: :add_skill, args: args}, profile),
    do: ok(Profiles.put_skill(profile, Map.put(args, :source, :manual)))

  defp run(%Action{kind: :remove_skill, args: args}, profile), do: Profiles.remove_skill(profile, args.skill_id)
  defp run(%Action{kind: :set_time, args: args}, profile), do: ok(Profiles.update_profile(profile, args))

  defp run(%Action{kind: :add_goal, args: %{template: key}}, profile),
    do: ok(Profiles.create_goal_from_template(profile, key))

  defp run(%Action{kind: :add_goal, args: %{title: title}}, profile) do
    targets = Enum.map(Profiles.suggest_targets(title), &%{skill_id: &1.skill_id, level: &1.level})
    ok(Profiles.create_goal(profile, %{kind: :project, title: title, targets: targets}))
  end

  defp run(%Action{kind: :add_target, args: args}, profile) do
    with {:ok, goal} <- own_goal(profile, args.goal_id), do: ok(Profiles.put_goal_target(goal, args.skill_id, args.level))
  end

  defp run(%Action{kind: :remove_target, args: args}, profile) do
    with {:ok, goal} <- own_goal(profile, args.goal_id), do: ok(Profiles.remove_goal_target(goal, args.skill_id))
  end

  defp run(%Action{kind: :skip_gap, args: args}, profile), do: ok(Profiles.exclude_gap_skill(profile, args.skill_id))

  defp run(%Action{kind: :learn_extra, args: args}, profile),
    do: ok(Profiles.include_gap_skill(profile, args.skill_id, args.level))

  defp run(%Action{kind: kind}, profile) when kind in [:pause, :resume, :replan] do
    case Planning.active_path(profile) do
      nil -> {:error, :no_path}
      path -> run_path(kind, path, profile)
    end
  end

  defp run_path(:pause, path, _profile), do: ok(Planning.pause_path(path))
  defp run_path(:resume, path, _profile), do: ok(Planning.resume_path(path))

  defp run_path(:replan, path, profile) do
    tree = Catalog.tree()
    %{diff: diff, plan: plan} = Planning.path_changes(path, profile, Planning.gap_analysis(profile, tree), tree)
    if PathDiff.empty?(diff), do: :ok, else: ok(Planning.replan(path, profile, plan, diff))
  end

  # Goal ids come from resolve, but the goal may have gone since; it must still be this profile's.
  defp own_goal(profile, goal_id) do
    case Enum.find(profile.goals, &(&1.id == goal_id)) do
      nil -> {:error, :goal_gone}
      goal -> {:ok, goal}
    end
  end

  defp ok({:ok, _value}), do: :ok
  defp ok({:error, reason}), do: {:error, reason}

  defp reason_text(%Ecto.Changeset{} = changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, opts} ->
      Enum.reduce(opts, message, fn {key, value}, acc -> String.replace(acc, "%{#{key}}", to_string(value)) end)
    end)
    |> Enum.flat_map(fn {_field, messages} -> List.wrap(messages) end)
    |> Enum.join("; ")
  end

  defp reason_text(:goal_gone), do: "that goal no longer exists"
  defp reason_text(:no_path), do: "there is no active path"
  defp reason_text(:already_paused), do: "the path is already paused"
  defp reason_text(:not_paused), do: "the path isn't paused"
  defp reason_text(_reason), do: "it couldn't be saved"
end
