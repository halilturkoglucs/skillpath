# Work log

Each decision has an ID (D1, D2, …), is logged in or before the first commit that carries it out, and every such commit ends with a `Decision: Dn` trailer. Check with `git log --grep="Decision: D7" --oneline`.

## About your build

| | |
|---|---|
| Stack you built in | Elixir (Phoenix LiveView, Ecto, SQLite) |
| Interface (API, CLI, UI, other) | Web UI (LiveView) |
| Coding agent(s) and model(s) | Claude Code, Claude Opus 5.5 |
| LLM used in the agent feature | Local Claude Code CLI (Haiku, Sonnet, Opus), Anthropic API when `ANTHROPIC_API_KEY` is set, local Ollama as offline backup, rules last (D5, D8, D16, D23) |
| Extensions built, if any | File and GitHub imports (D18), AI page with chaos switch and run log, answer cache, getting-started checklist, sample learner seed, accessibility (D11), load tests (D17) |

## Decisions

### D1. Build in Elixir with Phoenix LiveView
- **When:** day 1 · **Area:** architecture · **Context:** distance tier Far allowed Rust or Elixir. Both are new to me. Options: Rust (axum with a separate frontend, or a CLI); Elixir with Phoenix LiveView.
- **Choice:** Elixir, Phoenix 1.8 LiveView, generated with `mix phx.new`.
- **Why:** LiveView gives an interactive UI for the demo without a separate frontend. OTP supervision fits the "LLM call fails" scoring point. Phoenix 1.8 ships an `AGENTS.md` with official rules, which helps the agent write idiomatic code. Trade-off: Elixir was not installed, so setup cost time.
- **Agent's role:** I asked for a comparison and an install. The agent proposed LiveView; I confirmed the stack.

### D2. SQLite instead of Postgres
- **When:** day 1 · **Area:** data · **Context:** judges run the service on their own machine, which may not have Postgres. Options: Postgres (Phoenix default); SQLite via `ecto_sqlite3`.
- **Choice:** SQLite.
- **Why:** `mix setup` works with no database server to install. The data is small and single-user. Trade-off: no Postgres-only features.
- **Agent's role:** the agent chose SQLite while generating the app; I kept it.

### D3. Enforce idiomatic Elixir with tools, not reviews alone
- **When:** day 1 · **Area:** tooling · **Context:** the code must read as idiomatic Elixir, and I can't judge that by eye yet in a new language. Options: rely on the agent and `AGENTS.md`; add a third-party multi-agent Claude Code plugin; add the community's standard checkers.
- **Choice:** `mix precommit` runs warnings-as-errors, `mix format` with Styler, `credo --strict`, Sobelow, `mix_audit` and tests. `mix check` adds Dialyzer. Tidewave gives the agent a live view into the running app. Sobelow's missing-CSP finding is fixed with a per-request nonce instead of being skipped.
- **Why:** machine checks give the agent a fast, objective signal for each change. Trade-off: slower commits and one Credo fix in generated code.
- **Agent's role:** I asked the agent to find Elixir-specific skills and linters. It proposed this set and skipped a 26-agent plugin as too heavy; I agreed. It found the CSP inline-script and data-font problems by loading pages in a browser.

### D4. Agent setup: project rules, hooks and guard rails in the repo
- **When:** day 1 · **Area:** agent setup · **Context:** my coding agent writes most of the Elixir, so its rules and guard rails decide code quality. Judges also read the agent files. Options: rules in my personal global config; everything in the repo (`CLAUDE.md`, `AGENTS.md`, `.claude/settings.json`, hooks).
- **Choice:** everything in the repo. `CLAUDE.md` imports `AGENTS.md`, which `mix usage_rules.sync` fills with the official Phoenix, Elixir, OTP and Sobelow rules. Hooks format each edited file and block the end of a turn until the code compiles without warnings and passes `credo --strict`. Permission rules deny force-push, rebase, amend and hard reset, because the history is scored. A `commit-msg` git hook flags commits without a `Decision:` trailer. A script exports only the user and assistant turns of the session logs, drops pasted third-party text and personal config, redacts personal data, then scans for leaks. The `elixir-phoenix-guide` plugin (MIT, no network calls, reviewed before install) adds Elixir skills.
- **Why:** anyone who clones the repo gets the same agent behaviour. Trade-off: the Stop hook adds a few seconds to turns that change code.
- **Agent's role:** I set the goals (idiomatic code, protected history, redacted logs). The agent wrote the hooks and the script. Its first leak scan flagged the script's own regex; it tightened the pattern. I asked it to also hide my name, which the first version missed, and to keep pasted Slack messages and my personal skill list out entirely, so it moved from text substitution to a filter over the JSON records.

