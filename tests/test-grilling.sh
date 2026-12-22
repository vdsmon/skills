#!/usr/bin/env bash
# Offline checks for the grilling's record.py: start writes the skeleton under
# $CREW_PLANS (or ~/.agents/plans), holds it for the session, refuses a name that does
# not fit and leaves an existing record untouched; check
# refuses each failure it knows by line, prints its four lines in order, and reads
# nothing outside the Terms, Decisions, Open and Set aside sections.
set -u
here=$(cd "$(dirname "$0")" && pwd)
record="$here/../.agents/skills/grilling/scripts/record.py"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/grilling-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CREW_PLANS="$tmp/plans" CLAUDE_CODE_SESSION_ID=sess-g LC_ALL=C
unset ORCA_STRUCTURED_SESSION ORCA_CLI_COMMAND
mkdir -p "$HOME" "$tmp/work"
cd "$tmp/work" || exit 1
reminder='Before this round goes out, print "New words:" with each term in it that the user has not used or agreed to, or "New words: none". Agreed so far: the words above, and the words of the repo'"'"'s glossary when it has one.'

# run <args...>: sets rc, out (stdout), err (stderr), last (stdout's last line).
run() {
  python3 "$record" "$@" --agent claude > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
  out=$(cat "$tmp/stdout"); err=$(cat "$tmp/stderr"); last=$(tail -n 1 "$tmp/stdout")
}
# write <file>: the record from stdin.
write() { cat > "$1"; }

echo "--- start: a fresh record"
run start kettle "Tea for the office, & nothing / else."
file="$tmp/plans/kettle/plan.md"
check "start exits 0" '[ "$rc" -eq 0 ]'
check "last line is the file's path" '[ "$last" = "$file" ] && [ -f "$file" ]'
cat > "$tmp/expected.md" <<EOF
# kettle

Phase: grilling.
Repository: $tmp/work
Held by: claude sess-g

## Principle

Not proposed yet.

## What this is for

Tea for the office, & nothing / else.

## Example

## What I checked

## Terms

## Decisions

## Open

## Set aside
EOF
check "the skeleton is exact" 'cmp -s "$file" "$tmp/expected.md"'
check "start holds the record for the session" 'grep -qxF "Held by: claude sess-g" "$file"'
check "a fresh record is checked too" 'printf "%s\n" "$out" | head -n 1 | grep -qxF "0 settled · 0 open · 0 waiting · 0 set aside" && printf "%s\n" "$out" | grep -qxF "Next question: Q1"'
run start kettle words passed unquoted
check "the subject may come as several words" '[ "$rc" -eq 0 ] && [ "$last" = "$file" ]'
check "nothing written by a second start" 'cmp -s "$file" "$tmp/expected.md"'

echo "--- start: an existing record is left alone and checked"
write "$file" <<'EOF'
# kettle

Phase: grilling.

## Decisions

- **Q1. Colour.** Blue, by the user. Why: it matches the office.
EOF
cp "$file" "$tmp/before.md"
run start kettle "Another subject"
check "an existing record exits 0" '[ "$rc" -eq 0 ]'
check "an existing record is untouched" 'cmp -s "$file" "$tmp/before.md"'
check "its check runs, then the path" 'printf "%s\n" "$out" | head -n 1 | grep -qxF "1 settled · 0 open · 0 waiting · 0 set aside" && [ "$last" = "$file" ]'
printf '## Decisions\n\n- **Q1. Colour.** Blue.\n' >> "$file"; cp "$file" "$tmp/before.md"
run start kettle "Another subject"
check "an existing refused record exits 1, still ends with the path, untouched" '[ "$rc" -eq 1 ] && [ "$last" = "$file" ] && printf "%s" "$err" | grep -q "line 10: decision has no" && cmp -s "$file" "$tmp/before.md"'

echo "--- start: the name rule, and no session"
run start Big_Kettle "Tea."
check "a name that does not fit is refused before anything is created" '[ "$rc" -eq 1 ] && printf "%s" "$err" | grep -q "kebab-case" && [ ! -e "$tmp/plans/Big_Kettle" ]'
run start "$(printf 'k%.0s' $(seq 41))" "Tea."
check "a name over 40 characters is refused" '[ "$rc" -eq 1 ]'
CLAUDE_CODE_SESSION_ID= run start mug "Coffee."
check "with no session the record is written, named for its repository and held by no session" '[ "$rc" -eq 0 ] && grep -qxF "Repository: $tmp/work" "$last" && ! grep -q "^Held by:" "$last" && printf "%s" "$err" | grep -q "held by no session"'

