defmodule SkillPathWeb.FeatureCase do
  @moduledoc """
  Browser end-to-end tests: PhoenixTest driving real Chromium through
  Playwright, against the test server on port 4002.

  Tagged `:e2e` and left out of `mix test`; run them with `mix test.e2e`.
  They need Node and Playwright in `assets/` (`npm --prefix assets ci`,
  then `npx --prefix assets playwright install chromium`). Each test runs
  in its own Ecto sandbox, shared with the LiveViews it opens. Tests run
  one at a time: SQLite allows one writer.

  The AI routes to the offline fake provider, as in every other test, so
  AI features answer with their rule-based versions.
  """
  use ExUnit.CaseTemplate

  using opts do
    quote do
      use PhoenixTest.Playwright.Case, unquote(Keyword.put_new(opts, :async, false))
      use SkillPathWeb, :verified_routes

      import SkillPathWeb.FeatureCase

      @moduletag :e2e
    end
  end

  @doc "Visits a page and waits until its LiveView is connected."
  def visit_live(conn, path) do
    conn
    |> PhoenixTest.visit(path)
    |> PhoenixTest.assert_has("[data-phx-main].phx-connected")
  end
end
