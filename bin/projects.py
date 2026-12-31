"""Find or initialize the project identity and Crew record that a repository's worktrees share."""

import argparse
import fcntl
import os
import re
import shlex
import shutil
import stat
import subprocess
import sys
from contextlib import ExitStack
from pathlib import Path
from uuid import uuid4

from roles import SKILL, crew_home

RECORD = "PROJECT.md"
KEY = "agent.projectId"
PROJECT_ID = re.compile("[0-9a-f]{32}")
# The binding and record layout that only transfer() reads. All of it goes with the last repository that has them.
LEGACY = {"crew.project": re.compile("[A-Za-z0-9][A-Za-z0-9._-]*"), "crew.projectId": PROJECT_ID}
LEGACY_LINES = ("# Project\n", "- [Goals](goals.md)\n", "- [Principles](principles.md)\n", "- [Policy](policy.md)\n")
BINDING = f"^({'|'.join(map(re.escape, (KEY, *LEGACY))).lower()})$"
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


def crew_folder(name):
    folder = crew_home().resolve() / name
    present(folder, stat.S_ISDIR)
    return folder


def recorded(folder):
    return present(folder, stat.S_ISDIR) and present(folder / RECORD, stat.S_ISREG)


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
    """Every local value of the shared key and of the two that it replaces."""
    found = git("config", "--local", "--null", "--get-regexp", BINDING, absent=(1, "")) or ""
    values = {}
    for entry in found.split("\0")[:-1]:
        key, _, value = entry.partition("\n")
        values.setdefault(key, []).append(value)
    return values


def single(values, key, pattern):
    found = values.get(key.lower(), [])
    if len(found) > 1 or not all(map(pattern.fullmatch, found)):
        raise ValueError(f"check repeated or invalid values in git config --local --get-all {key}")
    return found[0] if found else None


def bind(common, identity, rollback, retire=()):
    # Git sets one key at a time. Publish the whole binding at once under Git's config lock.
    config, lock = common / "config", common / "config.lock"
    try:
        lock.touch(mode=0o600, exist_ok=False)
    except FileExistsError:
        raise ValueError(f"Git config locked at {lock}, retry after the lock is released") from None
    rollback.callback(lock.unlink)
    shutil.copy(config, lock)
    for key in retire:
        git("config", "--file", lock, "--unset-all", key)
    git("config", "--file", lock, KEY, identity)
    lock.replace(config)


def write_record(folder, text, rollback):
    if not present(folder, stat.S_ISDIR):
        folder.mkdir(mode=0o700, parents=True)
        rollback.callback(folder.rmdir)
    with (folder / RECORD).open("x") as stream:
        rollback.callback((folder / RECORD).unlink)
        stream.write(text)