### D5. The agent feature calls the local Claude Code CLI, never an API key
- **When:** day 1 · **Area:** agent feature · **Context:** the agent feature needs an LLM. Judges run the service on their own machine. A required API key or secret could block the run or put a secret at risk. Options: Anthropic API with a key in an env var; a local Ollama model; the `claude` CLI already signed in on the machine, in print mode.
- **Choice:** the service shells out to `claude -p` with JSON output, under a supervised task with a timeout. Without the CLI, or on any failure, it falls back to a rule-based result from the skill graph and says so on screen. Extension, for tie-breaks only: an optional provider chain (for example Anthropic API, then another provider, then a local model), used only when keys are present, with the model picked by task complexity.
- **Why:** no key, no `.env`, nothing to configure for the core service. The rule-based path means every capability works offline. Trade-off: a CLI call is slower than a direct API call.
- **Agent's role:** the agent proposed the Anthropic API with a key. I overruled it: no secret may be needed to run the entry. I added the provider chain as an extension.

### D6. Pre-fill the profile from sources, with a review screen
- **When:** day 1 · **Area:** interface, data · **Context:** typing every skill by hand is slow and the main reason people drop off onboarding. Options: manual entry only; import from CSV, CV, GitHub and profile exports.
- **Choice:** each source yields claims (skill, level, years, evidence, confidence). Claims are merged per skill; conflicts get a suggested default and are approved one by one or in bulk. LinkedIn and Proxify come in as PDF exports, never scraped.
- **Why:** onboarding becomes a review, not a form. Without AI, a dictionary and rules still extract skills. Trade-off: more parsing code.
- **Agent's role:** the agent planned manual entry. I asked for imports, conflict highlighting and bulk approval; the agent ruled out scraping LinkedIn (login wall, terms) and proposed the evidence quotes.

### D7. Rule-based gaps and paths; several goals merged into one
- **When:** day 1 · **Area:** architecture · **Context:** gap analysis and paths must work without an LLM, and learners often have more than one goal. Options: let the LLM compute gaps; compute them in code from the skill graph.
- **Choice:** gaps in code: implied parent levels, foundational prerequisites, sibling transfer credit. 4-level scale, hours per level step. Three path strategies with one recommended by rules (deadline, then preferences, then session length). Estimates: minutes per level climbed (3, 8, 16, 32 hours), x1.5 for foundational skills, x0.6 with a known sibling, x1.25 on weak spots; one step per level so steps fit short sessions. 1 to 3 goals merged into one plan goal; each step shows the goals it serves. A free-text 'what matters to you' step shapes the weights. Time is planned in minutes per day (default 20, the slot before a standup) and days per week, not hours; a learner can pick several home stacks, and each implies known skills.
- **Why:** deterministic, testable, explainable. The LLM adds what the graph cannot know (cross-stack transfer, unstructured text). Trade-off: graph parent links are not always prerequisites, so only an allow-list counts.
- **Agent's role:** the agent proposed the algorithm and hours per week. I asked for several path options, multiple goals, the free-text preference step, several home stacks as pills and daily minutes instead of hours.

### D8. Retries with backoff and jitter, then route by complexity
- **When:** day 1 · **Area:** agent feature · **Context:** the agent feature is scored on how it behaves when an LLM call fails. Options: single call with rule-based fallback; retries plus a provider chain.
- **Choice:** per provider up to 3 attempts, full jitter capped at 8 s, transient errors only, 90 s budget per chain. Simple tasks: Ollama, then claude haiku, then sonnet. Complex tasks: sonnet, then opus, then Ollama. Rules last. Every attempt is shown live in the UI; a chaos switch forces failures for the demo.
- **Why:** graceful degradation that judges can watch. No API key needed: the claude CLI picks models with --model. Trade-off: more moving parts to test.
- **Agent's role:** the agent proposed fallback to rules only. I asked for backoff with jitter, complexity routing and showing it in the demo.

