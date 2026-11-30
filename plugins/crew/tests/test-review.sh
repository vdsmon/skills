#!/usr/bin/env bash
# Offline checks for scripts/review.sh. Fake codex, claude and agy first on PATH record
# their arguments one file each, with their name and working directory, and act out the
# outcome named in FAKE_CODEX, FAKE_CLAUDE or FAKE_AGY. All three are faked, so a read
# that falls through to the next family never reaches a real CLI. review.sh is copied
# beside stand-in templates, so the real templates are never needed.
set -u
here=$(cd "$(dirname "$0")" && pwd)
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/review-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export HOME="$tmp" GIT_CONFIG_NOSYSTEM=1
unset REVIEW_MODEL CODEX_HOME
mkdir -p "$tmp/.codex"
printf '%s' '{"models":[{"slug":"gpt-6.2-sol","visibility":"list"},{"slug":"gpt-6.2-astra","visibility":"list"},{"slug":"gpt-6.10-astra","visibility":"hide"},{"slug":"gpt-6-astra","visibility":"list"}]}' > "$tmp/.codex/models_cache.json"

mkdir -p "$tmp/bin" "$tmp/scripts" "$tmp/out"
cp "$here/../scripts/review.sh" "$tmp/scripts/review.sh"
review="$tmp/scripts/review.sh"
printf 'Stand-in plan template: judge the plan.\n{{PRINCIPLE}}\nEnd of plan template.\n' > "$tmp/scripts/review-prompt-plan.md"
printf 'Stand-in diff template: judge the diff.\n{{PRINCIPLE}}\nEnd of diff template.\n' > "$tmp/scripts/review-prompt-diff.md"
printf 'Stand-in grilling template: judge the record.\n{{PRINCIPLE}}\nEnd of grilling template.\n' > "$tmp/scripts/review-prompt-grilling.md"
# & and \ break naive sed or ${//} substitution.
printf 'Principle: R&D first, paths like C:\\tmp\\n stay literal.\n' > "$tmp/principle.md"
# plan_with <principle-file> <plan-file> [<Held by>]: a plan whose "## Principle" section is
# that file, held by a Claude session unless the third argument names another holder.
plan_with() { { printf '# Plan\n\nHeld by: %s\n\n## Principle\n\n' "${3-claude 1111-aaaa}"; cat "$1"; printf '\n## Work\n\nBuild the thing.\n'; } > "$2"; }
plan_with "$tmp/principle.md" "$tmp/plan.md"
printf 'stdin that must not reach codex\n' > "$tmp/stdin-feed"

# Each fake: one file per argument in $FAKE_ARGS/<call>/, beside "who" and "cwd", then
# its FAKE_ variable decides. codex writes its answer to -o; claude and agy print it.
cat > "$tmp/bin/codex" <<'EOF'
#!/usr/bin/env bash
n=$(( $(ls "$FAKE_ARGS" | wc -l) + 1 )); d="$FAKE_ARGS/$n"; mkdir -p "$d"
echo codex > "$d/who"; pwd -P > "$d/cwd"
i=0; out=
for a in "$@"; do i=$((i + 1)); printf '%s' "$a" > "$d/$(printf %02d $i)"; done
prev=; for a in "$@"; do [ "$prev" = -o ] && out=$a; prev=$a; done
[ -t 0 ] && echo tty > "$d/stdin" || cat > "$d/stdin"
echo "OpenAI Codex (fake)"
echo "session id: 0199aaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
echo "user"; echo "${@: -1}"
case ${FAKE_CODEX:-ok} in
  ok) printf 'The review.\n' > "$out"; exit 0 ;;
  empty) : > "$out"; exit 0 ;;
  usage) echo "ERROR: You've hit your usage limit. Upgrade to Pro (https://chatgpt.com/explore/pro), or try again later."; exit 1 ;;
  fail) echo "ERROR: unexpected status 500 Internal Server Error"; exit 1 ;;
  crash) exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/codex"
