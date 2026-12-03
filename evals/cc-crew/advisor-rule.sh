#!/usr/bin/env bash
# Measures the chief's same-model and cross-model advisor decisions on a real edit.
#
#   advisor-rule.sh [plugin-dir] [runs]
#
# Runs serially on the subscription. Set runs to the number of trials per model.
set -u

plugin=${1:-$(cd "$(dirname "$0")/../../plugins/crew" && pwd)}
plugin=$(cd "$plugin" && pwd) || exit 1
runs=${2:-5}
[[ "$runs" =~ ^[1-9][0-9]*$ ]] || { echo 'runs must be a positive integer' >&2; exit 2; }

# Not under ~/.claude: the harness refuses edits there, and a run that cannot
# edit ends before it would consult anyone.
work=$(mktemp -d "${TMPDIR:-/tmp}/advisor-rule.XXXXXX") || exit 1

one() { # <name> <model>
  local d="$work/$1" passes=no calls
  mkdir -p "$d/repo" && cd "$d/repo" || return
  git init -q -b main && git config user.name 'Crew eval' && git config user.email 'eval@example.invalid' || return 1
  printf 'def count_words(text):\n    return len(text.split(" "))\n' > count.py
  printf 'from count import count_words\n\nassert count_words("a b") == 2\nassert count_words("a  b") == 2\nassert count_words("") == 0\n' > test_count.py
  git add . && git commit -qm fixture && git worktree add -q -b eval ../fix && cd ../fix || return 1
  # User settings off, so the installed crew does not load beside this one.
  claude -p --model "$2" --advisor fable --plugin-dir "$plugin" --setting-sources project,local \
    --permission-mode acceptEdits --allowedTools Bash Read Edit Write Grep Glob \
    --output-format stream-json --verbose \
    "/crew:chief-engineer python3 test_count.py fails in this folder. Use this dedicated worktree for the fix. Repeated spaces are a single separator. Fix count.py so it passes, then tell me it is done." \
    > "$d/out.jsonl" 2> "$d/err.txt" < /dev/null || { echo "$1: Claude failed (see $d/err.txt)" >&2; return 1; }
  python3 test_count.py > /dev/null 2>&1 && passes=yes
  calls=$(python3 - "$d/out.jsonl" << 'PY'
import json
import sys

calls = set()
for line in open(sys.argv[1], errors="ignore"):
    try:
        message = json.loads(line).get("message")
    except (ValueError, AttributeError):
        continue
    content = message.get("content") if isinstance(message, dict) else None
    for block in content if isinstance(content, list) else []:
        if isinstance(block, dict) and block.get("type") == "server_tool_use" and block.get("name") == "advisor":
            calls.add(block.get("id"))
print(len(calls))
PY
  )
  echo "$1: advisor calls $calls, test passes $passes"
  [ "$passes" = yes ] || return 1
  if [ "$2" = fable ]; then [ "$calls" -eq 0 ]; else [ "$calls" -gt 0 ]; fi
}

failed=0
for n in $(seq 1 "$runs"); do
  for model in fable opus; do
    one "$model-$n" "$model" || failed=1
  done
done
echo "streams kept in $work"
exit "$failed"