def transfer(common, values, identity):
    """Carry a verified crew.project binding to the shared ID, with its named record unless another clone moved that."""
    name, stored = (single(values, key, pattern) for key, pattern in LEGACY.items())
    if not name or not stored or identity not in (None, stored):
        raise ValueError(f"{', '.join((KEY, *LEGACY))} do not name one project, check git config --local --list")
    projects = crew_folder("projects")
    old, new, retired = projects / name, projects / stored, crew_folder("retired") / name
    moves = present(old)
    source = old if moves else retired
    marker = source / ".crew-id"
    if not (recorded(source) and present(marker, stat.S_ISREG) and marker.read_text().removesuffix("\n") == stored
            and (moves or recorded(new))):
        raise ValueError(f"cannot verify {stored} in the record at {old} or in a finished transfer to {new} and {retired}, "
                         "check CREW_HOME")
    if moves and (present(new) or present(retired)):
        raise ValueError(f"{new} or {retired} already exists, check what left it there")
    with ExitStack() as rollback:
        if moves:
            # The heading holds the name. The links would lead to files that move away.
            kept = [line for line in (old / RECORD).read_text().splitlines(keepends=True) if line not in LEGACY_LINES]
            write_record(new, f"# {name}\n\n" + "".join(kept).lstrip("\n"), rollback)
            retired.parent.mkdir(mode=0o700, exist_ok=True)
        bind(common, stored, rollback, retire=LEGACY)
        rollback.pop_all()

    at_old, at_retired = shlex.quote(str(old)), shlex.quote(str(retired))
    checks = [f"test \"$(git config --local --get-regexp {shlex.quote(BINDING)})\" = '{KEY.lower()} {stored}'"]
    undo = [f"git config --local {key} {value}" for key, value in zip(LEGACY, (name, stored))]
    if identity is None:
        undo.append(f"git config --local --unset-all {KEY}")
    if moves:
        # The old route works until the binding changes. After that, whoever still writes to its path has to fail.
        old.rename(retired)
        rest = ", ".join(sorted(path.name for path in retired.iterdir() if path.name not in (RECORD, marker.name))) or "it"
        checks += [f"test ! -e {at_old}", f"test ! -L {at_old}", f"test ! -L {at_retired}",
                   f"test -f {at_retired}/{RECORD}", f'test "$(cat {at_retired}/{marker.name})" = {stored}']
        undo.append(f"mv {at_retired} {at_old}")
        notice = (f"Transferred {name}. Crew reads only {new / RECORD} now, so check what it still says.\n"
                  f"The old record is whole in {retired}. Move what still applies in {rest} to the project's KB note.\n"
                  f"To undo, run this in the repository. Undo every other clone too before you move {new} away "
                  "and install the crew that reads the old record")
    else:
        notice = (f"Transferred the binding of this clone. {new} and {retired} were already in place and did not change.\n"
                  "To undo, run this in the repository")
    print(notice + ":\n  " + " &&\n  ".join(checks + undo), file=sys.stderr)
    return new


def project(common, default, write, options):
    values = binding()
    identity = single(values, KEY, PROJECT_ID)
    if values.keys() - {KEY.lower()}:
        if options.transfer:
            return transfer(common, values, identity)
        raise ValueError(f"crew.project still binds this repository, see Transfer in {SKILL}/project.md")
    if options.transfer:
        raise ValueError("no crew.project binding to transfer here")
    bound = identity is not None
    if not bound and not write:
        raise Missing(f"no local {KEY}")
    if bound and options.reconnect not in (None, identity):
        raise ValueError(f"repository already bound to {identity}, run crew init without an ID")

    folder = crew_folder("projects") / (identity or options.reconnect or uuid4().hex)
    record = folder / RECORD
    if recorded(folder):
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
                bind(common, folder.name, rollback)
            rollback.pop_all()
    return folder


def new_name(given, default, bound=False):
    name = ((default if given is None else given) or "").strip()
    if not name or not name.isprintable():
        raise ValueError("no usable project name here, use --name NAME")
    # A clone does not carry the ID, so a plain init in one could split its project in two.
    others = crew_folder("projects").glob(f"*/{RECORD}")
    for record in others if given is None and not bound else ():
        if name in (record.parent.name, title(record)):
            raise ValueError(f"{record.parent} already records {name}, use --reconnect ID in a clone of that project "
                             "or --name NAME for another project, also with the same name")
    return name


def title(record):
    return record.read_text(errors="replace").partition("\n")[0].removeprefix("#").strip()


def main(command, args, use_checkout):
    write = command == "init"
    parser = argparse.ArgumentParser(prog=f"crew {command}", allow_abbrev=False)
    parser.set_defaults(name=None, reconnect=None, transfer=False)
    if write:
        group = parser.add_mutually_exclusive_group()
        group.add_argument("--name", metavar="NAME", help="display name of a new project")
        group.add_argument("--reconnect", metavar="ID", help="bind a verified clone to its recorded project")
        group.add_argument("--transfer", action="store_true", help="carry a crew.project binding to the shared ID")
    options = parser.parse_args(args)
    try:
        if options.reconnect is not None and not PROJECT_ID.fullmatch(options.reconnect):
            raise ValueError(f"{options.reconnect!r} is not a project ID, 32 lowercase hexadecimal digits")
        repo = discover()
        if repo is None:
            if options.reconnect or options.transfer:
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
            print(project(common, default, write, options))
        finally:
            os.close(fd)
    except Missing as error:
        print(f"crew {command}: {error}, run crew init", file=sys.stderr)
        return 1
    except (ValueError, OSError) as error:
        print(f"crew {command}: {error}", file=sys.stderr)
        return 2