# fake_printer <name> <variable> <usage line>: a CLI that prints its answer on stdout.
fake_printer() {
  cat > "$tmp/bin/$1" <<EOF
#!/usr/bin/env bash
n=\$(( \$(ls "\$FAKE_ARGS" | wc -l) + 1 )); d="\$FAKE_ARGS/\$n"; mkdir -p "\$d"
echo $1 > "\$d/who"; pwd -P > "\$d/cwd"
i=0; for a in "\$@"; do i=\$((i + 1)); printf '%s' "\$a" > "\$d/\$(printf %02d \$i)"; done
[ -t 0 ] && echo tty > "\$d/stdin" || cat > "\$d/stdin"
case \${$2:-ok} in
  ok) echo "The review."; echo "It quotes $3 and goes on."; echo "A third line."; exit 0 ;;
  usage) echo "$3"; exit 1 ;;
  usage0) echo "$3"; exit 0 ;;
  fail) echo "Error: something broke" >&2; exit 1 ;;
  # Recorded from agy 2026-11-30: a short whole review, and a headless run whose command was denied.
  short) echo "No blockers."; echo; echo "The diff in [diff.patch](file:///tmp/x/diff.patch) updates kettle from cold to warm, which matches the principle with no concrete failures identified."; exit 0 ;;
  denied) echo 'jetski: no output produced — a tool required the "command" permission that headless mode cannot prompt for, so it was auto-denied. Add an allow-rule under permissions.allow in settings.json (e.g. command(<target>)). Alternatively, re-run with --dangerously-skip-permissions to auto-approve all tools.' >&2; exit 0 ;;
esac
EOF
  chmod +x "$tmp/bin/$1"
}
fake_printer claude FAKE_CLAUDE "You've hit your limit · resets 5pm (Europe/Lisbon)"
fake_printer agy FAKE_AGY "Error: You have exhausted your quota on this model."
export PATH="$tmp/bin:$PATH"
# A fake that PATH does not find first would let a read reach a real CLI and spend usage.
for c in codex claude agy; do
  [ "$(command -v "$c")" = "$tmp/bin/$c" ] || { echo "test-review: the fake $c is not first on PATH; stopping"; exit 1; }
done

# run <codex outcome> <args...>: sets rc, last (stdout's last line), err, call (the first
# call's args dir). FAKE_CLAUDE and FAKE_AGY are set per call, ok by default.
run() {
  export FAKE_CODEX=$1 FAKE_ARGS="$tmp/args-$RANDOM$RANDOM"; shift
  mkdir -p "$FAKE_ARGS"
  # Stdin carries text, so a codex call that inherits it would record it.
  bash "$review" "$@" < "$tmp/stdin-feed" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
  last=$(tail -n 1 "$tmp/stdout"); err=$(cat "$tmp/stderr"); call="$FAKE_ARGS/1"
}
# has_args <dir> <a> <b>: argument <a> is directly followed by <b>.
has_args() {
  local f prev=
  for f in "$1"/[0-9]*; do [ "$prev" = "$2" ] && [ "$(cat "$f")" = "$3" ] && return 0; prev=$(cat "$f"); done
  return 1
}
prompt_of() { cat "$(ls "$1"/[0-9]* | tail -n 1)"; }
# who <n>: the family the n-th call of the last run went to, or "none".
who() { cat "$FAKE_ARGS/$1/who" 2>/dev/null || echo none; }
# body <answer>: the answer without its last line, the one naming the reader.
body() { sed '$d' "$1"; }

echo "--- plan review: prompt, model, sandbox, answer"
run ok plan "$tmp/plan.md" "$tmp/out"
folder=$(dirname "$last")
check "plan exits 0" '[ "$rc" -eq 0 ]'
check "last line is a non-empty answer.md" '[ "$(basename "$last")" = answer.md ] && [ -s "$last" ]'
check "folder holds the plan and the principle read from it" 'cmp -s "$folder/principle.md" "$tmp/principle.md" && cmp -s "$folder/plan.md" "$tmp/plan.md"'
check "prompt carries the principle verbatim" 'prompt_of "$call" | grep -qF "R&D first, paths like C:\\tmp\\n stay literal."'
check "prompt carries the template text" 'prompt_of "$call" | grep -q "^Stand-in plan template: judge the plan.$" && prompt_of "$call" | grep -q "^End of plan template.$"'
check "token is gone from the prompt" '! prompt_of "$call" | grep -qF "{{PRINCIPLE}}"'
check "model is the newest listed Astra" 'has_args "$call" -m gpt-6.2-astra'
check "sandbox is read-only" 'has_args "$call" --sandbox read-only'
check "reasoning effort high" "has_args \"\$call\" -c 'model_reasoning_effort=\"high\"'"
check "runs in the fresh folder" 'has_args "$call" -C "$folder"'
check "codex stdin is /dev/null" '[ ! -s "$call/stdin" ]'
check "session id saved" '[ "$(cat "$folder/session-id")" = 0199aaaa-bbbb-cccc-dddd-eeeeeeeeeeee ]'
check "answer keeps the review and ends with the script's reminder" 'head -n 1 "$last" | grep -qx "The review." && grep -q "^From the review script, not the reviewer\. Before you fix anything above" "$last"'
check "a plan held by claude is read by codex, and the answer's last line says so" '[ "$(who 1)" = codex ] && [ "$(tail -n 1 "$last")" = "Read by codex, a family that wrote none of it (written by claude)." ]'
check "the folder records who wrote it and who read it" '[ "$(cat "$folder/wrote")" = claude ] && [ "$(cat "$folder/reader")" = codex ]'
check "a first read says nothing about a second" '! grep -q "^This is read" "$last"'

