defmodule SkillPath.AI.Providers.ClaudeCLI do
  @moduledoc """
  The local Claude Code CLI in print mode, signed in on this machine: no API
  key or environment variable is read by this app.

  Locked down (decision D9): no tools, no MCP servers, no settings, hooks or
  skills, no saved session, a JSON schema for the answer and a spending cap.
  It runs in an empty temporary folder, as an argument list (no shell
  string), with stdin closed. Learner text travels inside the prompt as
  data. A call that overruns its timeout is killed.
  """
  @behaviour SkillPath.AI.Provider

  @budget_usd "0.25"

  @doc "Whether the `claude` CLI is installed; sign-in is only known on first use."
  @spec status() :: {:ok, String.t()} | {:error, String.t()}
  def status do
    if System.find_executable("claude"),
      do: {:ok, "Installed. Uses your Claude Code sign-in; no API key."},
      else: {:error, "Not installed. Install Claude Code and sign in to use it."}
  end

  @impl true
  def label(model), do: "Claude #{String.capitalize(to_string(model))}"

  @impl true
  def complete(model, prompt, schema, opts) do
    case System.find_executable("claude") do
      nil -> {:error, {:unavailable, "the claude CLI is not installed"}}
      exe -> exe |> args(model, prompt, schema, opts) |> run(Keyword.fetch!(opts, :timeout))
    end
  end

  defp args(exe, model, prompt, schema, opts) do
    # `sh -c 'exec "$0" "$@" < /dev/null'` closes stdin; the arguments are
    # passed as positional parameters, never parsed by the shell.
    [
      "-c",
      ~s(exec "$0" "$@" < /dev/null),
      exe,
      "-p",
      "--output-format",
      "json",
      "--tools",
      "",
      "--strict-mcp-config",
      "--setting-sources",
      "",
      "--disable-slash-commands",
      "--no-session-persistence",
      "--model",
      to_string(model),
      "--max-budget-usd",
      @budget_usd,
      "--json-schema",
      Jason.encode!(schema),
      "--system-prompt",
      Keyword.fetch!(opts, :system),
      prompt
    ]
  end

  # The folder is a fixed name under the system temp dir, never user input.
  # sobelow_skip ["Traversal.FileModule"]
  defp run(args, timeout) do
    dir = Path.join(System.tmp_dir!(), "skill_path_ai")
    File.mkdir_p!(dir)

    port =
      Port.open({:spawn_executable, System.find_executable("sh")}, [
        :binary,
        :exit_status,
        args: args,
        cd: dir
      ])

    port |> collect([], System.monotonic_time(:millisecond) + timeout) |> parse()
  end

  defp collect(port, acc, deadline) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {^port, {:data, data}} -> collect(port, [acc, data], deadline)
      {^port, {:exit_status, 0}} -> {:ok, IO.iodata_to_binary(acc)}
      {^port, {:exit_status, code}} -> {:exit, code, IO.iodata_to_binary(acc)}
    after
      remaining ->
        kill(port)
        :timeout
    end
  end

  defp kill(port) do
    with {:os_pid, pid} <- Port.info(port, :os_pid) do
      System.cmd("kill", ["-9", Integer.to_string(pid)], stderr_to_stdout: true)
    end

    Port.close(port)
  catch
    :error, :badarg -> :ok
  end

  defp parse(:timeout), do: {:error, {:transient, "timed out"}}

  defp parse({:exit, code, output}) do
    case decode(output) do
      {:ok, %{"subtype" => "error_max_budget_usd"}} -> {:error, {:unavailable, "spending cap reached"}}
      _other -> {:error, {:transient, "the CLI exited with status #{code}"}}
    end
  end

  defp parse({:ok, output}) do
    case decode(output) do
      {:ok, %{"is_error" => false, "structured_output" => %{} = answer}} -> {:ok, answer}
      {:ok, %{"subtype" => "error_max_budget_usd"}} -> {:error, {:unavailable, "spending cap reached"}}
      {:ok, %{"is_error" => true}} -> {:error, {:transient, "the model returned an error"}}
      _other -> {:error, {:transient, "the answer was not the JSON asked for"}}
    end
  end

  defp decode(output), do: Jason.decode(output)
end
