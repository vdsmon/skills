#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/tools:$PATH"
unset CODEX_HOME
mkdir -p "$HOME" "$tmp/tools"

cat > "$tmp/tools/codex" <<'PY'
#!/usr/bin/env python3
import hashlib
import json
import os
import re
import sys
from pathlib import Path

assert sys.argv[1:] == ["app-server", "--stdio"]
home = Path.home()
path = Path(os.environ.get("CODEX_HOME") or home / ".codex") / "hooks.json"
state = path.with_name("trust.json")
trusted = json.loads(state.read_text()) if state.exists() else {}
for line in sys.stdin:
    req = json.loads(line)
    method = req["method"]
    if method == "initialized":
        continue
    if method == "initialize":
        assert req["params"]["capabilities"]["experimentalApi"]
        result = {}
    elif method == "hooks/list":
        records = []
        for event, groups in json.loads(path.read_text())["hooks"].items():
            slug = re.sub(r"(?<!^)([A-Z])", r"_\1", event).lower()
            for i, group in enumerate(groups):
                for j, hook in enumerate(group["hooks"]):
                    key = f"{path}:{slug}:{i}:{j}"
                    digest = hashlib.sha256(json.dumps([key, hook]).encode()).hexdigest()
                    record = dict(eventName=event[:1].lower() + event[1:], matcher=group.get("matcher"),
                                  source="user", sourcePath=str(path), isManaged=False, handlerType="command",
                                  key=key, currentHash=digest, command=hook["command"],
                                  trustStatus="trusted" if trusted.get(key) == digest else "untrusted")
                    records.append(record)
                    records.append(dict(record, source="plugin", sourcePath=str(home / "plugin/hooks.json"),
                                        key="plugin:" + key, trustStatus="untrusted"))
        result = {"data": [{"hooks": records, "errors": [], "warnings": []}]}
    else:
        assert method == "config/batchWrite"
        for edit in req["params"]["edits"]:
            prefix, suffix = "hooks.state.", ".trusted_hash"
            assert edit["keyPath"].startswith(prefix) and edit["keyPath"].endswith(suffix)
            assert edit["mergeStrategy"] == "replace"
            key = json.loads(edit["keyPath"][len(prefix):-len(suffix)])
            trusted[key] = edit["value"]
        state.write_text(json.dumps(trusted))
        result = {}
    print(json.dumps({"id": req["id"], "result": result}), flush=True)
PY

chmod +x "$tmp/tools/codex"

python3 - "$root" "$tmp" <<'PY'
import json
import os
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

root, tmp = (Path(arg).resolve() for arg in sys.argv[1:])
home = Path.home().resolve()
repo = tmp / "main checkout"
repo.mkdir()
shutil.copy2(root / "install", repo)
for directory in [".agents/skills", "hooks"]:
    shutil.copytree(root / directory, repo / directory)
skill_homes = [home / p for p in [".agents/skills", ".claude/skills", ".gemini/config/skills"]]
hook_links = home / ".agents/hooks"
claude = home / ".claude/settings.json"
codex = home / ".codex/hooks.json"
orca_codex = home / "orca/codex/hooks.json"
agy = home / ".gemini/config/hooks.json"


def run(*args, cwd=repo, check=True, env=None):
    return subprocess.run(args, cwd=cwd, text=True, capture_output=True, check=check, env=env)


def install(cwd=repo, error=None, codex_home=""):
    result = run(cwd / "install", cwd=cwd, check=False, env={**os.environ, "CODEX_HOME": str(codex_home)})
    if error:
        assert result.returncode and error in result.stderr, result
    else:
        assert result.returncode == 0, result
    return result.stdout


def read(path):
    return json.loads(path.read_text())


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data))


def command(cmd, **options):
    return dict(type="command", command=cmd, **options)


def checkout_command(name):
    return shlex.quote(str(repo / "hooks" / name))


def link_command(name):
    return shlex.quote(str(hook_links / name))


def trust(path):
    state = path.with_name("trust.json")
    return read(state) if state.exists() else {}


def snapshot():
    return {p: (p.lstat().st_mtime_ns, p.read_bytes() if p.is_file() else None)
            for p in home.rglob("*") if p.is_file() or p.is_symlink()}


