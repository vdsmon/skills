#!/usr/bin/env python3
"""Keep a plan file's first lines and Progress section, and read where every plan stands.

Usage:
  plans.py hold <plan.md>              (takes it over when another session holds it)
  plans.py phase <plan.md> <grilling|awaiting approval|building> [sentence...]
  plans.py wait <plan.md> <who or what>: <what for>
  plans.py go <plan.md>
  plans.py run <plan.md> <run id>      (the Orca Run its workers are in, so a successor can run-use it)
  plans.py progress <plan.md>          (again after work items are added to or taken out of the plan)
  plans.py item <plan.md> <n> <not started|under way|done> [note...]
  plans.py close <plan.md> <done|dropped> <sentence...>
  plans.py chief                       (run by a session as it takes the chief's role)
  plans.py report [--all] [--json]     (--all: every repository's plans; --json: for programs, shape version 1)
  plans.py badge <session id> [<transcript.jsonl>]
  plans.py turn-end                    (a Stop hook's input on stdin)
  plans.py migrate [--dry-run]         (once: finished plans and the feedback ledger to their new home)

The session is named anywhere on the line: --agent <claude|codex|antigravity> takes its id from that
agent's variable ($CLAUDE_CODE_SESSION_ID, $CODEX_THREAD_ID, $ANTIGRAVITY_CONVERSATION_ID), and
--session <agent> <id> gives both. Without either, no session is named. Plans are
<plans>/<name>/plan.md, <plans> being $CREW_PLANS or ~/.agents/plans. Plans in the old folder,
~/.claude/plans, are read too: a plan under way stays there until it is done or handed over.

A plan file's first lines sit between its "# " title and its first "## " heading: Phase,
Waiting on, Repository, Held by, Run, Page. Held by is "<agent> <id>"; a bare id, as plans held before
other agents could hold one have, is a Claude session's. In a plan file the script writes those lines
and the "## Progress" section and nothing else. After every write it derives each touched session's held-name
file, ~/.claude/.cc-autotitle/held/<session id>, from the plan files as they now stand; only a
Claude session has one, since cc-autotitle names Claude Code sessions.

chief writes the session's marker, <crew home>/chiefs/<agent>-<id>, <crew home> being $CREW_HOME or
~/.agents/.crew, so each agent's hooks can tell a chief's session apart whether or not it holds a plan.

report and badge only read: a file they cannot read is listed as not readable, never fatal,
and the only program they start is git (report alone).

Exits 0 on success, 1 on a refusal, 2 on bad usage or a file that cannot be read or written.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import watch  # noqa: E402  the crew's watches, which the Stop hook and the badge read

PHASES = ("grilling", "awaiting approval", "building", "done", "dropped")
OPEN_PHASES = ("grilling", "awaiting approval", "building")
STATES = ("not started", "under way", "done")
KEYS = ("Phase", "Waiting on", "Repository", "Held by", "Run", "Page")
KEY_RE = re.compile(r"^(" + "|".join(KEYS) + r"):[ \t]*(.*?)\s*$")
RUN_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]*$")
PHASE_RE = re.compile(r"^(" + "|".join(PHASES) + r")(?:\.(?:\s+(.*))?)?$")
FENCE_RE = re.compile(r"^\s*(```|~~~)")
HEADING_RE = re.compile(r"^### Work item (\d+)\b")
ITEM_RE = re.compile(r"^- Work item (\d+):\s*(.*?)\s*$")
STATE_RE = re.compile(r"^(" + "|".join(STATES) + r")(?:\.(?:\s+(.*))?)?$")
NAME_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
NAME_MAX = 40
NAME_RULE = f"a plan's name is its folder name: kebab-case (lowercase letters, digits and hyphens), at most {NAME_MAX} characters"
SESSION_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9-]*$")
# Each agent that can hold a plan, and the variable its sessions carry their id in. A session started from
# another agent's shell inherits that agent's variable as well as its own, so the caller names its agent.
AGENTS = {"claude": "CLAUDE_CODE_SESSION_ID", "codex": "CODEX_THREAD_ID", "antigravity": "ANTIGRAVITY_CONVERSATION_ID"}
NAMING = "--agent <claude|codex|antigravity> with that agent's variable set, or --session <agent> <id>"
PROGRESS = "## Progress"


class Refused(Exception):
    """A command that will not run, with every reason."""

    def __init__(self, *reasons):
        super().__init__("; ".join(reasons))
        self.reasons = reasons


class Unusable(Exception):
    """A file that cannot be read or written, or bad usage."""


def plans_root():
    return Path(os.environ.get("CREW_PLANS") or str(Path.home() / ".agents" / "plans")).expanduser()


def old_plans_root():
    return Path.home() / ".claude" / "plans"


def plans_roots():
    """The folders plans are read from: the plans home, then the old folder unless it is the same one."""
    new, old = plans_root(), old_plans_root()
    return [new] if os.path.realpath(new) == os.path.realpath(old) else [new, old]


def in_old_folder(path):
    """Whether a plan file sits in the old folder, when that is not also the plans home."""
    old = os.path.realpath(old_plans_root())
    return old != os.path.realpath(plans_root()) and os.path.realpath(Path(path).parent.parent) == old


def crew_home():
    """The crew's own state beside the plans: the feedback ledger, the chiefs' markers, the badge's turn records."""
    return Path(os.environ.get("CREW_HOME") or str(Path.home() / ".agents" / ".crew")).expanduser()


def held_dir():
    return Path.home() / ".claude" / ".cc-autotitle" / "held"


def valid_name(name):
    return len(name) <= NAME_MAX and NAME_RE.match(name) is not None


def valid_session(sid):
    return bool(sid) and SESSION_RE.match(sid) is not None


def holder(agent, sid):
    """A session that can hold a plan, as (agent, id), or None when either part does not fit."""
    return (agent, sid) if agent in AGENTS and valid_session(sid) else None


def parse_holder(value):
    """A Held by value as (agent, id), or None; a bare id is a Claude session's."""
    words = (value or "").split()
    if len(words) == 1:
        words.insert(0, "claude")
    return holder(*words) if len(words) == 2 else None


def shown(h):
    return f"{h[0]} {h[1]}"


def repository(cwd=None):
    """The main checkout's folder for cwd, or cwd outside git.

    It is the first worktree git lists: the same from every worktree of a repository. For a
    submodule git lists its own git folder there, which is not where its files are but is its
    alone, where the parent of git's common dir would be shared by its siblings.
    """
    cwd = cwd or os.getcwd()
    try:
        out = subprocess.run(
            ["git", "worktree", "list", "--porcelain"],
            cwd=cwd, capture_output=True, text=True, timeout=10,
        )
        if out.returncode == 0:
            for line in out.stdout.splitlines():
                if line.startswith("worktree "):
                    return os.path.realpath(line[len("worktree "):])
    except (OSError, subprocess.SubprocessError):
        pass
    return os.path.realpath(cwd)


def headings(lines, level):
    """(index, text) of each heading of exactly this level, outside code fences."""
    out, fenced, mark = [], False, "#" * level + " "
    for i, line in enumerate(lines):
        if FENCE_RE.match(line):
            fenced = not fenced
        elif not fenced and line.startswith(mark):
            out.append((i, line[len(mark):].strip()))
    return out


def sections(lines):
    """A plan file's "## " sections, the one reader of them that the crew's scripts share.

    Returns ({title: (heading index, end index)}, [(index, title) of each title met a second time]);
    the span is the first section of that title.
    """
    hs = headings(lines, 2)
    spans, twice = {}, []
    for k, (i, text) in enumerate(hs):
        end = hs[k + 1][0] if k + 1 < len(hs) else len(lines)
        if text in spans:
            twice.append((i, text))
        else:
            spans[text] = (i, end)
    return spans, twice


