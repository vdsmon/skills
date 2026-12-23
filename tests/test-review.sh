#!/usr/bin/env bash
# Offline snapshot and handback checks using a fake Orca host.
set -u
here=$(cd "$(dirname "$0")" && pwd)
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/review-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export HOME="$tmp" GIT_CONFIG_NOSYSTEM=1
unset REVIEW_MODEL REVIEW_CODEX_MODEL CODEX_HOME REVIEW_CLAUDE_MODEL REVIEW_ANTIGRAVITY_MODEL REVIEW_CODEX_EFFORT REVIEW_CLAUDE_EFFORT REVIEW_ANTIGRAVITY_EFFORT CLAUDE_JOB_DIR ORCA_TERMINAL_HANDLE CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID
mkdir -p "$tmp/.codex"
printf '%s' '{"models":[{"slug":"gpt-6.2-sol","visibility":"list"},{"slug":"gpt-6.2-astra","visibility":"list"},{"slug":"gpt-6.10-astra","visibility":"hide"},{"slug":"gpt-6-astra","visibility":"list"}]}' > "$tmp/.codex/models_cache.json"

mkdir -p "$tmp/bin" "$tmp/scripts" "$tmp/out"
cp "$here/../bin/"{review.sh,review-worker.py,orca-identity.sh,models.py,roles.py,review-prompt-method.md,review-prompt-analysis.md,review-prompt-premortem.md} "$tmp/scripts/"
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
sed '/^Held by:/d' "$tmp/plan.md" > "$tmp/plan-unowned.md"
printf 'stdin that must not reach codex\n' > "$tmp/stdin-feed"

cp "$here/fixtures/review-orca.py" "$tmp/bin/orca-host"
# Orca lists the models in FAKE_MODELS. With it empty Orca cannot answer, so only GPT resolves, from Codex's cache.
cat > "$tmp/bin/orca" <<'SH'
#!/bin/sh
if [ "$1 $2" = "agent models" ]; then
  [ -n "${FAKE_MODELS:-}" ] || exit 1
  exec cat "$FAKE_MODELS"
fi
exec "$(dirname "$0")/orca-host" "$@"
SH
chmod +x "$tmp/bin/orca-host"
chmod +x "$tmp/bin/orca"
# The coordinator is a Codex chat, which carries its harness session beside its Orca one.
export ORCA_CLI_COMMAND="$tmp/bin/orca" ORCA_AGENT_SESSION_ID=test-chat CODEX_THREAD_ID=test-coordinator
# catalog <file> <{agent: {model: "effort ..."}}>: what Orca answers when asked for models.
catalog() {
  python3 - "$2" > "$1" <<'PY'
import json, sys
print(json.dumps({"ok": True, "result": [
    {"agent": agent, "models": [{"id": name, "efforts": [{"value": e} for e in efforts.split()]} for name, efforts in listed.items()]}
    for agent, listed in json.loads(sys.argv[1]).items()]}))
PY
}
catalog "$tmp/models.json" '{
  "claude": {"claude-opus-7-9": "low medium high xhigh max", "claude-opus-7-10": "low medium high xhigh max", "opus": "low medium high xhigh max"},
  "codex": {"gpt-8-astra": "low medium high xhigh max"},
  "antigravity": {"gemini-9-neon": "low medium high xhigh", "claude-opus-8-0": "low medium high"}}'
export FAKE_MODELS="$tmp/models.json"

# run <codex outcome> <args...>: sets rc, last (stdout's last line), err, call (the first
# call's args dir). FAKE_CLAUDE and FAKE_ANTIGRAVITY are set per call, ok by default.
run() {
  export FAKE_CODEX=$1 FAKE_ARGS="$tmp/args-$RANDOM$RANDOM"; shift
  mkdir -p "$FAKE_ARGS"
  # Stdin carries text, so a codex call that inherits it would record it.
  bash "$review" "$@" < "$tmp/stdin-feed" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
  last=$(tail -n 1 "$tmp/stdout")
  # Orca wakes the caller when the reviewer reports; the fake one has reported already.
  local n=0
  while { [ "$rc" -eq 0 ] || [ "$rc" -eq 5 ]; } && [ -s "$last/pending" ] && [ "$n" -lt 6 ]; do
    bash "$review" collect "$last" < "$tmp/stdin-feed" > "$tmp/stdout" 2>> "$tmp/stderr"; rc=$?
    last=$(tail -n 1 "$tmp/stdout"); n=$((n + 1))
  done
  err=$(cat "$tmp/stderr"); call="$FAKE_ARGS/1"
}
# start <outcome> <args...>: only the start, as a coordinator does before it ends its turn.
start() {
  export FAKE_CODEX=$1 FAKE_ARGS="$tmp/args-$RANDOM$RANDOM"; shift
  mkdir -p "$FAKE_ARGS"
  bash "$review" "$@" < "$tmp/stdin-feed" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
  last=$(tail -n 1 "$tmp/stdout"); err=$(cat "$tmp/stderr"); call="$FAKE_ARGS/1"
}
# has_args <dir> <a> <b>: argument <a> is directly followed by <b>.
has_args() {
  local f prev=
  for f in "$1"/[0-9]*; do [ "$prev" = "$2" ] && [ "$(cat "$f")" = "$3" ] && return 0; prev=$(cat "$f"); done
  return 1
}
prompt_of() { cat "$1/spec"; }
# who <n>: the family the n-th call of the last run went to, or "none".
who() { cat "$FAKE_ARGS/$1/who" 2>/dev/null || echo none; }
# body <answer>: the answer without its last line, the one naming the reader.
body() { sed '$d' "$1"; }

