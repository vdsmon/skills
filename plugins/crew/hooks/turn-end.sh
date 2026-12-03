#!/bin/bash
# Claude Code reads a Stop decision on stdout. Fail open if the session or outstanding work cannot be identified.
# CREW_STATUS=off disables the Stop hook, including the badge record.
set -u

[ "${CREW_STATUS:-}" = off ] && exit 0
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)
[ "$(marked_chief "$(field session_id)")" = claude ] ||
  bash "$here/../scripts/chief-active.sh" "$(field transcript_path)" || lab_typed "$(field transcript_path)" || exit 0
printf '%s' "$input" | python3 "$here/../scripts/plans.py" turn-end 2>/dev/null
exit 0
