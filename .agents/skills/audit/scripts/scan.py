#!/usr/bin/env python3
"""Map the files in a repository or directory without executing project code."""

import argparse
import fnmatch
import json
import os
import re
import subprocess
from collections import Counter, defaultdict
from pathlib import Path
from urllib.parse import unquote

from python_checks import PythonChecks, is_python


SKIP = {".git", ".hg", ".svn", ".venv", ".tox", ".mypy_cache", ".ruff_cache", ".pytest_cache", "__pycache__", "node_modules"}
ENV_KEY = re.compile(r"^\s*(?:export\s+)?([A-Z][A-Z0-9_]*)\s*=", re.M)
# Start once per token. Retrying every suffix is quadratic on bundled assets.
DOC_NAME = re.compile(r"(?<![\w.-])[\w.-]+\.md\b")
MAX_BYTES = 2 ** 21


def files(root, repo, excludes):
    def inaccessible(error):
        raise error

    def allowed(path):
        name = path.relative_to(repo).as_posix()
        return (path.name not in SKIP and not path.is_symlink()
                and not any(fnmatch.fnmatchcase(name if '/' in pat else path.name, pat) for pat in excludes))

    found = set()
    if any(not allowed(p) for p in (root, *root.parents) if p.is_relative_to(repo) and p != repo):
        return found
    if root.is_file():
        return {root}
    for directory, dirs, names in os.walk(root, onerror=inaccessible):
        parent = Path(directory)
        dirs[:] = [d for d in dirs if allowed(parent / d)]
        for name in names:
            path = parent / name
            if allowed(path) and path.is_file():
                found.add(path)
    return found


LINK = re.compile(r"\[[^\]]*\]\(\s*(<[^>]+>|(?:[^\s()]|\([^()]*\))+)(?:\s+['\"][^)]*['\"])?\s*\)")
CODE = re.compile(r"`([^`\n]+)`")
TEMPLATE = re.compile(r"<[^>]+>|\{[^}]+\}|\$\w+")


def markdown_paths(path, text, repo, target, hits):
    fence = ""
    for line, raw in enumerate(text.splitlines(), 1):
        stripped = raw.lstrip()
        marker = re.match(r"^(`{3,}|~{3,})", stripped)
        if fence:
            if stripped.rstrip().startswith(fence) and not stripped.rstrip().strip(fence[0]):
                fence = ""
            continue
        if marker:
            fence = marker[1]
            continue
        for match in LINK.finditer(CODE.sub("", raw)):
            name = match[1]
            if name.startswith("<") and name.endswith(">") and ("/" in name or "." in name):
                name = name[1:-1]
            if TEMPLATE.search(name) or re.match(r"^(?:[a-z][\w+.-]*:|/)", name, re.I):
                continue
            name = unquote(re.split(r"[?#]", name, maxsplit=1)[0])
            if name and not (path.parent / name).exists():
                hits["broken_md_links"].append({"file": path.relative_to(repo).as_posix(), "line": line, "path": name})
        for name in CODE.findall(raw):
            if not re.fullmatch(r"[\w./-]+/[\w./-]+\.[\w+-]+", name) or name.startswith("/"):
                continue
            roots = (repo, target, path.parent)
            # An unanchored example can describe a staged artifact outside the checkout.
            prefix = name.partition("/")[0]
            if any((root / prefix).is_dir() for root in roots) and not any((root / name).exists() for root in roots):
                hits["backtick_path_candidates"].append({"file": path.relative_to(repo).as_posix(), "line": line, "path": name})


def read_bytes(path):
    if path.stat().st_size > MAX_BYTES:
        return None, "too large"
    data = path.read_bytes()
    if b"\0" in data:
        return None, "binary"
    return data, None


