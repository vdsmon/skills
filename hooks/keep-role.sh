#!/bin/bash
# Compaction hook for Claude Code and Codex: puts the session's role and its mission back in force when it had them. In
# a Claude Code fork, says that the role did not follow.
# Both hosts deliver on SessionStart with source compact, Codex at the next prompt (seen on 0.180.0).
# Claude Code re-attaches invoked skills after a compaction, but only as context "where still relevant", and newest first
# within a 25k-token budget, so the role typed at the start of a long session is the first one dropped. Codex re-attaches
# none.
# A fork has a new session ID, so its parent's marker does not count, and the event names no parent. The conversation
# comes along, so the model can tell whether to set the role again.
# A session has the role that crew role set recorded, and bin/roles.py puts the text together.
# Off switch: CREW_KEEP_ROLE=0.
# Fails open toward silence: any missing input prints nothing, because a wrong role is worse than a missing one.
set -u

if [ "${CREW_KEEP_ROLE:-1}" = 0 ]; then exit 0; fi
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)

id=$(field session_id)
source=$(field source)
if [ "$source" = fork ]; then
  line='This session is a fork with a new ID, and no crew role follows it. If you were the Architect of a mission or a Driver and carry that work on here, run `crew role set` again with that role and its mission file, and your dispatch if you are a Driver. A side copy leaves it unset.'
  printf '%s\n' "<crew-role>$line</crew-role>"
  log_delivery keep-role claude "$id" "$line"
  exit 0
fi
[ "$source" = compact ] || exit 0
restore "$id" && [ "$agent" != antigravity ] || exit 0
if [ "$agent" = codex ]; then
  # The field Codex's output schemas (in its 0.172.0 binary) give context; whether it also takes plain stdout is
  # unchecked. codex.json sets additionalContextLimit to 0 so the text arrives whole.
  printf '%s' "$text" | python3 -c 'import json, sys; json.dump({"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": sys.stdin.read()}}, sys.stdout)'
else
  printf '%s\n' "$text"
fi
log_delivery keep-role "$agent" "$id" "$line"
exit 0
