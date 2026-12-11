#!/usr/bin/env python3
"""Inventory a Python source tree without importing or executing its code."""

import argparse
import ast
import fnmatch
import io
import json
import os
import re
import subprocess
import tokenize
import tomllib
from collections import Counter, defaultdict
from functools import cache
from pathlib import Path
from urllib.parse import unquote


SKIP = {".git", ".venv", ".tox", ".mypy_cache", ".ruff_cache", ".pytest_cache", "__pycache__", "node_modules"}
WORDS = re.compile(r"[A-Za-z_]\w*", re.ASCII)
SHEBANG = re.compile(rb"^#![^\n]*[/\s]python(?:\d+(?:\.\d+)*)?(?:\s|$)")
ENV_KEY = re.compile(r"^\s*(?:export\s+)?([A-Z][A-Z0-9_]*)\s*=", re.M)
DIRECTIVE = re.compile(r"#\s*(noqa|(?:type|ty|pyright):\s*ignore)\b", re.I)
DOC_NAME = re.compile(r"[\w.-]+\.md\b")
TEXT = {".md", ".json", ".toml", ".yaml", ".yml", ".sh", ".ini", ".cfg", ".txt", ".js", ".ts"}


def files(root, repo, excludes):
    def inaccessible(error):
        raise error

    def allowed(path):
        name = path.relative_to(repo).as_posix()
        return (path.name not in SKIP and not path.is_symlink()
                and not any(fnmatch.fnmatchcase(name, pat) for pat in excludes))

    found = set()
    if any(not allowed(p) for p in (root, *root.parents) if p.is_relative_to(repo) and p != repo):
        return found
    for directory, dirs, names in os.walk(root, onerror=inaccessible):
        parent = Path(directory)
        dirs[:] = [d for d in dirs if allowed(parent / d)]
        for name in names:
            path = parent / name
            if allowed(path) and path.is_file():
                found.add(path)
    return found


def python_tool(path):
    if path.suffix:
        return False
    with path.open("rb") as stream:
        return bool(SHEBANG.match(stream.readline(256)))


def inventory(sizes, ceiling, hits):
    ordered = [{"file": p, "lines": n} for p, n in sorted(sizes.items(), key=lambda x: (-x[1], x[0]))]
    return {
        "files": len(sizes), "loc": sum(sizes.values()), "largest": next(iter(ordered), None),
        "over_ceiling": [row for row in ordered if row["lines"] > ceiling],
        "near_ceiling": [row for row in ordered if ceiling * .8 <= row["lines"] <= ceiling],
        **{key: sum(row["file"] in sizes for row in hits[key])
           for key in ("prose_control_flow", "noqa", "type_ignores", "any_or_cast")},
    }


def module_name(path, repo, packages):
    # Use the outermost package so a package target keeps its own modules and nested packages.
    parents = list(path.relative_to(repo).parents)
    base = path.parent
    for parent in reversed(parents):
        if repo / parent in packages:
            base = (repo / parent).parent
            break
    parts = list(path.relative_to(base).with_suffix("").parts)
    if parts[-1] == "__init__":
        parts.pop()
    return base, ".".join(parts)


def import_sites(tree, package):
    guards = {"TYPE_CHECKING"}
    typing_modules = {"typing", "typing_extensions"}
    for node in tree.body:
        if isinstance(node, ast.ImportFrom) and node.module in typing_modules:
            guards.update(a.asname or a.name for a in node.names if a.name == "TYPE_CHECKING")
        if isinstance(node, ast.Import):
            typing_modules.update(a.asname or a.name for a in node.names if a.name in typing_modules)

    def runtime_condition(test):
        if isinstance(test, ast.Name) and test.id in guards:
            return False
        if (isinstance(test, ast.Attribute) and test.attr == "TYPE_CHECKING"
                and isinstance(test.value, ast.Name) and test.value.id in typing_modules):
            return False
        if isinstance(test, ast.UnaryOp) and isinstance(test.op, ast.Not):
            value = runtime_condition(test.operand)
            return None if value is None else not value
        if isinstance(test, ast.BoolOp):
            deciding_value = isinstance(test.op, ast.Or)
            if any(runtime_condition(term) is deciding_value for term in test.values):
                return deciding_value
        return None

    def visit(node, deferred):
        if isinstance(node, ast.Import):
            for alias in node.names:
                yield alias.name, "", deferred, node.lineno
        elif isinstance(node, ast.ImportFrom):
            parts = package.split(".") if package else []
            if node.level > len(parts):
                return
            prefix = parts[:len(parts) + 1 - node.level] if node.level else []
            if node.module:
                prefix.append(node.module)
            for alias in node.names:
                yield ".".join(prefix), alias.name, deferred, node.lineno
        elif isinstance(node, ast.If):
            condition = runtime_condition(node.test)
            for child in node.body:
                yield from visit(child, deferred or condition is False)
            for child in node.orelse:
                yield from visit(child, deferred or condition is True)
        else:
            deferred = deferred or isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
            for child in ast.iter_child_nodes(node):
                if not isinstance(child, ast.expr):
                    yield from visit(child, deferred)

    return visit(tree, False)


