#!/bin/bash
# Offline tests for the role hooks, on each agent's input from hook-input/:
# claude-session-start.json was captured from Claude Code 2.1.332 on 2026-11-30 (a startup; compact differs only in source);
# codex-session-start.json follows the input schema in the Codex 0.172.0 binary, not a capture;
# antigravity-pre-invocation.json was captured from agy 1.5.20 on 2026-11-30, its paths made generic.
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
hooks=$root/hooks
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
fails=0
export HOME=$tmp/home
export PYTHONDONTWRITEBYTECODE=1
unset ORCA_CLI_COMMAND
state=$HOME/.agents/state
log=$state/hooks.log

check() { # name, condition...
  local name=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi
}
# A recorded input with its placeholders filled: @SESSION@, @CWD@, and @SOURCE@ or @INVOCATION@.
input() { # file, session, cwd, source or invocation number
  sed -e "s|@SESSION@|$2|g" -e "s|@CWD@|$3|g" -e "s|@SOURCE@|${4:-compact}|g" -e "s|@INVOCATION@|${4:-0}|g" "$here/hook-input/$1"
}
skill=$root/.agents/skills/coordination
mark() { "${3:-$skill}/scripts/role.py" set --mission "$mission" --session "$1" "$2" >/dev/null || exit 1; } # harness, session, [skill]
guide=$skill/coordinator.md
mission=$tmp/mission.md
echo 'The confirmed mission.' >"$mission"
delivered() { # text, [guide]
  [[ $1 == "<session-role>"*"$(tail -n 1 "${2:-$guide}")"*$'\nThe confirmed mission.\n</session-role>' ]]
}

work=$tmp/work
mkdir -p "$HOME" "$work" "$tmp/installed"
cd "$work" || exit 1
# As installed: each hook is a link of its own in another folder.
for hook in keep-role remind-role; do ln -s "$hooks/$hook.sh" "$tmp/installed/$hook.sh"; done

echo "--- keep-role, Claude Code"
claude() { # session, [source]
  input claude-session-start.json "$1" "$work" "${2:-compact}" | "$hooks/keep-role.sh"
}
mark claude s-typed
check "the marked session gets its guide and its mission back" delivered "$(claude s-typed)"
check "all state is in one folder" test "$(cd "$HOME" && find . -mindepth 1 | sort | xargs)" = \
  "./.agents ./.agents/state ./.agents/state/hooks.log ./.agents/state/roles ./.agents/state/roles/claude-s-typed"
check "a delivery is logged with the hook, the agent and the session" grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z keep-role claude s-typed$' "$log"
check "the log names both files, not their text" bash -c 'grep -F "$2" "$1" | grep -qF "$3" && [ "$(wc -l <"$1")" -eq 2 ]' _ "$log" "$guide" "$mission"
rm -f "$log"
check "silent in a session without the role" test -z "$(claude s-plain)"
mark codex s-other
check "another session's marker does not count" test -z "$(claude s-plain)"
check "silent on a start that is not a compaction" test -z "$(claude s-typed startup)"
check "a fork hears that no role follows it, and the command that sets one" grep -qF "no role follows it. If you were the Coordinator of a mission and carry that work on here, run \`$skill/scripts/role.py set\`" <<<"$(claude s-fork fork)"
check "and is not given one" test ! -e "$state/roles/claude-s-fork"
check "the notice is logged" grep -qE ' keep-role claude s-fork$' "$log"
rm -f "$log"
check "exits 0 without input" bash -c "bash '$hooks/keep-role.sh' </dev/null"
mkdir -p "$state/roles/claude-a"
check "a session id that could leave the markers' folder is not looked up" test -z "$(claude 'a/../claude-s-typed')"
check "nothing delivered, nothing logged" test ! -e "$log"