# -- a plan file's work items and ladder -------------------------------------------
# One reader, with the checks on them, shared by page.py and cut_briefs.py, so that a plan file
# passes or fails the same checks in both. report and badge never use it: they run at every
# session start and every refresh of the status line, and stay as cheap as reading first lines.

WORK_ITEM_RE = re.compile(r"^### Work item (\d+)\s+(.*?)\s*\(([^()]*)\)\s*$")
FIELD_RE = re.compile(r"^- ([A-Z][^:\n]*?):\s*(.*)$")
TOP_ITEM_RE = re.compile(r"^[-*+]\s+")
RUNG_RE = re.compile(r"^[-*+]\s+Rung\s+(\d+)\s+(.*)$")
FACTS = ("Runs", "Mocks or skips", "Cannot tell", "Time and cost", "Built by")
FACT_RE = re.compile(r"^[-*+]\s+(%s):\s*(.*)$" % "|".join(FACTS))
DONE_RE = re.compile(r"^Done means:\s*Rung\s+(\d+)\.?\s*$")
REF_RE = re.compile(r"\bWork item (\d+)\b")
LADDER_ANSWER = "add the section above '## Work', with its rungs, or the one line 'None, because <reason>.'"


def indent(line):
    return len(line) - len(line.lstrip(" "))


def dedent(lines):
    cut = min((indent(l) for l in lines if l.strip()), default=0)
    return [l[cut:] for l in lines]


def chunks(lines):
    """Split lines into ("item", lines) for each top-level list item and ("text", lines) between."""
    out = []
    for line in lines:
        if TOP_ITEM_RE.match(line):
            out.append(["item", [line]])
        elif out and out[-1][0] == "item" and (
            indent(line) > 0 or (line.strip() and out[-1][1][-1].strip()) or not line.strip()
        ):
            out[-1][1].append(line)
        elif out and out[-1][0] == "text":
            out[-1][1].append(line)
        else:
            out.append(["text", [line]])
    return [(kind, ls) for kind, ls in out]


def item_text(lines):
    """A top-level list item's text on one line, without its marker."""
    return TOP_ITEM_RE.sub("", " ".join(l.strip() for l in lines if l.strip()), count=1)


class Reading:
    """A plan file's work items and its ladder, read once, with every problem found in them.

    items: [{n, title, who, start, end, fields: [(name, first index, end index)], for, after,
    with, done_when, level}], line indexes into the lines given, fields outside code fences.
    rungs: {n: (name, {label: text})}; done: the rung "Done means" names; none: the one line
    "None, because <reason>." when the ladder has no rungs; above and ladder_text: the section's
    other list items and its text, for the page.
    """

    def __init__(self, lines):
        self.lines, self.problems = lines, []
        self.items, self.intro = [], []
        self.rungs, self.done, self.none, self.above, self.ladder_text = {}, None, None, [], []
        spans, _ = sections(lines)
        self._ladder(spans.get("The ladder"))
        self._work(spans.get("Work"))
        self._links()

    # -- the ladder --

    def _ladder(self, span):
        body = self.lines[span[0] + 1:span[1]] if span else []
        filled = [l.strip() for l in body if l.strip()]
        if not filled:
            self.problems.append(f"no answer under '## The ladder': {LADDER_ANSWER}")
            return
        if len(filled) == 1 and filled[0].startswith("None, because"):
            if not filled[0][len("None, because"):].strip(" ."):
                self.problems.append("'## The ladder' says 'None, because' and gives no reason")
            self.none = filled[0]
            return
        dones = [int(m.group(1)) for m in (DONE_RE.match(l) for l in filled) if m]
        if len(dones) > 1:
            self.problems.append("'## The ladder' has more than one 'Done means:' line")
        self.done = dones[-1] if dones else None
        refused = False
        for kind, ls in chunks([l for l in body if not DONE_RE.match(l.strip())]):
            if kind == "text":
                self.ladder_text.extend(ls)
            elif not RUNG_RE.match(ls[0].strip()):
                self.above.append(item_text(ls))
            else:
                found = self._rung(ls)
                if found is None:
                    refused = True
                elif found[0] in self.rungs:
                    self.problems.append(f"'## The ladder' has Rung {found[0]} twice")
                else:
                    self.rungs[found[0]] = found[1:]
        if not self.rungs:
            if not refused:
                self.problems.append("'## The ladder' has no '- Rung <n> <name>' item and is not the one line 'None, because <reason>.'")
        elif self.done is None:
            self.problems.append("'## The ladder' has no line 'Done means: Rung <n>.'")
        elif self.done not in self.rungs:
            self.problems.append(f"'## The ladder': 'Done means: Rung {self.done}.' names a rung the ladder does not have")

    def _rung(self, ls):
        """(n, name, {label: text}) of one "- Rung <n> <name>" item and its labelled sub-items, or None."""
        m = RUNG_RE.match(ls[0].strip())
        n, name = int(m.group(1)), m.group(2).strip().rstrip(":").strip()
        subs = [(kind, " ".join(l.strip() for l in sub if l.strip())) for kind, sub in chunks(dedent(ls[1:]))]
        subs = [(kind, text) for kind, text in subs if text]
        if not subs and ": " in name:  # a name may hold a colon; with no sub-item under it, it is the older shape
            self.problems.append(f"Rung {n} gives its facts in one line: give each as a sub-item under '- Rung {n} <name>', starting {', '.join(FACTS[:4])} or {FACTS[4]}, then ':'")
            return None
        facts = {}
        for kind, text in subs:
            f = FACT_RE.match(text) if kind == "item" else None
            if not f:
                self.problems.append(f"Rung {n}: '{text}' is not a sub-item starting {', '.join(FACTS)}, then ':'")
            elif f.group(1) in facts:
                self.problems.append(f"Rung {n} has '{f.group(1)}:' twice")
            elif not f.group(2).strip():
                self.problems.append(f"Rung {n}: '{f.group(1)}:' is empty")
            else:
                facts[f.group(1)] = f.group(2).strip()
        self.problems += [f"Rung {n} has no '{label}:' sub-item" for label in FACTS[:4] if label not in facts]
        return n, name, facts

    # -- the work items --

    def _work(self, span):
        if span is None:
            self.problems.append("no '## Work' section")
            return
        a, b = span
        hs = [(a + 1 + i, t) for i, t in headings(self.lines[a + 1:b], 3)]
        self.intro = self.lines[a + 1:hs[0][0] if hs else b]
        for k, (i, _) in enumerate(hs):
            m = WORK_ITEM_RE.match(self.lines[i])
            if not m:
                self.problems.append(f"line {i + 1}: the heading '{self.lines[i].strip()}' is not '### Work item <n> <title> (<who>)'")
                continue
            end = hs[k + 1][0] if k + 1 < len(hs) else b
            self.items.append({"n": int(m.group(1)), "title": m.group(2), "who": m.group(3).strip(),
                               "start": i, "end": end, "fields": self._fields(i + 1, end)})
        if not self.items and not hs:
            self.problems.append("'## Work' has no '### Work item <n> <title> (<who>)'")
        numbers = [it["n"] for it in self.items]
        for n in sorted({n for n in numbers if numbers.count(n) > 1}):
            self.problems.append(f"'## Work' has Work item {n} twice")
        for it in self.items:
            self._item(it)

    def _fields(self, start, end):
        """[(name, first index, end index)] of an item's "- Name:" fields outside code fences.

        A field runs to the next top-level "- " line outside a fence, its trailing blank lines left out.
        """
        out, fenced = [], False
        for j in range(start, end):
            line = self.lines[j]
            if FENCE_RE.match(line):
                fenced = not fenced
                continue
            if fenced or not line.startswith("- "):
                continue
            if out and out[-1][2] is None:
                out[-1][2] = j
            m = FIELD_RE.match(line)
            if m:
                out.append([m.group(1).strip(), j, None])
        if out and out[-1][2] is None:
            out[-1][2] = end
        for f in out:
            while f[2] > f[1] + 1 and not self.lines[f[2] - 1].strip():
                f[2] -= 1
        return [tuple(f) for f in out]

    def value(self, it, name):
        """[text of each field of this name] in the item, each on one line without its label."""
        out = []
        for field, s, e in it["fields"]:
            if field == name:
                first = FIELD_RE.match(self.lines[s]).group(2)
                out.append(" ".join([first] + [l.strip() for l in self.lines[s + 1:e] if l.strip()]).strip())
        return out

    def _item(self, it):
        label = f"Work item {it['n']} {it['title']}"
        fors = self.value(it, "For")
        if len(fors) != 1:
            self.problems.append(f"{label} has no '- For:' field" if not fors else f"{label} has {len(fors)} '- For:' fields, not one")
        elif not fors[0]:
            self.problems.append(f"{label}: '- For:' is empty")
        it["for"] = fors[0] if fors else ""
        after = self.value(it, "After")
        if not after:
            self.problems.append(f"{label} has no '- After:' field (the work items it waits on, or 'nothing')")
        it["after"] = sorted({int(x) for x in REF_RE.findall(" ".join(after))})
        if after and not it["after"] and not re.match(r"^(nothing|none)\b", after[0], re.I):
            self.problems.append(f"{label}: '- After:' names no 'Work item <n>' and is not 'nothing'")
        it["with"] = sorted({int(x) for x in REF_RE.findall(" ".join(self.value(it, "Runs with")))})
        it["done_when"] = {int(x) for x in re.findall(r"\bRung (\d+)\b", " ".join(self.value(it, "Done when")))}

    def _links(self):
        """What holds between items, and between the work and the ladder."""
        by_n = {it["n"]: it for it in self.items}
        for it in self.items:
            label = f"Work item {it['n']} {it['title']}"
            for field, refs in (("After", it["after"]), ("Runs with", it["with"])):
                for r in refs:
                    if r not in by_n or r == it["n"]:
                        self.problems.append(f"{label}: '- {field}:' names Work item {r}, which is not another item of this plan")
            for r in sorted(set(it["after"]) & set(it["with"])):
                self.problems.append(f"{label} both waits on and runs with Work item {r}: an item that waits on another does not run beside it")
            if self.rungs and it["who"].lower() == "builder" and not it["done_when"] & set(self.rungs):
                self.problems.append(f"{label}: '- Done when:' names no rung of the ladder; say which rung this builder must pass")
        if self.done in self.rungs and self.items and not any(self.done in it["done_when"] for it in self.items):
            self.problems.append(f"'Done means: Rung {self.done}.' but no work item's '- Done when:' names Rung {self.done}: name it in the item that runs it, so the plan cannot close before that rung ran")

        level = {}

        def depth(n, seen):
            if n not in level:
                if n in seen:
                    raise ValueError(n)
                deps = [d for d in by_n[n]["after"] if d in by_n and d != n]
                level[n] = 1 + max((depth(d, seen | {n}) for d in deps), default=-1)
            return level[n]

        try:
            for n in by_n:
                by_n[n]["level"] = depth(n, set())
        except ValueError as loop:
            self.problems.append(f"'- After:' fields wait in a circle through Work item {loop.args[0]}")


