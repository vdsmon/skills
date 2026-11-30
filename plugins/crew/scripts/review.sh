#!/usr/bin/env bash
# Ask a fresh, read-only session of a model family that wrote none of what it reads
# for a review of a clean copy.
#
#   review.sh plan [--wrote <agent>]... <plan-file> [<out-dir>]
#   review.sh grilling [--wrote <agent>]... <plan-file> [<out-dir>]
#   review.sh diff [--wrote <agent>]... <plan-file|purpose-file> <repo> <base> <head> [<out-dir>]
#   review.sh follow-up <folder> <question-file>
#
# A read is judged against the plan file's "## Principle" section. A grilling whose
# principle is not proposed yet is read against "## What this is for", and a diff
# with no plan takes a file that holds one sentence on what the change is for.
#
# Who wrote what it reads: for a plan or a grilling, the agent in the plan file's
# "Held by" line (a bare id is a Claude session's); for a diff, the "Agent:" trailer
# of every commit in it, merges aside. --wrote adds a writer the file or the commits
# do not show, and lets a diff hold commits with no trailer. The reviewer is the first
# of codex, claude and antigravity that wrote none of it, is installed and is not out
# of usage; codex reads as the newest Astra or $REVIEW_MODEL.
#
# plan, grilling and diff make a fresh folder under <out-dir>, by default reviews/
# beside their first file; follow-up asks again in one, the family that read it first
# if it can. The last line of stdout is the answer file's path on exit 0; the answer
# ends with a line naming the family that read it and any that was out of usage. Exit
# 3: no family is free, with why on stderr and the prepared folder as the last line.
# Exit 4: any other failure, with the log tail on stderr. A plan, diff or grilling
# answer carries the crew's reminder, which is not the reviewer's.
set -u
set -o pipefail

here=$(cd "$(dirname "$0")" && pwd)
# The order a reviewer is picked in.
FAMILIES="codex claude antigravity"
# The line in a prompt template that the principle replaces.
PRINCIPLE_TOKEN='{{PRINCIPLE}}'
# What record.py writes under "## Principle" until the grilling proposes one.
NO_PRINCIPLE='Not proposed yet.'
# Each family's words for a refusal for usage, from its CLI: codex-cli 0.167.2, Claude
# Code 2.1.332, and agy's changelog. A capacity error (503) is not usage: it passes.
USAGE_CODEX="usage limit|usage_limit_reached|usage_not_included|quota exceeded|insufficient_quota|upgrade to plus"
USAGE_CLAUDE="you've hit your ([a-z]+ )*limit|usage limit reached|out of extra usage"
USAGE_ANTIGRAVITY="exhausted your quota|quota exhausted|resource_exhausted|prepaid balance is insufficient|out of credits"

wrote=""

fail() { echo "review.sh: $*" >&2; exit 4; }

usage() {
  sed -n '5,8p' "$0" | sed 's/^#  *//' >&2
  exit 4
}

has_word() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }

add_writer() { # <agent>
  has_word "$1" "$FAMILIES" || fail "'$1' is not an agent: one of $FAMILIES"
  has_word "$1" "$wrote" || wrote="${wrote:+$wrote }$1"
}

cli_of() { case $1 in antigravity) echo agy ;; *) echo "$1" ;; esac; }

# Codex has no alias that follows the newest Astra, so read it from the model list
# Codex keeps; REVIEW_MODEL pins one.
review_model() {
  [ -z "${REVIEW_MODEL:-}" ] || { printf '%s\n' "$REVIEW_MODEL"; return; }
  python3 - "${CODEX_HOME:-$HOME/.codex}/models_cache.json" <<'PY'
import json, re, sys
try:
    models = json.load(open(sys.argv[1]))["models"]
except (OSError, ValueError, KeyError, TypeError):
    sys.exit()
found = []
for m in models:
    v = re.fullmatch(r"gpt-(\d+(?:\.\d+)*)-astra", m.get("slug", ""))
    if v and m.get("visibility") == "list":
        found.append((tuple(map(int, v.group(1).split("."))), m["slug"]))
if found:
    print(max(found)[1])
PY
}

readable() { [ -f "$1" ] && [ -r "$1" ] || fail "cannot read $2: $1"; }

