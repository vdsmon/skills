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
# The hooks read the markers and write the log under the crew's home: keep them off the machine's real one.
export HOME=$tmp/home CREW_HOME=$tmp/crew
unset CREW_KEEP_ARCHITECT CREW_KEEP_CHIEF ORCA_CLI_COMMAND
log=$CREW_HOME/hooks.log

check() { # name, condition...
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi
}
# A recorded input with its placeholders filled: @SESSION@, @TRANSCRIPT@, @CWD@, and @SOURCE@ or @INVOCATION@.
input() { # file, session, transcript, cwd, source or invocation number
  sed -e "s|@SESSION@|$2|g" -e "s|@TRANSCRIPT@|$3|g" -e "s|@CWD@|$4|g" -e "s|@SOURCE@|${5:-compact}|g" -e "s|@INVOCATION@|${5:-0}|g" "$here/hook-input/$1"
}
mark() { "$here/../bin/crew" role set --session "$1" "$2" >/dev/null || exit 1; } # harness, session
skill=$(cd "$here/.." && pwd)/.agents/skills/architect/SKILL.md
role_body=$(python3 -c 'import sys; print(open(sys.argv[1]).read().split("---", 2)[2].strip())' "$skill")
has_role() { [[ -n $role_body && $1 == "<crew-architect>"*"$role_body"$'\n'"</crew-architect>" ]]; }

typed='{"type":"user","message":{"role":"user","content":"<command-message>architect</command-message>\n<command-name>/architect</command-name>"}}'
printf '%s\n' "$typed" >"$tmp/typed.jsonl"
printf '{"type":"user","message":{"role":"user","content":"hi"}}\n' >"$tmp/plain.jsonl"
mkdir -p "$tmp/home" "$tmp/work"
work=$(cd "$tmp/work" && pwd -P)

echo "--- keep-architect, Claude Code"
claude() { # session, transcript, [source]
  input claude-session-start.json "$1" "$2" "$work" "${3:-compact}" | bash "$hooks/keep-architect.sh"
}
mark claude s-typed
check "the marker names the role" test "$(head -n 1 "$CREW_HOME/roles/claude-s-typed")" = architect
rm -f "$log"
out=$(claude s-typed "$tmp/plain.jsonl")
check "re-states the whole role after a compaction" has_role "$out"
check "the resume section the header names is in the text" grep -qx '## After a compaction' <<<"$out"
check "leaves out the frontmatter" bash -c "! grep -q '^name: architect' <<<\"\$1\"" _ "$out"
check "stays under the 10,000 characters above which Claude shows only a preview" test "${#out}" -lt 10000
check "the header names the role's file to read it whole" grep -qF "read it whole from $skill" <<<"$out"
check "a delivery is logged with the hook, the agent and the session" grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z keep-architect claude s-typed$' "$log"
check "the log names the role's file, not its text" bash -c 'grep -qF "the role from $2" "$1" && ! grep -q "After a compaction" "$1"' _ "$log" "$skill"
rm -f "$log"
check "the role typed in a transcript with no marker gets nothing: only markers count" test -z "$(claude s-unmarked "$tmp/typed.jsonl")"
check "silent in a session without the role" test -z "$(claude s-plain "$tmp/plain.jsonl")"
mark codex s-other
check "another session's marker does not count" test -z "$(claude s-plain "$tmp/plain.jsonl")"
mkdir -p "$CREW_HOME/chiefs" "$CREW_HOME/labs"
: >"$CREW_HOME/chiefs/claude-s-chief"
: >"$CREW_HOME/labs/claude-s-lab"
check "markers of the retired roles do not count" test -z "$(claude s-chief "$tmp/plain.jsonl")$(claude s-lab "$tmp/plain.jsonl")"
check "silent on a start that is not a compaction" test -z "$(claude s-typed "$tmp/plain.jsonl" startup)"
check "silent with the off switch" test -z "$(CREW_KEEP_ARCHITECT=0 claude s-typed "$tmp/plain.jsonl")"
check "silent with the off switch's former name" test -z "$(CREW_KEEP_CHIEF=0 claude s-typed "$tmp/plain.jsonl")"
check "exits 0 without input" bash -c "bash '$hooks/keep-architect.sh' </dev/null"
mkdir -p "$CREW_HOME/roles/claude-a"
check "a session id that could leave the markers' folder is not looked up" test -z "$(claude 'a/../claude-s-typed' "$tmp/plain.jsonl")"
check "nothing delivered, nothing logged" test ! -e "$log"