echo "--- REVIEW_MODEL from the environment"
REVIEW_MODEL=other-model run ok plan "$tmp/plan.md" "$tmp/out"
check "REVIEW_MODEL overrides the model" 'has_args "$call" -m other-model'
check "the same principle again is read 2, with the stop" 'grep -q "^This is read 2 of this change\. A blocker on a spot you already fixed is a stop" "$last"'
cp "$tmp/.codex/models_cache.json" "$tmp/cache.bak"
printf '%s' '{"models":[{"slug":"gpt-6.2-astra","visibility":"list"},{"slug":"gpt-6.10-astra","visibility":"list"}]}' > "$tmp/.codex/models_cache.json"
run ok plan "$tmp/plan.md" "$tmp/out"
check "versions compare as numbers" 'has_args "$call" -m gpt-6.10-astra'
rm "$tmp/.codex/models_cache.json"
run ok plan "$tmp/plan.md" "$tmp/out"
check "no model list fails with exit 4 and says so" '[ "$rc" -eq 4 ] && grep -q "no Astra model" "$tmp/stderr"'
mv "$tmp/cache.bak" "$tmp/.codex/models_cache.json"

echo "--- follow-up: same folder, model and read-only sandbox again"
printf 'Why is step 2 risky?\n' > "$tmp/q.md"
run ok follow-up "$folder" "$tmp/q.md"
check "follow-up exits 0 with answer-2.md" '[ "$rc" -eq 0 ] && [ "$last" = "$folder/answer-2.md" ] && [ -s "$last" ]'
check "follow-up has the model" 'has_args "$call" -m gpt-6.2-astra'
check "a follow-up answer carries no reminder" '! grep -q "From the review script" "$last"'
check "a follow-up still names its reader" '[ "$(tail -n 1 "$last")" = "Read by codex, a family that wrote none of it (written by claude)." ]'
check "follow-up is read-only" 'has_args "$call" --sandbox read-only'
check "follow-up is a plain exec, not a resume" '[ "$(cat "$call/01")" = exec ] && [ "$(cat "$call/02")" != resume ]'
check "follow-up prompt has the question and names the earlier answer" 'prompt_of "$call" | grep -q "Why is step 2 risky?" && prompt_of "$call" | grep -q "answer.md"'
run usage follow-up "$folder" "$tmp/q.md"
check "a follow-up refused by its reader goes to the next free family, never the writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = codex ] && [ "$(who 2)" = agy ] && [ "$(who 3)" = none ] && [ "$last" = "$folder/answer-3.md" ]'
check "and says why in the answer's last line" '[ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by claude). codex was out of usage." ]'
rm "$folder/answer-3.md"
FAKE_AGY=usage run usage follow-up "$folder" "$tmp/q.md"
check "a follow-up with every free family out of usage exits 3" '[ "$rc" -eq 3 ] && printf "%s" "$err" | grep -q "no family is free" && [ ! -e "$folder/answer-3.md" ]'
FAKE_AGY=usage run usage follow-up "$folder" "$tmp/q.md"
run ok follow-up "$folder" "$tmp/q.md"
check "asking again after a refusal reuses number 3" '[ "$last" = "$folder/answer-3.md" ] && prompt_of "$call" | grep -q "answer-2.md"'
check "a relative folder still gives absolute paths" '(cd "$tmp" && bash "$review" follow-up "${folder#"$tmp"/}" q.md < "$tmp/stdin-feed" | tail -n 1 | grep -qx "$folder/answer-4.md")'