class Plan:
    """One plan file as lines; reads its first lines and Progress section, writes only those."""

    def __init__(self, path):
        self.path = Path(path)
        self.name = self.path.resolve().parent.name if self.path.name == "plan.md" else self.path.stem
        self.text = self.path.read_text(encoding="utf-8")  # OSError, UnicodeDecodeError: the caller's
        self.lines = self.text.split("\n")

    # -- structure -------------------------------------------------------------

    def _unfenced(self):
        """Yield (index, line) of every line outside code fences."""
        fenced = False
        for i, line in enumerate(self.lines):
            if FENCE_RE.match(line):
                fenced = not fenced
                continue
            if not fenced:
                yield i, line

    def _head(self):
        """(title index, end index) of the first lines' region, or None without a title."""
        title = None
        for i, line in self._unfenced():
            if title is None:
                if line.startswith("# "):
                    title = i
            elif line.startswith("## "):
                return title, i
        return None if title is None else (title, len(self.lines))

    def _keys(self):
        """{key: (index, value)} for the first occurrence of each first-line key."""
        head, out = self._head(), {}
        if head is None:
            return out
        for i in range(head[0] + 1, head[1]):
            m = KEY_RE.match(self.lines[i])
            if m and m.group(1) not in out:
                out[m.group(1)] = (i, m.group(2))
        return out

    def first(self, key):
        hit = self._keys().get(key)
        return None if hit is None else hit[1]

    def _section(self, title):
        """(heading index, end index) of a "## <title>" section outside fences, or None."""
        return sections(self.lines)[0].get(title[3:].strip())

    # -- reading ---------------------------------------------------------------

    def phase(self):
        """(phase, sentence) or None when the Phase line is missing or not one of the five."""
        value = self.first("Phase")
        m = PHASE_RE.match(value) if value is not None else None
        return None if m is None else (m.group(1), m.group(2) or "")

    def waiting(self):
        """(who, what for) or None."""
        value = self.first("Waiting on")
        if not value:
            return None
        who, _, what = value.partition(":")
        return who.strip(), what.strip()

    def held_by(self):
        """(agent, id) of the session that holds the plan, or None."""
        return parse_holder(self.first("Held by"))

    def work_items(self):
        """Work item numbers from the "### Work item <n>" headings, in order, once each."""
        seen = []
        for _, line in self._unfenced():
            m = HEADING_RE.match(line)
            if m and int(m.group(1)) not in seen:
                seen.append(int(m.group(1)))
        return seen

    def progress(self):
        """[(index, n, state or None, note)] of the Progress section's item lines, or None without one."""
        sec = self._section(PROGRESS)
        if sec is None:
            return None
        out = []
        for i in range(sec[0] + 1, sec[1]):
            m = ITEM_RE.match(self.lines[i])
            if m:
                s = STATE_RE.match(m.group(2))
                out.append((i, int(m.group(1)), s.group(1) if s else None, (s.group(2) or "") if s else m.group(2)))
        return out

    def counts(self):
        """(done, total) from the Progress section, or None when it has no item lines."""
        items = self.progress()
        if not items:
            return None
        return sum(1 for _, _, state, _ in items if state == "done"), len(items)

    # -- writing ---------------------------------------------------------------

    def set_first(self, key, value):
        line = f"{key}: {value}".rstrip()
        keys = self._keys()
        if key in keys:
            self.lines[keys[key][0]] = line
            return
        head = self._head()
        if head is None:
            raise Unusable(f"{self.path} has no '# ' title, so it has no first lines")
        title, end = head
        if keys:
            pos = max(i for i, _ in keys.values()) + 1
            new = [line, ""] if pos < len(self.lines) and self.lines[pos].startswith("## ") else [line]
        else:
            pos = title + 1
            while pos < end and not self.lines[pos].strip():
                pos += 1
            # Right under the title, keep the blank line after it; with nothing but blanks before the
            # first section, keep one before that section's heading.
            new = ([""] if pos == title + 1 else []) + [line] + ([""] if pos == end else [])
        self.lines[pos:pos] = new

    def drop_first(self, key):
        keys = self._keys()
        if key in keys:
            del self.lines[keys[key][0]]

    def fill_progress(self):
        """Make the Progress section mirror the work item headings; return (numbers added, numbers removed)."""
        numbers = self.work_items()
        if not numbers:
            raise Refused('the file has no "### Work item <n>" heading')
        if self._section(PROGRESS) is None:
            self._add_progress_section()
        have = {n: i for i, n, _, _ in self.progress()}
        added = []
        for n in numbers:
            if n in have:
                continue
            items = self.progress()
            line = f"- Work item {n}: not started."
            later = [i for i, m, _, _ in items if m > n]
            if later:
                self.lines.insert(min(later), line)
            elif items:
                self.lines.insert(items[-1][0] + 1, line)
            else:
                start, end = self._section(PROGRESS)
                pos = start + 1
                while pos < end and not self.lines[pos].strip():
                    pos += 1
                if pos == end:  # an empty section: one blank line on each side of the list
                    self.lines[start + 1:end] = ["", line, ""]
                else:  # text of someone else's under the heading: the list goes above it
                    self.lines[pos:pos] = ([""] if pos == start + 1 else []) + [line, ""]
            added.append(n)
        # A work item taken out of the plan takes its line with it, whatever its state.
        gone = [(i, n) for i, n, _, _ in self.progress() if n not in numbers]
        for i, _ in sorted(gone, reverse=True):
            del self.lines[i]
        return added, [n for _, n in gone]

    def _add_progress_section(self):
        """Place a new Progress section before the "## " section that holds the first work item."""
        first_item, last_h2 = None, None
        for i, line in self._unfenced():
            if line.startswith("## "):
                last_h2 = i
            if HEADING_RE.match(line):
                first_item = i
                break
        if first_item is not None and last_h2 is not None and last_h2 < first_item:
            self.lines[last_h2:last_h2] = [PROGRESS, ""]
        else:
            while self.lines and not self.lines[-1].strip():
                self.lines.pop()
            self.lines += ["", PROGRESS, ""]

    def set_item(self, n, state, note):
        for i, m, _, _ in self.progress() or []:
            if m == n:
                self.lines[i] = f"- Work item {n}: {state}." + (f" {note}" if note else "")
                return
        raise Refused(f"no Progress line for work item {n}: run plans.py progress first")

    def save(self):
        text = "\n".join(self.lines)
        tmp = self.path.with_name(f".{self.path.name}.{os.getpid()}.tmp")
        try:
            tmp.write_text(text, encoding="utf-8")
            os.replace(tmp, self.path)
        except OSError as err:
            tmp.unlink(missing_ok=True)
            raise Unusable(f"cannot write {self.path}: {err.strerror}")


