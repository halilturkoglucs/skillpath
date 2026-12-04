defmodule SkillPath.AI.Provider do
  @moduledoc """
  An LLM that answers a prompt with JSON matching a schema.

  Errors say whether trying again could help:

  * `:transient`: a timeout, a crash or output that did not parse. The
    runner retries with backoff.
  * `:unavailable`: the provider is not there (CLI missing, server down)
    or refused for good (budget). The runner moves to the next provider.
  """

  @type error :: {:transient | :unavailable, String.t()}
  @type opts :: [timeout: pos_integer(), attempt: pos_integer(), system: String.t()]

  @callback complete(model :: term(), prompt :: String.t(), schema :: map(), opts()) ::
              {:ok, map()} | {:error, error()}

  @callback label(model :: term()) :: String.t()
end