echo "--- keep-architect, Codex"
codex() { # session, [source]
  input codex-session-start.json "$1" "$tmp/rollout.jsonl" "$work" "${2:-compact}" | bash "$hooks/keep-architect.sh"
}
context() { # [event]
  python3 -c 'import json, sys; o = json.load(sys.stdin)["hookSpecificOutput"]; assert o["hookEventName"] == sys.argv[1]; print(o["additionalContext"])' "${1:-SessionStart}"
}
postcompact() { input codex-post-compact.json "$1" "$tmp/rollout.jsonl" "$work" | bash "$hooks/keep-architect.sh"; }
prompt() { input codex-user-prompt-submit.json "$1" "$tmp/rollout.jsonl" "$work" | bash "$hooks/keep-architect.sh"; }
compacted=$CREW_HOME/compacted/codex-019a-cx
: >"$tmp/rollout.jsonl"
mark codex 019a-cx
rm -f "$log"
out=$(codex 019a-cx | context)
check "a marked Codex architect gets the whole role as SessionStart context, in JSON" has_role "$out"
check "the delivery is logged as Codex's" grep -qE ' keep-architect codex 019a-cx$' "$log"
check "an unmarked Codex session gets nothing" test -z "$(codex 019a-other)"
check "nor a Codex start that is not a compaction" test -z "$(codex 019a-cx resume)"

# What Codex 0.172.0 fires on /compact: PostCompact, then the user's next prompt.
rm -f "$log"
check "a prompt before any compaction gets nothing" test -z "$(prompt 019a-cx)"
check "PostCompact prints nothing" test -z "$(postcompact 019a-cx)"
check "and marks the architect's session compacted" test -e "$compacted"
out=$(prompt 019a-cx | context UserPromptSubmit)
check "the next prompt gets the whole role as UserPromptSubmit context" has_role "$out"
check "the delivery is logged with its event" grep -qF '  on UserPromptSubmit: the role from' "$log"
check "the mark is cleared" test ! -e "$compacted"
check "so the prompt after gets nothing" test -z "$(prompt 019a-cx)"
postcompact 019a-other >/dev/null
check "PostCompact marks no session outside the role" test ! -e "$CREW_HOME/compacted/codex-019a-other"
postcompact 019a-cx >/dev/null
CREW_KEEP_ARCHITECT=0 prompt 019a-cx >/dev/null
check "the off switch delivers nothing on a prompt" test -e "$compacted"
codex 019a-cx >/dev/null
check "a SessionStart on compact clears the mark" test ! -e "$compacted"
check "so no second copy follows on the prompt" test -z "$(prompt 019a-cx)"

echo "--- no second copy for Claude Code, which runs the same events"
cpost() { printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"PostCompact","trigger":"manual"}' "$1" "$2" "$work" | bash "$hooks/keep-architect.sh"; }
cprompt() { printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"hi"}' "$1" "$2" "$work" | bash "$hooks/keep-architect.sh"; }
check "PostCompact in a marked Claude architect prints nothing" test -z "$(cpost s-typed "$tmp/plain.jsonl")"
check "and marks nothing" test ! -e "$CREW_HOME/compacted/codex-s-typed"
check "the next prompt in it gets nothing" test -z "$(cprompt s-typed "$tmp/plain.jsonl")"