# -- every plan ----------------------------------------------------------------


def all_plans():
    """[(path, Plan or None, reason)] for every */plan.md of each plans folder; None with a reason when unreadable."""
    out, paths = [], []
    for root in plans_roots():
        try:
            paths += sorted(root.glob("*/plan.md"))
        except OSError:
            continue
    for path in paths:
        try:
            out.append((path, Plan(path), ""))
        except (OSError, UnicodeDecodeError):
            out.append((path, None, "cannot be read"))
    return out


def mtime(path):
    try:
        return path.stat().st_mtime
    except OSError:
        return 0.0


def latest_held(session):
    """The Plan that session, (agent, id), holds and wrote to last, or None. Ties go to the name, so it is stable."""
    if session is None:
        return None
    mine = [(mtime(path), plan.name, plan) for path, plan, _ in all_plans()
            if plan is not None and plan.held_by() == session and valid_name(plan.name)]
    return max(mine, key=lambda t: (t[0], t[1]))[2] if mine else None


def sync_held(sessions):
    """Derive each Claude session's held-name file from the plan files as they now stand."""
    for sid in sorted({s[1] for s in sessions if s is not None and s[0] == "claude"}):
        plan, path = latest_held(("claude", sid)), held_dir() / sid
        try:
            if plan is None:
                path.unlink(missing_ok=True)
                continue
            want = plan.name + "\n"
            if not path.is_file() or path.read_text(encoding="utf-8") != want:
                path.parent.mkdir(parents=True, exist_ok=True)
                tmp = path.with_name(f".{sid}.{os.getpid()}.tmp")
                tmp.write_text(want, encoding="utf-8")
                os.replace(tmp, path)
        except (OSError, UnicodeDecodeError) as err:
            print(f"plans.py: cannot update {path}: {err}", file=sys.stderr)


def write(plan, change, session=None):
    """Apply change(plan), save, and bring the held-name files of every touched session up to date."""
    before = plan.held_by()
    result = change(plan)
    plan.save()
    sync_held({before, plan.held_by(), session})
    return result


# -- commands that write -----------------------------------------------------------


def hold(plan, session, cwd=None):
    """Write Held by for session, and Repository for cwd's repository when the file names none (absent session: Repository only)."""
    if not valid_name(plan.name):
        raise Refused(f'"{plan.name}" does not fit: {NAME_RULE}')

    def change(p):
        # A plan belongs to the repository it was first held in: taking it over from another one must not move it.
        if not p.first("Repository"):
            p.set_first("Repository", repository(cwd))
        if session:
            p.set_first("Held by", shown(session))

    write(plan, change, session)


def cmd_hold(plan, args, session):
    if args:
        raise Unusable("hold takes only the plan file")
    if session is None:
        raise Unusable(f"hold needs the session: {NAMING}")
    previous = plan.held_by()
    hold(plan, session)
    took = f", taken over from {shown(previous)}" if previous and previous != session else ""
    print(f"{plan.name}: held by {shown(session)}{took}; Repository: {plan.first('Repository')}")


def split_words(args, choices):
    """(choice, rest) when args start with one of choices, quoted or as separate words."""
    joined = " ".join(args).strip()
    for choice in sorted(choices, key=len, reverse=True):
        if joined == choice or joined.startswith(choice + " "):
            return choice, joined[len(choice):].strip()
    return None, joined


def cmd_phase(plan, args, session):
    phase, sentence = split_words(args, PHASES)
    if phase in ("done", "dropped"):
        raise Refused(f'"{phase}" goes through plans.py close, which checks the closing step')
    if phase is None:
        raise Unusable("phase takes grilling, awaiting approval or building, then an optional sentence")
    write(plan, lambda p: p.set_first("Phase", f"{phase}." + (f" {sentence}" if sentence else "")), session)
    print(f"{plan.name}: Phase: {plan.first('Phase')}")


WAIT_MAX = 24
WAIT_EXAMPLE = "Victor: the merge of #121"


def cmd_wait(plan, args, session):
    text = " ".join(args).strip()
    who, colon, what = text.partition(":")
    if not colon or not who.strip() or not what.strip():
        raise Unusable(f"wait takes <who or what>: <what for>, for example: {WAIT_EXAMPLE}")
    if len(what.strip()) > WAIT_MAX:
        raise Unusable(f"say what for in {WAIT_MAX} characters or fewer, as the status line shows it whole; for example: {WAIT_EXAMPLE}")
    write(plan, lambda p: p.set_first("Waiting on", f"{who.strip()}: {what.strip()}"), session)
    print(f"{plan.name}: Waiting on: {plan.first('Waiting on')}")


def cmd_go(plan, args, session):
    if args:
        raise Unusable("go takes only the plan file")
    if plan.first("Waiting on") is None:
        print(f"{plan.name}: waits on nothing")
        return
    write(plan, lambda p: p.drop_first("Waiting on"), session)
    print(f"{plan.name}: Waiting on removed")