run("git", "init", "-q")
run("git", "add", ".")
run("git", "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgSign=false",
    "commit", "-qm", "Fixture checkout")
child = tmp / "child"
run("git", "worktree", "add", "-q", "--detach", child)
install(child, error=f"main checkout at {repo}")
assert not list(home.iterdir())
print("ok   child checkout refused before installation")

orca = {"hooks": [command("/orca/status")]}
other = {"matcher": "*", "hooks": [command("/elsewhere/report")]}
keep = link_command("keep-role.sh")
direct = checkout_command("keep-role.sh")
stale = checkout_command("retired.sh")


def claude_hooks(script, *stop):
    return {"permissions": {"allow": []}, "hooks": {
        "SessionStart": [other, {"matcher": "compact|fork",
                                 "hooks": [command("/foreign"), command(script, additionalContextLimit=0)]}],
        "Stop": [orca, *stop]}}


install(error="CODEX_HOME is", codex_home=home / "absent")
skills = sorted(path.parent for path in (repo / ".agents/skills").glob("*/SKILL.md"))
for collision in [skill_homes[-1] / skills[-1].name, hook_links / "keep-role.sh"]:
    collision.parent.mkdir(parents=True)
    collision.symlink_to(home / "foreign")
    install(error=f"Cannot link {collision}")
    assert [p for p in home.rglob("*") if not p.is_dir()] == [collision] and collision.readlink() == home / "foreign"
    collision.unlink()
print("ok   a missing CODEX_HOME and foreign skill and hook collisions stop before the first change")

# The layout before the hook links: each configuration names the checkout's scripts, and a skill has gone since.
# A removed skill can leave an ignored Python cache in a long-lived checkout.
(repo / ".agents/skills/retired/scripts/__pycache__").mkdir(parents=True)
for folder in skill_homes:
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "retired").symlink_to(repo / ".agents/skills/retired")
    (folder / "foreign").symlink_to(home / "foreign-source")
(hook_links / "foreign.sh").write_text("foreign")
foreign = command(link_command("foreign.sh"))
old_group = {"matcher": "compact", "hooks": [command(direct, additionalContextLimit=0)]}
live = {
    codex: {"otherSetting": 7, "hooks": {
        "SessionStart": [orca, old_group, other], "UserPromptSubmit": [other], "Stop": [orca]}},
    orca_codex: {"hooks": {"SessionStart": [other, old_group], "Stop": [other, {"hooks": [foreign]}]}},
}
for path, config in live.items():
    write(path, config)
    path.chmod(0o640)
orca_agy = {"enabled": True, "PreInvocation": [command("/orca/agy")], "Stop": [command("/orca/stop")]}
mixed = {"matcher": "*", "hooks": [command(stale), command("/foreign")]}
write(agy, {"orca-status": orca_agy, "shared": {"PreToolUse": [mixed]},
            "retired-reminder": {"PreInvocation": [command(checkout_command("remind-role.sh"), timeout=10)]}})

recovery = "chezmoi apply ~/.claude/settings.json\n  orca agent hooks on\n  ./install"
configs = [codex, orca_codex, agy]
before = [path.read_bytes() for path in configs]
for settings in [None, claude_hooks(direct), claude_hooks(keep, {"hooks": [command(stale)]}),
                 claude_hooks(keep, {"hooks": [command(link_command("retired.sh"))]})]:
    if settings:
        write(claude, settings)
    install(error=recovery)
    assert (hook_links / "keep-role.sh").resolve(strict=True) == repo / "hooks/keep-role.sh"
    assert [path.read_bytes() for path in configs] == before
    assert all((folder / "retired").is_symlink() for folder in skill_homes)
print("ok   missing and stale Claude hooks stop with the recovery commands, once the links they will name exist")

write(claude, claude_hooks(keep))
unchanged = snapshot()
output = install()
assert f"Codex home: {codex.parent}\n" in output and "Trusted 1 Codex hook" in output, output
after = snapshot()
assert all(after[path] == unchanged[path] for path in [claude, orca_codex]) and not trust(orca_codex)
for folder in skill_homes:
    assert not os.path.lexists(folder / "retired") and (folder / "foreign").readlink() == home / "foreign-source"
    for skill in skills:
        assert (folder / skill.name).is_symlink() and (folder / skill.name).resolve(strict=True) == skill
