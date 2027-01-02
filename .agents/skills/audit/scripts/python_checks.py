"""Optional Python evidence for the directory audit. Never import target modules."""

import ast
import fnmatch
import io
import re
import tokenize
import tomllib
from collections import Counter, defaultdict
from functools import cache
from pathlib import Path


WORDS = re.compile(r"[A-Za-z_]\w*", re.ASCII)
SHEBANG = re.compile(rb"^#![^\n]*[/\s]python(?:\d+(?:\.\d+)*)?(?:\s|$)")
DIRECTIVE = re.compile(r"#\s*(noqa|(?:type|ty|pyright):\s*ignore)\b", re.I)


def is_python(path, data):
    return path.suffix == ".py" or (not path.suffix and SHEBANG.match(data[:256]))


def inventory(sizes, ceiling, hits):
    ordered = [{"file": p, "lines": n} for p, n in sorted(sizes.items(), key=lambda x: (-x[1], x[0]))]
    return {
        "files": len(sizes), "loc": sum(sizes.values()), "largest": next(iter(ordered), None),
        "over_ceiling": [row for row in ordered if ceiling and row["lines"] > ceiling],
        "near_ceiling": [row for row in ordered if ceiling and ceiling * .8 <= row["lines"] <= ceiling],
        **{key: sum(row["file"] in sizes for row in hits[key])
           for key in ("prose_control_flow", "noqa", "type_ignores", "any_or_cast")},
    }


def import_sites(tree):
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
                yield 0, alias.name, "", deferred, node.lineno
        elif isinstance(node, ast.ImportFrom):
            for alias in node.names:
                yield node.level, node.module or "", alias.name, deferred, node.lineno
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


def module_index(paths, roots):
    # A namespace package needs no __init__.py. Relative imports stay anchored to
    # their physical directory even when several source roots expose the same name.
    by_path = defaultdict(set)
    by_name = defaultdict(set)
    for path in paths:
        p = Path(path)
        if p.suffix != ".py":
            continue
        module = p.parent if p.name == "__init__.py" else p.with_suffix("")
        by_path[module].add(path)
        for root in module.parents:
            if root in roots:
                by_name[".".join(module.relative_to(root).parts)].add(path)
    return by_path, by_name


def import_graph(sites, owned, test_paths, roots, starts):
    by_path, by_name = module_index(sites, roots)
    local_names = {name.partition(".")[0] for name in by_name}
    eager = {p: set() for p in owned}
    all_edges = {p: set() for p in owned}
    callers = defaultdict(set)
    evidence, unresolved = [], []
    for path, imports in sites.items():
        source = Path(path)
        edges = set()
        for level, base, child, deferred, line in imports:
            name = ".".join(filter(None, (base, child)))
            if level:
                root = source.parents[level - 1] if level < len(source.parents) else None
                matches = set()
            else:
                matches = by_name.get(name) or by_name.get(base, set())
                # Standalone scripts can load siblings from their own directory.
                root = source.parent if source.parent not in by_path else None
            if not matches and root is not None:
                module = root.joinpath(*base.split(".")) if base else root
                matches = by_path.get(module / child) or by_path.get(module, set())
            if len(matches) != 1:
                if level or matches or name.partition(".")[0] in local_names:
                    unresolved.append({"file": path, "line": line, "name": "." * level + name,
                                       "candidates": sorted(matches)})
                continue
            dest, = matches
            if dest == path:
                continue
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

    return {"top_level_cycles": cyclic_groups(eager), "deferred_cycles": deferred_groups,
            "imports": evidence, "unresolved_imports": unresolved,
            "entrypoint_reachability": entrypoint_reachability(owned, all_edges, callers, test_paths, starts)}


def entrypoint_reachability(owned, edges, callers, tests, starts):
    if not starts:
        return None
    reached = {path: reachable(edges, [path]) for path in starts}
    candidates = []
    for path in sorted(owned - starts):
        if Path(path).name == "__init__.py":
            continue
        users = [name for name in sorted(reached) if path in reached[name]]
        if len(users) <= 1:
            candidates.append({"file": path, "entrypoints": users, "test_callers": sorted(callers[path] & tests),
                               "other_callers": sorted(callers[path] - tests)})
    return candidates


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


