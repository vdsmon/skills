#!/usr/bin/env python3
"""Check the shared skill tree and the commands it gives agents."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKILLS = ROOT / ".agents/skills"
HOST_SYNTAX = re.compile(r"(?:^|\s)!`[^`]+`|^```!|\$\{?CLAUDE_(?:SKILL_DIR|PLUGIN_ROOT)\b", re.M)
DIRECT_SCRIPT = re.compile(r"\breview\.sh\b")
OPT_OUT = re.compile(r"^policy:\s*\n((?:[ \t]+[^\n]*\n?)+)", re.M)
ENTRY_LIMIT = 3500
# Ratchets, a little above the size of the day. Raise one when the growth is worth it, lower it after a prune.
SIZE_LIMITS = {"Markdown instructions": 185_000, "test code": 120_000}


def prose(path):
    return re.sub(r"^```[^\n]*\n.*?^```[ \t]*$", "", path.read_text(), flags=re.M | re.S)


def navigation():
    for skill in sorted(SKILLS.glob("*/SKILL.md")):
        for doc in sorted(skill.parent.rglob("*.md")):
            body = prose(doc)
            for link in re.findall(r"\]\(([^)]+)\)", body):
                if re.match(r"\w+:", link):
                    continue
                path, _, anchor = link.partition("#")
                target = doc.parent / path if path else doc
                if not target.is_file():
                    yield f"{doc.relative_to(ROOT)}: missing file {link}"
                elif anchor:
                    headings = re.findall(r"^#+ (.+)$", prose(target), re.M)
                    if anchor not in [re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-") for h in headings]:
                        yield f"{doc.relative_to(ROOT)}: missing heading {link}"
            for path in re.findall(r"<skill-base-dir>/([\w./-]+)", doc.read_text()):
                if not (skill.parent / path).is_file():
                    yield f"{doc.relative_to(ROOT)}: missing file {path}"

    crew = SKILLS / "crew"
    for entry in (ROOT / "AGENTS.md", crew / "SKILL.md", crew / "architect.md", crew / "driver.md",
                  crew / "mission.md", crew / "delegation.md", *sorted(crew.glob("*/INDEX.md"))):
        if entry.stat().st_size > ENTRY_LIMIT:
            yield f"{entry.relative_to(ROOT)} exceeds {ENTRY_LIMIT} bytes"
    measured = {
        "Markdown instructions": (ROOT / "AGENTS.md", *SKILLS.rglob("*.md"), *(ROOT / "bin").glob("*.md")),
        "test code": (path for path in (ROOT / "tests").rglob("*") if path.suffix in (".py", ".sh")),
    }
    for kind, paths in measured.items():
        size = sum(path.stat().st_size for path in paths)
        if size > SIZE_LIMITS[kind]:
            yield (f"{size:,} bytes of {kind}, over {SIZE_LIMITS[kind]:,}: cut some, or raise the limit "
                   "in scripts/check.py and say why in the commit")


def problems():
    yield from navigation()
    names = set()
    for skill in sorted(SKILLS.glob("*/SKILL.md")):
        fields = skill.read_text().split("---", 2)
        header = fields[1] if len(fields) == 3 and fields[0] == "" else ""
        name = re.search(r"^name:[ \t]*(\S+)[ \t]*$", header, re.M)
        if not name:
            yield f"{skill.relative_to(ROOT)} has no skill name"
        elif name[1] in names:
            yield f"duplicate skill name {name[1]}"
        else:
            names.add(name[1])
        if re.search(r"^disable-model-invocation:[ \t]*true[ \t]*$", header, re.M):
            config = skill.parent / "agents/openai.yaml"
            policy = OPT_OUT.search(config.read_text()) if config.is_file() else None
            if not policy or not re.search(r"^  allow_implicit_invocation: false[ \t]*$", policy[1], re.M):
                yield f"{config.relative_to(ROOT)} must disable implicit invocation under policy"

    for folder in (SKILLS, ROOT / "hooks", ROOT / "bin"):
        for path in sorted(folder.rglob("*")):
            if not path.is_file() or "__pycache__" in path.parts:
                continue
            try:
                source = path.read_text()
            except UnicodeDecodeError:
                continue
            for number, line in enumerate(source.splitlines(), 1):
                if folder == SKILLS and HOST_SYNTAX.search(line):
                    yield f"{path.relative_to(ROOT)}:{number} uses Claude-only syntax"
                if path != ROOT / "bin/crew" and DIRECT_SCRIPT.search(line):
                    yield f"{path.relative_to(ROOT)}:{number} names a script that the crew command runs"


if __name__ == "__main__":
    errors = list(problems())
    if errors:
        sys.exit("\n".join(errors))
    print("Skill layout and crew commands verified.")
