#!/bin/bash
# Offline tests for the crew's hooks, on each agent's input from hook-input/:
# claude-session-start.json was captured from Claude Code 2.1.332 on 2026-11-30 (a startup; compact differs only in source);
# codex-post-compact.json is the input Rung 2 recorded from Codex 0.172.0 on a manual /compact (ids made generic);
# codex-session-start.json and codex-user-prompt-submit.json follow the input schemas in that binary, not captures;
# antigravity-pre-invocation.json was captured from agy 1.5.20 on 2026-11-30, its paths made generic.
set -u
here=$(cd "$(dirname "$0")" && pwd)
hooks=$here/../hooks
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
# The hooks print the opening report and write markers' and log's home: keep them off the machine's real ones.
export HOME=$tmp/home CREW_PLANS=$tmp/plans CREW_HOME=$tmp/crew
unset CREW_KEEP_CHIEF CREW_STATUS ORCA_CLI_COMMAND ORCA_STRUCTURED_SESSION ORCA_AGENT_SESSION_ID ORCA_TERMINAL_HANDLE
log=$CREW_HOME/hooks.log

check() { # name, condition...
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi
}
# A recorded input with its placeholders filled: @SESSION@, @TRANSCRIPT@, @CWD@, and @SOURCE@ or @INVOCATION@.
input() { # file, session, transcript, cwd, source or invocation number
  sed -e "s|@SESSION@|$2|g" -e "s|@TRANSCRIPT@|$3|g" -e "s|@CWD@|$4|g" -e "s|@SOURCE@|${5:-compact}|g" -e "s|@INVOCATION@|${5:-0}|g" "$here/hook-input/$1"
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
printf '%s\n' "${typed//crew:chief-engineer/crew:lab-lead}" >"$tmp/lab.jsonl"
out=$(claude s-lab "$tmp/lab.jsonl")
check "a lab lead gets its own role back after a compaction" bash -c "grep -q '^<crew-lab>' <<<\"\$1\" && test \"\$(tail -n 1 <<<\"\$1\")\" = '</crew-lab>'" _ "$out"
check "with the lab lead's text, not the chief's" bash -c "grep -q '^# Lab lead' <<<\"\$1\" && ! grep -q '^# Chief engineer' <<<\"\$1\"" _ "$out"
check "a lab lead is silent on a start that is not a compaction" test -z "$(claude s-lab "$tmp/lab.jsonl" startup)"
check "exits 0 without input" bash -c "bash '$hooks/keep-chief.sh' </dev/null"
mkdir -p "$CREW_HOME/chiefs/claude-a"
check "a session id that could leave the markers' folder is not looked up" test -z "$(claude 'a/../claude-s-marked' "$tmp/plain.jsonl")"

printf '# kettle\n\nPhase: building.\nWaiting on: Victor: the merge\nRepository: %s\nHeld by: claude s-marked\n' "$work" >"$tmp/plans/kettle/plan.md"
rm -f "$log"
out=$(claude s-marked "$tmp/plain.jsonl")
report_end=$(grep -nxF '</crew-plans>' <<<"$out" | cut -d: -f1)
role_start=$(grep -nx '# Chief engineer' <<<"$out" | cut -d: -f1)
check "the opening report comes before the role" test "${report_end:-0}" -gt 0 -a "${report_end:-0}" -lt "${role_start:-0}"
check "and within Claude Code's 2,000-character preview" test "$(head -n "${report_end:-0}" <<<"$out" | wc -c)" -lt 2000
check "the header names the role's file to read it whole" grep -qF "read it whole from $(cd "$here/.." && pwd)/skills/chief-engineer/SKILL.md" <<<"$out"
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
context() { # [event]
  python3 -c 'import json, sys; o = json.load(sys.stdin)["hookSpecificOutput"]; assert o["hookEventName"] == sys.argv[1]; print(o["additionalContext"])' "${1:-SessionStart}"
}
postcompact() { input codex-post-compact.json "$1" "$tmp/rollout.jsonl" "$work" | bash "$hooks/keep-chief.sh"; }
prompt() { input codex-user-prompt-submit.json "$1" "$tmp/rollout.jsonl" "$work" | bash "$hooks/keep-chief.sh"; }
compacted=$CREW_HOME/compacted/codex-019a-cx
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

# What Codex 0.172.0 fires on /compact: PostCompact, then the user's next prompt.
rm -f "$log"
check "a prompt before any compaction gets nothing" test -z "$(prompt 019a-cx)"
check "PostCompact prints nothing" test -z "$(postcompact 019a-cx)"
check "and marks the chief's session compacted" test -e "$compacted"
out=$(prompt 019a-cx | context UserPromptSubmit)
check "the next prompt gets the role as UserPromptSubmit context" bash -c "grep -q '^<crew-chief>' <<<\"\$1\" && grep -q '## After a compaction' <<<\"\$1\"" _ "$out"
check "with the report for its own holder" grep -qxF -- "- kettle · building · waiting on Victor: the merge · held by this session" <<<"$out"
check "the delivery is logged with its event" grep -qF '  on UserPromptSubmit: the role from' "$log"
check "the mark is cleared" test ! -e "$compacted"
check "so the prompt after gets nothing" test -z "$(prompt 019a-cx)"
postcompact 019a-other >/dev/null
check "PostCompact marks no session outside the role" test ! -e "$CREW_HOME/compacted/codex-019a-other"
postcompact 019a-cx >/dev/null
CREW_KEEP_CHIEF=0 prompt 019a-cx >/dev/null
check "the off switch delivers nothing on a prompt" test -e "$compacted"
codex 019a-cx >/dev/null
check "a SessionStart on compact clears the mark" test ! -e "$compacted"
check "so no second copy follows on the prompt" test -z "$(prompt 019a-cx)"

echo "--- no second copy for Claude Code, which runs the same events"
cpost() { printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"PostCompact","trigger":"manual"}' "$1" "$2" "$work" | bash "$hooks/keep-chief.sh"; }
cprompt() { printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"hi"}' "$1" "$2" "$work" | bash "$hooks/keep-chief.sh"; }
check "PostCompact in a marked Claude chief prints nothing" test -z "$(cpost s-marked "$tmp/plain.jsonl")"
check "and marks nothing" test ! -e "$CREW_HOME/compacted/codex-s-marked"
check "the next prompt in it gets nothing" test -z "$(cprompt s-marked "$tmp/plain.jsonl")"
check "nor in a typed Claude chief" test -z "$(cpost s-typed "$tmp/chief.jsonl"; cprompt s-typed "$tmp/chief.jsonl")"

echo "--- remind-chief, Antigravity"
agy() { # conversation, [invocation number]
  input antigravity-pre-invocation.json "$1" "" "$work" "${2:-0}" | bash "$hooks/remind-chief.sh"
}
reminder() { python3 -c 'import json, sys; print(json.load(sys.stdin)["injectSteps"][0]["systemMessage"]["systemMessage"])'; }
mark antigravity-c2cb-ag
rm -f "$log"
out=$(agy c2cb-ag | reminder)
check "a marked Antigravity chief gets the one-line reminder as a system message" grep -qx "<crew-chief>You are the chief engineer; if the role text is no longer in front of you, re-read it: .*/skills/chief-engineer/SKILL.md</crew-chief>" <<<"$out"
check "the reminder names a role file that exists" test -r "$(sed 's/.*re-read it: \(.*\)<\/crew-chief>/\1/' <<<"$out")"
check "the delivery is logged as Antigravity's" grep -qE ' remind-chief antigravity c2cb-ag$' "$log"
check "the log carries the line" grep -qF '  You are the chief engineer; if the role text' "$log"
check "a later model call in the same turn gets {}" test "$(agy c2cb-ag 1)" = '{}'
check "an unmarked conversation gets {}" test "$(agy c2cb-other)" = '{}'
check "a Codex chief's conversation id gets {}: only Antigravity's marker counts" test "$(agy 019a-cx)" = '{}'
check "the off switch gives {}" test "$(CREW_KEEP_CHIEF=0 agy c2cb-ag)" = '{}'
check "no input gives {}" test "$(bash "$hooks/remind-chief.sh" </dev/null)" = '{}'
check "the log holds one delivery" test "$(grep -c ' remind-chief ' "$log")" = 1

echo "--- declarations"
# Every command each agent's hooks file declares runs a script of the plugin that exists and is executable.
plugin=$(cd "$here/.." && pwd)
declared() { python3 - "$plugin" <<'PY'
import json, re, sys
root = sys.argv[1]
hooks_of = {
    ".claude-plugin/plugin.json": lambda d: d["hooks"],
    "hooks/hooks.json": lambda d: d["hooks"],
    "hooks.json": lambda d: {e: v for h in d.values() for e, v in h.items() if e != "enabled"},
}
for name, get in hooks_of.items():
    for event, entries in get(json.load(open(f"{root}/{name}"))).items():
        for entry in entries:
            for h in entry.get("hooks", [entry]):
                path = re.sub(r'^"?(\$\{CLAUDE_PLUGIN_ROOT\}|\.)/([^"]*)"?$', r"\2", h["command"])
                print(name, event, path)
PY
}
while read -r file event path; do
  check "$file $event runs $path" test -x "$plugin/$path"
done < <(declared)
check "keep-chief runs on compactions only" python3 -c "import json; assert json.load(open('$plugin/hooks/hooks.json'))['hooks']['SessionStart'][0]['matcher'] == 'compact'"
check "Codex keeps the role in context, never in a file, on both events that deliver it" python3 -c "import json; h = json.load(open('$plugin/hooks/hooks.json'))['hooks']; assert all(h[e][0]['hooks'][0]['additionalContextLimit'] == 0 for e in ('SessionStart', 'UserPromptSubmit'))"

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

cat >"$tmp/orca" <<'SH'
#!/bin/sh
case "$*" in
  "orchestration run-current --json") echo '{"result":{"runId":"run_ours"}}' ;;
  "orchestration worker-list --run run_ours --terminal-state active --json") echo '{"result":{"workers":[{"dispatchId":"ctx_ours","state":"running"}]}}' ;;
  *) exit 1 ;;
