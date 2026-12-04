#!/usr/bin/env bash
# PostToolUse hook: run `mix format` on the Elixir file Claude just wrote,
# so every edit lands already formatted (Styler included).
set -u
command -v jq >/dev/null 2>&1 || exit 0

file=$(jq -r '.tool_input.file_path // empty')
case "$file" in
  *.ex | *.exs | *.heex) ;;
  *) exit 0 ;;
esac
[ -f "$file" ] || exit 0

cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
if ! out=$(mix format "$file" 2>&1); then
  printf 'mix format failed for %s:\n%s\n' "$file" "$out" >&2
  exit 2
fi
exit 0
