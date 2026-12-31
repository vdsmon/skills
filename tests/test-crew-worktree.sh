#!/usr/bin/env bash
# Run the installed entry points from linked worktrees and an unrelated repository.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CREW_HOME="$tmp/crew-state"
mkdir -p "$HOME/.local/bin" "$tmp/main"
git -C "$tmp/main" init -q
git -C "$tmp/main" -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m "Before crew"
git -C "$tmp/main" worktree add -q --detach "$tmp/old branch"
cp -R "$root/bin" "$root/hooks" "$tmp/main/"
mkdir -p "$tmp/main/.agents/skills/crew"
role=.agents/skills/crew/architect.md
echo 'Installed role.' > "$tmp/main/$role"
echo 'The mission.' > "$tmp/mission.md"
git -C "$tmp/main" add .
git -C "$tmp/main" -c user.name=test -c user.email=test@example.invalid commit -qm "Installed layout"
git -C "$tmp/main" worktree add -q --detach "$tmp/branch"
ln -s "$tmp/main/bin/crew" "$HOME/.local/bin/crew"
export PATH="$HOME/.local/bin:$PATH"
# Both the launcher's own answer and a command it hands to a script must come from the same copy.
runs_from() { # <checkout>
  test "$(crew root)" = "$1"
  crew role set architect --mission "$tmp/mission.md" --session claude launcher > "$tmp/selected"
  grep -qxF "Host guide: $1/.agents/skills/crew/hosts/claude-code.md" "$tmp/selected"
}
mkdir "$tmp/branch/nested"
cd "$tmp/branch/nested"
runs_from "$tmp/branch"
echo 'ok   installed launcher runs the linked branch copy'
cd "$tmp/old branch"
runs_from "$tmp/main"
echo 'ok   worktree from before crew runs the installed command'
git init -q "$tmp/unrelated"
mkdir "$tmp/unrelated/bin"
cp "$tmp/branch/bin/crew" "$tmp/unrelated/bin/crew"
cd "$tmp/unrelated"
runs_from "$tmp/main"
echo 'ok   unrelated repository uses the installed command'

echo 'Role from the branch.' >> "$tmp/branch/$role"
crew role set architect --mission "$tmp/mission.md" --session claude branch > /dev/null
event_cwd="$tmp/branch/nested/with \"quotes\""
mkdir "$event_cwd"
python3 -c 'import json, sys; print(json.dumps(dict(session_id="branch", hook_event_name="SessionStart", source="compact", cwd=sys.argv[1])))' "$event_cwd" |
  "$tmp/main/hooks/keep-role.sh" > "$tmp/reminder"
grep -qxF 'Role from the branch.' "$tmp/reminder"
grep -qF "read it whole from $tmp/branch/$role" "$tmp/reminder"
echo 'ok   installed hook delivers the role from the event worktree'
