// Plans folders made for one test: a home with ~/.agents/plans and the old ~/.claude/plans, never the real ones.
import { chmodSync, mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

export const KETTLE = `# toy-kettle

Phase: building. The lid is next.
Waiting on: Victor: the colour of the lid
Repository: /tmp/kettle-repo
Held by: codex 019a2b3c-4d5e-6f70-8192-a3b4c5d6e7f8
Run: run_76e99b91d37a

## Principle

The kettle boils water.

## Progress

- Work item 1: done.
- Work item 2: under way. lid
- Work item 3: not started.

## Work

### Work item 1 The body (builder)

### Work item 2 The lid (builder)

### Work item 3 The whistle (builder)
`

export const TEAPOT = `# teapot

Phase: awaiting approval.
Held by: 567612ea-512e-4549-a00f-e7cc2c3f9a3c
Page: https://claude.ai/artifact/fixture-teapot (the second version)

## Principle

The teapot pours.
`

export type Home = { home: string; plans: string; old: string; bin: string; dispose: () => void }

/** A home holding toy-kettle, whose page.html was made and never published, in the plans home, and
 * teapot, published and with no page.html here, in the old folder. */
export function makeHome(): Home {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'crew-panel-')))
  const home = join(root, 'home')
  const plans = join(home, '.agents', 'plans')
  const old = join(home, '.claude', 'plans')
  const bin = join(root, 'bin')
  for (const dir of [join(plans, 'toy-kettle'), join(old, 'teapot'), bin]) mkdirSync(dir, { recursive: true })
  writeFileSync(join(plans, 'toy-kettle', 'plan.md'), KETTLE)
  writeFileSync(join(plans, 'toy-kettle', 'page.html'), '<!doctype html><title>toy-kettle</title>')
  writeFileSync(join(old, 'teapot', 'plan.md'), TEAPOT)
  return { home, plans, old, bin, dispose: () => rmSync(root, { recursive: true, force: true }) }
}

/** Points the reader at the home for the test's length; the worker runs in this process. */
export function useHome(h: Home): () => void {
  const saved = { HOME: process.env.HOME, CREW_PLANS: process.env.CREW_PLANS, PATH: process.env.PATH }
  process.env.HOME = h.home
  delete process.env.CREW_PLANS
  process.env.PATH = `${h.bin}:${saved.PATH}`
  return () => {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k]
      else process.env[k] = v
    }
  }
}

/** Puts an `open` (and `xdg-open`) first on the PATH that only records what it was asked to open; returns its log. */
export function fakeOpen(h: Home): string {
  const log = join(h.bin, 'opened')
  for (const name of ['open', 'xdg-open']) {
    writeFileSync(join(h.bin, name), `#!/bin/sh\nprintf '%s\\n' "$@" >> '${log}'\n`)
    chmodSync(join(h.bin, name), 0o755)
  }
  return log
}
