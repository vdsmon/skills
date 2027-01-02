#!/usr/bin/env bash
# Ask a fresh Orca worker from a model family that wrote none of what it reads
# for a review of a clean copy, without waiting for it.
#
#   review.sh plan [--wrote <family>]... <plan-file> [<out-dir>]
#   review.sh grilling [--wrote <family>]... <plan-file> [<out-dir>]
#   review.sh diff [--wrote <family>]... <plan-file|purpose-file> <repo> <base> <head> [<out-dir>]
#   review.sh <method|analysis> --wrote <family> [--exclude <family>] <comparison.md> <evidence-file> [<out-dir>]
#   review.sh premortem --wrote <family> [--exclude <family>] <framing-file> [<out-dir>]
#   review.sh collect <folder>
#
# ../SKILL.md says who may collect a review and how to name writers, readers, models and efforts.
#
# A read makes a fresh folder under <out-dir>, by default reviews/ beside its first file. Every command returns at
# once, with what it made as the last line:
#   0  the folder of a started review, or the saved answer from collect
#   3  no family is free: the prepared folder, with why on stderr
#   4  refused or failed, with the reason on stderr
#   5  collect only: still reading, or out of usage and the next family started
set -u
set -o pipefail

here=$(cd "$(dirname "$0")" && pwd)
skill=$(dirname "$here")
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

fail() { echo "review.sh: $*" >&2; exit 4; }

