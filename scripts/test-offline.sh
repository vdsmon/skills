#!/usr/bin/env bash
# Run every offline test suite: tests/test-*.sh. Suites named live-*.sh spend
# tokens and never run here. Runs all suites even when one fails, then exits 1 if any did.
#
# Usage: scripts/test-offline.sh
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

PANEL_NODE=$(node -p process.execPath) || { echo "Cannot resolve Node for the panel drift suite" >&2; exit 1; }
export PANEL_NODE

test_home=$(mktemp -d)
trap 'rm -rf "$test_home"' EXIT
export HOME="$test_home" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
unset CODEX_HOME CREW_HOME CREW_PLANS ORCA_CLI_COMMAND ORCA_STRUCTURED_SESSION
failed=""
ran=0
for suite in tests/test-*.sh; do
  [ -f "$suite" ] || continue
  ran=$((ran + 1))
  echo "=== $suite"
  bash "$suite" || failed="$failed $suite"
  echo
done

if [ "$ran" -eq 0 ]; then
  echo "no offline suites found" >&2
  exit 1
fi
if [ -n "$failed" ]; then
  echo "FAILED:$failed" >&2
  exit 1
fi
echo "All $ran offline suites passed."
