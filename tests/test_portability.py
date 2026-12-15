import io
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory

from scripts.portability import classify, report, scan


class PortabilityTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.skill = self.root / "sample"
        self.skill.mkdir()
        self.file = self.skill / "SKILL.md"

    def header(self, extra="", description="Example"):
        self.file.write_text(f"---\nname: sample\ndescription: {description}\n{extra}\n---\nBody\n")
        return classify(self.skill)

    def test_standard_fields_and_nested_keys(self):
        self.assertEqual(self.header("allowed-tools: Read Write\nmetadata:\n  paths: docs"), ("portable", ""))

    def test_invalid_optional_fields(self):
        for field in ("metadata: docs", "license:\n  - MIT", "compatibility:", "allowed-tools:\n  read: true"):
            with self.subTest(field=field):
                self.assertEqual(self.header(field)[0], "invalid")

    def test_adaptation_is_in_memory_and_respects_description_limit(self):
        extra = 'argument-hint: "[file]"\nwhen_to_use: >-\n  On\n  demand'
        result = self.header(extra, "x" * 1014)
        self.assertEqual(result, ("adaptable", "argument-hint, when_to_use"))
        self.assertIn(extra, self.file.read_text())
        category, reason = self.header(extra, "x" * 1015)
        self.assertEqual(category, "harness-dependent")
        self.assertIn("1024", reason)

    def test_behavior_and_unknown_extensions_take_precedence(self):
        for field in ("disable-model-invocation: true", 'paths: "*.md"', "custom: yes"):
            with self.subTest(field=field):
                category, reason = self.header(f"argument-hint: file\n{field}")
                self.assertEqual(category, "harness-dependent")
                self.assertIn(field.split(":")[0], reason)

    def test_tool_list_alone_needs_a_harness(self):
        result = self.header("allowed-tools:\n  - Bash(git status *)")
        self.assertEqual(result, ("harness-dependent", "allowed-tools (list)"))

    def test_extensions_cannot_mask_invalid_headers(self):
        for header in ("name: wrong\ndescription: Example", "name: sample", "name: ["):
            with self.subTest(header=header):
                self.file.write_text(f"---\n{header}\ndisable-model-invocation: true\n---\n")
                self.assertEqual(classify(self.skill)[0], "invalid")

    def test_removed_skill_with_only_bytecode_is_ignored(self):
        self.header()
        cache = self.root / "removed/scripts/__pycache__"
        cache.mkdir(parents=True)
        (cache / "helper.pyc").touch()
        self.assertEqual(list(scan(self.root)), ["sample"])
        (cache.parent / "helper.py").touch()
        self.assertEqual(scan(self.root)["removed"][0], "invalid")

    def test_report_compares_counts_and_fails_only_for_invalid_skills(self):
        self.header()
        base = scan(self.root)
        self.header("paths: docs")
        output = io.StringIO()
        with redirect_stdout(output):
            self.assertFalse(report(scan(self.root), base))
            self.file.unlink()
            (self.skill / "notes.md").touch()
            self.assertTrue(report(scan(self.root)))
        self.assertIn("1/1 (+1 vs base)", output.getvalue())
        self.assertIn("0/1 (-1 vs base)", output.getvalue())
        self.assertIn("SKILL.md", output.getvalue())
        self.assertIn("sample", output.getvalue())
