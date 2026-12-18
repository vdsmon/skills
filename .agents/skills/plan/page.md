# Show the plan

Use a local page for full plans or on request. The Orca panel reads progress directly from `plan.md` and opens `page.html` beside it. If both versions exist, choose **Open local copy** for current progress. Give Victor the local page and a few lines on what his approval starts. Show the dependencies and all consequences he must authorize. Use only words he has used or agreed to.

Create `page/` next to the plan. Use [the skeleton](page-skeleton.html) for layout and token names.

- `look.css` gives this plan its own colors for both themes, fonts and small touches. Set tokens only. Use local fonts or an authorized Google Fonts import on the first line.
- `picture.html` shows the whole in one picture, including who does and judges what.
- `new.html` shows changes since the discussion, including review findings acted on and decisions made without asking, or says nothing changed.
- Optional `own.html` holds extra sections, each starting with its own `<h2>`.

Run `python3 "<skill-base-dir>/scripts/page.py" <plan.md>` from the plan skill. Fix errors in the plan or pieces. Never edit the generated page. Rebuild locally after changes, including final closure. The script draws work states from Phase and Progress. The version shown identifies the snapshot to record at approval.

## Private Artifact

Publish only when requested and authorized, at approval, scope changes and closure. A progress tick never warrants a publication worker. Use the Claude Artifact tool privately. On another host, if authorized, give a short Claude worker the local file and existing link via [Orca](../builder/orca.md#dispatch). Record the Run. Save the returned URL on `Page:` and reuse it. If publication is unavailable, show the local page and say what remains pending. For a comment exposing ambiguity, fix the source, resolve the thread and renew approval for changed scope.