def cmd_run(plan, args, session):
    if len(args) != 1 or not RUN_RE.match(args[0]):
        raise Unusable("run takes the plan file and one Orca Run id, for example: run_76e99b91d37a")
    write(plan, lambda p: p.set_first("Run", args[0]), session)
    print(f"{plan.name}: Run: {args[0]}")


def cmd_progress(plan, args, session):
    if args:
        raise Unusable("progress takes only the plan file")
    added, removed = write(plan, Plan.fill_progress, session)
    done, total = plan.counts()
    listed = lambda numbers: ", ".join(str(n) for n in numbers) if numbers else "none"
    print(f"{plan.name}: {total} work items, {done} done; added: {listed(added)}; removed: {listed(removed)}")


def cmd_item(plan, args, session):
    if not args or not args[0].isdigit():
        raise Unusable("item takes <n> <not started|under way|done> [note...]")
    n = int(args[0])
    state, note = split_words(args[1:], STATES)
    if state is None:
        raise Unusable("item takes <n> <not started|under way|done> [note...]")
    write(plan, lambda p: p.set_item(n, state, note), session)
    print(f"{plan.name}: Work item {n}: {state}." + (f" {note}" if note else ""))


def reviewer_reads(plan):
    """(plan reads, diff reads): the plan-* and diff-* folders under reviews/ that hold an answer.md."""
    reviews = plan.path.parent / "reviews"
    count = lambda pattern: sum(1 for d in reviews.glob(pattern) if (d / "answer.md").is_file())
    return count("plan-*"), count("diff-*")


def cmd_close(plan, args, session):
    end, sentence = split_words(args, ("done", "dropped"))
    if end is None or not sentence:
        raise Unusable("close takes <done|dropped> <sentence...>")
    reasons = []
    waiting = plan.first("Waiting on")
    if waiting is not None:
        reasons.append(f"it still waits on {waiting}: remove that with plans.py go once it has moved")
    items = plan.progress() or []
    if end == "done":
        states = {n: state for _, n, state, _ in items}
        # Only the work items the plan has now: a line left from one taken out does not hold it open.
        for n in plan.work_items():
            if n not in states:
                reasons.append(f"work item {n} has no Progress line")
            elif states[n] != "done":
                reasons.append(f"work item {n} is {states[n] or 'in no known state'}, not done")
    if reasons:
        raise Refused(*reasons)

    def change(p):
        p.set_first("Phase", f"{end}. {sentence}")
        p.drop_first("Held by")

    write(plan, change, session)
    total = len(plan.work_items())
    plan_reads, diff_reads = reviewer_reads(plan)
    print(f"{plan.name}: Phase: {plan.first('Phase')}")
    print(f"Stamp: {total} work items; {plan_reads + diff_reads} reviewer reads ({plan_reads} of the plan, {diff_reads} of the diff).")
    print("Before you end this turn, write one visible line for each:")
    print("- Decisions: where they were recorded.")
    print("- The builders' suggestions: where they were recorded.")
    print("- Worktrees and branches: which of the plan's were removed.")
    print("- The page: its final state.")
    print('- Left for Victor: what is his now, or "nothing".')
    if end == "dropped":
        print("Unmerged branches and worktrees stay until Victor says to delete them.")


def chief_marker(session):
    return crew_home() / "chiefs" / f"{session[0]}-{session[1]}"


def chief(session, cwd=None):
    """Mark the session as a chief's. Only this command writes a marker: a builder that reads the report never becomes one."""
    if session is None:
        raise Unusable(f"chief needs the session: {NAMING}")
    path = chief_marker(session)
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"{iso(time.time())} {cwd or os.getcwd()}\n", encoding="utf-8")
    except OSError as err:
        raise Unusable(f"cannot write {path}: {err.strerror or err}")
    return path


def old_ledger():
    return Path.home() / ".claude" / ".cc-crew" / "feedback"


def migrate(dry):
    """Move each finished plan's folder, and the feedback ledger, from where cc-crew kept them to the new
    home; a plan under way stays where it is until it is done or handed over, since its chief writes to its
    path. Never overwrites. Returns the lines to print and whether every move went through."""
    old, new, ok = old_plans_root(), plans_root(), True
    if os.path.realpath(old) == os.path.realpath(new):
        return [f"The plans home is the old folder {old}: nothing to move."], True
    moved, under_way, left = [], [], []
    try:
        folders = sorted(d for d in old.iterdir() if d.is_dir())
    except OSError:
        folders = []
    for folder in folders:
        try:
            plan = Plan(folder / "plan.md")
        except (OSError, UnicodeDecodeError):
            left.append(f"{folder.name} ({'no plan.md' if not (folder / 'plan.md').exists() else 'cannot be read'})")
            continue
        phase = plan.phase()
        if phase is None:
            left.append(f"{folder.name} ({'no Phase line' if plan.first('Phase') is None else 'Phase line not one of the five'})")
        elif phase[0] in OPEN_PHASES:
            under_way.append(folder.name)
        elif (new / folder.name).exists():
            left.append(f"{folder.name} (already in {new})")
        else:
            try:
                if not dry:
                    new.mkdir(parents=True, exist_ok=True)
                    shutil.move(str(folder), str(new / folder.name))
                moved.append(folder.name)
            except OSError as err:
                ok = False
                left.append(f"{folder.name} (cannot be moved: {err.strerror or err})")
    verb = "Would move" if dry else "Moved"
    lines = [f"{verb} to {new}: {', '.join(moved)}." if moved else f"No finished plan to move from {old}."]
    if under_way:
        lines.append(f"Left in {old}, under way until done or handed over: {', '.join(under_way)}.")
    if left:
        lines.append(f"Left in {old}: {', '.join(left)}.")
    ledger, target = old_ledger(), crew_home() / "feedback"
    if ledger.is_dir():
        if target.exists():
            lines.append(f"Feedback ledger left in {ledger}: {target} already exists.")
        else:
            try:
                if not dry:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.move(str(ledger), str(target))
                lines.append(f"{verb} the feedback ledger to {target}.")
            except OSError as err:
                ok = False
                lines.append(f"Feedback ledger left in {ledger}: cannot be moved: {err.strerror or err}.")
    return lines, ok


# -- commands that only read -----------------------------------------------------------


CWD_RE = re.compile(rb'"cwd":("(?:[^"\\]|\\.)*")')


def project_cwd(data, folder):
    """The folder the transcript's project folder stands for, or None.

    Claude Code keeps a transcript in a folder named after a working folder with every character
    but letters and digits turned into "-", which cannot be turned back, so the answer is the last
    "cwd" the transcript records that has exactly that name.
    """
    at = len(data)
    while (at := data.rfind(b'"cwd":"', 0, at)) >= 0:  # from the end: almost always the last line
        m = CWD_RE.match(data, at)
        try:
            cwd = json.loads(m.group(1)) if m else None
        except ValueError:
            continue
        if isinstance(cwd, str) and re.sub(r"[^A-Za-z0-9]", "-", cwd) == folder:
            return cwd
    return None


def transcript(session):
    """(current name or None, last write time, the folder it was written from or None) from the
    session's transcript, or None without one."""
    for path in (Path.home() / ".claude" / "projects").glob(f"*/{session}.jsonl"):
        try:
            data = path.read_bytes()
            when = path.stat().st_mtime
        except OSError:
            continue
        name, at = None, data.rfind(b'"type":"custom-title"')
        if at >= 0:
            start, stop = data.rfind(b"\n", 0, at) + 1, data.find(b"\n", at)
            try:
                record = json.loads(data[start:stop if stop >= 0 else len(data)])
                name = record.get("customTitle") or None
            except (ValueError, AttributeError):
                pass
        return name, when, project_cwd(data, path.parent.name)
    return None


