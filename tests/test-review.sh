#!/usr/bin/env bash
# Review dispatch and collection against a fake Orca host.
set -u
here=$(cd "$(dirname "$0")" && pwd)
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/review-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp" || exit 1
# As installed, through a link, and under a path that the shell has to quote.
skills=$(cd "$here/../.agents/skills" && pwd)
ln -s "$skills" "$tmp/linked skills"
script="$tmp/linked skills/review/scripts/review.sh"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export HOME="$tmp" GIT_CONFIG_NOSYSTEM=1 ORCA_CLI_COMMAND="$here/fixtures/review-orca.py"
unset REVIEW_MODEL REVIEW_CLAUDE_MODEL REVIEW_ANTIGRAVITY_MODEL REVIEW_CODEX_EFFORT REVIEW_CLAUDE_EFFORT REVIEW_ANTIGRAVITY_EFFORT

be() { # <who>: this shell becomes that session. Any other name is a Claude session in its own terminal.
  unset ORCA_AGENT_SESSION_ID CODEX_THREAD_ID ANTIGRAVITY_CONVERSATION_ID CLAUDE_CODE_SESSION_ID
  export ORCA_TERMINAL_HANDLE="term_$1"
  case $1 in
    chat) export ORCA_AGENT_SESSION_ID=test-chat CODEX_THREAD_ID=test-coordinator ;;
    nameless) ;;
    two-names) export CODEX_THREAD_ID=inner CLAUDE_CODE_SESSION_ID=first ;;
    *) export CLAUDE_CODE_SESSION_ID=$1 ;;
  esac
}
# review <args...>: sets rc, last (stdout's last line) and err.
review() { "$script" "$@" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?; last=$(tail -n 1 "$tmp/stdout"); err=$(cat "$tmp/stderr"); }
# start <codex outcome> <args...>. Other agents default to success.
start() {
  export FAKE_CODEX=$1 FAKE_ARGS; shift
  FAKE_ARGS=$(mktemp -d "$tmp/calls.XXXXXX"); call="$FAKE_ARGS/1"
  review "$@"
}
# run <codex outcome> <args...>: a review collected each time Orca would wake its caller.
run() {
  start "$@"
  while { [ "$rc" -eq 0 ] || [ "$rc" -eq 5 ]; } && [ -s "$last/pending" ]; do review collect "$last"; done
  folder=$(dirname "$last")
}
said() { grep -qF -- "$1" <<< "$err"; }
who() { cat "$FAKE_ARGS/$1/who" 2>/dev/null || echo none; } # <n>: the agent of the n-th reader
# has_args <n> <a> <b>: the n-th reader was started with <a> directly followed by <b>.
has_args() { grep -A1 -xF -- "$2" "$FAKE_ARGS/$1/args" | tail -n 1 | grep -qxF -- "$3"; }
# asked <kind> <principle>
asked() {
  python3 - "$skills/review/prompts/$1.md" "$2" "$call/spec" <<'PY'
import sys
template, principle, spec = sys.argv[1:]
prompt = open(template).read().replace("{{PRINCIPLE}}", principle)
if template.endswith(("plan.md", "diff.md", "fixes.md")):
    prompt += open(template.rsplit("/", 1)[0] + "/blockers.md").read()
sys.exit(prompt not in open(spec).read())
PY
}
# refused <reason> <args...>
refused() { local why=$1; shift; start ok "$@"; [ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && said "$why"; }
# reads <agent> <writers> <args...>
reads() {
  local agent=$1 writers=$2; shift 2; run ok "$@"
  [ "$rc" -eq 0 ] && [ "$(who 1) $(who 2)" = "$agent none" ] && [ "$(cat "$folder/wrote")" = "$writers" ]
}
plan() { printf '# Plan\n\nHeld by: %s\n\n## Principle\n\n%s\n\n## Work\n\nBuild it.\n' "$2" "$3" > "$1"; } # <file> <holder> <principle>

be chat
# & and \ break a naive substitution.
principle='R&D first, paths like C:\tmp\n stay literal.'
plan plan.md "claude 1111-aaaa" "$principle"
plan codex.md "codex 0199-bbbb" "Another principle."
sed '/^Held by:/d' plan.md > unheld.md

echo "--- one read, from start to answer"
start ok plan plan.md out; folder=$last
check "a start returns the folder before any report" '[ "$rc" -eq 0 ] && [ -s "$folder/pending" ] && [ ! -e "$folder/answer.md" ]'
check "literal principle, absolute snapshot and reporting instructions" 'asked plan "$principle" && grep -qF "Review the snapshot in $tmp/out/plan-" "$call/spec" && grep -q "Leave the checkout and the snapshot untouched" "$call/spec" && grep -q "body of worker_done" "$call/spec" && cmp -s plan.md "$folder/plan.md"'
check "and runs the newest model Orca lists" 'has_args 1 --model gpt-8-astra && has_args 1 --effort high'
FAKE_CODEX=reading review collect "$folder"
check "still reading" '[ "$rc" -eq 5 ] && [ "$(who 2)" = none ] && [ -s "$folder/pending" ] && [ ! -e "$folder/answer.md" ]'
while read -r outcome why; do
  FAKE_CODEX=$outcome review collect "$folder"
  check "$outcome is no answer: it says why, starts nobody else and keeps the review open" '[ "$rc" -eq 4 ] && said "$why" && [ "$(who 2)" = none ] && [ ! -e "$folder/answer.md" ] && [ -s "$folder/pending" ]'
done <<'OUTCOMES'
fail 500 Internal Server Error
empty empty report
lost inspect 1 before retrying
uncertain-stop stop_unknown
wrong-sender did not come from the reviewer
OUTCOMES
review collect "$folder"
check "report, reminder, attribution and closure" '[ "$rc" -eq 0 ] && [ "$last" = "$folder/answer.md" ] && [ "$(head -n 1 "$last")" = "The review." ] && grep -q "^From the review script.*Before you fix" "$last" && [ "$(sed -n "s/.*](\(.*\))\.$/\1/p" "$last")" = "$tmp/linked skills/review/SKILL.md#weigh-the-findings" ] && grep -qx "## Weigh the findings" "$tmp/linked skills/review/SKILL.md" && [ "$(tail -n 1 "$last")" = "Read by codex, a family that wrote none of it (written by claude)." ] && [ ! -e "$folder/pending" ]'

echo "--- a reader out of usage"
prior=$last; echo Fix >> plan.md
run usage plan plan.md out
check "fenced before fallback in the same folder, with attribution" '[ "$rc" -eq 0 ] && [ -e "$call/fenced" ] && [ "$(who 1) $(who 2)" = "codex antigravity" ] && grep -qF "$folder" "$FAKE_ARGS/2/spec" && [ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by claude). codex was out of usage." ]'
check "second read gets the answer and plan edits" 'asked fixes "$principle" && cmp "$prior" "$folder/previous.md" && grep -qx +Fix "$folder/fixes.patch"'
FAKE_ANTIGRAVITY=usage run launch-quota plan plan.md out
check "with every free family out it exits 3 and never asks the writer" '[ "$rc" -eq 3 ] && [ "$(who 1) $(who 2) $(who 3)" = "codex antigravity none" ] && [ ! -e "$last/answer.md" ] && said "codex is out of usage. claude wrote some of it. antigravity is out of usage."'

echo "--- the reader is a family that wrote none of it"
check "a plan held by codex goes to claude" 'reads claude codex plan codex.md out && has_args 1 --model claude-opus-7-10 && has_args 1 --effort xhigh'
check "another principle in the same place starts at read 1" 'asked plan "Another principle."'
plan gemini.md gemini "$principle"
check "a holder may be a bare family" 'reads codex antigravity plan gemini.md out'
check "no fourth plan read" 'refused "Three reads" plan plan.md out'
check "--wrote adds a writer the file does not show" 'reads antigravity "codex claude" plan --wrote gpt plan.md'
check "or names one for a plan with no holder, anywhere on the line" 'reads codex antigravity plan unheld.md --wrote gemini'
run usage plan --exclude gemini plan.md
check "--exclude still holds after a fallback, and is no writer" '[ "$rc" -eq 3 ] && [ "$(who 1) $(who 2)" = "codex none" ] && [ "$(cat "$last/wrote")" = claude ]'
REVIEW_ANTIGRAVITY_MODEL=claude-opus-7-9 run usage plan plan.md
check "another agent cannot bring in the writer's model" '[ "$rc" -eq 3 ] && [ "$(who 2)" = none ] && said "antigravity model claude-opus-7-9 belongs to family claude."'
FAKE_INSTALLED="codex antigravity" FAKE_MODELS='{"codex": {"gpt-8-astra": "high"}}' run ok plan codex.md
check "an agent not installed or with no listed model is passed over, with the reason" '[ "$rc" -eq 3 ] && [ "$(who 1)" = none ] && said "claude is not installed. antigravity has no listed Neon"'
REVIEW_CODEX_EFFORT=high FAKE_MODELS='{"codex": {"gpt-8-astra": "low"}, "antigravity": {"gemini-9-neon": ""}}' run usage plan plan.md
check "an effort set by hand is kept, and a model that lists none gets none" 'has_args 1 --effort high && [ "$(who 2)" = antigravity ] && ! grep -qxF -- --effort "$FAKE_ARGS/2/args"'

plan bare-id.md 0123abcd-1111 "$principle"
printf '# Plan\n\nHeld by: claude\n\n## Work\n\nBuild it.\n' > no-principle.md
printf 'Thesis: the cache is the bottleneck.\n' > framing.md
printf 'Frozen rule and floors.\n' > comparison.md; printf 'raw attempt 1, failed\n' > raw
check "a holder with no family is refused" 'refused "pass --wrote" plan bare-id.md out'
check "so is a plan with no holder" 'refused "pass --wrote" plan unheld.md out'
check "a family nobody knows" 'refused "not a model family" plan --wrote mistral plan.md out'
check "a plan with no principle" 'refused "## Principle" plan no-principle.md out'
check "a premortem and a blind read with no writer named" 'refused "with --wrote" premortem framing.md && refused "with --wrote" method comparison.md raw'

echo "--- the other kinds"
REVIEW_MODEL=gpt-7-sol run usage premortem --wrote gemini --exclude claude --exclude gemini framing.md
check "a model the user names reads, and nothing stands in for it" '[ "$rc" -eq 3 ] && [ "$(who 1) $(who 2)" = "codex none" ] && has_args 1 --model gpt-7-sol'
check "a premortem goes to claude first" 'reads claude antigravity premortem --wrote gemini framing.md'
check "and to the primary artifacts, from a folder beside the framing" 'grep -qF "Review the framing in $tmp/reviews/premortem-" "$call/spec" && grep -q "inspect the primary artifacts" "$call/spec" && grep -q "Leave all files untouched" "$call/spec" && ! grep -q "Read only the supplied" "$call/spec" && cmp -s framing.md "$folder/framing.md" && ! grep -q "From the review script" "$last"'
printf 'persuasive prediction\n' > notebook.md
run ok method --wrote claude comparison.md raw
check "a blind read gets the rule and the raw evidence only" 'cmp -s comparison.md "$folder/comparison.md" && cmp -s raw "$folder/evidence" && ! grep -rq "persuasive prediction" "$folder" && asked method "" && ! grep -q "From the review script" "$last"'
# A record as record.py starts one, with the placeholder the two scripts must agree on.
unproposed=$(sed -n "s/^NO_PRINCIPLE='\(.*\)'$/\1/p" "$script")
check "record.py and review.sh share the placeholder of a principle not proposed yet" '[ -n "$unproposed" ] && grep -qF "## Principle\n\n$unproposed\n" "$skills/grilling/scripts/record.py"'
printf '# kettle\n\nHeld by: claude\n\n## Principle\n\n%s\n\n## What this is for\n\nTea for the office.\n\n## Decisions\n' "$unproposed" > record.md
run ok grilling record.md out
check "a grilling uses the purpose and asks for questions" '[ "$rc" -eq 0 ] && asked grilling "Tea for the office." && cmp -s record.md "$folder/record.md" && grep -q "^From the review script.*as questions" "$last" && ! grep -q "Before you fix" "$last"'

echo "--- a diff: the exact commit, whatever the checkout holds"
day=0
commit() { # <repo> <file> [<agent>]: one more commit, a day after the last
  day=$((day + 1)); printf '%s\n' "$day" > "$1/$2"; git -C "$1" add -A
  GIT_AUTHOR_DATE="$((1700000000 + day * 86400)) +0000" git -C "$1" commit -q -m "$2" ${3:+-m "Agent: $3"}
}
git init -q -b main repo; printf 'doomed\n' > repo/gone.txt; commit repo keep.txt
base=$(git -C repo rev-parse HEAD); git -C repo rm -q gone.txt; commit repo keep.txt claude; head=$(git -C repo rev-parse HEAD)
commit repo later.txt; git clone -q repo exact
printf 'dirty\n' > repo/keep.txt; printf 'untracked\n' > repo/untracked.txt; printf '*.txt -diff\n' > repo/.gitattributes
same() { diff -r --exclude=.git exact "$folder/tree" > /dev/null; }
printf '%s\n\n## Accepted trade-offs\n\n- The write race.\n' "$principle" > purpose.md
start usage diff purpose.md repo "$base" "$head" out; folder=$last
git -C exact checkout -q "$head"
check "the tree is that commit, named in revs.txt" 'same && grep -q "^head .* $head$" "$folder/revs.txt"'
git -C exact checkout -q "$base"; git -C exact apply "$folder/diff.patch"
check "and the patch leads to it from the base" same
check "trade-offs beside the purpose" 'asked diff "$principle" && [ "$(cat "$folder/accepted-trade-offs.md")" = "- The write race." ]'
review collect "$folder"
check "the tree outlives a fallback" '[ "$rc" -eq 5 ] && [ "$(who 2)" = antigravity ] && same'
FAKE_ANTIGRAVITY=reading review collect "$folder"; reading_rc=$rc
FAKE_ANTIGRAVITY=fail review collect "$folder"
check "a reader still at work, and a failed one" '[ "$reading_rc $rc" = "5 4" ] && same'
review collect "$folder"
check "and goes once the answer is saved" '[ "$rc" -eq 0 ] && [ -s "$folder/answer.md" ] && [ ! -e "$folder/tree" ] && [ -s "$folder/diff.patch" ]'
check "an empty range is refused" 'refused "no diff writer found" diff purpose.md repo "$base" "$base" out'
check "so is a revision that is not there" 'refused "not a commit" diff purpose.md repo "$base" no-such-rev out'
git clone -q repo behind; commit repo landed.txt; git -C behind fetch -q
git -C behind checkout -q -b change origin/main; commit behind change.txt codex
check "and a local base behind its upstream, naming the upstream" 'refused "pass origin/main as the base" diff purpose.md behind main change out'

echo "--- a diff's writers come from its commits"
git init -q -b main w; commit w root; git -C w checkout -q -b work; commit w a codex; commit w b claude
git -C w checkout -q main; commit w landed gemini
run ok diff purpose.md w main work out
check "every Agent: trailer counts, and nothing that landed on the base since" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ] && ! grep -q landed "$folder/diff.patch"'
prior=$last; echo Marker >> "$prior"
git -C w checkout -q -b merged main; git -C w merge -q --no-ff -m "no trailer" work
check "a merge commit needs no trailer" 'reads antigravity "claude codex" diff purpose.md w main merged out'
git -C w checkout -q work; commit w c
check "any other commit without one is refused by name" 'refused "$(git -C w rev-parse --short HEAD)" diff purpose.md w main work out'
check "until --wrote says who wrote it" 'reads antigravity "claude codex" diff --wrote claude purpose.md w main work out'
check "only the fix, with the matching answer and full diff" 'asked fixes "$principle" && cmp "$prior" "$folder/previous.md" && git -C w diff HEAD~ HEAD | cmp - "$folder/fixes.patch" && grep -q a/a "$folder/diff.patch"'
commit w d mistral
check "a trailer naming no known family is refused" 'refused mistral diff --wrote claude purpose.md w main work out'

