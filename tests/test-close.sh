#!/usr/bin/env bash
# Offline checks for close's scripts. stop-self.sh: no-op outside a background session, and
# in one, `claude stop <id>` runs only after the turn leaves the working state.
# tidy-worktree.sh: against a fake orca that answers with a real `orca worktree list --json`
# reply, a merged clean Orca workspace is removed through `orca worktree rm` (and a branch
# Orca keeps is deleted), the one hosting the session and a dirty one are left, a merged one
# Orca does not manage is removed with its branch, and a failed or cut-short lookup removes nothing.
set -u
here=$(cd "$(dirname "$0")" && pwd)
scripts="$here/../.agents/skills/close/scripts"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
wait_for() { for _ in $(seq 1 50); do [ -s "$1" ] && return 0; perl -e 'select(undef,undef,undef,0.1)'; done; return 1; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/close-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
printf '#!/usr/bin/env bash\necho "$@" >> "%s/calls"\n' "$tmp" > "$tmp/bin/claude"
chmod +x "$tmp/bin/claude"
export PATH="$tmp/bin:$PATH"

# stop-self.sh
out=$(env -u CLAUDE_JOB_DIR bash "$scripts/stop-self.sh"); rc=$?
check "no job dir: exit 0" '[ $rc -eq 0 ]'
check "no job dir: says nothing to stop" '[[ "$out" == *"nothing to stop"* ]]'

job="$tmp/jobs/ab12cd34"; mkdir -p "$job"
echo '{ "state": "working" }' > "$job/state.json"
out=$(CLAUDE_JOB_DIR="$job" bash "$scripts/stop-self.sh"); rc=$?
check "job dir: exit 0" '[ $rc -eq 0 ]'
check "job dir: says armed" '[[ "$out" == *"stop armed"* ]]'
sleep 2
check "no stop while the turn is working" '[ ! -e "$tmp/calls" ]'
echo '{ "state": "done" }' > "$job/state.json"
wait_for "$tmp/calls"
check "stops its own id once the turn ends" '[ "$(cat "$tmp/calls" 2>/dev/null)" = "stop ab12cd34" ]'

rm -f "$tmp/calls"; echo '{ "state": "working" }' > "$job/state.json"
CLAUDE_JOB_DIR="$job" CLOSE_STOP_WAIT_SECONDS=1 bash "$scripts/stop-self.sh" >/dev/null
sleep 3
check "turn never ends: nothing stopped" '[ ! -e "$tmp/calls" ]'

# tidy-worktree.sh
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export HOME="$tmp" GIT_CONFIG_NOSYSTEM=1
main="$tmp/main"
git init -q -b main "$main"
git -C "$main" commit -q --allow-empty -m one
for b in managed kept-branch dirty free open lookup-fails cut-short host incomplete remote; do
  git -C "$main" worktree add -q -b "feat/$b" "$tmp/wt/$b"
  git -C "$tmp/wt/$b" commit -q --allow-empty -m "$b"
  [ "$b" = open ] || git -C "$main" merge -q --ff-only "feat/$b"
done

# The fixture's managed entry names its parent workspace by path; that path is set to the
# unmanaged worktree, so a match on anything but the entry's own path would keep it.
export ORCA_CLI_COMMAND="$here/fixtures/orca-worktree-list.py"
export ORCA_TEST_MANAGED="$tmp/wt/managed" ORCA_TEST_PARENT="$tmp/wt/free" ORCA_TEST_MAIN="$main"

export ORCA_TEST_CALLS="$tmp/orca-calls"
out=$(cd "$tmp/wt/managed" && bash "$scripts/tidy-worktree.sh" . main); rc=$?
check "managed hosting the session: exit 0" '[ $rc -eq 0 ]'
check "managed hosting the session: left to Orca's cleanup" '[[ "$out" == *"Orca'"'"'s workspace cleanup: it hosts this session"* ]]'
check "managed hosting the session: worktree and branch kept" '[ -d "$tmp/wt/managed" ] && git -C "$main" rev-parse -q --verify feat/managed >/dev/null'

out=$(bash "$scripts/tidy-worktree.sh" "$tmp/wt/managed" main)
check "managed merged child: says removed through Orca" '[[ "$out" == "removed $tmp/wt/managed and branch feat/managed"*"through Orca"* ]]'
check "managed merged child: removed by orca worktree rm" '[ "$(cat "$ORCA_TEST_CALLS")" = "worktree rm --worktree id:527134af-28fd-43dd-b4cd-ebbc4b8805a3::$tmp/wt/managed --delete-branch" ]'
check "managed merged child: worktree and branch gone" '[ ! -d "$tmp/wt/managed" ] && ! git -C "$main" rev-parse -q --verify feat/managed >/dev/null'

out=$(FAKE_ORCA=keep-branch ORCA_TEST_MANAGED="$tmp/wt/kept-branch" bash "$scripts/tidy-worktree.sh" "$tmp/wt/kept-branch" main)
check "branch Orca keeps: deleted once merged" '[[ "$out" == "removed $tmp/wt/kept-branch and branch feat/kept-branch"* ]] && ! git -C "$main" rev-parse -q --verify feat/kept-branch >/dev/null'

touch "$tmp/wt/dirty/scratch"
out=$(ORCA_TEST_MANAGED="$tmp/wt/dirty" bash "$scripts/tidy-worktree.sh" "$tmp/wt/dirty" main)
check "managed dirty: left, says why" '[[ "$out" == *"uncommitted or untracked changes"* ]] && [ -d "$tmp/wt/dirty" ]'

out=$(cd "$tmp/wt/free" && bash "$scripts/tidy-worktree.sh" . main)
check "unmanaged merged: says removed" '[[ "$out" == removed* ]]'
check "unmanaged merged: worktree gone" '[ ! -d "$tmp/wt/free" ]'
check "unmanaged merged: branch gone" '! git -C "$main" rev-parse -q --verify feat/free >/dev/null'

out=$(cd "$tmp/main" && bash "$scripts/tidy-worktree.sh" ../wt/open main)
check "unmerged: left, says not merged" '[[ "$out" == *"not merged into main"* ]] && [ -d "$tmp/wt/open" ]'

out=$(FAKE_ORCA=down bash "$scripts/tidy-worktree.sh" "$tmp/wt/lookup-fails" main); rc=$?
check "lookup fails: exit 0" '[ $rc -eq 0 ]'
check "lookup fails: says why" '[[ "$out" == *"cannot ask Orca"* ]]'
check "lookup fails: worktree and branch kept" '[ -d "$tmp/wt/lookup-fails" ] && git -C "$main" rev-parse -q --verify feat/lookup-fails >/dev/null'

out=$(FAKE_ORCA=cut bash "$scripts/tidy-worktree.sh" "$tmp/wt/cut-short" main)
check "cut-short list: says why, worktree kept" '[[ "$out" == *"cut short"* ]] && [ -d "$tmp/wt/cut-short" ]'

echo nested >> "$main/.git/info/exclude"
mkdir "$tmp/wt/host/nested"
out=$(ORCA_TEST_MANAGED="$tmp/wt/host/nested" bash "$scripts/tidy-worktree.sh" "$tmp/wt/host" main)
check "merged worktree containing an ignored Orca workspace survives" '[[ "$out" == *"workspace cleanup"* ]] && [ -d "$tmp/wt/host/nested" ]'
out=$(FAKE_ORCA=incomplete bash "$scripts/tidy-worktree.sh" "$tmp/wt/incomplete" main)
check "inventory without the local host keeps the worktree" '[[ "$out" == *"cannot ask Orca"* ]] && [ -d "$tmp/wt/incomplete" ]'
out=$(FAKE_ORCA=remote ORCA_TEST_MANAGED="$tmp/wt/remote" bash "$scripts/tidy-worktree.sh" "$tmp/wt/remote" main)
check "same path on another host allows removal" '[[ "$out" == removed* ]] && [ ! -d "$tmp/wt/remote" ]'

out=$(bash "$scripts/tidy-worktree.sh" "$main" main)
check "main checkout: never removed" '[[ "$out" == *"not a linked worktree"* ]] && [ -d "$main/.git" ]'
exit $fail
