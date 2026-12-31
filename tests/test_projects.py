"""Exercise the installed Crew launcher against disposable Git repositories."""

import os
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

KEY = "agent.projectId"
ID, OTHER = "0a" * 16, "0b" * 16


class Projects(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(TemporaryDirectory())).resolve()
        (self.home / "crew").symlink_to(Path(__file__).resolve().parents[1] / "bin/crew")
        self.env = dict(HOME=str(self.home), PATH=f"{self.home}:{os.environ['PATH']}", GIT_CONFIG_NOSYSTEM="1")
        self.repo = self.home / "demo"
        self.repo.mkdir()
        self.projects = self.home / ".crew/projects"

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, env=self.env, text=True).strip()

    def config(self, *args):
        return self.git("config", "--local", *args)

    def state(self):
        files = [*(self.home / ".crew").rglob("*"), self.repo / ".git/config"]
        return {str(path.relative_to(self.home)): path.read_text() for path in files if path.is_file()}

    def crew(self, *args, code=0, **env):
        before = self.state()
        done = subprocess.run(["crew", *args], cwd=self.repo, env=self.env | env, text=True, capture_output=True)
        self.assertEqual(done.returncode, code, done.stderr)
        if not code:
            return Path(done.stdout.removesuffix("\n"))
        self.assertEqual((done.stdout, self.state()), ("", before))
        if code == 1:
            self.assertIn("crew init", done.stderr)
        return done.stderr

    def test_init_and_repair(self):
        (self.repo / "keep").touch()
        self.crew("project", code=1)
        for args in (["--name", " "], ["--reconnect", OTHER]):
            self.crew("init", *args, code=2)
        self.assertFalse((self.repo / ".git").exists() or self.projects.exists())
        folder = self.crew("init")
        self.assertEqual(self.git("status", "--porcelain"), "?? keep")
        self.assertEqual(folder, self.projects / self.config("--get-all", KEY))
        record = folder / "PROJECT.md"
        self.assertEqual(record.read_text(), "# demo\n")
        record.write_text("# demo\nkeep")
        before = self.state()
        self.assertEqual([self.crew("init"), self.crew("project")], [folder, folder])
        self.assertEqual(self.state(), before)
        self.crew("init", "--name", "new", code=2)
        folder.rename(self.home / "backup")
        self.crew("project", code=1)
        self.assertEqual(self.crew("init"), folder)
        record.unlink()
        record.symlink_to(self.repo / "keep")
        self.crew("init", code=2)

    def test_same_name(self):
        folder = self.crew("init")
        self.repo = self.home / "other/demo"
        self.repo.mkdir(parents=True)
        self.crew("init", code=2)
        self.assertFalse((self.repo / ".git").exists())
        other = self.crew("init", "--name", "demo")
        self.assertNotEqual(other, folder)
        self.assertEqual((other / "PROJECT.md").read_text(), "# demo\n")

    def test_worktrees_and_clone(self):
        self.git("init", "-q")
        self.git("config", "--global", KEY, OTHER)
        self.crew("project", code=1)
        self.crew("init", "--reconnect", OTHER, code=2)
        self.git("-c", "user.name=t", "-c", "user.email=t", "commit", "--allow-empty", "-qmone")
        self.git("worktree", "add", "-q", "../branch")
        self.git("clone", "-q", ".", "../other/demo")
        self.repo = self.home / "branch/sub"
        self.repo.mkdir()
        folder = self.crew("init")
        self.repo = self.home / "demo"
        self.assertEqual(self.crew("project"), folder)
        self.crew("init", "--reconnect", OTHER, code=2)
        self.repo = self.home / "other/demo"
        self.crew("project", code=1)
        self.crew("init", code=2)
        config = self.config("--list")
        self.assertEqual(self.crew("init", "--reconnect", folder.name), folder)
        self.assertEqual(self.config("--list"), f"{config}\n{KEY.lower()}={folder.name}")

    def test_failed_binding_then_retry(self):
        self.git("init", "-q")
        lock = self.repo / ".git/config.lock"
        lock.touch()
        self.repo /= "nested"
        self.repo.mkdir()
        self.crew("init", code=2)
        lock.unlink()
        self.crew("init", "--name", "../any title")
        self.assertFalse((self.repo / ".git").exists())
        self.config(KEY, "../escape")
        self.crew("project", code=2)
        self.config(KEY, ID)
        self.assertEqual(self.crew("init").name, ID)
        self.config("--add", KEY, OTHER)
        self.crew("project", code=2)
        self.crew("init", code=2)

    def test_discovery(self):
        self.assertIn("unset GIT_DIR", self.crew("init", GIT_DIR=str(self.repo), code=2))
        broken = self.home / "git"
        broken.write_text('#!/bin/sh\necho "$*" >>calls\nexit 128\n')
        broken.chmod(0o755)
        self.crew("init", code=2)
        self.assertNotIn("init", (self.repo / "calls").read_text())
        broken.write_text('#!/bin/sh\necho "$1" >>calls\n[ "$1" = init ] && exit 1\nPATH=${PATH#*:} exec git "$@"\n')
        self.crew("init", code=2)
        self.assertIn("init", (self.repo / "calls").read_text().splitlines())
        self.assertFalse((self.repo / ".git").exists())
        broken.unlink()
        self.git("init", "-q")
        self.repo /= "nested"
        (self.repo / ".git").mkdir(parents=True)
        self.crew("init", code=2)
        self.assertFalse((self.repo / ".git/HEAD").exists())