def scan(repo, target, tests, extras, excludes, prefixes, legacy, ceiling, starts):
    target_files = files(target, repo, excludes)
    test_files = files(tests, repo, excludes) if tests else set()
    callers = set()
    for extra in extras:
        callers.update(files(extra, repo, excludes))

    def relative(p):
        return p.relative_to(repo).as_posix()

    inventory = defaultdict(list)
    skipped = {}
    over = []
    declared, env_refs, env_files = set(), set(), []
    doc_mentions = Counter()
    hits = {key: [] for key in ("broken_md_links", "backtick_path_candidates", "legacy")}
    python = PythonChecks(repo)
    config = repo / "pyproject.toml"
    ty = None
    inputs = target_files | test_files | callers
    for path in sorted(inputs):
        rel = relative(path)
        data, reason = read_bytes(path)
        if reason:
            skipped[rel] = reason
            continue
        owned = path in target_files
        suffix = path.suffix.lower()
        if suffix == ".env" or path.name == ".env" or path.name.startswith(".env."):
            if owned:
                env_files.append(rel)
                inventory[".env"].append(rel)
                declared.update(ENV_KEY.findall(data.decode(errors="replace")))
            continue
        if is_python(path, data):
            text = python.read(path, data, owned)
        else:
            try:
                text = data.decode()
            except UnicodeDecodeError:
                skipped[rel] = "not UTF-8"
                continue
        if path == config:
            ty = text
        doc_mentions.update(set(DOC_NAME.findall(text)) - {path.name})
        if not owned:
            continue
        kind = suffix or ("script" if data.startswith(b"#!") else "extensionless")
        inventory[kind].append(rel)
        if ceiling and (lines := len(text.splitlines())) > ceiling:
            over.append({"file": rel, "lines": lines})
        if suffix == ".md":
            markdown_paths(path, text, repo, target, hits)
        else:
            env_refs.update(re.findall(r"\b[A-Z][A-Z0-9_]*\b", text))
        if legacy:
            for number, line in enumerate(text.splitlines(), 1):
                for pattern in legacy:
                    if pattern.search(line):
                        hits["legacy"].append({"file": rel, "line": number, "pattern": pattern.pattern})

    prefixes = sorted(set(prefixes) | {k.split("_", 1)[0] + "_" for k in declared if "_" in k})
    children = defaultdict(list)
    subdirs = set()
    for p in sorted(target_files - {target}):
        children[p.parent].append(p)
        subdirs.update(p.parents[1:])
    if python.sizes and config not in inputs and config.is_file() and files(config, repo, excludes):
        data, reason = read_bytes(config)
        if data is not None:
            ty = data.decode(errors="replace")
        else:
            skipped[relative(config)] = reason
    test_paths = set(map(relative, test_files))
    return {
        "target": relative(target), "file_count": len(target_files),
        "inventory": dict(sorted(inventory.items())), "skipped": skipped, "excludes": excludes,
        "tests": sorted(test_paths), "callers": sorted(map(relative, callers - test_files - target_files)),
        "max_lines": ceiling, "over_ceiling": over,
        "single_file_dirs": [relative(ps[0]) for d, ps in children.items() if d != target and d not in subdirs and len(ps) == 1],
        "env_drift": {"prefixes": prefixes, "declarations": env_files,
                      "unused": sorted(declared - env_refs),
                      "undeclared": sorted(k for k in env_refs - declared if k.startswith(tuple(prefixes)) and not k.endswith("_"))},
        "orphan_markdown_candidates": [p for p in inventory[".md"] if not doc_mentions[Path(p).name]
                                       and Path(p).name not in {"README.md", "AGENTS.md", "SKILL.md"}],
        **hits,
        "python": python.report(target, test_paths, set(map(relative, starts)), ceiling, ty),
    }


def python_summary(lines, report, ceiling):
    columns = ["Python source", "Files"]
    if ceiling:
        columns.extend(["LOC", "Largest", "Over ceiling", "Near ceiling"])
    columns.extend(["Prose", "noqa", "Type ignores", "Any/cast"])
    lines.extend(["", "## Python checks", "", "| " + " | ".join(columns) + " |", "| --- " * len(columns) + "|"])
    for group in ("modules", "tools"):
        inv = report[group]
        row = [group, inv["files"]]
        if ceiling:
            biggest = inv["largest"]
            largest = f"`{biggest['file']}` ({biggest['lines']})" if biggest else "—"
            row.extend([inv["loc"], largest, len(inv["over_ceiling"]), len(inv["near_ceiling"])])
        row.extend(inv[key] for key in ("prose_control_flow", "noqa", "type_ignores", "any_or_cast"))
        lines.append("| " + " | ".join(map(str, row)) + " |")
    ty = report["strict_ty"]
    if ty:
        lines.extend(["", f"Strict ty override membership {len(ty['covered'])}/{ty['total']} modules "
                      f"({ty['percent']}% with an error rule)."])
    lines.extend(["", f"- {len(report['imports'])} resolved import sites within the target"])
    if gaps := report["unresolved_imports"]:
        lines.append(f"- {len(gaps)} unresolved or ambiguous local imports. Reachability may be incomplete.")
        for hit in gaps[:10]:
            lines.append(f"  - {hit['file']}:{hit['line']} — {hit['name']}")
    for key in ("top_level_cycles", "deferred_cycles"):
        for group in report[key]:
            lines.append(f"- {key.replace('_', ' ')} group — " + ", ".join(group))
    if report["entrypoints"]:
        lines.append("- Reachability from " + ", ".join(report["entrypoints"]))
    for key in ("prose_control_flow", "parse_errors"):
        for hit in report[key][:10]:
            lines.append(f"- {hit['file']}:{hit.get('line', '?')} — {hit.get('literal') or hit.get('error')}")