def reachable(graph, starts):
    seen = set(starts)
    stack = list(seen)
    while stack:
        for other in graph.get(stack.pop(), ()):
            if other not in seen:
                seen.add(other)
                stack.append(other)
    return seen


def cyclic_groups(graph):
    """Strongly connected components, iteratively so long import chains still fit."""
    seen = set()
    order = []
    reverse = defaultdict(set)
    for source, neighbors in graph.items():
        for other in neighbors:
            reverse[other].add(source)
        if source in seen:
            continue
        stack = [(source, False)]
        while stack:
            node, closing = stack.pop()
            if closing:
                order.append(node)
            elif node not in seen:
                seen.add(node)
                stack.append((node, True))
                stack.extend((other, False) for other in graph.get(node, ()) if other not in seen)
    groups = []
    while order:
        root = order.pop()
        if root not in seen:
            continue
        seen.remove(root)
        group = [root]
        for node in group:
            for other in reverse[node]:
                if other in seen:
                    seen.remove(other)
                    group.append(other)
        if len(group) > 1:
            groups.append(sorted(group))
    return sorted(groups)


def import_graph(modules, sites, owned, test_paths, repo, packages):
    by_name = defaultdict(list)
    for path, (root, name) in modules.items():
        if path.endswith(".py"):
            by_name[name].append((root, path))
    eager = {p: set() for p in owned}
    all_edges = {p: set() for p in owned}
    callers = defaultdict(set)
    evidence = []
    for path, imports in sites.items():
        root = modules[path][0]
        edges = set()
        for base, child, deferred, line in imports:
            name = ".".join(filter(None, (base, child)))
            candidates = by_name.get(name) or by_name.get(base, [])
            local = [p for r, p in candidates if r == root]
            matches = local or [p for r, p in candidates if r == repo or r / base.split(".")[0] in packages]
            if len(matches) != 1 or matches[0] == path:
                continue
            dest = matches[0]
            callers[dest].add(path)
            if path in owned and dest in owned:
                all_edges[path].add(dest)
                if not deferred:
                    eager[path].add(dest)
                edges.add((line, dest, deferred))
        evidence.extend({"file": path, "line": n, "imports": dest, "deferred": d} for n, dest, d in sorted(edges))

    deferred_groups = []
    for group in cyclic_groups(all_edges):
        members = set(group)
        if any((all_edges[p] - eager[p]) & members for p in group):
            deferred_groups.append(group)

    return {"top_level_cycles": cyclic_groups(eager), "deferred_cycles": deferred_groups, "imports": evidence,
            "entrypoint_reachability": entrypoint_reachability(owned, all_edges, callers, test_paths)}


def entrypoint_reachability(owned, all_edges, callers, test_paths):
    starts = defaultdict(lambda: defaultdict(set))
    shared = set()
    for path in sorted(owned):
        parts = Path(path).with_suffix("").parts
        for i, part in enumerate(parts[:-1]):
            if part in {"steps", "entrypoints"}:
                if parts[i + 1] != "__init__":
                    starts[Path(*parts[:i])]["/".join(parts[i:i + 2])].add(path)
                break
        else:
            if Path(path).name != "__init__.py":
                shared.add(path)
    leaks = []
    for parent, groups in sorted(starts.items()):
        entrypoints = {name: reachable(all_edges, paths) for name, paths in groups.items()}
        for path in sorted(shared):
            if not Path(path).is_relative_to(parent):
                continue
            users = sorted(name for name, reached in entrypoints.items() if path in reached)
            if len(users) <= 1:
                leaks.append({"file": path, "entrypoints": users, "test_callers": sorted(callers[path] & test_paths),
                              "other_callers": sorted(callers[path] - test_paths)})
    return leaks