### D9. LLM security: no tools, untrusted input treated as data
- **When:** day 1 · **Area:** security · **Context:** CVs and free text are untrusted and go to an LLM; the service runs on judges' machines. Options: trust the model's output; lock down the call and validate everything.
- **Choice:** claude -p with no tools, no settings, no MCP, no session saved, JSON schema and a budget cap, in an empty temp folder, args list and stdin. Output validated by Ecto changesets, catalog IDs only, no atoms from output, HEEx escaping. Upload limits, zip-bomb check, GitHub calls only to api.github.com. Injection fixtures in tests.
- **Why:** prompt injection and command injection are the realistic risks here. Trade-off: stricter schemas reject some useful output.
- **Agent's role:** I asked for the app to be secure around the LLM. The agent checked the CLI flags in claude --help and listed the threats.

### D10. One user, no login; every capability has an AI and a non-AI mode
- **When:** day 1 · **Area:** scope · **Context:** five days in a new language; the demo needs both the AI value and the fallback. Options: accounts and auth; a single local user with switchable profiles.
- **Choice:** no login, several profiles to switch between. A global AI on/off switch; each capability works in both modes.
- **Why:** time goes into the scored parts. Trade-off: not multi-tenant.
- **Agent's role:** the agent proposed this; I confirmed and added the AI vs non-AI comparison for every feature.

### D11. Tabbed profile page, WCAG AA contrast, realism check
- **When:** day 1 · **Area:** UI and accessibility · **Context:** one long page was hard to follow; the path ignored a changed daily time; nothing warned when goals did not fit the time. Options: separate pages per step; tabs on one LiveView with the tab in the URL.
- **Choice:** tabs (Profile, Goals, Gaps, Path) via `?tab=`, summary tiles, gaps grouped by area with a dependency panel, a realism check that suggests daily minutes (at most 3 h), the path rescheduled at the current daily time. Light theme colours darkened to pass WCAG AA; skip link, focus ring, reduced motion, labelled controls.
- **Why:** same data, less scrolling, shareable links. A11y and tiles are tie-break extensions.
- **Agent's role:** I asked for tabs, grouping, the dependency tree, the warning, a11y and tiles; the agent found the stale-minutes cause and chose the 3 h cap.

### D12. Deletes confirm in a server-side dialog; goals editable, targets pre-filled
- **When:** day 1 · **Area:** UX · **Context:** deletes were instant, goals could not be edited, a custom goal had no target skills.
- **Choice:** one confirm dialog driven by LiveView state (focus trap, Escape, names listed) for every delete, single or bulk; checkbox selection with a bulk bar on profiles, skills, gaps and goals; goal editor with target skills; targets suggested from the goal's own words by whole-word catalog matching (no regex built from user text).
- **Why:** testable without a browser, one code path for single and bulk. The AI version will read goals the matcher cannot.
- **Agent's role:** I asked for confirmations, bulk actions, editing and pre-filled targets; the agent chose server-side state over `data-confirm` and the matching rules.

### D13. Progress: step check-off, drift from the schedule, re-plan with a diff
- **When:** day 1 · **Area:** progress check (capability 4) · **Context:** the brief asks when a step is done, what comes next, and what happens if the path changes.
- **Choice:** steps are marked done (with the time it took) or "already know it"; both raise the skill's level in the profile. Drift compares minutes done with minutes the schedule expected since the start date; pace (actual vs estimated time) rescales what is left. When goals, skills or gaps change, the path shows a diff (steps added, steps no longer needed) and re-plans on confirm, keeping finished steps; each re-plan is stored as a revision.
- **Why:** rule-based and explainable; the AI later explains drift and proposes re-plans on top of the same numbers.
- **Agent's role:** I asked for drift detection and path adjustment earlier; the agent chose the formulas and the revision log.

### D14. Study sessions with a timer, step states, pause and resume
- **When:** day 1 · **Area:** progress UX · **Context:** it was not clear how to start, stop or log work; only whole steps counted.
- **Choice:** a session timer per step (stored server-side, shown by a small colocated hook, capped at 4 h), manual time logging, explicit step states, and pausing the path so paused days do not count as drift. Logged time on unfinished steps counts towards progress.
- **Why:** matches how people study in short daily slots, and gives drift real data.
- **Agent's role:** I asked for clearer start/stop; the agent proposed sessions, pause and partial credit.