echo "--- plan review: prompt, model, snapshot, answer"
run ok plan "$tmp/plan.md" "$tmp/out"
folder=$(dirname "$last")
check "plan exits 0" '[ "$rc" -eq 0 ]'
check "last line is a non-empty answer.md" '[ "$(basename "$last")" = answer.md ] && [ -s "$last" ]'
check "folder holds the plan and the principle read from it" 'cmp -s "$folder/principle.md" "$tmp/principle.md" && cmp -s "$folder/plan.md" "$tmp/plan.md"'
check "prompt carries the principle verbatim" 'prompt_of "$call" | grep -qF "R&D first, paths like C:\\tmp\\n stay literal."'
check "prompt carries the template text" 'prompt_of "$call" | grep -q "^Stand-in plan template: judge the plan.$" && prompt_of "$call" | grep -q "^End of plan template.$"'
check "token is gone from the prompt" '! prompt_of "$call" | grep -qF "{{PRINCIPLE}}"'
check "model is the newest Astra Orca lists, ahead of Codex's own cache" 'has_args "$call" --model gpt-8-astra'
check "the reviewer gets the absolute snapshot, a reading brief and a handback channel" 'grep -qF "$folder" "$call/spec" && grep -q "Leave the checkout and the snapshot untouched" "$call/spec" && grep -q "body of worker_done" "$call/spec"'
check "reasoning effort high" 'has_args "$call" --effort high'
check "the dispatch receipt survives collection" 'grep -q dispatchId "$folder/review-codex.receipt"'
check "answer keeps the review and ends with the script's reminder" 'head -n 1 "$last" | grep -qx "The review." && grep -q "^From the review script, not the reviewer\. Before you fix anything above" "$last"'
check "a plan held by claude is read by codex, and the answer's last line says so" '[ "$(who 1)" = codex ] && [ "$(tail -n 1 "$last")" = "Read by codex, a family that wrote none of it (written by claude)." ]'
check "the folder records who wrote it and who read it" '[ "$(cat "$folder/wrote")" = claude ] && [ "$(cat "$folder/reader")" = codex ]'
check "a first read says nothing about a second" '! grep -q "^This is read" "$last"'

echo "--- nothing waits: start returns, Orca wakes the coordinator, collect saves"
start ok plan "$tmp/plan.md" "$tmp/out-start"
check "a start returns at once with the folder, before any report, and says to collect" '[ "$rc" -eq 0 ] && [ -d "$last" ] && [ -s "$last/pending" ] && [ ! -e "$last/answer.md" ] && printf "%s" "$err" | grep -q "crew review collect $last"'
pending=$last

FAKE_CODEX=reading bash "$review" collect "$pending" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
check "collect while the reviewer still reads exits 5, starts no one else and keeps the review open" '[ "$rc" -eq 5 ] && [ "$(who 2)" = none ] && [ -s "$pending/pending" ] && grep -q "still reading" "$tmp/stderr"'
bash "$review" collect "$pending" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?
check "collect after the report saves the answer and closes the review" '[ "$rc" -eq 0 ] && [ "$(tail -n 1 "$tmp/stdout")" = "$pending/answer.md" ] && [ ! -e "$pending/pending" ]'
check "collect with no review under way exits 4" '! bash "$review" collect "$pending" 2>/dev/null'
printf 'Question A\n' > "$tmp/qa.md"; printf 'Question B\n' > "$tmp/qb.md"
start ok follow-up "$pending" "$tmp/qa.md"
check "a second follow-up while the first is under way is refused, and leaves the first question alone" '! bash "$review" follow-up "$pending" "$tmp/qb.md" 2>/dev/null && grep -q "Question A" "$pending/question-2.md"'
FAKE_CODEX=fail bash "$review" collect "$pending" > /dev/null 2> "$tmp/stderr"; rc=$?
check "a failed collect keeps the review open and says how to give it up" '[ "$rc" -eq 4 ] && [ -s "$pending/pending" ] && grep -q "remove $pending/pending" "$tmp/stderr"'
bash "$review" collect "$pending" > /dev/null 2>&1

echo "--- REVIEW_MODEL from the environment"
REVIEW_MODEL=other-model run ok plan "$tmp/plan.md" "$tmp/out"
check "REVIEW_MODEL overrides the model" 'has_args "$call" --model other-model'
check "the same principle again is read 2, with the stop" 'grep -q "^This is read 2 of this change\. A blocker on a spot you already fixed is a stop" "$last"'
REVIEW_CODEX_MODEL=codex-model run ok plan "$tmp/plan.md" "$tmp/out"
check "REVIEW_CODEX_MODEL does too" 'has_args "$call" --model codex-model'
export FAKE_MODELS=
run ok plan "$tmp/plan.md" "$tmp/out"
check "without Orca's list Codex reads as the newest Astra its cache shows" 'has_args "$call" --model gpt-6.2-astra'
cp "$tmp/.codex/models_cache.json" "$tmp/cache.bak"
printf '%s' '{"models":[{"slug":"gpt-6.2-astra","visibility":"list"},{"slug":"gpt-6.10-astra","visibility":"list"}]}' > "$tmp/.codex/models_cache.json"
run ok plan "$tmp/plan.md" "$tmp/out"
check "versions compare as numbers" 'has_args "$call" --model gpt-6.10-astra'
rm "$tmp/.codex/models_cache.json"
catalog "$tmp/only-neon.json" '{"antigravity": {"gemini-9-neon": "low medium high xhigh"}}'
FAKE_MODELS="$tmp/only-neon.json" run ok plan "$tmp/plan.md" "$tmp/out"
check "no listed Astra skips Codex and the writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ] && has_args "$call" --model gemini-9-neon'
run ok plan "$tmp/plan.md" "$tmp/out"
check "no listed Neon or override never launches Antigravity" '[ "$rc" -eq 3 ] && [ "$(who 1)" = none ] && grep -qF "antigravity has no listed Neon or REVIEW_ANTIGRAVITY_MODEL." "$tmp/stderr"'
run ok plan --exclude antigravity "$tmp/plan-unowned.md" "$tmp/out" --wrote codex
check "nor Claude with no listed Opus" '[ "$rc" -eq 3 ] && [ "$(who 1)" = none ] && grep -qF "claude has no listed Opus or REVIEW_CLAUDE_MODEL." "$tmp/stderr"'
FAKE_INSTALLED=codex run ok plan "$tmp/plan.md" "$tmp/out"
check "no listed model or alternative leaves review blocked" '[ "$rc" -eq 3 ] && grep -q "no listed Astra" "$tmp/stderr"'
mv "$tmp/cache.bak" "$tmp/.codex/models_cache.json"
export FAKE_MODELS="$tmp/models.json"
FAKE_CLAUDE=usage run usage plan "$tmp/plan-unowned.md" "$tmp/out" --wrote codex
check "Claude reads as the newest listed Opus" 'has_args "$call" --model claude-opus-7-10'
check "and Antigravity as the newest listed Neon" '[ "$(who 2)" = antigravity ] && has_args "$FAKE_ARGS/2" --model gemini-9-neon'
REVIEW_ANTIGRAVITY_MODEL=claude-opus-8-0 run usage plan "$tmp/plan.md" "$tmp/out"
check "an override to another family's model is passed over, also after a fallback" '[ "$rc" -eq 3 ] && [ "$(who 1)" = codex ] && [ "$(who 2)" = none ] && [ ! -e "$last/answer.md" ] && grep -qF "antigravity model claude-opus-8-0 belongs to family claude." "$tmp/stderr"'
REVIEW_MODEL=opus run ok plan "$tmp/plan.md" "$tmp/out"
check "so is a bare alias of it, and the next family reads" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ] && [ "$(who 2)" = none ]'
REVIEW_ANTIGRAVITY_MODEL=claude-opus-8-0 run ok plan "$tmp/plan-unowned.md" "$tmp/out" --wrote codex --exclude claude
check "and an override to an excluded family" '[ "$rc" -eq 3 ] && [ "$(who 1)" = none ]'
FAKE_CLAUDE=usage REVIEW_ANTIGRAVITY_MODEL=claude-opus-8-0 run usage plan "$tmp/plan-unowned.md" "$tmp/out" --wrote codex
check "an override to Claude under Antigravity is never recorded as an Antigravity read" '[ "$rc" -eq 3 ] && [ "$(who 1)" = claude ] && [ "$(who 2)" = none ]'
REVIEW_ANTIGRAVITY_MODEL=claude-opus-8-0 run ok plan "$tmp/plan-unowned.md" "$tmp/out" --wrote codex --wrote gemini --exclude claude
check "an agent that wrote some of it stays out whatever model it is given" '[ "$rc" -eq 3 ] && [ "$(who 1)" = none ]'