def ago(seconds):
    seconds = max(0, int(seconds))
    if seconds < 60:
        return "just now"
    if seconds < 3600:
        return f"{seconds // 60} min ago"
    if seconds < 48 * 3600:
        return f"{seconds // 3600} h ago"
    return f"{seconds // 86400} d ago"


def holder_text(plan, session, now):
    held = plan.held_by()
    if held is None:
        return "held by no session"
    if held == session:
        return "held by this session"
    agent, sid = held
    if agent != "claude":
        return f"held by another session ({agent} {sid[:8]})"
    seen = transcript(sid)
    if seen is None:
        return f"held by another session ({sid[:8]})"
    name, when, _ = seen
    who = f'"{name}"' if name else sid[:8]
    return f"held by another session ({who}, last wrote {ago(now - when)})"


def report_line(plan, session, now, repo_named=True, repo_shown=False):
    parts = [plan.name, plan.phase()[0]]
    counts = plan.counts()
    if counts:
        parts.append(f"{counts[0]} of {counts[1]} done")
    waiting = plan.first("Waiting on")
    if waiting:
        parts.append(f"waiting on {waiting}")
    parts.append(holder_text(plan, session, now))
    if not repo_named:
        parts.append("names no repository")
    elif repo_shown:
        parts.append(plan.first("Repository"))
    run = plan.first("Run")
    if run:
        parts.append(f"run {run}")
    page = plan.first("Page")
    if page:
        parts.append(page)
    return "- " + " · ".join(parts)


def survey(repo):
    """Every plan file sorted for the report: (open plans of repo, or of every repository when repo is
    None, as (plan, whether it names a repository); how many are open elsewhere; [(path, why)] of the
    ones it cannot read)."""
    here, elsewhere, unreadable = [], 0, []
    for path, plan, reason in all_plans():
        if plan is None:
            unreadable.append((path, reason))
            continue
        phase = plan.phase()
        if phase is None:
            unreadable.append((path, "no Phase line" if plan.first("Phase") is None else "Phase line not one of the five"))
            continue
        if phase[0] not in OPEN_PHASES:
            continue
        named = plan.first("Repository")
        if not named or repo is None or os.path.realpath(named) == repo:
            here.append((plan, bool(named)))
        else:
            elsewhere += 1
    return here, elsewhere, unreadable


def report(session, cwd=None, everywhere=False):
    repo, now = None if everywhere else repository(cwd), time.time()
    found, elsewhere, unreadable_files = survey(repo)
    here = [report_line(plan, session, now, repo_named=named, repo_shown=everywhere) for plan, named in found]
    unreadable = {}
    for path, why in unreadable_files:
        unreadable.setdefault(why, []).append(path.parent.name)
    where = repo or "any repository"
    lines = ["<crew-plans>"]
    lines += [f"Plans under way in {where}:"] + here if here else [f"No plan under way in {where}."]
    if elsewhere == 1:
        lines.append("1 plan under way in another repository.")
    elif elsewhere:
        lines.append(f"{elsewhere} plans under way in other repositories.")
    old = [plan.name for plan, _ in found if in_old_folder(plan.path)]
    if old:
        lines.append(f"Still in the old folder {old_plans_root()} until done or handed over: {', '.join(old)}.")
    for why, names in sorted(unreadable.items()):
        lines.append(f"Not readable ({why}): {', '.join(names)}.")
    lines.append("</crew-plans>")
    return "\n".join(lines)


# review.sh's own kinds; a read by another model or tool is any "<word>-..." folder with a prompt.md.
REVIEW_KINDS = ("grilling", "plan", "diff")
REVIEW_NAME_RE = re.compile(r"^([a-z0-9]+)-(?:(\d{8}-\d{6})(?:\.|$))?")
QUESTION_RE = re.compile(r"^question-(\d+)\.md$")


def iso(seconds):
    return datetime.fromtimestamp(seconds).astimezone().isoformat(timespec="seconds")


def nonempty(path):
    try:
        return path.stat().st_size > 0
    except OSError:
        return False


def reviews(plan):
    """[{kind, folder, started, answered}] of the reads under the plan's reviews/, oldest first: the
    folders review.sh made, and any other "<kind>-..." folder that holds a prompt.md. answered: the newest question (prompt.md, then question-<n>.md) has a non-empty answer
    (answer.md, then answer-<n>.md). Whether a read without one still runs is not decided here: a read
    that was killed leaves the same files."""
    out = []
    try:
        folders = sorted(d for d in (plan.path.parent / "reviews").iterdir() if d.is_dir())
    except OSError:
        return out
    for d in folders:
        m = REVIEW_NAME_RE.match(d.name)
        if not m or (m.group(1) not in REVIEW_KINDS and not (d / "prompt.md").is_file()):
            continue
        try:
            started = time.mktime(time.strptime(m.group(2), "%Y%m%d-%H%M%S")) if m.group(2) else None
        except ValueError:
            started = None
        if started is None:
            started = mtime(d / "prompt.md") or mtime(d)
        try:
            asked = [int(q.group(1)) for q in (QUESTION_RE.match(f.name) for f in d.iterdir()) if q]
        except OSError:
            asked = []
        answer = d / (f"answer-{max(asked)}.md" if asked else "answer.md")
        out.append((started, {"kind": m.group(1), "folder": str(d), "started": iso(started),
                              "answered": (d / "prompt.md").is_file() and nonempty(answer)}))
    return [r for _, r in sorted(out, key=lambda t: t[0])]


def page_url(value):
    """The link a Page line starts with, without the words a chief may write after it, or None."""
    m = re.search(r"https?://[^\s<>]+", value or "")  # a URL holds no raw < or >: <https://...> is a wrapper
    if not m:
        return None
    url = m.group(0)
    # Punctuation of the sentence around the link, and a closing parenthesis the link did not open.
    while url and (url[-1] in ".,;:!?'\"" or (url[-1] == ")" and url.count(")") > url.count("("))):
        url = url[:-1]
    return url


def mentions_victor(who):
    """Whether a Waiting on line's who names Victor, alone or among others: one of the names it lists,
    split on " and ", ",", "&" and "+", is exactly Victor. So "Victor and Caique" is his move, and
    victor-api, Victor's CI job and Victoria are not."""
    return any(name.strip().lower() == "victor" for name in re.split(r",|&|\+|\s+and\s+", who, flags=re.I))


def plan_record(plan, named):
    phase, sentence = plan.phase()
    waiting = plan.waiting()
    done, total = plan.counts() or (0, 0)
    held = plan.held_by()
    # Only a Claude session leaves a transcript where this can read it.
    seen = transcript(held[1]) if held and held[0] == "claude" else None
    return {
        "name": plan.name, "path": str(plan.path), "repository": plan.first("Repository") if named else None,
        "phase": phase, "phase_text": sentence,
        "waiting_on": {"who": waiting[0], "what": waiting[1]} if waiting else None,
        # A Waiting on line decides alone; without one, a plan awaiting approval waits on Victor, since
        # signing sets that phase and writes no such line.
        "waits_on_victor": mentions_victor(waiting[0]) if waiting else phase == "awaiting approval",
        "items_done": done, "items_total": total,
        "holder_session": held[1] if held else None,
        "holder_agent": held[0] if held else None,
        "holder_name": seen[0] if seen else None,
        "holder_last_write": iso(seen[1]) if seen else None,
        "holder_cwd": seen[2] if seen else None,
        "run": plan.first("Run") or None,
        "page": page_url(plan.first("Page")),
        "old_folder": in_old_folder(plan.path),
        "reviews": reviews(plan),
    }