### D15. Step detail pane, session notes, edit and delete steps
- **When:** day 1 · **Area:** progress UX · **Choice:** a right-hand pane per step with its session history (notes, early stops against the daily target), time left in sessions at the learner's pace, and edit or delete. A deleted step is remembered on the path so a re-plan does not bring it back. "Mark done" confirms in a dialog that also asks for the time taken. A compact Today card sits above every tab except Path. Goals can be marked complete: they keep their label, stop adding targets and free a slot; the dialog lists unfinished steps first. Durations use a snapping slider read as hours and minutes.
- **Agent's role:** I asked for logs with details, notes, early-stop hints, confirmations, step editing, goal completion and duration sliders; the agent chose the dismissed-step list, per-session targets and the slider's snapping steps.

### D16. AI everywhere it helps, one runner, rules as the floor
- **When:** day 1 · **Area:** agent feature, onboarding · **Context:** the AI should improve the experience wherever it can, show progress on longer calls, and never block a capability.
- **Choice:** one runner for every AI job (the D8 chain, D9 lock-down) that streams each attempt to the LiveView and logs the run. Jobs: draft a new profile from the learner's own words or a pasted CV, ask follow-up questions, suggest goal targets (also from the goal editor), coach each step with a study plan, and explain how the path is going with actions the page can carry out ("How am I doing?"). Partial answers keep what is usable and say what was left out; failures say what to do next and offer a retry. Each job has a rule-based fallback with the same output shape. New profiles start in a three-step onboarding (about you, questions, review) and keep a getting-started checklist.
- **Why:** one tested failure path instead of one per feature; onboarding becomes a review of a draft rather than a long form. Trade-off: AI output is limited to what the catalog can hold. Changed from D8: simple jobs start on Claude Haiku, not Ollama, after measuring a step plan at about 39 s on local gpt-oss:20b against about 3 s on Haiku; Ollama stays as the offline backup.
- **Agent's role:** I asked for AI wherever it improves the UX, loading and progress signals, and a phone-app style onboarding; the agent chose the jobs, the shared runner and the shape of the wizard.

### D17. Test first in layers, and keep the core near-linear
- **When:** day 1 · **Area:** testing, performance · **Context:** the user asked for TDD, integration, user-story, edge-case and load tests, and for a review of the algorithms' cost.
- **Choice:** tests in five layers (`docs/testing.md`); user stories drive the LiveViews with a scripted fake LLM; load scenarios are tagged and run with `mix test.load`. Browser end-to-end tests are skipped. Review (`docs/algorithms.md`): depth, root and gap status became O(1) lookups, AI answers match names through an index, and seed order went from O(n²) to O(n).
- **Why:** each layer catches what the one below cannot. The load checks look at how time grows with input size, not absolute speed, so a slow machine does not fail them. Trade-off: the JavaScript hooks are checked only by hand.
- **Agent's role:** I asked for the test layers, load tests and the algorithm review; the agent picked the scenarios and the data structures and measured before and after.

### D18. File and GitHub imports with guarded parsing; cache AI answers
- **When:** day 1 · **Area:** onboarding, security, agent feature · **Context:** carries out D6: up to 3 uploaded files (CV, LinkedIn or Proxify PDF, notes, skills CSV) and a GitHub name. Going back and forward in onboarding asked the AI again.
- **Choice:** the file's content decides its type; PDFs via Poppler's `pdftotext` (argument list, page cap, timeout); Word read in memory with a zip-bomb check; text capped; nothing stored. GitHub: validated name, fixed host, no token or redirects, 8 s timeout. CSV wins over the draft; GitHub only adds skills; conflicts shown. AI answers cached in memory by exact prompt for an hour; fallbacks never cached; skipped while chaos is on.
- **Why:** uploads and API answers are untrusted input; repeat questions should cost nothing. Trade-off: `pdftotext` is a system dependency (PDFs fail with a clear message without it); exact matching misses rephrased input (semantic caching is listed as future work).
- **Agent's role:** I asked for multi-file upload with caps and checks, the GitHub link and a cache; the agent chose the parsers, the checks, the merge rules and the cache policy.

