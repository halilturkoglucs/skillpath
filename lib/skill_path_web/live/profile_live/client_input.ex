defmodule SkillPathWeb.ProfileLive.ClientInput do
  @moduledoc """
  Values the browser sends to the profile page, checked against what the
  page shows. An id that is not a step, skill, gap or goal on this page
  reads as nil or is dropped, so a forged event cannot reach other data.
  No atoms are created from client text.
  """
  alias Phoenix.LiveView.Socket
  alias SkillPath.Planning

  @doc "A step id from the client, only if it is a step of the active path."
  @spec step_id(Socket.t(), term()) :: pos_integer() | nil
  def step_id(%{assigns: %{active_path: nil}}, _id), do: nil

  def step_id(socket, id) do
    with {int, ""} <- Integer.parse(to_string(id)),
         true <- Enum.any?(socket.assigns.active_path.steps, &(&1.id == int)) do
      int
    else
      _invalid -> nil
    end
  end

  @doc ~s{Every id of a list (`"skills"`, `"gaps"` or `"goals"`) the page shows.}
  @spec selectable_ids(Socket.t(), String.t()) :: [pos_integer()]
  def selectable_ids(socket, "skills"), do: Enum.map(socket.assigns.profile.skills, & &1.skill_id)
  def selectable_ids(socket, "gaps"), do: Enum.map(socket.assigns.gaps.gaps, & &1.skill.id)
  def selectable_ids(socket, "goals"), do: Enum.map(socket.assigns.profile.goals, & &1.id)

  @doc """
  Ids from the client for a list (`"skills"`, `"gaps"` or `"goals"`), kept
  only if they are on this page.
  """
  @spec chosen_ids(Socket.t(), String.t(), map() | list()) :: [pos_integer()]
  def chosen_ids(socket, list, %{"id" => id}), do: chosen_ids(socket, list, [id])

  def chosen_ids(socket, list, ids) when is_list(ids) do
    allowed = MapSet.new(selectable_ids(socket, list))

    for id <- ids, {int, ""} <- [Integer.parse(to_string(id))], MapSet.member?(allowed, int), uniq: true, do: int
  end

  @doc "The ticked ids of a list, kept only if they are on this page."
  @spec checked_ids(Socket.t(), String.t()) :: [pos_integer()]
  def checked_ids(socket, list), do: chosen_ids(socket, list, MapSet.to_list(socket.assigns.checked[list]))

  @doc "One of this profile's goals by an id from the client, or nil."
  @spec find_goal(Socket.t(), term()) :: SkillPath.Profiles.Goal.t() | nil
  def find_goal(socket, goal_id) do
    case Integer.parse(to_string(goal_id)) do
      {id, ""} -> Enum.find(socket.assigns.profile.goals, &(&1.id == id))
      _invalid -> nil
    end
  end

  @doc "A path strategy by its name from the client, without creating atoms; `default` otherwise."
  @spec parse_strategy(term(), atom()) :: atom()
  def parse_strategy(value, default),
    do: Enum.find(Planning.Builder.strategies(), default, &(Atom.to_string(&1) == value))

  @doc "A session id from the client, only if it is listed in the step pane."
  @spec pane_session_id(Socket.t(), term()) :: pos_integer() | nil
  def pane_session_id(socket, id) do
    with {int, ""} <- Integer.parse(to_string(id)),
         true <- Enum.any?(socket.assigns.pane.sessions, &(&1.id == int)) do
      int
    else
      _invalid -> nil
    end
  end
end
