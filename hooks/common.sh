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

# Prints "<agent> <role>" for the role marker that names this session (crew plans chief writes <crew home>/chiefs/<agent>-<id>
# and crew plans lab <crew home>/labs/<agent>-<id> as a session takes the role) and returns 0, or returns 1. Session ids are
# unique across agents, so the marker alone says which agent the hook runs under.
marked_role() { # session id
  local agent dir role
  case $1 in '' | *[!A-Za-z0-9-]*) return 1 ;; esac
  for dir in chiefs:chief-engineer labs:lab-lead; do
    role=${dir#*:}
    for agent in claude codex antigravity; do
      [ -e "$crew_home/${dir%%:*}/$agent-$1" ] && { printf '%s %s\n' "$agent" "$role"; return 0; }
    done
  done
  return 1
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
