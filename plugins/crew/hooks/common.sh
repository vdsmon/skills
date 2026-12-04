# Sourced by the crew's hooks: reading their JSON input, telling a role's session apart, and the delivery log.
# <crew home> is $CREW_HOME or ~/.agents/.crew, as in plans.py.

crew_home=${CREW_HOME:-$HOME/.agents/.crew}

# A string field of the hook's one JSON object in $input; empty when absent.
field() { printf '%s' "$input" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1; }

# A whole-number field of $input; empty when absent.
number() { printf '%s' "$input" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" | head -n 1; }

# Prints "<agent> <role>" for the role marker that names this session (plans.py chief writes <crew home>/chiefs/<agent>-<id>
# and plans.py lab <crew home>/labs/<agent>-<id> as a session takes the role) and returns 0, or returns 1. Session ids are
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
