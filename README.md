# SkillPath

A service that takes a developer's current skills and a goal (a role, a project or a new stack) and returns a personal learning path they can work through step by step.

Built for the Proxify Hackathon 2026, "Go beyond your stack" challenge.

**Stack:** Elixir, Phoenix LiveView, Ecto with SQLite.

## Run it locally

Requirements: Elixir 1.18+ and Erlang/OTP 26+, built and tested on Elixir 1.20 / OTP 29 (for example `brew install elixir` on macOS). No database server is needed.

```
mix setup
mix phx.server
```

`mix setup` creates the SQLite database, seeds the skill catalog from `skills.json` (read at seed time and checked row by row; set `SKILLS_JSON` to use another file of the same shape) and adds a made-up "Sample learner" 12 days into a path, to try every feature at once. Then open http://localhost:4000: create a profile, add skills, pick up to three goals and see the combined goal.

AI is optional. Every feature works without it, on rules. To use an LLM, have any of these: a signed-in [Claude Code](https://claude.com/claude-code) CLI (`claude`), an Anthropic API key exported as `ANTHROPIC_API_KEY` before `mix phx.server` (read from the environment only, never stored), or a local [Ollama](https://ollama.com) with `gpt-oss:20b` pulled. The AI page (`/ai`) shows which ones are ready.

Skill taxonomy: `skills.json` is used unchanged, with its ids and structure, so the service works with the original data. The kit has no Elixir or Rust entries, so seven skills are added beside it, in code (`SkillPath.Catalog.Graph`), with ids from 100001 up: Elixir, with children Phoenix, OTP, Ecto, Phoenix LiveView and ExUnit, and Rust. Learners can also add their own skills from the app. More skills, parents or children, can go into `skills.json` itself (or a file named by `SKILLS_JSON`) and are picked up by the next `mix setup` or `mix run priv/repo/seeds.exs`.

Environment variables, all optional for local use:

| Variable | What it does |
|---|---|
| `ANTHROPIC_API_KEY` | Turns on the Anthropic API provider. Without it that provider is skipped with "no ANTHROPIC_API_KEY is set" on the AI page and in the run log, and the next provider or the rule-based version answers. Nothing crashes. |
| `SKILLS_JSON` | Path to a skills file of the same shape as `skills.json`. |
| `PORT` | HTTP port, default 4000. |

What the LLM calls are for: drafting a profile from plain words or a CV, asking follow-up questions, suggesting goal targets, writing study plans for a step, advising on progress ("How am I doing?") and turning plain-words requests into changes the learner reviews. Each one has a rule-based version used when no LLM answers.

There are no accounts or logins: it is a single-user app that runs on your machine, with profiles to switch between (D10). Do not expose it on a network as is.

Checks: `mix precommit` (compile with warnings as errors, format, Credo strict, Sobelow, dependency audit, tests). `mix check` adds Dialyzer.

## Status

Updated with every feature commit. Full plan: [`docs/plan.md`](docs/plan.md).

| Area | State |
|---|---|
| Skill catalog (kit graph + Elixir/Rust custom skills, aliases, search, tree traversal); `skills.json` read at seed time: bad rows, repeats, orphans and parent loops are skipped or fixed with a warning, re-seeding keeps skills in use | Done |
| 1. Skill profile: profiles, several home stacks, daily minutes and days per week, skills with levels (search by name or alias, add custom skills) | Done (manual entry) |
| 1. Onboarding: create with a name only; basics behind a button in setup; three-step setup (about you, AI follow-up questions, AI profile draft), review checklist before saving; sources: your words, pasted text, up to 3 uploaded files (PDF incl. LinkedIn/Proxify export, Word, text, skills CSV), public GitHub repos; conflicts between sources shown | Done (AI with rule-based fallback, AI answers cached) |
| 1. Sources after setup: a Sources page (from Current skills) adds files, pasted text or GitHub at any time; review shows what is new or differs from the profile, nothing saved until confirmed | Done (AI or word matching for text) |
| Preferences ("what matters to you") and up to 3 goals merged into one combined goal; goals editable with their target skills, targets pre-filled from the goal's own words | Done (AI with rule-based fallback; skills named in onboarding answers always join the goal) |
| 2. Gap analysis: grouped by area with prerequisites first, dependency panel per skill; missing and below-level skills, implied parent levels, home-stack credit, foundational prerequisites, transfer from sibling skills; remove, restore or add skills | Done (rule-based) |
| 3. Learning path: three strategies (fastest, foundations first, learn by building), one recommended with a reason, time per step in daily sessions, total study time in hours, finish date, realism check with a suggested daily time, start or switch a path (rescheduled when daily time changes) | Done (rule-based) |
| 4. Progress check: a Today card on every tab; a step pane with its session history, notes, early stops, time done and sessions left at your pace; edit or delete steps (deleted steps stay out of re-plans); "Mark done" confirms with the time taken; goals can be marked complete (with a warning about unfinished steps) and reopened; a Today panel with study sessions (timer, stop and log, or log time by hand), step states (not started, in progress, done, already known), pause and resume the path; mark steps done (with time taken) or already known, which raises skill levels; what's next; progress bar; pace from logged time, trusted more as more timed work backs it; drift vs schedule since the start date; re-plan with a diff (added / no longer needed) that keeps finished steps, with a revision history | Done (rule-based) |
| 5. Agent feature: one runner for every AI job, Claude CLI, Anthropic API (only with `ANTHROPIC_API_KEY`) and local Ollama, retries with backoff and jitter, routing by complexity, rule-based fallback, live attempt timeline, plain-language errors with next steps, partial answers kept and flagged; jobs: profile draft, follow-up questions, goal targets, step study plans, path advice, assistant requests | Done |
| 5. AI page (`/ai`): AI on/off, chaos switch (off, flaky, down), routing by complexity, provider check (Claude CLI installed, API key set or not, never shown, Ollama running and model pulled), answer cache size and empty, recent runs with each attempt in plain words | Done |
| 4/5. "How am I doing?" on the path: AI (or rules) explains drift, pace and pending re-plans, with actions (update the path, resume) wired to the page; advice clears when the path changes | Done |
| 5. Assistant box on every tab: plain-words requests become proposed changes from a per-tab allow-list, applied only when ticked (removals start unticked); 500 characters, 6 actions, 20 requests an hour per profile and 120 for all profiles, counted from the run log so restarts do not reset them; rules read the same commands without AI | Done |
| 4. Switching plans keeps finished steps, logged time, notes and sessions; plan comparison follows the plan in view (vs. recommended, fit per card) | Done |
| Browser end-to-end tests (`mix test.e2e`): onboarding to a started path, session timer, duration sliders, mark done, pause, plan comparison, assistant with the AI down; times shown in the learner's clock | Done |
| 4. Robust progress: a timer left running over 4 h asks how long you studied; a session stopped in two tabs logs once; other open tabs refresh on every change (PubSub); "today" follows your clock; the assistant's caps survive restarts and include a cap for all profiles | Done |
| Security around the LLM: no tools for the model, schema-checked JSON, catalog ids only, upload and GitHub guards, injection fixtures, propose-then-confirm assistant (D9, D18, D20) | Done |

### Extensions (tie-breakers)

| Extension | State |
| --- | --- |
| Accessibility: WCAG AA colour contrast in the light theme, skip link, visible focus ring, reduced motion, labelled controls, shapes as well as colours for levels | Done |
| Summary tiles (skills, goals, to learn, finish date) that link to each tab | Done |
| Tabbed profile page with the tab in the URL | Done |
| Every delete asks in a confirmation dialog; bulk select and delete for profiles, skills, gaps and goals | Done |
| Goal labels (G1, G2) show the goal title on hover and to screen readers, with a key | Done |

## Network and model calls

The service needs no API key, token or other secret. An Anthropic API key is optional. It makes these outside calls:

| Call | When | What is sent | If it fails |
|---|---|---|---|
| Local `claude` CLI (Claude Code, signed in by you) | AI features: onboarding questions and draft, step study plans, goal targets, path advice, the assistant box | The prompt: what you wrote or uploaded, your skill and goal names, and catalog skill names | Next provider, then the rule-based version; the page says why and what to do |
| `POST https://api.anthropic.com/v1/messages` | Only when `ANTHROPIC_API_KEY` is set in the environment, after the local CLI for the same model | The same prompt; the key goes only in the `x-api-key` header and is never stored, cached or logged | Next provider, then the rule-based version |
| Local Ollama at `localhost:11434` | When Claude is unavailable | The same prompt; it stays on your machine | Rule-based version |
| `GET https://api.github.com/users/<name>/repos` | Only when you give a GitHub name (setup or Sources) | The user name; no token | Setup carries on without GitHub; the page says why |
| Local `pdftotext` (Poppler, `brew install poppler`) | Reading an uploaded PDF | Nothing leaves the machine | Paste the text instead; the page says so |

Uploaded files are read once and not stored. AI answers are cached in memory (not on disk) for an hour, keyed by the exact prompt, so going back and forward does not ask the AI again. Rule-based answers are never cached, and the cache is skipped while the chaos switch is on.

## Next (outside this challenge's scope)

- **Semantic caching:** reuse an AI answer when a new prompt *means* the same as a cached one (embedding similarity above a threshold), not only when it is identical. Needs an embedding model and a vector index, and care that a near match never returns another learner's answer.
- Reading frameworks from GitHub repos' manifests (`mix.exs`, `package.json`), not just languages and topics.

## Tests

`mix test` runs the unit, integration, user-story and edge-case tests. `mix test.load` runs the load scenarios. `mix test.e2e` runs the browser tests in headless Chromium; they need Node once: `npm --prefix assets ci && npx --prefix assets playwright install chromium`. No test calls a real LLM. See `docs/testing.md` for the layers, and `docs/algorithms.md` for what the core costs.

## Repository layout

- `skills.json`: the skill graph from the starter kit.
- `.worklog/README.md`: decision log.
- `docs/challenge-brief.md`: the challenge brief from the starter kit.
- `CLAUDE.md`, `AGENTS.md`: coding agent instructions.