echo "--- failures"
FAKE_AGY=usage run usage plan "$tmp/plan.md" "$tmp/out"
check "every free family out of usage exits 3, and the writer is never asked" '[ "$rc" -eq 3 ] && [ "$(who 1)" = codex ] && [ "$(who 2)" = agy ] && [ "$(who 3)" = none ]'
check "usage refusals are reported, with why no family is free" 'printf "%s" "$err" | grep -q "usage limit" && printf "%s" "$err" | grep -qF "no family is free to read this: codex is out of usage. claude wrote some of it. antigravity is out of usage."'
check "a refusal's last line is the folder the script prepared" '[ -d "$last" ] && cmp -s "$last/principle.md" "$tmp/principle.md" && cmp -s "$last/plan.md" "$tmp/plan.md" && [ ! -e "$last/answer.md" ]'
run fail plan "$tmp/plan.md" "$tmp/out"
check "other Codex failure exits 4 with the log tail, and asks no other family" '[ "$rc" -eq 4 ] && printf "%s" "$err" | grep -q "500 Internal Server Error" && [ "$(who 2)" = none ]'
run empty plan "$tmp/plan.md" "$tmp/out"
check "empty answer exits 4, not 0" '[ "$rc" -eq 4 ]'
# The fake echoes the prompt into the log; a principle quoting a usage error must
# not turn a failure with no error line of its own into 3.
printf 'ERROR: You have hit your usage limit, said the old log.\n' > "$tmp/principle-usage.md"
plan_with "$tmp/principle-usage.md" "$tmp/plan-usage.md"
run crash plan "$tmp/plan-usage.md" "$tmp/out"
check "usage words echoed from the prompt still exit 4" '[ "$rc" -eq 4 ] && [ "$(who 2)" = none ]'
# Refused, failed and empty reads above left no answer, and this principle is new here.
run ok plan "$tmp/plan-usage.md" "$tmp/out"
check "another principle in the same output folder starts at read 1" '[ "$rc" -eq 0 ] && grep -q "^From the review script" "$last" && ! grep -q "^This is read" "$last"'

