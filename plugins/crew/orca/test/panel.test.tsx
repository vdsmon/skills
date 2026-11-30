// The panel with the real worker on one stand-in host, over a home of fixture plans.
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { afterEach, assert, mockHost, mount, mountWorker, test } from 'orca/testing'
import * as panel from '../src/panel.tsx'
import type { Snapshot } from '../src/protocol.ts'
import * as main from '../src/worker.ts'
import { fakeOpen, makeHome, useHome, type Home } from './fixture.ts'

const PLANS_PY = fileURLToPath(new URL('../../scripts/plans.py', import.meta.url))

let home: Home | undefined
let restore: (() => void) | undefined
let stop: (() => Promise<void>) | undefined
afterEach(async () => {
  await stop?.()
  restore?.()
  home?.dispose()
})

async function open() {
  home = makeHome()
  restore = useHome(home)
  const host = mockHost()
  const worker = await mountWorker(main, { host })
  const view = await mount(panel, { host })
  stop = async () => {
    await view.unmount()
    await worker.deactivate()
  }
  return { h: home, host, worker, view }
}

/** Whether the drawn tree holds this text, in a child or a prop such as a Card's title. */
function shows(view: { tree(): unknown }, text: string): boolean {
  return JSON.stringify(view.tree()).includes(JSON.stringify(text))
}

async function until(check: () => boolean, what: string) {
  for (let waited = 0; !check() && waited < 5000; waited += 50) await new Promise((r) => setTimeout(r, 50))
  assert.ok(check(), `${what} within 5 s`)
}

test('shows each plan under way with where it stands', async () => {
  const { view } = await open()
  assert.ok(shows(view, 'toy-kettle'), 'toy-kettle')
  assert.ok(shows(view, 'Victor: the colour of the lid'), 'Victor: the colour of the lid')
  assert.ok(shows(view, 'codex 019a2b3c…'), 'codex 019a2b3c…')
  assert.ok(shows(view, '1 of 3 done'), '1 of 3 done')
  assert.ok(shows(view, 'not published'), 'not published')
  assert.ok(shows(view, 'teapot'), 'teapot')
  assert.ok(shows(view, 'old folder'), 'old folder')
  assert.ok(shows(view, 'https://claude.ai/artifact/fixture-teapot'), 'https://claude.ai/artifact/fixture-teapot')
  assert.deepEqual(view.errors, [])
  assert.deepEqual(view.warnings, [])
  assert.deepEqual(view.refusals, [])
})

test("opens a plan's unpublished page from the panel", async () => {
  const { h, view } = await open()
  const log = fakeOpen(h)
  await view.press({ testId: 'local-toy-kettle' })
  assert.equal(readFileSync(log, 'utf8'), `${join(h.plans, 'toy-kettle', 'page.html')}\n`)
  assert.ok(!JSON.stringify(view.tree()).includes('Could not open'))
})

test("opens a plan's published page in the browser", async () => {
  const { host, view } = await open()
  await view.press({ testId: 'published-teapot' })
  assert.deepEqual(
    host.callsOf('shell.openExternal'),
    [{ url: 'https://claude.ai/artifact/fixture-teapot' }]
  )
  assert.deepEqual(view.refusals, [])
})

test('an edit to a plan file shows in the panel', async () => {
  const { h, view, worker } = await open()
  execFileSync('python3', [PLANS_PY, 'wait', join(h.plans, 'toy-kettle', 'plan.md'), 'the reviewer: the diff'])
  await until(() => worker.posts.length > 0, "the worker's post")
  // The test kit does not carry a worker's posts to a mounted panel, as Orca does: hand it over.
  const { event, payload } = worker.posts[0]
  await view.post(event as 'plans.changed', payload as Snapshot)
  assert.ok(shows(view, 'the reviewer: the diff'))
  assert.ok(!shows(view, 'Victor: the colour of the lid'))
})
