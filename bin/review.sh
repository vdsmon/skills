#!/usr/bin/env bash
# Ask a fresh Orca worker from a model family that wrote none of what it reads
# for a review of a clean copy, without waiting for it.
#
#   crew review plan [--wrote <family>]... <plan-file> [<out-dir>]
#   crew review grilling [--wrote <family>]... <plan-file> [<out-dir>]
#   crew review diff [--wrote <family>]... <plan-file|purpose-file> <repo> <base> <head> [<out-dir>]
#   crew review <method|analysis> --wrote <family> [--exclude <family>] <comparison.md> <evidence-file> [<out-dir>]
#   crew review premortem --wrote <family> [--exclude <family>] <framing-file> [<out-dir>]
#   crew review follow-up <folder> <question-file>
#   crew review collect <folder>
#
# A review belongs to the harness session that started it. The folder's caller file records that session
# and the Orca address its wakes go to, so the same session needs no flag again: its wakes go to the shell's
# own address, or to the recorded one where the shell cannot tell. Any other session is refused until it takes
# the review over with an address: --from self, or --from <handle> where the shell cannot tell its own. A shell
# that names no session passes one every time, also to start. The record moves only when a command saves an answer or starts a reader for
# the new holder.
#
# A read is judged against the plan file's "## Principle" section. A grilling whose
# principle is not proposed yet is read against "## What this is for", and a diff
# with no plan takes a file that holds one sentence on what the change is for. A diff
# also carries that file's "## Accepted trade-offs" section, so settled calls stay settled.
#
# A family is claude, gpt or gemini; the agents' own names, codex and antigravity, work too.
#
# Who wrote what it reads: for a plan or a grilling, the family in the plan file's
# "Held by" line ("<family>" or "<agent> <id>"); for a diff, the "Agent:" trailer
# of every commit in it, merges aside. --wrote adds a writer the file or the commits
# do not show, and lets a diff hold commits with no trailer. The reviewer is the first
# of codex, claude and antigravity that wrote none of it, is installed and is not out
# of usage. Each reads as the newest Astra, Opus or Neon that crew model resolves, or as
# $REVIEW_CODEX_MODEL (also $REVIEW_MODEL), $REVIEW_CLAUDE_MODEL or $REVIEW_ANTIGRAVITY_MODEL.
# With neither it is passed over, and so is one whose model a writer's or excluded family made.
# Claude reads at xhigh and the others at high, or at the closest effort the model lists;
# $REVIEW_<AGENT>_EFFORT overrides that.
#
# Lab reads copy only a neutral comparison and one raw evidence file. A premortem copies
# only the framing, and its reader, Claude first, opens the primary artifacts it points to.
# Declare every writer of these with --wrote. --exclude also skips a family (e.g. the
# first blind reader).
# All initial reads make a fresh folder under <out-dir>, by default reviews/
# beside their first file; follow-up asks again in one, the family that read it first
# if it can. They start the reviewer and return at once, as Orca's orchestration guide
# says: exit 0 with the folder as the last line. End your turn; Orca wakes you when the
# reviewer reports. Then collect saves its report: exit 0 with the answer file as the
# last line; the answer ends with a line naming the family that read it and any that
# was out of usage. Exit 5: not yet, because the reviewer is still reading or ran out of
# usage and the next family started; end your turn again. Exit 3: no family is free,
# with why on stderr and the prepared folder as the last line. Exit 4: any other
# failure, with the log tail on stderr. A plan, diff or grilling answer carries the
# crew's reminder, which is not the reviewer's.
set -u
set -o pipefail

here=$(cd "$(dirname "$0")" && pwd)
. "$here/orca-identity.sh"
# The order a reviewer is picked in.
FAMILIES="codex claude antigravity"
PREMORTEM_FAMILIES="claude codex antigravity"
FAMILY_NAMES="claude, gpt (codex) or gemini (antigravity)"
# The line in a prompt template that the principle replaces.
PRINCIPLE_TOKEN='{{PRINCIPLE}}'
# What record.py writes under "## Principle" until the grilling proposes one.
NO_PRINCIPLE='Not proposed yet.'
wrote=""
excluded=""

fail() { echo "crew review: $*" >&2; exit 4; }

usage() {
  sed -n '5,11p' "$0" | sed 's/^#  *//' >&2
  exit 4
}

has_word() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }

# Prints the Orca agent of a family, under either of its names.
agent_of() { # <family>
  case $1 in
    claude) echo claude ;;
    gpt | codex) echo codex ;;
    gemini | antigravity) echo antigravity ;;
    *) fail "'$1' is not a model family: $FAMILY_NAMES" ;;
  esac
}