def analyze_python(path, text, in_target, hits):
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
    return list(import_sites(tree)), definitions


@cache
def matches(parts, pattern):
    if not pattern:
        return not parts
    if pattern[0] == "**":
        return matches(parts, pattern[1:]) or bool(parts and matches(parts[1:], pattern))
    return bool(parts and fnmatch.fnmatchcase(parts[0], pattern[0]) and matches(parts[1:], pattern[1:]))


def strict_ty(config, paths):
    if not config or not paths:
        return None
    overrides = tomllib.loads(config).get("tool", {}).get("ty", {}).get("overrides", [])
    if not overrides:
        return None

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
            "percent": round(100 * len(covered) / len(paths), 1)}


class PythonChecks:
    def __init__(self, repo):
        self.repo = repo
        self.roots = {Path(".")}
        self.sites = {}
        self.definitions = []
        self.counts = Counter()
        self.mentions = Counter()
        self.packages = set()
        self.sizes = {}
        self.hits = {key: [] for key in ("prose_control_flow", "noqa", "type_ignores", "any_or_cast", "parse_errors")}

    def read(self, path, data, in_target):
        rel = path.relative_to(self.repo).as_posix()
        try:
            encoding, _ = tokenize.detect_encoding(io.BytesIO(data).readline)
            text = data.decode(encoding)
        except (UnicodeError, LookupError, SyntaxError) as error:
            self.hits["parse_errors"].append({"file": rel, "error": str(error)})
            text = data.decode(errors="replace")
        self.sizes[rel] = len(text.splitlines())
        words = WORDS.findall(text)
        self.counts.update(words)
        self.mentions.update(set(words) - {path.stem})
        for parent in Path(rel).parents:
            if parent.name == "src":
                self.roots.add(parent)
            if (self.repo / parent / "__init__.py").is_file():
                self.packages.add(parent)
        self.sites[rel], public = analyze_python(rel, text, in_target, self.hits)
        self.definitions.extend(public)
        return text

    def report(self, target, tests, starts, ceiling, config):
        sources = self.sizes.keys()
        owned = {p for p in sources if (self.repo / p).is_relative_to(target)}
        if missing := starts - owned:
            raise ValueError(f"expected Python entrypoints within the scanned target: {sorted(missing)}")
        if not owned:
            return None
        if target.is_dir() and target.relative_to(self.repo) not in self.packages:
            self.roots.add(target.relative_to(self.repo))
        self.roots.update(p.parent for p in self.packages if p.parent not in self.packages)
        paths = {p: self.sizes[p] for p in owned if p.endswith(".py")}
        tools = {p: self.sizes[p] for p in owned - paths.keys()}
        basenames = defaultdict(list)
        stems = defaultdict(list)
        for name in sorted(paths):
            stem = Path(name).stem
            if stem != "__init__":
                basenames[stem].append(name)
                stems[re.sub("[-_]", "", stem.lower())].append(name)
        helpers = []
        for name in sorted(sources & tests):
            path = Path(name)
            if path.name in {"__init__.py", "conftest.py"} or path.stem.startswith("test_") or path.stem.endswith("_test"):
                continue
            if not self.mentions[path.stem]:
                helpers.append(name)
        try:
            ty = strict_ty(config, paths)
        except (tomllib.TOMLDecodeError, AttributeError, TypeError) as error:
            self.hits["parse_errors"].append({"file": "pyproject.toml", "error": str(error)})
            ty = None
        return {
            "modules": inventory(paths, ceiling, self.hits),
            "tools": inventory(tools, ceiling, self.hits),
            "tool_paths": sorted(tools),
            "packages": sorted(p.as_posix() for p in self.packages if (self.repo / p).is_relative_to(target)),
            "source_roots": sorted(p.as_posix() for p in self.roots),
            "entrypoints": sorted(starts),
            **import_graph(self.sites, owned, tests, self.roots, starts),
            "duplicate_basenames": {k: v for k, v in basenames.items() if len(v) > 1},
            "twin_stems": {k: v for k, v in stems.items() if len({Path(p).stem for p in v}) > 1},
            "unused_public_symbol_candidates": [d for d in self.definitions if self.counts[d["symbol"]] == 1],
            "orphan_helper_candidates": helpers,
            "strict_ty": ty,
            **self.hits,
        }
