#!/usr/bin/env bash
# tidy-worktree.sh <worktree> <base>: close's tie-up for one linked worktree. A worktree
# Orca manages (listed by `orca worktree list --json`) is left to Orca's workspace cleanup;
# any other is removed with its local branch once that branch is merged into <base>.
# Fails toward keeping: when Orca cannot be asked, or its list may be cut short, nothing is
# removed and the line says why. Prints one line; exit 0 always.
set -u

wt="${1:-}"; base="${2:-}"
if [ -z "$wt" ] || [ -z "$base" ]; then
  echo "usage: tidy-worktree.sh <worktree> <base>" >&2
  exit 0
fi
if ! path=$(cd "$wt" 2>/dev/null && pwd -P); then
  echo "left $wt: no such directory"; exit 0
fi
cd / || exit 0
gitdir=$(git -C "$path" rev-parse --absolute-git-dir 2>/dev/null)
common=$(cd "$path" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)
if [ -z "$gitdir" ] || [ -z "$common" ] || [ "$(cd "$gitdir" && pwd -P)" = "$common" ]; then
  echo "left $path: not a linked worktree"; exit 0
fi
branch=$(git -C "$path" branch --show-current 2>/dev/null)
if [ -z "$branch" ]; then
  echo "left $path: detached HEAD, no branch to check"; exit 0
fi
if ! git -C "$path" rev-parse --verify --quiet "$base^{commit}" >/dev/null; then
  echo "left $path: no such base: $base"; exit 0
fi
if ! git -C "$path" merge-base --is-ancestor "$branch" "$base" 2>/dev/null; then
  echo "left $path: $branch is not merged into $base"; exit 0
fi

orca_cmd="${ORCA_CLI_COMMAND:-orca}"
if ! command -v "$orca_cmd" >/dev/null 2>&1; then
  echo "left $path: cannot ask Orca whether it manages this worktree ($orca_cmd not found)"; exit 0
fi
if ! list=$("$orca_cmd" worktree list --limit 10000 --json 2>/dev/null); then
  echo "left $path: cannot ask Orca whether it manages this worktree (orca worktree list failed)"; exit 0
fi
managed=$(printf '%s' "$list" | python3 -I -c '
import json, os, sys
try:
    reply = json.load(sys.stdin)
except ValueError:
    sys.exit("its reply is not JSON")
result = reply.get("result") if isinstance(reply, dict) else None
if not isinstance(result, dict) or not reply.get("ok") or not isinstance(result.get("worktrees"), list):
    sys.exit("its reply holds no worktree list")
if result.get("truncated"):
    sys.exit("its list was cut short")
target = sys.argv[1]
paths = {w.get("path") for w in result["worktrees"] if isinstance(w, dict) and w.get("path")}
print("yes" if target in paths or target in {os.path.realpath(p) for p in paths} else "no")
' "$path" 2>&1)
case "$managed" in
  yes) echo "left $path to Orca's workspace cleanup: Orca manages it"; exit 0 ;;
  no) ;;
  *) echo "left $path: cannot ask Orca whether it manages this worktree (${managed:-no answer})"; exit 0 ;;
esac

main=$(git -C "$path" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
if ! err=$(git -C "$main" worktree remove "$path" 2>&1); then
  echo "left $path: git worktree remove refused: $(printf '%s' "$err" | head -1)"; exit 0
fi
if ! err=$(git -C "$main" branch -D "$branch" 2>&1); then
  echo "removed $path; kept branch $branch: $(printf '%s' "$err" | head -1)"; exit 0
fi
echo "removed $path and branch $branch (merged into $base; Orca does not manage it)"
exit 0
