defmodule SkillPathWeb.LocalTime do
  @moduledoc """
  Shows stored UTC times in the learner's own clock time.

  The browser sends its UTC offset in minutes when the LiveView connects
  (`utc_offset` in `assets/js/app.js`); `on_mount/4` keeps it in the
  `:utc_offset` assign. Before the socket connects, and for any offset
  outside ±14 h, times show in UTC. The offset is today's, so a time from
  the other side of a daylight-saving change can be an hour off.
  """
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [connected?: 1, get_connect_params: 1]

  @max_offset 14 * 60

  def on_mount(:default, _params, _session, socket) do
    {:cont, assign(socket, :utc_offset, offset(socket))}
  end

  defp offset(socket) do
    with true <- connected?(socket),
         %{"utc_offset" => offset} when is_integer(offset) and abs(offset) <= @max_offset <-
           get_connect_params(socket) do
      offset
    else
      _no_offset -> 0
    end
  end

  @doc """
  Today's date on the learner's clock, which differs from UTC's for a few
  hours around midnight.

      iex> SkillPathWeb.LocalTime.today(9 * 60, ~U[2026-12-05 20:00:00Z])
      ~D[2026-12-06]
  """
  @spec today(integer(), DateTime.t()) :: Date.t()
  def today(offset, now \\ DateTime.utc_now()), do: now |> DateTime.shift(minute: offset) |> DateTime.to_date()

  @doc """
  Formats a UTC datetime in the learner's clock time.

      iex> SkillPathWeb.LocalTime.format(~U[2026-12-05 08:49:00Z], 60, "%H:%M")
      "09:49"
  """
  @spec format(DateTime.t() | NaiveDateTime.t(), integer(), String.t()) :: String.t()
  def format(%NaiveDateTime{} = time, offset, pattern),
    do: time |> DateTime.from_naive!("Etc/UTC") |> format(offset, pattern)

  def format(%DateTime{} = time, offset, pattern) do
    time |> DateTime.shift(minute: offset) |> Calendar.strftime(pattern)
  end
end
