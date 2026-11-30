#!/usr/bin/env bash
# Offline checks for the Orca panel (plugins/crew/orca): its own reader of the plan files gives what
# plans.py report --all --json gives on the same plans, edge cases included, so the two cannot drift
# apart; then, where the orca CLI is installed, the panel's own tests and check.
set -u
here=$(cd "$(dirname "$0")" && pwd)
plans="$here/../scripts/plans.py"
panel="$here/../orca"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

# The real node, resolved before HOME moves: a version manager's shim finds its installs from HOME.
node=$(node -p process.execPath 2>/dev/null || true)
orca=$(command -v orca || true)

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/panel-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CREW_PLANS="$tmp/home/.agents/plans" LC_ALL=C
unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID ANTIGRAVITY_CONVERSATION_ID
old="$HOME/.claude/plans"
mkdir -p "$CREW_PLANS" "$old"

# plan <folder> <name>: a plan file from stdin.
plan() { mkdir -p "$1/$2"; cat > "$1/$2/plan.md"; }

plan "$CREW_PLANS" kettle <<'EOF'
# kettle

Phase: building. The lid: next, then the whistle.
Waiting on: the reviewer: the diff: both halves
Repository: /tmp/kettle-repo
Held by: codex 019a2b3c-4d5e-6f70
Run: run_76e99b91d37a
Page: <https://claude.ai/artifact/kettle-1>. (second version)

## Principle

```
## Progress
- Work item 9: done.
```

## Progress

- Work item 1: done.
- Work item 2: done
- Work item 3: Done.
- Work item 4: under way. done soon

## Progress

- Work item 5: done.
EOF
touch "$CREW_PLANS/kettle/page.html"
plan "$CREW_PLANS" bare-holder <<'EOF'
# bare-holder

Phase: awaiting approval.
Held by: 567612ea-512e-4549-a00f-e7cc2c3f9a3c
Page: not yet
EOF
plan "$CREW_PLANS" victor-and <<'EOF'
# victor-and

Phase: grilling
Waiting on: Victor and Caique: round one
Held by: gemini 1234
EOF
plan "$CREW_PLANS" victoria <<'EOF'
# victoria

Phase: grilling.
Waiting on: Victoria: her review
Held by: codex not an id!
Page: see (https://example.com/a_(b)).
EOF
plan "$CREW_PLANS" fenced-head <<'EOF'
Some words before the title.
# fenced-head
```
Phase: building.
```
Phase: grilling. The second Phase line is not read.
Repository:
EOF
plan "$CREW_PLANS" no-phase <<'EOF'
# no-phase

Waiting on: Victor: something
EOF
plan "$CREW_PLANS" bad-phase <<'EOF'
# bad-phase

Phase: thinking.
EOF
plan "$CREW_PLANS" finished <<'EOF'
# finished

Phase: done. Shipped.
EOF
mkdir -p "$CREW_PLANS/latin1" && printf '# latin1\n\nPhase: grilling. caf\xe9\n' > "$CREW_PLANS/latin1/plan.md"
mkdir -p "$CREW_PLANS/crlf" && printf '# crlf\r\n\r\nPhase: building. Windows lines.\r\nWaiting on: Victor: a look\r\n\r\n## Progress\r\n\r\n- Work item 1: done.\r\n' > "$CREW_PLANS/crlf/plan.md"
mkdir -p "$CREW_PLANS/no-plan"
plan "$old" teapot <<'EOF'
# teapot

Phase: building.
Held by: claude 567612ea
EOF

can_strip=0
[ -n "$node" ] && "$node" --experimental-strip-types --no-warnings -e 'const x: number = 1' >/dev/null 2>&1 && can_strip=1

# compare: the panel's reader against plans.py, on the plans as they stand.
compare() {
  python3 "$plans" report --all --json > "$tmp/py.json" 2> "$tmp/py.err" || { cat "$tmp/py.err"; return 1; }
  "$node" --experimental-strip-types --no-warnings --input-type=module -e '
    const { readPlans } = await import(process.argv[1])
    process.stdout.write(JSON.stringify(readPlans()))
  ' "$panel/src/plans.ts" > "$tmp/ts.json" 2> "$tmp/ts.err" || { cat "$tmp/ts.err"; return 1; }
  python3 - "$tmp/py.json" "$tmp/ts.json" <<'PY'
import json, sys
py, ts = (json.load(open(p)) for p in sys.argv[1:])
fields = ("name", "path", "repository", "phase", "phase_text", "waiting_on", "waits_on_victor", "items_done",
          "items_total", "holder_agent", "holder_session", "run", "page", "old_folder")
want = [{k: p[k] for k in fields} for p in py["plans"]]
got = [{k: p[k] for k in fields} for p in ts["plans"]]
ok = want == got and py["unreadable"] == ts["unreadable"]
if not ok:
    print(json.dumps({"plans.py": want, "panel": got, "unreadable": [py["unreadable"], ts["unreadable"]]}, indent=1))
sys.exit(0 if ok else 1)
PY
}

if [ "$can_strip" -eq 1 ]; then
  echo "--- the panel reads the plans as plans.py does"
  check "every field and every unreadable file agrees, the old folder included" 'compare'
  check "the plans compared include the edge cases" '[ "$(python3 -c "import json; print(len(json.load(open(\"$tmp/py.json\"))[\"plans\"]))")" -eq 7 ]'
  check "the page beside a plan file is found, and only there" 'python3 -c "import json,sys; sys.exit([p[\"name\"] for p in json.load(open(sys.argv[1]))[\"plans\"] if p[\"local_page\"]] != [\"kettle\"])" "$tmp/ts.json"'
  CREW_PLANS="$old" check "with the plans home in the old folder, it is read once" 'compare'
  CREW_PLANS="$tmp/none" check "with no plans home yet, the old folder alone" 'compare'
else
  echo "skip the panel's reader: this node cannot run TypeScript (it needs node 22.6 or later)"
fi

if [ -n "$orca" ]; then
  echo "--- the panel's own tests and check"
  check "orca plugin test passes" '"$orca" plugin test "$panel" > "$tmp/test.out" 2>&1 || { tail -30 "$tmp/test.out"; false; }'
  check "orca plugin check passes" '"$orca" plugin check "$panel" > "$tmp/check.out" 2>&1 || { tail -30 "$tmp/check.out"; false; }'
else
  echo "skip orca plugin test and check: no orca CLI here"
fi

exit $fail