add_writer() { # <family>
  local agent
  agent=$(agent_of "$1") || exit 4
  has_word "$agent" "$wrote" || wrote="${wrote:+$wrote }$agent"
}

# Called only once a command has gone through, so a refused or failed one never moves the review.
record_caller() { printf '%s\n' "$caller" > "$1/caller" || fail "cannot write $1/caller"; } # <folder>

readable() { [ -f "$1" ] && [ -r "$1" ] || fail "cannot read $2: $1"; }

new_folder() { # <out-dir> <kind>
  mkdir -p "$1" || fail "cannot create $1"
  local d stamp
  # Down to the microsecond, because count_reads orders the folders by name. Not every date prints fractions.
  stamp=$(python3 -c 'import datetime; print(f"{datetime.datetime.now():%Y%m%d-%H%M%S.%f}")') || fail "cannot read the time"
  d=$(mktemp -d "$1/$2-$stamp.XXXXXX") || fail "cannot create a folder under $1"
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

# Prints a file without its "## Accepted trade-offs" section.
without_tradeoffs() { # <file>
  awk '
    /^[[:space:]]*(```|~~~)/ { fenced = !fenced }
    !fenced && /^## / { skip = ($0 ~ /^## Accepted trade-offs[[:space:]]*$/) }
    !skip
  ' "$1"
}

# Prints what a read is judged against: the principle of a plan file, or, for a
# diff with no plan, the whole of a file that has no "## Principle" heading, less the
# trade-offs, which are no part of it and grow between two reads of one change.
principle_of() { # <plan|grilling|diff> <file>
  local kind=$1 file=$2 text
  if ! grep -q '^## Principle[[:space:]]*$' "$file"; then
    [ "$kind" = diff ] || fail "$file has no \"## Principle\" section"
    without_tradeoffs "$file" || fail "cannot read $file"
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
  local v first
  v=$(awk '/^## /{ exit } /^Held by:/{ sub(/^Held by:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print; exit }' "$1")
  if [ -z "$v" ]; then
    [ -n "$wrote" ] || fail "$1 names no holder, so who wrote it is unknown: pass --wrote <family>"
    return
  fi
  first=${v%% *}
  case $first in
    claude | gpt | codex | gemini | antigravity) add_writer "$first" ;;
    *) fail "$1 has \"Held by: $v\", not \"<family>\" or \"<agent> <id>\": pass --wrote <family>" ;;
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
    || fail "commits with no \"Agent:\" trailer: $bare. Pass --wrote <family> for whoever wrote them"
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

# Prints one line for each commit of a change that survives a rebase and an amend: when it was first written, and by
# whom. A merged branch counts as its merge alone, so the reads of its own commits stay its own.
commit_marks() { # <repo> <git log arguments...>
  git -C "$1" log --first-parent --format='%at %ae' "${@:2}"
}

# Counts the answered reads of the change in <folder>, this one included. A plan's change is its principle. A diff's is
# its commits: an earlier read is of the same change when it covered one of them, or the commit this one starts from,
# as in rounds that each read only the new commits.
count_reads() { # <folder>
  local folder=$1 kind reads d i n=0 marks
  kind=$(basename "$folder"); kind=${kind%%-*}
  reads=("$(dirname "$folder")/$kind"-*)
  marks=$(cat "$folder/commits" "$folder/start" 2>/dev/null)
  # Newest first, so a chain of rounds is followed back to its first.
  for ((i = ${#reads[@]} - 1; i >= 0; i--)); do
    d=${reads[i]}
    [ -s "$d/answer.md" ] || continue
    if [ "$kind" = diff ]; then
      grep -qxF "$marks" "$d/commits" 2>/dev/null || continue
      marks="$marks"$'\n'$(cat "$d/commits" "$d/start")
    else
      cmp -s "$d/principle.md" "$folder/principle.md" || continue
    fi
    n=$((n + 1))
  done
  echo "$n"
}

# Closes an answer with the weighing the architect owes each objection. It
# goes here because this file is where a fix gets decided: the same rule, always in
# view in the role text, was skipped at exactly this moment.
add_reminder() { # <folder>
  local folder=$1 kind n
  kind=$(basename "$folder"); kind=${kind%%-*}
  # A grilling's objections go to the user as questions, not to a fix, and a grilling
  # has no rounds of fixes to count.
  if [ "$kind" = grilling ]; then
    printf '\n---\n\nFrom the review script, not the reviewer. Weigh each objection before it reaches Victor: one that a fact settles gets one line naming the fact; the rest go to him as questions, in the reviewer'"'"'s own words.\n' \
      >> "$folder/answer.md" || fail "cannot write the reminder into $folder/answer.md"
    return
  fi
  n=$(count_reads "$folder")
  {
    printf '\n---\n\nFrom the review script, not the reviewer. Before you fix anything above, write one line per blocker: was the failure ever seen or only constructed, where else does the same mechanism live, would the design built from scratch keep the fix. Then fix it, decline it in one line, or take it to Victor.\n'
    [ "$n" -lt 2 ] || printf '\nThis is read %s of this change. A blocker on a spot you already fixed is a stop: change the design or drop the fix.\n' "$n"
  } >> "$folder/answer.md" || fail "cannot write the reminder into $folder/answer.md"
}

# Starts the first free family in <order> on <folder>, records it in <folder>/pending, and
# exits <started> (0 from a start, 5 from collect) with the folder; with none free, exits 3.
# A sixth argument of 1 gives a good answer the reminder.
start_review() { # <folder> <answer-file> <log-base> <prompt-file> <order> <remind> <started> [<skipped> [<why>]]
  local folder=$1 answer=$2 logbase=$3 prompt=$4 order=$5 remind=$6 started=$7 skipped=${8:-} why=${9:-}
  local installed fam rest log choice model maker effort ids
  if [ -n "$excluded" ]; then
    printf '%s\n' "$excluded" > "$folder/excluded" || fail "cannot save excluded families"
  elif [ -f "$folder/excluded" ]; then
    excluded=$(cat "$folder/excluded") || fail "cannot read excluded families"
  fi
  installed=$(python3 -B "$here/review-worker.py" installed) || exit 4
  rest=" $order "
  for fam in $order; do
    rest=${rest#*" $fam "}; rest=" $rest"
    if has_word "$fam" "$excluded"; then why="$why$fam excluded. "; continue; fi
    if has_word "$fam" "$wrote"; then why="$why$fam wrote some of it. "; continue; fi
    if ! grep -qxF "$fam" <<< "$installed"; then why="$why$fam is not installed. "; continue; fi
    choice=$(python3 -B "$here/review-worker.py" reader "$fam") || exit 4
    { read -r model; read -r maker; read -r effort; } <<< "$choice"
    if [ -z "$model" ]; then
      case $fam in
        codex) why="$why$fam has no listed Astra or REVIEW_MODEL. " ;;
        claude) why="$why$fam has no listed Opus or REVIEW_CLAUDE_MODEL. " ;;
        antigravity) why="$why$fam has no listed Neon or REVIEW_ANTIGRAVITY_MODEL. " ;;
      esac
      continue
    fi
    # Each reviewer family runs only its own models, so reader identity and exclusions stay exact.
    if [ -n "$maker" ] && [ "$maker" != "$fam" ]; then
      why="$why$fam model $model belongs to family $maker. "; continue
    fi
    log="$logbase-$fam.log"
    rm -f "$answer"
    if ! ids=$(python3 -B "$here/review-worker.py" start "$fam" "$folder" "$log" "$model" "$effort" < "$prompt" 2> "$log"); then
      echo "crew review: $fam could not start. Log tail ($log):" >&2
      tail -n 30 "$log" >&2
      exit 4
    fi
    record_caller "$folder"
    set -- $ids
    printf 'fam=%s\ndispatch=%s\ntask=%s\nrun=%s\nanswer=%s\nlogbase=%s\nprompt=%s\nremind=%s\norder=%s\nskipped=%s\nwhy=%s\n' \
      "$fam" "$1" "$2" "$3" "$answer" "$logbase" "$prompt" "$remind" "$(echo $rest)" "$skipped" "$why" > "$folder/pending" \
      || fail "cannot write $folder/pending"
    [ -z "$skipped" ] || echo "crew review: $skipped was out of usage; $fam is reading it now." >&2
    echo "crew review: $fam is reading it (dispatch $1). End your turn: Orca wakes you when it reports. Then run: crew review collect $folder" >&2
    printf '%s\n' "$folder"
    exit "$started"
  done
  rm -f "$folder/pending"
  echo "crew review: no family is free to read this: ${why% }" >&2
  printf '%s\n' "$folder"
  exit 3
}

# Saves the reviewer's report once Orca has woken the caller, or starts the next family
# when the reviewer ran out of usage. One look; nothing here waits.
cmd_collect() {
  [ $# -eq 1 ] || usage
  local k v fam dispatch task run answer logbase prompt remind order skipped why rc log w
  [ -s "$folder/pending" ] || fail "no review is under way in $folder"
  while IFS='=' read -r k v; do
    case $k in
      fam) fam=$v ;; dispatch) dispatch=$v ;; task) task=$v ;; run) run=$v ;; answer) answer=$v ;;
      logbase) logbase=$v ;; prompt) prompt=$v ;; remind) remind=$v ;; order) order=$v ;;
      skipped) skipped=$v ;; why) why=$v ;;
    esac
  done < "$folder/pending"
  [ -s "$folder/wrote" ] || fail "$folder does not record the writers"
  for w in $(cat "$folder/wrote"); do add_writer "$w"; done
  log="$logbase-$fam.log"
  python3 -B "$here/review-worker.py" collect "$fam" "$answer" "$dispatch" "$task" "$run" 2>> "$log"; rc=$?
  case $rc in
    0)
      [ -e "$folder/reader" ] || printf '%s\n' "$fam" > "$folder/reader"
      [ "$remind" != 1 ] || add_reminder "$folder"
      { printf '\nRead by %s, a family that wrote none of it (written by %s).' "$fam" "$wrote"
        [ -z "$skipped" ] || printf ' %s was out of usage.' "$skipped"
        printf '\n'; } >> "$answer" || fail "cannot write into $answer"
      record_caller "$folder"
      rm -f "$folder/pending"
      printf '%s\n' "$answer"
      exit 0 ;;
    5)
      echo "crew review: $fam is still reading (dispatch $dispatch). End your turn: Orca wakes you when it reports." >&2
      printf '%s\n' "$folder"
      exit 5 ;;
    3)
      echo "crew review: $fam refused for usage. Log tail ($log):" >&2
      tail -n 3 "$log" >&2
      rm -f "$answer"
      start_review "$folder" "$answer" "$logbase" "$prompt" "$order" "$remind" 5 \
        "${skipped:+$skipped and }$fam" "$why$fam is out of usage. " ;;
    *)
      # The report may still be in Orca when reading it failed, so the review stays open.
      echo "crew review: $fam failed (exit $rc), with no answer. Log tail ($log):" >&2
      tail -n 30 "$log" >&2
      echo "crew review: collect again once it can be read, or remove $folder/pending to give this review up." >&2
      exit 4 ;;
  esac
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
  start_review "$folder" "$folder/answer.md" "$folder/review" "$folder/prompt.md" "$FAMILIES" 1 0
}

cmd_lab() {
  { [ $# -ge 2 ] && [ $# -le 3 ]; } || usage
  [ -n "$wrote" ] || fail "name every writer with --wrote <family>"
  readable "$1" "comparison"
  readable "$2" "raw evidence"
  [ -s "$1" ] && [ -s "$2" ] || fail "provide the comparison and raw evidence"
  local folder
  folder=$(new_folder "${3:-$(dirname "$1")/reviews}" "$cmd") || exit 4
  { cp "$1" "$folder/comparison.md" && cp "$2" "$folder/evidence" &&
    cp "$here/review-prompt-$cmd.md" "$folder/prompt.md" &&
    printf '%s\n' "$wrote" > "$folder/wrote"; } || fail "cannot copy into $folder"
  start_review "$folder" "$folder/answer.md" "$folder/review" "$folder/prompt.md" "$FAMILIES" 0 0
}

cmd_premortem() {
  { [ $# -ge 1 ] && [ $# -le 2 ]; } || usage
  [ -n "$wrote" ] || fail "name who framed it with --wrote <family>"
  readable "$1" "framing"
  [ -s "$1" ] || fail "the framing is empty: $1"
  local folder
  folder=$(new_folder "${2:-$(dirname "$1")/reviews}" premortem) || exit 4
  { cp "$1" "$folder/framing.md" && cp "$here/review-prompt-premortem.md" "$folder/prompt.md" &&
    printf '%s\n' "$wrote" > "$folder/wrote"; } || fail "cannot copy into $folder"
  start_review "$folder" "$folder/answer.md" "$folder/review" "$folder/prompt.md" "$PREMORTEM_FAMILIES" 0 0
}

cmd_diff() {
  { [ $# -ge 4 ] && [ $# -le 5 ]; } || usage
  local repo=$2 base=$3 head=$4 out=${5:-$(dirname "$1")/reviews} principle tradeoffs base_sha head_sha fork_sha upstream up_fork folder
  readable "$1" "plan or purpose file"
  principle=$(principle_of diff "$1") || exit 4
  tradeoffs=$(section "$1" 'Accepted trade-offs') || fail "cannot read $1"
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
  [ -n "$wrote" ] || fail "no diff writer found: check the revision range or pass --wrote <family>"
  folder=$(new_folder "$out" diff) || exit 4
  { printf '%s\n' "$principle" > "$folder/principle.md" && printf '%s\n' "$wrote" > "$folder/wrote"; } \
    || fail "cannot write into $folder"
  [ -z "$tradeoffs" ] || printf '%s\n' "$tradeoffs" > "$folder/accepted-trade-offs.md" \
    || fail "cannot write into $folder"
  # Objects only, never the working tree: archive the commit, diff two commits, and
  # take .gitattributes from <head>, not from whatever the checkout holds.
  mkdir "$folder/tree" || fail "cannot create $folder/tree"
  git -C "$repo" archive --format=tar "$head_sha" | tar -x -C "$folder/tree" \
    || fail "cannot archive $head ($head_sha) from $repo"
  git -C "$repo" --attr-source="$head_sha" diff --no-ext-diff --no-textconv --no-color "$fork_sha" "$head_sha" > "$folder/diff.patch" \
    || fail "cannot diff $base...$head in $repo"
  printf 'base %s %s\nfork %s\nhead %s %s\n' "$base" "$base_sha" "$fork_sha" "$head" "$head_sha" > "$folder/revs.txt"
  { commit_marks "$repo" "$fork_sha..$head_sha" > "$folder/commits" && commit_marks "$repo" -1 "$fork_sha" > "$folder/start"; } \
    || fail "cannot read the commits $fork_sha..$head_sha in $repo"
  build_prompt review-prompt-diff.md "$folder/principle.md" "$folder"
  start_review "$folder" "$folder/answer.md" "$folder/review" "$folder/prompt.md" "$FAMILIES" 1 0
}

# Follow-ups receive the recorded exchange in a fresh Orca worker.
cmd_follow_up() {
  [ $# -eq 2 ] || usage
  local question=$2 n=2 i earlier=answer.md prompt first order fam w
  { [ -f "$folder/prompt.md" ] && [ -s "$folder/answer.md" ]; } || fail "not a review folder with an answer: $folder"
  [ ! -s "$folder/pending" ] || fail "a review is still under way in $folder: collect it first"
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
  { printf 'This is a follow-up to a review given in this folder. The original request is in prompt.md; the earlier turns, in order, are %s. Read them first, then answer the question below (also saved as question-%s.md). Stay a reviewer: read, do not change anything.\n\n' "$earlier" "$n"
    cat "$question"; } > "$folder/prompt-$n.md" || fail "cannot write $folder/prompt-$n.md"
  start_review "$folder" "$folder/answer-$n.md" "$folder/review-$n" "$folder/prompt-$n.md" "$order" 0 0
}

# --wrote, --exclude and --from may come anywhere after the command; the rest keep their order.
given=""
asked_as=""
cmd=${1:-}
[ $# -eq 0 ] || shift
args=()
while [ $# -gt 0 ]; do
  if [ "$1" = --exclude ]; then
    case $cmd in follow-up | collect) fail "$cmd uses the recorded exclusions" ;; esac
    [ $# -ge 2 ] || fail "--exclude takes a model family: $FAMILY_NAMES"
    agent=$(agent_of "$2") || exit 4
    excluded="${excluded:+$excluded }$agent"; shift 2
  elif [ "$1" = --wrote ]; then
    case $cmd in follow-up | collect) fail "$cmd takes no --wrote: the folder records who wrote what it reads" ;; esac
    [ $# -ge 2 ] || fail "--wrote takes a model family: $FAMILY_NAMES"
    add_writer "$2"; given=1; shift 2
  elif [ "$1" = --from ]; then
    { [ $# -ge 2 ] && [ -n "$2" ]; } || fail "--from takes self or your Orca terminal handle"
    asked_as=$2; shift 2
  else
    args+=("$1"); shift
  fi
done
set -- ${args[@]+"${args[@]}"}

case $cmd in
  follow-up | collect)
    [ $# -ge 1 ] || usage
    folder=$(cd "$1" 2>/dev/null && pwd -P) || fail "no such folder: $1" ;;
  plan | grilling | diff | method | analysis | premortem) folder="" ;;
  *) usage ;;
esac
# Settled before the command touches anything, so another session cannot stop a reviewer.
caller=$(python3 -B "$here/review-worker.py" caller "$asked_as" "$folder") || exit 4
export CREW_REVIEW_ADDRESS=${caller##*$'\n'}

case $cmd in
  plan) cmd_plan_file plan plan.md "$@" ;;
  grilling) cmd_plan_file grilling record.md "$@" ;;
  diff) cmd_diff "$@" ;;
  method | analysis) cmd_lab "$@" ;;
  premortem) cmd_premortem "$@" ;;
  follow-up) cmd_follow_up "$@" ;;
  collect) cmd_collect "$@" ;;
esac
