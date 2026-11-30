#!/bin/bash
# SessionStart hook for compactions: puts the chief engineer's role back in force when the session had it,
# followed by the opening report of the plans under way in the session's repository.
# Claude Code re-attaches invoked skills after a compaction, but only as context "where still relevant", and newest first
# within a 25k-token budget, so the role typed at the start of a long session is the first one dropped.
# A chief's session is one plans.py chief marked, or a Claude session whose transcript shows the role typed
# (a chief started before the markers existed).
# Off switch: CREW_KEEP_CHIEF=0.
# Fails open toward silence: any missing input prints nothing, because a wrong role is worse than a missing one.
set -u

[ "${CREW_KEEP_CHIEF:-1}" = 0 ] && exit 0
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
. "$here/common.sh"
input=$(cat)

[ "$(field source)" = compact ] || exit 0
id=$(field session_id)
agent=$(marked_chief "$id") ||
  { bash "$root/scripts/chief-active.sh" "$(field transcript_path)" && agent=claude; } || exit 0
skill=$root/skills/chief-engineer/SKILL.md
[ -r "$skill" ] || exit 0
cwd=$(field cwd)
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
report=$(cd "$cwd" && python3 "$root/scripts/plans.py" report --session "$agent" "$id" 2>/dev/null)

printf '<crew-chief>\nThe conversation was just compacted. This session took the chief engineer'"'"'s role on Victor'"'"'s crew, so you are still the chief engineer. The role below is in force for the rest of this session, not background context. Follow its "After a compaction" section now.\n\n'
awk 'f >= 2 { print } /^---$/ { f++ }' "$skill"
printf '\n%s\n</crew-chief>\n' "$report"
log_delivery keep-chief "$agent" "$id" "the role from $skill, then the plans report:
$report"
exit 0
