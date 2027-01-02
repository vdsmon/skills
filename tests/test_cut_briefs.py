"""The brief cutter: what each brief holds, and every plan it refuses."""

import re
import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
CUT = ROOT / ".agents/skills/coordination/scripts/cut_briefs.py"
GUIDE = ROOT / ".agents/skills/coordination/plan.md"

PLAN = """\
# toy-kettle

## Principle

The kettle boils water and nothing else.

## What this is for

Tea for the office.

## Decisions

- The kettle is blue.

## The ladder

- Rung 1 Bench: one cup boiled on the bench.
- Rung 2 Office: a day in the office.

Done means: Rung 2.

## Work

### Work item 1 Heater (worker)

- For: the water
  gets hot.
- You own: `heater/`.
- Work, in order:
  1. Wire the coil.
- Done when: Rung 1: water reaches 100 C.

### Work item 2 Whistle (worker)

- You own: `whistle/`.
- For: someone hears it boil.
- Done when: Rung 1: it whistles.

### Work item 3 Assembly (holder)

- For: one kettle.
- Done when: Rung 2 passes.

## Every brief

- **No push.** Ever.
"""

BRIEF_1 = """\
- For: the water
  gets hot.

## What this is for

Tea for the office.

## Principle

The kettle boils water and nothing else.

### Work item 1 Heater (worker)

- You own: `heater/`.
- Work, in order:
  1. Wire the coil.
- Done when: Rung 1: water reaches 100 C.

## The ladder

- Rung 1 Bench: one cup boiled on the bench.
- Rung 2 Office: a day in the office.

Done means: Rung 2.

## Every brief

- **No push.** Ever.
"""


def without(plan, title):
    return re.sub(rf"## {title}\n.*?(?=^## |\Z)", "", plan, flags=re.M | re.S)


def with_ladder(plan, answer):
    return re.sub(r"(## The ladder\n\n).*?(\n## Work)", rf"\g<1>{answer}\n\2", plan, flags=re.S)