echo "--- the reader is a family that wrote none of it"
plan_with "$tmp/principle.md" "$tmp/plan-codex.md" "codex 0199-bbbb"
run ok plan "$tmp/plan-codex.md" "$tmp/out"
cfolder=$(dirname "$last")
check "a plan held by codex is read by claude, never by codex" '[ "$rc" -eq 0 ] && [ "$(who 1)" = claude ] && [ "$(who 2)" = none ]'
check "claude reads in plan mode, fresh, with no stdin, in the folder" 'has_args "$call" -p --permission-mode && has_args "$call" --permission-mode plan && cat "$call"/[0-9]* | grep -q -- --no-session-persistence && [ "$(cat "$call/cwd")" = "$cfolder" ] && [ ! -s "$call/stdin" ]'
check "claude gets the prompt last" 'prompt_of "$call" | grep -q "^Stand-in plan template"'
check "claude's printed answer becomes the answer file, with the reminder and its reader" 'head -n 1 "$last" | grep -qx "The review." && grep -q "^From the review script" "$last" && [ "$(tail -n 1 "$last")" = "Read by claude, a family that wrote none of it (written by codex)." ]'
check "a review that quotes the usage words is still an answer" 'grep -q "hit your limit" "$last"'
FAKE_CLAUDE=usage run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "claude out of usage: antigravity reads it, in plan mode, in the folder" '[ "$rc" -eq 0 ] && [ "$(who 1)" = claude ] && [ "$(who 2)" = agy ] && has_args "$FAKE_ARGS/2" --mode plan && [ "$(cat "$FAKE_ARGS/2/cwd")" = "$(dirname "$last")" ] && [ ! -s "$FAKE_ARGS/2/stdin" ]'
check "the mode and settings come before -p, which carries the prompt" '[ "$(cat "$FAKE_ARGS/2/01")" = --mode ] && [ "$(cat "$FAKE_ARGS/2/03")" = --settings ] && [ "$(cat "$FAKE_ARGS/2/05")" = -p ] && prompt_of "$FAKE_ARGS/2" | grep -q "^Stand-in plan template"'
check "antigravity runs with every command and every file write denied, for the session only" 'has_args "$FAKE_ARGS/2" --settings "{\"permissions\":{\"deny\":[\"command(*)\",\"write_file(*)\"]}}"'
check "the answer's last line says claude was out of usage" '[ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by codex). claude was out of usage." ] && printf "%s" "$err" | grep -q "claude was out of usage; antigravity read it"'
FAKE_CLAUDE=usage FAKE_AGY=short run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "a short whole review from antigravity, as recorded live, is an answer" '[ "$rc" -eq 0 ] && [ "$(who 2)" = agy ] && head -n 1 "$last" | grep -qx "No blockers."'
FAKE_CLAUDE=usage FAKE_AGY=denied run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "an antigravity run that ends with no output is a failure, with its log, not an answer" '[ "$rc" -eq 4 ] && printf "%s" "$err" | grep -q "no output produced" && [ -z "$last" ]'
FAKE_CLAUDE=usage0 run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "a usage line printed with exit 0 is a refusal, not an answer" '[ "$rc" -eq 0 ] && [ "$(who 2)" = agy ]'
printf '#!/usr/bin/env bash\nn=$(( $(ls "$FAKE_ARGS" | wc -l) + 1 )); mkdir -p "$FAKE_ARGS/$n"; echo claude > "$FAKE_ARGS/$n/who"\necho "You'"'"'ve hit your monthly spend limit"; exit 1\n' > "$tmp/bin/claude.spend"
cp "$tmp/bin/claude" "$tmp/bin/claude.keep" && mv "$tmp/bin/claude.spend" "$tmp/bin/claude" && chmod +x "$tmp/bin/claude"
run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "a limit named in more than one word is usage too" '[ "$rc" -eq 0 ] && [ "$(who 2)" = agy ]'
mv "$tmp/bin/claude.keep" "$tmp/bin/claude"
FAKE_CLAUDE=fail run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "another claude failure exits 4 with its log tail" '[ "$rc" -eq 4 ] && printf "%s" "$err" | grep -q "something broke" && [ "$(who 2)" = none ]'
FAKE_CLAUDE=usage FAKE_AGY=usage run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "claude and antigravity out of usage on a codex plan exits 3" '[ "$rc" -eq 3 ] && [ "$(who 3)" = none ]'
run usage plan "$tmp/plan.md" "$tmp/out"
check "codex out of usage on a claude plan: antigravity reads it" '[ "$rc" -eq 0 ] && [ "$(who 2)" = agy ] && [ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by claude). codex was out of usage." ]'
plan_with "$tmp/principle.md" "$tmp/plan-bare-id.md" "0123abcd-1111"
run ok plan "$tmp/plan-bare-id.md" "$tmp/out"
check "a bare id in Held by is a Claude session" '[ "$rc" -eq 0 ] && [ "$(cat "$(dirname "$last")/wrote")" = claude ] && [ "$(who 1)" = codex ]'
run ok plan --wrote codex "$tmp/plan.md" "$tmp/out"
check "--wrote adds a writer the file does not show" '[ "$rc" -eq 0 ] && [ "$(who 1)" = agy ] && [ "$(cat "$(dirname "$last")/wrote")" = "codex claude" ]'
plan_with "$tmp/principle.md" "$tmp/plan-unheld.md" ""
sed -i.bak '/^Held by:/d' "$tmp/plan-unheld.md"
run ok plan "$tmp/plan-unheld.md" "$tmp/out"
check "a plan with no holder exits 4 before any reader, asking for --wrote" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && printf "%s" "$err" | grep -q "pass --wrote"'
run ok plan "$tmp/plan-unheld.md" "$tmp/out" --wrote antigravity
check "and --wrote, anywhere on the line, names its writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = codex ] && [ "$(cat "$(dirname "$last")/wrote")" = antigravity ]'
run ok plan --wrote gemini "$tmp/plan.md" "$tmp/out"
check "--wrote takes only an agent the crew knows" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ]'
mkdir -p "$tmp/bin-codex-only" && cp "$tmp/bin/codex" "$tmp/bin-codex-only/"
FAKE_ARGS="$tmp/args-path" FAKE_CODEX=ok; export FAKE_ARGS FAKE_CODEX; mkdir -p "$FAKE_ARGS"
PATH="$tmp/bin-codex-only:/usr/bin:/bin" bash "$review" plan "$tmp/plan-codex.md" "$tmp/out" < "$tmp/stdin-feed" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
check "a family whose CLI is not installed is passed over, and with none left it exits 3" '[ "$rc" -eq 3 ] && [ "$(who 1)" = none ] && grep -qF "codex wrote some of it. claude is not installed. antigravity is not installed." "$tmp/stderr"'
sed 's/{{PRINCIPLE}}/nothing/' "$tmp/scripts/review-prompt-plan.md" > "$tmp/notoken.md" && cp "$tmp/scripts/review-prompt-plan.md" "$tmp/keep.md" && cp "$tmp/notoken.md" "$tmp/scripts/review-prompt-plan.md"
run ok plan "$tmp/plan.md" "$tmp/out"
check "template without the token exits 4 and never calls codex" '[ "$rc" -eq 4 ] && [ ! -e "$call" ]'
cp "$tmp/keep.md" "$tmp/scripts/review-prompt-plan.md"

