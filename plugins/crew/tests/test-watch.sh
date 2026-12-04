#!/usr/bin/env bash
# Offline checks for scripts/watch.py against a fake Orca and a fake gh.
set -u
here=$(cd "$(dirname "$0")" && pwd)
watch="$here/../scripts/watch.py"
fails=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/watch-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
export CREW_HOME="$tmp/crew" FAKE="$tmp/fake" ORCA_CLI_COMMAND="$tmp/bin/orca" PATH="$tmp/bin:$PATH"
unset ORCA_TERMINAL_HANDLE ORCA_STRUCTURED_SESSION ORCA_AGENT_SESSION_ID
mkdir -p "$tmp/bin" "$FAKE"

# The fake Orca logs each call, keeps each mail's subject and body, and answers from files in $FAKE.
cat >"$tmp/bin/orca" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE/calls"
case "$1 $2" in
  "orchestration send")
    [ -e "$FAKE/send-fails" ] && exit 1
    while [ $# -gt 0 ]; do
      case "$1" in --to) printf '%s\n' "$2" >>"$FAKE/to" ;; --type) printf '%s\n' "$2" >>"$FAKE/type" ;;
        --subject) printf '%s\n' "$2" >>"$FAKE/subjects" ;; --body-file) cat "$2" >>"$FAKE/bodies" ;; esac
      shift
    done
    echo '{"ok":true,"result":{"messageId":"msg_1"}}' ;;
  "terminal create") echo '{"ok":true,"result":{"terminal":{"handle":"term_watch"}}}' ;;
  "terminal close") echo '{"ok":true,"result":{}}' ;;
  "orchestration worker-show") cat "$FAKE/show.json" ;;
  "orchestration worker-read") cat "$FAKE/read.json" ;;
  "orchestration run-current") [ -e "$FAKE/run.json" ] && cat "$FAKE/run.json" || exit 1 ;;
  *) exit 1 ;;
esac
SH
cat >"$tmp/bin/gh" <<'SH'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") cat "$FAKE/pr.json" ;;
  "pr checks") cat "$FAKE/checks.json" ;;
esac
SH
chmod +x "$tmp/bin/orca" "$tmp/bin/gh"

reset() { rm -rf "$FAKE" "$CREW_HOME"; mkdir -p "$FAKE"; }
# arm <args...>: starts a watch as a chat session would; the fake opens no terminal, so the loop is run by hand.
arm() { ORCA_STRUCTURED_SESSION=1 ORCA_AGENT_SESSION_ID=chief-1 python3 "$watch" start --every 1s "$@"; }
# limit <seconds> <command...>: runs it, killed past that many seconds; macOS has no GNU timeout.
limit() {
  local secs=$1; shift
  "$@" & local pid=$!
  ( sleep "$secs"; kill "$pid" 2>/dev/null ) & local guard=$!
  wait "$pid"; local rc=$?
  kill "$guard" 2>/dev/null; wait "$guard" 2>/dev/null
  return "$rc"
}
run_loop() { ORCA_TERMINAL_HANDLE=term_watch python3 "$watch" run "$CREW_HOME/watches/$1.json" >/dev/null 2>&1; }
loop() { limit 20 run_loop "$1"; }

echo "--- start"
reset
out=$(arm --name batch-9 --check 'exit 1')
check "start opens a titled Orca terminal that runs the loop" 'grep -q "terminal create --title watch: batch-9 --command .*watch.py run .*batch-9.json" "$FAKE/calls"'
check "start says where the watch runs and whom it wakes" 'grep -q "term_watch" <<<"$out" && grep -q "orca_session_id:chief-1" <<<"$out"'
check "arming a live name again replaces it" 'arm --name batch-9 --check "exit 1" | grep -q replacing && [ "$(ls "$CREW_HOME/watches" | grep -c "^batch-9.json$")" -eq 1 ]'
check "list shows the live watch" 'python3 "$watch" list | grep -q "^batch-9"'
python3 "$watch" stop batch-9 >/dev/null
check "stop forgets the watch" '[ ! -e "$CREW_HOME/watches/batch-9.json" ]'
check "a terminal session is woken through its handle" 'ORCA_TERMINAL_HANDLE=term_chief python3 "$watch" start --name t --check "exit 1" | grep -q "wakes term_chief"'
check "with no mailbox and no --to, start refuses" '! env -u ORCA_TERMINAL_HANDLE -u ORCA_AGENT_SESSION_ID python3 "$watch" start --name u --check "exit 1" 2>/dev/null'
reset
echo '{"ok":true,"result":{"runId":"run_7"}}' >"$FAKE/run.json"
check "a watch armed while coordinating a Run mails the Run, so a takeover needs no new watch" 'arm --name r --check "exit 1" | grep -q "wakes run:run_7"'
reset
mkdir -p "$CREW_HOME/turns"; echo keep >"$CREW_HOME/turns/x.json"
check "a name that is a path is refused before any file is touched" '! python3 "$watch" stop ../turns/x 2>/dev/null && [ -e "$CREW_HOME/turns/x.json" ]'
reset
rm "$tmp/bin/orca.off" 2>/dev/null; mv "$tmp/bin/orca" "$tmp/bin/orca.off"
check "without Orca, start fails and leaves no watch behind" '! arm --name v --check "exit 1" 2>/dev/null && [ ! -e "$CREW_HOME/watches/v.json" ]'
mv "$tmp/bin/orca.off" "$tmp/bin/orca"

