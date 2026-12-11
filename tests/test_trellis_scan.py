import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCAN = Path(__file__).resolve().parents[1] / ".agents/skills/trellis-audit/scripts/trellis_scan.py"


class TrellisScanTest(unittest.TestCase):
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
        json_path = self.scratch / "audit.json"
        md_path = self.scratch / "audit.md"
        subprocess.run([sys.executable, SCAN, "--repo", self.repo, "--target", "pkg", *args,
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
        report = self.scan("--max-lines", "5")
        self.assertEqual(report["modules"]["files"], 4)
        self.assertEqual(report["modules"]["over_ceiling"], [{"file": "pkg/big.py", "lines": 6}])
        self.assertEqual([r["lines"] for r in report["modules"]["near_ceiling"]], [5, 4])
        self.assertEqual(report["single_file_dirs"], ["pkg/one/near.py"])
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
        report = self.scan()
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
        report = self.scan("--tests", "tests", "--extra-scan", "scripts")
        leaks = {item["file"]: item for item in report["entrypoint_reachability"]}
        unused = leaks["pkg/project_lib/unused.py"]
        self.assertEqual(unused["entrypoints"], [])
        self.assertEqual(unused["other_callers"], ["scripts/tool"])
        self.assertEqual(unused["test_callers"], ["tests/test_shared.py"])
        self.assertEqual(leaks["pkg/project_lib/utility.py"]["entrypoints"], ["steps/one"])
        self.assertNotIn("pkg/project_lib/common.py", leaks)
        self.assertEqual(len(report["duplicate_basenames"]["stage_check"]), 2)
        self.assertEqual(len(report["twin_stems"]["stagecheck"]), 3)
        self.assertEqual(report["unused_public_symbol_candidates"],
                         [{"file": "pkg/project_lib/unused.py", "symbol": "abandoned", "line": 1}])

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
        self.assertEqual(self.scan()["strict_ty"]["total"], 3)
        self.write("pyproject.toml", "[project]\nname='pkg'\n")
        self.assertEqual(self.scan()["strict_ty"]["covered"], [])
        self.write("pyproject.toml", "[[tool.ty.overrides]]\ninclude=['pkg/**/*.py']\nexclude=['pkg/__init__.py']\n"
                   "[tool.ty.overrides.rules]\nredundant-cast='error'\n"
                   "[[tool.ty.overrides]]\ninclude=['pkg/sub/**']\n[tool.ty.overrides.rules]\nredundant-cast='ignore'\n")
        self.assertEqual(self.scan()["strict_ty"]["covered"], ["pkg/main.py"])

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
        self.assertEqual(report["tests"]["orphan_helper_candidates"], ["tests/orphan.py"])
        self.assertEqual(report["tests"]["files"], 2)
        self.assertEqual(report["modules"]["files"], 2)
        self.assertEqual(report["parse_errors"], [])
        self.assertEqual(report["unused_public_symbol_candidates"], [])
        self.assertEqual(report["broken_md_links"], [])

    def test_reports_preserve_tracked_files_and_allow_ignored_scratch(self):
        subprocess.run(["git", "init", "-q", self.repo], check=True)
        source = self.write("pkg/config.json", "{}\n")
        self.write(".gitignore", "*.json\n")
        subprocess.run(["git", "-C", self.repo, "add", "-f", source], check=True)
        cmd = [sys.executable, SCAN, "--repo", self.repo, "--target", "pkg", "--json-out"]
        blocked = subprocess.run([*cmd, source], capture_output=True)
        self.assertNotEqual(blocked.returncode, 0)
        self.assertEqual(source.read_text(), "{}\n")
        output = self.repo / "scratch" / "audit.json"
        subprocess.run([*cmd, output], stdout=subprocess.DEVNULL, check=True)
        self.assertEqual(json.loads(output.read_text())["target"], "pkg")


if __name__ == "__main__":
    unittest.main()
