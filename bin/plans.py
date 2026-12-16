#!/usr/bin/env python3
"""Keep a plan file's first lines and Progress section, and read where every plan stands.

Usage:
  crew plans hold <plan.md>              (takes it over when another session holds it, and names the Orca chat after it)
  crew plans phase <plan.md> <grilling|awaiting approval|building> [sentence...]
  crew plans wait <plan.md> <who or what>: <what for>
  crew plans go <plan.md>
  crew plans run <plan.md> <run id>      (the Orca Run its workers are in, so a successor can run-use it)
  crew plans progress <plan.md>          (again after work items are added to or taken out of the plan)
  crew plans item <plan.md> <n> <not started|under way|done> [note...]
  crew plans close <plan.md> <done|dropped> <sentence...>
  crew plans chief                       (run by a session as it takes the chief engineer's role)
  crew plans lab                         (run by a session as it takes the lab lead's role)
  crew plans lab --agent codex --notebook <path>  (bind the current Orca lead to one research notebook)
  crew plans report                      (the plans under way in this repository)
  crew plans report --all --json         (every plan under way, as the crew's Orca panel reads them)

The session is named anywhere on the line: --agent <claude|codex|antigravity> takes its id from that
agent's variable ($CLAUDE_CODE_SESSION_ID, $CODEX_THREAD_ID, $ANTIGRAVITY_CONVERSATION_ID), and
--session <agent> <id> gives both. Without either, no session is named. Plans are
<plans>/<name>/plan.md, <plans> being $CREW_PLANS or ~/.agents/plans.

A plan file's first lines sit between its "# " title and its first "## " heading: Phase,
Waiting on, Repository, Held by, Run, Page. Held by is "<agent> <id>". In a plan file the script
writes those lines and the "## Progress" section and nothing else.

chief and lab write the session's role marker, <crew home>/chiefs/<agent>-<id> or <crew home>/labs/<agent>-<id>,
<crew home> being $CREW_HOME or ~/.agents/.crew, so each agent's hooks bring the role back after a compaction.

report only reads: a file it cannot read is listed as not readable, never fatal, and the only
program it starts is git.

Exits 0 on success, 1 on a refusal, 2 on bad usage or a file that cannot be read or written.
"""
import json
import os
import re
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path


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


def crew_home():
    """The crew's own state beside the plans: the feedback ledger and the role markers."""
    return Path(os.environ.get("CREW_HOME") or str(Path.home() / ".agents" / ".crew")).expanduser()


def valid_name(name):
    return len(name) <= NAME_MAX and NAME_RE.match(name) is not None


def valid_session(sid):
    return bool(sid) and SESSION_RE.match(sid) is not None


def holder(agent, sid):
    """A session that can hold a plan, as (agent, id), or None when either part does not fit."""
    return (agent, sid) if agent in AGENTS and valid_session(sid) else None


def parse_holder(value):
    """A Held by value, "<agent> <id>", as (agent, id), or None."""
    words = (value or "").split()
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
# passes or fails the same checks in both. report never uses it: it runs at every role start and after
# every compaction, and stays as cheap as reading first lines.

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
        raise Refused(f"no Progress line for work item {n}: run crew plans progress first")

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
    """[(path, Plan or None, reason)] for every */plan.md of the plans folder; None with a reason when unreadable."""
    out = []
    try:
        paths = sorted(plans_root().glob("*/plan.md"))
    except OSError:
        paths = []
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


def write(plan, change):
    """Apply change(plan) and save."""
    result = change(plan)
    plan.save()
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

    write(plan, change)
    if session:
        name_chat(plan)