echo "--- the plan file alone: default folder, a plan with no principle"
run ok plan "$tmp/plan.md"
check "with no out-dir the answer lands in reviews/ beside the plan" '[ "$rc" -eq 0 ] && [ "$(dirname "$(dirname "$last")")" = "$tmp/reviews" ]'
printf '# Plan\n\n## Work\n\nBuild the thing.\n' > "$tmp/plan-bare.md"
run ok plan "$tmp/plan-bare.md" "$tmp/out"
check "a plan with no principle section exits 4 before codex" '[ "$rc" -eq 4 ] && [ ! -e "$call" ] && printf "%s" "$err" | grep -qF "## Principle"'

echo "--- grilling: the record alone, its own reminder"
# The record as record.py starts it, so the two scripts agree on a principle not proposed yet.
record=$(CREW_PLANS="$tmp/plans" python3 "$here/../skills/grilling/scripts/record.py" start kettle "Tea for the office, R&D first." --session claude 2222-cccc | tail -n 1)
printf 'Tea for the office, R&D first.\n' > "$tmp/purpose.md"
grilling_reminder="From the review script, not the reviewer. Weigh each objection before it reaches Victor: one that a fact settles gets one line naming the fact; the rest go to him as questions, in the reviewer's own words."
run ok grilling "$record" "$tmp/out"
gfolder=$(dirname "$last")
check "grilling exits 0 with answer.md last" '[ "$rc" -eq 0 ] && [ "$(basename "$last")" = answer.md ] && [ -s "$last" ]'
check "a fresh grilling-* folder" 'case $(basename "$gfolder") in grilling-*) true ;; *) false ;; esac'
check "a record fresh from record.py is read against what the subject is for" 'cmp -s "$gfolder/principle.md" "$tmp/purpose.md" && cmp -s "$gfolder/record.md" "$record"'
check "prompt is the grilling template with that sentence verbatim" 'prompt_of "$call" | grep -q "^Stand-in grilling template: judge the record.$" && prompt_of "$call" | grep -qxF "Tea for the office, R&D first." && ! prompt_of "$call" | grep -qF "{{PRINCIPLE}}"'
check "grilling is read-only in its folder with the model" 'has_args "$call" --sandbox read-only && has_args "$call" -C "$gfolder" && has_args "$call" -m gpt-6.2-astra'
check "answer keeps the review and ends with the grilling reminder, word for word, then its reader" 'head -n 1 "$last" | grep -qx "The review." && [ "$(body "$last" | sed "/^$/d" | tail -n 1)" = "$grilling_reminder" ] && [ "$(tail -n 1 "$last")" = "Read by codex, a family that wrote none of it (written by claude)." ]'
check "no plan or diff reminder in a grilling answer" '! grep -q "Before you fix anything above" "$last"'
sed 's/^Not proposed yet\.$/The kettle boils water and nothing else./' "$record" > "$tmp/record-closed.md"
printf 'The kettle boils water and nothing else.\n' > "$tmp/kettle-principle.md"
run ok grilling "$tmp/record-closed.md" "$tmp/out"
check "once the record proposes a principle, the read is against it" '[ "$rc" -eq 0 ] && cmp -s "$(dirname "$last")/principle.md" "$tmp/kettle-principle.md"'
run ok grilling "$record" "$tmp/out"
check "a second grilling read counts no reads" '[ "$rc" -eq 0 ] && ! grep -q "^This is read" "$last"'
run ok follow-up "$gfolder" "$tmp/q.md"
check "follow-up works in a grilling folder" '[ "$rc" -eq 0 ] && [ "$last" = "$gfolder/answer-2.md" ] && has_args "$call" --sandbox read-only && ! grep -q "From the review script" "$last"'
FAKE_AGY=usage run usage grilling "$record" "$tmp/out"
check "a grilling read with every free family out of usage exits 3" '[ "$rc" -eq 3 ]'
run ok grilling
check "grilling with no argument exits 4, prints the grilling usage line, never calls codex" '[ "$rc" -eq 4 ] && [ ! -e "$call" ] && printf "%s" "$err" | grep -qxF "review.sh grilling [--wrote <agent>]... <plan-file> [<out-dir>]"'
run ok grilling "$tmp/no-record.md" "$tmp/out"
check "a missing record exits 4 before codex" '[ "$rc" -eq 4 ] && [ ! -e "$call" ]'

