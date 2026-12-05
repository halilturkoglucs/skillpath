defmodule SkillPathWeb.LiveSandbox do
  @moduledoc """
  Lets a LiveView share the Ecto sandbox of the browser test that opened it.

  Only active when `config :skill_path, :sandbox` names the sandbox module
  (test). The browser sends the test's sandbox metadata in its user agent;
  `Phoenix.Ecto.SQL.Sandbox` reads it in the endpoint for HTTP requests, and
  this hook does the same for the LiveView socket. Elsewhere it does nothing.
  """
  import Phoenix.LiveView

  alias Phoenix.Ecto.SQL.Sandbox

  def on_mount(:default, _params, _session, socket) do
    with sandbox when not is_nil(sandbox) <- Application.get_env(:skill_path, :sandbox),
         true <- connected?(socket),
         metadata when is_binary(metadata) <- get_connect_info(socket, :user_agent) do
      Sandbox.allow(metadata, sandbox)
    end

    {:cont, socket}
  end
end
