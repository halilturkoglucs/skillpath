# Browser tests (`:e2e`) need Node, Playwright and Chromium in assets/: run them with `mix test.e2e`.
ExUnit.start(exclude: [:load, :e2e])
# Seeded once and committed, so the seed! calls in test setups only read
# and async tests do not wait on each other for SQLite's write lock.
SkillPath.Catalog.seed!()
Ecto.Adapters.SQL.Sandbox.mode(SkillPath.Repo, :manual)

if :e2e in Keyword.get(ExUnit.configuration(), :include, []) do
  {:ok, _} = PhoenixTest.Playwright.Supervisor.start_link()
  Application.put_env(:phoenix_test, :base_url, SkillPathWeb.Endpoint.url())
end