echo "--- diff snapshot: tree of <head>, never the working tree"
repo="$tmp/repo"
git init -q -b main "$repo"
printf 'keep\n' > "$repo/keep.txt"; printf 'doomed\n' > "$repo/gone.txt"
git -C "$repo" add . && git -C "$repo" commit -q -m base
base=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" rm -q gone.txt && printf 'keep v2\n' > "$repo/keep.txt" && git -C "$repo" commit -q -am head -m "Agent: claude"
head=$(git -C "$repo" rev-parse HEAD)
# Dirty the checkout and move HEAD away from <head>.
printf 'later\n' > "$repo/later.txt" && git -C "$repo" add later.txt && git -C "$repo" commit -q -m later
printf 'dirty edit\n' > "$repo/keep.txt"; printf 'untracked\n' > "$repo/untracked.txt"; printf 'resurrected\n' > "$repo/gone.txt"
printf '*.txt -diff\n' > "$repo/.gitattributes"
run ok diff "$tmp/principle.md" "$repo" "$base" "$head" "$tmp/out"
dfolder=$(dirname "$last")
check "diff exits 0" '[ "$rc" -eq 0 ]'
check "with no plan, the purpose file is the principle, whole" 'cmp -s "$dfolder/principle.md" "$tmp/principle.md"'
check "tree holds <head>'s version of a changed file" '[ "$(cat "$dfolder/tree/keep.txt")" = "keep v2" ]'
check "deleted file is absent from the tree" '[ ! -e "$dfolder/tree/gone.txt" ]'
check "nothing from after <head> or the working tree" '[ ! -e "$dfolder/tree/later.txt" ] && [ ! -e "$dfolder/tree/untracked.txt" ] && [ ! -e "$dfolder/tree/.gitattributes" ]'
check "diff records the deletion as text despite the checkout's .gitattributes" 'grep -q "^deleted file mode" "$dfolder/diff.patch" && grep -q "^-doomed$" "$dfolder/diff.patch"'
check "diff prompt uses the diff template and principle" 'prompt_of "$call" | grep -q "^Stand-in diff template" && prompt_of "$call" | grep -qF "R&D first"'
check "diff runs read-only in the snapshot folder" 'has_args "$call" --sandbox read-only && has_args "$call" -C "$dfolder"'
check "a diff's writers come from its commits' Agent: trailers" '[ "$(cat "$dfolder/wrote")" = claude ] && [ "$(who 1)" = codex ]'
plan_with "$tmp/kettle-principle.md" "$tmp/plans/kettle/plan-built.md"
run ok diff "$tmp/plans/kettle/plan-built.md" "$repo" "$base" "$head"
check "a diff given the plan file is read against its principle, into reviews/ beside it" '[ "$rc" -eq 0 ] && cmp -s "$(dirname "$last")/principle.md" "$tmp/kettle-principle.md" && [ "$(dirname "$(dirname "$last")")" = "$tmp/plans/kettle/reviews" ]'
run ok diff "$tmp/principle.md" "$repo" "$base" no-such-rev "$tmp/out"
check "unknown revision exits 4" '[ "$rc" -eq 4 ] && [ ! -e "$call" ]'
# <base> has moved on since the branch was cut: its newer work is not this change's deletion.
git clone -q "$repo" "$tmp/repo2"
git -C "$tmp/repo2" checkout -q -b moved "$base"
printf 'landed later\n' > "$tmp/repo2/movedon.txt" && git -C "$tmp/repo2" add movedon.txt && git -C "$tmp/repo2" commit -q -m "base moved on" -m "Agent: codex"
run ok diff "$tmp/principle.md" "$tmp/repo2" moved "$head" "$tmp/out"
mfolder=$(dirname "$last")
check "work that landed on <base> since is not shown as deleted" '[ "$rc" -eq 0 ] && ! grep -q "movedon.txt" "$mfolder/diff.patch" && grep -q "^-doomed$" "$mfolder/diff.patch"'
check "nor counted among the writers" '[ "$(cat "$mfolder/wrote")" = claude ]'

