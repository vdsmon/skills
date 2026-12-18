#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/tools:$PATH"
mkdir -p "$HOME" "$tmp/tools"

cat > "$tmp/tools/orca" <<'PY'
#!/usr/bin/env python3
import json
import sys
from pathlib import Path

home = Path.home()
state = home / "plugin.json"
args = sys.argv[1:]
if args == ["plugin", "list", "--json"]:
    plugins = [json.loads(state.read_text())] if state.exists() else []
    print(json.dumps({"ok": True, "result": {"plugins": plugins}}))
else:
    if args[:2] == ["plugin", "install"]:
        folder = Path(args[2])
    else:
        installed = json.loads(state.read_text())
        assert args == ["plugin", "update", installed["pluginKey"]], args
        folder = Path(installed["source"]["reference"])
    manifest = json.loads((folder / "orca-plugin.json").read_text())
    state.write_text(json.dumps({"pluginKey": "local." + manifest["id"], "version": manifest["version"],
                                 "source": {"kind": "local-path", "reference": str(folder)}}))
    print(" ".join(args))
PY

cat > "$tmp/tools/codex" <<'PY'
#!/usr/bin/env python3
import hashlib
import json
import re
import sys
from pathlib import Path

assert sys.argv[1:] == ["app-server", "--stdio"]
home = Path.home()
path = home / ".codex/hooks.json"
state = home / "trust.json"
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
chmod +x "$tmp/tools/codex" "$tmp/tools/orca"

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
for directory in [".agents/skills", "hooks", "bin", "orca"]:
    shutil.copytree(root / directory, repo / directory)
skill_homes = [home / p for p in [".agents/skills", ".claude/skills", ".gemini/config/skills"]]
crew = home / ".local/bin/crew"
claude = home / ".claude/settings.json"
codex = home / ".codex/hooks.json"
agy = home / ".gemini/config/hooks.json"
state = home / "trust.json"
plugin = home / "plugin.json"


def run(*args, cwd=repo, check=True):
    return subprocess.run(args, cwd=cwd, text=True, capture_output=True, check=check)


def install(cwd=repo, error=None):
    result = run(cwd / "install", cwd=cwd, check=False)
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
keep = checkout_command("keep-chief.sh")
stale = checkout_command("retired.sh")
claude_settings = {"permissions": {"allow": []}, "hooks": {
    "SessionStart": [other, {"matcher": "compact", "hooks": [command("/foreign"), command(keep, additionalContextLimit=0)]}],
    "Stop": [orca]}}
recovery = "chezmoi apply ~/.claude/settings.json\n  orca agent hooks on\n  ./install"
install(error=recovery)
write(claude, {**claude_settings, "hooks": {**claude_settings["hooks"], "Stop": [{"hooks": [command(stale)]}]}})
install(error=recovery)
write(claude, claude_settings)
assert not crew.exists()
print("ok   missing and stale Claude hooks stop with the ordered recovery commands")

skills = sorted(path.parent for path in (repo / ".agents/skills").glob("*/SKILL.md"))
# A removed skill can leave an ignored Python cache in a long-lived checkout.
(repo / ".agents/skills/retired/scripts/__pycache__").mkdir(parents=True)
collision = skill_homes[-1] / skills[-1].name
collision.parent.mkdir(parents=True)
collision.symlink_to(home / "foreign-skill")
install(error=str(collision))
assert collision.readlink() == home / "foreign-skill" and not crew.exists()
collision.unlink()
crew.parent.mkdir(parents=True)
crew.write_text("foreign crew")
install(error=str(crew))
assert crew.read_text() == "foreign crew"
crew.unlink()
print("ok   foreign skill and command collisions identified and preserved")

prior_codex = {"otherSetting": 7, "hooks": {
    "SessionStart": [orca, other], "UserPromptSubmit": [other], "Stop": [orca]}}
write(codex, prior_codex)
codex.chmod(0o640)
orca_agy = {"enabled": True, "PreInvocation": [command("/orca/agy")], "Stop": [command("/orca/stop")]}
mixed = {"matcher": "*", "hooks": [command(stale), command("/foreign")]}
write(agy, {"orca-status": orca_agy, "shared": {"PreToolUse": [mixed]}, "obsolete": {"Stop": [command(stale)]}})
foreign_link = skill_homes[-1] / "foreign"
foreign_link.symlink_to(home / "foreign-source")
claude_before = claude.read_bytes(), claude.stat().st_mtime_ns
assert "Linked" in install()
for folder in skill_homes:
    assert not os.path.lexists(folder / "retired")
    for skill in skills:
        assert (folder / skill.name).is_symlink() and (folder / skill.name).resolve(strict=True) == skill
