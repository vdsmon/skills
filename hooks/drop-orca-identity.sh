#!/bin/sh
# SessionStart hook for Claude Code, which runs what it leaves in CLAUDE_ENV_FILE before every Bash command.
# It copies the whole file, condition included: Claude Code keeps the copy when a background session is resumed in a
# terminal, where the variables are the session's own.
[ -n "${CLAUDE_ENV_FILE:-}" ] || exit 0
cat "$(dirname "$0")/../bin/orca-identity.sh" > "$CLAUDE_ENV_FILE"