usage() {
  sed -n '5,10p' "$0" | sed 's/^#  *//' >&2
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
build_prompt() { # <prompt> <principle-file> <folder>
  local tpl_file="$skill/prompts/$1.md" tpl principle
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

# Sets read_count and previous from answered reads alone. A plan's change is its principle. A diff's is
# its commits: an earlier read is of the same change when it covered one of them, or, for the same purpose, the commit
# this one starts from, as in rounds that each read only the new commits. With another purpose, that is the change that
# landed before this one.
count_reads() { # <folder>
  local folder=$1 kind reads d i commits starts same
  read_count=0 previous=""
  kind=$(basename "$folder"); kind=${kind%%-*}
  reads=("$(dirname "$folder")/$kind"-*)
  commits=$(cat "$folder/commits" 2>/dev/null)
  starts=$(cat "$folder/start" 2>/dev/null)
  # Newest first, so a chain of rounds is followed back to its first.
  for ((i = ${#reads[@]} - 1; i >= 0; i--)); do
    d=${reads[i]}
    [ -s "$d/answer.md" ] || continue
    same=$(cmp -s "$d/principle.md" "$folder/principle.md" && echo yes)
    if [ "$kind" = diff ]; then
      grep -qxF "$commits" "$d/commits" 2>/dev/null ||
        { [ "$same" ] && grep -qxF "$starts" "$d/commits" 2>/dev/null; } || continue
      commits="$commits"$'\n'$(cat "$d/commits")
      starts="$starts"$'\n'$(cat "$d/start")
    else
      [ "$same" ] || continue
    fi
    [ -n "$previous" ] || previous=$d
    read_count=$((read_count + 1))
  done
}

diff_patch() { # <repo> <from> <head>
  git -C "$1" --attr-source="$3" diff --no-ext-diff --no-textconv --no-color "$2" "$3"
}

fixes_patch() { # <previous> <folder> [<repo> <fork> <head>]
  if [ "$#" = 2 ]; then
    diff -u "$1/plan.md" "$2/plan.md" || [ "$?" = 1 ]
    return
  fi
  local old_head
  old_head=$(awk '/^head / {print $NF}' "$1/revs.txt")
  # A merge or rebase can bring in upstream work absent from the previous snapshot.
  git -C "$3" merge-base --is-ancestor "$4" "$old_head" || return 1
  diff_patch "$3" "$old_head" "$5"
}

prepare_read() { # <kind> <folder> [<repo> <fork> <head>]
  local template=$1 folder=$2
  shift 2
  count_reads "$folder"
  [ "$read_count" -lt 3 ] || fail "Three reads answered. Check the last fixes yourself and land with declines recorded, or cut or redesign the part that still fails."
  if [ -n "$previous" ]; then
    template=fixes
    cp "$previous/answer.md" "$folder/previous.md" || fail "cannot copy the last answer"
    fixes_patch "$previous" "$folder" "$@" > "$folder/fixes.patch" 2>/dev/null || rm -f "$folder/fixes.patch"
  fi
  build_prompt "$template" "$folder/principle.md" "$folder"
  cat "$skill/prompts/blockers.md" >> "$folder/prompt.md" || fail "cannot append the review criteria"
}

# The owner decides on fixes here, often without reopening the build guide.
add_reminder() { # <folder>
  local folder=$1 kind
  kind=$(basename "$folder"); kind=${kind%%-*}
  if [ "$kind" = grilling ]; then
    printf '\n---\n\nFrom the review script, not the reviewer. Weigh each objection before it reaches Victor: one that a fact settles gets one line naming the fact; the rest go to him as questions, in the reviewer'"'"'s own words.\n' \
      >> "$folder/answer.md" || fail "cannot write the reminder into $folder/answer.md"
    return
  fi
  case $kind in plan | diff) ;; *) return ;; esac
  count_reads "$folder"
  printf '\n---\n\nFrom the review script. Read %s. Before you fix anything, [weigh the findings and apply the stop rule](%s/SKILL.md#weigh-the-findings).\n' \
    "$read_count" "$skill" >> "$folder/answer.md" || fail "cannot write the reminder into $folder/answer.md"
}

# Starts the first free family in <order> on <folder>, records it in <folder>/pending, and
# exits <started> (0 from a start, 5 from collect) with the folder; with none free, exits 3.
start_review() { # <folder> <order> <started> [<skipped> [<why>]]
  local folder=$1 order=$2 started=$3 skipped=${4:-} why=${5:-}
  local installed fam rest log choice model maker effort ids collect
  if [ -n "$excluded" ]; then
    printf '%s\n' "$excluded" > "$folder/excluded" || fail "cannot save excluded families"
  elif [ -f "$folder/excluded" ]; then
    excluded=$(cat "$folder/excluded") || fail "cannot read excluded families"
  fi
  # The shell runs it as printed, here and in the subject that Orca wakes the caller with.
  collect=$(printf '%q collect %q' "$here/review.sh" "$folder")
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
    log="$folder/review-$fam.log"
    if ! ids=$(python3 -B "$here/review-worker.py" start "$fam" "$folder" "$log" "$model" "$effort" "$collect" < "$folder/prompt.md" 2> "$log"); then
      echo "review.sh: $fam could not start. Log tail ($log):" >&2
      tail -n 30 "$log" >&2
      exit 4
    fi
    # Only now, so a refused or failed command never moves the review to another session.
    printf '%s\n' "${caller%%$'\n'*}" > "$folder/caller" || fail "cannot write $folder/caller"
    set -- $ids
    printf 'fam=%s\ndispatch=%s\ntask=%s\nrun=%s\norder=%s\nskipped=%s\nwhy=%s\n' \
      "$fam" "$1" "$2" "$3" "$(echo $rest)" "$skipped" "$why" > "$folder/pending" \
      || fail "cannot write $folder/pending"
    [ -z "$skipped" ] || echo "review.sh: $skipped was out of usage; $fam is reading it now." >&2
    echo "review.sh: $fam is reading it (dispatch $1). End your turn: Orca wakes you when it reports. Then run: $collect" >&2
    printf '%s\n' "$folder"
    exit "$started"
  done
  rm -f "$folder/pending"
  echo "review.sh: no family is free to read this: ${why% }" >&2
  printf '%s\n' "$folder"
  exit 3
}

# Saves the reviewer's report once Orca has woken the caller, or starts the next family
# when the reviewer ran out of usage. One look; nothing here waits.
cmd_collect() {
  [ $# -eq 1 ] || usage
  local k v fam dispatch task run order skipped why rc log w answer="$folder/answer.md"
  [ -s "$folder/pending" ] || fail "no review is under way in $folder"
  while IFS='=' read -r k v; do
    case $k in
      fam) fam=$v ;; dispatch) dispatch=$v ;; task) task=$v ;; run) run=$v ;;
      order) order=$v ;; skipped) skipped=$v ;; why) why=$v ;;
    esac
  done < "$folder/pending"
  [ -s "$folder/wrote" ] || fail "$folder does not record the writers"
  for w in $(cat "$folder/wrote"); do add_writer "$w"; done
  log="$folder/review-$fam.log"
  python3 -B "$here/review-worker.py" collect "$fam" "$answer" "$dispatch" "$task" "$run" 2>> "$log"; rc=$?
  case $rc in
    0)
      add_reminder "$folder"
      { printf '\nRead by %s, a family that wrote none of it (written by %s).' "$fam" "$wrote"
        [ -z "$skipped" ] || printf ' %s was out of usage.' "$skipped"
        printf '\n'; } >> "$answer" || fail "cannot write into $answer"
      rm -f "$folder/pending"
      # Only a reader needs the copy. revs.txt names the commit it came from.
      rm -rf "$folder/tree"
      printf '%s\n' "$answer"
      exit 0 ;;
    5)
      echo "review.sh: $fam is still reading (dispatch $dispatch). End your turn: Orca wakes you when it reports." >&2
      printf '%s\n' "$folder"
      exit 5 ;;
    3)
      echo "review.sh: $fam refused for usage. Log tail ($log):" >&2
      tail -n 3 "$log" >&2
      start_review "$folder" "$order" 5 "${skipped:+$skipped and }$fam" "$why$fam is out of usage. " ;;
    *)
      # The report may still be in Orca when reading it failed, so the review stays open.
      echo "review.sh: $fam failed (exit $rc), with no answer. Log tail ($log):" >&2
      tail -n 30 "$log" >&2
      echo "review.sh: collect again once it can be read, or remove $folder/pending to give this review up." >&2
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
  if [ "$kind" = plan ]; then
    prepare_read plan "$folder"
  else
    build_prompt grilling "$folder/principle.md" "$folder"
  fi
  start_review "$folder" "$FAMILIES" 0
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
    cp "$skill/prompts/$cmd.md" "$folder/prompt.md" &&
    printf '%s\n' "$wrote" > "$folder/wrote"; } || fail "cannot copy into $folder"
  start_review "$folder" "$FAMILIES" 0
}

