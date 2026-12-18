#!/usr/bin/env bash
# Offline checks for plans.py: the commands that write a plan file's first lines and its
# Progress section, the Orca chat rename on hold, the role markers, and the report that reads
# every plan without ever failing on one.
set -u
here=$(cd "$(dirname "$0")" && pwd)
plans="$here/../bin/plans.py"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/plans-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CREW_PLANS="$tmp/plans" CLAUDE_CODE_SESSION_ID=sess-a LC_ALL=C
unset GIT_DIR GIT_WORK_TREE ORCA_STRUCTURED_SESSION ORCA_CLI_COMMAND
mkdir -p "$HOME" "$CREW_PLANS" "$tmp/work"
cd "$tmp/work" || exit 1

# run <args...>: sets rc, out (stdout), err (stderr). The session is Claude's, unless as= names another way.
run() {
  python3 "$plans" ${as---agent claude} "$@" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
  out=$(cat "$tmp/stdout"); err=$(cat "$tmp/stderr")
}
has() { printf '%s\n' "$1" | grep -qxF -- "$2"; }
# plan <name>: a plan written before this script, from stdin.
plan() { mkdir -p "$CREW_PLANS/$1"; cat > "$CREW_PLANS/$1/plan.md"; }
f="$CREW_PLANS/kettle/plan.md"

plan kettle <<'EOF'
# kettle

Status: the old sentence, which nothing reads.

## Principle

The kettle boils water.

```
## Progress
- Work item 9: done.
### Work item 9 Fenced, never counted
Phase: done.
```

## Work

### Work item 1 The body

### Work item 2 The lid
EOF

echo "--- hold"
run hold "$f"
check "hold exits 0" '[ "$rc" -eq 0 ]'
check "Repository and Held by go under the title, before the old Status line" '[ "$(sed -n 2,5p "$f")" = "
Repository: $tmp/work
Held by: claude sess-a
Status: the old sentence, which nothing reads." ]'
run hold "$f"
check "a second hold changes nothing" '[ "$(grep -c "^Held by:" "$f")" -eq 1 ] && [ "$(grep -c "^Repository:" "$f")" -eq 1 ]'
plan Bad_Name <<'EOF'
# Bad_Name

Phase: grilling.
EOF
cp "$CREW_PLANS/Bad_Name/plan.md" "$tmp/before.md"
run hold "$CREW_PLANS/Bad_Name/plan.md"
check "a name that does not fit is refused, naming the rule" '[ "$rc" -eq 1 ] && printf "%s" "$err" | grep -q "kebab-case (lowercase letters, digits and hyphens), at most 40 characters" && cmp -s "$tmp/before.md" "$CREW_PLANS/Bad_Name/plan.md"'
rm -rf "$CREW_PLANS/Bad_Name"
CLAUDE_CODE_SESSION_ID= run hold "$f"
check "hold without a session exits 2" '[ "$rc" -eq 2 ] && printf "%s" "$err" | grep -q -- "--session <agent> <id>"'

echo "--- phase"
run phase "$f" awaiting approval The page went out.
check "a two-word phase as separate words, with its sentence" '[ "$rc" -eq 0 ] && grep -qxF "Phase: awaiting approval. The page went out." "$f"'
check "Phase goes after the other first lines" '[ "$(sed -n 5p "$f")" = "Phase: awaiting approval. The page went out." ]'
run phase "$f" "building"
check "a quoted phase with no sentence" '[ "$rc" -eq 0 ] && grep -qxF "Phase: building." "$f" && [ "$(grep -c "^Phase:" "$f")" -eq 2 ]'
run phase "$f" done
check "done goes through close" '[ "$rc" -eq 1 ] && printf "%s" "$err" | grep -q "crew plans close"'
run phase "$f" dropped
check "dropped goes through close" '[ "$rc" -eq 1 ]'
run phase "$f" boiling
check "an unknown phase exits 2" '[ "$rc" -eq 2 ]'

echo "--- progress and item"
run progress "$f"
check "progress exits 0" '[ "$rc" -eq 0 ]'
check "one line per work item heading, none from the fence, before the section that holds them" '[ "$(awk "/^## Progress\$/ { n++ } n == 2" "$f" | sed "/^## Work\$/q")" = "## Progress

