#!/usr/bin/env bash
# Run every offline check: scripts/check.py, the Python tests and tests/test-*.sh. Suites named
# live-*.sh spend tokens and never run here. Runs all of them even when one fails, then exits 1 if any did.
#
# Usage: scripts/test-offline.sh
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

test_home=$(mktemp -d)
trap 'rm -rf "$test_home"' EXIT
export HOME="$test_home" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
unset CODEX_HOME CREW_HOME CREW_PLANS ORCA_CLI_COMMAND ORCA_STRUCTURED_SESSION
failed=""
ran=0
suite() { # <name> <command...>
  local name=$1
  shift
  ran=$((ran + 1))
  echo "=== $name"
  # The slowest suite takes about three minutes on a busy machine. A hung one has to fail, not hold the run.
  timeout -k 10s 10m "$@" || failed="$failed $name"
  echo
}

suite scripts/check.py python3 scripts/check.py
suite unittest python3 -B -m unittest discover -s tests
for file in tests/test-*.sh; do
  suite "$file" bash "$file"
done

if [ -n "$failed" ]; then
  echo "FAILED:$failed" >&2
  exit 1
fi
echo "All $ran offline suites passed."