echo "--- start: on its own, from a worktree, in an Orca chat"
cp "$record" "$tmp/alone.py"
python3 -I "$tmp/alone.py" start alone "Copied out of the repository." --session claude sess-x > "$tmp/stdout" 2>&1; rc=$?
check "the script runs with nothing beside it, held by the --session given" '[ "$rc" -eq 0 ] && grep -qxF "Held by: claude sess-x" "$tmp/plans/alone/plan.md"'
git init -q "$tmp/repo" && git -C "$tmp/repo" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m one && git -C "$tmp/repo" worktree add -q "$tmp/linked" 2>/dev/null
(cd "$tmp/linked" && run start linked "From a worktree.")
check "a record started in a worktree names the main checkout" 'grep -qxF "Repository: $tmp/repo" "$tmp/plans/linked/plan.md"'
printf '#!/bin/sh\necho "$*" >> "%s/renames"\n' "$tmp" > "$tmp/orca"; chmod +x "$tmp/orca"
ORCA_STRUCTURED_SESSION=1 ORCA_CLI_COMMAND="$tmp/orca" run start chatty "In an Orca chat."
ORCA_STRUCTURED_SESSION=1 ORCA_CLI_COMMAND="$tmp/orca" run start chatty "In an Orca chat."
check "an Orca chat is named after a fresh record, once" '[ "$(cat "$tmp/renames")" = "chat rename --name chatty --json" ]'

echo "--- start: ~/.agents/plans without CREW_PLANS"
CREW_PLANS= run start teapot "Pour."
check "default plans folder is ~/.agents/plans" '[ "$rc" -eq 0 ] && [ "$last" = "$HOME/.agents/plans/teapot/plan.md" ] && [ -f "$last" ]'

echo "--- check: a sound record, every printed line"
rec="$tmp/record.md"
write "$rec" <<'EOF'
# kettle

Phase: grilling.

## Principle

The kettle boils water and nothing else.

## Terms

