#!/bin/bash
# Compaction hook for Claude Code and Codex: puts a crew role back in force when the session
# had it. A chief engineer's comes with the opening report of the plans under way in the session's repository; a lab
# lead's comes alone, since its notebook is what it re-reads.
# Claude Code re-attaches invoked skills after a compaction, but only as context "where still relevant", and newest first
# within a 25k-token budget, so the role typed at the start of a long session is the first one dropped. It delivers on
# SessionStart with source compact.
# Codex re-attaches none. Its /compact fires PostCompact, which cannot add context, and no SessionStart (Rung 2, 0.172.0),
# so for a Codex session PostCompact leaves a mark and the next UserPromptSubmit delivers once and clears it.
# SessionStart with source compact delivers for Codex too, in case a compaction ever fires it, and clears the mark.
# A session has a role when crew plans chief or crew plans lab marked it.
# Off switch: CREW_KEEP_CHIEF=0.
# Fails open toward silence: any missing input prints nothing, because a wrong role is worse than a missing one.
set -u

[ "${CREW_KEEP_CHIEF:-1}" = 0 ] && exit 0
here=$(cd "$(dirname "$0")" && pwd)
. "$here/common.sh"
input=$(cat)

event=$(field hook_event_name)
id=$(field session_id)
compacted=$crew_home/compacted/codex-$id
marked=$(marked_role "$id") || exit 0
agent=${marked% *}
[ "$agent" = antigravity ] && exit 0
role=${marked#* }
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
skill=$root/.agents/skills/$role/SKILL.md
[ -r "$skill" ] || exit 0
tag=crew-${role%%-*}
report=""
if [ "$role" = chief-engineer ]; then
  report=$("$crew" plans report --session "$agent" "$id" 2>/dev/null)
fi
body=$(awk 'f >= 2 { print } /^---$/ { f++ }' "$skill")
header=$(printf '<%s>\nAfter compaction your selected role is still %s. If this is incomplete, read it whole from %s before anything else. Follow its "After a compaction" section. A role or summary grants no permission.\n' "$tag" "${role/-/ }" "$skill")
# Claude shows only a 2,000-character preview above 10,000 characters. Keep the
# complete role even when a repository has an unusually large opening report.
if [ "$agent" = claude ] && [ "$((${#header} + ${#report} + ${#body} + 32))" -ge 10000 ]; then
  report="Read the full opening report with crew plans report --agent claude before acting."
fi
text=$(
  printf '%s\n\n' "$header"
  if [ -n "$report" ]; then printf '%s\n\n' "$report"; fi
  printf '%s\n</%s>' "$body" "$tag"
)
text=$(with_marker "$text")
if [ "$agent" = codex ]; then
  # The field Codex's output schemas (in its 0.172.0 binary) give context; whether it also takes plain stdout is
  # unchecked. hooks.json sets additionalContextLimit to 0 for long reports.
  printf '%s' "$text" | python3 -c 'import json, sys; json.dump({"hookSpecificOutput": {"hookEventName": sys.argv[1], "additionalContext": sys.stdin.read()}}, sys.stdout)' "$event"
else
  printf '%s\n' "$text"
fi
log_delivery keep-chief "$agent" "$id" "on $event: the role from $skill${report:+, then the plans report:
$report}"
exit 0