echo "--- which reads are of one change"
# read_is <n> <branch> [<base>]
read_is() {
  run ok diff counted.md c "${3:-main}" "$2" rounds
  [ "$rc" -eq 0 ] && grep -q "^From the review script. Read $1." "$last"
}
no_patch() { [ -s "$folder/previous.md" ] && [ ! -e "$folder/fixes.patch" ]; }
echo Purpose > counted.md
git init -q -b main c; commit c root; git -C c checkout -q -b one; commit c one-a claude; commit c one-b claude
check "a change starts at read 1" 'read_is 1 one'
git -C c checkout -q main; commit c landed; git -C c checkout -q one
git -C c rebase -q -x 'git commit -q --amend -m reworded -m "Agent: claude"' main
echo Revised > counted.md
check "rebase keeps the answer and count" '[ "$(git -C c log --format=%s one | grep -c reworded)" = 2 ] && read_is 2 one && no_patch'
git -C c checkout -q -b two main; commit c two-a claude
check "sibling with the same purpose" 'read_is 1 two'
git -C c checkout -q main; commit c upstream; git -C c checkout -q two; git -C c merge -q --no-edit main
check "merging main keeps upstream out of fixes" 'read_is 2 two && no_patch'
git -C c checkout -q one; seen=$(git -C c rev-parse one); commit c one-c claude
check "new commits alone still count" 'read_is 3 one "$seen"'
seen=$(git -C c rev-parse one); commit c one-d claude
check "no fourth diff read" 'refused "Three reads" diff counted.md c "$seen" one rounds'
echo "Another purpose" > counted.md
check "the next change on top starts at read 1" 'read_is 1 one "$seen"'

