#!/usr/bin/env bash
# tidy-worktree.sh <worktree> <base>: close's tie-up for one linked worktree, clean and with
# its branch merged into <base>. An Orca workspace is removed through Orca
# (`orca worktree rm --delete-branch`), since Orca's own cleanup waits days on an idle one;
# the workspace hosting this session (the current directory) is left to that cleanup. Any
# other worktree is removed with git. A merged local branch still there after either is
# deleted. Fails toward keeping: when Orca cannot be asked, its list may be cut short, or the
# path holds a nested workspace, nothing is removed and the line says why. Prints one line;
# exit 0 always.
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
here=$(pwd -P)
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
if [ -n "$(git -C "$path" status --porcelain 2>/dev/null)" ]; then
  echo "left $path: uncommitted or untracked changes"; exit 0
fi

held=$(python3 -I "$scripts/../../git-cleanup/scripts/orca-worktrees.py" "$path" 2>&1) || {
  echo "left $path: cannot ask Orca whether it manages this worktree ($held)"; exit 0
}
main=$(git -C "$path" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
case "$held" in
  contains) echo "left $path to Orca's workspace cleanup: it contains an Orca workspace"; exit 0 ;;
  id:*)
    case "$here/" in
      "$path"/*) echo "left $path to Orca's workspace cleanup: it hosts this session"; exit 0 ;;
    esac
    if ! err=$("${ORCA_CLI_COMMAND:-orca}" worktree rm --worktree "$held" --delete-branch 2>&1); then
      echo "left $path: orca worktree rm refused: $(printf '%s' "$err" | head -1)"; exit 0
    fi
    if git -C "$main" worktree list --porcelain | grep -qxF "worktree $path"; then
      echo "left $path: orca worktree rm did not remove it"; exit 0
    fi
    how="through Orca" ;;
  no)
    if ! err=$(git -C "$main" worktree remove "$path" 2>&1); then
      echo "left $path: git worktree remove refused: $(printf '%s' "$err" | head -1)"; exit 0
    fi
    how="Orca does not manage it" ;;
  *) echo "left $path: unexpected Orca inventory response ($held)"; exit 0 ;;
esac

if git -C "$main" rev-parse --verify --quiet "refs/heads/$branch" >/dev/null &&
  ! err=$(git -C "$main" branch -D "$branch" 2>&1); then
  echo "removed $path ($how); kept branch $branch: $(printf '%s' "$err" | head -1)"; exit 0
fi
echo "removed $path and branch $branch (merged into $base; $how)"
exit 0
