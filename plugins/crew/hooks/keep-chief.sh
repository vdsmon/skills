#!/bin/bash
# Compaction hook for Claude Code and Codex (both read hooks/hooks.json): puts the chief engineer's role back in force
# when the session had it, with the opening report of the plans under way in the session's repository.
# Claude Code re-attaches invoked skills after a compaction, but only as context "where still relevant", and newest first
# within a 25k-token budget, so the role typed at the start of a long session is the first one dropped. It delivers on
# SessionStart with source compact.
# Codex re-attaches none. Its /compact fires PostCompact, which cannot add context, and no SessionStart (Rung 2, 0.172.0),
# so for a Codex chief PostCompact leaves a mark and the next UserPromptSubmit delivers once and clears it.
# SessionStart with source compact delivers for Codex too, in case a compaction ever fires it, and clears the mark.
# Both agents run all three events, so the Codex steps act only on a Codex chief's marker: Claude never gets a second copy.
# A chief's session is one plans.py chief marked, or a Claude session whose transcript shows the role typed
# (a chief started before the markers existed).
# The lab lead's role comes back the same way, for a Claude session whose transcript shows it typed. It has no marker,
# so a Codex or Antigravity lab lead gets nothing here and finds the role through its notebook's first lines.
# Off switch: CREW_KEEP_CHIEF=0.
# Fails open toward silence: any missing input prints nothing, because a wrong role is worse than a missing one.
set -u

[ "${CREW_KEEP_CHIEF:-1}" = 0 ] && exit 0
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
. "$here/common.sh"
input=$(cat)

# Exits 0 when the Claude Code transcript shows /crew:lab-lead typed by the user, as chief-active.sh does for the chief.
lab_typed() { # transcript
  [ -n "$1" ] && [ -r "$1" ] &&
    grep -q -m 1 -F '"role":"user","content":"<command-message>crew:lab-lead</command-message>' "$1"
}

role=chief-engineer
event=$(field hook_event_name)
id=$(field session_id)
compacted=$crew_home/compacted/codex-$id
case $event in
  PostCompact)
    [ "$(marked_chief "$id")" = codex ] && mkdir -p "$crew_home/compacted" 2>/dev/null && : >"$compacted" 2>/dev/null
    exit 0 ;;
  UserPromptSubmit)
    [ "$(marked_chief "$id")" = codex ] && [ -e "$compacted" ] || exit 0
    agent=codex ;;
  *)
    [ "$(field source)" = compact ] || exit 0
    event=SessionStart
    agent=$(marked_chief "$id") ||
      { bash "$root/scripts/chief-active.sh" "$(field transcript_path)" && agent=claude; } ||
      { lab_typed "$(field transcript_path)" && agent=claude && role=lab-lead; } || exit 0 ;;
esac
rm -f "$compacted"
skill=$root/skills/$role/SKILL.md
[ -r "$skill" ] || exit 0
if [ "$role" = lab-lead ]; then
  # The lab lead holds no plans, so its role comes back alone; its notebook is what it re-reads.
  printf '<crew-lab>\nThe conversation was just compacted. This session took the lab lead'"'"'s role on Victor'"'"'s crew, so you are still the lab lead. The role below is in force for the rest of this session, not background context. If it reaches you cut short, read it whole from %s before anything else. Then follow its "After a compaction" section.\n\n' "$skill"
  awk 'f >= 2 { print } /^---$/ { f++ }' "$skill"
  printf '</crew-lab>\n'
  log_delivery keep-chief "$agent" "$id" "on $event: the role from $skill"
  exit 0
fi
cwd=$(field cwd)
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd=$PWD
report=$(cd "$cwd" && python3 "$root/scripts/plans.py" report --session "$agent" "$id" 2>/dev/null)

# The report comes before the role: Claude Code shows a hook's output past 10,000 characters only as a 2,000-character
# preview and a file path, and the role alone is longer, so the header says where to read it whole.
text=$(printf '<crew-chief>\nThe conversation was just compacted. This session took the chief engineer'"'"'s role on Victor'"'"'s crew, so you are still the chief engineer. The role, after the plans report below, is in force for the rest of this session, not background context. If it reaches you cut short, read it whole from %s before anything else. Then follow its "After a compaction" section.\n\n%s\n\n' "$skill" "$report"
  awk 'f >= 2 { print } /^---$/ { f++ }' "$skill"
  printf '</crew-chief>')
if [ "$agent" = codex ]; then
  # The field Codex's output schemas (in its 0.172.0 binary) give context; whether it also takes plain stdout is
  # unchecked. hooks.json sets additionalContextLimit to 0, since the role is past the 2,500-token default.
  printf '%s' "$text" | python3 -c 'import json, sys; json.dump({"hookSpecificOutput": {"hookEventName": sys.argv[1], "additionalContext": sys.stdin.read()}}, sys.stdout)' "$event"
else
  printf '%s\n' "$text"
fi
log_delivery keep-chief "$agent" "$id" "on $event: the role from $skill, then the plans report:
$report"
exit 0
