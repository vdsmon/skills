# Sourced by the role hooks, which set here to this folder: reading their JSON input, what a session with a role gets
# back, and the delivery log.

role=$(cd "$here/../.agents/skills/coordination/scripts" && pwd)/role.py

# Workspace paths in particular can contain quotes and JSON escapes.
field() {
  printf '%s' "$input" | python3 -c '
import json, sys
try:
    value = json.load(sys.stdin).get(sys.argv[1])
except (ValueError, AttributeError):
    sys.exit(1)
if type(value) is (int if sys.argv[1] == "invocationNum" else str):
    print(value)
' "$1"
}

# Sets agent, line and text to what the session gets back. Fails when it has no role.
restore() { # session id
  local found
  found=$(python3 -IB "$role" restore "$1") || return 1
  { read -r agent; IFS= read -r line; text=$(cat); } <<<"$found"
}

# Appends what a hook delivered to the model to ~/.agents/state/hooks.log: a line with the time, the hook, the agent
# and the session, then one line on the delivery, indented. Never fails the hook.
log_delivery() { # hook, agent, session id, line
  local state=~/.agents/state
  mkdir -p "$state" 2>/dev/null &&
    printf '%s %s %s %s\n  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$@" 2>/dev/null >>"$state/hooks.log"
  return 0
}
