"""Exercise the installed Crew launcher against disposable Git repositories."""

import os
import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory


class Projects(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(TemporaryDirectory())).resolve()
        (self.home / "crew").symlink_to(Path(__file__).resolve().parents[1] / "bin/crew")
        self.env = dict(HOME=str(self.home), PATH=f"{self.home}:{os.environ['PATH']}", GIT_CONFIG_NOSYSTEM="1")
        self.repo = self.home / "demo"
        self.repo.mkdir()
        self.project = self.home / ".crew/projects/demo"

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, env=self.env, text=True).strip()

    def crew(self, *args, code=0, **env):
        done = subprocess.run(["crew", *args], cwd=self.repo, env=self.env | env, text=True, capture_output=True)
        self.assertEqual(done.returncode, code, done.stderr)
        self.assertEqual(done.stdout, "" if code else f"{self.project}\n")
        if code == 1:
            self.assertIn("crew init", done.stderr)
        return done.stderr

    def test_init_and_repair(self):
        (self.repo / "keep").touch()
        self.crew("project", code=1)
        self.assertFalse((self.repo / ".git").exists())
        self.assertFalse(self.project.parent.exists())
        self.crew("init")
        self.assertEqual(self.git("status", "--porcelain"), "?? keep")
        self.assertEqual(self.git("config", "--local", "--get-all", "crew.project"), "demo")
        goals = self.project / "goals.md"
        goals.write_text("keep")
        policy = self.project / "policy.md"
        policy.unlink()
        self.crew("project", code=1)
        self.assertFalse(policy.exists())
        self.crew("init")
        self.crew("project")
        self.assertEqual(goals.read_text(), "keep")
        self.assertEqual(policy.read_text(), "# Policy\n")
        policy.unlink()
        policy.symlink_to(self.repo / "keep")
        self.crew("init", code=2)
        self.project.rename(self.home / "backup")
        self.crew("init")
        self.crew("project")

    def test_worktrees(self):
        self.git("init", "-q")
        self.git("config", "--global", "crew.project", "ignore")
        self.crew("project", code=1)
        self.git("-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "--allow-empty", "-qm", "one")
        main = self.repo
        self.git("worktree", "add", "-q", "--detach", "../branch")
        self.repo = self.home / "branch/sub"
        self.repo.mkdir()
        self.crew("init")
        self.repo = main
        self.crew("project")
        self.crew("init", "--reconnect", "other", code=2)
        self.assertEqual(self.git("config", "--local", "crew.project"), "demo")

    def test_failed_binding_then_retry(self):
        self.git("init", "-q")
        lock = self.repo / ".git/config.lock"
        lock.touch()
        self.repo /= "nested"
        self.repo.mkdir()
        self.crew("init", code=2)
        self.assertFalse(self.project.exists())
        lock.unlink()
        self.crew("init")
        self.assertFalse((self.repo / ".git").exists())
        self.git("config", "--local", "crew.project", "../escape")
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
        self.assertFalse(self.project.exists())
        broken.unlink()
        self.git("init", "-q")
        self.repo /= "nested"
        (self.repo / ".git").mkdir(parents=True)
        self.crew("init", code=2)
        self.assertFalse(self.project.exists())
        self.assertFalse((self.repo / ".git/HEAD").exists())

    def test_same_name_in_different_homes(self):
        self.crew("init")
        self.repo = self.home / "other/demo"
        self.repo.mkdir(parents=True)
        trial = self.home / "trial"
        self.project = trial / "projects/demo"
        self.crew("init", CREW_HOME=trial)
        self.crew("project", code=2)
        self.crew("init", code=2)
        self.crew("project", CREW_HOME=trial)

    def test_collision(self):
        other = self.home / "elsewhere/demo"
        other.mkdir(parents=True)
        repos = (self.repo, other)
        attempts = [subprocess.Popen(["crew", "init"], cwd=p, env=self.env,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) for p in repos]
        codes = [attempt.wait() for attempt in attempts]
        self.assertEqual(sorted(codes), [0, 2])
        self.repo = repos[codes.index(2)]
        self.crew("project", code=1)
        self.crew("init", "--name", "demo", code=2)
        (self.project / "policy.md").write_text("keep")
        self.crew("init", "--reconnect", "demo")
        self.crew("project")
        self.repo = repos[codes.index(0)]
        self.crew("project")
        self.assertEqual((self.project / "policy.md").read_text(), "keep")
