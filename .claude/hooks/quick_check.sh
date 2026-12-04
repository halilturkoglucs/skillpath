#!/usr/bin/env bash
# Stop hook: before Claude ends its turn, the code must compile without
# warnings and pass `credo --strict`. On failure, exit 2 sends the output
# back to Claude so it fixes the problem first. Runs only when Elixir files
# changed, to keep turns without code changes fast.
set -u
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0

input=$(cat)
# Avoid an endless loop: if this hook already blocked once, let Claude stop.
if printf '%s' "$input" | grep -q '"stop_hook_active": *true'; then
  exit 0
fi

if [ -z "$(git status --porcelain -- '*.ex' '*.exs' '*.heex' 2>/dev/null)" ]; then
  exit 0
fi

if ! out=$(mix compile --warnings-as-errors 2>&1); then
  printf 'Compile failed or has warnings:\n%s\n' "$(printf '%s' "$out" | tail -40)" >&2
  exit 2
fi

if ! out=$(mix credo --strict 2>&1); then
  printf 'credo --strict found issues:\n%s\n' "$(printf '%s' "$out" | tail -40)" >&2
  exit 2
fi
exit 0
