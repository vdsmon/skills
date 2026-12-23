# Decisive comparison

Use this when the result could justify adoption or definitive rejection. A cheap probe can stop an unpromising line without settling the product question. Calling a decisive run exploratory never bypasses these gates.

## Freeze the comparison

Write a neutral `comparison.md` beside the notebook, or freeze an equivalent project record. Keep your prediction and interpretation out of it. Include the original direction and the exact criteria.

```
# <question>

- Objective and scope: <original direction and decision>
- Arms: <pinned baseline and candidate, one intended difference>
- Inputs: <paired inputs and provenance, reserved cases separated from development>
- Outcome: <consumer stage, denominator, noise and non-negotiable floors>
- Decision: <minimum worthwhile gain, tie, loss, invalid and inconclusive results>
- Attempts: <how failures, timeouts, refusals and did-not-run cases count>
- Analysis: <units, sample size, repeats, uncertainty method and stopping rule>
- Sources: <identifiers for raw evidence, revisions and costs>
```

For a comparison that validates a measure, specify the real outcome, the required agreement, the costs of false positives and missed cases, and separate tuning and scoring inputs.

Before the run, get an independent method read, resolve its objections, secure any review the project requires and get Victor's approval of the exact frozen revision. A change needs a fresh revision, read and approval. Never reuse spent inputs as unseen.

## Blind reads

Give the reader the frozen comparison and one self-contained evidence file: raw observations for a method read, raw outputs with every attempt's status for an analysis. Leave out predictions, the notebook and other readers' conclusions.

```bash
crew review method --wrote <family> <comparison.md> <evidence-file>
crew review analysis --wrote <family> <comparison.md> <evidence-file>
```

Repeat `--wrote` for every family that designed or wrote the material, the candidate included. One blind analysis is enough for an auditable comparison. [Collect the answer](../workers/review.md) when Orca wakes you. For high stakes or noisy judgment get a second from another non-author family, on a fresh snapshot with `--exclude <first-reader-family>`. A follow-up never counts as an independent read. If no eligible family remains, hold the decision and take it to Victor. [Workers and scrutiny](../workers/INDEX.md) covers models and effort.

## Interpret

Compare paired differences on distinct inputs. Repeats only estimate noise. Use an appropriate interval or call the evidence inconclusive. Enforce validity even on a perfect ordering. Inspect apparent wins and at least one failure or disagreement when present, looking for cues the arms share.

Investigate disagreements between readers and record the uncertainty, including what did not run. Report the result against every floor. You recommend. Adoption stays with Victor.
