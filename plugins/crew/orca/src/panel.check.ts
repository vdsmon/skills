// `orca plugin check` renders the panel once per scenario. Every scenario answers plans.read itself,
// so a check never reads the real plans folders.
import { defineCheck, hostError } from 'orca/testing'
import type { Snapshot } from './protocol.ts'

const folders = ['/Users/you/.agents/plans', '/Users/you/.claude/plans']

const fixture: Snapshot = {
  stamp: 'fixture',
  folders,
  plans: [
    {
      name: 'toy-kettle',
      path: '/Users/you/.agents/plans/toy-kettle/plan.md',
      repository: '/Users/you/repos/kettle',
      phase: 'building',
      phase_text: 'The lid is next.',
      waiting_on: { who: 'Victor', what: 'the colour of the lid' },
      waits_on_victor: true,
      items_done: 1,
      items_total: 3,
      holder_agent: 'codex',
      holder_session: '019a2b3c-4d5e-6f70-8192-a3b4c5d6e7f8',
      run: 'run_76e99b91d37a',
      page: null,
      local_page: '/Users/you/.agents/plans/toy-kettle/page.html',
      old_folder: false
    },
    {
      name: 'teapot',
      path: '/Users/you/.claude/plans/teapot/plan.md',
      repository: null,
      phase: 'grilling',
      phase_text: '',
      waiting_on: { who: 'the reviewer', what: 'the record' },
      waits_on_victor: false,
      items_done: 0,
      items_total: 0,
      holder_agent: 'claude',
      holder_session: '567612ea-512e-4549-a00f-e7cc2c3f9a3c',
      run: null,
      page: 'https://claude.ai/artifact/fixture-teapot',
      local_page: '/Users/you/.claude/plans/teapot/page.html',
      old_folder: true
    }
  ],
  unreadable: [{ name: 'scratch', path: '/Users/you/.agents/plans/scratch/plan.md', why: 'no Phase line' }]
}

export default defineCheck({
  fixture: { requests: { 'plans.read': () => fixture } },
  none: { requests: { 'plans.read': () => ({ stamp: 'none', folders, plans: [], unreadable: [] }) } },
  broken: { requests: { 'plans.read': () => Promise.reject(hostError('unavailable', 'the worker did not start')) } }
})
