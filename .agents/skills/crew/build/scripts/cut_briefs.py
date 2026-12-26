#!/usr/bin/env python3
"""Cut one brief per worker work item out of a plan file.

Usage: cut_briefs.py <plan.md> <out-dir>

Each brief is the plan's own lines, in this order: the item's For field, the
## What this is for section when the plan has one, the ## Principle section, the
item's heading and the rest of its body, the ## The ladder section, then the
## Every brief section. Nothing is re-rendered. Briefs land in
<out-dir>/work-item-<n>.md; stale work-item-*.md files there are removed, so the
dir always matches the plan.

Exits 0 when it wrote briefs or when the plan has no worker item (it says so),
1 on a plan it cannot cut (it names every reason and writes nothing), 2 on bad usage.
"""
import re
import sys
from graphlib import CycleError, TopologicalSorter
from pathlib import Path

REQUIRED = ("Principle", "The ladder", "Work", "Every brief")
FENCE_RE = re.compile(r"^\s*(```|~~~)")
ITEM_RE = re.compile(r"^### Work item (\d+)\s+(.*?)\s*\((worker|holder)\)\s*$")
FIELD_RE = re.compile(r"^- ([A-Z][^:]*?):\s*(.*)$")
RUNG_RE = re.compile(r"^[-*+]\s+Rung\s+(\d+)\b")
RUNG_REF_RE = re.compile(r"\bRung (\d+)\b")
DONE_RE = re.compile(r"^Done means:\s*Rung\s+(\d+)\.?\s*$")
ITEM_REF_RE = re.compile(r"\bWork item (\d+)\b")
NONE_RE = re.compile(r"^None, because\s+.*\w.*$")


class PlanError(Exception):
    """A plan the cutter will not cut, with every reason."""

    def __init__(self, reasons):
        super().__init__("; ".join(reasons))
        self.reasons = reasons


def trim(block):
    while block and not block[-1].strip():
        block = block[:-1]
    return block


def unfenced(lines, start, end):
    """(index, line) of each line in the range that is outside a code fence."""
    fenced = False
    for i in range(start, end):
        if FENCE_RE.match(lines[i]):
            fenced = not fenced
        elif not fenced:
            yield i, lines[i]


def spans(starts, end):
    """(start, end) of each block, given where each one starts."""
    return list(zip(starts, [*starts[1:], end]))


def read_sections(lines, problems):
    """{title: (start, end)} of the plan's ## sections."""
    out = {}
    for start, end in spans([i for i, l in unfenced(lines, 0, len(lines)) if l.startswith("## ")], len(lines)):
        title = lines[start][3:].strip()
        if title in out:
            problems.append(f"line {start + 1}: second '## {title}' section")
        else:
            out[title] = (start, end)
    problems += [f"no '## {need}' section" for need in REQUIRED if need not in out]
    return out


def read_ladder(lines, span, problems):
    """(the rung numbers, the rung "Done means" names); no rungs for a ladder of none."""
    body = [l.rstrip() for _, l in unfenced(lines, span[0] + 1, span[1]) if l.strip()]
    if len(body) == 1 and NONE_RE.match(body[0]):
        return set(), None
    rungs = [int(m[1]) for m in map(RUNG_RE.match, body) if m]
    dones = [int(m[1]) for m in map(DONE_RE.match, body) if m]
    if not rungs:
        problems.append("'## The ladder' has no '- Rung <n> <name>' item and is not the one line 'None, because <reason>.'")
    elif len(set(rungs)) != len(rungs):
        problems.append("'## The ladder' has the same rung twice")
    elif len(dones) != 1 or dones[0] not in rungs:
        problems.append("'## The ladder' needs one line 'Done means: Rung <n>.' naming one of its rungs")
    else:
        return set(rungs), dones[0]
    return set(rungs), None


def read_items(lines, span, problems):
    """Each work item as {n, label, worker, start, end, fields: {name: [(start, end, text)]}}."""
    items = []
    for start, end in spans([i for i, l in unfenced(lines, *span) if l.startswith("### ")], span[1]):
        m = ITEM_RE.match(lines[start])
        if not m:
            problems.append(f"line {start + 1}: the heading '{lines[start].strip()}' is not '### Work item <n> <title> (worker)' or '(holder)'")
            continue
        fields = {}
        for a, b in spans([i for i, l in unfenced(lines, start + 1, end) if l.startswith("- ")], end):
            if field := FIELD_RE.match(lines[a]):
                text = " ".join([field[2], *(l.strip() for l in lines[a + 1:b])]).strip()
                fields.setdefault(field[1], []).append((a, b, text))
        items.append({"n": int(m[1]), "label": f"Work item {m[1]} {m[2]}", "worker": m[3] == "worker",
                      "start": start, "end": end, "fields": fields})
    if not items and not problems:
        problems.append("'## Work' has no '### Work item <n> <title> (worker)' or '(holder)'")
    return items


