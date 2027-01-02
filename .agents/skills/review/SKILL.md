# Independent review

From your Orca workspace, `crew review` starts a fresh reader of a snapshot and prints its folder. Record it and end the turn. When Orca wakes you, run `crew review collect <folder>` and read the saved answer and any reminder. By then the copy of the code is gone: `revs.txt` in the folder names the commit. Exit 5 means wait for the next wake, including after a fenced quota fallback. Exit 3 means no eligible family remains: hold what depends on the read and go on with the rest. On a read limit refusal, follow the [stop rule](build/INDEX.md#review-before-pushing). On other errors inspect the receipt and dispatch before retrying.

For a plan or diff, apply that rule before requesting another read. Keep the same output directory (default `reviews/` beside the first file). The command matches answered plans by principle and diffs by commits. It gives the next reader the last answer and, when separable, the edits since then.

A review belongs to the harness session that started it, which `collect` recognizes without a flag. A successor after a handoff, or a fork that carries the work on, takes it over by adding `--from self`, the address where Orca wakes it. The review changes hands once such a command starts another reader. A shell that names no session has to pass `--from` every time, also to start.

## Who may read

Only a family that shaped none of the work, whatever the quota. The command excludes the plan holder or the families in the diff's commit trailers. Add `--wrote <family>` for every other contributor, including previous holders. Method and analysis reads need every writer named. Use `--exclude` for a family that is unavailable or ineligible. Both take a model family (`claude`, `gpt`, `gemini`) or an agent ID (`claude`, `codex`, `antigravity`).

`REVIEW_MODEL` sets the model Codex reads with, `REVIEW_CLAUDE_MODEL` and `REVIEW_ANTIGRAVITY_MODEL` do the same for theirs, and `REVIEW_<AGENT>_EFFORT` sets the effort. None of them picks the family. Repeat the same overrides on `collect`, which may start a fallback.

When Victor names the reader's model, set that agent's variable and exclude both other families, so nothing else reads in its place. A named model never becomes independent of its own family's work:

```bash
REVIEW_MODEL=<gpt model id> crew review premortem --wrote gemini --exclude claude --exclude gemini <framing-file>
```

Exit 3 then means the named model cannot give this read. Pass on the reason it printed, so that Victor can choose another: a Driver tells the Architect.
