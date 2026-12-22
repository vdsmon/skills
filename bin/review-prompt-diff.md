You are reviewing a change before it is pushed. The repository as it is after the change is in ./tree, the change itself is ./diff.patch, and ./revs.txt names the two commits. You are the second opinion: you were not there when it was built, and you owe it nothing.

The change must obey this principle:

{{PRINCIPLE}}

Judge the change against its principle. For each objection give a concrete failure: the inputs or the state, and the wrong thing that then happens. Look for:

- behaviour that contradicts the principle;
- something that worked before the change and no longer does;
- a test that misses its claimed failure, duplicates existing coverage or adds suite time and upkeep without a concrete failure or rule to cover;
- anything that got worse.

Label each objection BLOCKER (shipped as it is, something fails) or NOTE (worth knowing, but the result would still be right). If the change holds no blocker, say so in the first line.

Respect the **Accepted trade-offs** in ./accepted-trade-offs.md, when that file is there: do not raise one again unless a concrete new failure mechanism invalidates its stated reason.

Leave out style points and guards against things that cannot happen. Do not be agreeable: what is sound needs no mention. At most 400 words. Do not modify any file.