echo "--- keep-role, Codex"
codex() { # session, [source]
  input codex-session-start.json "$1" "$work" "${2:-compact}" | "$hooks/keep-role.sh"
}
context() {
  python3 -c 'import json, sys; o = json.load(sys.stdin)["hookSpecificOutput"]; assert o["hookEventName"] == "SessionStart"; print(o["additionalContext"])'
}
mark codex 019a-cx
check "a marked Codex session gets the same as SessionStart context, in JSON" delivered "$(codex 019a-cx | context)"
check "one delivery is logged as Codex's" test "$(grep -cE ' keep-role codex 019a-cx$' "$log")" = 1
check "an unmarked Codex session gets nothing" test -z "$(codex 019a-other)"
check "nor a Codex start that is not a compaction" test -z "$(codex 019a-cx resume)"

echo "--- remind-role, Antigravity"
agy() { # conversation, [invocation number]
  input antigravity-pre-invocation.json "$1" "$work" "${2:-0}" | "$hooks/remind-role.sh"
}
reminder() { python3 -c 'import json, sys; sys.stdout.write(json.load(sys.stdin)["injectSteps"][0]["systemMessage"]["systemMessage"])'; }
mark antigravity c2cb-ag
check "compact events never restore an Antigravity conversation" test -z "$(claude c2cb-ag)"
rm -f "$log"
line=$(agy c2cb-ag | reminder)
check "a marked Antigravity conversation gets the reminder with both paths as a system message" test "${line/"$guide"*"$mission"/}" != "$line"
check "the delivery is logged as Antigravity's" grep -qE ' remind-role antigravity c2cb-ag$' "$log"
check "the log carries the line" test "<session-role>$(sed -n 's/^  //p' "$log")</session-role>" = "$line"
check "a later model call in the same turn gets {}" test "$(agy c2cb-ag 1)" = '{}'
check "an unmarked conversation gets {}" test "$(agy c2cb-other)" = '{}'
check "a marked Codex session's id gets {}: only Antigravity's marker counts" test "$(agy 019a-cx)" = '{}'
check "no input gives {}" test "$(bash "$hooks/remind-role.sh" </dev/null)" = '{}'
check "the log holds one delivery" test "$(grep -c ' remind-role ' "$log")" = 1

echo "--- one session id on two hosts"
mark claude switch
check "one host's marker delivers" delivered "$(claude switch)"
mark antigravity switch
check "a second host's marker for the same id silences Claude" test -z "$(claude switch)"
check "and Antigravity" test "$(agy switch)" = '{}'

echo "--- the installed links, and the copy whose guide counts"
draft=$tmp/worktree
cp -R "$skill" "$draft"
echo 'The draft.' >"$draft/coordinator.md"
for copy in "$hooks" "$tmp/installed"; do
  hooks=$copy
  name=$(basename "$copy")/
  mark claude s-installed
  mark codex 019a-installed
  mark antigravity c2cb-installed
  check "$name restores on Claude Code" delivered "$(claude s-installed)"
  check "$name restores on Codex" delivered "$(codex 019a-installed | context)"
  check "$name reminds on Antigravity" grep -qF "$guide" <<<"$(agy c2cb-installed | reminder)"
  check "$name names the real role.py to a fork" grep -qF "\`$skill/scripts/role.py set\`" <<<"$(claude s-fork fork)"
  mark claude s-draft "$draft"
  mark antigravity c2cb-draft "$draft"
  check "$name gives the guide that set the role" delivered "$(claude s-draft)" "$draft/coordinator.md"
  check "$name reminds of it too" grep -qF "$draft/coordinator.md" <<<"$(agy c2cb-draft | reminder)"
  mv "$draft" "$tmp/gone"
  check "$name falls back to its own copy once that guide is gone" delivered "$(claude s-draft)"
  check "$name reminds of its own copy then" grep -qF "$guide" <<<"$(agy c2cb-draft | reminder)"
  mv "$tmp/gone" "$draft"
done

echo "--- declarations"
check "each agent declares its delivery events, matchers and executable hooks" python3 - "$root/hooks" <<'PYTEST'
import json, os, sys
from pathlib import Path
hooks = Path(sys.argv[1])
for agent, events in [
    ("claude", {"SessionStart"}),
    ("codex", {"SessionStart"}),
    ("antigravity", {"PreInvocation"}),
]:
    config = json.loads((hooks / f"{agent}.json").read_text())
    events_map = config["session-role-reminder" if agent == "antigravity" else "hooks"]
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
