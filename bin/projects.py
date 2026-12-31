"""Find or initialize the project identity and Crew record that a repository's worktrees share."""

import argparse
import fcntl
import os
import re
import stat
import subprocess
import sys
from contextlib import ExitStack
from pathlib import Path
from uuid import uuid4

from roles import crew_home

RECORD = "PROJECT.md"
KEY = "agent.projectId"
PROJECT_ID = re.compile("[0-9a-f]{32}")
NO_REPO = (
    r"fatal: not a git repository \(or any of the parent directories\): \.git\n"
    r"|fatal: not a git repository \(or any parent up to mount point /.*\)\n"
    r"Stopping at filesystem boundary \(GIT_DISCOVERY_ACROSS_FILESYSTEM not set\)\.\n"
)


class Missing(Exception):
    """Only these failures can be repaired by a plain crew init."""


def git(*args, absent=None):
    result = subprocess.run(["git", *args], capture_output=True, env=dict(os.environ, LC_ALL="C"))
    error = os.fsdecode(result.stderr)
    if result.returncode:
        if absent and not result.stdout and result.returncode == absent[0] and re.fullmatch(absent[1], error):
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


def records():
    folder = crew_home().resolve() / "projects"
    present(folder, stat.S_ISDIR)
    return folder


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
    # Git lists a separate gitdir by its metadata path. Only its main checkout knows its own name.
    primary = Path(trees[0].removeprefix("worktree "))
    if f"worktree {top}" in trees:
        return top, common, primary.name if primary != common and "bare" not in trees else None
    if common.name != ".git" and primary == common:
        return top, common, top.name
    raise ValueError(f"{top} is not a worktree of {common}")


def binding():
    found = (git("config", "--local", "--null", "--get-all", KEY, absent=(1, "")) or "").split("\0")[:-1]
    if len(found) > 1 or not all(map(PROJECT_ID.fullmatch, found)):
        raise ValueError(f"check repeated or invalid values in git config --local --get-all {KEY}")
    return found[0] if found else None


def write_record(folder, text, rollback):
    if not present(folder, stat.S_ISDIR):
        folder.mkdir(mode=0o700, parents=True)
        rollback.callback(folder.rmdir)
    with (folder / RECORD).open("x") as stream:
        rollback.callback((folder / RECORD).unlink)
        stream.write(text)


def project(default, write, options):
    identity = binding()
    bound = identity is not None
    if not bound and not write:
        raise Missing(f"no local {KEY}")
    if bound and options.reconnect not in (None, identity):
        raise ValueError(f"repository already bound to {identity}, run crew init without an ID")

    folder = records() / (identity or options.reconnect or uuid4().hex)
    record = folder / RECORD
    if present(folder, stat.S_ISDIR) and present(record, stat.S_ISREG):
        if options.name not in (None, title(record)):
            raise ValueError(f"{record} already names this project, change its heading instead")
        text = None
    elif not write:
        raise Missing(f"missing {record}")
    elif options.reconnect and not bound:
        raise ValueError(f"no project to reconnect at {record}, check the ID and CREW_HOME")
    else:
        text = f"# {new_name(options.name, default, bound)}\n"
    if write:
        with ExitStack() as rollback:
            if text:
                write_record(folder, text, rollback)
            if not bound:
                git("config", "--local", KEY, folder.name)
            rollback.pop_all()
    return folder


def new_name(given, default, bound=False):
    name = ((default if given is None else given) or "").strip()
    if not name or not name.isprintable():
        raise ValueError("no usable project name here, use --name NAME")
    # A clone does not carry the ID, so a plain init in one could split its project in two.
    others = records().glob(f"*/{RECORD}")
    for record in others if given is None and not bound else ():
        if name == title(record):
            raise ValueError(f"{record.parent} already records {name}, use --reconnect ID in a clone of that project "
                             "or --name NAME for another project, also with the same name")
    return name


def title(record):
    return record.read_text(errors="replace").partition("\n")[0].removeprefix("#").strip()


def main(command, args, use_checkout):
    write = command == "init"
    parser = argparse.ArgumentParser(prog=f"crew {command}", allow_abbrev=False)
    parser.set_defaults(name=None, reconnect=None)
    if write:
        group = parser.add_mutually_exclusive_group()
        group.add_argument("--name", metavar="NAME", help="display name of a new project")
        group.add_argument("--reconnect", metavar="ID", help="bind a verified clone to its recorded project")
    options = parser.parse_args(args)
    try:
        if options.reconnect is not None and not PROJECT_ID.fullmatch(options.reconnect):
            raise ValueError(f"{options.reconnect!r} is not a project ID, 32 lowercase hexadecimal digits")
        repo = discover()
        if repo is None:
            if options.reconnect:
                raise ValueError("no Git repository here")
            if not write:
                raise Missing("no Git repository")
            # A refusal must not leave a repository behind.
            new_name(options.name, Path.cwd().name)
            git("init", "-q")
            repo = discover()
            if not repo or repo[0] != Path.cwd():
                raise ValueError("git init did not create a worktree here")
        top, common, default = repo
        use_checkout(top)
        # All linked worktrees must agree on the first binding.
        fd = os.open(common, os.O_RDONLY)
        try:
            if write:
                fcntl.flock(fd, fcntl.LOCK_EX)
            print(project(default, write, options))
        finally:
            os.close(fd)
    except Missing as error:
        print(f"crew {command}: {error}, run crew init", file=sys.stderr)
        return 1
    except (ValueError, OSError) as error:
        print(f"crew {command}: {error}", file=sys.stderr)
        return 2
