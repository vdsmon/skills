import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCAN = Path(__file__).resolve().parents[1] / ".agents/skills/audit/scripts/scan.py"


class AuditTest(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory()
        self.addCleanup(workspace.cleanup)
        self.scratch = Path(workspace.name)
        self.repo = self.scratch / "repo"
        self.write("pkg/__init__.py", "")

    def write(self, name, contents):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(contents)
        return path

    def scan(self, *args):
        out = Path(tempfile.mkdtemp(dir=self.scratch))
        json_path, md_path = out / "scan.json", out / "scan.md"
        subprocess.run([sys.executable, "-EsB", SCAN, "--repo", self.repo, "--target", "pkg", *args,
                        "--json-out", json_path, "--md-out", md_path], check=True)
        self.markdown = md_path.read_text()
        return json.loads(json_path.read_text())

    def test_inventory_tools_line_ceiling_and_distinct_suppressions(self):
        self.write("pkg/main.py", "\n" * 5)
        self.write("pkg/one/near.py", "\n" * 4)
        self.write("pkg/big.py", "\n" * 6)
        self.write("pkg/bin/check", "#!/usr/bin/env python3\nfrom typing import Any, cast\n"
                   "note: Any = cast(str, 1)  # type: ignore\n"
                   "if 'which its evidence never shows' in note:  # noqa: E501\n"
                   "    print(note.startswith('(not read:'))  # ty: ignore[bad-argument]\n"
                   "text = '# noqa # type: ignore'  # pyright: ignore\n").chmod(0o755)
        self.write("pkg/bin/sh", "#!/bin/sh\n")
        result = self.scan("--max-lines", "5")
        report = result["python"]
        self.assertEqual(report["modules"]["files"], 4)
        self.assertEqual(report["modules"]["over_ceiling"], [{"file": "pkg/big.py", "lines": 6}])
        self.assertEqual([r["lines"] for r in report["modules"]["near_ceiling"]], [5, 4])
        self.assertEqual(result["single_file_dirs"], ["pkg/one/near.py"])
        self.assertEqual(report["tools"]["files"], 1)
        self.assertEqual(report["tools"]["loc"], 6)
        self.assertEqual(report["tools"]["noqa"], 1)
        self.assertEqual(report["modules"]["noqa"], 0)
        self.assertEqual(report["tools"]["over_ceiling"], [{"file": "pkg/bin/check", "lines": 6}])
        self.assertEqual([hit["line"] for hit in report["noqa"]], [4])
        self.assertEqual([hit["line"] for hit in report["type_ignores"]], [3, 5, 6])
        self.assertCountEqual([hit["kind"] for hit in report["any_or_cast"]], ["Any", "cast"])
        self.assertCountEqual([hit["line"] for hit in report["prose_control_flow"]], [4, 5])
        self.assertIn("| tools | 1 | 6 | `pkg/bin/check` (6) | 1 | 0 | 2 | 1 | 3 | 2 |", self.markdown)

    def test_eager_and_deferred_cycles_across_nested_packages(self):
        self.write("pkg/a.py", "class Run:\n    from .nested import b\n")
        self.write("pkg/nested/__init__.py", "")
        self.write("pkg/nested/b.py", "import pkg.a\n")
        self.write("pkg/c.py", "from typing import TYPE_CHECKING as CHECK\nif CHECK and enabled:\n    from . import d\n")
        self.write("pkg/d.py", "import pkg.c\n")
        self.write("pkg/e.py", "class Handle:\n    def work(self):\n        from . import f\n")
        self.write("pkg/f.py", "from . import e\n")
        self.write("pkg/g.py", "import typing as t\nif not t.TYPE_CHECKING:\n    from . import h\n")
        self.write("pkg/h.py", "from . import g\n")
        report = self.scan()["python"]
        self.assertEqual(report["packages"], ["pkg", "pkg/nested"])
        self.assertEqual(report["top_level_cycles"], [["pkg/a.py", "pkg/nested/b.py"], ["pkg/g.py", "pkg/h.py"]])
        self.assertEqual(report["deferred_cycles"], [["pkg/c.py", "pkg/d.py"], ["pkg/e.py", "pkg/f.py"]])

    def test_shared_reachability_callers_collisions_and_unused_definitions(self):
        self.write("pkg/project_lib/steps/one.py", "from project_lib import utility\n")
        self.write("pkg/project_lib/steps/two.py", "from project_lib import common\n")
        self.write("pkg/project_lib/utility.py", "from . import common\n")
        self.write("pkg/project_lib/common.py", "")
        self.write("pkg/project_lib/unused.py", "def abandoned(): pass\n")
        self.write("pkg/project_lib/a/stage_check.py", "")
        self.write("pkg/project_lib/b/stage_check.py", "")
        self.write("pkg/project_lib/stagecheck.py", "")
        self.write("tests/test_shared.py", "from project_lib import unused\n")
        self.write("scripts/tool", "#!/usr/bin/python3\nfrom project_lib import unused\n")
        (self.repo / "pkg/__init__.py").unlink()
        report = self.scan("--tests", "tests", "--extra-scan", "scripts",
                           "--entrypoint", "pkg/project_lib/steps/one.py",
                           "--entrypoint", "pkg/project_lib/steps/two.py")["python"]
        leaks = {item["file"]: item for item in report["entrypoint_reachability"]}
        unused = leaks["pkg/project_lib/unused.py"]
        self.assertEqual(unused["entrypoints"], [])
        self.assertEqual(unused["other_callers"], ["scripts/tool"])
        self.assertEqual(unused["test_callers"], ["tests/test_shared.py"])
        self.assertEqual(leaks["pkg/project_lib/utility.py"]["entrypoints"], ["pkg/project_lib/steps/one.py"])
        self.assertNotIn("pkg/project_lib/common.py", leaks)
        self.assertEqual(len(report["duplicate_basenames"]["stage_check"]), 2)
        self.assertEqual(len(report["twin_stems"]["stagecheck"]), 3)
        self.assertEqual(report["unused_public_symbol_candidates"],
                         [{"file": "pkg/project_lib/unused.py", "symbol": "abandoned", "line": 1}])

    def test_namespace_packages_preserve_cycles_reachability_and_callers(self):
        self.write("app/main.py", "from app import db, services\nfrom app.routers import users\n")
        self.write("app/routers/users.py", "from .. import db\n")
        self.write("app/db.py", "from . import services\n")
        self.write("app/services.py", "import app.db\n")
        self.write("tests/test_db.py", "from app import db\n")
        for explicit in (False, True):
            if explicit:
                self.write("app/__init__.py", "")
                self.write("app/routers/__init__.py", "")
            graph = self.scan("--target", ".", "--tests", "tests", "--entrypoint", "app/main.py")["python"]
            self.assertEqual(len(graph["imports"]), 7)
            self.assertEqual(graph["top_level_cycles"], [["app/db.py", "app/services.py"]])
            db = next(r for r in graph["entrypoint_reachability"] if r["file"] == "app/db.py")
            self.assertEqual(db["entrypoints"], ["app/main.py"])
            self.assertEqual(db["test_callers"], ["tests/test_db.py"])
            self.assertEqual(len(db["other_callers"]), 3)
            self.assertEqual(graph["unresolved_imports"], [])

    def test_a_package_target_does_not_make_siblings_top_level_modules(self):
        self.write("pkg/typing.py", "")
        self.write("pkg/main.py", "import typing\nfrom . import typing\n")
        self.assertEqual([e["line"] for e in self.scan()["python"]["imports"]], [2])

    def test_ambiguous_and_missing_local_imports_are_visible(self):
        self.write("a/src/app/main.py", "from . import db\n")
        self.write("a/src/app/db.py", "")
        self.write("b/src/app/db.py", "")
        self.write("test.py", "import os\nimport app.db\nfrom app import absent\nimport app.main\n")
        graph = self.scan("--target", ".")["python"]
        self.assertEqual([r["imports"] for r in graph["imports"]], ["a/src/app/db.py", "a/src/app/main.py"])
        ambiguous, missing = graph["unresolved_imports"]
        self.assertEqual(ambiguous["candidates"], ["a/src/app/db.py", "b/src/app/db.py"])
        self.assertEqual(missing["name"], "app.absent")
        self.assertIn("unresolved", self.markdown)

    def test_environment_prefixes_and_optional_legacy_matches(self):
        self.write("pkg/config/.env", "export ACME_USED=secret-value\nACME_STALE=1\n")
        self.write("pkg/defaults.env", "APP_LIMIT=20\n")
        self.write("pkg/main.py", "import os\nv = os.getenv('ACME_USED') or os.getenv('ACME_NEW')\n"
                   "other = ('APP_LIMIT', 'EXPLICIT_FOO', 'UNRELATED_VAR', 'retired_name')\n")
        report = self.scan("--env-prefix", "EXPLICIT_", "--legacy-pattern", "retired_\\w+")
        self.assertEqual(report["env_drift"]["unused"], ["ACME_STALE"])
        self.assertEqual(report["env_drift"]["undeclared"], ["ACME_NEW", "EXPLICIT_FOO"])
        self.assertNotIn("secret-value", json.dumps(report))
        self.assertEqual(report["legacy"][0]["line"], 3)
        self.assertEqual(self.scan()["legacy"], [])

    def test_markdown_links_and_templates(self):
        self.write("pkg/docs/ok.md", "")
        self.write("pkg/README.md", "[ok](docs/ok.md#one) [missing](docs/no.md)\n"
                   "[a](<path>/gone.md) [b]({{var}}/x.md) [c]($VAR/x) [d]({var}/x)\n"
                   "`docs/ok.md` `docs/absent.py` `docs/<path>.py` `{{var}}/x.md`\n"
                   "```md\n[example](missing.md)\n```\n`[x](y)` [web](https://example.com/x)\n")
        report = self.scan()
        self.assertEqual(report["broken_md_links"], [{"file": "pkg/README.md", "line": 1, "path": "docs/no.md"}])
        self.assertEqual(report["backtick_path_candidates"], [{"file": "pkg/README.md", "line": 3, "path": "docs/absent.py"}])
        self.assertEqual(report["orphan_markdown_candidates"], [])

    def test_strict_ty_override_coverage(self):
        self.write("pkg/main.py", "")
        self.write("pkg/sub/util.py", "")
        self.assertIsNone(self.scan()["python"]["strict_ty"])
        self.write("pyproject.toml", "[project]\nname='pkg'\n")
        self.assertIsNone(self.scan()["python"]["strict_ty"])
        self.write("pyproject.toml", "[[tool.ty.overrides]]\ninclude=['pkg/**/*.py']\nexclude=['pkg/__init__.py']\n"
                   "[tool.ty.overrides.rules]\nredundant-cast='error'\n"
                   "[[tool.ty.overrides]]\ninclude=['pkg/sub/**']\n[tool.ty.overrides.rules]\nredundant-cast='ignore'\n")
        self.assertEqual(self.scan()["python"]["strict_ty"]["covered"], ["pkg/main.py"])
        self.assertIsNone(self.scan("--exclude", "pyproject.toml")["python"]["strict_ty"])

    def test_excludes_apply_to_every_input_and_test_helper_search(self):
        self.write("pkg/vendor/bad.py", "syntax error!\n")
        self.write("pkg/vendor/docs.md", "[bad](gone.md)\n")
        self.write("pkg/sample.py", "def useful(): pass\n")
        self.write("tests/orphan.py", "label = 'orphan'\n")
        self.write("tests/shared.py", "from pkg.sample import useful\n")
        self.write("tests_more/test_old.py", "from tests import shared\n")
        self.write("tests/old/test_legacy.py", "from tests import orphan\n")
        report = self.scan("--tests", "tests", "--extra-scan", "tests_more", "--extra-scan", "pkg/vendor",
                           "--exclude", "pkg/vendor", "--exclude", "tests/old/**")
        self.assertEqual(report["python"]["orphan_helper_candidates"], ["tests/orphan.py"])
        self.assertEqual(len(report["tests"]), 2)
        self.assertEqual(report["python"]["modules"]["files"], 2)
        self.assertEqual(report["python"]["parse_errors"], [])
        self.assertEqual(report["python"]["unused_public_symbol_candidates"], [])
        self.assertEqual(report["broken_md_links"], [])

    def test_bare_exclusions_prune_nested_and_explicit_inputs(self):
        self.write("pkg/web/dist/bundle.js", "APP_OLD")
        self.write("pkg/api/vendor/lib/README.md", "[missing](broken.md)")
        self.write("pkg/api/src/app.ts", "APP_NEW")
        result = self.scan("--exclude", "dist", "--exclude", "vend*", "--tests", "pkg/api/vendor/lib",
                           "--extra-scan", "pkg/web/dist", "--env-prefix", "APP_")
        self.assertEqual(result["file_count"], 2)
        self.assertEqual(result["tests"] + result["callers"] + result["broken_md_links"], [])
        self.assertEqual(result["env_drift"]["undeclared"], ["APP_NEW"])

    def test_entrypoints_are_explicit_and_target_can_be_a_file(self):
        self.write("pkg/steps/start.py", "raise RuntimeError('do not run')\n")
        result = self.scan()
        self.assertIsNone(result["python"]["entrypoint_reachability"])
        self.assertNotIn("ceiling", self.markdown)
        self.assertNotIn("LOC", self.markdown)
        single = self.scan("--target", "pkg/steps/start.py", "--entrypoint", "pkg/steps/start.py")
        self.assertFalse(single.get("single_file_dirs"))
        self.assertEqual(single["inventory"], {".py": ["pkg/steps/start.py"]})
        self.assertEqual(single["python"]["entrypoint_reachability"], [])

    def test_whole_non_python_repo_and_overlapping_tests(self):
        (self.repo / "pkg/__init__.py").unlink()
        self.write("api/src/main.blood", "fn main() {}\n")
        self.write("web/app.ts", "const x = process.env.APP_MODE\n")
        self.write("test/main.rs", "// regression\n")
        self.write("check", "#!/bin/sh\nexit 0\n")
        self.write("README.md", "[missing](api/gone.md)\n")
        self.write("assets/logo", "a\0b")
        self.write("node_modules/tool.js", "ignored")
        self.write("pyproject.toml", "[invalid")
        self.write("vendor/other.rb", "ignored")
        (self.repo / "loop").symlink_to(self.repo)
        out = self.scratch / "scan.json"
        result = subprocess.run([sys.executable, "-EsB", SCAN, "--repo", self.repo, "--tests", "test",
                                 "--env-prefix", "APP_", "--exclude", "vendor", "--json-out", out],
                                capture_output=True, text=True, check=True)
        report = json.loads(out.read_text())
        self.assertIsNone(report["python"])
        self.assertEqual(report["file_count"], 7)
        self.assertEqual(report["tests"], ["test/main.rs"])
        self.assertEqual(report["skipped"], {"assets/logo": "binary"})
        self.assertEqual(report["inventory"][".blood"], ["api/src/main.blood"])
        self.assertEqual(report["inventory"]["script"], ["check"])
        self.assertEqual(report["env_drift"]["undeclared"], ["APP_MODE"])
        self.assertEqual(report["broken_md_links"][0]["path"], "api/gone.md")
        self.assertIn("web/app.ts", result.stdout)
        self.assertNotIn("Strict ty", result.stdout)

    def test_mixed_target_and_external_callers_stay_distinct(self):
        self.write("pkg/lib.rs", "fn run() {}\n")
        self.write("pkg/config.env", "APP_KEY=secret-value\n")
        self.write("tools/outside.js", "retired_name()")
        self.write("tests/scenario.ts", "test()")
        self.write("pkg/large.dat", "a" * (2**21 + 1))
        report = self.scan("--tests", "tests", "--extra-scan", "tools", "--legacy-pattern", "retired_")
        self.assertEqual(report["file_count"], 4)
        self.assertEqual(report["python"]["modules"]["files"], 1)
        self.assertEqual(report["tests"], ["tests/scenario.ts"])
        self.assertEqual(report["callers"], ["tools/outside.js"])
        self.assertEqual(report["skipped"]["pkg/large.dat"], "too large")
        self.assertNotIn("secret-value", json.dumps(report))
        self.assertEqual(report["legacy"], [])

    def test_report_does_not_replace_an_existing_file(self):
        source = self.write("pkg/live.py", "live")
        out = self.scratch / "scratch.md"
        out.hardlink_to(source)
        result = subprocess.run([sys.executable, "-EsB", SCAN, "--repo", self.repo, "--md-out", out],
                                capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(source.read_text(), "live")

    def test_reports_preserve_tracked_files_and_allow_ignored_scratch(self):
        subprocess.run(["git", "init", "-q", self.repo], check=True)
        source = self.write("pkg/config.json", "{}\n")
        self.write(".gitignore", "*.json\n")
        subprocess.run(["git", "-C", self.repo, "add", "-f", source], check=True)
        cmd = [sys.executable, "-EsB", SCAN, "--repo", self.repo, "--target", "pkg", "--json-out"]
        blocked = subprocess.run([*cmd, source], capture_output=True)
        self.assertNotEqual(blocked.returncode, 0)
        self.assertEqual(source.read_text(), "{}\n")
        fresh = self.repo / "new.md"
        self.assertNotEqual(subprocess.run([*cmd, fresh], capture_output=True).returncode, 0)
        self.assertFalse(fresh.exists())
        output = self.repo / "scratch" / "audit.json"
        subprocess.run([*cmd, output], stdout=subprocess.DEVNULL, check=True)
        self.assertEqual(json.loads(output.read_text())["target"], "pkg")


if __name__ == "__main__":
    unittest.main()
