# Sourced by the role hooks: reading their JSON input, what a session with a role gets back, and the delivery log.
# <crew home> is $CREW_HOME or ~/.agents/.crew, as in bin/roles.py.

crew_home=${CREW_HOME:-$HOME/.agents/.crew}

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
  # Hook hosts can start the process elsewhere and pass the workspace in the event.
  found=$(python3 -IB "$here/../bin/roles.py" restore "$1" "$(field cwd)") || return 1
  { read -r agent; IFS= read -r line; text=$(cat); } <<<"$found"
}

# Appends what a hook delivered to the model to <crew home>/hooks.log: a line with the time, the hook, the agent
# and the session, then one line on the delivery, indented. Never fails the hook.
log_delivery() { # hook, agent, session id, line
  mkdir -p "$crew_home" 2>/dev/null &&
    printf '%s %s %s %s\n  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$@" >>"$crew_home/hooks.log" 2>/dev/null
  return 0
}