echo "--- check"
reset
printf '0' >"$FAKE/n"
arm --name job --check 'n=$(cat "$FAKE/n"); echo "step $n"; echo $((n + 1)) >"$FAKE/n"; [ "$n" -ge 2 ]' >/dev/null
loop job
check "a check that exits 0 wakes once, with a handoff to the coordinator" '[ "$(cat "$FAKE/type")" = handoff ] && [ "$(cat "$FAKE/to")" = orca_session_id:chief-1 ] && [ "$(wc -l <"$FAKE/subjects")" -eq 1 ]'
check "the mail carries the check's last output" 'grep -q "step 2" "$FAKE/bodies" && grep -q "ended: done" "$FAKE/bodies"'
check "the loop forgets the watch and closes its own terminal" '[ ! -e "$CREW_HOME/watches/job.json" ] && grep -q "terminal close --terminal term_watch" "$FAKE/calls"'
reset
arm --name same --check 'echo unchanged; exit 1' --stuck 2s >/dev/null
loop same
check "unchanged output past --stuck wakes as no progress" 'grep -q "no progress" "$FAKE/subjects"'
reset
printf '0' >"$FAKE/n"
arm --name noisy --check 'n=$(cat "$FAKE/n"); echo $((n + 1)) >"$FAKE/n"; echo "progress $n" >&2; exit 1' --stuck 2s --for 5s >/dev/null
loop noisy
check "progress shown only on stderr is still progress" 'grep -q "time ran out" "$FAKE/subjects" && ! grep -q "no progress" "$FAKE/subjects"'
reset
arm --name binary --check 'printf "\\377\\376done"; exit 0' >/dev/null
loop binary
check "output that is not UTF-8 still wakes" 'grep -q "ended: done" "$FAKE/bodies"'
reset
arm --name broken --check 'exit 7' >/dev/null
loop broken
check "a check that keeps failing wakes as broken, not done" 'grep -q "keeps failing" "$FAKE/subjects" && grep -q "exit 7" "$FAKE/bodies"'
reset
arm --name slow --check 'exit 1' --for 2s >/dev/null
loop slow
check "--for wakes when time runs out" 'grep -q "time ran out" "$FAKE/subjects"'

echo "--- dispatch"
reset
echo '{"ok":true,"result":{"state":"succeeded","liveness":"exited"}}' >"$FAKE/show.json"
arm --name w1 --dispatch ctx_1 >/dev/null
loop w1
check "a settled worker ends the watch without mail: Orca reports it" '[ ! -e "$FAKE/subjects" ] && [ ! -e "$CREW_HOME/watches/w1.json" ]'
reset
echo '{"ok":true,"result":{"state":"ready","liveness":"live","waitingOnHuman":"unknown"}}' >"$FAKE/show.json"
echo '{"ok":true,"result":{"projection":{"stage":{"detail":"input_accepted","activity":"working","backgroundWait":{"commands":["Sleep 70 seconds"]}},"evidence":{"lastObservedAt":1}},"transcript":{"messages":[{"id":"a"}]}}}' >"$FAKE/read.json"
arm --name w2 --dispatch ctx_2 --stuck 2s >/dev/null
loop w2
check "a worker with no new activity wakes as stuck, naming what it waits on" 'grep -q "no progress" "$FAKE/subjects" && grep -q "Sleep 70 seconds" "$FAKE/bodies" && grep -q "dispatch ctx_2" "$FAKE/bodies"'
reset
echo '{"ok":true,"result":{"state":"ready","liveness":"live","waitingOnHuman":true,"stage":"permission"}}' >"$FAKE/show.json"
arm --name w3 --dispatch ctx_3 >/dev/null
loop w3
check "a worker waiting on a person wakes at once" 'grep -q "waits on a person" "$FAKE/subjects"'
reset
echo '{"ok":true,"result":{"state":"ready","liveness":"live","runId":"run_9"}}' >"$FAKE/show.json"
check "a dispatch watch wakes its Run, so a chief who takes the Run over gets the mail" 'arm --dispatch ctx_5 | grep -q "wakes run:run_9" && [ -e "$CREW_HOME/watches/ctx_5.json" ]'
check "a dispatch watch has a 30-minute stuck limit by default" 'arm --name w4 --dispatch ctx_4 >/dev/null; python3 -c "import json,sys; assert json.load(open(sys.argv[1]))[\"stuck\"] == 1800" "$CREW_HOME/watches/w4.json"'