- Work item 1: not started.
- Work item 2: not started.

## Work" ]'
run item "$f" 1 under way the body is cast
check "item with a two-word state and a note" '[ "$rc" -eq 0 ] && grep -qxF -- "- Work item 1: under way. the body is cast" "$f"'
printf '\n### Work item 3 The whistle\n' >> "$f"
run progress "$f"
check "progress again adds the new work item and keeps the states" 'grep -qxF -- "- Work item 1: under way. the body is cast" "$f" && grep -qxF -- "- Work item 3: not started." "$f" && [ "$(grep -c "^- Work item [1-3]:" "$f")" -eq 3 ]'
run item "$f" 7 done
check "item for a work item with no line is refused" '[ "$rc" -eq 1 ]'
run item "$f" 2 "not started" "nothing yet."
check "a quoted state" 'grep -qxF -- "- Work item 2: not started. nothing yet." "$f"'
run item "$f" 2 finished
check "an unknown state exits 2" '[ "$rc" -eq 2 ]'

plan cup <<'EOF'
# cup
## Progress

## Work

### Work item 1 Only
EOF
run phase "$CREW_PLANS/cup/plan.md" grilling
run progress "$CREW_PLANS/cup/plan.md"
check "a title with no blank line and an empty Progress section from a template" '[ "$(cat "$CREW_PLANS/cup/plan.md")" = "# cup

Phase: grilling.

## Progress

- Work item 1: not started.

## Work

### Work item 1 Only" ]'
rm -rf "$CREW_PLANS/cup"

echo "--- wait and go"
run wait "$f" "Victor: the merge of #121"
check "wait sets the line" '[ "$rc" -eq 0 ] && grep -qxF "Waiting on: Victor: the merge of #121" "$f"'
run wait "$f" nobody
check "wait without a colon exits 2" '[ "$rc" -eq 2 ]'

echo "--- nothing else in the file changed"
cat > "$tmp/expected.md" <<EOF
# kettle

Repository: $tmp/work
Held by: claude sess-a
Phase: building.
Waiting on: Victor: the merge of #121
Status: the old sentence, which nothing reads.

## Principle

The kettle boils water.

