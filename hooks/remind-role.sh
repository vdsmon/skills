#!/bin/bash
# PreInvocation hook for Antigravity, declared in hooks/antigravity.json: at the first
# model call of each turn in a session with a role, a one-line reminder to re-read the role and its mission.
# Antigravity has no compaction event and no UserPromptSubmit, and its SessionStart fires only when a
# conversation starts, so nothing can put the role back the moment a compaction drops it. PreInvocation fires before every
# model call; invocationNum is 0 on the first of each turn, so the line comes once per prompt, not once per tool call.
# Off switch: CREW_KEEP_ROLE=0, as for keep-role.
# Antigravity reads a JSON object from the hook on every call, so silence is {}; it fails open toward silence.
set -u

silent() { printf '{}\n'; exit 0; }
if [ "${CREW_KEEP_ROLE:-1}" = 0 ]; then silent; fi
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)

[ "$(field invocationNum)" = 0 ] || silent
id=$(field conversationId)
restore "$id" && [ "$agent" = antigravity ] || silent
log_delivery remind-role antigravity "$id" "$line"
printf '%s' "$text" |
  python3 -c 'import json, sys; json.dump({"injectSteps": [{"systemMessage": {"systemMessage": sys.stdin.read()}}]}, sys.stdout)'
printf '\n'
exit 0
