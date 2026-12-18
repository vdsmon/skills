# Confirm

Use only after Explore finds a signal worth testing. Before running, get a [method read](workers.md#a-method-read) from another model family, resolve objections and obtain required project reviews and Victor's approval of the exact frozen revision. Keep approvals with the revision in the notebook. Any change needs a fresh comparison and approval. Never reuse spent inputs as unseen.

## The frozen comparison

Write `comparison.md` beside the notebook. Analysts read this file alone with the raw outputs so the prediction stays blind.

```
# <name>: the comparison

- Claim: <what a cleared result would show, and about which inputs>
- Arms: <base, pinned> against <candidate, pinned>; the one intended difference: <it>
- Inputs: <the same in both arms>. Not used to design the change: <which>. The claim is judged on those.
- Measure: <the number, where it is read from, and what is known about its noise>
- Smallest gain worth having: <value>. Shelve at: <value>.
- Failed and timed-out runs count as: <rule>
- Analysis: <the difference input by input, the interval used, how many inputs and repeats and why that many>
- Source files: <where the raw outputs will be>
```

For a question about a measure itself, replace Arms and the gain with: the measure, the real outcome it is checked against, the agreement statistic and the value worth having, the inputs it was not tuned on, and, when a threshold is wanted, the set it is chosen on and the other set it is scored on.

## Interpret

Compare paired differences on distinct inputs. Repeats estimate spread. Report counts, failures and uncertainty. Use exact or Bayesian intervals for small samples or call it inconclusive. Separate development inputs. Read one disagreement end to end. Enforce the validity rule even on a perfect ordering. Check shared cues and weigh missed cases against false alarms. A useful warning may still be a poor score.

For every Confirm result, two [analysts](workers.md#an-analyst) from different model families independently recompute from raw sources and the frozen comparison, blind to the notebook and each other. Investigate disagreements. Classify as cleared, missed, inconclusive or did not run.