echo "--- effort: what the model lists"
no_effort() { ! grep -qxF -- --effort "$1"/[0-9]*; }
catalog "$tmp/only-high.json" '{"claude": {"claude-opus-7-10": "high"}, "codex": {"gpt-8-astra": "low medium"}, "antigravity": {"gemini-9-neon": ""}}'
export FAKE_MODELS="$tmp/only-high.json"
FAKE_CLAUDE=usage run ok plan "$tmp/plan-unowned.md" "$tmp/out" --wrote codex
check "Claude drops from xhigh to the high its model lists" '[ "$(who 1)" = claude ] && has_args "$call" --effort high'
check "a model that lists no effort gets no --effort" '[ "$(who 2)" = antigravity ] && has_args "$FAKE_ARGS/2" --model gemini-9-neon && no_effort "$FAKE_ARGS/2"'
run ok plan "$tmp/plan.md" "$tmp/out"
check "Codex drops from high to medium" '[ "$(who 1)" = codex ] && has_args "$call" --effort medium'
REVIEW_CODEX_EFFORT=xhigh run ok plan "$tmp/plan.md" "$tmp/out"
check "an effort set by hand is kept" 'has_args "$call" --effort xhigh'
REVIEW_MODEL=other-model run ok plan "$tmp/plan.md" "$tmp/out"
check "a model Orca does not list keeps the default effort" 'has_args "$call" --model other-model && has_args "$call" --effort high'
export FAKE_MODELS="$tmp/models.json"

echo "--- follow-up: same folder, model and reading brief again"
printf 'Why is step 2 risky?\n' > "$tmp/q.md"
run ok follow-up "$folder" "$tmp/q.md"
check "follow-up exits 0 with answer-2.md" '[ "$rc" -eq 0 ] && [ "$last" = "$folder/answer-2.md" ] && [ -s "$last" ]'
check "follow-up has the model" 'has_args "$call" --model gpt-8-astra'
check "a follow-up answer carries no reminder" '! grep -q "From the review script" "$last"'
check "a follow-up still names its reader" '[ "$(tail -n 1 "$last")" = "Read by codex, a family that wrote none of it (written by claude)." ]'
check "follow-up starts a fresh worker on the same snapshot" 'has_args "$call" --worktree current && grep -qF "$folder" "$call/spec" && grep -q "untouched" "$call/spec"'
check "follow-up prompt has the question and names the earlier answer" 'prompt_of "$call" | grep -q "Why is step 2 risky?" && prompt_of "$call" | grep -q "answer.md"'
run usage follow-up "$folder" "$tmp/q.md"
check "a follow-up refused by its reader goes to the next free family, never the writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = codex ] && [ "$(who 2)" = antigravity ] && [ "$(who 3)" = none ] && [ "$last" = "$folder/answer-3.md" ]'
check "the quota-limited reviewer was fenced before the fallback" '[ -f "$call/fenced" ]'
check "and says why in the answer's last line" '[ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by claude). codex was out of usage." ]'
rm "$folder/answer-3.md"
FAKE_ANTIGRAVITY=usage run usage follow-up "$folder" "$tmp/q.md"
check "a follow-up with every free family out of usage exits 3" '[ "$rc" -eq 3 ] && printf "%s" "$err" | grep -q "no family is free" && [ ! -e "$folder/answer-3.md" ]'
FAKE_ANTIGRAVITY=usage run usage follow-up "$folder" "$tmp/q.md"
run ok follow-up "$folder" "$tmp/q.md"
check "asking again after a refusal reuses number 3" '[ "$last" = "$folder/answer-3.md" ] && prompt_of "$call" | grep -q "answer-2.md"'
check "a relative folder still gives absolute paths" '(cd "$tmp" && bash "$review" follow-up "${folder#"$tmp"/}" q.md < "$tmp/stdin-feed" 2>/dev/null | tail -n 1 | grep -qx "$folder") && (cd "$tmp" && bash "$review" collect "${folder#"$tmp"/}" 2>/dev/null | tail -n 1 | grep -qx "$folder/answer-4.md")'

