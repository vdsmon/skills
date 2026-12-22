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
mkdir -p "$tmp/main/.agents/skills/architect"
role=.agents/skills/architect/SKILL.md
printf '%s\n' --- 'name: architect' --- 'Installed role.' > "$tmp/main/$role"
git -C "$tmp/main" add .
git -C "$tmp/main" -c user.name=test -c user.email=test@example.invalid commit -qm "Installed layout"
git -C "$tmp/main" worktree add -q --detach "$tmp/branch"
ln -s "$tmp/main/bin/crew" "$HOME/.local/bin/crew"
export PATH="$HOME/.local/bin:$PATH"
mkdir "$tmp/branch/nested"
mv "$tmp/branch/bin/crew" "$tmp/branch/bin/shipped"
cat > "$tmp/branch/bin/crew" <<'BRANCH'
#!/bin/sh
if [ "$1" = feedback ]; then echo 'branch feedback'; exit 0; fi
exec "$(dirname "$0")/shipped" "$@"
BRANCH
chmod +x "$tmp/branch/bin/crew"
cd "$tmp/branch/nested"
test "$(crew feedback open)" = 'branch feedback'
echo 'ok   installed launcher runs the linked branch copy'
cd "$tmp/old branch"
test "$(crew feedback open)" = 'No open entries; 0 closed.'
echo 'ok   worktree from before crew runs the installed command'
git init -q "$tmp/unrelated"
mkdir "$tmp/unrelated/bin"
cp "$tmp/branch/bin/crew" "$tmp/unrelated/bin/crew"
cd "$tmp/unrelated"
test "$(crew feedback open)" = 'No open entries; 0 closed.'
echo 'ok   unrelated repository uses the installed command'

echo 'Role from the branch.' >> "$tmp/branch/$role"
crew role set --session claude branch > "$tmp/selected"
grep -qxF "Host guide: $tmp/main/.agents/skills/architect/hosts/claude.md" "$tmp/selected"
echo 'ok   role set from an unrelated repository names the installed host guide'
event_cwd="$tmp/branch/nested/with \"quotes\""
mkdir "$event_cwd"
python3 -c 'import json, sys; print(json.dumps(dict(session_id="branch", hook_event_name="SessionStart", source="compact", cwd=sys.argv[1])))' "$event_cwd" |
  "$tmp/main/hooks/keep-architect.sh" > "$tmp/reminder"
grep -qxF 'Role from the branch.' "$tmp/reminder"
grep -qF "read it whole from $tmp/branch/$role" "$tmp/reminder"
echo 'ok   installed hook delivers the role from the event worktree'

checkpoint_skill() {
  python3 -IB - "$tmp/main/bin" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import lab_compact
print(lab_compact.skill_dir())
PY
}
cd "$event_cwd"
test "$(checkpoint_skill)" = "$tmp/branch/.agents/skills/architect"
cd "$tmp/unrelated"
test "$(checkpoint_skill)" = "$tmp/main/.agents/skills/architect"
echo 'ok   research checkpoints use crew root for both linked and unrelated workspaces'