esac
SH
chmod +x "$tmp/orca"
out=$(ORCA_CLI_COMMAND="$tmp/orca" stop s-lab "$tmp/lab.jsonl")
check "an Orca worker can be out even when Claude lists no background tasks" python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["decision"] == "block" and "ctx_ours" in d["reason"]' <<<"$out"
store="$HOME/.claude/plugins/store"
mkdir -p "$store"
printf '%s\n' '{"watches:s-lab":[{"name":"ctx_ours progress","stuckAfterMs":1800000}]}' >"$store/cc-quiet-watch_test.json"
check "a lab lead with a stuck watch may yield" test -z "$(ORCA_CLI_COMMAND="$tmp/orca" stop s-lab "$tmp/lab.jsonl")"
printf '%s\n' '{"watches:s-lab":[{"name":"another-job","stuckAfterMs":1800000}]}' >"$store/cc-quiet-watch_test.json"
check "another job with its own heartbeat cannot hide a stalled worker" grep -q ctx_ours <<<"$(ORCA_CLI_COMMAND="$tmp/orca" stop s-lab "$tmp/lab.jsonl")"
printf '%s\n' '{"watches:s-lab":[{"name":"ctx_ours progress","stuckAfterMs":1800000}]}' >"$store/cc-quiet-watch_test.json"
check "a watch in another session does not cover this dispatch" grep -q ctx_ours <<<"$(ORCA_CLI_COMMAND="$tmp/orca" stop s-marked "$tmp/plain.jsonl")"
printf '%s\n' '{"watches:s-lab":[{"name":"ctx_ours progress","stuckAfterMs":1800000,"keep":true}]}' >"$store/cc-quiet-watch_test.json"
check "a persistent tracker is not a stuck watch" grep -q ctx_ours <<<"$(ORCA_CLI_COMMAND="$tmp/orca" stop s-lab "$tmp/lab.jsonl")"
rm -f "$store/cc-quiet-watch_test.json"
mkdir -p "$CREW_HOME/watches"
printf '{"name":"ctx_ours","kind":"dispatch","target":"ctx_ours","to":"run:run_ours","owner":"orca_session_id:chief-x","stuck":1800,"started":%s}' "$(date +%s)" >"$CREW_HOME/watches/ctx_ours.json"
as_chat() { ORCA_STRUCTURED_SESSION=1 ORCA_AGENT_SESSION_ID=$1 ORCA_CLI_COMMAND="$tmp/orca" stop s-lab "$tmp/lab.jsonl"; }
check "the crew's own watch on the dispatch lets the turn end, on any agent's mailbox" test -z "$(as_chat chief-x)"
check "a crew watch another session armed does not cover this one" grep -q ctx_ours <<<"$(as_chat someone-else)"
printf '{"name":"ctx_ours","kind":"dispatch","target":"ctx_ours","to":"run:run_ours","owner":"orca_session_id:chief-x","stuck":1800,"started":1}' >"$CREW_HOME/watches/ctx_ours.json"
printf '{"pid":999999}' >"$CREW_HOME/watches/ctx_ours.loop"
check "a watch whose loop has died covers nothing" grep -q ctx_ours <<<"$(as_chat chief-x)"
rm -rf "$CREW_HOME/watches"
check "a failed Orca inspection fails open" test -z "$(ORCA_CLI_COMMAND="$tmp/missing" stop s-lab "$tmp/lab.jsonl")"
out=$(printf '{"session_id":"s-lab","transcript_path":"%s","background_tasks":[{"id":"shell1"}],"stop_hook_active":true}' "$tmp/lab.jsonl" | bash "$hooks/turn-end.sh")
check "a blocked Stop cannot create a Stop loop" test -z "$out"
out=$(printf '{"session_id":"s-lab","transcript_path":"%s","background_tasks":[{"id":"shell1"}],"session_crons":[{"id":"tick","prompt":"Inspect shell1 for progress"}]}' "$tmp/lab.jsonl" | bash "$hooks/turn-end.sh")
check "an armed wake lets the turn end with work out" test -z "$out"

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
