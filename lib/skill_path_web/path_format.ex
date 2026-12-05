defmodule SkillPathWeb.PathFormat do
  @moduledoc "Small formatting helpers shared by the path, plan, Today and step pane components."

  import SkillPathWeb.SharedComponents, only: [duration_text: 1]

  @type step_state :: :running | :done | :known | :in_progress | :not_started

  @doc "Minutes from a form value, or `fallback` when it is not a positive whole number."
  @spec form_minutes(term(), pos_integer()) :: pos_integer()
  def form_minutes(value, _fallback) when is_integer(value), do: value

  def form_minutes(value, fallback) when is_binary(value) do
    case Integer.parse(value) do
      {minutes, ""} when minutes > 0 -> minutes
      _invalid -> fallback
    end
  end

  def form_minutes(_value, fallback), do: fallback

  @doc "The learner's pace in a few words, such as \"20% slower than estimated\"."
  @spec pace_short(float()) :: String.t()
  def pace_short(pace) when pace > 1.05, do: "#{round((pace - 1) * 100)}% slower than estimated"
  def pace_short(pace) when pace < 0.95, do: "#{round((1 - pace) * 100)}% faster than estimated"
  def pace_short(_pace), do: "as estimated"

  @doc "Where a step stands, given whether its session is running."
  @spec step_state(map(), boolean()) :: step_state()
  def step_state(_step, true), do: :running
  def step_state(%{status: :done}, _running), do: :done
  def step_state(%{status: :skipped}, _running), do: :known
  def step_state(%{logged_minutes: logged}, _running) when logged > 0, do: :in_progress
  def step_state(_step, _running), do: :not_started

  @doc "A step state in words."
  @spec state_label(step_state()) :: String.t()
  def state_label(:running), do: "session running"
  def state_label(:done), do: "done"
  def state_label(:known), do: "already known"
  def state_label(:in_progress), do: "in progress"
  def state_label(:not_started), do: "not started"

  @doc "The badge class for a step state."
  @spec state_class(step_state()) :: String.t()
  def state_class(:running), do: "badge-primary"
  def state_class(:done), do: "badge-success"
  def state_class(:known), do: "badge-success badge-outline"
  def state_class(:in_progress), do: "badge-info"
  def state_class(:not_started), do: "badge-ghost"

  @doc "How many daily sessions some minutes take, such as \"3 sessions of 20 min\"."
  @spec sessions(non_neg_integer(), pos_integer()) :: String.t()
  def sessions(minutes, per_day) do
    case ceil(minutes / per_day) do
      1 -> "1 session"
      n -> "#{n} sessions of #{duration_text(per_day)}"
    end
  end
end
