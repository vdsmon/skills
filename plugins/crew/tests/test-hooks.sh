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
unset CREW_KEEP_CHIEF ORCA_CLI_COMMAND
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
labmark() { mkdir -p "$CREW_HOME/labs" && : >"$CREW_HOME/labs/$1"; }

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
mark claude-s-typed
out=$(claude s-typed "$tmp/plain.jsonl")
check "re-states the role after a compaction" bash -c "grep -q '^<crew-chief>' <<<\"\$1\" && test \"\$(tail -n 1 <<<\"\$1\")\" = '</crew-chief>'" _ "$out"
check "carries the skill body" grep -q '## After a compaction' <<<"$out"
check "leaves out the frontmatter" bash -c "! grep -q 'disable-model-invocation' <<<\"\$1\"" _ "$out"
check "the role typed in a transcript with no marker gets nothing: only markers count" test -z "$(claude s-unmarked "$tmp/chief.jsonl")"
mark claude-s-marked
check "a session plans.py chief marked keeps its role, whatever its transcript" grep -q '^<crew-chief>' <<<"$(claude s-marked "$tmp/plain.jsonl")"
check "silent in a session without the role" test -z "$(claude s-plain "$tmp/plain.jsonl")"
mark codex-s-plain2
check "another agent's marker for another session does not count" test -z "$(claude s-plain "$tmp/plain.jsonl")"
check "silent on a start that is not a compaction" test -z "$(claude s-typed "$tmp/plain.jsonl" startup)"
check "silent with the off switch" test -z "$(CREW_KEEP_CHIEF=0 claude s-typed "$tmp/plain.jsonl")"
printf '%s\n' "${typed//crew:chief-engineer/crew:lab-lead}" >"$tmp/lab.jsonl"
labmark claude-s-lab
out=$(claude s-lab "$tmp/plain.jsonl")
check "a lab lead gets its own role back after a compaction" bash -c "grep -q '^<crew-lab>' <<<\"\$1\" && test \"\$(tail -n 1 <<<\"\$1\")\" = '</crew-lab>'" _ "$out"
check "with the lab lead's text, not the chief's" bash -c "grep -q '^# Lab lead' <<<\"\$1\" && ! grep -q '^# Chief engineer' <<<\"\$1\"" _ "$out"
check "a lab lead is silent on a start that is not a compaction" test -z "$(claude s-lab "$tmp/plain.jsonl" startup)"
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
labmark codex-019a-lab
postcompact 019a-lab >/dev/null
out=$(prompt 019a-lab | context UserPromptSubmit)
check "a marked Codex lab lead gets its role back too, after /compact" bash -c "grep -q '^<crew-lab>' <<<\"\$1\" && grep -q '^# Lab lead' <<<\"\$1\"" _ "$out"

echo "--- no second copy for Claude Code, which runs the same events"
cpost() { printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"PostCompact","trigger":"manual"}' "$1" "$2" "$work" | bash "$hooks/keep-chief.sh"; }
cprompt() { printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"hi"}' "$1" "$2" "$work" | bash "$hooks/keep-chief.sh"; }
check "PostCompact in a marked Claude chief prints nothing" test -z "$(cpost s-marked "$tmp/plain.jsonl")"
check "and marks nothing" test ! -e "$CREW_HOME/compacted/codex-s-marked"
check "the next prompt in it gets nothing" test -z "$(cprompt s-marked "$tmp/plain.jsonl")"

echo "--- remind-chief, Antigravity"
agy() { # conversation, [invocation number]
  input antigravity-pre-invocation.json "$1" "" "$work" "${2:-0}" | bash "$hooks/remind-chief.sh"
}
reminder() { python3 -c 'import json, sys; print(json.load(sys.stdin)["injectSteps"][0]["systemMessage"]["systemMessage"])'; }
mark antigravity-c2cb-ag
rm -f "$log"
out=$(agy c2cb-ag | reminder)
check "a marked Antigravity chief gets the one-line reminder as a system message" grep -qx "<crew-chief>You are the chief engineer on Victor's crew; if the role text is no longer in front of you, re-read it: .*/skills/chief-engineer/SKILL.md</crew-chief>" <<<"$out"
check "the reminder names a role file that exists" test -r "$(sed 's/.*re-read it: \(.*\)<\/crew-chief>/\1/' <<<"$out")"
check "the delivery is logged as Antigravity's" grep -qE ' remind-chief antigravity c2cb-ag$' "$log"
check "the log carries the line" grep -qF "  You are the chief engineer on Victor's crew; if the role text" "$log"
check "a later model call in the same turn gets {}" test "$(agy c2cb-ag 1)" = '{}'
check "an unmarked conversation gets {}" test "$(agy c2cb-other)" = '{}'
check "a Codex chief's conversation id gets {}: only Antigravity's marker counts" test "$(agy 019a-cx)" = '{}'
check "the off switch gives {}" test "$(CREW_KEEP_CHIEF=0 agy c2cb-ag)" = '{}'
check "no input gives {}" test "$(bash "$hooks/remind-chief.sh" </dev/null)" = '{}'
check "the log holds one delivery" test "$(grep -c ' remind-chief ' "$log")" = 1
labmark antigravity-c2cb-lab
check "a marked Antigravity lab lead is reminded of its own role" grep -q "You are the lab lead on Victor's crew;.*/skills/lab-lead/SKILL.md" <<<"$(agy c2cb-lab | reminder)"

echo "--- declarations"
# Every command each agent's hooks file declares runs a script of the plugin that exists and is executable.
plugin=$(cd "$here/.." && pwd)
declared() { python3 - "$plugin" <<'PY'
import json, re, sys
root = sys.argv[1]
hooks_of = {
    ".claude-plugin/plugin.json": lambda d: d.get("hooks", {}),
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

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