cmd_premortem() {
  { [ $# -ge 1 ] && [ $# -le 2 ]; } || usage
  [ -n "$wrote" ] || fail "name who framed it with --wrote <family>"
  readable "$1" "framing"
  [ -s "$1" ] || fail "the framing is empty: $1"
  local folder
  folder=$(new_folder "${2:-$(dirname "$1")/reviews}" premortem) || exit 4
  { cp "$1" "$folder/framing.md" && cp "$skill/prompts/premortem.md" "$folder/prompt.md" &&
    printf '%s\n' "$wrote" > "$folder/wrote"; } || fail "cannot copy into $folder"
  start_review "$folder" "$PREMORTEM_FAMILIES" 0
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
  { commit_marks "$repo" "$fork_sha..$head_sha" > "$folder/commits" && commit_marks "$repo" -1 "$fork_sha" > "$folder/start"; } \
    || fail "cannot read the commits $fork_sha..$head_sha in $repo"
  prepare_read diff "$folder" "$repo" "$fork_sha" "$head_sha"
  # Objects only, never the working tree: archive the commit, diff two commits, and
  # take .gitattributes from <head>, not from whatever the checkout holds.
  mkdir "$folder/tree" || fail "cannot create $folder/tree"
  git -C "$repo" archive --format=tar "$head_sha" | tar -x -C "$folder/tree" \
    || fail "cannot archive $head ($head_sha) from $repo"
  diff_patch "$repo" "$fork_sha" "$head_sha" > "$folder/diff.patch" \
    || fail "cannot diff $base...$head in $repo"
  printf 'base %s %s\nfork %s\nhead %s %s\n' "$base" "$base_sha" "$fork_sha" "$head" "$head_sha" > "$folder/revs.txt"
  start_review "$folder" "$FAMILIES" 0
}

# --wrote, --exclude and --from may come anywhere after the command; the rest keep their order.
given=""
asked_as=""
cmd=${1:-}
[ $# -eq 0 ] || shift
args=()
while [ $# -gt 0 ]; do
  if [ "$1" = --exclude ]; then
    [ "$cmd" != collect ] || fail "collect uses the recorded exclusions"
    [ $# -ge 2 ] || fail "--exclude takes a model family: $FAMILY_NAMES"
    agent=$(agent_of "$2") || exit 4
    excluded="${excluded:+$excluded }$agent"; shift 2
  elif [ "$1" = --wrote ]; then
    [ "$cmd" != collect ] || fail "collect takes no --wrote: the folder records who wrote what it reads"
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
  collect)
    [ $# -ge 1 ] || usage
    folder=$(cd "$1" 2>/dev/null && pwd -P) || fail "no such folder: $1" ;;
  plan | grilling | diff | method | analysis | premortem) folder="" ;;
  *) usage ;;
esac
# Settled before the command touches anything, so another session cannot stop a reviewer.
caller=$(python3 -B "$here/review-worker.py" caller "$asked_as" "$folder") || exit 4
export REVIEW_ADDRESS=${caller##*$'\n'}

case $cmd in
  plan) cmd_plan_file plan plan.md "$@" ;;
  grilling) cmd_plan_file grilling record.md "$@" ;;
  diff) cmd_diff "$@" ;;
  method | analysis) cmd_lab "$@" ;;
  premortem) cmd_premortem "$@" ;;
  collect) cmd_collect "$@" ;;
esac