def check_items(items, rungs, done, problems):
    numbers = [it["n"] for it in items]
    problems += [f"'## Work' has Work item {n} twice" for n in sorted(set(numbers)) if numbers.count(n) > 1]
    named = set()
    for it in items:
        fors = it["fields"].get("For", [])
        if len(fors) != 1 or not fors[0][2]:
            problems.append(f"{it['label']} needs one '- For:' field that says what it is for")
        whens = {int(n) for _, _, text in it["fields"].get("Done when", []) for n in RUNG_REF_RE.findall(text)}
        named |= whens
        if it["worker"] and rungs and not whens & rungs:
            problems.append(f"{it['label']}: '- Done when:' names no rung of the ladder")
    check_order(items, problems)
    if done is not None and done not in named:
        problems.append(f"'Done means: Rung {done}.' but no work item's '- Done when:' names Rung {done}")


def check_order(items, problems):
    """Items wait on and run with other items of the plan, and none waits on itself through others."""
    numbers = {it["n"] for it in items}
    after = {}
    for it in items:
        seen = {}
        for field in ("After", "Runs with"):
            values = [text for _, _, text in it["fields"].get(field, [])]
            refs = {int(n) for text in values for n in ITEM_REF_RE.findall(text)}
            for text in values:
                if not ITEM_REF_RE.search(text) and text.strip().rstrip(".").lower() not in ("", "nothing", "none"):
                    problems.append(f"{it['label']}: '- {field}:' names no 'Work item <n>' and is not 'nothing'")
            others = refs & (numbers - {it["n"]})
            problems += [f"{it['label']}: '- {field}:' names Work item {n}, which is not another item of this plan"
                         for n in sorted(refs - others)]
            seen[field] = others
            if field == "After":
                after.setdefault(it["n"], set()).update(others)
        problems += [f"{it['label']} both waits for and runs with Work item {n}"
                     for n in sorted(seen["After"] & seen["Runs with"])]
    try:
        TopologicalSorter(after).prepare()
    except CycleError as error:
        # graphlib lists each item before the one that waits on it.
        circle = " -> ".join(f"Work item {n}" for n in reversed(error.args[1]))
        problems.append(f"'- After:' fields wait in a circle: {circle}")


def cut(plan_text):
    """Return [(n, brief text)] for every worker item; raise PlanError on a bad plan."""
    lines, problems = plan_text.splitlines(), []
    sections = read_sections(lines, problems)
    rungs, done = read_ladder(lines, sections["The ladder"], problems) if "The ladder" in sections else (set(), None)
    items = read_items(lines, sections["Work"], problems) if "Work" in sections else []
    check_items(items, rungs, done, problems)
    if problems:
        raise PlanError(problems)

    def section(title):
        return trim(lines[slice(*sections[title])]) if title in sections else []

    briefs = []
    for it in items:
        if not it["worker"]:
            continue
        a, b, _ = it["fields"]["For"][0]
        body = [lines[it["start"]], *trim(lines[it["start"] + 1:a] + lines[b:it["end"]])]
        parts = [trim(lines[a:b]), section("What this is for"), section("Principle"), body, section("The ladder"), section("Every brief")]
        briefs.append((it["n"], "\n\n".join("\n".join(p).strip("\n") for p in parts if p) + "\n"))
    return briefs


def main(argv):
    if len(argv) != 3:
        print("usage: cut_briefs.py <plan.md> <out-dir>", file=sys.stderr)
        return 2
    plan, out = Path(argv[1]).resolve(), Path(argv[2]).resolve()
    try:
        briefs = cut(plan.read_text(encoding="utf-8"))
    except OSError as e:
        print(f"cut_briefs: cannot read {plan}: {e.strerror}", file=sys.stderr)
        return 1
    except PlanError as e:
        for reason in e.reasons:
            print(f"cut_briefs: {plan}: {reason}", file=sys.stderr)
        print("cut_briefs: no brief written", file=sys.stderr)
        return 1
    targets = {out / f"work-item-{n}.md": text for n, text in briefs}
    if plan in targets:
        print(f"cut_briefs: a brief would overwrite the plan {plan}; no brief written", file=sys.stderr)
        return 1
    out.mkdir(parents=True, exist_ok=True)
    for old in out.glob("work-item-*.md"):
        if old not in targets and old != plan:
            old.unlink()
    if not briefs:
        print(f"no worker item in {plan}; no brief written")
        return 0
    for target, text in targets.items():
        target.write_text(text, encoding="utf-8")
        print(target)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
