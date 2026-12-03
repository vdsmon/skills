#!/bin/bash
# Prints the Orca terminal handle of the session that calls it, for `--from` on Orca commands.
#
#   orca-handle.sh --agent <claude|codex|antigravity> [--pid <pid>]
#
# In order:
# 1. $ORCA_TERMINAL_HANDLE, when the shell has it.
# 2. The nearest process above <pid> (by default this script) whose environment holds it. Claude
#    Code strips the variable from its tools' shells, while the agent process Orca started keeps
#    it; `orca terminal list` names no process to match instead.
# 3. For Claude only: a session hosted by Claude's background daemon runs its tools under the
#    daemon, not under the terminal, which holds only a `claude attach <session>` client. The one
#    attach client of this session ($CLAUDE_CODE_SESSION_ID) has the variable. Only for Claude,
#    since another agent started from a Claude shell inherits that session id.
# Exit 1 with nothing on stdout when none of these finds exactly one handle: another pane's handle
# is never a guess worth making. Exit 2 on bad usage.
set -u

usage() { echo "usage: orca-handle.sh --agent <claude|codex|antigravity> [--pid <pid>]" >&2; exit 2; }

agent="" pid=$$
while [ $# -gt 0 ]; do
  case $1 in
    --agent) [ $# -ge 2 ] || usage; agent=$2; shift 2 ;;
    --pid) [ $# -ge 2 ] || usage; pid=$2; shift 2 ;;
    *) usage ;;
  esac
done
case $agent in claude | codex | antigravity) ;; *) usage ;; esac
case $pid in '' | *[!0-9]*) usage ;; esac

if [ -n "${ORCA_TERMINAL_HANDLE:-}" ]; then
  printf '%s\n' "$ORCA_TERMINAL_HANDLE"
  exit 0
fi

# The handle in a process's environment, never its command line: ps prints the environment after
# the command, so the command is cut off first, or an argument could pass for the variable.
handle_of() { # <pid>
  local full cmd
  full=$(ps eww -o command= -p "$1" 2>/dev/null) || return
  cmd=$(ps ww -o command= -p "$1" 2>/dev/null) || return
  printf '%s\n' "${full#"$cmd"}" | tr ' ' '\n' \
    | sed -n 's/^ORCA_TERMINAL_HANDLE=\(term_[A-Za-z0-9_-]*\)$/\1/p' | head -n 1
}

p=$pid
while [ "$p" -gt 1 ]; do
  h=$(handle_of "$p")
  if [ -n "$h" ]; then
    printf '%s\n' "$h"
    exit 0
  fi
  p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
  case $p in '' | *[!0-9]*) break ;; esac
done

sid=${CLAUDE_CODE_SESSION_ID:-}
if [ "$agent" = claude ] && [ -n "$sid" ]; then
  found=""
  # An attach client names the session by its id or a prefix of at least 8 characters.
  while read -r cpid cname csub carg _; do
    [ "$cname" = claude ] || [ "${cname##*/}" = claude ] || continue
    [ "$csub" = attach ] && [ "${#carg}" -ge 8 ] || continue
    case $sid in "$carg"*) ;; *) continue ;; esac
    h=$(handle_of "$cpid")
    [ -n "$h" ] || continue
    case " $found " in *" $h "*) ;; *) found="${found:+$found }$h" ;; esac
  done < <(ps -axww -o pid= -o command= 2>/dev/null)
  case $found in
    "") ;;
    *" "*) echo "orca-handle.sh: this session is attached in more than one Orca terminal ($found); pass the one you are in" >&2; exit 1 ;;
    *) printf '%s\n' "$found"; exit 0 ;;
  esac
fi

echo "orca-handle.sh: could not identify this session's terminal. A claude agents client does not name its attached session. Use the recipient handle from Orca's wake instruction for this session, if available." >&2
exit 1