### D19. A name to start; basics and sources whenever the learner likes
- **When:** day 1 · **Area:** onboarding, interface · **Context:** the new-profile card asked for stacks, experience and time before setup could draft them, and files or GitHub could only be added during setup.
- **Choice:** creating a profile takes only a name. The basics move into setup behind a "Set basics" button; the draft fills them otherwise. A Sources card on the profile adds files, GitHub or pasted text at any time, with the same checks, merge rules and review before saving.
- **Why:** fewer fields before value; one import path whether at setup or later. Trade-off: imports after setup skip the AI draft and add claims only.
- **Agent's role:** I asked for the basics behind a button in setup and for sources to be addable later; the agent chose the card, the review step and the shared components.

### D20. Ask in plain words on every tab; the AI proposes, the learner applies
- **When:** day 1 · **Area:** agent feature, security · **Context:** the user asked for a box on each tab to say things like "add this goal", "the gaps are wrong" or "change my path", safe against prompt injection, with usage caps and a small blast radius even if the model is hijacked. Options: let the model call tools that change data; let it only propose typed actions.
- **Choice:** the model returns actions from a fixed list per tab (skills and time; goals and targets; known or skipped gaps; re-plan, pause, resume). The server resolves names against the catalog and this profile only, caps a command at 500 characters and 6 actions, and allows 20 commands an hour per profile. Nothing changes until the learner ticks the actions and applies them; removals start unticked. Actions run through the same context functions and validations as the forms. Nothing can delete a profile, goal, path or session. Rules parse the same commands when the AI is off or fails.
- **Why:** a hijacked answer can at most propose an allowed change to the learner's own data, which they see before it happens. Trade-off: requests outside the list get a "can't do that here" note instead of an action.
- **Agent's role:** I asked for the box, injection safety, caps and a limited blast radius; the agent chose propose-then-confirm, the action list, the limits and the rules fallback.

### D21. Switching or comparing plans keeps progress and says how plans differ
- **When:** day 1 · **Area:** progress check (capability 4) · **Context:** switching to another plan started from scratch, losing finished steps; the recommendation and realism notes did not change with the plan being looked at.
- **Choice:** a switch carries finished steps first and leaves out the plan's steps they cover; shared unfinished steps keep logged time, notes, study plans and sessions; the original start date stays when work carries over. The recommendation box compares the plan in view with the recommended one (finish date, study time) and offers to show it; each plan card says whether it fits the learner's time.
- **Why:** a learner who tries another approach should not be punished for it. Trade-off: steps are matched by skills and target level, so a step with the same skill at another level counts as new.
- **Agent's role:** I reported both; the agent chose the matching rule and the start-date rule.

### D22. Browser end-to-end tests, and times in the learner's own clock
- **When:** day 2 · **Area:** testing, interface · **Context:** LiveView tests never ran the JavaScript hooks (session timer, duration sliders), and stored UTC times showed as is, an hour off in Europe. Options: Wallaby with ChromeDriver (the installed driver did not match Chrome); PhoenixTest with Playwright, which brings its own Chromium. For times: a time-zone database dependency; the browser's UTC offset.
- **Choice:** `phoenix_test_playwright` tests in `test/e2e/`, tagged `:e2e`, run by `mix test.e2e`, one browser at a time in the Ecto sandbox; the AI stays offline so they cover the rules fallback. The browser sends its UTC offset when the LiveView connects, and session, revision and run times are shown in it.
- **Why:** the same PhoenixTest API as the rest of the suite, and no driver to keep in step with Chrome. Trade-off: needs Node; the offset is today's, so an old time across a daylight-saving change can be an hour off.
- **Agent's role:** I asked for e2e tests and a full run through the app in Chrome, then fixes. The agent walked every tab, found nine problems (also: Studied showed estimates, a switch button for the path already followed, a false warning on Sources), wrote a failing test for each, and chose the tool and the offset approach.