def python_hits(tree, path, text, hits):
    def hit(key, node, **detail):
        hits[key].append({"file": path, "line": node.lineno, **detail})

    for node in ast.walk(tree):
        if isinstance(node, ast.Compare):
            for left, op, right in zip([node.left, *node.comparators], node.ops, node.comparators):
                if isinstance(op, (ast.In, ast.NotIn)):
                    for arg in (left, right):
                        if isinstance(arg, ast.Constant) and isinstance(arg.value, str) and len(arg.value.split()) > 1:
                            hit("prose_control_flow", node, operation="membership", literal=arg.value[:80])
        elif isinstance(node, ast.Call):
            func = node.func
            name = getattr(func, "id", None) or getattr(func, "attr", None)
            if name == "cast":
                hit("any_or_cast", node, kind="cast")
            if name in {"startswith", "endswith"} and node.args:
                arg = node.args[0]
                if isinstance(arg, ast.Constant) and isinstance(arg.value, str) and len(arg.value.split()) > 1:
                    hit("prose_control_flow", node, operation=name, literal=arg.value[:80])
        elif getattr(node, "id", None) == "Any" or getattr(node, "attr", None) == "Any":
            hit("any_or_cast", node, kind="Any")
    if DIRECTIVE.search(text):
        for token in tokenize.generate_tokens(io.StringIO(text).readline):
            if token.type == tokenize.COMMENT:
                for match in DIRECTIVE.finditer(token.string):
                    kind = match[1].lower()
                    hits["noqa" if kind == "noqa" else "type_ignores"].append(
                        {"file": path, "line": token.start[0], "kind": kind})


def analyze_python(path, text, package, in_target, hits):
    try:
        tree = ast.parse(text, filename=path)
    except (SyntaxError, ValueError) as error:
        hits["parse_errors"].append({"file": path, "line": getattr(error, "lineno", None), "error": str(error)})
        return [], []

    definitions = []
    if in_target:
        python_hits(tree, path, text, hits)
        for node in tree.body:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                if not node.name.startswith("_") and node.name != "main":
                    definitions.append({"file": path, "line": node.lineno, "symbol": node.name})
    return list(import_sites(tree, package)), definitions


@cache
def matches(parts, pattern):
    if not pattern:
        return not parts
    if pattern[0] == "**":
        return matches(parts, pattern[1:]) or bool(parts and matches(parts[1:], pattern))
    return bool(parts and fnmatch.fnmatchcase(parts[0], pattern[0]) and matches(parts[1:], pattern[1:]))


def strict_ty(repo, paths):
    config = repo / "pyproject.toml"
    data = tomllib.loads(config.read_text()) if config.is_file() else {}
    overrides = data.get("tool", {}).get("ty", {}).get("overrides", [])

    covered = []
    for path in sorted(paths):
        parts = Path(path).parts
        rules = {}
        for override in overrides:
            include = override.get("include", ["**"])
            exclude = override.get("exclude", [])
            if (any(matches(parts, Path(p.lstrip("/")).parts) for p in include)
                    and not any(matches(parts, Path(p.lstrip("/")).parts) for p in exclude)):
                rules.update(override.get("rules", {}))
        if "error" in rules.values():
            covered.append(path)
    return {"covered": covered, "total": len(paths), "uncovered": sorted(paths.keys() - covered),
            "percent": round(100 * len(covered) / len(paths), 1) if paths else None}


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
            if not re.fullmatch(r"[\w./-]+/[\w./-]+\.(?:py|md|json|ya?ml|toml|env|sh|ts)", name) or name.startswith("/"):
                continue
            roots = (repo, target, path.parent)
            # An unanchored example can describe a staged artifact outside the checkout.
            prefix = name.partition("/")[0]
            if any((root / prefix).is_dir() for root in roots) and not any((root / name).exists() for root in roots):
                hits["backtick_path_candidates"].append({"file": path.relative_to(repo).as_posix(), "line": line, "path": name})