def report_json(cwd=None, everywhere=False):
    found, _, unreadable = survey(None if everywhere else repository(cwd))
    return json.dumps({
        "version": 1, "generated": iso(time.time()),
        "plans": [plan_record(plan, named) for plan, named in found],
        "unreadable": [{"name": path.parent.name, "path": str(path), "why": why} for path, why in unreadable],
    }, ensure_ascii=False, indent=1)


# The badge shares a status line row that cuts what does not fit, so every part of it is short:
# kinds and counts, never free text a model wrote.
BADGE_PHASES = {"grilling": "🔥", "awaiting approval": "👀", "building": "🔨"}
TURN_OVER = ("end_turn", "stop_sequence", "max_tokens")
# Tools that hold the turn on Victor's answer while they run.
ASKS = {"AskUserQuestion": "question", "ExitPlanMode": "plan approval"}
DOING = {"Bash": "shell", "Read": "reading", "Grep": "reading", "Glob": "reading", "Edit": "editing", "Write": "editing",
         "NotebookEdit": "editing", "WebFetch": "web", "WebSearch": "web", "Skill": "skill", "Monitor": "monitor"}


def turns_dir():
    return crew_home() / "turns"


def stamp(entry):
    """A transcript entry's time in epoch seconds, or None."""
    try:
        return datetime.fromisoformat(entry["timestamp"].replace("Z", "+00:00")).timestamp()
    except (KeyError, TypeError, ValueError, AttributeError):
        return None


def short_agent(kind):
    """crew:builder -> builder."""
    return (kind or "agent").rsplit(":", 1)[-1]


def doing(tool):
    """What a running tool_use block says the session is doing, as one or two words."""
    name, given = tool.get("name") or "", tool.get("input") or {}
    if name in ("Agent", "Task"):
        return short_agent(given.get("subagent_type"))
    if name.startswith("mcp__"):
        return name.split("__")[1]
    return DOING.get(name, name.lower() or "working")


def turn_over(entry):
    """True when this entry ends the session's turn, False when it shows the turn running, None when it says neither."""
    kind = entry.get("type")
    if kind == "system":
        return True if entry.get("subtype") in ("stop_hook_summary", "turn_duration") else None
    if kind == "assistant":
        return (entry.get("message") or {}).get("stop_reason") in TURN_OVER
    if kind == "user" and not entry.get("isMeta"):
        return "[Request interrupted by user" in json.dumps((entry.get("message") or {}).get("content"))
    return None


def session_state(transcript):
    """What the transcript says, read from the end so a long one costs only its tail: a dict with
    answered: epoch seconds of Victor's last typed prompt or AskUserQuestion answer (0.0 when none);
    title: the session's current name or None; over: whether its turn is over (None when it does not say);
    last: the epoch seconds of the last user or assistant entry; tools: the tool_use blocks of the last
    entry when it is an assistant's, which are what the turn is running."""
    state = {"answered": None, "title": None, "over": None, "last": None, "tools": None}
    try:
        with open(transcript, "rb") as fh:
            end = fh.seek(0, os.SEEK_END)
            carry = b""
            while end > 0 and None in state.values():
                start = max(0, end - (1 << 20))
                fh.seek(start)
                lines = (fh.read(end - start) + carry).split(b"\n")
                carry = lines.pop(0) if start else b""
                for raw in reversed(lines):
                    talk = b'"type":"user"' in raw or b'"type":"assistant"' in raw
                    if not ((state["title"] is None and b'"type":"custom-title"' in raw)
                            or (talk and (state["answered"] is None or state["last"] is None or state["tools"] is None))
                            or (state["over"] is None and (talk or b'"type":"system"' in raw))):
                        continue
                    try:
                        entry = json.loads(raw)
                    except ValueError:
                        continue
                    kind = entry.get("type")
                    if state["title"] is None and kind == "custom-title":
                        state["title"] = entry.get("customTitle") or ""
                    if state["over"] is None:
                        state["over"] = turn_over(entry)
                    if kind not in ("user", "assistant") or entry.get("isMeta"):
                        continue
                    if state["last"] is None:
                        state["last"] = stamp(entry) or 0.0
                    if state["tools"] is None:
                        content = (entry.get("message") or {}).get("content")
                        state["tools"] = [b for b in content if isinstance(b, dict) and b.get("type") == "tool_use"] \
                            if kind == "assistant" and isinstance(content, list) else []
                    if state["answered"] is None and kind == "user":
                        origin, result = entry.get("origin"), entry.get("toolUseResult")
                        if (isinstance(origin, dict) and origin.get("kind") == "human") or (
                                isinstance(result, dict) and "answers" in result):
                            state["answered"] = stamp(entry) or 0.0
                    if None not in state.values():
                        break
                end = start
    except OSError:
        pass
    state["answered"] = state["answered"] or 0.0
    state["title"] = state["title"] or None
    return state


def job_watches(session):
    """Watches that can wake this session: the crew's own (watch.py) that this session armed, and cc-quiet-watch's,
    from the mod's store. Trackers are left out: they run until Victor stops them, so the session does not wait on
    them. Each is {"name", "stuck": seconds or None, "covers": text naming what it watches}."""
    jobs = []
    watches = watch.live_watches()
    # The Stop hook and the badge are Claude Code's, which hides the terminal handle from them.
    mine = watch.own_mailbox("claude") if watches else None
    for w in watches:
        if mine and w.get("owner") == mine:
            jobs.append({"name": w["name"], "stuck": w.get("stuck"), "covers": f"{w['name']} {w.get('target')}"})
    for store in sorted((Path.home() / ".claude" / "plugins" / "store").glob("cc-quiet-watch_*.json")):
        try:
            quiet = json.loads(store.read_text(encoding="utf-8")).get(f"watches:{session}") or []
            jobs.extend({"name": w["name"], "stuck": (w.get("stuckAfterMs") or 0) / 1000 or None,
                         "covers": " ".join([w["name"], str(w.get("goal") or ""), json.dumps(w.get("probe"))])}
                        for w in quiet if isinstance(w, dict) and w.get("name") and not w.get("keep"))
        except (OSError, ValueError, AttributeError, TypeError, KeyError):
            continue
    return jobs


def active_dispatches():
    """Only inspect a Run bound to this caller. An unscoped worker-list can include other sessions."""
    cli = os.environ.get("ORCA_CLI_COMMAND")
    if not cli:
        return []

    def read(*args):
        reply = subprocess.run([cli, "orchestration", *args, "--json"], capture_output=True, timeout=3, check=True)
        return json.loads(reply.stdout)["result"]

    try:
        run = read("run-current").get("runId")
        if run:
            rows = read("worker-list", "--run", run, "--terminal-state", "active")["workers"]
            settled = {"succeeded", "failed", "cancelled", "completed"}
            return [r["dispatchId"] for r in rows if r.get("dispatchId") and r.get("state") not in settled]
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, AttributeError, TypeError):
        pass
    return []


