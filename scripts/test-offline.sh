#!/usr/bin/env bash
# Run the offline checks four at a time, each with its own temporary home and a deadline: scripts/check.py, the
# Python tests and every tests/test-*.sh, or only the ones named. Prints the log of each failure, then exits 1.
#
# Usage: scripts/test-offline.sh [scripts/check.py | unittest | tests/test-<name>.sh]...
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export work GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
unset CODEX_HOME CREW_HOME CREW_PLANS ORCA_CLI_COMMAND ORCA_STRUCTURED_SESSION

suite() { # <name>
  local home status
  case $1 in
    unittest) set -- "$1" python3 -B -m unittest discover -s tests ;;
    *.py) set -- "$1" python3 "$1" ;;
    *) set -- "$1" bash "$1" ;;
  esac
  home=$(mktemp -d "$work/XXXXXX")
  # The slowest suite takes about half a minute, more on a busy machine. A hung one has to fail, not hold the run.
  HOME=$home timeout -k 10s 10m "${@:2}" >"$home.log" 2>&1 </dev/null
  status=$?
  if [ $status = 0 ]; then
    echo "ok $1$(sed -n 's/^skip: / (skipped: /p' "$home.log" | sed 's/$/)/')"
    return
  fi
  echo "FAILED $1 (exit $status)"
  cat "$home.log"
  return 1
}
export -f suite

suites=(scripts/check.py unittest tests/test-*.sh)
for name in "$@"; do
  # A name outside the list could run nothing and still pass.
  [[ " ${suites[*]} " = *" $name "* ]] || { printf 'no suite %s, only:\n' "$name"; printf '  %s\n' "${suites[@]}"; exit 2; } >&2
done
[ $# -gt 0 ] || set -- "${suites[@]}"
printf '%s\n' "$@" | xargs -P 4 -I{} bash -c 'suite "$1"' _ {} || exit 1
echo "No failure in $# offline suites."
