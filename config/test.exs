import Config

alias SkillPath.AI.FakeProvider
alias SkillPath.AI.Providers.Ollama
alias SkillPath.Imports.GitHub

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

config :skill_path, GitHub, plug: {Req.Test, GitHub}
config :skill_path, Ollama, plug: {Req.Test, Ollama}

# Tests never call a real LLM: every route is a fake that is unavailable,
# so AI jobs answer with their rule-based fallback unless a test says otherwise.
config :skill_path, SkillPath.AI.Router,
  routes: %{
    simple: [{FakeProvider, :unavailable}],
    complex: [{FakeProvider, :unavailable}]
  }

# In test we don't send emails
config :skill_path, SkillPath.Mailer, adapter: Swoosh.Adapters.Test

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :skill_path, SkillPath.Repo,
  database: Path.expand("../skill_path_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :skill_path, SkillPathWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "hzKiA9CaqM/JiUHaqQ0Z9rAcETehkemZyfT5UJMBevNx5OWpbsDdK1DyZtNPuZtz",
  server: false

# Tests opt in to the AI cache, so answers never leak between tests.
config :skill_path, :ai_cache, nil
# Profile ids repeat across sandboxed tests, so the hourly cap is off unless a test starts its own limiter.
config :skill_path, :assistant_limiter, nil

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false