\`\`\`
## Progress
- Work item 9: done.
### Work item 9 Fenced, never counted
Phase: done.
\`\`\`

## Progress

- Work item 1: under way. the body is cast
- Work item 2: not started. nothing yet.
- Work item 3: not started.

## Work

### Work item 1 The body

### Work item 2 The lid

### Work item 3 The whistle
EOF
check "the whole file is as expected" 'cmp -s "$f" "$tmp/expected.md" || diff "$tmp/expected.md" "$f"'

echo "--- report"
run report
check "report: this repository's plan, its work items, its wait and its holder" '[ "$out" = "<crew-plans>
Plans under way in $tmp/work:
- kettle · building · 0 of 3 done · waiting on Victor: the merge of #121 · held by this session
</crew-plans>" ]'
check "Victor waits only when one of the names listed is exactly his" 'python3 -c "import importlib.util as u, sys; s = u.spec_from_file_location(\"plans\", sys.argv[1]); m = u.module_from_spec(s); s.loader.exec_module(m); sys.exit(0 if [m.mentions_victor(w) for w in (\"Victor\", \"victor\", \"Victor and Caique\", \"Caique, Victor\", \"Caique & victor\", \"Ana+Victor\", \"victor-api\", \"Victor\x27s CI job\", \"Victoria\", \"Victor Hugo\")] == [True, True, True, True, True, True, False, False, False, False] else 1)" "$plans"'
run go "$f"
check "go removes the line" '[ "$rc" -eq 0 ] && ! grep -q "^Waiting on:" "$f"'
run go "$f"
check "go with nothing to remove exits 0" '[ "$rc" -eq 0 ]'

# Plans of other sessions and repositories, and files that are not readable.
plan teapot <<EOF
# teapot

Phase: grilling. Round two.
Repository: $tmp/work
Held by: claude sess-b
Page: https://claude.ai/artifact/teapot
EOF
plan mug <<EOF
# mug

Phase: building.
Repository: $tmp/work
Held by: claude 0123456789abcdef
EOF
plan saucer <<EOF
# saucer

Phase: awaiting approval.
Repository: $tmp/work
EOF
plan spoon <<'EOF'
# spoon

Phase: building.
Repository: /somewhere/else
Held by: sess-c
EOF
plan fork <<'EOF'
# fork

Phase: grilling.
Repository: /another/place
EOF
plan tray <<EOF
# tray

Phase: done. Merged.
Repository: $tmp/work
EOF
plan oldone <<'EOF'
# oldone

Status: approved by Victor.
EOF
plan oddone <<EOF
# oddone

Phase: simmering.
Repository: $tmp/work
EOF
mkdir -p "$CREW_PLANS/broken" && printf '# broken\n\nPhase: \xff\xfe.\n' > "$CREW_PLANS/broken/plan.md"
cp -R "$CREW_PLANS" "$tmp/plans-before"
run report
check "report: every case in one" '[ "$out" = "<crew-plans>
Plans under way in $tmp/work:
- kettle · building · 0 of 3 done · held by this session
- mug · building · held by another session (claude 01234567)
- saucer · awaiting approval · held by no session
- teapot · grilling · held by another session (claude sess-b) · https://claude.ai/artifact/teapot
2 plans under way in other repositories.
Not readable (Phase line not one of the five): oddone.
Not readable (cannot be read): broken.
Not readable (no Phase line): oldone.
</crew-plans>" ] && [ "$rc" -eq 0 ]'
check "report never writes a plan file" 'python3 "$plans" report >/dev/null && diff -r "$tmp/plans-before" "$CREW_PLANS" >/dev/null'
mkdir -p "$tmp/elsewhere"
out=$(cd "$tmp/elsewhere" && python3 "$plans" report --session claude sess-a)
check "another repository: nothing under way here, the others counted, the unreadable listed" '[ "$(printf "%s\n" "$out" | sed -n 2,3p)" = "No plan under way in $tmp/elsewhere.
6 plans under way in other repositories." ] && printf "%s\n" "$out" | grep -qxF "Not readable (no Phase line): oldone."'
out=$(cd "$tmp/elsewhere" && python3 "$plans" report --session claude sess-a | sed -n 2p; cd "$tmp/work" && CLAUDE_CODE_SESSION_ID= python3 "$plans" report --session claude sess-b | grep teapot)
check "--session names the session" 'printf "%s\n" "$out" | grep -q "teapot · grilling · held by this session"'

echo "--- repository is git's main folder, from any worktree"
if command -v git >/dev/null; then
  git init -q "$tmp/repo" && git -C "$tmp/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git -C "$tmp/repo" worktree add -q "$tmp/repo-wt" -b side 2>/dev/null
  plan pot <<'EOF'
# pot

Phase: grilling.
EOF
  (cd "$tmp/repo-wt/" && python3 "$plans" hold "$CREW_PLANS/pot/plan.md" --agent claude >/dev/null)
  check "hold from a worktree names the main checkout" 'grep -qxF "Repository: $tmp/repo" "$CREW_PLANS/pot/plan.md"'
  out=$(cd "$tmp/repo" && python3 "$plans" report --agent claude)
  check "report in the main checkout lists it" 'printf "%s\n" "$out" | grep -qxF -- "- pot · grilling · held by this session"'
  (cd "$tmp/work" && python3 "$plans" hold "$CREW_PLANS/pot/plan.md" --session claude sess-taker >/dev/null)
  check "taking a plan over from another folder keeps its repository" 'grep -qxF "Repository: $tmp/repo" "$CREW_PLANS/pot/plan.md" && grep -qxF "Held by: claude sess-taker" "$CREW_PLANS/pot/plan.md"'
  (cd "$tmp/work" && python3 "$plans" hold "$CREW_PLANS/pot/plan.md" --agent claude >/dev/null)  # back to the session the next checks use
  # Two submodules of one repository share the folder above their git data; each is its own repository.
  git init -q "$tmp/sup" && git -C "$tmp/sup" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  for sub in api web; do
    git -C "$tmp/sup" -c protocol.file.allow=always submodule add -q "$tmp/repo" "$sub" 2>/dev/null
    plan "pan-$sub" <<'EOF'
# pan

Phase: grilling.
EOF
    (cd "$tmp/sup/$sub" && python3 "$plans" hold "$CREW_PLANS/pan-$sub/plan.md" --session claude sess-sub >/dev/null)
  done
  out=$(cd "$tmp/sup/api" && python3 "$plans" report --session claude sess-sub)
  check "two submodules of one repository are two repositories" 'printf "%s\n" "$out" | grep -qxF -- "- pan-api · grilling · held by this session" && ! printf "%s\n" "$out" | grep -q "pan-web" && printf "%s\n" "$out" | grep -q "in another repository\|in other repositories"'
fi

echo "--- takeover"
run item "$f" 1 under way
CLAUDE_CODE_SESSION_ID=sess-z run hold "$CREW_PLANS/pot/plan.md"
check "a takeover names the old holder" '[ "$rc" -eq 0 ] && grep -qxF "Held by: claude sess-z" "$CREW_PLANS/pot/plan.md" && printf "%s" "$out" | grep -q "taken over from claude sess-a"'

echo "--- close"
run wait "$f" Victor: the merge
run close "$f" done Merged.
check "close refuses, naming each reason" '[ "$rc" -eq 1 ] && printf "%s" "$err" | grep -q "waits on Victor: the merge" && printf "%s" "$err" | grep -q "work item 1 is under way" && printf "%s" "$err" | grep -q "work item 2 is not started" && printf "%s" "$err" | grep -q "work item 3 is not started"'
check "a refused close leaves the plan held" 'grep -qxF "Held by: claude sess-a" "$f"'
run go "$f"; run item "$f" 1 done; run item "$f" 2 done
printf '\n### Work item 4 The cord\n' >> "$f"
run item "$f" 3 done
run close "$f" done Merged.
check "a work item with no Progress line keeps the plan from done" '[ "$rc" -eq 1 ] && printf "%s" "$err" | grep -q "work item 4 has no Progress line"'
run progress "$f"; run item "$f" 4 done
mkdir -p "$CREW_PLANS/kettle/reviews/plan-1.a" "$CREW_PLANS/kettle/reviews/plan-2.b" "$CREW_PLANS/kettle/reviews/diff-1.c" "$CREW_PLANS/kettle/reviews/diff-2.d" "$CREW_PLANS/kettle/reviews/grilling-1.e"
touch "$CREW_PLANS/kettle/reviews/plan-1.a/answer.md" "$CREW_PLANS/kettle/reviews/plan-2.b/answer.md" "$CREW_PLANS/kettle/reviews/diff-1.c/answer.md" "$CREW_PLANS/kettle/reviews/grilling-1.e/answer.md"
run close "$f" done Merged as pull request 9.
check "close exits 0" '[ "$rc" -eq 0 ]'
check "the phase and its sentence are set, Held by is gone" 'grep -qxF "Phase: done. Merged as pull request 9." "$f" && ! grep -q "^Held by:" "$f"'
check "the stamp counts work items and reviewer reads with an answer" 'has "$out" "Stamp: 4 work items; 3 reviewer reads (2 of the plan, 1 of the diff)."'
check "the reminder asks for a visible line each" 'for w in "- Decisions:" "- The builders'"'"' suggestions:" "- Worktrees and branches:" "- The page:" "- Left for Victor:"; do printf "%s\n" "$out" | grep -qF -- "$w" || exit 1; done'
check "done says nothing about unmerged branches" '! printf "%s" "$out" | grep -q "Unmerged"'
run report
check "a done plan leaves the report" '! printf "%s" "$out" | grep -q "kettle"'
run close "$CREW_PLANS/mug/plan.md" dropped Victor chose another design.
check "dropped needs no work item done and keeps unmerged work" '[ "$rc" -eq 0 ] && grep -qxF "Phase: dropped. Victor chose another design." "$CREW_PLANS/mug/plan.md" && printf "%s" "$out" | grep -q "Unmerged branches and worktrees stay until Victor says to delete them."'
run close "$f" done
check "close without a sentence exits 2" '[ "$rc" -eq 2 ]'

echo "--- a work item taken out of the plan"
plan cup <<'EOF'
# cup

Phase: building.

## Work

### Work item 1 Handle (builder)

### Work item 2 Saucer (builder)
EOF
c="$CREW_PLANS/cup/plan.md"
run progress "$c"
run item "$c" 1 done
grep -v '^### Work item 2' "$c" > "$tmp/cup.md" && cp "$tmp/cup.md" "$c"
cp "$c" "$tmp/cup-stale.md"
run progress "$c"
check "progress run again drops the line of a work item taken out, and says so" '[ "$rc" -eq 0 ] && ! grep -q "^- Work item 2:" "$c" && printf "%s" "$out" | grep -q "removed: 2"'
cp "$tmp/cup-stale.md" "$c"
run close "$c" done "Shipped."
check "a line left from a work item taken out does not hold the close" '[ "$rc" -eq 0 ] && grep -qxF "Phase: done. Shipped." "$c" && printf "%s" "$out" | grep -q "^Stamp: 1 work items"'

echo "--- report --all --json"
export CREW_PLANS="$tmp/jplans"
plan duo <<EOF
# duo

Phase: building. The second half.
Waiting on: Victor and a teammate: the switch
Repository: $tmp/work
Held by: claude sess-live
Page: https://claude.ai/artifact/duo (version 2, the one approved)

## Progress

- Work item 1: done.
- Work item 2: under way.
EOF
plan gone <<'EOF'
# gone

Phase: grilling.
Repository: /another/place
Held by: claude sess-gone
EOF
plan ended <<'EOF'
# ended

Phase: building.
Waiting on: victor-api: its merge
Repository: /another/place
Held by: claude sess-old
EOF
plan signed <<EOF
# signed

Phase: awaiting approval.
Repository: $tmp/work
EOF
plan publishing <<'EOF'
# publishing

Phase: awaiting approval.
Waiting on: CI: publish the page
EOF
plan oldone <<'EOF'
# oldone

Status: approved by Victor.
EOF
plan tray <<'EOF'
# tray

Phase: done. Merged.
EOF
plan lid <<'EOF'
# lid

Phase: dropped. Not needed.
EOF
cp -R "$CREW_PLANS" "$tmp/jplans-before"
run report --all --json
printf '%s' "$out" > "$tmp/report.json"
# jq <python expression over r, the parsed report>: true when it holds.
jq() { python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); p={x["name"]: x for x in r["plans"]}; sys.exit(0 if eval(sys.argv[2]) else 1)' "$tmp/report.json" "$1"; }
check "report --all --json exits 0 with version 1" '[ "$rc" -eq 0 ] && jq "r[\"version\"] == 1 and r[\"generated\"][:2] == \"20\""'
check "every open plan of every repository, done and dropped left out" 'jq "sorted(p) == [\"duo\", \"ended\", \"gone\", \"publishing\", \"signed\"]"'
check "waiting on Victor and a teammate waits on Victor" 'jq "p[\"duo\"][\"waits_on_victor\"] is True and p[\"duo\"][\"waiting_on\"] == {\"who\": \"Victor and a teammate\", \"what\": \"the switch\"}"'
check "a wait on someone else does not, a hyphenated victor-api among them" 'jq "p[\"ended\"][\"waits_on_victor\"] is False and p[\"gone\"][\"waits_on_victor\"] is False and p[\"gone\"][\"waiting_on\"] is None"'
check "awaiting approval with no Waiting on line waits on Victor" 'jq "p[\"signed\"][\"waits_on_victor\"] is True and p[\"signed\"][\"waiting_on\"] is None and p[\"signed\"][\"holder_session\"] is None"'
check "a page link keeps the parentheses of its path and loses the sentence around it" 'python3 -c "import importlib.util as u, sys; s = u.spec_from_file_location(\"plans\", sys.argv[1]); m = u.module_from_spec(s); s.loader.exec_module(m); sys.exit(0 if [m.page_url(v) for v in (\"https://e.org/p/rollout(v2).html, version 2\", \"(see https://e.org/wiki/A_(b)).\", \"https://e.org/x; then\", \"<https://x/plan>\", \"no link\")] == [\"https://e.org/p/rollout(v2).html\", \"https://e.org/wiki/A_(b)\", \"https://e.org/x\", \"https://x/plan\", None] else 1)" "$plans"'
check "awaiting approval with a Waiting on line on someone else does not wait on Victor" 'jq "p[\"publishing\"][\"waits_on_victor\"] is False"'
check "phase, its sentence, counts, repository and the page link" 'jq "[p[\"duo\"][k] for k in (\"phase\", \"phase_text\", \"items_done\", \"items_total\", \"repository\", \"page\")] == [\"building\", \"The second half.\", 1, 2, \"$tmp/work\", \"https://claude.ai/artifact/duo\"] and p[\"gone\"][\"items_total\"] == 0"'
check "a holder: its agent and session, read from the Held by line alone" 'jq "p[\"duo\"][\"holder_session\"] == \"sess-live\" and p[\"duo\"][\"holder_agent\"] == \"claude\" and p[\"gone\"][\"holder_session\"] == \"sess-gone\" and p[\"signed\"][\"holder_agent\"] is None"'
check "a record has exactly the panel's keys" 'jq "all(sorted(x) == sorted([\"name\", \"path\", \"repository\", \"phase\", \"phase_text\", \"waiting_on\", \"waits_on_victor\", \"items_done\", \"items_total\", \"holder_session\", \"holder_agent\", \"run\", \"page\"]) for x in p.values())"'
check "an old plan with no Phase line is unreadable" 'jq "r[\"unreadable\"] == [{\"name\": \"oldone\", \"path\": \"$CREW_PLANS/oldone/plan.md\", \"why\": \"no Phase line\"}]"'
check "report never writes a plan file" 'diff -r "$tmp/jplans-before" "$CREW_PLANS" >/dev/null'
export CREW_PLANS="$tmp/plans"

echo "--- holders from each agent"
export CREW_PLANS="$tmp/hplans"
mkdir -p "$CREW_PLANS"
plan cup <<EOF
# cup

Phase: grilling.
Repository: $tmp/work
EOF
h="$CREW_PLANS/cup/plan.md"
CODEX_THREAD_ID=019a-cx as="--agent codex" run hold "$h"
check "a Codex holder: its own variable, written as codex <id>" '[ "$rc" -eq 0 ] && grep -qxF "Held by: codex 019a-cx" "$h" && has "$out" "cup: held by codex 019a-cx; Repository: $tmp/work"'
ANTIGRAVITY_CONVERSATION_ID=ag-7 as="--agent antigravity" run hold "$h"
check "an Antigravity holder takes it over" '[ "$rc" -eq 0 ] && grep -qxF "Held by: antigravity ag-7" "$h" && printf "%s" "$out" | grep -q "taken over from codex 019a-cx"'
CLAUDE_CODE_SESSION_ID=sess-h run hold "$h"
check "a Claude holder takes it back" '[ "$rc" -eq 0 ] && grep -qxF "Held by: claude sess-h" "$h"'
CLAUDE_CODE_SESSION_ID=sess-h CODEX_THREAD_ID=019a-cx as="--agent codex" run hold "$h"
check "a Codex session started from a Claude shell, both variables set, holds as codex" '[ "$rc" -eq 0 ] && grep -qxF "Held by: codex 019a-cx" "$h"'
CLAUDE_CODE_SESSION_ID=sess-h CODEX_THREAD_ID=019a-cx as="--agent codex" run report
check "the report knows the Codex holder as this session" 'has "$out" "- cup · grilling · held by this session"'
CLAUDE_CODE_SESSION_ID=sess-h CODEX_THREAD_ID=019a-cx run report
check "and to the Claude session beside it, another session named by its agent" 'has "$out" "- cup · grilling · held by another session (codex 019a-cx)"'
cp "$h" "$tmp/cup-before.md"
CLAUDE_CODE_SESSION_ID=sess-h CODEX_THREAD_ID=019a-cx as= run hold "$h"
check "with both variables set and no agent named, hold refuses and writes nothing" '[ "$rc" -eq 2 ] && cmp -s "$tmp/cup-before.md" "$h"'
as="--session codex" run hold "$h"
check "--session needs the agent and the id" '[ "$rc" -eq 2 ] && cmp -s "$tmp/cup-before.md" "$h"'
as="--session gemini x1" run hold "$h"
check "an agent that is not one of the three is refused" '[ "$rc" -eq 2 ] && printf "%s" "$err" | grep -q "claude, codex, antigravity"'
as="--agent codex --session codex x1" run hold "$h"
check "--agent and --session together are refused" '[ "$rc" -eq 2 ] && cmp -s "$tmp/cup-before.md" "$h"'
as="--session antigravity ag-8" run report --all --json
printf '%s' "$out" > "$tmp/report.json"
check "report --all --json names the holder's agent beside its id" 'jq "p[\"cup\"][\"holder_agent\"] == \"codex\" and p[\"cup\"][\"holder_session\"] == \"019a-cx\""'
plan bare <<EOF
# bare

Phase: building.
Repository: $tmp/work
Held by: sess-q
EOF
CLAUDE_CODE_SESSION_ID=sess-q run report
check "a bare id in Held by is no holder" 'has "$out" "- bare · building · held by no session"'
CLAUDE_CODE_SESSION_ID=sess-q run hold "$CREW_PLANS/bare/plan.md"
check "holding it writes the agent, and takes nothing over from a bare id" '[ "$rc" -eq 0 ] && grep -qxF "Held by: claude sess-q" "$CREW_PLANS/bare/plan.md" && ! printf "%s" "$out" | grep -q "taken over"'
export CREW_PLANS="$tmp/plans"

echo "--- hold renames the Orca chat"
cat > "$tmp/fake-orca" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$FAKE_ORCA_LOG"
EOF
chmod +x "$tmp/fake-orca"
export FAKE_ORCA_LOG="$tmp/orca.log"
plan urn <<EOF
# urn

Phase: grilling.
Repository: $tmp/work
EOF
u="$CREW_PLANS/urn/plan.md"
: > "$FAKE_ORCA_LOG"
ORCA_CLI_COMMAND="$tmp/fake-orca" run hold "$u"
check "outside an Orca chat, hold calls nothing" '[ "$rc" -eq 0 ] && [ ! -s "$FAKE_ORCA_LOG" ]'
ORCA_CLI_COMMAND="$tmp/fake-orca" ORCA_STRUCTURED_SESSION=1 run hold "$u"
check "in an Orca chat, hold renames the chat after the plan" '[ "$rc" -eq 0 ] && grep -qxF "chat rename --name urn --json" "$FAKE_ORCA_LOG"'
ORCA_STRUCTURED_SESSION=1 run hold "$u"
check "with no Orca command, hold still succeeds" '[ "$rc" -eq 0 ]'
ORCA_CLI_COMMAND="$tmp/missing-orca" ORCA_STRUCTURED_SESSION=1 run hold "$u"
check "an Orca command that cannot run fails open" '[ "$rc" -eq 0 ] && grep -qxF "Held by: claude sess-a" "$u"'
: > "$FAKE_ORCA_LOG"
ORCA_CLI_COMMAND="$tmp/fake-orca" ORCA_STRUCTURED_SESSION=1 CLAUDE_CODE_SESSION_ID= run hold "$u"
check "a hold that is refused renames nothing" '[ "$rc" -eq 2 ] && [ ! -s "$FAKE_ORCA_LOG" ]'
unset FAKE_ORCA_LOG

echo "--- the plan's Orca Run"
export CREW_PLANS="$tmp/rplans"
plan jug <<EOF
# jug

Phase: building.
Repository: $tmp/work
Held by: claude sess-a
Page: https://claude.ai/artifact/jug

## Progress
EOF
j="$CREW_PLANS/jug/plan.md"
run run "$j" run_76e99b91d37a
check "run writes a Run first line, after the others" '[ "$rc" -eq 0 ] && [ "$(sed -n 4,7p "$j")" = "Repository: $tmp/work
Held by: claude sess-a
Page: https://claude.ai/artifact/jug
Run: run_76e99b91d37a" ]'
run run "$j" run_second
check "a second run replaces it in place" '[ "$(grep -c "^Run:" "$j")" = 1 ] && grep -qxF "Run: run_second" "$j"'
cp "$j" "$tmp/jug-before.md"
run run "$j" "two words"
check "a run id that is not one word is refused" '[ "$rc" -eq 2 ] && cmp -s "$tmp/jug-before.md" "$j"'
run report
check "the report shows the Run, so a successor finds it" 'has "$out" "- jug · building · held by this session · run run_second · https://claude.ai/artifact/jug"'
run report --all --json
printf '%s' "$out" > "$tmp/report.json"
check "and report --all --json" 'jq "p[\"jug\"][\"run\"] == \"run_second\""'
export CREW_PLANS="$tmp/plans"

echo "--- one role per session"
export CREW_HOME="$tmp/chiefhome"
CODEX_THREAD_ID=019a-cx CLAUDE_CODE_SESSION_ID=sess-h as="--agent codex" run chief
check "chief marks the session it names, by its agent" '[ "$rc" -eq 0 ] && [ -f "$CREW_HOME/roles/codex-019a-cx" ] && [ ! -e "$CREW_HOME/roles/claude-sess-h" ] && printf "%s" "$out" | grep -q "^codex 019a-cx: chief engineer"'
as="--session antigravity ag-7" run chief
check "an Antigravity chief too" '[ "$rc" -eq 0 ] && [ -f "$CREW_HOME/roles/antigravity-ag-7" ]'
as="--session codex cx-lab" run lab
check "lab uses the same session key" '[ "$rc" -eq 0 ] && grep -qx lab "$CREW_HOME/roles/codex-cx-lab" && printf "%s" "$out" | grep -q "^codex cx-lab: lab lead"'
as= run lab
check "lab with no agent named refuses and marks no one" '[ "$rc" -eq 2 ] && [ "$(ls "$CREW_HOME/roles" | wc -l | tr -d " ")" = 3 ]'
CODEX_THREAD_ID=019a-cx CLAUDE_CODE_SESSION_ID=sess-h as= run chief
check "chief with no agent named refuses and marks no one" '[ "$rc" -eq 2 ] && [ "$(ls "$CREW_HOME/roles" | wc -l | tr -d " ")" = 3 ]'
CLAUDE_CODE_SESSION_ID=sess-builder run report
CLAUDE_CODE_SESSION_ID=sess-builder run report --all --json
CODEX_THREAD_ID=cx-builder as="--agent codex" run report
check "a builder that reads the report gets no marker" '[ ! -e "$CREW_HOME/roles/claude-sess-builder" ] && [ ! -e "$CREW_HOME/roles/codex-cx-builder" ] && [ "$(ls "$CREW_HOME/roles" | wc -l | tr -d " ")" = 3 ]'
as="--session codex 019a-cx" run lab
check "a later lab selection replaces chief" 'grep -qx lab "$CREW_HOME/roles/codex-019a-cx"'
as="--session codex 019a-cx" run chief
check "a later chief selection replaces lab" 'grep -qx chief "$CREW_HOME/roles/codex-019a-cx"'
unset CREW_HOME

echo "--- usage"
run
check "no command exits 2" '[ "$rc" -eq 2 ]'
run phase "$tmp/missing.md" building
check "a missing file exits 2" '[ "$rc" -eq 2 ] && printf "%s" "$err" | grep -q "cannot read"'
CREW_PLANS="$tmp/none" run report
check "report with no plans folder" '[ "$rc" -eq 0 ] && has "$out" "No plan under way in $tmp/work."'

if [ "$fail" -ne 0 ]; then echo "test-plans: FAILED"; exit 1; fi
echo "test-plans: all passed"
exit 0