- **boil** (the user's own word): water at 100 C. Agreed by the user on 2026-11-15.
- **whistle** (from the old kettle (the red one)): the sound at the boil. Agreed by the user on 2026-11-15. For the glossary.
- **spout** (proposed in round 2): where water leaves.

## Decisions

- **Q1. Colour.** Blue, by the user. Why: it matches the office.
- **Q2. Power.** 2 kW, by the architect.
  Why: the office circuit takes no more.
- **Handle.** Wood, by the user. Why: it stays cool.

## Open

- **Q3. Lid.** Hinged or loose.
- **Q4. Light.** On while it heats. Waits on Q3.
- **Q5. Timer.** A delay. Waits on Q3, Q4.

## Set aside

- A gas model, maybe one day after Q9.

## Work

- **Q1. Duplicate in a section check never reads.** No reason here.
- **Q99. A term-like line** with no shape at all.

## Every brief

- **word** with no source.
EOF
cp "$rec" "$tmp/before.md"
run check "$rec"
check "a sound record exits 0" '[ "$rc" -eq 0 ] && [ -z "$err" ]'
check "exactly four lines" '[ "$(printf "%s\n" "$out" | wc -l | tr -d " ")" -eq 4 ]'
check "line 1: the count, waiting apart from open" '[ "$(printf "%s\n" "$out" | sed -n 1p)" = "3 settled · 1 open · 2 waiting · 1 set aside" ]'
check "line 2: next question after every Q<n> the four sections name, none from other sections" '[ "$(printf "%s\n" "$out" | sed -n 2p)" = "Next question: Q10" ]'
check "line 3: only words agreed by the user, in order" '[ "$(printf "%s\n" "$out" | sed -n 3p)" = "Agreed words: boil, whistle" ]'
check "line 4: the reminder, word for word" '[ "$(printf "%s\n" "$out" | sed -n 4p)" = "$reminder" ]'
check "check never writes the record" 'cmp -s "$rec" "$tmp/before.md"'

echo "--- check: no agreed word yet"
printf '# x\n\nPhase: grilling.\n\n## Open\n\n- **Q2. Lid.** Hinged.\n' > "$rec"
run check "$rec"
check "Agreed words: none yet" '[ "$rc" -eq 0 ] && printf "%s\n" "$out" | grep -qxF "Agreed words: none yet" && printf "%s\n" "$out" | grep -qxF "Next question: Q3"'

echo "--- check: each refusal, named by line"
write "$rec" <<'EOF'
# x

Phase: grilling.

## Terms

- **boil**: water at 100 C. Agreed by the user on 2026-11-15.
- **steam** (): vapour. Agreed by the user on 2026-11-15.
- **lid** (round 1): Agreed by the user on 2026-11-15.
- **base** (round 1): the plate.

## Decisions

- **Q1. Colour.** Blue, by the user.
- **Q2. Power.** 2 kW. Why:
- **Q3. Size.** One litre. Why: .

## Open

- **Q2. Power again.** Asked twice.
EOF
run check "$rec"
check "a refused record exits 1 and prints no summary" '[ "$rc" -eq 1 ] && [ -z "$out" ]'
check "term with no source" 'printf "%s" "$err" | grep -q "line 7: term has no (<where it comes from>)"'
check "term with an empty source" 'printf "%s" "$err" | grep -q "line 8: term has no (<where it comes from>)"'
check "term with no meaning" 'printf "%s" "$err" | grep -q "line 9: term has no meaning"'
check "a sound term is not refused" '! printf "%s" "$err" | grep -q "line 10:"'
check "decision with no Why" 'printf "%s" "$err" | grep -q "line 14: decision has no \"Why:\""'
check "decision with nothing after Why" 'printf "%s" "$err" | grep -q "line 15: decision has nothing after \"Why:\"" && printf "%s" "$err" | grep -q "line 16: decision has nothing after \"Why:\""'
check "a question number used twice names both lines" 'printf "%s" "$err" | grep -q "line 15: Q2 appears more than once (lines 15, 20)" && printf "%s" "$err" | grep -q "line 20: Q2 appears more than once"'
check "a question that waits on a word counts as waiting" 'printf "## Open\n\n- **Q1. A.** x. Waits on the word \"keep rule\".\n- **Q2. B.** y.\n" > "$tmp/ww.md" && python3 "$record" check "$tmp/ww.md" 2>/dev/null | head -n 1 | grep -qxF "0 settled · 1 open · 1 waiting · 0 set aside"'
check "Waits on Q<n> is not a second use" 'printf "## Open\n\n- **Q1. A.** x.\n- **Q2. B.** y. Waits on Q1.\n" > "$tmp/w.md" && python3 "$record" check "$tmp/w.md" >/dev/null 2>&1'

echo "--- check: fences and later sections are never read"
write "$rec" <<'EOF'
# x

Phase: grilling.

## Decisions

- **Q1. Colour.** Blue. Why: it matches.

```
- **Q1. Fenced.** No reason.
## Open
- **Q1. Fenced open.** Twice.
```

## Every brief

- **Q1. Again.** No reason.

## Work

- **term** no source.
EOF
run check "$rec"
check "fenced items and other sections pass" '[ "$rc" -eq 0 ] && printf "%s\n" "$out" | head -n 1 | grep -qxF "1 settled · 0 open · 0 waiting · 0 set aside" && printf "%s\n" "$out" | grep -qxF "Next question: Q2"'

echo "--- usage"
run check "$tmp/missing.md"
check "an unreadable file exits 2" '[ "$rc" -eq 2 ]'
CODEX_THREAD_ID=019a-cx python3 "$record" start --agent codex cup-codex "A record held from Codex." > "$tmp/stdout" 2>&1
check "a record started from Codex is held by its Codex session" 'grep -qxF "Held by: codex 019a-cx" "$tmp/plans/cup-codex/plan.md"'
python3 "$record" start both "Tea." --agent claude --session claude sess-x > /dev/null 2> "$tmp/stderr"; rc=$?
check "naming the session twice exits 2 and creates nothing" '[ "$rc" -eq 2 ] && [ ! -e "$tmp/plans/both" ]'
python3 "$record" start odd "Tea." --session claude "not an id" > /dev/null 2>&1; rc=$?
check "a session id that does not fit exits 2 and creates nothing" '[ "$rc" -eq 2 ] && [ ! -e "$tmp/plans/odd" ]'
run start onlyname
check "start without a subject exits 2" '[ "$rc" -eq 2 ] && printf "%s" "$err" | grep -q "^usage:"'
run
check "no command exits 2" '[ "$rc" -eq 2 ]'

if [ "$fail" -ne 0 ]; then echo "test-grilling: FAILED"; exit 1; fi
echo "test-grilling: all passed"
exit 0