echo "--- failures"
FAKE_ANTIGRAVITY=usage run usage plan "$tmp/plan.md" "$tmp/out"
check "every free family out of usage exits 3, and the writer is never asked" '[ "$rc" -eq 3 ] && [ "$(who 1)" = codex ] && [ "$(who 2)" = antigravity ] && [ "$(who 3)" = none ]'
check "usage refusals are reported, with why no family is free" 'printf "%s" "$err" | grep -q "usage limit" && printf "%s" "$err" | grep -qF "no family is free to read this: codex is out of usage. claude wrote some of it. antigravity is out of usage."'
check "a refusal's last line is the folder the script prepared" '[ -d "$last" ] && cmp -s "$last/principle.md" "$tmp/principle.md" && cmp -s "$last/plan.md" "$tmp/plan.md" && [ ! -e "$last/answer.md" ]'
run fail plan "$tmp/plan.md" "$tmp/out"
check "other Codex failure exits 4 with the log tail, and asks no other family" '[ "$rc" -eq 4 ] && printf "%s" "$err" | grep -q "500 Internal Server Error" && [ "$(who 2)" = none ]'
run empty plan "$tmp/plan.md" "$tmp/out"
check "empty answer exits 4, not 0" '[ "$rc" -eq 4 ]'
run uncertain-stop plan "$tmp/plan.md" "$tmp/out"
check "an unconfirmed stop cannot start the next reviewer" '[ "$rc" -eq 4 ] && grep -q stop_unknown "$tmp/stderr" && [ "$(who 2)" = none ]'
run launch-quota plan "$tmp/plan.md" "$tmp/out"
check "a settled quota failure with no worker report still falls back" '[ "$rc" -eq 0 ] && [ "$(who 2)" = antigravity ]'
run lost plan "$tmp/plan.md" "$tmp/out"
check "losing contact names the dispatch and starts no replacement" '[ "$rc" -eq 4 ] && grep -q "inspect 1 before retrying" "$tmp/stderr" && [ "$(who 2)" = none ]'
run wrong-sender plan "$tmp/plan.md" "$tmp/out"
check "another worker cannot supply this review" '[ "$rc" -eq 4 ] && grep -q "did not come from the reviewer" "$tmp/stderr"'
# A quota message quoted in the snapshot cannot classify a failed dispatch.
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
check "Claude receives its Opus model, effort and snapshot" 'has_args "$call" --model claude-opus-7-10 && has_args "$call" --effort xhigh && grep -qF "$cfolder" "$call/spec"'
check "claude's printed answer becomes the answer file, with the reminder and its reader" 'head -n 1 "$last" | grep -qx "The review." && grep -q "^From the review script" "$last" && [ "$(tail -n 1 "$last")" = "Read by claude, a family that wrote none of it (written by codex)." ]'
check "a review that quotes the usage words is still an answer" 'grep -q "hit your limit" "$last"'
FAKE_CLAUDE=usage run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "a quota refusal starts an independent Antigravity worker on the same snapshot" '[ "$rc" -eq 0 ] && [ "$(who 2)" = antigravity ] && prompt_of "$FAKE_ARGS/2" | grep -qF "$(dirname "$last")"'
check "the answer's last line says claude was out of usage" '[ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by codex). claude was out of usage." ] && printf "%s" "$err" | grep -q "claude was out of usage; antigravity is reading it now"'
FAKE_CLAUDE=usage FAKE_ANTIGRAVITY=short run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "a short whole review from antigravity, as recorded live, is an answer" '[ "$rc" -eq 0 ] && [ "$(who 2)" = antigravity ] && head -n 1 "$last" | grep -qx "No blockers."'
FAKE_CLAUDE=fail run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "another claude failure exits 4 with its log tail" '[ "$rc" -eq 4 ] && printf "%s" "$err" | grep -q "500 Internal Server Error" && [ "$(who 2)" = none ]'
FAKE_CLAUDE=usage FAKE_ANTIGRAVITY=usage run ok plan "$tmp/plan-codex.md" "$tmp/out"
check "claude and antigravity out of usage on a codex plan exits 3" '[ "$rc" -eq 3 ] && [ "$(who 3)" = none ]'
run usage plan "$tmp/plan.md" "$tmp/out"
check "codex out of usage on a claude plan: antigravity reads it" '[ "$rc" -eq 0 ] && [ "$(who 2)" = antigravity ] && [ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by claude). codex was out of usage." ]'
plan_with "$tmp/principle.md" "$tmp/plan-bare-id.md" "0123abcd-1111"
run ok plan "$tmp/plan-bare-id.md" "$tmp/out"
check "a Held by without its agent exits 4 before any reader" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && grep -q "<family>" "$tmp/stderr"'
plan_with "$tmp/principle.md" "$tmp/plan-family-only.md" "gemini"
run ok plan "$tmp/plan-family-only.md" "$tmp/out"
check "a Held by with a model family alone excludes that family" '[ "$rc" -eq 0 ] && [ "$(who 1)" = codex ] && [ "$(cat "$(dirname "$last")/wrote")" = antigravity ]'
run ok plan --wrote codex "$tmp/plan.md" "$tmp/out"
check "--wrote adds a writer the file does not show" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ] && [ "$(cat "$(dirname "$last")/wrote")" = "codex claude" ]'
plan_with "$tmp/principle.md" "$tmp/plan-unheld.md" ""
sed -i.bak '/^Held by:/d' "$tmp/plan-unheld.md"
run ok plan "$tmp/plan-unheld.md" "$tmp/out"
check "a plan with no holder exits 4 before any reader, asking for --wrote" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && printf "%s" "$err" | grep -q "pass --wrote"'
run ok plan "$tmp/plan-unheld.md" "$tmp/out" --wrote antigravity
check "and --wrote, anywhere on the line, names its writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = codex ] && [ "$(cat "$(dirname "$last")/wrote")" = antigravity ]'
run ok plan --wrote mistral "$tmp/plan.md" "$tmp/out"
check "--wrote takes only a family the crew knows" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && grep -q "not a model family" "$tmp/stderr"'
run ok plan --wrote gemini --wrote gpt "$tmp/plan-unowned.md" "$tmp/out"
check "--wrote gemini and gpt exclude the agents that run them" '[ "$rc" -eq 0 ] && [ "$(who 1)" = claude ] && [ "$(cat "$(dirname "$last")/wrote")" = "antigravity codex" ]'
plan_with "$tmp/principle.md" "$tmp/plan-gpt.md" "gpt 0199-bbbb"
run ok plan --exclude claude "$tmp/plan-gpt.md" "$tmp/out"
check "a Held by naming gpt is Codex's" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ] && [ "$(cat "$(dirname "$last")/wrote")" = codex ]'
FAKE_INSTALLED=codex run ok plan "$tmp/plan-codex.md" "$tmp/out"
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

