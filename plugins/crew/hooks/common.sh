# Sourced by the crew's hooks: reading their JSON input, telling a chief's session apart, and the delivery log.
# <crew home> is $CREW_HOME or ~/.agents/.crew, as in plans.py.

crew_home=${CREW_HOME:-$HOME/.agents/.crew}

# A string field of the hook's one JSON object in $input; empty when absent.
field() { printf '%s' "$input" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n 1; }

# A whole-number field of $input; empty when absent.
number() { printf '%s' "$input" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" | head -n 1; }

# Prints the agent whose marker names this session (plans.py chief writes <crew home>/chiefs/<agent>-<id>
# as a session takes the role) and returns 0, or returns 1. Session ids are unique across agents,
# so the marker alone says which agent the hook runs under.
marked_chief() { # session id
  local agent
  case $1 in '' | *[!A-Za-z0-9-]*) return 1 ;; esac
  for agent in claude codex antigravity; do
    [ -e "$crew_home/chiefs/$agent-$1" ] && { printf '%s\n' "$agent"; return 0; }
  done
  return 1
}

# Exits 0 when the Claude Code transcript shows /crew:lab-lead typed by the user, as chief-active.sh does for the chief.
lab_typed() { # transcript
  [ -n "$1" ] && [ -r "$1" ] &&
    grep -q -m 1 -F '"role":"user","content":"<command-message>crew:lab-lead</command-message>' "$1"
}

# Appends what a hook delivered to the model to <crew home>/hooks.log: a line with the time, the hook, the agent
# and the session, then the text, indented. Never fails the hook.
log_delivery() { # hook, agent, session id, text
  mkdir -p "$crew_home" 2>/dev/null &&
    { printf '%s %s %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3"; printf '%s\n' "$4" | sed 's/^/  /'; } \
      >>"$crew_home/hooks.log" 2>/dev/null
  return 0
}
