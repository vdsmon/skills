#!/usr/bin/env bash
# Brings every agent on this machine to the published version of the plugins a merge changed:
#
#   scripts/update-local.sh <plugin>...
#
# Claude Code gets every plugin. Codex and Antigravity get the portable ones (no cc- prefix): Codex from its
# own marketplace, Antigravity from Claude Code's marketplace clone, which `agy plugin install` converts and
# replaces in place, so Claude Code goes first. crew goes to Codex only through ~/bin/update-crew, which also
# trusts its hooks, and its Orca panel is updated from the main checkout, so pull main there first. An agent whose CLI is missing is skipped with a line saying so. Exits with the number
# of failed steps.
set -u

[ $# -gt 0 ] || { echo "usage: update-local.sh <plugin>..." >&2; exit 2; }
fails=0
step() { echo "+ $*"; "$@" && return 0; echo "update-local.sh: failed: $*" >&2; fails=$((fails + 1)); return 1; }
have() { command -v "$1" >/dev/null 2>&1 || { echo "update-local.sh: no $1 on this machine; skipping it"; return 1; }; }

portable=""
for p in "$@"; do case "$p" in cc-*) ;; *) portable="$portable $p" ;; esac; done

if have claude; then
  step claude plugin marketplace update vdsmon-skills
  for p in "$@"; do step claude plugin update "$p@vdsmon-skills"; done
fi

if [ -n "$portable" ] && have codex; then
  step codex plugin marketplace upgrade vdsmon-skills
  for p in $portable; do
    if [ "$p" != crew ]; then
      step codex plugin add "$p@vdsmon-skills"
    elif [ -x "$HOME/bin/update-crew" ]; then
      step "$HOME/bin/update-crew"
    else
      # A plain add would leave crew's changed hooks untrusted while reporting success.
      echo "update-local.sh: failed: crew needs ~/bin/update-crew, which also trusts its Codex hooks" >&2
      fails=$((fails + 1))
    fi
  done
fi

# Orca loads the crew's panel from the main checkout's plugins/crew/orca, so pull main there first.
case " $* " in
  *" crew "*) if have orca; then step orca plugin update local.crew-plans; fi ;;
esac

clone="$HOME/.claude/plugins/marketplaces/vdsmon-skills/plugins"
if [ -n "$portable" ] && have agy; then
  for p in $portable; do step agy plugin install "$clone/$p"; done
fi

[ "$fails" -eq 0 ] && echo "update-local.sh: done. Claude Code needs /reload-plugins; Codex and Antigravity pick it up in new sessions."
exit "$fails"