echo "--- blind lab reads"
printf 'Original goal, frozen rule and floors.\n' > "$tmp/comparison.md"
printf 'raw attempt 1, failed\n' > "$tmp/raw"
printf 'persuasive prediction\n' > "$tmp/notebook.md"
run ok method "$tmp/comparison.md" "$tmp/raw"
check "a blind read needs explicit writers" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ]'
REVIEW_CODEX_EFFORT=xhigh run usage method --wrote claude "$tmp/comparison.md" "$tmp/raw"
lab=$(dirname "$last")
check "method read fences before fallback and skips the writer" '[ "$rc" -eq 0 ] && [ -e "$call/fenced" ] && [ "$(who 2)" = antigravity ] && has_args "$call" --effort xhigh'
check "blind snapshot has the rule and raw sources only" 'cmp "$tmp/comparison.md" "$lab/comparison.md" && cmp "$tmp/raw" "$lab/evidence" && ! grep -r -q "persuasive prediction" "$lab" && ! grep -q "Before you fix" "$last"'
run ok analysis --wrote claude --exclude codex "$tmp/comparison.md" "$tmp/raw"
check "a second reader can exclude the first without calling it a writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ] && [ "$(cat "$(dirname "$last")/wrote")" = claude ] && grep -q "Recompute" "$call/spec"'
run usage analysis --wrote claude --wrote antigravity "$tmp/comparison.md" "$tmp/raw"
check "analysis never falls back to a writer" '[ "$rc" -eq 3 ] && [ "$(who 2)" = none ]'
run uncertain-stop analysis --wrote claude "$tmp/comparison.md" "$tmp/raw"
check "uncertain stop prevents a duplicate analysis" '[ "$rc" -eq 4 ] && [ "$(who 2)" = none ]'
run usage analysis --wrote claude --exclude gemini "$tmp/comparison.md" "$tmp/raw"
check "fallback retains exclusions after wake" '[ "$rc" -eq 3 ] && [ "$(who 2)" = none ]'

echo "--- premortem: primary artifacts, Claude first"
printf 'Thesis: the cache is the bottleneck. See src/cache.py.\n' > "$tmp/framing.md"
run ok premortem "$tmp/framing.md" "$tmp/out"
check "a premortem needs to know who framed it" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && grep -q -- "--wrote" "$tmp/stderr"'
run ok premortem --wrote gemini "$tmp/framing.md"
pfolder=$(dirname "$last")
check "Claude reads it first, from a premortem folder beside the framing" '[ "$rc" -eq 0 ] && [ "$(who 1)" = claude ] && [ "$(dirname "$pfolder")" = "$tmp/reviews" ] && case $(basename "$pfolder") in premortem-*) true ;; *) false ;; esac'
check "the folder holds the framing, the prompt and who framed it" 'cmp -s "$tmp/framing.md" "$pfolder/framing.md" && cmp -s "$here/../bin/review-prompt-premortem.md" "$pfolder/prompt.md" && [ "$(cat "$pfolder/wrote")" = antigravity ]'
check "the reader is sent to the primary artifacts, not held to the snapshot" 'grep -qF "Review the framing in $pfolder/framing.md and inspect the primary artifacts" "$call/spec" && ! grep -q "Read only the supplied artifacts" "$call/spec" && grep -q "Leave all files untouched" "$call/spec" && grep -qF "run crew review collect $pfolder" "$call/spec"'
check "its answer carries no fix reminder" 'head -n 1 "$last" | grep -qx "The review." && ! grep -q "From the review script" "$last"'
run ok premortem --wrote claude "$tmp/framing.md" "$tmp/out"
check "a framing by Claude goes to Codex, with the newest Astra" '[ "$rc" -eq 0 ] && [ "$(who 1)" = codex ] && has_args "$call" --model gpt-8-astra'
run ok premortem --wrote claude --exclude gpt "$tmp/framing.md" "$tmp/out"
check "--exclude takes a family name" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ]'

REVIEW_MODEL=gpt-7-sol run ok premortem --wrote gemini "$tmp/framing.md" "$tmp/out"
check "REVIEW_MODEL sets Codex's model and does not pick the family" '[ "$(who 1)" = claude ] && has_args "$call" --model claude-opus-7-10'
REVIEW_MODEL=gpt-7-sol run ok premortem --wrote gemini --exclude claude --exclude gemini "$tmp/framing.md" "$tmp/out"
check "with the other families excluded, a GPT the user names reads what Claude could have" '[ "$rc" -eq 0 ] && [ "$(who 1)" = codex ] && has_args "$call" --model gpt-7-sol'
REVIEW_CLAUDE_MODEL=claude-opus-7-9 run ok plan --wrote gemini --exclude gpt --exclude gemini "$tmp/plan-unowned.md" "$tmp/out"
check "and an Opus the user names reads what Codex could have" '[ "$rc" -eq 0 ] && [ "$(who 1)" = claude ] && has_args "$call" --model claude-opus-7-9'
REVIEW_MODEL=gpt-7-sol run usage premortem --wrote gemini --exclude claude --exclude gemini "$tmp/framing.md" "$tmp/out"
check "out of usage, no other model stands in for the one named" '[ "$rc" -eq 3 ] && [ "$(who 1)" = codex ] && [ "$(who 2)" = none ]'
REVIEW_CLAUDE_MODEL=claude-opus-7-9 run ok premortem --wrote claude --exclude gpt --exclude gemini "$tmp/framing.md" "$tmp/out"
check "and a named model of a family that wrote it reads nothing" '[ "$rc" -eq 3 ] && [ "$(who 1)" = none ]'

