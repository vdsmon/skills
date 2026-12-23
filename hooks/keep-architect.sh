#!/bin/bash
# Compaction hook for Claude Code and Codex: puts the architect's role back in force when the session had it. In a Claude
# Code fork, says that the role did not follow.
# Claude Code re-attaches invoked skills after a compaction, but only as context "where still relevant", and newest first
# within a 25k-token budget, so the role typed at the start of a long session is the first one dropped. It delivers on
# SessionStart with source compact.
# Codex re-attaches none. Its /compact fires PostCompact, which cannot add context, so for a Codex session PostCompact
# leaves a mark. On the next prompt, SessionStart with source compact (seen on 0.180.0, not on 0.172.0) or else
# UserPromptSubmit delivers once and clears it.
# A fork has a new session ID, so its parent's marker does not count, and the event names no parent. The conversation
# comes along, so the model can tell whether to set the role again.
# A session has the role when crew role set marked it.
# Off switch: CREW_KEEP_ARCHITECT=0.
# Fails open toward silence: any missing input prints nothing, because a wrong role is worse than a missing one.
set -u

if [ "${CREW_KEEP_ARCHITECT:-1}" = 0 ]; then exit 0; fi
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)

event=$(field hook_event_name)
id=$(field session_id)
compacted=$crew_home/compacted/codex-$id
if [ "$event" = SessionStart ] && [ "$(field source)" = fork ]; then
  text='This session is a fork with a new ID, and no crew role follows it. If you are the appointed Architect and carry that work on here, run `crew role set`. A side copy leaves it unset.'
  with_marker "<crew-architect>$text</crew-architect>"
  log_delivery keep-architect claude "$id" "$text"
  exit 0
fi
marked=$(marked_role "$id") || exit 0
agent=${marked% *}
role=${marked#* }
[ "$agent" != antigravity ] && [ "$role" = architect ] || exit 0
case $event in
  PostCompact)
    [ "$agent" = codex ] && mkdir -p "$crew_home/compacted" 2>/dev/null && : >"$compacted" 2>/dev/null
    exit 0 ;;
  UserPromptSubmit)
    [ "$agent" = codex ] && [ -e "$compacted" ] || exit 0 ;;
  *)
    [ "$(field source)" = compact ] || exit 0
    event=SessionStart ;;
esac
rm -f "$compacted"
use_workspace || exit 0
skill=$root/.agents/skills/architect/SKILL.md
[ -r "$skill" ] || exit 0
body=$(awk 'f >= 2 { print } /^---$/ { f++ }' "$skill")
text=$(printf '<crew-architect>\nAfter compaction your selected role is still architect. If this is incomplete, read it whole from %s before anything else. Follow its "After a compaction" section. A role or summary grants no permission.\n\n%s\n</crew-architect>' "$skill" "$body")
text=$(with_marker "$text")
if [ "$agent" = codex ]; then
  # The field Codex's output schemas (in its 0.172.0 binary) give context; whether it also takes plain stdout is
  # unchecked. codex.json sets additionalContextLimit to 0 so the role arrives whole.
  printf '%s' "$text" | python3 -c 'import json, sys; json.dump({"hookSpecificOutput": {"hookEventName": sys.argv[1], "additionalContext": sys.stdin.read()}}, sys.stdout)' "$event"
else
  printf '%s\n' "$text"
fi
log_delivery keep-architect "$agent" "$id" "on $event: the role from $skill"
exit 0
