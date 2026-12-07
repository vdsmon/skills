#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
watch=$(sed -n '/^## Watch$/,/^## Resets/p' "$root/.agents/skills/codex-usage/SKILL.md")
for route in "Claude Code.*Monitor" "Orca worker"; do
  if ! grep -Eq "$route" <<< "$watch"; then
    echo "Missing watch instructions for $route" >&2
    exit 1
  fi
done
worker=$(grep -F 'Orca worker' <<< "$watch")
for event in watch.py LOW "LIMIT REACHED" "AUTO RESET"; do
  grep -Fq "$event" <<< "$worker" || { echo "Missing $event in worker brief" >&2; exit 1; }
done
echo "ok   Watch routes Claude Code to Monitor and gives the Orca worker its command and alerts"