echo "--- remind-architect, Antigravity"
agy() { # conversation, [invocation number], [transcript]
  local event
  event=$(input antigravity-pre-invocation.json "$1" "" "$work" "${2:-0}" |
    python3 -c 'import json, sys; event = json.load(sys.stdin); event["transcriptPath"] = sys.argv[1]; print(json.dumps(event))' "${3:-$tmp/absent.jsonl}")
  bash "$hooks/remind-architect.sh" <<<"$event"
}
reminder() { python3 -c 'import json, sys; sys.stdout.write(json.load(sys.stdin)["injectSteps"][0]["systemMessage"]["systemMessage"])'; }
line="You are the architect on Victor's crew; if the role text is no longer in front of you, re-read it: $skill"
mark antigravity c2cb-ag
check "compact events never restore an Antigravity conversation" test -z "$(claude c2cb-ag "$tmp/plain.jsonl")"
rm -f "$log"
check "a marked Antigravity architect gets the one-line reminder as a system message" test "$(agy c2cb-ag | reminder)" = "<crew-architect>$line</crew-architect>"
check "the reminder names a role file that exists" test -r "$skill"
check "the delivery is logged as Antigravity's" grep -qE ' remind-architect antigravity c2cb-ag$' "$log"
check "the log carries the line" grep -qxF "  $line" "$log"
check "a later model call in the same turn gets {}" test "$(agy c2cb-ag 1)" = '{}'
check "an unmarked conversation gets {}" test "$(agy c2cb-other)" = '{}'
check "a Codex architect's conversation id gets {}: only Antigravity's marker counts" test "$(agy 019a-cx)" = '{}'
check "the off switch gives {}" test "$(CREW_KEEP_ARCHITECT=0 agy c2cb-ag)" = '{}'
check "so does the off switch's former name" test "$(CREW_KEEP_CHIEF=0 agy c2cb-ag)" = '{}'
check "no input gives {}" test "$(bash "$hooks/remind-architect.sh" </dev/null)" = '{}'
check "the log holds one delivery" test "$(grep -c ' remind-architect ' "$log")" = 1

echo "--- context check, Antigravity"
# Steps with the token fields Antigravity writes to its transcript.
step() { printf '{"step_index":%d,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","input_tokens":%d,"cache_read_tokens":%d,"output_tokens":500}\n' "$@"; }
{ step 1 30000 0; step 2 5000 385000; } >"$tmp/below.jsonl"
{ step 1 30000 0; step 2 5000 415000; } >"$tmp/above.jsonl"
check "below 400k tokens the reminder is the role line alone" test "$(agy c2cb-ag 0 "$tmp/below.jsonl" | reminder)" = "<crew-architect>$line</crew-architect>"
rm -f "$log"
out=$(agy c2cb-ag 0 "$tmp/above.jsonl" | reminder)
check "above 400k input and cached tokens the role line still comes first" test "$(head -n 1 <<<"$out")" = "<crew-architect>$line"
check "and one suggestion line follows it inside the tag" bash -c '[[ $(wc -l <<<"$1") -eq 2 && $(tail -n 1 <<<"$1") == "Context check: ~"*"k tokens"*"</crew-architect>" ]]' _ "$out"
check "the log carries the suggestion" grep -q '^  Context check: ' "$log"
check "a later model call in the same turn stays {} above the threshold" test "$(agy c2cb-ag 1 "$tmp/above.jsonl")" = '{}'

echo "--- one session id on two hosts"
mark claude switch
check "one host's marker delivers" has_role "$(claude switch "$tmp/plain.jsonl")"
mark antigravity switch
check "a second host's marker for the same id silences Claude" test -z "$(claude switch "$tmp/plain.jsonl")"
check "and Antigravity" test "$(agy switch)" = '{}'

echo "--- marker"
printf 'Rung 2 marker\n' > "$CREW_HOME/hook-marker"
check "Claude reminder ends with the marker" test "$(claude s-typed "$tmp/plain.jsonl" | tail -1)" = "Rung 2 marker"
check "Codex context ends with the marker" test "$(codex 019a-cx | context | tail -1)" = "Rung 2 marker"
check "Antigravity reminder ends with the marker" test "$(agy c2cb-ag | reminder | tail -1)" = "Rung 2 marker"

echo "--- declarations"
check "each agent declares its delivery events, matchers and executable hooks" python3 - "$hooks" <<'PYTEST'
import json, os, sys
from pathlib import Path
hooks = Path(sys.argv[1])
for agent, events in [
    ("claude", {"SessionStart"}),
    ("codex", {"SessionStart", "PostCompact", "UserPromptSubmit"}),
    ("antigravity", {"PreInvocation"}),
]:
    config = json.loads((hooks / f"{agent}.json").read_text())
    events_map = config["crew-architect-reminder" if agent == "antigravity" else "hooks"]
    assert events_map.keys() == events
    for event, (group,) in events_map.items():
        assert group.get("matcher") == ("compact" if event == "SessionStart" else None)
        command, = group.get("hooks", [group])
        script = "remind-architect" if agent == "antigravity" else "keep-architect"
        assert command["command"] == f"hooks/{script}.sh"
        assert os.access(hooks.parent / command["command"], os.X_OK)
        if event in {"SessionStart", "UserPromptSubmit"}:
            assert command["additionalContextLimit"] == 0
PYTEST

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