def scan(repo, target, tests, extras, excludes, prefixes, legacy, ceiling):
    target_files = files(target, repo, excludes)
    test_files = files(tests, repo, excludes) if tests else set()
    corpus = target_files | test_files
    for extra in extras:
        corpus.update(files(extra, repo, excludes))

    def relative(p):
        return p.relative_to(repo).as_posix()

    tools = {p for p in corpus if python_tool(p)}
    sources = tools | {p for p in corpus if p.suffix == ".py"}
    parents = {d for p in sources for d in p.parents if d.is_relative_to(repo)}
    packages = {d for d in parents if (d / "__init__.py").is_file() or d.name.endswith("_lib")}
    env_files = {p for p in target_files if p.suffix == ".env" or p.name == ".env" or p.name.startswith(".env.")}
    declared = set()
    for path in env_files:
        declared.update(ENV_KEY.findall(path.read_text(errors="replace")))
    prefixes = sorted(set(prefixes) | {k.split("_", 1)[0] + "_" for k in declared if "_" in k})
    env_refs = set()
    sizes = {}
    counts = Counter()
    helper_mentions = Counter()
    doc_mentions = Counter()
    defs = []
    sites = {}
    modules = {}
    hits = {key: [] for key in ("prose_control_flow", "noqa", "type_ignores", "any_or_cast",
                                "broken_md_links", "backtick_path_candidates", "legacy", "parse_errors")}
    for path in sorted(corpus):
        rel = relative(path)
        if path in env_files:
            continue
        if path not in sources and path.suffix.lower() not in TEXT:
            continue
        if path in sources:
            try:
                with tokenize.open(path) as stream:
                    text = stream.read()
            except (UnicodeError, SyntaxError) as error:
                hits["parse_errors"].append({"file": rel, "error": str(error)})
                text = path.read_text(errors="replace")
            sizes[rel] = len(text.splitlines())
            words = WORDS.findall(text)
            counts.update(words)
            helper_mentions.update(set(words) - {path.stem})
            root, name = module_name(path, repo, packages)
            modules[rel] = (root, name)
            package = name if path.name == "__init__.py" else name.rpartition(".")[0]
            sites[rel], public = analyze_python(rel, text, package, path in target_files, hits)
            defs.extend(public)
        else:
            text = path.read_text(errors="replace")
        doc_mentions.update(set(DOC_NAME.findall(text)) - {path.name})
        if path not in target_files:
            continue
        if path.suffix.lower() == ".md":
            markdown_paths(path, text, repo, target, hits)
        else:
            env_refs.update(re.findall(r"\b[A-Z][A-Z0-9_]*\b", text))
        if legacy:
            for number, line in enumerate(text.splitlines(), 1):
                for pattern in legacy:
                    if pattern.search(line):
                        hits["legacy"].append({"file": rel, "line": number, "pattern": pattern.pattern})

    owned = {relative(p) for p in sources & target_files}
    tool_paths = {relative(p) for p in tools & target_files}
    module_sizes = {p: sizes[p] for p in owned - tool_paths}
    test_sizes = {relative(p): sizes[relative(p)] for p in sources & test_files}
    helper_candidates = []
    for path in sorted(test_files & sources):
        if path.name in {"__init__.py", "conftest.py"} or path.stem.startswith("test_") or path.stem.endswith("_test"):
            continue
        if not helper_mentions[path.stem]:
            helper_candidates.append(relative(path))

    basenames = defaultdict(list)
    stems = defaultdict(list)
    for name in sorted(module_sizes):
        stem = Path(name).stem
        if stem != "__init__":
            basenames[stem].append(name)
            stems[re.sub("[-_]", "", stem.lower())].append(name)
    children = defaultdict(list)
    subdirs = set()
    for p in sorted(target_files):
        children[p.parent].append(p)
        subdirs.update(p.parents[1:])
    orphan_docs = [relative(p) for p in sorted(target_files) if p.suffix == ".md" and not doc_mentions[p.name]
                   and p.name not in {"README.md", "AGENTS.md", "SKILL.md"}]
    return {
        "target": relative(target), "file_count": len(target_files), "max_lines": ceiling,
        "modules": inventory(module_sizes, ceiling, hits),
        "tools": inventory({p: sizes[p] for p in tool_paths}, ceiling, hits),
        "tool_paths": sorted(tool_paths), "packages": sorted(relative(p) for p in packages if p.is_relative_to(target)),
        "single_file_dirs": [relative(ps[0]) for d, ps in children.items() if d != target and d not in subdirs and len(ps) == 1],
        **import_graph(modules, sites, owned, set(test_sizes), repo, packages),
        "duplicate_basenames": {k: v for k, v in basenames.items() if len(v) > 1},
        "twin_stems": {k: v for k, v in stems.items() if len({Path(p).stem for p in v}) > 1},
        "unused_public_symbol_candidates": [d for d in defs if counts[d["symbol"]] == 1],
        "env_drift": {"prefixes": prefixes, "declarations": sorted(relative(p) for p in env_files),
                      "unused": sorted(declared - env_refs),
                      "undeclared": sorted(k for k in env_refs - declared if k.startswith(tuple(prefixes)) and not k.endswith("_"))},
        **hits, "orphan_markdown_candidates": orphan_docs, "strict_ty": strict_ty(repo, module_sizes),
        "tests": {"files": len(test_sizes), "loc": sum(test_sizes.values()), "orphan_helper_candidates": helper_candidates,
                  "largest": sorted(test_sizes, key=lambda p: (-test_sizes[p], p))[:10]},
    }