echo "--- whose review it is, and where its wakes go"
be() { # <who>: this shell becomes that session. Any other name is a background Claude session with that id.
  unset ORCA_AGENT_SESSION_ID CODEX_THREAD_ID CLAUDE_CODE_SESSION_ID CLAUDE_JOB_DIR ORCA_PANE_KEY
  export ORCA_TERMINAL_HANDLE=term_inherited
  case $1 in
    chat) export ORCA_AGENT_SESSION_ID=test-chat CODEX_THREAD_ID=test-coordinator ;;
    terminal) export ORCA_TERMINAL_HANDLE=term_own CODEX_THREAD_ID=in-terminal ;;
    nameless) ;;
    two-names) export CODEX_THREAD_ID=inner CLAUDE_CODE_SESSION_ID=first ;;
    resumed) export ORCA_TERMINAL_HANDLE=term_resumed CLAUDE_CODE_SESSION_ID=first ;; # "first", now in a terminal
    *) export CLAUDE_JOB_DIR="$tmp/job" CLAUDE_CODE_SESSION_ID=$1 ORCA_PANE_KEY=inherited ;;
  esac
}
crew() { shift; bash "$review" "$@" > "$tmp/stdout" 2> "$tmp/stderr"; rc=$?; } # as bin/crew runs it
# begin <codex outcome>: the background session "first" starts a review that codex reads and claude can take on.
begin() { be first; start "$1" plan --from term_first --wrote gemini "$tmp/plan-unowned.md" "$tmp/out"; held=$last; }
woken_at() { has_args "$FAKE_ARGS/$1" --from "$2"; } # <n-th reader> <handle>
collected_by() { cat "$FAKE_ARGS/$1/collected-by" 2>/dev/null || echo nobody; }
recorded() { [ "$(cat "$held/caller")" = "$(printf '%s\n%s' "$1" "$2")" ]; } # <session> <address>
printf 'Why?\n' > "$tmp/why.md"

