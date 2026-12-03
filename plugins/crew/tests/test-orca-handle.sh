#!/usr/bin/env bash
# Offline checks for scripts/orca-handle.sh. A fake ps first on PATH serves a process table from
# $FAKE_PS/<pid>/{cmd,env,ppid}; no real process or Orca is read.
set -u
here=$(cd "$(dirname "$0")" && pwd)
script="$here/../scripts/orca-handle.sh"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/orca-handle-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cat > "$tmp/bin/ps" <<'EOF'
#!/usr/bin/env bash
# The four forms orca-handle.sh uses.
t=$FAKE_PS
case "$*" in
  "eww -o command= -p "*) p=${!#}; [ -d "$t/$p" ] || exit 1; printf '%s %s\n' "$(cat "$t/$p/cmd")" "$(cat "$t/$p/env")" ;;
  "ww -o command= -p "*) p=${!#}; [ -d "$t/$p" ] || exit 1; cat "$t/$p/cmd" ;;
  "-o ppid= -p "*) p=${!#}; [ -d "$t/$p" ] || exit 1; printf '%5s\n' "$(cat "$t/$p/ppid")" ;;
  "-axww -o pid= -o command=") for d in "$t"/*/; do p=$(basename "$d"); printf '%5s %s\n' "$p" "$(cat "$d/cmd")"; done ;;
  *) echo "fake ps: unexpected: $*" >&2; exit 9 ;;
esac
EOF
chmod +x "$tmp/bin/ps"
export PATH="$tmp/bin:$PATH" FAKE_PS="$tmp/procs"
unset ORCA_TERMINAL_HANDLE CLAUDE_CODE_SESSION_ID

proc() { # <pid> <ppid> <cmd> [<env>]
  mkdir -p "$FAKE_PS/$1"; printf '%s' "$2" > "$FAKE_PS/$1/ppid"; printf '%s' "$3" > "$FAKE_PS/$1/cmd"; printf '%s' "${4:-HOME=/x}" > "$FAKE_PS/$1/env"
}
run() { out=$(bash "$script" "$@" 2>"$tmp/err"); rc=$?; }

H1=term_e3f10a1b-c19d-4177-aafb-d4fdc362f4f1
H2=term_ee7da3d4-f29c-42d9-9e2e-536e16a0e550

echo "--- the variable itself"
ORCA_TERMINAL_HANDLE=term_given run --agent codex --pid 1
check "the shell's own variable wins" '[ "$rc" -eq 0 ] && [ "$out" = term_given ]'

echo "--- a Claude run in the terminal: its tools' shells are below the agent"
proc 100 1 "-/bin/zsh -l" "ORCA_TERMINAL_HANDLE=$H1 HOME=/x"
proc 200 100 "claude" "ORCA_TERMINAL_HANDLE=$H1 HOME=/x"
proc 300 200 "/bin/zsh -c ls" "HOME=/x"
proc 400 300 "bash orca-handle.sh" "HOME=/x"
run --agent claude --pid 400
check "the nearest ancestor holding the variable names the terminal" '[ "$rc" -eq 0 ] && [ "$out" = "$H1" ]'

echo "--- the command line is not the environment"
proc 500 1 "launchd-child" "HOME=/x"
proc 510 500 "sh -c echo ORCA_TERMINAL_HANDLE=term_fake" "HOME=/x"
proc 520 510 "bash orca-handle.sh" "HOME=/x"
run --agent codex --pid 520
check "an argument that looks like the variable is no handle: exit 1, nothing printed" '[ "$rc" -eq 1 ] && [ -z "$out" ] && grep -q "could not identify" "$tmp/err"'

echo "--- a Claude session hosted by the background daemon"
proc 600 1 "claude daemon run" "HOME=/x"
proc 610 600 "claude bg-pty-host" "HOME=/x"
proc 620 610 "claude bg-spare" "HOME=/x"
proc 630 620 "/bin/zsh -c x" "HOME=/x"
proc 700 1 "claude attach 567612ea" "ORCA_TERMINAL_HANDLE=$H2 HOME=/x"
proc 710 1 "claude attach 75522e2d" "ORCA_TERMINAL_HANDLE=$H1 HOME=/x"
CLAUDE_CODE_SESSION_ID=567612ea-512e-4549-a00f-e7cc2c3f9a3c run --agent claude --pid 630
check "the attach client of this session names its terminal" '[ "$rc" -eq 0 ] && [ "$out" = "$H2" ]'
CLAUDE_CODE_SESSION_ID=567612ea-512e-4549-a00f-e7cc2c3f9a3c run --agent codex --pid 630
check "only for Claude: another agent with the inherited id gets nothing" '[ "$rc" -eq 1 ] && [ -z "$out" ]'
CLAUDE_CODE_SESSION_ID=99999999-0000 run --agent claude --pid 630
check "no attach client of this session: exit 1, never another session's" '[ "$rc" -eq 1 ] && [ -z "$out" ]'
proc 720 1 "claude attach 567612ea-512e" "ORCA_TERMINAL_HANDLE=term_other HOME=/x"
CLAUDE_CODE_SESSION_ID=567612ea-512e-4549-a00f-e7cc2c3f9a3c run --agent claude --pid 630
check "attached in two terminals: exit 1, naming both" '[ "$rc" -eq 1 ] && [ -z "$out" ] && grep -q "$H2" "$tmp/err" && grep -q term_other "$tmp/err"'
rm -r "$FAKE_PS/720"
proc 730 1 "claude attach 5676" "ORCA_TERMINAL_HANDLE=term_short HOME=/x"
CLAUDE_CODE_SESSION_ID=567612ea-512e-4549-a00f-e7cc2c3f9a3c run --agent claude --pid 630
check "a prefix under 8 characters does not count" '[ "$rc" -eq 0 ] && [ "$out" = "$H2" ]'

proc 740 1 "claude agents" "ORCA_TERMINAL_HANDLE=term_picker HOME=/x"
CLAUDE_CODE_SESSION_ID=99999999-0000 run --agent claude --pid 630
check "the session picker supplies no attributable handle" '[ "$rc" -eq 1 ] && [ -z "$out" ] && grep -q "recipient handle" "$tmp/err"'

echo "--- usage"
run --pid 1
check "no agent is bad usage" '[ "$rc" -eq 2 ]'
run --agent claude --pid abc
check "a pid that is not a number is bad usage" '[ "$rc" -eq 2 ]'

if [ "$fail" -ne 0 ]; then echo "test-orca-handle: FAILED"; exit 1; fi
echo "test-orca-handle: all passed"
exit 0
