#!/usr/bin/env python3
"""Export this project's Claude Code session logs to agent-logs/, safe to publish.

What it keeps: only the user and assistant turns (prompts, replies, tool calls
and tool results), so the logs show how the work was steered.

What it removes:
  * every other record type (raw API requests, attachments such as skill and
    MCP listings, session-owner and account records, file snapshots);
  * pasted blocks (<pasted_content ...>...</pasted_content ...>), which hold
    third-party text such as chat messages;
  * <system-reminder> blocks, which hold the personal global config;
  * home paths, the OS user name, email addresses, account and org IDs,
    tokens and API keys;
  * every term listed in .redact-terms (one per line, gitignored) or in the
    REDACT_TERMS env var (comma separated), case-insensitive.

After writing, it scans the output and exits 1 if anything personal is left.

Usage: python3 -I scripts/export_session_logs.py
"""

import getpass
import json
import os
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / "agent-logs"
HOME = str(Path.home())
USER = getpass.getuser()
LOG_DIR = Path(HOME) / ".claude" / "projects" / re.sub(r"[/.]", "-", str(REPO))

KEEP_TYPES = {"user", "assistant"}
DROP_KEYS = {"cwd", "gitBranch", "userType", "version", "requestId", "slug"}
ID_KEYS = re.compile(
    r"^(account|organization|org|user|owner)_?(uuid|id)$|^(accountUuid|organizationUuid|userID)$",
    re.IGNORECASE,
)

PASTED = re.compile(r"<pasted_content[^>]*>.*?</pasted_content[^>]*>", re.DOTALL)
REMINDER = re.compile(r"<system-reminder>.*?</system-reminder>", re.DOTALL)
EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
SECRETS = [
    (re.compile(r"gh[opsu]_[A-Za-z0-9]{20,}"), "<token>"),
    (re.compile(r"sk-ant-[A-Za-z0-9_-]{20,}"), "<api-key>"),
]


def git(*args):
    try:
        return subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True).stdout.strip()
    except OSError:
        return ""


def load_terms():
    terms = [t.strip() for t in os.environ.get("REDACT_TERMS", "").split(",")]
    terms_file = REPO / ".redact-terms"
    if terms_file.exists():
        terms += [line.strip() for line in terms_file.read_text().splitlines() if not line.startswith("#")]
    terms += [w for w in git("config", "user.name").split() if len(w) >= 3]
    # Longest first, so "janedoe" is replaced before "jane".
    return sorted({t for t in terms if t}, key=len, reverse=True)


TERMS = load_terms()
# Whole words only, so a short name does not hit the middle of another word.
TERM_RE = re.compile(r"\b(?:" + "|".join(re.escape(t) for t in TERMS) + r")\b", re.IGNORECASE) if TERMS else None
EMAILS = [e for e in [git("config", "user.email")] if e]


def clean_text(text):
    text = PASTED.sub("[pasted text removed from export]", text)
    text = REMINDER.sub("[system reminder removed from export]", text)
    text = text.replace(HOME, "~")
    text = re.sub(r"/private/tmp/claude-\d+/\S*?(?=[\"'\s]|$)", "<tmp>", text)
    text = text.replace(f"-Users-{USER}-", "-Users-<user>-").replace(f"/Users/{USER}", "~")
    text = EMAIL.sub("<email>", text)
    for pattern, repl in SECRETS:
        text = pattern.sub(repl, text)
    if TERM_RE:
        text = TERM_RE.sub("<redacted>", text)
    return re.sub(re.escape(USER), "<user>", text, flags=re.IGNORECASE)


def clean(value, key=""):
    if isinstance(value, dict):
        return {k: ("<redacted>" if ID_KEYS.match(k) else clean(v, k)) for k, v in value.items() if k not in DROP_KEYS}
    if isinstance(value, list):
        return [clean(v) for v in value]
    if isinstance(value, str):
        return clean_text(value)
    return value


def export(path):
    lines = []
    for raw in path.read_text().splitlines():
        try:
            record = json.loads(raw)
        except json.JSONDecodeError:
            continue
        if record.get("type") in KEEP_TYPES:
            lines.append(json.dumps(clean(record), ensure_ascii=False))
    (OUT / path.name).write_text("\n".join(lines) + "\n")
    return len(lines)


def strings(value):
    if isinstance(value, dict):
        for v in value.values():
            yield from strings(v)
    elif isinstance(value, list):
        for v in value:
            yield from strings(v)
    elif isinstance(value, str):
        yield value


def leak_scan():
    """Scan the decoded text of every exported record, not the raw JSON."""
    found = []
    for f in OUT.glob("*.jsonl"):
        text = "\n".join(s for line in f.read_text().splitlines() for s in strings(json.loads(line)))
        lower = text.lower()
        found += [f"{f.name}: '{c}'" for c in [HOME, f"/Users/{USER}", *EMAILS] if c.lower() in lower]
        found += [f"{f.name}: term '{m}'" for m in set(TERM_RE.findall(text))] if TERM_RE else []
        found += [f"{f.name}: pasted block" for _ in PASTED.findall(text)]
        found += [f"{f.name}: system reminder" for _ in REMINDER.findall(text)]
        found += [f"{f.name}: email {m}" for m in EMAIL.findall(text)]
        found += [f"{f.name}: secret" for p, _ in SECRETS if p.search(text)]
    return found


def main():
    if not LOG_DIR.is_dir():
        sys.exit(f"No session logs at {LOG_DIR}")
    OUT.mkdir(exist_ok=True)
    for f in sorted(LOG_DIR.glob("*.jsonl")):
        print(f"{f.name}: kept {export(f)} turns")
    leaks = leak_scan()
    for leak in leaks:
        print(f"LEAK {leak}", file=sys.stderr)
    if leaks:
        sys.exit(1)
    print("Leak scan passed.")


if __name__ == "__main__":
    main()
