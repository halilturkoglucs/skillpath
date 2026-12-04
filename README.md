# SkillPath

A service that takes a developer's current skills and a goal (a role, a project or a new stack) and returns a personal learning path they can work through step by step.

Built for the Proxify Hackathon 2026, "Go beyond your stack" challenge.

**Stack:** Elixir, Phoenix LiveView, Ecto with SQLite.

## Run it locally

Requirements: Elixir 1.17+ and Erlang/OTP 26+ (for example `brew install elixir` on macOS). No database server is needed.

```
mix setup
mix phx.server
```

`mix setup` creates the SQLite database and seeds the skill catalog from `skills.json`. Then open http://localhost:4000: create a profile, add skills, pick up to three goals and see the combined goal.

Checks: `mix precommit` (compile with warnings as errors, format, Credo strict, Sobelow, dependency audit, tests). `mix check` adds Dialyzer.

## Status

Updated with every feature commit. Full plan: [`docs/plan.md`](docs/plan.md).

| Area | State |
|---|---|
| Skill catalog (kit graph + Elixir/Rust custom skills, aliases, search, tree traversal) | Done |
| 1. Skill profile: profiles, several home stacks, daily minutes and days per week, skills with levels (search by name or alias, add custom skills) | Done (manual entry) |
| 1. Onboarding imports (CSV, CV, GitHub, review screen) | Not started |
| Preferences ("what matters to you") and up to 3 goals merged into one combined goal | Done (rule-based; AI reading of free text not started) |
| 2. Gap analysis: missing and below-level skills, implied parent levels, home-stack credit, foundational prerequisites, transfer from sibling skills; remove, restore or add skills | Done (rule-based) |
| 3. Learning path: three strategies (fastest, foundations first, learn by building), one recommended with a reason, time per step in daily sessions, finish date, start or switch a path | Done (rule-based) |
| 4. Progress check and drift detection | Not started |
| 5. Agent feature (retries, routing, fallback) | Not started |
| Security hardening around the LLM | Planned, see plan |

## Network and model calls

Work in progress. This section will list every network or model call the service makes.

## Repository layout

- `skills.json`: the skill graph from the starter kit.
- `.worklog/README.md`: decision log.
- `docs/challenge-brief.md`: the challenge brief from the starter kit.
- `CLAUDE.md`, `AGENTS.md`: coding agent instructions.