class CutBriefs(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.out = self.root / "briefs"

    def cut(self, text, plan="plan.md"):
        path = self.root / plan
        path.write_text(text, encoding="utf-8")
        run = subprocess.run([sys.executable, "-I", CUT, path], capture_output=True, text=True)
        self.assertEqual(path.read_text(encoding="utf-8"), text, "the plan was written to")
        return run

    def briefs(self):
        return sorted(p.name for p in self.out.iterdir())

    def test_one_brief_per_worker_item_in_order(self):
        run = self.cut(PLAN)
        self.assertEqual((run.returncode, run.stderr), (0, ""))
        self.assertEqual(self.briefs(), ["work-item-1.md", "work-item-2.md"])
        self.assertEqual(run.stdout.split(), [str(self.out / name) for name in self.briefs()])
        self.assertEqual((self.out / "work-item-1.md").read_text(), BRIEF_1)
        second = (self.out / "work-item-2.md").read_text()
        self.assertTrue(second.startswith("- For: someone hears it boil.\n\n"))
        self.assertEqual(second.count("someone hears"), 1)

    def test_stale_briefs_go_and_other_files_stay(self):
        self.out.mkdir()
        for name in ("work-item-9.md", "notes.md"):
            (self.out / name).write_text("old")
        self.cut(PLAN)
        self.assertEqual(self.briefs(), ["notes.md", "work-item-1.md", "work-item-2.md"])
        run = self.cut(PLAN.replace("(worker)", "(holder)"))
        self.assertEqual(run.returncode, 0)
        self.assertIn("no worker item", run.stdout)
        self.assertEqual(self.briefs(), ["notes.md"])

    def test_optional_parts(self):
        plan = with_ladder(without(PLAN, "What this is for"), "None, because `mise run test` exercises the consumer.")
        self.assertEqual(self.cut(plan.replace("Rung 1: ", "")).returncode, 0)
        brief = (self.out / "work-item-1.md").read_text()
        self.assertIn("gets hot.\n\n## Principle\n", brief)
        self.assertIn("\nNone, because `mise run test` exercises the consumer.\n", brief)

    def test_fenced_example_is_not_structure(self):
        fence = "```markdown\n- For: an example.\n## Work\n### Work item 9 Not an item (worker)\n```\n"
        run = self.cut(PLAN.replace("- You own: `heater/`.\n", "- You own: `heater/`.\n" + fence))
        self.assertEqual((run.returncode, run.stderr), (0, ""))
        self.assertEqual(self.briefs(), ["work-item-1.md", "work-item-2.md"])
        brief = (self.out / "work-item-1.md").read_text()
        self.assertTrue(brief.startswith("- For: the water\n"))
        self.assertIn(fence, brief)

    def test_refusals_name_the_reason_and_write_nothing(self):
        cases = {
            "no principle": (without(PLAN, "Principle"), "no '## Principle' section"),
            "no shared part": (without(PLAN, "Every brief"), "no '## Every brief' section"),
            "no ladder": (without(PLAN, "The ladder"), "no '## The ladder' section"),
            "no work": (without(PLAN, "Work"), "no '## Work' section"),
            "section twice": (PLAN + "\n## Decisions\n\n- Again.\n", f"line {len(PLAN.splitlines()) + 2}: second '## Decisions' section"),
            "unanswered ladder": (with_ladder(PLAN, "TBD"), "None, because <reason>."),
            "none without a reason": (with_ladder(PLAN, "None, because ."), "None, because <reason>."),
            "no Done means": (PLAN.replace("Done means: Rung 2.\n", ""), "Done means: Rung <n>."),
            "unknown Done means": (PLAN.replace("means: Rung 2", "means: Rung 5"), "Done means: Rung <n>."),
            "deciding rung unclaimed": (PLAN.replace("Rung 2 passes", "it stands"), "no work item's '- Done when:' names Rung 2"),
            "worker without a rung": (PLAN.replace("Rung 1: water", "water"), "Work item 1 Heater: '- Done when:' names no rung"),
            "old heading": (PLAN.replace("### Work item 1", "### Work 1"), "### Work item <n> <title> (worker)"),
            "no who": (PLAN.replace("Heater (worker)", "Heater"), "(worker)' or '(holder)'"),
            "unknown who": (PLAN.replace("Heater (worker)", "Heater (builder)"), "(worker)' or '(holder)'"),
            "item twice": (PLAN.replace("item 2 Whistle", "item 1 Whistle"), "Work item 1 twice"),
            "no For": (PLAN.replace("- For: someone hears it boil.\n", ""), "Work item 2 Whistle needs one '- For:'"),
            "empty For": (PLAN.replace("For: someone hears it boil.", "For:"), "Work item 2 Whistle needs one '- For:'"),
        }
        for name, (plan, reason) in cases.items():
            with self.subTest(name):
                self.assertNotEqual(plan, PLAN)
                run = self.cut(plan)
                self.assertEqual(run.returncode, 1)
                self.assertIn(reason, run.stderr)
                self.assertFalse(self.out.exists())

    def test_order_between_items(self):
        def plan(one, two, field="After"):
            return (PLAN.replace("- You own: `heater/`.\n", f"- You own: `heater/`.\n- {field}: {one}.\n")
                    .replace("- You own: `whistle/`.\n", f"- You own: `whistle/`.\n- {field}: {two}.\n"))

        self.assertEqual(self.cut(plan("nothing", "Work item 1")).returncode, 0)
        self.assertEqual(self.cut(plan("Work item 2", "Work item 1", "Runs with")).returncode, 0)
        self.assertEqual(self.briefs(), ["work-item-1.md", "work-item-2.md"])
        other = "which is not another item of this plan"
        for text, reason in (
            (plan("nothing", "Work item 1 and Work item 99"), f"Work item 2 Whistle: '- After:' names Work item 99, {other}"),
            (plan("Work item 1", "nothing"), f"Work item 1 Heater: '- After:' names Work item 1, {other}"),
            (plan("Work item 99", "nothing", "Runs with"), f"Work item 1 Heater: '- Runs with:' names Work item 99, {other}"),
            (plan("Work item 2", "Work item 1"), "wait in a circle: Work item 1 -> Work item 2 -> Work item 1"),
            (plan("Work item two", "Work item 1"), "Work item 1 Heater: '- After:' names no 'Work item <n>'"),
            (PLAN.replace("- You own: `whistle/`.\n", "- You own: `whistle/`.\n- After: Work item 1.\n- Runs with: Work item 1.\n"),
             "Work item 2 Whistle both waits for and runs with Work item 1"),
        ):
            with self.subTest(reason):
                run = self.cut(text)
                self.assertEqual(run.returncode, 1)
                self.assertEqual(run.stderr.count("\n"), 2, run.stderr)
                self.assertIn(reason, run.stderr)

    def test_a_delegated_plan_leaves_the_briefs_of_the_mission_alone(self):
        self.cut(PLAN)
        (self.root / "part").mkdir()
        self.cut(PLAN.replace("Heater", "Switch"), plan="part/plan.md")
        self.assertEqual((self.out / "work-item-1.md").read_text(), BRIEF_1)
        self.assertIn("Switch", (self.root / "part/briefs/work-item-1.md").read_text())

    def test_guide_template_cuts(self):
        template = re.search(r"^```\n(# <name>.*?)^```$", GUIDE.read_text(), re.M | re.S)[1]
        run = self.cut(template.replace("Rung <n>", "Rung 1").replace("<Work item n, or nothing>", "nothing"))
        self.assertEqual((run.returncode, run.stderr), (0, ""))
        self.assertEqual(self.briefs(), ["work-item-1.md"])


if __name__ == "__main__":
    unittest.main()