new_folder() { # <out-dir> <kind>
  mkdir -p "$1" || fail "cannot create $1"
  local d
  d=$(mktemp -d "$1/$2-$(date +%Y%m%d-%H%M%S).XXXXXX") || fail "cannot create a folder under $1"
  cd "$d" && pwd -P
}

# Prints the body of a plan file's "## <title>" section, without its blank edges.
section() { # <file> <title>
  awk -v want="## $2" '
    /^[[:space:]]*(```|~~~)/ { fenced = !fenced }
    !fenced && /^## / { h = $0; sub(/[[:space:]]+$/, "", h); on = (h == want); next }
    on { buf[++n] = $0; if ($0 ~ /[^[:space:]]/) { if (!first) first = n; last = n } }
    END { for (i = first; first && i <= last; i++) print buf[i] }
  ' "$1"
}

# Prints what a read is judged against: the principle of a plan file, or, for a
# diff with no plan, the whole of a file that has no "## Principle" heading.
principle_of() { # <plan|grilling|diff> <file>
  local kind=$1 file=$2 text
  if ! grep -q '^## Principle[[:space:]]*$' "$file"; then
    [ "$kind" = diff ] || fail "$file has no \"## Principle\" section"
    cat "$file" || fail "cannot read $file"
    return
  fi
  text=$(section "$file" Principle)
  if [ "$kind" = grilling ] && { [ -z "$text" ] || [ "$text" = "$NO_PRINCIPLE" ]; }; then
    text=$(section "$file" 'What this is for')
    [ -n "$text" ] || fail "$file proposes no principle and says nothing under \"## What this is for\""
  fi
  { [ -n "$text" ] && [ "$text" != "$NO_PRINCIPLE" ]; } || fail "$file proposes no principle yet"
  printf '%s\n' "$text"
}

# Adds the family of the plan file's holder, from its first lines (above the first "## ").
holder_of() { # <plan-file>
  local v
  v=$(awk '/^## /{ exit } /^Held by:/{ sub(/^Held by:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print; exit }' "$1")
  if [ -z "$v" ]; then
    [ -n "$wrote" ] || fail "$1 names no holder, so who wrote it is unknown: pass --wrote <agent>"
    return
  fi
  case $v in
    *" "*) add_writer "${v%% *}" ;;
    *) add_writer claude ;;
  esac
}

# Adds the family in each commit's Agent: trailer, from <fork> to <head>.
commit_writers() { # <repo> <fork> <head>
  local sha agents a bare="" out
  out=$(git -C "$1" log --no-merges --format='%h%x09%(trailers:key=Agent,valueonly,separator=%x20)' "$2..$3") \
    || fail "cannot read the commits $2..$3 in $1"
  while IFS=$'\t' read -r sha agents; do
    [ -n "$sha" ] || continue
    [ -n "$agents" ] || { bare="${bare:+$bare }$sha"; continue; }
    for a in $agents; do add_writer "$a"; done
  done <<< "$out"
  # A commit with no trailer has no known writer; only the caller can name one.
  [ -z "$bare" ] || [ -n "$given" ] \
    || fail "commits with no \"Agent:\" trailer: $bare. Pass --wrote <agent> for whoever wrote them"
}

# Splits on the token instead of sed or ${//}: the principle may hold & / or \.
build_prompt() { # <template-name> <principle-file> <folder>
  local tpl_file="$here/$1" tpl principle
  readable "$tpl_file" "prompt template"
  tpl=$(cat "$tpl_file") || fail "cannot read $tpl_file"
  principle=$(cat "$2") || fail "cannot read $2"
  case $tpl in
    *"$PRINCIPLE_TOKEN"*) ;;
    *) fail "$tpl_file has no $PRINCIPLE_TOKEN line; refusing to send a prompt without the principle" ;;
  esac
  printf '%s%s%s\n' "${tpl%%"$PRINCIPLE_TOKEN"*}" "$principle" "${tpl#*"$PRINCIPLE_TOKEN"}" > "$3/prompt.md" \
    || fail "cannot write $3/prompt.md"
}

# Closes an answer with the weighing the chief engineer owes each objection. It
# goes here because this file is where a fix gets decided: the same rule, always in
# view in the role text, was skipped at exactly this moment.
add_reminder() { # <folder>
  local folder=$1 kind d n=0
  kind=$(basename "$folder"); kind=${kind%%-*}
  # A grilling's objections go to the user as questions, not to a fix, and a grilling
  # has no rounds of fixes to count.
  if [ "$kind" = grilling ]; then
    printf '\n---\n\nFrom the review script, not the reviewer. Weigh each objection before it reaches Victor: one that a fact settles gets one line naming the fact; the rest go to him as questions, in the reviewer'"'"'s own words.\n' \
      >> "$folder/answer.md" || fail "cannot write the reminder into $folder/answer.md"
    return
  fi
  # Reads of one change share an output folder and a principle; another change
  # reviewed into the same output folder has its own principle.
  for d in "$(dirname "$folder")/$kind"-*; do
    [ -s "$d/answer.md" ] && cmp -s "$d/principle.md" "$folder/principle.md" && n=$((n + 1))
  done
  {
    printf '\n---\n\nFrom the review script, not the reviewer. Before you fix anything above, write one line per blocker: was the failure ever seen or only constructed, where else does the same mechanism live, would the design built from scratch keep the fix. Then fix it, decline it in one line, or take it to Victor.\n'
    [ "$n" -lt 2 ] || printf '\nThis is read %s of this change. A blocker on a spot you already fixed is a stop: change the design or drop the fix.\n' "$n"
  } >> "$folder/answer.md" || fail "cannot write the reminder into $folder/answer.md"
}

# Each run_<family> runs one fresh read-only session in <folder>, with stdin closed.
# It returns 0 with an answer, 3 when refused for usage, 4 on any other failure.
run_codex() { # <folder> <answer-file> <log-file> <prompt>
  local folder=$1 answer=$2 log=$3 prompt=$4 rc sid model
  model=$(review_model)
  [ -n "$model" ] || fail "no Astra model in Codex's model list; run codex once, or set REVIEW_MODEL"
  codex exec -C "$folder" --skip-git-repo-check --sandbox read-only \
    -m "$model" -c model_reasoning_effort='"high"' --color never \
    -o "$answer" "$prompt" </dev/null >"$log" 2>&1
  rc=$?
  # Informational only: follow-ups start a fresh session (see cmd_follow_up).
  sid=$(sed -n 's/^session id: *//p' "$log" | head -n 1)
  [ -n "$sid" ] && [ ! -e "$folder/session-id" ] && printf '%s\n' "$sid" > "$folder/session-id"
  [ "$rc" -eq 0 ] && [ -s "$answer" ] && return 0
  # Judge only Codex's last error line, skipping lines the prompt itself holds: the
  # log also echoes the prompt and whatever the reviewer read, and either may quote
  # a usage message.
  if printf '%s\n' "$prompt" | grep -vxFf - "$log" | grep -E '^(\[[^]]*\] *)?ERROR:' | tail -n 1 \
    | grep -qiE "$USAGE_CODEX"; then
    return 3
  fi
  return 4
}

# Plan mode lets Claude read and never edit; no session is saved for a resume.
run_claude() { # <folder> <answer-file> <log-file> <prompt>
  (cd "$1" && claude -p --permission-mode plan --model opus --effort xhigh --no-session-persistence "$4") \
    </dev/null >"$2" 2>"$3"
  printed_verdict $? "$2" "$3" "$USAGE_CLAUDE"
}

# Plan mode alone is not enough headless: a terminal command needs a permission -p
# cannot ask for, and the run ends with no output. Denying every command and every
# file write, for this session only, leaves Antigravity its file-reading tools; its
# terminal sandbox would not do, since a sandboxed command may write the workspace.
# --mode comes before -p, which may take the prompt as its value.
AGY_READ_ONLY='{"permissions":{"deny":["command(*)","write_file(*)"]}}'
run_antigravity() { # <folder> <answer-file> <log-file> <prompt>
  (cd "$1" && agy --mode plan --settings "$AGY_READ_ONLY" -p "$4") </dev/null >"$2" 2>"$3"
  printed_verdict $? "$2" "$3" "$USAGE_ANTIGRAVITY"
}

# For a CLI that prints its answer on stdout: a refusal for usage is a failed run, or
# a run of two lines at most, whose last lines carry the family's usage words. A real
# review may quote those words; it is longer than that.
printed_verdict() { # <rc> <answer-file> <log-file> <usage-pattern>
  local rc=$1 lines
  lines=$(grep -c '[^[:space:]]' "$2")
  if [ "$rc" -ne 0 ] || [ "$lines" -le 2 ]; then
    cat "$2" "$3" | grep '[^[:space:]]' | tail -n 3 | grep -qiE "$4" && return 3
  fi
  [ "$rc" -eq 0 ] && [ "$lines" -gt 0 ] && return 0
  return 4
}

# Runs the first free family in <order> on <folder> and exits with the script's code.
# With a sixth argument, a good answer gets the reminder.
review() { # <folder> <answer-file> <log-base> <prompt> <order> [remind]
  local folder=$1 answer=$2 log fam rc skipped="" why=""
  for fam in $5; do
    if has_word "$fam" "$wrote"; then why="$why$fam wrote some of it. "; continue; fi
    if ! command -v "$(cli_of "$fam")" >/dev/null 2>&1; then why="$why$fam is not installed. "; continue; fi
    log="$3-$fam.log"
    rm -f "$answer"
    "run_$fam" "$folder" "$answer" "$log" "$4"; rc=$?
    case $rc in
      0)
        [ -e "$folder/reader" ] || printf '%s\n' "$fam" > "$folder/reader"
        [ -z "${6:-}" ] || add_reminder "$folder"
        { printf '\nRead by %s, a family that wrote none of it (written by %s).' "$fam" "$wrote"
          [ -z "$skipped" ] || printf ' %s was out of usage.' "$skipped"
          printf '\n'; } >> "$answer" || fail "cannot write into $answer"
        [ -z "$skipped" ] || echo "review.sh: $skipped was out of usage; $fam read it." >&2
        printf '%s\n' "$answer"
        exit 0 ;;
      3)
        echo "review.sh: $fam refused for usage. Log tail ($log):" >&2
        tail -n 3 "$log" >&2
        rm -f "$answer"
        skipped="${skipped:+$skipped and }$fam"; why="$why$fam is out of usage. " ;;
      *)
        echo "review.sh: $fam failed (exit $rc), with no answer. Log tail ($log):" >&2
        tail -n 30 "$log" >&2
        exit 4 ;;
    esac
  done
  echo "review.sh: no family is free to read this: ${why% }" >&2
  printf '%s\n' "$folder"
  exit 3
}

# A grilling's record and a plan are one file at two moments, read with different
# prompts under the name each prompt uses.
cmd_plan_file() { # <plan|grilling> <name-in-folder> <plan-file> [<out-dir>]
  local kind=$1 name=$2 principle folder
  shift 2
  { [ $# -ge 1 ] && [ $# -le 2 ]; } || usage
  readable "$1" "plan file"
  principle=$(principle_of "$kind" "$1") || exit 4
  holder_of "$1"
  folder=$(new_folder "${2:-$(dirname "$1")/reviews}" "$kind") || exit 4
  { printf '%s\n' "$principle" > "$folder/principle.md" && cp "$1" "$folder/$name" \
    && printf '%s\n' "$wrote" > "$folder/wrote"; } || fail "cannot copy into $folder"
  build_prompt "review-prompt-$kind.md" "$folder/principle.md" "$folder"
  review "$folder" "$folder/answer.md" "$folder/review" "$(cat "$folder/prompt.md")" "$FAMILIES" remind
}

cmd_diff() {
  { [ $# -ge 4 ] && [ $# -le 5 ]; } || usage
  local repo=$2 base=$3 head=$4 out=${5:-$(dirname "$1")/reviews} principle base_sha head_sha fork_sha upstream up_fork folder
  readable "$1" "plan or purpose file"
  principle=$(principle_of diff "$1") || exit 4
  base_sha=$(git -C "$repo" rev-parse --verify --quiet "$base^{commit}") || fail "not a commit in $repo: $base"
  head_sha=$(git -C "$repo" rev-parse --verify --quiet "$head^{commit}") || fail "not a commit in $repo: $head"
  # Diff from where the branch left <base>, not from <base> as it is now: work
  # that landed on <base> since would otherwise read as deleted by the change.
  fork_sha=$(git -C "$repo" merge-base "$base_sha" "$head_sha") || fail "no common ancestor of $base and $head in $repo"
  # A local <base> that is behind its upstream puts that fork too early for a branch
  # cut from the upstream: the diff would carry work that has already landed there.
  if upstream=$(git -C "$repo" rev-parse --abbrev-ref --verify --quiet "$base@{upstream}" 2>/dev/null) && [ -n "$upstream" ]; then
    up_fork=$(git -C "$repo" merge-base "$upstream" "$head_sha" 2>/dev/null) || up_fork=$fork_sha
    if [ "$up_fork" != "$fork_sha" ] && git -C "$repo" merge-base --is-ancestor "$fork_sha" "$up_fork"; then
      fail "$base is behind $upstream, and $head left $upstream later than it left $base: pass $upstream as the base"
    fi
  fi
  commit_writers "$repo" "$fork_sha" "$head_sha"
  folder=$(new_folder "$out" diff) || exit 4
  { printf '%s\n' "$principle" > "$folder/principle.md" && printf '%s\n' "$wrote" > "$folder/wrote"; } \
    || fail "cannot write into $folder"
  # Objects only, never the working tree: archive the commit, diff two commits, and
  # take .gitattributes from <head>, not from whatever the checkout holds.
  mkdir "$folder/tree" || fail "cannot create $folder/tree"
  git -C "$repo" archive --format=tar "$head_sha" | tar -x -C "$folder/tree" \
    || fail "cannot archive $head ($head_sha) from $repo"
  git -C "$repo" --attr-source="$head_sha" diff --no-ext-diff --no-textconv --no-color "$fork_sha" "$head_sha" > "$folder/diff.patch" \
    || fail "cannot diff $base...$head in $repo"
  printf 'base %s %s\nfork %s\nhead %s %s\n' "$base" "$base_sha" "$fork_sha" "$head" "$head_sha" > "$folder/revs.txt"
  build_prompt review-prompt-diff.md "$folder/principle.md" "$folder"
  review "$folder" "$folder/answer.md" "$folder/review" "$(cat "$folder/prompt.md")" "$FAMILIES" remind
}

# A resume cannot be shown to stay read-only (`codex exec resume` takes no --sandbox),
# so a follow-up is a fresh read-only session that reads the earlier turns as files.
cmd_follow_up() {
  [ $# -eq 2 ] || usage
  local folder question=$2 n=2 i earlier=answer.md prompt first order fam w
  folder=$(cd "$1" 2>/dev/null && pwd -P) || fail "no such folder: $1"
  { [ -f "$folder/prompt.md" ] && [ -s "$folder/answer.md" ]; } || fail "not a review folder with an answer: $folder"
  [ -s "$folder/wrote" ] || fail "$folder does not record who wrote what it reads"
  for w in $(cat "$folder/wrote"); do add_writer "$w"; done
  readable "$question" "question file"
  # The family that read it first answers again when it can.
  first=$(cat "$folder/reader" 2>/dev/null)
  order=$first
  for fam in $FAMILIES; do [ "$fam" = "$first" ] || order="$order $fam"; done
  # A failed follow-up leaves no answer, so asking again reuses its number.
  while [ -s "$folder/answer-$n.md" ]; do n=$((n + 1)); done
  cp "$question" "$folder/question-$n.md" || fail "cannot copy into $folder"
  for ((i = 2; i < n; i++)); do earlier="$earlier, question-$i.md, answer-$i.md"; done
  prompt="This is a follow-up to a review given in this folder. The original request is in prompt.md; the earlier turns, in order, are $earlier. Read them first, then answer the question below (also saved as question-$n.md). Stay a reviewer: read, do not change anything.

$(cat "$question")"
  review "$folder" "$folder/answer-$n.md" "$folder/review-$n" "$prompt" "$order"
}

# --wrote may come anywhere after the command; the rest keep their order.
given=""
cmd=${1:-}
[ $# -eq 0 ] || shift
args=()
while [ $# -gt 0 ]; do
  if [ "$1" = --wrote ]; then
    [ "$cmd" != follow-up ] || fail "follow-up takes no --wrote: the folder records who wrote what it reads"
    [ $# -ge 2 ] || fail "--wrote takes an agent: one of $FAMILIES"
    add_writer "$2"; given=1; shift 2
  else
    args+=("$1"); shift
  fi
done
set -- ${args[@]+"${args[@]}"}

case $cmd in
  plan) cmd_plan_file plan plan.md "$@" ;;
  grilling) cmd_plan_file grilling record.md "$@" ;;
  diff) cmd_diff "$@" ;;
  follow-up) cmd_follow_up "$@" ;;
  *) usage ;;
esac