assert {link.name for link in hook_links.iterdir()} == {"foreign.sh", "keep-role.sh", "remind-role.sh"}
new_group = {"matcher": "compact", "hooks": [command(keep, additionalContextLimit=0)]}
assert read(codex) == {"otherSetting": 7, "hooks": {
    "SessionStart": [orca, {"hooks": []}, other, new_group], "UserPromptSubmit": [other], "Stop": [orca]}}
assert codex.stat().st_mode & 0o777 == 0o640 and set(trust(codex)) == {f"{codex}:session_start:3:0"}
group, = read(repo / "hooks/antigravity.json")
assert read(agy) == {"orca-status": orca_agy, "shared": {"PreToolUse": [{"matcher": "*", "hooks": [command("/foreign")]}]},
                     group: {"PreInvocation": [command(link_command("remind-role.sh"), timeout=10)]}}
unchanged = snapshot()
assert install() == f"Codex home: {codex.parent}\n" and snapshot() == unchanged
print("ok   direct hook entries become links, foreign entries stay in place, a second run changes nothing")

output = install(codex_home=orca_codex.parent)
assert f"Codex home: {orca_codex.parent}\n" in output and "Trusted 1 Codex hook" in output, output
after = snapshot()
assert {path for path in after if after[path] != unchanged.get(path)} == {orca_codex, orca_codex.with_name("trust.json")}
assert read(orca_codex) == {"hooks": {"SessionStart": [other, new_group], "Stop": [other, {"hooks": [foreign]}]}}
assert orca_codex.stat().st_mode & 0o777 == 0o640 and set(trust(orca_codex)) == {f"{orca_codex}:session_start:1:0"}
assert install(codex_home=orca_codex.parent) == f"Codex home: {orca_codex.parent}\n" and snapshot() == after
print("ok   a run for another Codex home changes and trusts that home alone")

shutil.rmtree(skills[-1])
retired = hook_links / "retired.sh"
retired.symlink_to(repo / "hooks/retired.sh")
gone = {"hooks": [command(link_command("retired.sh"))]}
# A foreign hook appended after the checkout's own has its own position-based trust key.
for path in [codex, orca_codex]:
    config = read(path)
    config["hooks"]["SessionStart"].append(orca)
    config["hooks"].setdefault("UserPromptSubmit", []).append(gone)
    config["hooks"]["PostCompact"] = [gone]
    write(path, config)
old_trust = trust(codex)
# While a configuration cannot be cleaned, the link that it names stays.
broken = {**read(codex), "hooks": {**read(codex)["hooks"], "Stop": [{"hooks": [*gone["hooks"], command("/foreign")]}]}}
fixed = codex.read_bytes()
write(codex, broken)
install(error="without shifting a later hook")
assert read(codex) == broken and retired.is_symlink()
codex.write_bytes(fixed)
print("ok   interleaved handlers in one Codex matcher stop before a foreign trust key can move")

output = install()
assert "Trusted 1 Codex hook" in output and f"Removed {retired}" in output, output
assert not os.path.lexists(retired) and (hook_links / "foreign.sh").read_text() == "foreign"
for folder in skill_homes:
    assert not os.path.lexists(folder / skills[-1].name) and (folder / "foreign").is_symlink()
assert read(codex)["hooks"] == {"SessionStart": [orca, {"hooks": []}, other, {"hooks": []}, orca, new_group],
                                "UserPromptSubmit": [other], "Stop": [orca]}
new_key = f"{codex}:session_start:5:0"
new_trust = trust(codex)
assert new_trust.keys() - old_trust.keys() == {new_key}
assert new_trust[new_key] != old_trust[f"{codex}:session_start:3:0"]
install(codex_home=orca_codex.parent)
assert read(orca_codex)["hooks"] == {"SessionStart": [other, {"hooks": []}, orca, new_group],
                                     "Stop": [other, {"hooks": [foreign]}]}
unchanged = snapshot()
for path in [codex, orca_codex]:
    assert install(codex_home=path.parent) == f"Codex home: {path.parent}\n" and snapshot() == unchanged
print("ok   retired links and hooks leave both Codex homes, foreign positions stay, moved hooks are trusted again")
PY
