# Project: Proxify Hackathon 2026 — "Go beyond your stack"

Skill-learning-path service built in an unfamiliar stack. Full brief: `docs/challenge-brief.md`. Slack Q&A notes: `docs/hackathon-notes.md`.

## Hard constraints (entry is discarded if broken)

- Stack: **Rust or Elixir only** (distance tier: Far). Chosen stack: **Elixir (Phoenix LiveView)**. Record as D1 in `.worklog/README.md`.
- Solo. No client code or client data anywhere (repo, video, examples).
- No code written before kick-off (4 Dec 2026, 09:00 CET). Public libraries/templates/generators are fine.
- Never commit secrets: no keys, tokens or `.env` values in the repo, logs, or data the service stores. API keys come from env vars only; keep `.env` in `.gitignore`.
- Deadline: **Wed 9 Dec 2026, 09:00 CET**. Main branch as it stands then is what gets scored.

## The five core capabilities (all must appear working in the 3-minute demo)

1. **Skill profile**: store a user's skills, levels, experience and goal (role, project or new stack).
2. **Gap analysis**: list missing skills for the goal, starting from `skills.json` (id, name, parent_id tree). Skills can be added or removed.
3. **Learning path**: show the path to acquire the missing skills, with how long each step takes.
4. **Progress check**: say when a step is done, what comes next, and what happens if the path changes.
5. **Agent feature**: show how an LLM/agent changes the experience.

Scoring: the five capabilities in the video, then **how idiomatic the code is for the stack**, then **how well the agent feature works, including when the LLM call fails**. Always build and test a graceful fallback path for LLM failure (timeout, bad output, missing key). Extensions only break ties.

## Decision log rules (`.worklog/README.md`)

- Each real decision gets an ID: D1, D2, ... in order made.
- Add the log entry in the same commit as the first code that carries it out, or earlier. Never write it at the end.
- Every commit that carries out a decision ends with a trailer line: `Decision: D4` (one line per decision).
- Fill the "Agent's role" field honestly: what was asked, where the human steered or overruled.
- Keep the file under 200 lines. No names or personal details in it. Delete the template's example block before submitting.

## Git rules

- Never squash, rebase, amend pushed commits, or force-push. History is scored.
- No `Co-Authored-By` or any AI attribution in commits.
- Small, frequent commits so the worklog visibly grows over five days.

## Submission artifacts to keep in mind

- `README.md` (ours, not the kit's): names the stack, explains how to run locally, explains any network/LLM call.
- Agent files: this `CLAUDE.md`, any `.claude/` config, plus redacted session logs (remove local paths, emails, account IDs).
- Demo video ≤ 3 minutes, screen recording only.

## Tooling

- Elixir 1.20.5 / OTP 29, Phoenix installer 1.8.17, Postgres via Postgres.app.
- Tidewave MCP: configured in `.mcp.json`; needs `mix phx.server` running. Use it for project eval, docs lookup, logs and SQL.
- Run `mix precommit` before every commit (format, Credo strict, Sobelow, mix_audit, tests). `mix check` adds Dialyzer.
- Playwright MCP is available for driving the LiveView UI and checking the demo flow.
