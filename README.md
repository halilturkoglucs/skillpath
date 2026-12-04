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

Then open http://localhost:4000.

## Network and model calls

Work in progress. This section will list every network or model call the service makes.

## Repository layout

- `skills.json`: the skill graph from the starter kit.
- `.worklog/README.md`: decision log.
- `docs/challenge-brief.md`: the challenge brief from the starter kit.
- `CLAUDE.md`, `AGENTS.md`: coding agent instructions.
