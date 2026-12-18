# Sourced by the crew's hooks: reading their JSON input, telling a role's session apart, and the delivery log.
# <crew home> is $CREW_HOME or ~/.agents/.crew, as in crew plans.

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

marked_role() {
  python3 -IB "$here/../bin/roles.py" "$1"
}

# Appends what a hook delivered to the model to <crew home>/hooks.log: a line with the time, the hook, the agent
# and the session, then the text, indented. Never fails the hook.
log_delivery() { # hook, agent, session id, text
  mkdir -p "$crew_home" 2>/dev/null &&
    { printf '%s %s %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3"; printf '%s\n' "$4" | sed 's/^/  /'; } \
      >>"$crew_home/hooks.log" 2>/dev/null
  return 0
}

# Hook hosts can start the process elsewhere and pass the workspace in the event.
use_workspace() {
  local cwd
  cwd=$(field cwd)
  if [ -d "$cwd" ]; then cd "$cwd" || return 1; fi
  crew="$here/../bin/crew"
  root=$("$crew" root)
}

with_marker() {
  printf '%s' "$1"
  if [ -r "$crew_home/hook-marker" ]; then
    printf '\n'
    cat "$crew_home/hook-marker"
  fi
}
