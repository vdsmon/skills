# Independent review

From the coordinator's Orca workspace, `crew review` starts a fresh reader of a snapshot and returns its folder. Record it and end the turn. When Orca wakes you, run `crew review collect <folder>` and read the saved answer and any reminder. Exit 5 means wait for the next wake, including after a fenced quota fallback. Exit 3 means no eligible family remains. Hold the gate and tell Victor. On other errors inspect the receipt and dispatch before retrying. Use `crew review follow-up <folder> <question-file>` for a clarification, never as a second independent opinion. For a plan or a diff, the [stop rule](build/INDEX.md#review-before-pushing) says when another read is due.

A review belongs to the harness session that started it, which `collect` and `follow-up` recognize without a flag. Any other session is refused. A shell that names no session has to pass `--from` every time, also to start. A successor after a handoff, or a fork that carries the work on, takes the review over by adding `--from self`, the address where Orca wakes it. The review changes hands once such a command saves an answer or starts a reader. A refused, failed or still pending command changes nothing.

The command excludes the plan holder or the families in the diff's commit trailers. Add `--wrote <family>` for every other contributing family, including previous holders. Method and analysis reads need every writer named explicitly. `--wrote` and `--exclude` take a model family (`claude`, `gpt`, `gemini`) or an agent ID (`claude`, `codex`, `antigravity`). Use `--exclude` for a known unavailable or otherwise ineligible family. Never relax independence for quota. `REVIEW_MODEL` sets the model Codex reads with, `REVIEW_CLAUDE_MODEL` and `REVIEW_ANTIGRAVITY_MODEL` do the same for theirs, and `REVIEW_<AGENT>_EFFORT` sets the effort, with the agent in uppercase. None of them picks the family. Repeat the same overrides on `collect`, which may start a fallback, and on `follow-up`, which starts a fresh reader. An agent is passed over when Orca lists no model for it and no override names one, or when its model comes from a writer's or excluded family.

When Victor names the reader's model, set that agent's variable and exclude both other families, so nothing else reads in its place:

```bash
REVIEW_MODEL=<gpt model id> crew review premortem --wrote gemini --exclude claude --exclude gemini <framing-file>
REVIEW_CLAUDE_MODEL=<opus model id> crew review diff --exclude gpt --exclude gemini <purpose-file> <repo> <base> <head>
```

Exit 3 then means the named model cannot give this read. Tell Victor the reason printed on stderr, and let him choose another.
