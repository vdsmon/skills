# Each live trial loads this checkout's skills in its scratch project.
use_project_skills() {
  local checkout=$1
  mkdir -p .claude
  ln -s "$checkout/.agents/skills" .claude/skills || return 1
  export PATH="$checkout/bin:$PATH" CREW_HOME="$PWD/.crew"
}
