# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "skills-ref @ git+https://github.com/agentskills/agentskills.git@83021e2be457a9b6679148719c1f6074f0ad975e#subdirectory=skills-ref",
# ]
# ///
"""Check Agent Skills frontmatter as written and after adapting text fields in memory."""

import argparse
import sys
from collections import Counter
from pathlib import Path

from skills_ref.errors import ParseError
from skills_ref.parser import parse_frontmatter
from skills_ref.validator import ALLOWED_FIELDS, validate_metadata

SKILLS = Path(__file__).resolve().parents[1] / ".agents/skills"
ADAPTABLE = {"argument-hint", "when_to_use"}


def classify(folder):
    try:
        fields, _ = parse_frontmatter((folder / "SKILL.md").read_text(encoding="utf-8"))
    except (OSError, UnicodeError, ParseError) as error:
        return "invalid", str(error)

    extensions = fields.keys() - ALLOWED_FIELDS
    standard = {key: value for key, value in fields.items() if key in ALLOWED_FIELDS}
    errors = validate_metadata(standard, folder)
    for key in sorted((ADAPTABLE | {"license"}) & fields.keys()):
        if not isinstance(fields[key], str):
            errors.append(f"{key} must be text")
    if "metadata" in fields and not isinstance(fields["metadata"], dict):
        errors.append("metadata must be a mapping")
    if fields.get("compatibility") == "":
        errors.append("compatibility must not be empty")

    # skills-ref accepts any allowed-tools type. The spec calls for a string.
    # https://agentskills.io/specification#allowed-tools-field
    tools = fields.get("allowed-tools", "")
    if not isinstance(tools, (str, list)):
        errors.append("allowed-tools must be a string or a harness tool list")
    if errors:
        return "invalid", " / ".join(errors)

    if isinstance(tools, list):
        extensions.add("allowed-tools (list)")
    if not extensions:
        return "portable", ""
    reason = ", ".join(sorted(extensions))
    if extensions - ADAPTABLE:
        return "harness-dependent", reason

    if "when_to_use" in fields:
        standard["description"] = f'{fields["description"]} {fields["when_to_use"]}'.strip()
        errors = validate_metadata(standard, folder)
        if errors:
            return "harness-dependent", f"{reason} (after folding into description: {errors[0]})"
    return "adaptable", reason


def scan(root):
    skills = {}
    for folder in sorted(root.iterdir()):
        if not folder.is_dir():
            continue
        # A removed skill can leave only ignored Python bytecode behind.
        if not any(path.is_file() and "__pycache__" not in path.parts for path in folder.rglob("*")):
            continue
        skills[folder.name] = classify(folder)
    if not skills:
        sys.exit(f"No skills found in {root}")
    return skills


def report(skills, base=None):
    counts = Counter(category for category, _ in skills.values())
    if base is not None:
        previous = Counter(category for category, _ in base.values())

    print("Agent Skills frontmatter")
    for name, (category, reason) in skills.items():
        print(f"{name:20} {category:18} {reason}".rstrip())
    print()
    for category in ("portable", "adaptable", "harness-dependent", "invalid"):
        count = counts[category]
        delta = f" ({count - previous[category]:+d} vs base)" if base is not None else ""
        print(f"{category:18} {count}/{len(skills)}{delta}")
    return bool(counts["invalid"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", type=Path, help="Compare counts with this skills directory")
    args = parser.parse_args()
    sys.exit(report(scan(SKILLS), scan(args.base) if args.base else None))
