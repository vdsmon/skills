"""Find or initialize the Crew project shared by a repository's worktrees."""

import argparse
import fcntl
import os
import re
import stat
import subprocess
import sys
from pathlib import Path

from roles import crew_home

SCAFFOLD = {
    "PROJECT.md": "# Project\n\n- [Goals](goals.md)\n- [Principles](principles.md)\n- [Policy](policy.md)\n",
    "goals.md": "# Goals\n",
    "principles.md": "# Principles\n",
    "policy.md": "# Policy\n",
}
KEY = "crew.project"
NO_REPO = "fatal: not a git repository (or any of the parent directories): .git\n"


class Missing(Exception):
    """Only these failures can be repaired by a plain crew init."""


def git(*args, absent=None):
    result = subprocess.run(["git", *args], capture_output=True, env=dict(os.environ, LC_ALL="C"))
    error = os.fsdecode(result.stderr)
    if result.returncode:
        if not result.stdout and (result.returncode, error) == absent:
            return None
        raise ValueError(error.strip() or f"git {args[0]} failed (exit {result.returncode})")
    return os.fsdecode(result.stdout)


def present(path, expected=None):
    try:
        mode = path.lstat().st_mode
    except FileNotFoundError:
        return False
    if expected and not expected(mode):
        raise ValueError(f"check unexpected file type or symlink at {path}")
    return True


def discover():
    for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", "GIT_CONFIG"):
        if key in os.environ:
            raise ValueError(f"unset {key} to use the repository here")
    here = Path.cwd()
    # Git can silently walk past an incomplete .git directory to a parent repository.
    nearest = next((p for p in (here, *here.parents) if present(p / ".git")), None)
    found = git("rev-parse", "--show-toplevel", "--path-format=absolute", "--git-common-dir", absent=(128, NO_REPO))
    if found is None and nearest is None:
        return None
    if not found or not nearest or (nearest / ".git").is_symlink():
        raise ValueError(f"check broken or redirected Git metadata in {nearest or here}")
    top, common = map(Path, found.removesuffix("\n").split("\n"))
    if top != nearest or (common / "config").is_symlink():
        raise ValueError(f"check Git redirection in {nearest}")
    if common == top / ".git":
        return top, common, top.name
    trees = git("worktree", "list", "--porcelain", "-z").split("\0")
    if "bare" in trees:
        raise ValueError(f"bare repository at {common} has no main checkout")
    # Git lists a separate gitdir by its metadata path. Only its main checkout knows its own name.
    primary = Path(trees[0].removeprefix("worktree "))
    if f"worktree {top}" in trees:
        return top, common, primary.name if primary != common else None
    if common.name != ".git" and primary == common:
        return top, common, top.name
    raise ValueError(f"{top} is not a worktree of {common}")


def project_name(name, remedy="use --name NAME with an initial letter or digit, then letters, digits, dots, _ or -"):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", name):
        raise ValueError(f"unsafe project name {name!r}, {remedy}")
    return name


def project(default, write, requested, reconnect):
    value = git("config", "--local", "--null", "--get-all", KEY, absent=(1, ""))
    if value is not None:
        name = project_name(value.removesuffix("\0"), f"check git config --local --get-all {KEY}")
        if requested is not None and requested != name:
            raise ValueError(f"repository already bound to {name}, run crew init without a name")
    elif not write:
        raise Missing(f"no local {KEY}")
    elif requested or default:
        name = requested or project_name(default)
    else:
        raise ValueError("Git cannot identify the main checkout here, use --name NAME")

    folder = crew_home().resolve() / "projects" / name
    exists = present(folder.parent, stat.S_ISDIR) and present(folder, stat.S_ISDIR)
    if not exists:
        if not write:
            raise Missing(f"missing {folder}")
        if reconnect and value is None:
            raise ValueError(f"no project to reconnect at {folder}")
    elif value is None and not reconnect:
        raise ValueError(f"{folder} already exists, use --name NAME or --reconnect {name} for the same project")

    missing = [folder / file for file in SCAFFOLD if not present(folder / file, stat.S_ISREG)]
    if missing and not write:
        raise Missing(f"missing {missing[0]}")
    if not exists:
        folder.mkdir(mode=0o700, parents=True)
    if value is None:
        try:
            git("config", "--local", KEY, name)
        except (ValueError, OSError):
            if not exists:
                folder.rmdir()
            raise
    for file in missing:
        with file.open("x") as stream:
            stream.write(SCAFFOLD[file.name])
    return folder


def main(command, args, use_checkout):
    write = command == "init"
    parser = argparse.ArgumentParser(prog=f"crew {command}", allow_abbrev=False)
    parser.set_defaults(name=None, reconnect=None)
    if write:
        group = parser.add_mutually_exclusive_group()
        group.add_argument("--name", metavar="NAME")
        group.add_argument("--reconnect", metavar="NAME")
    options = parser.parse_args(args)
    try:
        requested = options.name if options.name is not None else options.reconnect
        if requested is not None:
            project_name(requested)
        repo = discover()
        if repo is None:
            if not write:
                raise Missing("no Git repository")
            git("init", "-q")
            repo = discover()
            if not repo or repo[0] != Path.cwd():
                raise ValueError("git init did not create a worktree here")
        top, common, default = repo
        use_checkout(top)
        # All linked worktrees must agree on the first binding. Exclusive mkdir claims the name across repositories.
        fd = os.open(common, os.O_RDONLY)
        try:
            if write:
                fcntl.flock(fd, fcntl.LOCK_EX)
            print(project(default, write, requested, options.reconnect))
        finally:
            os.close(fd)
    except Missing as error:
        print(f"crew {command}: {error}, run crew init", file=sys.stderr)
        return 1
    except (ValueError, OSError) as error:
        print(f"crew {command}: {error}", file=sys.stderr)
        return 2
