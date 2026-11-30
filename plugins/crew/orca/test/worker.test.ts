import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { afterEach, assert, mountWorker, test } from 'orca/testing'
import * as main from '../src/worker.ts'
import { fakeOpen, makeHome, useHome, type Home } from './fixture.ts'

let home: Home | undefined
let restore: (() => void) | undefined
afterEach(() => {
  restore?.()
  home?.dispose()
})

function start() {
  home = makeHome()
  restore = useHome(home)
  return home
}

test('lists the plans under way in both folders, as their files say', async () => {
  const h = start()
  const worker = await mountWorker(main)
  const got = await worker.request('plans.read')
  assert.deepEqual(got.folders, [h.plans, h.old])
  assert.deepEqual(got.unreadable, [])
  const [kettle, teapot] = got.plans
  assert.equal(kettle.name, 'toy-kettle')
  assert.equal(kettle.phase, 'building')
  assert.equal(kettle.phase_text, 'The lid is next.')
  assert.deepEqual(kettle.waiting_on, { who: 'Victor', what: 'the colour of the lid' })
  assert.equal(kettle.waits_on_victor, true)
  assert.deepEqual([kettle.holder_agent, kettle.holder_session], ['codex', '019a2b3c-4d5e-6f70-8192-a3b4c5d6e7f8'])
  assert.deepEqual([kettle.items_done, kettle.items_total], [1, 3])
  assert.equal(kettle.page, null)
  assert.equal(kettle.local_page, join(h.plans, 'toy-kettle', 'page.html'))
  assert.equal(kettle.old_folder, false)
  assert.equal(teapot.name, 'teapot')
  assert.equal(teapot.old_folder, true)
  assert.equal(teapot.waits_on_victor, true)
  assert.deepEqual([teapot.holder_agent, teapot.local_page], ['claude', null])
  assert.equal(teapot.page, 'https://claude.ai/artifact/fixture-teapot')
  assert.deepEqual(worker.refusals, [])
  await worker.deactivate()
})

test('opens the unpublished page beside the plan file, and only that', async () => {
  const h = start()
  const log = fakeOpen(h)
  const worker = await mountWorker(main)
  assert.deepEqual(await worker.request('plans.openPage', { name: 'toy-kettle' }), { opened: true })
  assert.equal(readFileSync(log, 'utf8'), `${join(h.plans, 'toy-kettle', 'page.html')}\n`)
  const none = await worker.request('plans.openPage', { name: 'teapot' })
  assert.equal(none.opened, false)
  const unknown = await worker.request('plans.openPage', { name: '../../etc' })
  assert.equal(unknown.opened, false)
  assert.equal(readFileSync(log, 'utf8').split('\n').length, 2)
  await worker.deactivate()
})
