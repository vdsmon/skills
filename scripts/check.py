#!/usr/bin/env python3
"""Check the shared skill tree and the commands it gives agents."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKILLS = ROOT / ".agents/skills"
HOST_SYNTAX = re.compile(r"(?:^|\s)!`[^`]+`|^```!|\$\{?CLAUDE_(?:SKILL_DIR|PLUGIN_ROOT)\b", re.M)
OLD_COMMAND = re.compile(r"\b(?:plans\.py|astra\.py|crew plans)\b|\.\./\.\./scripts/")
DIRECT_SCRIPT = re.compile(r"\b(?:review\.sh|feedback\.sh)\b")
OPT_OUT = re.compile(r"^policy:\s*\n((?:[ \t]+[^\n]*\n?)+)", re.M)


CREW = ("apply-feedback", "architect", "builder", "feedback", "grilling", "trellis-audit")
ARCHITECT_LIMIT = 3500


def prose(path):
    return re.sub(r"^```[^\n]*\n.*?^```[ \t]*$", "", path.read_text(), flags=re.M | re.S)


def navigation():
    for name in CREW:
        for doc in sorted((SKILLS / name).rglob("*.md")):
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
            for script in re.findall(r"<skill-base-dir>/((?:[\w.-]+/)*scripts/[\w.-]+)", body):
                if not (SKILLS / name / script).is_file():
                    yield f"{doc.relative_to(ROOT)}: missing script {script}"

    for entry in ("SKILL.md", "build/INDEX.md", "research/INDEX.md", "workers/INDEX.md"):
        if (SKILLS / "architect" / entry).stat().st_size > ARCHITECT_LIMIT:
            yield f"architect/{entry} exceeds {ARCHITECT_LIMIT} bytes"


def problems():
    link = ROOT / ".claude/skills"
    if not link.is_symlink() or link.resolve() != SKILLS or not SKILLS.is_dir():
        yield ".claude/skills must link to .agents/skills"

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
                if OLD_COMMAND.search(line) or (path != ROOT / "bin/crew" and DIRECT_SCRIPT.search(line)):
                    yield f"{path.relative_to(ROOT)}:{number} gives a retired command or script path"


if __name__ == "__main__":
    errors = list(problems())
    if errors:
        sys.exit("\n".join(errors))
    print("Skill layout and crew commands verified.")
