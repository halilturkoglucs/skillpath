# Hackathon notes (from the #hackathon-2026 Slack channel, kick-off day)

Organizer answers that apply to "Go beyond your stack". Some came from "Never say it twice" threads but describe shared process.

## Timeline (CET)

- Kick-off: Fri 4 Dec 2026, 09:00. Building phase is fully async; no live calls.
- Submission deadline: Wed 9 Dec 2026, 09:00, via the Proxify Hackathons app.
- Results: Mon 14 Dec 2026, 12:00.

## Scoring and judging

- Both challenges share one prize pool (€1,500 / €1,000 / €500). Each entry is scored on its own; no challenge is favored.
- Distance tier (close/medium/far) does **not** change the score. Partially completed projects are not considered for prizes.
- Scoring uses both scoring agents and human reviewers. Ties are decided by a panel; prizes are not split.
- Judges care about how you built it: engineering, problems solved, how you reasoned about solutions.

## Repo and submission

- Submit from your own public GitHub repo. A private repo works if you invite their git user as a reader.
- You own your code and may use it in your portfolio.
- The README must tell the judges how to run it, including any dependencies, since their machine may not have them.

## Session logs and privacy

- Redact local paths, account emails and account IDs before committing logs to a public repo. Keep logs readable enough to show how you worked with the agent.
- Keep client code and data out.
- Claude Code session logs live in `~/.claude/projects/<project-folder>/*.jsonl`. Export only this project's sessions and redact them before committing.
- Manual web research outside the agent is allowed.

## Isolated profile (optional)

Organizers suggested a clean Claude Code profile so personal setup does not inflate results. This matters most for the "Never say it twice" challenge. For this challenge we use the normal setup and only make sure exported logs carry no personal data. Flags, if ever needed:

```
--setting-sources ""   # no CLAUDE.md, plugins, personal skills or hooks
--strict-mcp-config    # no MCP servers
export ENABLE_CLAUDEAI_MCP_SERVERS=false
```
