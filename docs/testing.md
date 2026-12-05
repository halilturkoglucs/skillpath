# How SkillPath is tested

## Workflow

Test first where the behaviour can be stated before the code exists: write
the failing test, watch it fail for the right reason, write the code, then
run the whole suite. Commits from the review onward follow this, and
`git log -p` shows the test and the code landing in the same commit.

Before every commit, `mix precommit` runs: compile with warnings as errors,
format, Credo strict, Sobelow, dependency audit and the test suite.
`mix check` adds Dialyzer.

## Layers

| Layer | Where | What it covers | Command |
|---|---|---|---|
| Unit | `test/skill_path/**` | Pure functions: the tree, gap analysis, plan building, progress, path diffs, AI answer parsing, backoff | `mix test` |
| Integration | `test/skill_path/*_test.exs`, `test/skill_path/ai/runner_test.exs` | Contexts against a real SQLite database in the Ecto sandbox; the AI runner with a scripted fake LLM (retries, fallback, chaos switch, run log) | `mix test` |
| User stories | `test/stories/`, `test/skill_path_web/live/` | A learner's flow through the LiveViews, as they click it: set up a profile with the AI on, partly working and offline; log progress; change a path; complete goals | `mix test` |
| Edge cases | `describe "edge cases"` blocks and `test/skill_path/ai/edge_cases_test.exs` | Empty and unknown input, parent loops and orphans in the tree, malformed or oversized LLM answers, instructions hidden in model output, every AI failure reason shown in plain words | `mix test` |
| Browser end-to-end | `test/e2e/` (tagged `:e2e`, excluded by default) | Real Chromium through PhoenixTest and Playwright: onboarding from a name to a started path; the session timer, notes and stop; the duration sliders for logging time and marking a step done; pause and resume; comparing plans; the assistant box with the AI down; times in the browser's time zone (Tokyo) | `mix test.e2e` |
| Load | `test/load/` (tagged `:load`, excluded by default) | A 10,000-skill catalog through analysis and three plans, with a check that doubling the input about doubles the time; 10,000 name lookups; a 20,000-deep parent chain; 50 AI requests at once; 30 learners loading pages at once | `mix test.load` |

## The LLM in tests

No test calls a real model. `config/test.exs` routes every AI job to
`SkillPath.AI.FakeProvider`, which is offline by default. A test can
script it to answer, fail on given attempts, or answer in part, so each
story says which of those it covers. The runner's sleep is injected, so
backoff is checked without waiting.

## What is not covered

Browser tests run one at a time (SQLite allows one writer) and only in
Chromium. They need Node and Playwright in `assets/`:

    npm --prefix assets ci
    npx --prefix assets playwright install chromium
    mix test.e2e

`PW_SCREENSHOT=true` or `PW_TRACE=true` keeps a screenshot or a Playwright
trace of failing tests. File uploads and GitHub imports are covered by
LiveView tests only.

Load numbers come from one laptop, so the load suite checks time budgets
and how time grows with input size, not absolute speed.
