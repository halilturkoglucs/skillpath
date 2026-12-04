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
| Load | `test/load/` (tagged `:load`, excluded by default) | A 10,000-skill catalog through analysis and three plans, with a check that doubling the input about doubles the time; 10,000 name lookups; a 20,000-deep parent chain; 50 AI requests at once; 30 learners loading pages at once | `mix test.load` |

## The LLM in tests

No test calls a real model. `config/test.exs` routes every AI job to
`SkillPath.AI.FakeProvider`, which is offline by default. A test can
script it to answer, fail on given attempts, or answer in part, so each
story says which of those it covers. The runner's sleep is injected, so
backoff is checked without waiting.

## What is not covered

**Browser end-to-end tests are skipped** to fit the five-day window.
LiveView tests drive the same server code a browser does (events, forms,
async results), but not the JavaScript hooks: the session timer, the
duration slider and the elapsed-time counter. These were checked by hand
in a browser with Playwright during development; a Wallaby or Playwright
suite would be the next step.

Load numbers come from one laptop, so the load suite checks time budgets
and how time grows with input size, not absolute speed.
