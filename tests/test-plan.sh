#!/usr/bin/env bash
# Offline checks for cut_briefs.py: a made-up plan with two builder items and one chief
# engineer item cuts into two briefs, each holding its For, the plan's purpose when it has
# one, the principle, its own fields, the ladder and the shared section in that order; the plan
# is never written; a plan with no builder item writes no brief and says so; a broken plan, or
# one that does not answer the ladder, writes nothing.
set -u
here=$(cd "$(dirname "$0")" && pwd)
cut="$here/../.agents/skills/plan/scripts/cut_briefs.py"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
line_of() { grep -n -F -- "$1" "$2" | head -1 | cut -d: -f1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/plan-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
plan="$tmp/plan.md"
cat > "$plan" <<'EOF'
# Plan: a toy kettle

## Principle

The kettle boils water and nothing else. PRINCIPLE-MARK

## What this is for

Tea for the office. PURPOSE-MARK

## Decisions

- The kettle is blue. DECISION-MARK

## The ladder

- Rung 1 Bench
  - Runs: one cup boiled on the bench. LADDER-MARK
  - Mocks or skips: the office.
  - Cannot tell: a day of use.
  - Time and cost: 2 minutes, free.
- Rung 2 Office
  - Runs: a day in the office.
  - Mocks or skips: nothing.
  - Cannot tell: a year of use.
  - Time and cost: not measured yet.
  - Built by: Work item 3.

Done means: Rung 2.

## Work

### Work item 1 Heater (builder)

- For: the water gets hot. FOR-ONE
- You own: `heater/`. OWN-ONE
- Where: the kettle repo. WHERE-ONE
- Work, in order:
  1. Wire the coil. STEP-ONE-A
  2. Add a thermostat. STEP-ONE-B
- Limits: no gas. LIMITS-ONE
- Done when: Rung 1: water reaches 100 C. DONE-ONE
- After: nothing.
- Runs with: Work item 2.

### Work item 2 Whistle (builder)

- For: someone hears the water boil. FOR-TWO
- After: nothing. AFTER-TWO
- You own: `whistle/`. OWN-TWO
- Where: the kettle repo. WHERE-TWO
- Work, in order:
  1. Shape the spout. STEP-TWO
- Limits: under 90 dB. LIMITS-TWO
- Done when: Rung 1: it whistles at 100 C. DONE-TWO
- Runs with: Work item 1.

### Work item 3 Assembly (chief engineer)

- For: one kettle. FOR-THREE
- You own: the case. OWN-THREE
- Done when: Rung 2 passes.
- After: Work item 1, Work item 2.

## Every brief

Shared words for every builder. SHARED-MARK

- **Commits.** One per item.

  A second paragraph inside the bullet.
- **No push.** Ever.
EOF
before=$(cksum < "$plan")

out="$tmp/briefs"
msg=$(python3 "$cut" "$plan" "$out"); rc=$?
check "exits 0" '[ $rc -eq 0 ]'
check "two briefs, one per builder item" '[ "$(ls "$out" | tr "\n" " ")" = "work-item-1.md work-item-2.md " ]'
check "prints the brief paths" '[ "$(echo "$msg" | wc -l | tr -d " ")" = 2 ]'
check "plan unchanged" '[ "$(cksum < "$plan")" = "$before" ]'

shared="$tmp/shared.md"
awk '/^## Every brief$/{on=1} on' "$plan" > "$shared"
for n in 1 2; do
  b="$out/work-item-$n.md"
  if [ "$n" = 1 ]; then mine=ONE; other=TWO; else mine=TWO; other=ONE; fi
  check "brief $n: starts with its For" 'head -1 "$b" | grep -q "^- For: .*FOR-$mine$"'
  check "brief $n: holds the principle" 'grep -q "PRINCIPLE-MARK" "$b"'
  for f in OWN WHERE LIMITS DONE; do
    check "brief $n: holds its $f field" 'grep -q "$f-$mine" "$b"'
  done
  check "brief $n: keeps the nested work list" 'grep -q "^  1\. .*STEP-$mine" "$b"'
  check "brief $n: holds Runs with" 'grep -q "^- Runs with: Work" "$b"'
  check "brief $n: For only once" '[ "$(grep -c "FOR-$mine" "$b")" = 1 ]'
  check "brief $n: order For < principle < fields < ladder < shared" '[ "$(line_of FOR-$mine "$b")" -lt "$(line_of PRINCIPLE-MARK "$b")" ] && [ "$(line_of PRINCIPLE-MARK "$b")" -lt "$(line_of OWN-$mine "$b")" ] && [ "$(line_of DONE-$mine "$b")" -lt "$(line_of "## The ladder" "$b")" ] && [ "$(line_of LADDER-MARK "$b")" -lt "$(line_of SHARED-MARK "$b")" ]'
  check "brief $n: holds the ladder whole, Done means included" '[ "$(grep -c "^- Rung " "$b")" = 2 ] && grep -q "^Done means: Rung 2\.$" "$b"'
  check "brief $n: ends with the shared section word for word" 'tail -n "$(wc -l < "$shared")" "$b" | diff -q - "$shared" >/dev/null'
  check "brief $n: nothing from the other items" '! grep -qE "[A-Z]+-$other|THREE" "$b"'
  check "brief $n: purpose section, heading included, right after For" '[ "$(sed -n "3,5p" "$b")" = "$(printf "## What this is for\n\nTea for the office. PURPOSE-MARK")" ] && [ "$(line_of PURPOSE-MARK "$b")" -lt "$(line_of PRINCIPLE-MARK "$b")" ]'
  check "brief $n: nothing from decisions" '! grep -q "DECISION-MARK" "$b"'
done

check "an After field leaves the For field's cut intact" '[ "$(sed -n 2p "$out/work-item-2.md")" = "" ] && [ "$(grep -c "AFTER-TWO" "$out/work-item-2.md")" = 1 ] && [ "$(line_of AFTER-TWO "$out/work-item-2.md")" -gt "$(line_of "### Work item 2" "$out/work-item-2.md")" ]'

awk '/^## The ladder$/{skip=1; next} /^## /{skip=0} !skip' "$plan" > "$tmp/noladder.md"
err=$(python3 "$cut" "$tmp/noladder.md" "$tmp/broken" 2>&1); rc=$?
check "no ladder section: exits 1, names the one line that answers it, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qF "None, because <reason>." && [ ! -e "$tmp/broken" ]'
awk '/^## The ladder$/{print; skip=1; next} /^## /{skip=0} !skip' "$plan" > "$tmp/emptyladder.md"
python3 "$cut" "$tmp/emptyladder.md" "$tmp/broken" 2>/dev/null; rc=$?
check "empty ladder section: exits 1, writes nothing" '[ $rc -eq 1 ] && [ ! -e "$tmp/broken" ]'
awk '/^## The ladder$/{print; print ""; print "None, because the kettle is a toy."; skip=1; next} /^## /{print ""; skip=0} !skip' "$plan" > "$tmp/noneladder.md"
python3 "$cut" "$tmp/noneladder.md" "$tmp/noneladder" >/dev/null; rc=$?
check "a ladder of none: cuts, and the brief holds the line" '[ $rc -eq 0 ] && grep -q "^None, because the kettle is a toy\.$" "$tmp/noneladder/work-item-1.md"'

awk '/^## What this is for$/{skip=1; next} /^## /{skip=0} !skip' "$plan" > "$tmp/nopurpose.md"
python3 "$cut" "$tmp/nopurpose.md" "$tmp/nopurpose" >/dev/null; rc=$?
check "no purpose section: cuts as before, For then principle" '[ $rc -eq 0 ] && [ "$(sed -n 3p "$tmp/nopurpose/work-item-1.md")" = "## Principle" ] && ! grep -q "What this is for" "$tmp/nopurpose/work-item-1.md"'

sed 's/(builder)/(chief engineer)/' "$plan" > "$tmp/nobuilder.md"
msg=$(python3 "$cut" "$tmp/nobuilder.md" "$out"); rc=$?
check "no builder: exits 0" '[ $rc -eq 0 ]'
check "no builder: says so" 'echo "$msg" | grep -q "no builder item"'
check "no builder: no brief left in out-dir" '[ -z "$(ls "$out")" ]'

grep -v "FOR-TWO" "$plan" > "$tmp/nofor.md"
err=$(python3 "$cut" "$tmp/nofor.md" "$tmp/broken" 2>&1); rc=$?
check "builder item without For: exits 1" '[ $rc -eq 1 ]'
check "builder item without For: names the item" 'echo "$err" | grep -q "Work item 2 Whistle"'
check "builder item without For: writes nothing" '[ ! -e "$tmp/broken" ]'

sed 's/^### Work item /### Work /' "$plan" > "$tmp/oldheading.md"
err=$(python3 "$cut" "$tmp/oldheading.md" "$tmp/broken" 2>&1); rc=$?
check "a heading that says Work 1: exits 1, names the heading wanted, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qF "### Work item <n> <title> (<who>)" && [ ! -e "$tmp/broken" ]'

grep -v "^## Principle" "$plan" > "$tmp/noprinciple.md"
python3 "$cut" "$tmp/noprinciple.md" "$tmp/broken" 2>/dev/null; rc=$?
check "no principle section: exits 1, writes nothing" '[ $rc -eq 1 ] && [ ! -e "$tmp/broken" ]'

{ cat "$plan"; printf '\n## Decisions\n\n- Again.\n'; } > "$tmp/twice.md"
err=$(python3 "$cut" "$tmp/twice.md" "$tmp/broken" 2>&1); rc=$?
check "a section twice: exits 1, names its second line, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qE "line [0-9]+: second '"'"'## Decisions'"'"' section" && [ ! -e "$tmp/broken" ]'

# variant <name> <old> <new> [...]: the plan with each old text replaced, at $tmp/<name>.md.
variant() { python3 - "$plan" "$tmp/$1.md" "${@:2}" <<'PY'
import sys
s, pairs = open(sys.argv[1]).read(), sys.argv[3:]
for old, new in zip(pairs[::2], pairs[1::2]):
    assert old in s, old
    s = s.replace(old, new)
open(sys.argv[2], "w").write(s)
PY
}
# The checks below are the work items' and the ladder's, which page.py runs too through the
# same reader in plans.py: a plan with a hand-written page meets them here.
variant fenced "- Limits: no gas. LIMITS-ONE" $'- Limits: no gas. LIMITS-ONE\n\n  ```markdown\n- For: an example inside a fence. FENCED-FOR\n### Work item 9 Not an item (builder)\n  ```'
python3 "$cut" "$tmp/fenced.md" "$tmp/fenced" >/dev/null 2>"$tmp/err"; rc=$?
check "a fenced example with its own For and heading: cuts, the real For leads, the fence stays in the body" '[ $rc -eq 0 ] && head -1 "$tmp/fenced/work-item-1.md" | grep -q FOR-ONE && grep -q FENCED-FOR "$tmp/fenced/work-item-1.md" && [ ! -e "$tmp/fenced/work-item-9.md" ]'
python3 - "$plan" "$tmp/tbd.md" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
open(sys.argv[2], "w").write(re.sub(r"(## The ladder\n\n).*?(\n## Work)", r"\1TBD\n\2", s, flags=re.S))
PY
err=$(python3 "$cut" "$tmp/tbd.md" "$tmp/broken" 2>&1); rc=$?
check "a ladder that says TBD: exits 1, names the one line that answers it, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qF "None, because <reason>." && [ ! -e "$tmp/broken" ]'
variant unnamed "- Done when: Rung 2 passes." "- Done when: the kettle stands assembled."
err=$(python3 "$cut" "$tmp/unnamed.md" "$tmp/broken" 2>&1); rc=$?
check "the rung Done means names, named by no work item: exits 1, says so, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qF "no work item'"'"'s '"'"'- Done when:'"'"' names Rung 2" && [ ! -e "$tmp/broken" ]'
variant both "- After: nothing. AFTER-TWO" "- After: Work item 1. AFTER-TWO"
err=$(python3 "$cut" "$tmp/both.md" "$tmp/broken" 2>&1); rc=$?
check "an item that waits on and runs with the same item: exits 1, names both, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qF "Work item 2 Whistle both waits on and runs with Work item 1" && [ ! -e "$tmp/broken" ]'
variant norung "- Done when: Rung 1: water reaches 100 C. DONE-ONE" "- Done when: water reaches 100 C. DONE-ONE"
err=$(python3 "$cut" "$tmp/norung.md" "$tmp/broken" 2>&1); rc=$?
check "a builder whose Done when names no rung: exits 1, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qF "Work item 1 Heater: '"'"'- Done when:'"'"' names no rung" && [ ! -e "$tmp/broken" ]'
variant oneline $'- Rung 2 Office\n  - Runs: a day in the office.\n  - Mocks or skips: nothing.\n  - Cannot tell: a year of use.\n  - Time and cost: not measured yet.\n  - Built by: Work item 3.\n' $'- Rung 2 Office: a day in the office; nothing; a year of use.\n'
err=$(python3 "$cut" "$tmp/oneline.md" "$tmp/broken" 2>&1); rc=$?
check "a rung in the one-line shape: exits 1 as the page does, writes nothing" '[ $rc -eq 1 ] && echo "$err" | grep -qF "Rung 2 gives its facts in one line" && [ ! -e "$tmp/broken" ]'

check "plan as out-dir file refused" 'cp "$plan" "$tmp/work-item-1.md"; ! python3 "$cut" "$tmp/work-item-1.md" "$tmp" 2>/dev/null && grep -q FOR-ONE "$tmp/work-item-1.md"'
exit $fail
