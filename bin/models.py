#!/usr/bin/env python3
"""Resolve the newest model of each family and tier from Orca's live catalog, without launching one.

  crew model [--json]                             every available tier, by family
  crew model <family> [--json]                    one family: claude, gpt (codex) or gemini (antigravity)
  crew model [<family>] <alias> [--id | --json]   one tier, such as opus, astra or neon

Exit 1: the catalog has no such model. Exit 2: bad usage.
"""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

CLAUDE = r"claude-{}-(\d+(?:-\d+)*)"
GPT = r"gpt-(\d+(?:\.\d+)*)-{}"
GEMINI = r"gemini-(?:(\d+(?:\.\d+)*)-)?{}"
# Family: its Orca agent, its model ID pattern and its tiers.
FAMILIES = {
    "claude": ("claude", CLAUDE, ("opus", "fable", "sonnet", "haiku", "mythos")),
    "gpt": ("codex", GPT, ("astra", "sol", "terra", "luna")),
    "gemini": ("antigravity", GEMINI, ("neon", "carbon", "helium", "hydrogen")),
}
EFFORTS = ("low", "medium", "high", "xhigh", "max", "ultra", "persistent")


def normalize_agent(name):
    """The Orca agent behind a family or agent name."""
    for family, (agent, _, _) in FAMILIES.items():
        if name in (family, agent):
            return agent
    raise ValueError(f"'{name}' is not a model family: one of claude, gpt|codex, gemini|antigravity")


def family_of(name):
    return next((family for family, (agent, _, _) in FAMILIES.items() if name in (family, agent)), None)


def model_agent(model_id):
    """The Orca agent of the family that made a model, whichever agent runs it, or None for an unknown ID."""
    return next((agent for family, (agent, _, tiers) in FAMILIES.items()
                 if model_id.startswith(family + "-") or model_id in tiers), None)


def cli():
    if os.environ.get("ORCA_CLI_COMMAND"):
        return os.environ["ORCA_CLI_COMMAND"]
    if os.environ.get("ORCA_DEV_REPO_ROOT"):
        return "orca-dev"
    if sys.platform.startswith("linux") and not os.environ.get("ORCA_TERMINAL_HANDLE"):
        return "orca-ide"
    return "orca"


def codex_cache():
    """The models Codex itself last listed, in the shape of Orca's catalog."""
    home = Path(os.environ.get("CODEX_HOME") or "~/.codex").expanduser()
    try:
        models = json.loads((home / "models_cache.json").read_text())["models"]
        return [{"agent": "codex", "models": [
            {"id": model["slug"],
             "efforts": [{"value": level["effort"]} for level in model.get("supported_reasoning_levels") or []]}
            for model in models if model.get("visibility") == "list"
        ]}]
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return []


STALE_WORKSPACE_VARS = ("ORCA_WORKTREE_ID", "ORCA_WORKSPACE_ID", "ORCA_TERMINAL_HANDLE", "ORCA_PANE_ID")


def _query_orca(env=None):
    # Orca can wait for a provider to list its models on the first query.
    proc = subprocess.run([cli(), "agent", "models", "--environment", "local", "--json"], stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, timeout=60, env=env)
    return proc.returncode, json.loads(proc.stdout)


def load_catalog():
    """Orca's [{agent, models}] list. Only when Orca cannot answer, GPT alone from Codex's own cache."""
    try:
        rc, response = _query_orca()
        error = response.get("error") if isinstance(response, dict) else None
        if ((rc != 0 or not response.get("ok")) and isinstance(error, dict)
                and error.get("code") == "selector_not_found"
                and any(var in os.environ for var in STALE_WORKSPACE_VARS)):
            # A shell can inherit a deleted workspace selector; retry against the local host catalog.
            clean = {k: v for k, v in os.environ.items() if k not in STALE_WORKSPACE_VARS}
            rc, response = _query_orca(env=clean)
        if rc == 0 and response["ok"] and isinstance(response["result"], list):
            return response["result"]
        reason = response.get("error") or f"exit {rc}"
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.TimeoutExpired) as err:
        reason = err
    print(f"crew model: Orca listed no models ({reason}); only GPT can resolve, from Codex's cache", file=sys.stderr)
    return codex_cache()


