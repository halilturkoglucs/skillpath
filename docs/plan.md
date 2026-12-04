# SkillPath build plan

Every capability has two modes: a rule-based mode that always works, and an AI mode that does more. When the AI fails or is switched off, the rule-based mode takes over and the UI says so.

## Contexts

```
SkillPath.Catalog     Skill (id, name, parent_id, source: :graph | :custom), aliases
SkillPath.Onboarding  sources (CSV, CV .docx/.pdf/text, GitHub, LinkedIn/Proxify PDF) -> Claims -> merge -> review
SkillPath.Profiles    Profile, ProfileSkill, Preferences, Goal (1..3), PlanGoal (merged)
SkillPath.Planning    Gaps, Builder (3 strategies), LearningPath, Step, PathRevision, Pace (drift detection)
SkillPath.Agent       behaviour, Router (tier -> provider chain), Retry, adapters (ClaudeCLI, Ollama, optional API), Fake
SkillPathWeb          OnboardingLive, ReviewLive, GoalLive, PathLive, AgentRunsLive
```

Pure functions for all rule-based logic; LiveViews only call contexts.

## 1. Skill profile (onboarding)

| Source | Without AI | With AI |
|---|---|---|
| CSV | parse, alias-match to catalog | not needed |
| CV text/.docx/.pdf, LinkedIn or Proxify PDF export | dictionary + alias match, years from date ranges, low confidence | structured extraction with evidence quotes, catalog IDs only |
| GitHub username | public REST API: languages, topics, recency, size | read READMEs and manifests for frameworks |
| Manual entry | always available | |

- LinkedIn/Proxify are imported from a PDF export or pasted text, never scraped.
- Each source yields claims `{skill, level, years, source, evidence, confidence}`.
- Merge per skill. Conflicts are flagged. Default: user CSV > CV > GitHub; weak evidence picks the lower level.
- Review screen: Conflicts / New / Confirmed, each row with default, reason and evidence. Approve all, approve selected, edit inline.
- Consent checkbox before any text goes to an LLM. Raw files are not stored.

## Preferences ("what matters to you")

- Without AI: sliders (speed vs depth, theory vs hands-on), hours per week, deadline, weak-spot chips.
- With AI: free text -> the same preferences plus focus areas and avoid list; at most 2 follow-up questions.

## Goals

- 1 to 3 goals (role, project or stack), from templates or free text.
- Without AI: union of targets, highest level wins, shared skills counted once, ordered by goals served; warns when hours do not fit.
- With AI: free text -> targets; explains overlaps and conflicts; writes one merged goal.
- One `PlanGoal` holds the merged targets with `serves: [goal ids]`.

## 2. Gap analysis (rule-based, no LLM)

1. Targets = PlanGoal targets + manual additions - manual removals.
2. Implied levels: a known child implies parents at `max(own, child - 1)`.
3. Prerequisites: missing parents in a foundational allow-list (languages, SQL, API, DevOps basics) become gaps at beginner.
4. Compare: effective level < target -> gap (`:missing` or `:below_level`), size = target - current.
5. Transfer: sibling under same parent at intermediate or above -> 40% fewer hours, `transfer_from` recorded.
6. AI adds cross-tree transfers (Express -> Plug) as suggestions the user accepts.

Custom skills (Elixir, Phoenix, OTP, Ecto) get a parent only where the graph has a fitting one.

## 3. Learning path

- Three strategies: Fastest to job-ready, Foundations first, Project-based. One marked recommended from preferences, hours and deadline.
- Order: parents before children, then gap size, then goals served.
- Hours per level step by category; ETA from hours per week.
- AI: explains trade-offs, proposes projects, "you already know this" cards.

## 4. Progress check

- Complete / skip steps; next step; % done; hours left; ETA.
- Drift: pace vs plan, stalls (no step in N days), steps over 1.5x estimate, skip patterns.
- Personal speed factor = actual / estimated, applied to remaining steps.
- Adjustments proposed (reschedule, drop optional, switch strategy), approved single or bulk.
- Replan on any change: diff old vs new, keep statuses, save a PathRevision, show "+2 steps, -1 step, +6h".
- AI: explains drift, re-plans missed days into short daily slots.

## 5. Agent feature and failure handling

- Complexity tier from rules: `:simple` (short goal text, <= 5 steps) or `:complex`.
- Chains:
  - simple: Ollama (if running) -> claude haiku -> claude sonnet -> rules
  - complex: claude sonnet -> claude opus -> Ollama -> rules
  - optional API-key providers join only when a key is set.
- Retry per provider: max 3 attempts, full jitter `random(0, min(8s, 500ms * 2^n))`, only on transient errors. 90 s budget per chain.
- Each attempt is pushed to the LiveView as a live timeline. AgentRun records every call.
- Dev-only chaos switch forces timeouts, invalid JSON or unavailability per provider. Global AI on/off switch.

## Security

- `claude -p --tools "" --setting-sources "" --strict-mcp-config --no-session-persistence --json-schema ... --max-budget-usd ...`, empty temp cwd, args list (no shell), prompt via stdin.
- Untrusted text delimited and declared as data; output validated by Ecto changesets; catalog IDs only; no atoms from output; HEEx escaping, never `raw`.
- Uploads: extension allow-list, size cap, zip-bomb check, `pdftotext` with timeout.
- GitHub: validated username, URL built by us, `api.github.com` only, timeouts.
- Rate limit and cache on AI calls; no CV content in logs; keys only from env, never logged.
- Sobelow and mix_audit in `mix precommit`; prompt-injection fixtures in tests.

## Differentiators

1. Evidence and provenance on every skill, gap and step.
2. `mix eval`: fixture CVs with expected skills; AI vs dictionary precision and recall.
3. Prompt-injection defense with tests.
4. AI runs page: attempts, provider, model, latency, errors.
5. "You already know this" cards (extension).
6. "Challenge my plan" agent (extension).

## Scope order

- Must: five capabilities, CSV + text/.docx CV import with review, preferences, multiple goals merged, 3 strategies, drift + speed factor, retry/route/fallback chain, AI and chaos switches, security items.
- Should: GitHub import, PDF, AI runs page, `mix eval`, evidence everywhere.
- Extensions: transfer cards, challenge my plan, API-key providers, LinkedIn/Proxify PDF.

## Demo (3 minutes)

AI mode end to end, then 30 s with the chaos switch: retries, failover, rule-based fallback.