assert crew.is_symlink() and crew.resolve(strict=True) == repo / "bin/crew"
assert (claude.read_bytes(), claude.stat().st_mtime_ns) == claude_before
actual = read(codex)
assert actual["otherSetting"] == 7 and (codex.stat().st_mode & 0o777) == 0o640
expected = {"SessionStart": {"matcher": "compact", "hooks": [command(keep, additionalContextLimit=0)]},
            "PostCompact": {"hooks": [command(keep)]},
            "UserPromptSubmit": {"hooks": [command(keep, additionalContextLimit=0)]}}
assert actual["hooks"] == {**prior_codex["hooks"], **{
    event: prior_codex["hooks"].get(event, []) + [group] for event, group in expected.items()}}
assert read(agy) == {"orca-status": orca_agy, "shared": {"PreToolUse": [{"matcher": "*", "hooks": [command("/foreign")]}]},
                     "crew-chief-reminder": {"PreInvocation": [command(checkout_command("remind-chief.sh"), timeout=10)]}}
assert set(read(state)) == {f"{codex}:session_start:2:0", f"{codex}:post_compact:0:0", f"{codex}:user_prompt_submit:1:0"}
assert read(plugin)["source"]["reference"] == str(repo / "orca")
unchanged = snapshot()
assert install() == "" and snapshot() == unchanged
print("ok   all links resolve, hook events and matchers match each host, second install changes nothing")

shutil.rmtree(skills[-1])
decl = repo / "hooks/codex.json"
desired = read(decl)
del desired["hooks"]["PostCompact"]
write(decl, desired)
# A new foreign hook appended after crew already has its own position-based trust key.
before = read(codex)
before["hooks"]["UserPromptSubmit"].append(orca)
before["hooks"]["PostCompact"].append(other)
write(codex, before)
old_trust = read(state)
assert "Trusted 1 Codex hook" in install()
for folder in skill_homes:
    assert not os.path.lexists(folder / skills[-1].name)
assert foreign_link.readlink() == home / "foreign-source"
after = read(codex)["hooks"]
assert after["PostCompact"] == [{"hooks": []}, other]
assert after["UserPromptSubmit"] == [other, {"hooks": []}, orca, expected["UserPromptSubmit"]]
assert after["SessionStart"] == before["hooks"]["SessionStart"] and after["Stop"] == [orca]
new_key = f"{codex}:user_prompt_submit:3:0"
new_trust = read(state)
assert new_trust.keys() - old_trust.keys() == {new_key}
assert new_trust[new_key] != old_trust[f"{codex}:user_prompt_submit:1:0"]
unchanged = snapshot()
assert install() == "" and snapshot() == unchanged
print("ok   retired links and hooks removed, foreign positions preserved, moved crew hook trusted again")

mixed_codex = read(codex)
mixed_codex["hooks"]["Stop"] = [{"hooks": [command(stale), command("/foreign")]}]
write(codex, mixed_codex)
install(error="without shifting a later hook")
assert read(codex) == mixed_codex
write(codex, {**mixed_codex, "hooks": after})
print("ok   interleaved handlers in one Codex matcher stop before a foreign trust key can move")

manifest = repo / "orca/orca-plugin.json"
installed = read(plugin)
write(plugin, {**installed, "version": "0.0.1", "source": {"kind": "local-path", "reference": str(tmp / "elsewhere")}})
assert "plugin install" in install() and read(plugin) == installed
write(plugin, {**installed, "source": {"kind": "local-path", "reference": str(child / "orca")}})
assert "plugin install" in install() and read(plugin) == installed
assert install() == ""
write(manifest, {**read(manifest), "version": "1.10.0-rc.10"})
write(plugin, {**installed, "version": "1.10.0-rc.2"})
assert "plugin update" in install() and read(plugin)["version"] == "1.10.0-rc.10"
write(manifest, {**read(manifest), "version": "1.9.0"})
assert install() == "" and read(plugin)["version"] == "1.10.0-rc.10"
print("ok   Orca installs from this checkout, updates newer versions and keeps a newer installed panel")
PY
