# cc-dazzle

Draws the Claude Code transcript in Catppuccin Mocha, with optional stretchtext replies.

It is a mod: a hooks module that Claude Code runs inside each session. It makes no model calls. With stretchtext off, the default, it only draws rows and adds nothing to your prompts.

## Install

```
/plugin marketplace add vdsmon/skills
/plugin install cc-dazzle@vdsmon-skills
```

Mods that draw the same row do not stack, so turn off any other mod that draws replies or tool rows (for example prismantis) first.

## What it draws

- **Replies:** a blank line before each part, headings in lavender with a heavy rule under H1, boxed tables with a double line under the header, `[ ]` and `[✓]` task lists, and version numbers and file paths in color. `<br>` breaks a line in a table cell, two trailing spaces or a `\` break a paragraph line, and `&amp;`-style entities show as their characters. In the desktop app, table lines and rules draw as thin colored boxes, so they line up in its proportional face. A reply too large for Claude Code to draw shows its rest as dim source. Each color has one job: mauve marks who is talking, red marks only failures.
- **Code:** a rounded box with the language and a copy button above it, Prism colors for 27 languages, and `console` blocks with the `$` lines colored as commands. Their copy button copies the commands only. In the desktop app, VS Code and the phone app, code goes through the app's own code element, so indentation holds; `console` blocks there take the app's colors.
- **Mermaid:** flowcharts, charts and other diagrams drawn as box art. Each series of a chart gets its own color, and the legend shows its name. A pie chart is a round circle with a legend (one bar per slice past seven slices or in a narrow terminal), and a gantt chart puts its tasks on a shared time axis, its bars ending on an eighth of a cell. A flowchart or a state diagram is drawn to fit the terminal: its labels wrap, then its rows split, and every box, edge and label of its source is on the drawing, with no label cut and no edge over a box or another label. It draws top-down; one written left to right draws that way where it fits in fewer rows. A diagram still wider than the terminal shows its source with a note that says how many columns it needs. In the desktop app, from Claude Code 2.1.299, diagrams draw in the monospaced face.
- **Copy buttons:** `⧉ copy` on code, lists and quotes. Tables get `⧉ md`, `⧉ art` and, on macOS outside SSH, `⧉ html`, which pastes as a real table in Docs, Notion or email, and `▣ png`, which puts the table or diagram on the clipboard as a picture in its colors, for Slack or slides.
- **Tool calls:** one dim row each (`Ran gh pr view 12`, `Read ~/src/app.ts`) under a bold `└─`. Bash and MCP output in columns shows as a boxed table with a row count and the run time.
- **Edits:** a diff card in Claude Code's colors, with the changed words marked, added and unchanged lines colored by file type, a dim `...` between hunks, and long diffs folded. A long line wraps with its mark and tint on each row. In the terminal, from Claude Code 2.1.295, a click anywhere on a folded card opens it. A new file shows `Created <path> (N lines)` over its first 10 lines, a file a shell command deletes is one `Deleted <path> (N lines)` line that opens to its lines, and a file moved unchanged is one `Renamed <old> → <new>` line.
- **Paths and links:** in the terminal, from Claude Code 2.1.289, file paths in replies, your prompts, stretchtext replies, tool rows and edit cards open on click. Paths written without `./`, like `src/app.ts:42` or `notes.md`, link once a check finds them on disk. Slash commands like `/config` stay text, a file with no extension never links (a folder does), a `file://` link opens only when its label shows the path it opens, and programs and launchers never open. From 2.1.294 Cursor, Windsurf and Zed file links open, and outside fullscreen so do Obsidian links that open a note. A link whose label names another site, or hides marks in a host name, shows its real target.
- **Your prompts:** a rounded box with the send time (`14:32`, or `Oct 10 14:32` for another day), with `**bold**` and `` `code` `` drawn. A paste of 4 lines or more is a double frame folded to one button that opens it as highlighted code. A prompt you send while Claude works stays gray until Claude reads it. The desktop app's prompts draw the same way.
- **Slash-command output:** drawn like a reply, unless it has terminal color codes.

## Copy buttons on hover

In `/config` (cc-dazzle, **Copy buttons**), `hover` puts a dim `⧉` beside each block instead of its buttons; pointing at the `⧉` draws them over it, toward the block. Pointing at the block itself shows nothing. `inline`, the default, always shows them. The phone app always shows them inline.

## Stretchtext replies

Off by default. Turn it on in `/config` (cc-dazzle, **Stretchtext replies**); the change reloads the mod at once.

When it is on, Claude writes each reply short, with `{{short|long}}` stretches. A stretch draws as its short form, underlined. Click it and the long form grows in place around the words you already read, with a grey `▎` in the left margin beside the lines that hold the new words; click `«` to shrink it back. Stretches can nest. With your next prompt, Claude is told which stretches you opened.

- A stretch with no words of its own, such as a lone period, opens from the words before it.
- A ctrl- or alt-click on a web link in a paragraph with a stretch opens it.
- Clicks work in the fullscreen terminal (`/tui fullscreen`) and in the desktop app. Elsewhere every stretch shows open, so nothing is hidden.
- On a Team or Enterprise plan Claude Code skips the hook that hides long forms while a reply streams, and says so at each session start. Turn on **Team or Enterprise plan** in `/config` to leave the hook out.
- From the keyboard, in the fullscreen terminal: alt+↓ or ctrl+↓ puts a red letter on each closed stretch in the last three replies on screen; type the letter to open it. alt+↑ or ctrl+↑ does the same for the `«` closers. Any other key puts the letters away. Clicking the reply's `●` does what alt+↓ does.
- In a paragraph with a stretch, drag to select text or double-click a word, path or URL; the selection goes to the clipboard. Links and bare URLs there are clickable.
- It adds a short guide to your first prompt, and again after a compaction, and one line to each prompt that follows a reply with stretches. Turned off mid-session, it tells Claude once to stop writing stretches.
- Claude still writes every level, so a reply costs about as many tokens as before.
- Turned off, old replies with stretches show every stretch open.

## Turn it off

```
/plugin disable cc-dazzle
```

## Credits

Most of the code comes from [prismantis](https://github.com/NahumLitvin/prismantis) by Nahum Litvin, through the fork `vdsmon/prismantis` at 0.15.19. Upstream prismantis stays a source of ideas: they are copied here by hand. The stretchtext code comes from [cc-stretch](https://github.com/pro-vi/cc-stretch) 0.3.3 by pro-vi, with fixes and features from releases up to 0.5.4, after Ted Nelson's stretchtext. The flowchart and state diagram drawer in `hooks/flow/` started from [grok-mermaid](https://github.com/xl0/grok-mermaid) 0.2.3 by xl0, itself a port of the diagram drawer in xAI's grok-build; its parser, canvas and ranking remain, and the layout is cc-dazzle's own. `hooks/vendor/` holds frozen builds of [Prism](https://github.com/PrismJS/prism) 1.30.0 and [beautiful-mermaid](https://github.com/lukilabs/beautiful-mermaid) 1.1.3, which draws sequence, class and ER diagrams and xy charts. See `NOTICE` for the licenses.
