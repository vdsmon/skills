#!/bin/bash
# Stop hook, Claude Code only: in a chief engineer's session, records the background tasks and wakeups still out when the
# turn ends, so the status line badge can say what the session waits on (plans.py turn-end). Off with CREW_STATUS=off.
# Fails open toward the badge's own reading: when this writes nothing, the badge finds no record newer than the
# transcript's last entry and says what the transcript alone shows. Prints nothing, since stdout would reach the model,
# so it has nothing for hooks.log.
set -u

[ "${CREW_STATUS:-}" = off ] && exit 0
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)
[ "$(marked_chief "$(field session_id)")" = claude ] ||
  bash "$here/../scripts/chief-active.sh" "$(field transcript_path)" || exit 0
printf '%s' "$input" | python3 "$here/../scripts/plans.py" turn-end >/dev/null 2>&1
exit 0
