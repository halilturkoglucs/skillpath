defmodule SkillPathWeb.AIAsync do
  @moduledoc """
  Runs AI jobs from a LiveView without blocking it. `start_ai/5` starts the
  job with `start_async/3`; the runner sends each attempt back as
  `{:ai_event, key, event}`, which `put_ai_event/3` adds to `@ai[key]` so
  the page shows live progress. `finish_ai/3` stores the result. If the
  task itself crashes, the job's rule-based fallback answers.

  The LiveView needs, for each key it uses:

      def handle_info({:ai_event, key, event}, socket), do: {:noreply, put_ai_event(socket, key, event)}
      def handle_async({:ai, key}, result, socket), do: ...finish_ai(socket, key, result)...
  """
  import Phoenix.Component, only: [assign: 3, update: 3]
  import Phoenix.LiveView, only: [start_async: 3]

  alias Phoenix.LiveView.Socket
  alias SkillPath.AI

  @type status :: %{
          state: :running | :done,
          job: module(),
          input: map(),
          events: list(),
          started_at: integer(),
          source: :ai | :rules | nil,
          provider: String.t() | nil,
          warnings: [String.t()],
          last_error: String.t() | nil,
          value: term()
        }

  @doc "Assigns an empty `@ai` map. Call it in `mount/3`."
  @spec init_ai(Socket.t()) :: Socket.t()
  def init_ai(socket), do: assign(socket, :ai, %{})

  @doc "Starts `job` on `input` under `key`. Options go to `SkillPath.AI.run/3`."
  @spec start_ai(Socket.t(), term(), module(), map(), keyword()) :: Socket.t()
  def start_ai(socket, key, job, input, opts \\ []) do
    live_view = self()

    status = %{
      state: :running,
      job: job,
      input: input,
      events: [],
      started_at: System.system_time(:millisecond),
      source: nil,
      provider: nil,
      warnings: [],
      last_error: nil,
      value: nil
    }

    socket
    |> update(:ai, &Map.put(&1, key, status))
    |> start_async({:ai, key}, fn -> AI.run(job, input, Keyword.merge(opts, notify: live_view, ref: key)) end)
  end

  @doc "Adds a progress event from the runner."
  @spec put_ai_event(Socket.t(), term(), term()) :: Socket.t()
  def put_ai_event(socket, key, event) do
    update(socket, :ai, fn ai ->
      case ai do
        %{^key => %{state: :running} = status} -> Map.put(ai, key, %{status | events: status.events ++ [event]})
        _other -> ai
      end
    end)
  end

  @doc """
  Stores the job's result from `handle_async/3` and returns it with the
  socket: `{value, source, socket}`.
  """
  @spec finish_ai(Socket.t(), term(), {:ok, map()} | {:exit, term()}) ::
          {term(), :ai | :rules, Socket.t()}
  def finish_ai(socket, key, {:ok, %{value: value, source: source} = result}) do
    {value, source, done(socket, key, value, Map.take(result, [:source, :provider, :warnings, :last_error, :cached?]))}
  end

  def finish_ai(socket, key, {:exit, _reason}) do
    %{job: job, input: input} = socket.assigns.ai[key]
    value = job.fallback(input)
    {value, :rules, done(socket, key, value, %{source: :rules, provider: nil, warnings: [], last_error: nil})}
  end

  @doc "Forgets a finished job, for example when its result was applied."
  @spec clear_ai(Socket.t(), term()) :: Socket.t()
  def clear_ai(socket, key), do: update(socket, :ai, &Map.delete(&1, key))

  defp done(socket, key, value, outcome) do
    update(socket, :ai, fn ai ->
      Map.update(ai, key, nil, &Map.merge(&1, Map.merge(outcome, %{state: :done, value: value})))
    end)
  end
end