echo "--- pull request"
reset
echo '{"state":"OPEN","url":"https://github.com/o/skills/pull/12"}' >"$FAKE/pr.json"
echo '[{"name":"ci","bucket":"pending"},{"name":"lint","bucket":"pass"}]' >"$FAKE/checks.json"
arm --pr 12 >/dev/null
check "a pull request watch is named after its owner, repository and number" '[ -e "$CREW_HOME/watches/pr-o-skills-12.json" ]'
echo '[{"name":"ci","bucket":"fail"},{"name":"lint","bucket":"pass"}]' >"$FAKE/checks.json"
loop pr-o-skills-12
check "a check that starts failing wakes, naming it" 'grep -q "a check failed" "$FAKE/subjects" && grep -q "^ci$" "$FAKE/bodies"'
reset
echo '{"state":"OPEN","url":"u"}' >"$FAKE/pr.json"
echo '[{"name":"ci","bucket":"fail"}]' >"$FAKE/checks.json"
arm --name pr-old --pr 12 --for 3s >/dev/null
loop pr-old
check "a check already failing when the watch starts is not news" 'grep -q "time ran out" "$FAKE/subjects"'
reset
echo '{"state":"OPEN","url":"u"}' >"$FAKE/pr.json"
echo '[{"name":"ci","bucket":"fail"}]' >"$FAKE/checks.json"
arm --name pr-rerun --pr 12 --for 20s >/dev/null
limit 25 run_loop pr-rerun &
sleep 2; echo '[{"name":"ci","bucket":"pending"}]' >"$FAKE/checks.json"
sleep 2; echo '[{"name":"ci","bucket":"fail"}]' >"$FAKE/checks.json"
wait
check "a rerun that fails again wakes, though the check was red when the watch started" 'grep -q "a check failed" "$FAKE/subjects"'
reset
echo '{"state":"OPEN","url":"u"}' >"$FAKE/pr.json"
echo '[]' >"$FAKE/checks.json"
arm --name pr-m --pr 12 >/dev/null
echo '{"state":"MERGED","url":"https://example/pr/12"}' >"$FAKE/pr.json"
loop pr-m
check "a merge wakes" 'grep -q "merged" "$FAKE/subjects"'
check "a pull request already merged is refused, so arming again cannot loop" '! arm --name pr-m2 --pr 12 2>/dev/null && [ ! -e "$CREW_HOME/watches/pr-m2.json" ]'
reset
echo '{"state":"OPEN","url":"u"}' >"$FAKE/pr.json"
echo '[{"name":"ci","bucket":"pass"},{"name":"docs","bucket":"skipping"}]' >"$FAKE/checks.json"
arm --name pr3 --pr 12 --until checks >/dev/null
loop pr3
check "--until checks wakes when every check has finished" 'grep -q "checks finished" "$FAKE/subjects"'
reset
echo '[{"name":"ci","bucket":"pending"}]' >"$FAKE/checks.json"
echo '{"state":"OPEN","url":"u"}' >"$FAKE/pr.json"
arm --name pr4 --pr 12 --until checks --for 3s >/dev/null
loop pr4
check "pending checks keep the watch waiting" 'grep -q "time ran out" "$FAKE/subjects"'
reset
echo '{"state":"OPEN","url":"u"}' >"$FAKE/pr.json"
echo 'not json' >"$FAKE/checks.json"
arm --name pr5 --pr 12 --until checks >/dev/null
loop pr5
check "checks gh cannot read are an error, never no checks" 'grep -q "cannot read" "$FAKE/subjects" && ! grep -q "no checks" "$FAKE/subjects"'

echo "--- the loop's own process"
reset
arm --name alive --check 'exit 1' >/dev/null
python3 - "$CREW_HOME/watches/alive.json" <<'PY'
import json, sys, time
s = json.load(open(sys.argv[1])); s["started"] = time.time() - 600; json.dump(s, open(sys.argv[1], "w"))
PY
ORCA_TERMINAL_HANDLE=term_watch python3 "$watch" run "$CREW_HOME/watches/alive.json" >/dev/null 2>&1 &
looppid=$!
sleep 2
check "a running loop is live by its own pid, long after start" 'python3 "$watch" list | grep -q "^alive"'
python3 "$watch" stop alive >/dev/null; sleep 1
check "stop ends the loop's process, and the loop closes its terminal" '! kill -0 "$looppid" 2>/dev/null && grep -q "terminal close --terminal term_watch" "$FAKE/calls"'
reset
arm --name reused --check 'exit 1' >/dev/null
sleep 30 & other=$!
printf '{"pid":%s}' "$other" >"$CREW_HOME/watches/reused.loop"
python3 "$watch" stop reused >/dev/null
check "a pid another process now holds is never signalled" 'kill -0 "$other"'
kill "$other" 2>/dev/null

echo "--- delivery"
reset
touch "$FAKE/send-fails"
arm --name nomail --check 'exit 0' >/dev/null
limit 30 run_loop nomail; rc=$?
check "mail that cannot be sent exits 4 and leaves the terminal open" '[ "$rc" -eq 4 ] && ! grep -q "terminal close" "$FAKE/calls"'

[ "$fails" -eq 0 ] && echo "all passed" || echo "$fails failed"
exit "$fails"
