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
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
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

managed=$(python3 -I "$scripts/../../git-cleanup/scripts/orca-worktrees.py" "$path" 2>&1) || {
  echo "left $path: cannot ask Orca whether it manages this worktree ($managed)"; exit 0
}
case "$managed" in
  yes) echo "left $path to Orca's workspace cleanup: it contains an Orca workspace"; exit 0 ;;
  no) ;;
  *) echo "left $path: unexpected Orca inventory response ($managed)"; exit 0 ;;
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