echo "--- whose review it is, and where its wakes go"
# begin <codex outcome> [<name>]: the session "first" starts a review that codex reads and claude can take on.
begin() { be first; start "$1" plan --wrote gemini unheld.md "$(mktemp -d "$tmp/${2:-session}.XXXXXX")"; held=$last; }
woken_at() { has_args "$1" --from "$2"; } # <n-th reader> <handle>
collected_by() { cat "$FAKE_ARGS/$1/collected-by" 2>/dev/null || echo nobody; }
untouched() { [ "$rc" -eq 4 ] && [ "$(collected_by 1)" = nobody ] && [ ! -e "$call/fenced" ] && [ -s "$held/pending" ]; }

start ok plan plan.md wakes
check "a chat is woken as itself, whatever handle it carries" '[ "$rc" -eq 0 ] && ! grep -qxF -- --from "$call/args"'
begin ok
check "a terminal at its own handle" '[ "$rc" -eq 0 ] && woken_at 1 term_first'
unset ORCA_TERMINAL_HANDLE
check "an unknown address requires --from" 'refused "pass --from <your terminal handle>" plan plan.md wakes && start ok plan --from term_given plan.md wakes && woken_at 1 term_given'

begin ok "a review"; printed=$(sed -n 's/.*Then run: //p' stderr)
answer=$(cd / && eval "$printed" 2> /dev/null)
check "the subject gives the same working collect command, from any folder" '[ "$(sed -n "s/.*Review done, run //p" "$call/spec")" = "$printed" ] && [ "$answer" = "$held/answer.md" ] && [ -s "$answer" ] && [ "$(collected_by 1)" = term_first ]'
begin usage; ORCA_TERMINAL_HANDLE=term_resumed; review collect "$held"
check "a session resumed in another terminal has the fallback wake it there" '[ "$rc" -eq 5 ] && woken_at 2 term_resumed'

begin usage
for other in second nameless two-names chat; do
  be "$other"; review collect "$held"
  check "$other is refused before it can stop the reader" 'untouched && said "held by claude first"'
done
be second; FAKE_CODEX=reading review collect --from self "$held"; be first; review collect "$held"
check "a takeover of a pending review moves nothing" '[ "$rc" -eq 5 ] && woken_at 2 term_first'
begin usage; be second; review collect --from self "$held"
check "one that starts the next reader moves the review and its wakes" '[ "$rc" -eq 5 ] && woken_at 2 term_second'
be first; review collect "$held"; first_rc=$rc; be second; review collect "$held"
check "so the first session is refused and the second needs no flag" '[ "$first_rc" -eq 4 ] && [ "$rc" -eq 0 ] && [ "$(collected_by 2)" = term_second ]'
begin ok; be chat; review collect --from self "$held"
check "a chat takes one over as itself" '[ "$rc" -eq 0 ] && [ "$(collected_by 1)" = chat ]'
be nameless; start ok plan --from term_given plan.md wakes; held=$last; review collect "$held"
check "a nameless shell cannot claim a review" untouched

if [ "$fail" -ne 0 ]; then echo "test-review: FAILED"; exit 1; fi
echo "test-review: all passed"
