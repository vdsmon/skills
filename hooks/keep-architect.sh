#!/bin/bash
# Compaction hook for Claude Code and Codex: puts the architect's role back in force when the session had it.
# Claude Code re-attaches invoked skills after a compaction, but only as context "where still relevant", and newest first
# within a 25k-token budget, so the role typed at the start of a long session is the first one dropped. It delivers on
# SessionStart with source compact.
# Codex re-attaches none. Its /compact fires PostCompact, which cannot add context, and no SessionStart (Rung 2, 0.172.0),
# so for a Codex session PostCompact leaves a mark and the next UserPromptSubmit delivers once and clears it.
# SessionStart with source compact delivers for Codex too, in case a compaction ever fires it, and clears the mark.
# A session has the role when crew role set marked it.
# Off switch: CREW_KEEP_ARCHITECT=0, or CREW_KEEP_CHIEF=0 from before the rename.
# Fails open toward silence: any missing input prints nothing, because a wrong role is worse than a missing one.
set -u

if [ "${CREW_KEEP_ARCHITECT:-1}" = 0 ] || [ "${CREW_KEEP_CHIEF:-1}" = 0 ]; then exit 0; fi
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)

event=$(field hook_event_name)
id=$(field session_id)
compacted=$crew_home/compacted/codex-$id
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