def name_chat(plan):
    """Names this Orca chat after the plan it now holds, so Victor finds the chat by the plan in Orca's sidebar.
    Fails open: outside an Orca chat, or when Orca does not answer, the chat keeps its name."""
    cli = os.environ.get("ORCA_CLI_COMMAND")
    if not cli or os.environ.get("ORCA_STRUCTURED_SESSION") != "1":
        return
    try:
        subprocess.run([cli, "chat", "rename", "--name", plan.name, "--json"], capture_output=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        pass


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
        raise Refused(f'"{phase}" goes through crew plans close, which checks the closing step')
    if phase is None:
        raise Unusable("phase takes grilling, awaiting approval or building, then an optional sentence")
    write(plan, lambda p: p.set_first("Phase", f"{phase}." + (f" {sentence}" if sentence else "")))
    print(f"{plan.name}: Phase: {plan.first('Phase')}")


WAIT_EXAMPLE = "Victor: the merge of #121"


def cmd_wait(plan, args, session):
    text = " ".join(args).strip()
    who, colon, what = text.partition(":")
    if not colon or not who.strip() or not what.strip():
        raise Unusable(f"wait takes <who or what>: <what for>, for example: {WAIT_EXAMPLE}")
    write(plan, lambda p: p.set_first("Waiting on", f"{who.strip()}: {what.strip()}"))
    print(f"{plan.name}: Waiting on: {plan.first('Waiting on')}")


def cmd_go(plan, args, session):
    if args:
        raise Unusable("go takes only the plan file")
    if plan.first("Waiting on") is None:
        print(f"{plan.name}: waits on nothing")
        return
    write(plan, lambda p: p.drop_first("Waiting on"))
    print(f"{plan.name}: Waiting on removed")


def cmd_run(plan, args, session):
    if len(args) != 1 or not RUN_RE.match(args[0]):
        raise Unusable("run takes the plan file and one Orca Run id, for example: run_76e99b91d37a")
    write(plan, lambda p: p.set_first("Run", args[0]))
    print(f"{plan.name}: Run: {args[0]}")


def cmd_progress(plan, args, session):
    if args:
        raise Unusable("progress takes only the plan file")
    added, removed = write(plan, Plan.fill_progress)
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
    write(plan, lambda p: p.set_item(n, state, note))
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
        reasons.append(f"it still waits on {waiting}: remove that with crew plans go once it has moved")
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

    write(plan, change)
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


# Each role's marker folder under <crew home>: the crew's hooks bring a marked session's role back after a compaction.
ROLES = {"chief": "chiefs", "lab": "labs"}


def mark(role, session, cwd=None):
    """Mark the session as holding role. Only this command writes a marker: a builder that reads the report never
    becomes a chief."""
    if session is None:
        raise Unusable(f"{role} needs the session: {NAMING}")
    path = crew_home() / ROLES[role] / f"{session[0]}-{session[1]}"
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"{iso(time.time())} {cwd or os.getcwd()}\n", encoding="utf-8")
    except OSError as err:
        raise Unusable(f"cannot write {path}: {err.strerror or err}")
    return path


# -- commands that only read -----------------------------------------------------------




def holder_text(plan, session):
    held = plan.held_by()
    if held is None:
        return "held by no session"
    if held == session:
        return "held by this session"
    return f"held by another session ({held[0]} {held[1][:8]})"


def report_line(plan, session, repo_named=True, repo_shown=False):
    parts = [plan.name, plan.phase()[0]]
    counts = plan.counts()
    if counts:
        parts.append(f"{counts[0]} of {counts[1]} done")
    waiting = plan.first("Waiting on")
    if waiting:
        parts.append(f"waiting on {waiting}")
    parts.append(holder_text(plan, session))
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
    repo = None if everywhere else repository(cwd)
    found, elsewhere, unreadable_files = survey(repo)
    here = [report_line(plan, session, repo_named=named, repo_shown=everywhere) for plan, named in found]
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
    for why, names in sorted(unreadable.items()):
        lines.append(f"Not readable ({why}): {', '.join(names)}.")
    lines.append("</crew-plans>")
    return "\n".join(lines)




def iso(seconds):
    return datetime.fromtimestamp(seconds).astimezone().isoformat(timespec="seconds")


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


def plan_record(plan, named):
    phase, sentence = plan.phase()
    waiting = plan.waiting()
    done, total = plan.counts() or (0, 0)
    held = plan.held_by()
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
        "run": plan.first("Run") or None,
        "page": page_url(plan.first("Page")),
    }


def mentions_victor(who):
    """Whether a Waiting on line's who names Victor, alone or among others: one of the names it lists,
    split on " and ", ",", "&" and "+", is exactly Victor. So "Victor and Caique" is his move, and
    victor-api, Victor's CI job and Victoria are not."""
    return any(name.strip().lower() == "victor" for name in re.split(r",|&|\+|\s+and\s+", who, flags=re.I))


def report_json(cwd=None, everywhere=False):
    found, _, unreadable = survey(None if everywhere else repository(cwd))
    return json.dumps({
        "version": 1, "generated": iso(time.time()),
        "plans": [plan_record(plan, named) for plan, named in found],
        "unreadable": [{"name": path.parent.name, "path": str(path), "why": why} for path, why in unreadable],
    }, ensure_ascii=False, indent=1)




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
        print(f"crew plans: {err}", file=sys.stderr)
        return 2
    if not args:
        print(USAGE, file=sys.stderr)
        return 2
    command, rest = args[0], args[1:]
    try:
        if command == "report" and rest in ([], ["--all", "--json"]):
            print(report_json(everywhere=True) if rest else report(session))
            return 0
        if command == "lab" and len(rest) == 2 and rest[0] == "--notebook" and session and session[0] == "codex":
            from lab_compact import bind
            try:
                folder = bind(session[1], rest[1])
            except (ValueError, OSError) as err:
                raise Unusable(f"cannot bind lab checkpoints: {err}")
            mark(command, session)
            print(f"{shown(session)}: lab lead, checkpoints in {folder}")
            return 0
        if command in ROLES and not rest:
            marker = mark(command, session)
            print(f"{shown(session)}: {'chief engineer' if command == 'chief' else 'lab lead'}, marked in {marker}")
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
            print(f"crew plans: refused: {reason}", file=sys.stderr)
        return 1
    except Unusable as err:
        print(f"crew plans: {err}", file=sys.stderr)
        return 2
    print(USAGE, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main(sys.argv))