def turn_end(hook_input):
    """Record what the session's Stop hook says is still out when its turn ends: background tasks and wakeups.
    Kinds only, never their descriptions, which the badge has no room for."""
    data = json.loads(hook_input)
    session = data.get("session_id") or ""
    if not valid_session(session):
        return
    background = [t for t in data.get("background_tasks") or []
                  if isinstance(t, dict) and t.get("status") not in ("completed", "failed", "cancelled", "stopped")]
    scheduled = [c for c in data.get("session_crons") or [] if isinstance(c, dict)]
    tasks = [{"type": t.get("type") or "task", "agent": t.get("agent_type")} for t in background]
    crons = [{"recurring": bool(c.get("recurring"))} for c in scheduled]
    path = turns_dir() / f"{session}.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{session}.{os.getpid()}.tmp")
    tmp.write_text(json.dumps({"tasks": tasks, "crons": crons}), encoding="utf-8")
    os.replace(tmp, path)

    if data.get("stop_hook_active"):
        return
    outstanding = [str(t.get("id") or t.get("type") or "task") for t in background] + active_dispatches()
    if not outstanding:
        return
    wake_text = [str(c.get("prompt") or "") for c in scheduled]
    wake_text.extend(w["covers"] for w in job_watches(session) if w["stuck"])
    wake_targets = " ".join(wake_text)
    missing = [job for job in outstanding if not re.search(rf"(?<!\w){re.escape(job)}(?!\w)", wake_targets)]
    if missing:
        reason = ("Work still needs a progress wake: " + ", ".join(missing) +
                  ". Arm the crew's scripts/watch.py on each (start --dispatch <id>, or --check with --stuck 30m), "
                  "or name it in a scheduled wake prompt. "
                  "If neither is available, keep this turn active until it settles.")
        print(json.dumps({"decision": "block", "reason": reason}))


def turn_record(session, last):
    """The Stop hook's record of this session's last turn end, or None when there is none written since the
    transcript's last user or assistant entry: an interrupted turn, a restart or a hook not loaded yet."""
    path = turns_dir() / f"{session}.json"
    if not valid_session(session) or last is None or mtime(path) < last:
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def counted(labels):
    """['builder', 'shell', 'shell'] -> ['builder', '2 shells'], in first-seen order."""
    seen = {}
    for label in labels:
        seen[label] = seen.get(label, 0) + 1
    return [label if n == 1 else f"{n} {label}s" for label, n in seen.items()]


def waits(session, record):
    """What a session whose turn is over waits on, from the Stop record and its watches."""
    items = []
    if record:
        items += counted(short_agent(t.get("agent")) if t.get("type") == "subagent" else t.get("type") or "task"
                         for t in record.get("tasks") or [])
    items.extend(w["name"] for w in job_watches(session))
    if record:
        items += counted("loop" if c.get("recurring") else "wakeup" for c in record.get("crons") or [])
    return items


def status(session, s, plan):
    """What the session is doing now, from its transcript's state s, as the badge's last part. It starts
    with ✋ exactly when the move is Victor's, so badge.sh can color it."""
    waiting = plan.waiting() if plan is not None else None
    on_victor = bool(waiting and mentions_victor(waiting[0]) and waiting[1])
    # The chief clears a wait only when it gets to it, often at the end of its turn: once Victor has
    # answered since the plan was last written, the wait is his no longer.
    if on_victor and s["answered"] < mtime(plan.path):
        return f"✋ {waiting[1]}"
    if s["over"] is False:
        asks = [ASKS[t.get("name")] for t in s["tools"] or [] if t.get("name") in ASKS]
        if asks:
            return f"✋ {asks[0]}"
        return "⚙ " + (doing(s["tools"][-1]) if s["tools"] else "thinking")
    if not s["over"]:
        return ""
    items = [f"{waiting[0]}: {waiting[1]}"] if waiting and not on_victor else []
    items += waits(session, turn_record(session, s["last"]))
    if not items:
        return "💤 idle"
    return "⏳ " + ", ".join(items[:2]) + (f" +{len(items) - 2}" if len(items) > 2 else "")


def badge(session, transcript=None):
    """The plan the Claude session holds, where it stands, and what the session is doing now, each part after " · "."""
    plan = latest_held(holder("claude", session))
    s = session_state(transcript) if transcript else {"answered": 0.0, "title": None, "over": None, "last": None, "tools": None}
    parts = []
    if plan is not None:
        # The session's name already shows the plan's name when cc-autotitle named the session after it.
        if s["title"] != plan.name:
            parts.append(plan.name)
        phase, counts = plan.phase(), plan.counts()
        if phase:
            parts.append(BADGE_PHASES.get(phase[0], phase[0]) + (f" {counts[0]}/{counts[1]}" if counts else ""))
    now = status(session, s, plan)
    if now:
        parts.append(now)
    return "".join(f" · {p}" for p in parts)


# -- entry ---------------------------------------------------------------------

WRITERS = {
    "hold": cmd_hold, "phase": cmd_phase, "wait": cmd_wait, "go": cmd_go, "run": cmd_run,
    "progress": cmd_progress, "item": cmd_item, "close": cmd_close,
}
USAGE = __doc__.split("\n\n")[1]


def caller(args):
    """(the session the line names as (agent, id) or None, the line without --agent or --session).

    --agent reads the id from that agent's own variable and never from another's. Raises Unusable on a
    flag that names no agent, a --session id that does not fit, or both flags at once.
    """
    args, found = list(args), []
    for flag, width in (("--agent", 1), ("--session", 2)):
        if flag in args:
            at = args.index(flag)
            given = args[at + 1:at + 1 + width]
            if len(given) < width or given[0] not in AGENTS:
                raise Unusable(f"{flag} takes {'<agent>' if width == 1 else '<agent> <id>'}, the agent one of {', '.join(AGENTS)}")
            del args[at:at + 1 + width]
            found.append((flag, given))
    if len(found) > 1:
        raise Unusable("name the session with --agent or with --session, not both")
    if not found:
        return None, args
    flag, given = found[0]
    if flag == "--agent":
        return holder(given[0], os.environ.get(AGENTS[given[0]], "").strip()), args
    if not valid_session(given[1]):
        raise Unusable(f"--session {given[0]}: '{given[1]}' is not a session id (letters, digits and hyphens)")
    return holder(*given), args


def main(argv):
    try:
        session, args = caller(argv[1:])
    except Unusable as err:
        print(f"plans.py: {err}", file=sys.stderr)
        return 2
    if not args:
        print(USAGE, file=sys.stderr)
        return 2
    command, rest = args[0], args[1:]
    try:
        if command == "report" and set(rest) <= {"--all", "--json"} and len(set(rest)) == len(rest):
            everywhere = "--all" in rest
            print(report_json(everywhere=everywhere) if "--json" in rest else report(session, everywhere=everywhere))
            return 0
        if command == "chief" and not rest:
            marker = chief(session)
            print(f"{shown(session)}: chief engineer, marked in {marker}")
            return 0
        if command == "migrate" and rest in ([], ["--dry-run"]):
            lines, ok = migrate(dry=bool(rest))
            print("\n".join(lines))
            return 0 if ok else 2
        if command == "turn-end" and not rest:
            turn_end(sys.stdin.read())
            return 0
        if command == "badge" and len(rest) in (1, 2):
            out = badge(*rest)
            if out:
                sys.stdout.write(out)
            return 0
        if command in WRITERS and rest:
            try:
                plan = Plan(rest[0])
            except (OSError, UnicodeDecodeError) as err:
                raise Unusable(f"cannot read {rest[0]}: {getattr(err, 'strerror', None) or err}")
            WRITERS[command](plan, rest[1:], session)
            return 0
    except Refused as refused:
        for reason in refused.reasons:
            print(f"plans.py: refused: {reason}", file=sys.stderr)
        return 1
    except Unusable as err:
        print(f"plans.py: {err}", file=sys.stderr)
        return 2
    print(USAGE, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main(sys.argv))
