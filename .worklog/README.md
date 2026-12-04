# Work log

Record the decisions that shaped your solution, and why you made them. Pick real choices you had to weigh, not every small step. Judges and reviewers read this alongside your code, demo and agent files.

Keep it short: a few lines per field is enough. Don't put your name or other personal details in this file.

## Linking decisions to your git history

Every decision must be traceable in your commits. Follow these three rules:

1. **Give each decision an ID**: `D1`, `D2`, `D3`, and so on, in the order you make them.
2. **Log it when you make it.** Add the entry to this file in the same commit as the first code that carries the decision out, or in an earlier commit. Don't write the log at the end.
3. **Tag every commit that carries the decision out** with a trailer on the last line of the commit message:

   ```
   Add retry wrapper for outbound HTTP calls

   Decision: D4
   ```

   A commit that carries out more than one decision gets one trailer line per decision.

Don't squash, rebase or force-push your history, because that removes the link between this log and your code.

Check your links before you submit:

```
git log --grep="Decision: D4" --oneline
git log --oneline -- .worklog/README.md
```

The first command should list the commits for that decision. The second should show this file growing over the five days, not appearing in one commit at the end.

## About your build

| | |
|---|---|
| Stack you built in | Elixir (Phoenix LiveView, Ecto, SQLite) |
| Interface (API, CLI, UI, other) | Web UI (LiveView) |
| Coding agent(s) and model(s) | Claude Code, Claude Opus 5.5 |
| LLM used in the agent feature | Local Claude Code CLI (see D5) |
| Extensions built, if any | |

## Decisions

### D1. Build in Elixir with Phoenix LiveView

- **When:** day 1
- **Area:** architecture
- **Context:** distance tier Far allowed Rust or Elixir. Both are new to me.
- **Options considered:** Rust (axum + a separate frontend, or a CLI); Elixir with Phoenix LiveView.
- **Choice:** Elixir, Phoenix 1.8 LiveView, generated with `mix phx.new`.
- **Why:** LiveView gives an interactive UI for the demo without a separate frontend. OTP supervision fits the "LLM call fails" scoring point. Phoenix 1.8 ships an `AGENTS.md` with official rules, which helps the agent write idiomatic code. Trade-off: Elixir was not installed, so setup cost time.
- **Agent's role:** I asked for a comparison and an install. The agent proposed LiveView; I confirmed the stack.
- **Commits:** see `git log --grep="Decision: D1"`
- **Looking back:**

### D2. SQLite instead of Postgres

- **When:** day 1
- **Area:** data
- **Context:** judges run the service on their own machine, which may not have Postgres.
- **Options considered:** Postgres (Phoenix default); SQLite via `ecto_sqlite3`.
- **Choice:** SQLite.
- **Why:** `mix setup` works with no database server to install. The data is small and single-user. Trade-off: no Postgres-only features.
- **Agent's role:** the agent chose SQLite while generating the app; I kept it.
- **Commits:** see `git log --grep="Decision: D2"`
- **Looking back:**

### D3. Enforce idiomatic Elixir with tools, not reviews alone

- **When:** day 1
- **Area:** tooling
- **Context:** the code must read as idiomatic Elixir, and I can't judge that by eye yet in a new language.
- **Options considered:** rely on the agent and `AGENTS.md`; add a third-party multi-agent Claude Code plugin; add the community's standard checkers.
- **Choice:** `mix precommit` runs warnings-as-errors, `mix format` with Styler, `credo --strict`, Sobelow, `mix_audit` and tests. `mix check` adds Dialyzer. Tidewave gives the agent a live view into the running app. Sobelow's missing-CSP finding is fixed with a per-request nonce instead of being skipped.
- **Why:** machine checks give the agent a fast, objective signal for each change. Trade-off: slower commits and one Credo fix in generated code.
- **Agent's role:** I asked the agent to find Elixir-specific skills and linters. It proposed this set and skipped a 26-agent plugin as too heavy; I agreed. It found the CSP inline-script and data-font problems by loading pages in a browser.
- **Commits:** see `git log --grep="Decision: D3"`
- **Looking back:**

## Anything else

Optional: known limitations, shortcuts you took because of the five-day window, or what you'd build next.
