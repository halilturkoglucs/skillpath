#!/usr/bin/env bash
# Copy this project's Claude Code session logs into agent-logs/ with
# personal data removed: home paths, the user name, email addresses and
# account/organization/session-owner IDs. Then scan the result and fail if
# anything personal is left.
#
# Usage: scripts/export_session_logs.sh
# Extra words to hide (for example your first name or GitHub login) go in
# REDACT_TERMS, comma separated: REDACT_TERMS="Jane,janedoe" scripts/export_session_logs.sh
# Each word of `git config user.name` is hidden too.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
# Claude Code names the log folder after the project path, with / and . as -.
log_dir="$HOME/.claude/projects/$(printf '%s' "$repo_root" | sed 's#[/.]#-#g')"
out_dir="$repo_root/agent-logs"
user_name="$(id -un)"
git_email="$(git config user.email || true)"

IFS=',' read -r -a extra_terms <<<"${REDACT_TERMS:-}"
for word in $(git config user.name || true); do
  [ "${#word}" -ge 3 ] && extra_terms+=("$word")
done

[ -d "$log_dir" ] || { echo "No session logs at $log_dir" >&2; exit 1; }
mkdir -p "$out_dir"

# Case-insensitive, literal match for each extra term (\Q...\E quotes it).
redact_terms() {
  local expr="" term
  for term in "${extra_terms[@]}"; do
    [ -n "$term" ] && expr+="s#\\Q${term}\\E#<name>#gi;"
  done
  if [ -n "$expr" ]; then perl -pe "$expr"; else cat; fi
}

redact() {
  redact_terms | sed -E \
    -e "s#${HOME}#~#g" \
    -e "s#/private/tmp/claude-[0-9]+/[^\"' ]*#<tmp>#g" \
    -e "s#-Users-${user_name}-#-Users-<user>-#g" \
    -e "s#/Users/${user_name}#~#g" \
    -e "s#${user_name}#<user>#g" \
    -e "s#[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}#<email>#g" \
    -e "s#(\"(accountUuid|account_uuid|accountId|account_id|organizationUuid|organization_uuid|orgId|org_id|userID|userId|user_id)\" *: *\")[^\"]*\"#\\1<redacted>\"#g" \
    -e "s#gh[opsu]_[A-Za-z0-9]{20,}#<token>#g" \
    -e "s#sk-ant-[A-Za-z0-9_-]{20,}#<api-key>#g"
}

count=0
for f in "$log_dir"/*.jsonl; do
  [ -e "$f" ] || continue
  redact <"$f" >"$out_dir/$(basename "$f")"
  count=$((count + 1))
done
echo "Exported $count session log(s) to agent-logs/"

# Leak scan: fail loudly instead of trusting the sed rules.
leaks=0
for pattern in "${extra_terms[@]}" "$HOME" "/Users/${user_name}" "$user_name" ${git_email:+"$git_email"} 'gh[opsu]_[A-Za-z0-9]{20,}' 'sk-ant-[A-Za-z0-9_-]{20,}'; do
  [ -n "$pattern" ] || continue
  if grep -rqiE -- "$pattern" "$out_dir"; then
    echo "LEAK: pattern '$pattern' still present in agent-logs/" >&2
    leaks=1
  fi
done
if grep -rhoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$out_dir" | grep -v '<email>' | head -5 | grep -q .; then
  echo "LEAK: an email address is still present in agent-logs/" >&2
  leaks=1
fi
[ "$leaks" -eq 0 ] && echo "Leak scan passed."
exit "$leaks"