def markdown(report):
    lines = [f"# Trellis scan of `{report['target']}`", "",
             "| Python source | Files | LOC | Largest | Over ceiling | Near ceiling | Prose | noqa | Type ignores | Any/cast |",
             "| --- | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |"]
    for group in ("modules", "tools"):
        inv = report[group]
        biggest = inv["largest"]
        largest = f"`{biggest['file']}` ({biggest['lines']})" if biggest else "—"
        counts = [inv[key] for key in ("prose_control_flow", "noqa", "type_ignores", "any_or_cast")]
        row = [group, inv["files"], inv["loc"], largest, len(inv["over_ceiling"]), len(inv["near_ceiling"]), *counts]
        lines.append("| " + " | ".join(map(str, row)) + " |")
    ty = report["strict_ty"]
    percent = "n/a" if ty["percent"] is None else f"{ty['percent']}%"
    lines.extend(["", f"Comparison ceiling {report['max_lines']} LOC. Strict ty override membership "
                  f"{len(ty['covered'])}/{ty['total']} modules, {percent} (matched overrides with an error rule).",
                  "", "## Review map", ""])
    for key in ("packages", "top_level_cycles", "deferred_cycles", "entrypoint_reachability",
                "prose_control_flow", "broken_md_links", "backtick_path_candidates", "unused_public_symbol_candidates",
                "orphan_markdown_candidates", "parse_errors"):
        lines.append(f"- {key.replace('_', ' ')}: {len(report[key])}")
    for key in ("top_level_cycles", "deferred_cycles"):
        for group in report[key]:
            lines.append(f"- {key.replace('_', ' ')} group: " + ", ".join(group))
    lines.extend(["", "## Sites to verify", ""])
    for key in ("prose_control_flow", "broken_md_links", "parse_errors"):
        for hit in report[key][:10]:
            detail = hit.get("literal") or hit.get("path") or hit.get("error")
            lines.append(f"- {hit['file']}:{hit.get('line', '?')} — {detail}")
    if not any(report[key] for key in ("prose_control_flow", "broken_md_links", "parse_errors")):
        lines.append("No prose branches, broken Markdown links or parse failures found.")
    lines.extend(["", "Read the JSON for all evidence, module and tool ceilings, import edges and caller scope."])
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    parser.add_argument("--target", type=Path, required=True)
    parser.add_argument("--tests", type=Path)
    parser.add_argument("--extra-scan", type=Path, action="append", default=[], help="Additional caller directory")
    parser.add_argument("--exclude", action="append", default=[], help="Repo-relative glob (directories prune a subtree)")
    parser.add_argument("--env-prefix", action="append", default=[])
    parser.add_argument("--legacy-pattern", action="append", default=[], metavar="REGEX")
    parser.add_argument("--max-lines", type=int, default=600)
    parser.add_argument("--md-out", type=Path, help="Markdown report path in scratch")
    parser.add_argument("--json-out", type=Path, help="JSON report path in scratch")
    args = parser.parse_args()
    repo = args.repo.resolve()

    def directory(path):
        resolved = (repo / path).resolve()
        if not resolved.is_relative_to(repo) or not resolved.is_dir():
            parser.error(f"expected a directory inside {repo}: {resolved}")
        return resolved

    if args.max_lines < 1:
        parser.error("--max-lines must be positive")
    outputs = [p.resolve() for p in (args.md_out, args.json_out) if p]
    if len(set(outputs)) != len(outputs):
        parser.error("Markdown and JSON need distinct report paths")
    try:
        for path in outputs:
            if path.is_relative_to(repo):
                ignored = subprocess.run(["git", "-C", repo, "check-ignore", "-q", "--", path.relative_to(repo)],
                                         stderr=subprocess.DEVNULL)
                if ignored.returncode:
                    parser.error("choose Git-ignored report paths or a scratch directory outside --repo")
        patterns = [re.compile(p) for p in args.legacy_pattern]
        report = scan(repo, directory(args.target), directory(args.tests) if args.tests else None,
                      [directory(p) for p in args.extra_scan], args.exclude, args.env_prefix, patterns, args.max_lines)
        if args.json_out:
            args.json_out.parent.mkdir(parents=True, exist_ok=True)
            args.json_out.write_text(json.dumps(report, indent=2) + "\n")
        if args.md_out:
            args.md_out.parent.mkdir(parents=True, exist_ok=True)
            args.md_out.write_text(markdown(report))
        else:
            print(markdown(report), end="")
    except (OSError, re.error, tomllib.TOMLDecodeError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