### D23. Optional Anthropic API provider, key from the environment only
- **When:** day 2 · **Area:** agent feature, security · **Context:** D5 kept API keys out of the core service and listed an API provider as an extension. Judges may have a key but no Claude Code.
- **Choice:** `AnthropicAPI` joins the chain after the CLI for each model (Haiku, Sonnet, Opus 5.5) and is skipped at once without `ANTHROPIC_API_KEY`. The key is read from the environment per call and only sent in the `x-api-key` header: never stored, cached, logged or put in an error. Answers are held to the job's schema with structured outputs; a refusal moves to the next provider; Sonnet and Opus opt into server-side refusal fallbacks. The AI page says whether a key is set, never its value.
- **Why:** a second Claude route that needs no CLI, with no secret to configure for the core service. Trade-off: not checked against the live API here (no key on this machine); tests stub every response shape, including a refused key and a refusal.
- **Agent's role:** I asked for an API provider next to the CLI and Ollama, without secret storage; the agent chose the chain position, structured outputs and the error mapping.

### D24. Read skills.json when seeding, and survive a bad or changed file
- **When:** day 2 · **Area:** data, robustness · **Context:** the graph was compiled in with a strict pattern match, so a hidden test with a malformed row, a loop or an orphan would stop the build, and a changed file needed a recompile. Options: keep it compiled and trust the file; read and check it at seed time.
- **Choice:** `mix setup` reads `skills.json` (or `SKILLS_JSON`). Bad rows are skipped, repeated ids or names keep the first, orphans and parent loops become roots, each with a warning. Built-in Elixir and Rust skills step aside when the file has them. Re-seeding removes skills the file dropped unless a profile uses them, never overwrites a skill added in the app, and survives two skills swapping names.
- **Why:** one bad row should cost a warning, not the service. Trade-off: the file is no longer checked at compile time.
- **Agent's role:** I asked to guess hidden edge cases; the agent listed these, wrote a failing test for each and chose skip-and-warn over failing the seed.

### D25. Guard progress against left-on timers, second tabs and midnight
- **When:** day 2 · **Area:** progress check (capability 4), robustness · **Context:** a timer left running overnight silently logged the 4 h cap; two tabs could log one session twice and showed stale data; "today" followed UTC, a day off around midnight; the assistant's hourly cap lived in memory only.
- **Choice:** a session past 4 h asks how long the learner studied (slider, cancel keeps it running). Stopping is a conditional update on a still-open session, so a second stop logs nothing. Each change on a profile is broadcast over Phoenix PubSub and other open tabs reload. "Today" comes from the browser's UTC offset for every date the path uses. The assistant cap also counts the run log in the database, per profile (20 an hour) and for all profiles (120), so a restart does not reset it.
- **Why:** each was a way a correct-looking page could show wrong progress. Trade-off: the offset is today's (see D22).
- **Agent's role:** I asked to find hidden edge cases; the agent listed these and wrote a failing test for each, including a mutation check that the two-tab test fails without the broadcast.

### D26. Content fixes from a walkthrough: goal targets, first step, pace
- **When:** day 2 · **Area:** gap analysis and learning path (capabilities 2, 3) · **Context:** the draft goal dropped "Real-time features (LiveView)" from the answers when it picked a ready-made goal; learn by building began with "API: the basics" before Elixir; one quick 1 h step set the pace to 0.5 and halved the rest of the path.
- **Choice:** skills named in the answers join the goal's targets, ready-made or not, from the AI or, failing that, from word matching, and the learner is told. Within a depth, a skill more of the other gaps build on comes first. Pace moves from 1 in proportion to the timed work behind it, in full at 10 h.
- **Why:** each was wrong output a learner would notice on day one. Trade-off: pace adapts more slowly to a learner who really is twice as fast.
- **Agent's role:** I asked for content quality fixes; the agent found the causes and chose the weighting; each fix has a test that fails without it.

## Anything else

- **Looking back:** the decisions that paid off most were the ones made first: rules before AI (D7, D10) meant every AI feature had a tested floor before it had a prompt, and one runner (D16) meant one failure path to test instead of six. Machine checks (D3, D4) did more for idiomatic code than reading it myself in a new language.
- **What I would change:** start the test layers (D17) on day 1 instead of after the features; a few LiveView tests were written after the code. Measure provider latency before routing (D8 was changed in D16 after measuring).
- **How the agent was used:** I set goals, constraints and the UX, and checked each result in the browser; the agent proposed designs, wrote the code test-first where asked, and ran precommit, Dialyzer and the browser checks before each commit. Where I overruled it is noted per decision (D5, D6, D8).
- **Known limits and next steps:** see "Next" in `README.md` (semantic caching, GitHub manifests).
