#!/bin/bash
# PreInvocation hook for Antigravity, declared in the plugin's root hooks.json, the only hooks file it reads: at the first
# model call of each turn in a chief's session, a one-line reminder to re-read the role.
# Antigravity has no compaction event and no UserPromptSubmit for plugins, and its SessionStart fires only when a
# conversation starts, so nothing can put the role back the moment a compaction drops it. PreInvocation fires before every
# model call; invocationNum is 0 on the first of each turn, so the line comes once per prompt, not once per tool call.
# Off switch: CREW_KEEP_CHIEF=0, as for keep-chief.
# Antigravity reads a JSON object from the hook on every call, so silence is {}; it fails open toward silence.
set -u

silent() { printf '{}\n'; exit 0; }
[ "${CREW_KEEP_CHIEF:-1}" = 0 ] && silent
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)

[ "$(number invocationNum)" = 0 ] || silent
id=$(field conversationId)
[ "$(marked_chief "$id")" = antigravity ] || silent
line="You are the chief engineer; if the role text is no longer in front of you, re-read it: $(cd "$here/.." && pwd)/skills/chief-engineer/SKILL.md"
log_delivery remind-chief antigravity "$id" "$line"
printf '%s' "<crew-chief>$line</crew-chief>" |
  python3 -c 'import json, sys; json.dump({"injectSteps": [{"systemMessage": {"systemMessage": sys.stdin.read()}}]}, sys.stdout)'
printf '\n'
exit 0