def markdown(report):
    lines = [f"# Audit inventory of `{report['target']}`", "",
             f"{report['file_count']} target files. Test scope includes {len(report['tests'])} files. "
             f"{len(report['callers'])} additional caller files.", "",
             "| Text type | Files | Example |", "| --- | ---: | --- |"]
    for kind, paths in report["inventory"].items():
        lines.append(f"| {kind} | {len(paths)} | `{paths[0]}` |")
    lines.extend(["", "## Candidates to verify", ""])
    lines.append(f"- {len(report['broken_md_links'])} unresolved Markdown links in this layout")
    for key in ("backtick_path_candidates", "orphan_markdown_candidates", "legacy"):
        if report[key]:
            lines.append(f"- {len(report[key])} {key.replace('_', ' ')}")
    for hit in report["broken_md_links"][:10]:
        lines.append(f"- {hit['file']}:{hit['line']} — {hit['path']}")
    for key in ("unused", "undeclared"):
        if names := report["env_drift"][key]:
            lines.append(f"- Possibly {key} environment names — " + ", ".join(names))
    if report["max_lines"]:
        lines.append(f"- {len(report['over_ceiling'])} files above the supplied {report['max_lines']}-line ceiling")
    if report["python"]:
        python_summary(lines, report["python"], report["max_lines"])
    lines.extend(["", "## Coverage", "",
                  "File inventory and text matches only outside Python. No project checks ran.",
                  f"Skipped {len(report['skipped'])} files across all inputs. See JSON for full paths and evidence."])
    for path, reason in list(report["skipped"].items())[:10]:
        lines.append(f"- `{path}` — {reason}")
    return "\n".join(lines) + "\n"


def save(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as stream:
        stream.write(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    parser.add_argument("--target", type=Path, default=Path("."))
    parser.add_argument("--entrypoint", type=Path, action="append", default=[], help="Python entry file in the target")
    parser.add_argument("--tests", type=Path)
    parser.add_argument("--extra-scan", type=Path, action="append", default=[], help="Additional caller directory")
    parser.add_argument("--exclude", action="append", default=[], help="Name glob at any depth, or a repo-relative glob with a slash")
    parser.add_argument("--env-prefix", action="append", default=[])
    parser.add_argument("--legacy-pattern", action="append", default=[], metavar="REGEX")
    parser.add_argument("--max-lines", type=int)
    parser.add_argument("--md-out", type=Path, help="Markdown report path in scratch")
    parser.add_argument("--json-out", type=Path, help="JSON report path in scratch")
    args = parser.parse_args()
    repo = args.repo.resolve()

    def inside(path):
        candidate = Path(os.path.abspath(repo / path))
        if (not candidate.is_relative_to(repo) or candidate.resolve() != candidate
                or not (candidate.is_dir() or candidate.is_file())):
            parser.error(f"expected a file or directory inside {repo}: {path}")
        return candidate

    if not repo.is_dir():
        parser.error("--repo must be a directory")
    if args.max_lines is not None and args.max_lines < 1:
        parser.error("--max-lines must be positive")
    outputs = [p.resolve() for p in (args.md_out, args.json_out) if p]
    if len(set(outputs)) != len(outputs):
        parser.error("Markdown and JSON need distinct report paths")
    try:
        for path in outputs:
            if path.exists():
                parser.error(f"choose fresh report paths: {path} already exists")
            if path.is_relative_to(repo):
                ignored = subprocess.run(["git", "-C", repo, "-c", "core.fsmonitor=false",
                                          "check-ignore", "-q", "--", path.relative_to(repo)],
                                         stderr=subprocess.DEVNULL)
                if ignored.returncode:
                    parser.error("choose Git-ignored report paths or a scratch directory outside --repo")
        patterns = [re.compile(p) for p in args.legacy_pattern]
        report = scan(repo, inside(args.target), inside(args.tests) if args.tests else None,
                      [inside(p) for p in args.extra_scan], args.exclude, args.env_prefix, patterns,
                      args.max_lines, [inside(p) for p in args.entrypoint])
        if args.json_out:
            save(args.json_out, json.dumps(report, indent=2) + "\n")
        if args.md_out:
            save(args.md_out, markdown(report))
        else:
            print(markdown(report), end="")
    except (OSError, re.error, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
