#!/bin/bash
# Installs crew from this checkout for Claude Code, Codex and Antigravity without touching their real settings, for
# Rung 2 and other live checks, then prints how to start each agent there. Starts no agent and spends nothing.
# Everything lands in one folder: the Codex home, a throwaway Antigravity home used only to convert the plugin,
# a workspace (a git repository holding the converted plugin under .agents/plugins), the crew's state and the plans.
# Usage: isolated-install.sh [<folder>]   (default: a new temporary folder)
set -u

plugin=$(cd "$(dirname "$0")/.." && pwd)
repo=$(cd "$plugin/../.." && pwd)
dir=${1:-$(mktemp -d)}
mkdir -p "$dir" && dir=$(cd "$dir" && pwd -P)
work=$dir/workspace
mkdir -p "$work/.agents/plugins" "$dir/crew" "$dir/plans" "$dir/agy-home" "$dir/codex"
git -C "$work" init -q

# Codex reads plugins from $CODEX_HOME; the marketplace is this checkout's generated .agents/plugins/marketplace.json.
CODEX_HOME=$dir/codex codex plugin marketplace add "$repo" >/dev/null &&
  CODEX_HOME=$dir/codex codex plugin add crew@vdsmon-skills >"$dir/codex-add.log" 2>&1 &&
  tail -n 1 "$dir/codex-add.log" || echo "codex: install failed ($dir/codex-add.log)" >&2

# agy plugin install converts a Claude Code plugin and merges its root hooks.json; the converted copy then loads from
# the workspace's .agents/plugins, so the session keeps the real login and writes no setting.
HOME=$dir/agy-home agy plugin install "$plugin" >"$dir/agy-install.log" 2>&1 && tail -n 1 "$dir/agy-install.log" &&
  cp -R "$dir/agy-home/.gemini/config/plugins/crew" "$work/.agents/plugins/crew" || echo "agy: install failed" >&2

env="CREW_HOME=$dir/crew CREW_PLANS=$dir/plans"
cat <<EOF

Installed in $dir. Start each agent from the workspace, with the crew's state and plans kept there too
(Claude Code passes its tools and hooks only the variables in its settings' env, not those on its command line):
  cd $work
  Claude Code:  claude --plugin-dir $plugin --settings '{"enabledPlugins":{"cc-crew@vdsmon-skills":false},"env":{"CREW_HOME":"$dir/crew","CREW_PLANS":"$dir/plans"}}'
  Codex:        CODEX_HOME=$dir/codex codex login   (once: that home has no login)
                CODEX_HOME=$dir/codex $env codex --dangerously-bypass-hook-trust
  Antigravity:  $env agy --settings '{"trustedWorkspaces":["$work"]}'
Each hook's deliveries go to $dir/crew/hooks.log. Codex lists a plugin's hooks as untrusted until they are
trusted; the flag runs them without that trust, for that one run.
EOF
exit 0