def rank(version):
    """Numeric order. A trailing date marks a snapshot, which loses to the plain ID of the same version."""
    parts = [int(part) for part in re.split(r"[.-]", version or "") if part]
    date = parts.pop() if parts and parts[-1] >= 10_000_000 else None
    return tuple(parts), date is None, date or 0


def efforts_of(model):
    return [effort["value"] for effort in model.get("efforts") or []]


def resolve(family_or_alias, alias=None, catalog=None):
    """The newest model of a tier as {family, agent, alias, id, efforts}, or None."""
    if alias is None:
        alias = family_or_alias
        family = next((name for name, (_, _, tiers) in FAMILIES.items() if alias in tiers), None)
    else:
        family = family_of(family_or_alias)
    if not family or alias not in FAMILIES[family][2]:
        return None
    agent, pattern, _ = FAMILIES[family]
    pattern = pattern.format(alias)
    # Antigravity also lists Claude models, so a family is read only from its own agent.
    found = [(rank(match[1]), model) for entry in (load_catalog() if catalog is None else catalog)
             if entry.get("agent") == agent for model in entry.get("models") or []
             if (match := re.fullmatch(pattern, model["id"]))]
    if not found:
        return None
    model = max(found, key=lambda pair: pair[0])[1]
    return {"family": family, "agent": agent, "alias": alias, "id": model["id"],
            "efforts": efforts_of(model)}


def choose_effort(efforts, preferred):
    """The preferred effort, else the closest listed one below it, else the lowest listed; "" when none is listed."""
    listed = sorted(EFFORTS.index(effort) for effort in efforts if effort in EFFORTS)
    if not listed:
        return ""
    return EFFORTS[max((level for level in listed if level <= EFFORTS.index(preferred)), default=listed[0])]


def choose(family, alias, preferred, model="", effort=""):
    """The (model ID, effort) to launch a family's agent with. A model or effort passed in wins. ("", "") when the
    tier does not resolve. An effort of "" means the model takes none; a model its agent does not list keeps the
    preferred one, since nothing says what it takes."""
    if model and effort:
        return model, effort
    catalog = load_catalog()
    if not model:
        found = resolve(family, alias, catalog)
        if not found:
            return "", ""
        model = found["id"]
    agent = normalize_agent(family)
    listed = next((entry for group in catalog if group.get("agent") == agent
                   for entry in group.get("models") or [] if entry["id"] == model), None)
    return model, effort or (choose_effort(efforts_of(listed), preferred) if listed else preferred)


def line(model):
    return f"{model['agent']} {model['id']} efforts: {', '.join(model['efforts']) or 'none listed'}"


def main(args):
    flags = [arg for arg in args if arg.startswith("-")]
    names = [arg for arg in args if not arg.startswith("-")]
    family = family_of(names[0]) if names else None
    one_tier = len(names) == 2 or (len(names) == 1 and not family)
    if len(names) > 2 or flags not in ([], ["--json"], ["--id"]) or (flags == ["--id"] and not one_tier):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    if one_tier:
        model = resolve(*names)
        if not model:
            print(f"crew model: no model found for {' '.join(names)}", file=sys.stderr)
            return 1
        print({"--id": model["id"], "--json": json.dumps(model, indent=2)}.get("".join(flags), line(model)))
        return 0
    catalog = load_catalog()
    found = {}
    for name in [family] if family else FAMILIES:
        tiers = {alias: model for alias in FAMILIES[name][2] if (model := resolve(name, alias, catalog))}
        if tiers:
            found[name] = tiers
    if not found:
        print(f"crew model: no models found{' for ' + names[0] if names else ''}", file=sys.stderr)
        return 1
    if flags:
        print(json.dumps(found, indent=2))
        return 0
    for name, tiers in found.items():
        print(name)
        for alias, model in tiers.items():
            print(f"  {alias}: {line(model)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