echo "--- a local <base> that is behind its upstream"
git clone -q "$repo" "$tmp/repo3"
printf 'landed on the remote\n' > "$repo/landed.txt" && git -C "$repo" add landed.txt && git -C "$repo" commit -q -m "landed on the remote"
git -C "$tmp/repo3" fetch -q origin
git -C "$tmp/repo3" checkout -q -b change origin/main
printf 'the change\n' > "$tmp/repo3/change.txt" && git -C "$tmp/repo3" add change.txt && git -C "$tmp/repo3" commit -q -m change -m "Agent: codex"
run ok diff "$tmp/principle.md" "$tmp/repo3" main change "$tmp/out"
check "a stale base is refused before codex runs, naming the upstream" '[ "$rc" -eq 4 ] && [ ! -e "$call" ] && printf "%s" "$err" | grep -q "pass origin/main as the base"'
run ok diff "$tmp/principle.md" "$tmp/repo3" origin/main change "$tmp/out"
ufolder=$(dirname "$last")
check "the upstream as base shows only the change" '[ "$rc" -eq 0 ] && grep -q "change.txt" "$ufolder/diff.patch" && ! grep -q "landed.txt" "$ufolder/diff.patch"'
git -C "$tmp/repo3" checkout -q -b old main
printf 'old work\n' > "$tmp/repo3/old.txt" && git -C "$tmp/repo3" add old.txt && git -C "$tmp/repo3" commit -q -m old -m "Agent: codex"
run ok diff "$tmp/principle.md" "$tmp/repo3" main old "$tmp/out"
check "a stale base is fine for a branch cut from it" '[ "$rc" -eq 0 ] && grep -q "old.txt" "$(dirname "$last")/diff.patch"'

echo "--- diff writers from the Agent: trailers"
w="$tmp/writers"
git init -q -b main "$w"
printf 'a\n' > "$w/a.txt" && git -C "$w" add a.txt && git -C "$w" commit -q -m root
wbase=$(git -C "$w" rev-parse HEAD)
git -C "$w" checkout -q -b work
printf 'b\n' > "$w/b.txt" && git -C "$w" add b.txt && git -C "$w" commit -q -m "built" -m "Agent: codex"
printf 'c\n' > "$w/c.txt" && git -C "$w" add c.txt && git -C "$w" commit -q -m "fixed by the chief" -m "Agent: claude"
run ok diff "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "a builder's and a chief's commits leave antigravity" '[ "$rc" -eq 0 ] && [ "$(who 1)" = agy ] && [ "$(who 2)" = none ] && [ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by claude codex)." ]'
git -C "$w" checkout -q -b side "$wbase"
printf 's\n' > "$w/s.txt" && git -C "$w" add s.txt && git -C "$w" commit -q -m side -m "Agent: codex"
git -C "$w" checkout -q work && git -C "$w" merge -q --no-edit side
run ok diff "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "a merge commit with no trailer is not a writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = agy ]'
printf 'd\n' > "$w/d.txt" && git -C "$w" add d.txt && git -C "$w" commit -q -m "no trailer"
nosha=$(git -C "$w" rev-parse --short HEAD)
run ok diff "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "a commit with no trailer exits 4, naming it, before any reader" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && printf "%s" "$err" | grep -q "$nosha" && printf "%s" "$err" | grep -q -- "--wrote"'
run ok diff --wrote claude "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "--wrote names who wrote the commits with no trailer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = agy ]'
git -C "$w" commit -q --allow-empty -m "odd" -m "Agent: gemini"
run ok diff --wrote claude "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "a trailer naming no known agent exits 4" '[ "$rc" -eq 4 ] && printf "%s" "$err" | grep -q gemini'
run ok follow-up "$dfolder" "$tmp/q.md" --wrote codex
check "follow-up takes no --wrote" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ]'

if [ "$fail" -ne 0 ]; then echo "test-review: FAILED"; exit 1; fi
echo "test-review: all passed"
exit 0
