#!/bin/bash
# Offline tests for the crew's hooks, on each agent's input from hook-input/:
# claude-session-start.json was captured from Claude Code 2.1.332 on 2026-11-30 (a startup; compact differs only in source);
# codex-session-start.json follows the input schema in the Codex 0.172.0 binary, not a capture;
# antigravity-pre-invocation.json was captured from agy 1.5.20 on 2026-11-30, its paths made generic.
set -u
here=$(cd "$(dirname "$0")" && pwd)
hooks=$here/../hooks
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
export HOME=$tmp/home
unset CREW_HOME CREW_PLANS CREW_KEEP_ROLE ORCA_CLI_COMMAND
log=$HOME/.crew/hooks.log

check() { # name, condition...
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi
}
# A recorded input with its placeholders filled: @SESSION@, @CWD@, and @SOURCE@ or @INVOCATION@.
input() { # file, session, cwd, source or invocation number
  sed -e "s|@SESSION@|$2|g" -e "s|@CWD@|$3|g" -e "s|@SOURCE@|${4:-compact}|g" -e "s|@INVOCATION@|${4:-0}|g" "$here/hook-input/$1"
}
mark() { "$here/../bin/crew" role set architect --mission "$mission" --session "$1" "$2" >/dev/null || exit 1; } # harness, session
skill=$(cd "$here/.." && pwd)/.agents/skills/crew/architect.md
mission=$tmp/mission.md
echo 'The confirmed mission.' >"$mission"
delivered() { [[ $1 == "<crew-role>"*"$(tail -n 1 "$skill")"*$'\nThe confirmed mission.\n</crew-role>' ]]; }

mkdir -p "$tmp/home" "$tmp/work"
cd "$tmp/work" || exit 1
work=$(pwd -P)

echo "--- keep-role, Claude Code"
claude() { # session, [source]
  input claude-session-start.json "$1" "$work" "${2:-compact}" | bash "$hooks/keep-role.sh"
}
mark claude s-typed
check "default marker" test -f "$HOME/.crew/roles/claude-s-typed"
check "recover from default home" delivered "$(claude s-typed)"
check "no state in skill home" test ! -e "$HOME/.agents"
check "a delivery is logged with the hook, the agent and the session" grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z keep-role claude s-typed$' "$log"
check "the log names both files, not their text" bash -c 'grep -F "$2" "$1" | grep -qF "$3" && [ "$(wc -l <"$1")" -eq 2 ]' _ "$log" "$skill" "$mission"
check "empty CREW_HOME uses default" delivered "$(CREW_HOME= claude s-typed)"
rm -f "$log"
check "silent in a session without the role" test -z "$(claude s-plain)"
mark codex s-other
check "another session's marker does not count" test -z "$(claude s-plain)"
check "silent on a start that is not a compaction" test -z "$(claude s-typed startup)"
check "silent with the off switch" test -z "$(CREW_KEEP_ROLE=0 claude s-typed)"
check "a fork hears that no role follows it" grep -q 'fork with a new ID.*crew role set' <<<"$(claude s-fork fork)"
check "and is not given one" test ! -e "$HOME/.crew/roles/claude-s-fork"
check "the notice is logged" grep -qE ' keep-role claude s-fork$' "$log"
rm -f "$log"
check "exits 0 without input" bash -c "bash '$hooks/keep-role.sh' </dev/null"
mkdir -p "$HOME/.crew/roles/claude-a"
check "a session id that could leave the markers' folder is not looked up" test -z "$(claude 'a/../claude-s-typed')"
check "nothing delivered, nothing logged" test ! -e "$log"

echo "--- keep-role, Codex"
export CREW_HOME='~/crew state' CREW_PLANS=$tmp/plans
log="$HOME/crew state/hooks.log"
codex() { # session, [source]
  input codex-session-start.json "$1" "$work" "${2:-compact}" | bash "$hooks/keep-role.sh"
}
context() {
  python3 -c 'import json, sys; o = json.load(sys.stdin)["hookSpecificOutput"]; assert o["hookEventName"] == "SessionStart"; print(o["additionalContext"])'
}
mark codex 019a-cx
check "only CREW_HOME moves roles" test -f "$HOME/crew state/roles/codex-019a-cx"
out=$(codex 019a-cx | context)
check "a marked Codex architect gets the same as SessionStart context, in JSON" delivered "$out"
check "one delivery is logged as Codex's" test "$(grep -cE ' keep-role codex 019a-cx$' "$log")" = 1
check "an unmarked Codex session gets nothing" test -z "$(codex 019a-other)"
check "nor a Codex start that is not a compaction" test -z "$(codex 019a-cx resume)"

echo "--- remind-role, Antigravity"
agy() { # conversation, [invocation number]
  input antigravity-pre-invocation.json "$1" "$work" "${2:-0}" | bash "$hooks/remind-role.sh"
}
reminder() { python3 -c 'import json, sys; sys.stdout.write(json.load(sys.stdin)["injectSteps"][0]["systemMessage"]["systemMessage"])'; }
mark antigravity c2cb-ag
check "compact events never restore an Antigravity conversation" test -z "$(claude c2cb-ag)"
rm -f "$log"
line=$(agy c2cb-ag | reminder)
check "a marked Antigravity architect gets the reminder with both paths as a system message" test "${line/"$skill"*"$mission"/}" != "$line"
check "the delivery is logged as Antigravity's" grep -qE ' remind-role antigravity c2cb-ag$' "$log"
check "the log carries the line" test "<crew-role>$(sed -n 's/^  //p' "$log")</crew-role>" = "$line"
check "a later model call in the same turn gets {}" test "$(agy c2cb-ag 1)" = '{}'
check "an unmarked conversation gets {}" test "$(agy c2cb-other)" = '{}'
check "a Codex architect's conversation id gets {}: only Antigravity's marker counts" test "$(agy 019a-cx)" = '{}'
check "the off switch gives {}" test "$(CREW_KEEP_ROLE=0 agy c2cb-ag)" = '{}'
check "no input gives {}" test "$(bash "$hooks/remind-role.sh" </dev/null)" = '{}'
check "the log holds one delivery" test "$(grep -c ' remind-role ' "$log")" = 1

echo "--- one session id on two hosts"
mark claude switch
check "one host's marker delivers" delivered "$(claude switch)"
mark antigravity switch
check "a second host's marker for the same id silences Claude" test -z "$(claude switch)"
check "and Antigravity" test "$(agy switch)" = '{}'

echo "--- declarations"
check "each agent declares its delivery events, matchers and executable hooks" python3 - "$hooks" <<'PYTEST'
import json, os, sys
from pathlib import Path
hooks = Path(sys.argv[1])
for agent, events in [
    ("claude", {"SessionStart"}),
    ("codex", {"SessionStart"}),
    ("antigravity", {"PreInvocation"}),
]:
    config = json.loads((hooks / f"{agent}.json").read_text())
    events_map = config["crew-role-reminder" if agent == "antigravity" else "hooks"]
    assert events_map.keys() == events
    for event, (group,) in events_map.items():
        assert group.get("matcher") == ({"claude": "compact|fork", "codex": "compact"}[agent] if event == "SessionStart" else None)
        command, = group.get("hooks", [group])
        script = "remind-role" if agent == "antigravity" else "keep-role"
        assert command["command"] == f"hooks/{script}.sh"
        assert os.access(hooks.parent / command["command"], os.X_OK)
        if event == "SessionStart":
            assert command["additionalContextLimit"] == 0
PYTEST

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
