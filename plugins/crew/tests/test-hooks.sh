#!/bin/bash
# Offline tests for the crew's hooks, on each agent's input from hook-input/:
# claude-session-start.json has the fields Claude Code's SessionStart sends (as recorded for docs/experiments.md #59);
# codex-session-start.json follows the session-start input schema in the Codex 0.172.0 binary, not a capture;
# antigravity-pre-invocation.json was captured from agy 1.5.20 on 2026-11-30, its paths made generic.
set -u
here=$(cd "$(dirname "$0")" && pwd)
hooks=$here/../hooks
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
# The hooks print the opening report and write markers' and log's home: keep them off the machine's real ones.
export HOME=$tmp/home CREW_PLANS=$tmp/plans CREW_HOME=$tmp/crew
unset CREW_KEEP_CHIEF CREW_STATUS
log=$CREW_HOME/hooks.log

check() { # name, condition...
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi
}
# A recorded input with its placeholders filled: @SESSION@, @TRANSCRIPT@, @CWD@, @SOURCE@.
input() { # file, session, transcript, cwd, source
  sed -e "s|@SESSION@|$2|g" -e "s|@TRANSCRIPT@|$3|g" -e "s|@CWD@|$4|g" -e "s|@SOURCE@|${5:-compact}|g" "$here/hook-input/$1"
}
mark() { mkdir -p "$CREW_HOME/chiefs" && : >"$CREW_HOME/chiefs/$1"; }

typed='{"type":"user","message":{"role":"user","content":"<command-message>crew:chief-engineer</command-message>\n<command-name>/crew:chief-engineer</command-name>"}}'
printf '%s\n' "$typed" >"$tmp/chief.jsonl"
printf '{"type":"user","message":{"role":"user","content":"hi"}}\n' >"$tmp/plain.jsonl"
mkdir -p "$tmp/home" "$tmp/plans/kettle" "$tmp/work" "$tmp/other"
work=$(cd "$tmp/work" && pwd -P)
other=$(cd "$tmp/other" && pwd -P)

echo "--- keep-chief, Claude Code"
claude() { # session, transcript, [source], [cwd]
  input claude-session-start.json "$1" "$2" "${4:-$work}" "${3:-compact}" | bash "$hooks/keep-chief.sh"
}
out=$(claude s-typed "$tmp/chief.jsonl")
check "re-states the role after a compaction" bash -c "grep -q '^<crew-chief>' <<<\"\$1\" && test \"\$(tail -n 1 <<<\"\$1\")\" = '</crew-chief>'" _ "$out"
check "carries the skill body" grep -q '## After a compaction' <<<"$out"
check "leaves out the frontmatter" bash -c "! grep -q 'disable-model-invocation' <<<\"\$1\"" _ "$out"
printf '%s\n' "${typed//crew:chief-engineer/cc-crew:chief-engineer}" >"$tmp/old.jsonl"
check "a chief started before the rename keeps its role" grep -q '^<crew-chief>' <<<"$(claude s-old "$tmp/old.jsonl")"
mark claude-s-marked
check "a session plans.py chief marked keeps its role, whatever its transcript" grep -q '^<crew-chief>' <<<"$(claude s-marked "$tmp/plain.jsonl")"
check "silent in a session without the role" test -z "$(claude s-plain "$tmp/plain.jsonl")"
mark codex-s-plain2
check "another agent's marker for another session does not count" test -z "$(claude s-plain "$tmp/plain.jsonl")"
check "silent on a start that is not a compaction" test -z "$(claude s-typed "$tmp/chief.jsonl" startup)"
check "silent with the off switch" test -z "$(CREW_KEEP_CHIEF=0 claude s-typed "$tmp/chief.jsonl")"
check "exits 0 without input" bash -c "bash '$hooks/keep-chief.sh' </dev/null"
check "a session id that could leave the markers' folder is not looked up" test -z "$(claude '../chiefs/claude-s-marked' "$tmp/plain.jsonl")"

printf '# kettle\n\nPhase: building.\nWaiting on: Victor: the merge\nRepository: %s\nHeld by: claude s-marked\n' "$work" >"$tmp/plans/kettle/plan.md"
rm -f "$log"
out=$(claude s-marked "$tmp/plain.jsonl")
after_role=$(sed -n '/^## After a compaction/,$p' <<<"$out")
check "the opening report follows the role" grep -qxF '<crew-plans>' <<<"$after_role"
check "the report reads the plans home, the holder and the repository from the input" grep -qxF -- "- kettle · building · waiting on Victor: the merge · held by this session" <<<"$out"
check "a delivery is logged with the hook, the agent and the session" grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z keep-chief claude s-marked$' "$log"
check "the log carries the report it delivered" grep -qF '  - kettle · building · waiting on Victor: the merge · held by this session' "$log"
check "the log names the role's file, not its text" bash -c "! grep -q 'After a compaction' '$log'"
out=$(cd "$other" && input claude-session-start.json s-marked "$tmp/plain.jsonl" "" | bash "$hooks/keep-chief.sh")
check "with an empty cwd the hook's own directory names the repository" grep -qxF "No plan under way in $other." <<<"$out"
rm -f "$log"
claude s-plain "$tmp/plain.jsonl" >/dev/null
check "nothing delivered, nothing logged" test ! -e "$log"

echo "--- keep-chief, Codex"
codex() { # session, [source]
  input codex-session-start.json "$1" "$tmp/rollout.jsonl" "$work" "${2:-compact}" | bash "$hooks/keep-chief.sh"
}
context() { python3 -c 'import json, sys; o = json.load(sys.stdin)["hookSpecificOutput"]; assert o["hookEventName"] == "SessionStart"; print(o["additionalContext"])'; }
: >"$tmp/rollout.jsonl"
mark codex-019a-cx
printf '# kettle\n\nPhase: building.\nWaiting on: Victor: the merge\nRepository: %s\nHeld by: codex 019a-cx\n' "$work" >"$tmp/plans/kettle/plan.md"
rm -f "$log"
out=$(codex 019a-cx | context)
check "a marked Codex chief gets the role as SessionStart context, in JSON" grep -q '^<crew-chief>' <<<"$out"
check "with the role's body" grep -q '## After a compaction' <<<"$out"
check "and the report for its own holder" grep -qxF -- "- kettle · building · waiting on Victor: the merge · held by this session" <<<"$out"
check "the delivery is logged as Codex's" grep -qE ' keep-chief codex 019a-cx$' "$log"
check "an unmarked Codex session gets nothing" test -z "$(codex 019a-other)"
check "nor a Codex start that is not a compaction" test -z "$(codex 019a-cx resume)"

echo "--- turn-end, Claude Code"
stop() { printf '{"session_id":"%s","transcript_path":"%s","background_tasks":[]}' "$1" "$2" | bash "$hooks/turn-end.sh"; }
out=$(stop s-marked "$tmp/plain.jsonl")
check "a marked chief's turn is recorded, and nothing printed" bash -c "test -z '$out' && test -f '$CREW_HOME/turns/s-marked.json'"
stop s-typed "$tmp/chief.jsonl" >/dev/null
check "a typed chief's turn is recorded" test -f "$CREW_HOME/turns/s-typed.json"
mark codex-cx-1
stop cx-1 "$tmp/plain.jsonl" >/dev/null
check "a Codex chief's Stop records nothing: the badge is Claude Code's" test ! -e "$CREW_HOME/turns/cx-1.json"
stop s-plain "$tmp/plain.jsonl" >/dev/null
check "a session outside the role records nothing" test ! -e "$CREW_HOME/turns/s-plain.json"

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
