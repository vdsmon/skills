# Sourced before a shell command talks to Orca. Claude Code's background service hands every `claude --bg` session the
# Orca variables of whichever terminal started that service. Orca checks them even beside the right --from, so it would
# refuse the session's reports or act as that terminal. Without them it asks for --from, and finds the workspace by path.
if [ -n "${CLAUDE_JOB_DIR:-}" ]; then
  unset ORCA_TERMINAL_HANDLE ORCA_PANE_KEY ORCA_AGENT_PANE ORCA_TAB_ID ORCA_AGENT_LAUNCH_TOKEN ORCA_AGENT_LAUNCH \
    ORCA_AGENT_SESSION_ID ORCA_WORKTREE_ID ORCA_WORKSPACE_ID
fi
