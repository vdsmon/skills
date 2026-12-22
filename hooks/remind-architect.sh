#!/bin/bash
# PreInvocation hook for Antigravity, declared in hooks/antigravity.json: at the first
# model call of each turn in an architect's session, a one-line reminder to re-read the role, followed by the
# context check's suggestion when bin/context_health.py has one.
# Antigravity has no compaction event and no UserPromptSubmit for plugins, and its SessionStart fires only when a
# conversation starts, so nothing can put the role back the moment a compaction drops it. PreInvocation fires before every
# model call; invocationNum is 0 on the first of each turn, so the line comes once per prompt, not once per tool call.
# Off switch: CREW_KEEP_ARCHITECT=0, or CREW_KEEP_CHIEF=0 from before the rename, as for keep-architect.
# Antigravity reads a JSON object from the hook on every call, so silence is {}; it fails open toward silence.
set -u

silent() { printf '{}\n'; exit 0; }
if [ "${CREW_KEEP_ARCHITECT:-1}" = 0 ] || [ "${CREW_KEEP_CHIEF:-1}" = 0 ]; then silent; fi
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)

[ "$(field invocationNum)" = 0 ] || silent
id=$(field conversationId)
marked=$(marked_role "$id") || silent
[ "${marked% *}" = antigravity ] && [ "${marked#* }" = architect ] || silent
use_workspace || silent
text="You are the architect on Victor's crew; if the role text is no longer in front of you, re-read it: $root/.agents/skills/architect/SKILL.md"
transcript=$(field transcriptPath 2>/dev/null || true)
if [ -n "$transcript" ] && [ -f "$here/../bin/context_health.py" ]; then
  health=$(python3 -IB "$here/../bin/context_health.py" "$transcript" 2>/dev/null || true)
  if [ -n "$health" ]; then text+=$'\n'$health; fi
fi
log_delivery remind-architect antigravity "$id" "$text"
with_marker "<crew-architect>$text</crew-architect>" |
  python3 -c 'import json, sys; json.dump({"injectSteps": [{"systemMessage": {"systemMessage": sys.stdin.read()}}]}, sys.stdout)'
printf '\n'
exit 0