be terminal; start ok plan "$tmp/plan.md" "$tmp/out"
check "an Orca terminal is woken at its own handle" '[ "$rc" -eq 0 ] && woken_at 1 term_own'
be chat; start ok plan "$tmp/plan.md" "$tmp/out"
check "a chat is woken as itself, whatever handle it carries" '[ "$rc" -eq 0 ] && ! grep -qxF -- --from "$call"/[0-9]*'
unasked() { start ok plan "$@" "$tmp/plan.md" "$tmp/unasked"; [ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && [ ! -e "$tmp/unasked" ] && grep -q "pass --from" "$tmp/stderr"; }
be first
check "a background Claude session starts nothing on an address it may have inherited" 'unasked && unasked --from self && ORCA_AGENT_SESSION_ID=other-chat unasked'

begin ok; eval "$(sed -n 's/.*Then run: //p' "$tmp/stderr")"
check "the command crew review prints collects for the session that asked, with no flag" '[ "$rc" -eq 0 ] && [ "$(collected_by 1)" = term_first ]'
begin ok; eval "$(sed -n 's/.*Review done, run //p' "$call/spec")"
check "so does the command in the reviewer's subject" '[ "$rc" -eq 0 ] && [ "$(collected_by 1)" = term_first ]'
begin usage; crew review collect "$held"; first_rc=$rc; crew review collect "$held"
check "a fallback wakes the same session, which collects it" '[ "$first_rc" -eq 5 ] && woken_at 2 term_first && [ "$rc" -eq 0 ] && [ "$(collected_by 2)" = term_first ]'
begin usage; be resumed; crew review collect "$held"
check "the same session resumed in a terminal is woken there, not where it started" '[ "$rc" -eq 5 ] && woken_at 2 term_resumed && recorded "claude first" term_resumed'
be first; crew review collect "$held"
check "and back in the background, at the last address it had" '[ "$rc" -eq 0 ] && [ "$(collected_by 2)" = term_resumed ]'

begin ok; crew review collect "$held"; answered=$held; answered_args=$FAKE_ARGS
begin usage
for other in second nameless two-names terminal chat; do
  be "$other"
  crew review collect "$held"
  check "$other is refused before it can stop the reader" '[ "$rc" -eq 4 ] && [ ! -e "$FAKE_ARGS/1/fenced" ] && [ -s "$held/pending" ] && recorded "claude first" term_first && grep -q "held by claude first" "$tmp/stderr"'
  FAKE_ARGS=$answered_args crew review follow-up "$answered" "$tmp/why.md"
  check "and before it asks a follow-up" '[ "$rc" -eq 4 ] && [ ! -e "$answered_args/2" ] && [ ! -e "$answered/question-2.md" ]'
done
be second; crew review collect --from self "$held"
check "a background session cannot take over without naming its address" '[ "$rc" -eq 4 ] && [ ! -e "$FAKE_ARGS/1/fenced" ] && grep -q "pass --from" "$tmp/stderr"'

FAKE_CODEX=reading crew review collect --from term_second "$held"; pending_rc=$rc
FAKE_CODEX=fail crew review collect --from term_second "$held"; failed_rc=$rc
crew review follow-up --from term_second "$held" "$tmp/why.md"
check "a pending collect, a failed one and a refused follow-up move nothing" '[ "$pending_rc" -eq 5 ] && [ "$failed_rc" -eq 4 ] && [ "$rc" -eq 4 ] && recorded "claude first" term_first'
crew review collect --from term_second "$held"
check "a takeover that starts the next reader moves the review and its wakes" '[ "$rc" -eq 5 ] && woken_at 2 term_second && recorded "claude second" term_second'
be first; crew review collect "$held"
check "and the first session no longer holds it" '[ "$rc" -eq 4 ] && [ "$(collected_by 2)" = nobody ]'
be second; crew review collect "$held"; collected_rc=$rc; crew review follow-up "$held" "$tmp/why.md"
check "the new holder needs no flag again, for the answer or a follow-up" '[ "$collected_rc" -eq 0 ] && [ "$(collected_by 2)" = term_second ] && [ "$rc" -eq 0 ] && woken_at 3 term_second'

begin ok; be chat; crew review collect --from self "$held"
check "a chat takes a finished review over as itself" '[ "$rc" -eq 0 ] && [ "$(collected_by 1)" = chat ] && recorded "codex test-coordinator" chat'
crew review follow-up "$held" "$tmp/why.md"
check "and holds it for the follow-up" '[ "$rc" -eq 0 ] && ! grep -qxF -- --from "$FAKE_ARGS/2"/[0-9]*'

be nameless
check "a shell with no session starts nothing on a handle it may have inherited" unasked
start usage plan --from term_given --wrote gemini "$tmp/plan-unowned.md" "$tmp/out"; held=$last
crew review collect "$held"
check "a shell with no session is never taken for the one that started, even its own" '[ "$rc" -eq 4 ] && [ ! -e "$FAKE_ARGS/1/fenced" ]'
crew review collect --from term_given "$held"
check "so it names its address each time" '[ "$rc" -eq 5 ] && woken_at 2 term_given'
begin usage; rm "$held/caller"; crew review collect "$held"
check "a review with no recorded holder is refused too" '[ "$rc" -eq 4 ] && [ ! -e "$FAKE_ARGS/1/fenced" ] && grep -q "held by no known session" "$tmp/stderr"'
be chat

echo "--- grilling: the record alone, its own reminder"
# A record as record.py starts one, with the placeholder the two scripts must agree on.
unproposed=$(sed -n "s/^NO_PRINCIPLE='\(.*\)'$/\1/p" "$review")
check "record.py and review.sh share the placeholder of a principle not proposed yet" '[ -n "$unproposed" ] && grep -qF "## Principle\n\n$unproposed\n" "$here/../.agents/skills/grilling/scripts/record.py"'
mkdir -p "$tmp/plans/kettle"
record="$tmp/plans/kettle/plan.md"
printf '# kettle\n\nPhase: grilling.\nHeld by: claude 2222-cccc\n\n## Principle\n\n%s\n\n## What this is for\n\nTea for the office, R&D first.\n\n## Decisions\n' "$unproposed" > "$record"
printf 'Tea for the office, R&D first.\n' > "$tmp/purpose.md"
grilling_reminder="From the review script, not the reviewer. Weigh each objection before it reaches Victor: one that a fact settles gets one line naming the fact; the rest go to him as questions, in the reviewer's own words."
run ok grilling "$record" "$tmp/out"
gfolder=$(dirname "$last")
check "grilling exits 0 with answer.md last" '[ "$rc" -eq 0 ] && [ "$(basename "$last")" = answer.md ] && [ -s "$last" ]'
check "a fresh grilling-* folder" 'case $(basename "$gfolder") in grilling-*) true ;; *) false ;; esac'
check "a record fresh from record.py is read against what the subject is for" 'cmp -s "$gfolder/principle.md" "$tmp/purpose.md" && cmp -s "$gfolder/record.md" "$record"'
check "prompt is the grilling template with that sentence verbatim" 'prompt_of "$call" | grep -q "^Stand-in grilling template: judge the record.$" && prompt_of "$call" | grep -qxF "Tea for the office, R&D first." && ! prompt_of "$call" | grep -qF "{{PRINCIPLE}}"'
check "grilling is read-only in its folder with the model" 'grep -qF "$gfolder" "$call/spec" && grep -q "untouched" "$call/spec" && has_args "$call" --model gpt-8-astra'
check "answer keeps the review and ends with the grilling reminder, word for word, then its reader" 'head -n 1 "$last" | grep -qx "The review." && [ "$(body "$last" | sed "/^$/d" | tail -n 1)" = "$grilling_reminder" ] && [ "$(tail -n 1 "$last")" = "Read by codex, a family that wrote none of it (written by claude)." ]'
check "no plan or diff reminder in a grilling answer" '! grep -q "Before you fix anything above" "$last"'
sed 's/^Not proposed yet\.$/The kettle boils water and nothing else./' "$record" > "$tmp/record-closed.md"
printf 'The kettle boils water and nothing else.\n' > "$tmp/kettle-principle.md"
run ok grilling "$tmp/record-closed.md" "$tmp/out"
check "once the record proposes a principle, the read is against it" '[ "$rc" -eq 0 ] && cmp -s "$(dirname "$last")/principle.md" "$tmp/kettle-principle.md"'
run ok grilling "$record" "$tmp/out"
check "a second grilling read counts no reads" '[ "$rc" -eq 0 ] && ! grep -q "^This is read" "$last"'
run ok follow-up "$gfolder" "$tmp/q.md"
check "follow-up works in a grilling folder" '[ "$rc" -eq 0 ] && [ "$last" = "$gfolder/answer-2.md" ] && grep -q "untouched" "$call/spec" && ! grep -q "From the review script" "$last"'
FAKE_ANTIGRAVITY=usage run usage grilling "$record" "$tmp/out"
check "a grilling read with every free family out of usage exits 3" '[ "$rc" -eq 3 ]'
run ok grilling
check "grilling with no argument exits 4, prints the grilling usage line, never calls codex" '[ "$rc" -eq 4 ] && [ ! -e "$call" ] && printf "%s" "$err" | grep -qxF "crew review grilling [--wrote <family>]... <plan-file> [<out-dir>]"'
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
check "diff runs read-only in the snapshot folder" 'grep -qF "$dfolder" "$call/spec" && grep -q "untouched" "$call/spec"'
check "a diff's writers come from its commits' Agent: trailers" '[ "$(cat "$dfolder/wrote")" = claude ] && [ "$(who 1)" = codex ]'
plan_with "$tmp/kettle-principle.md" "$tmp/plans/kettle/plan-built.md"
run ok diff "$tmp/plans/kettle/plan-built.md" "$repo" "$base" "$head"
check "a diff given the plan file is read against its principle, into reviews/ beside it" '[ "$rc" -eq 0 ] && cmp -s "$(dirname "$last")/principle.md" "$tmp/kettle-principle.md" && [ "$(dirname "$(dirname "$last")")" = "$tmp/plans/kettle/reviews" ]'
check "with no accepted trade-offs the folder names none" '[ ! -e "$dfolder/accepted-trade-offs.md" ]'
settled='- The write race. Why: one installer runs at a time.'
{ cat "$tmp/plans/kettle/plan-built.md"; printf '\n## Accepted trade-offs\n\n%s\n' "$settled"; } > "$tmp/plan-settled.md"
run ok diff "$tmp/plan-settled.md" "$repo" "$base" "$head" "$tmp/out"
check "a plan's accepted trade-offs reach the diff reader, beside its principle" '[ "$rc" -eq 0 ] && [ "$(cat "$(dirname "$last")/accepted-trade-offs.md")" = "$settled" ] && cmp -s "$(dirname "$last")/principle.md" "$tmp/kettle-principle.md"'
{ cat "$tmp/principle.md"; printf '\n## Accepted trade-offs\n\n%s\n' "$settled"; } > "$tmp/purpose-settled.md"
run ok diff "$tmp/purpose-settled.md" "$repo" "$base" "$head" "$tmp/out"
check "a purpose file's trade-offs do too, and recording them does not restart the count of reads" '[ "$(cat "$(dirname "$last")/accepted-trade-offs.md")" = "$settled" ] && cmp -s "$(dirname "$last")/principle.md" "$tmp/principle.md" && grep -q "^This is read" "$last"'
run ok diff "$tmp/principle.md" "$repo" "$base" "$base" "$tmp/out"
check "an empty range cannot start an uncollectable review" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ]'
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
printf 'c\n' > "$w/c.txt" && git -C "$w" add c.txt && git -C "$w" commit -q -m "fixed by the architect" -m "Agent: claude"
run ok diff "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "a builder's and an architect's commits leave antigravity" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ] && [ "$(who 2)" = none ] && [ "$(tail -n 1 "$last")" = "Read by antigravity, a family that wrote none of it (written by claude codex)." ]'
git -C "$w" checkout -q -b side "$wbase"
printf 's\n' > "$w/s.txt" && git -C "$w" add s.txt && git -C "$w" commit -q -m side -m "Agent: codex"
git -C "$w" checkout -q work && git -C "$w" merge -q --no-edit side
run ok diff "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "a merge commit with no trailer is not a writer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ]'
printf 'd\n' > "$w/d.txt" && git -C "$w" add d.txt && git -C "$w" commit -q -m "no trailer"
nosha=$(git -C "$w" rev-parse --short HEAD)
run ok diff "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "a commit with no trailer exits 4, naming it, before any reader" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ] && printf "%s" "$err" | grep -q "$nosha" && printf "%s" "$err" | grep -q -- "--wrote"'
run ok diff --wrote claude "$tmp/principle.md" "$w" "$wbase" work "$tmp/out"
check "--wrote names who wrote the commits with no trailer" '[ "$rc" -eq 0 ] && [ "$(who 1)" = antigravity ]'
git -C "$w" checkout -q -b families "$wbase"
git -C "$w" commit -q --allow-empty -m "by family" -m "Agent: gemini"
git -C "$w" commit -q --allow-empty -m "by the other name" -m "Agent: gpt"
run ok diff "$tmp/principle.md" "$w" "$wbase" families "$tmp/out"
check "trailers may name the model family" '[ "$rc" -eq 0 ] && [ "$(who 1)" = claude ] && [ "$(cat "$(dirname "$last")/wrote")" = "codex antigravity" ]'
git -C "$w" commit -q --allow-empty -m "odd" -m "Agent: mistral"
run ok diff --wrote claude "$tmp/principle.md" "$w" "$wbase" families "$tmp/out"
check "a trailer naming no known family exits 4" '[ "$rc" -eq 4 ] && printf "%s" "$err" | grep -q mistral'
echo "--- which reads are of one change"
c="$tmp/counted"; rounds="$tmp/rounds"; day=0
git init -q -b main "$c"
# commit <file>: one more commit, a day after the last.
commit() {
  day=$((day + 1)); printf '%s\n' "$day" > "$c/$1"; git -C "$c" add "$1"
  GIT_AUTHOR_DATE="$((1700000000 + day * 86400)) +0000" git -C "$c" commit -q -m "$1" -m "Agent: claude"
}
# read_is <n> <purpose> <base> <head>: a review of that range says it is read <n>; a first read says nothing.
read_is() {
  printf '%s\n' "$2" > "$tmp/purpose-counted.md"
  run ok diff "$tmp/purpose-counted.md" "$c" "$3" "$4" "$rounds"
  [ "$rc" -eq 0 ] && [ "$(sed -n 's/^This is read \([0-9]*\) .*/\1/p' "$last")" = "${1#1}" ]
}
commit root; git -C "$c" checkout -q -b one; commit one-a; commit one-b
check "a change starts at read 1" 'read_is 1 "Purpose." main one'
check "an edited purpose does not restart the count" 'read_is 2 "Purpose, reworded." main one'
git -C "$c" checkout -q main; commit landed; git -C "$c" checkout -q one
git -C "$c" rebase -q -x 'git commit -q --amend -m reworded -m "Agent: claude"' main; commit one-c
check "nor do a rebase that rewords every commit and a fix" '[ "$(git -C "$c" log --format=%s one | grep -c reworded)" = 2 ] && read_is 3 "Purpose." main one'
git -C "$c" checkout -q -b two main; commit two-a
check "a sibling branch with the same purpose starts its own" 'read_is 1 "Purpose." main two'
git -C "$c" checkout -q -b both main; git -C "$c" merge -q --no-ff -m both one; git -C "$c" merge -q --no-ff -m both two
check "so does the branch that merges both" 'read_is 1 "Purpose." main both --wrote claude'
seen=$(git -C "$c" rev-parse one); git -C "$c" checkout -q one; commit one-d
check "a read of only the new commits goes on counting" 'read_is 4 "Purpose." "$seen" one'
seen=$(git -C "$c" rev-parse one); commit one-e
check "and so does the next, under an edited purpose" 'read_is 5 "Purpose, reworded." "$seen" one'

run ok follow-up "$dfolder" "$tmp/q.md" --wrote codex
check "follow-up takes no --wrote" '[ "$rc" -eq 4 ] && [ "$(who 1)" = none ]'

if [ "$fail" -ne 0 ]; then echo "test-review: FAILED"; exit 1; fi
echo "test-review: all passed"
exit 0
