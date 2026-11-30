// Reads the plan files as plans.py report --json does, for the fields the panel shows. Orca
// installs a plugin as a copy of this folder, so plans.py is not beside it; tests/test-panel.sh
// compares this reader with plans.py on the same plans, so the two cannot drift apart.
import { existsSync, readdirSync, readFileSync, realpathSync } from 'node:fs'
import { homedir } from 'node:os'
import { basename, dirname, join } from 'node:path'

export type Plan = {
  name: string
  path: string
  repository: string | null
  phase: string
  phase_text: string
  waiting_on: { who: string; what: string } | null
  waits_on_victor: boolean
  items_done: number
  items_total: number
  holder_agent: string | null
  holder_session: string | null
  run: string | null
  page: string | null
  /** page.html beside the plan file, the page as it was last made, published or not. */
  local_page: string | null
  old_folder: boolean
}

export type Unreadable = { name: string; path: string; why: string }

export type Plans = { plans: Plan[]; unreadable: Unreadable[]; folders: string[] }

const PHASES = ['grilling', 'awaiting approval', 'building', 'done', 'dropped']
const OPEN_PHASES = ['grilling', 'awaiting approval', 'building']
const KEYS = ['Phase', 'Waiting on', 'Repository', 'Held by', 'Run', 'Page']
const KEY_RE = new RegExp(`^(${KEYS.join('|')}):[ \\t]*(.*?)\\s*$`)
const PHASE_RE = new RegExp(`^(${PHASES.join('|')})(?:\\.(?:\\s+(.*))?)?$`)
const STATE_RE = /^(not started|under way|done)(?:\.(?:\s+(.*))?)?$/
const ITEM_RE = /^- Work item (\d+):\s*(.*?)\s*$/
const FENCE_RE = /^\s*(```|~~~)/
const SESSION_RE = /^[A-Za-z0-9][A-Za-z0-9-]*$/
const AGENTS = ['claude', 'codex', 'antigravity']

function real(path: string): string {
  try {
    return realpathSync(path)
  } catch {
    return path
  }
}

/** The plans home ($CREW_PLANS or ~/.agents/plans), then the old folder unless it is the same one. */
export function plansFolders(env: Record<string, string | undefined> = process.env): string[] {
  const home = env.HOME || homedir()
  const fresh = env.CREW_PLANS ? env.CREW_PLANS.replace(/^~(?=$|\/)/, home) : join(home, '.agents', 'plans')
  const old = join(home, '.claude', 'plans')
  return real(fresh) === real(old) ? [fresh] : [fresh, old]
}

/** The first lines between the "# " title and the first "## " heading outside code fences. */
function firstLines(lines: string[]): Map<string, string> {
  let title = -1
  let end = lines.length
  let fenced = false
  for (let i = 0; i < lines.length; i++) {
    if (FENCE_RE.test(lines[i])) {
      fenced = !fenced
      continue
    }
    if (fenced) continue
    if (title < 0) {
      if (lines[i].startsWith('# ')) title = i
    } else if (lines[i].startsWith('## ')) {
      end = i
      break
    }
  }
  const keys = new Map<string, string>()
  if (title < 0) return keys
  for (let i = title + 1; i < end; i++) {
    const m = KEY_RE.exec(lines[i])
    if (m && !keys.has(m[1])) keys.set(m[1], m[2])
  }
  return keys
}

/** (done, total) from the first "## Progress" section's item lines. */
function counts(lines: string[]): [number, number] {
  let fenced = false
  let start = -1
  let end = lines.length
  for (let i = 0; i < lines.length; i++) {
    if (FENCE_RE.test(lines[i])) fenced = !fenced
    else if (!fenced && lines[i].startsWith('## ')) {
      if (start >= 0) {
        end = i
        break
      }
      if (lines[i].slice(3).trim() === 'Progress') start = i
    }
  }
  let done = 0
  let total = 0
  for (let i = start + 1; start >= 0 && i < end; i++) {
    const m = ITEM_RE.exec(lines[i])
    if (!m) continue
    total++
    if (STATE_RE.exec(m[2])?.[1] === 'done') done++
  }
  return [done, total]
}

function holder(value: string | undefined): [string, string] | null {
  const words = (value ?? '').split(/\s+/).filter(Boolean)
  if (words.length === 1) words.unshift('claude')
  if (words.length !== 2 || !AGENTS.includes(words[0]) || !SESSION_RE.test(words[1])) return null
  return [words[0], words[1]]
}

/** The link a Page line starts with, without the punctuation of the sentence around it. */
export function pageUrl(value: string | undefined): string | null {
  const m = /https?:\/\/[^\s<>]+/.exec(value ?? '')
  if (!m) return null
  let url = m[0]
  const count = (s: string, c: string) => s.split(c).length - 1
  while (url && (`.,;:!?'"`.includes(url.at(-1)!) || (url.at(-1) === ')' && count(url, ')') > count(url, '(')))) {
    url = url.slice(0, -1)
  }
  return url || null
}

/** Whether a Waiting on line's who names Victor, alone or among others. */
function mentionsVictor(who: string): boolean {
  return who.split(/,|&|\+|\s+and\s+/i).some((name) => name.trim().toLowerCase() === 'victor')
}

function planFiles(folder: string): string[] {
  try {
    return readdirSync(folder, { withFileTypes: true })
      .filter((d) => (d.isDirectory() || d.isSymbolicLink()) && existsSync(join(folder, d.name, 'plan.md')))
      .map((d) => join(folder, d.name, 'plan.md'))
      .sort()
  } catch {
    return []
  }
}

/** Every plan under way in the plans folders, and the plan files that cannot be read. Only reads. */
export function readPlans(env: Record<string, string | undefined> = process.env): Plans {
  const folders = plansFolders(env)
  const old = folders.length > 1 ? real(folders[1]) : null
  const plans: Plan[] = []
  const unreadable: Unreadable[] = []
  for (const path of folders.flatMap(planFiles)) {
    const name = basename(dirname(path))
    let text: string
    try {
      // As Python's read_text: strict UTF-8, a BOM kept, universal newlines.
      text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(readFileSync(path)).replace(/\r\n?/g, '\n')
    } catch {
      unreadable.push({ name, path, why: 'cannot be read' })
      continue
    }
    const lines = text.split('\n')
    const keys = firstLines(lines)
    const phase = keys.has('Phase') ? PHASE_RE.exec(keys.get('Phase')!) : null
    if (!phase) {
      unreadable.push({ name, path, why: keys.has('Phase') ? 'Phase line not one of the five' : 'no Phase line' })
      continue
    }
    if (!OPEN_PHASES.includes(phase[1])) continue
    const waiting = keys.get('Waiting on')
    const [who, ...what] = (waiting ?? '').split(':')
    const held = holder(keys.get('Held by'))
    const [done, total] = counts(lines)
    const page = join(dirname(path), 'page.html')
    plans.push({
      name: basename(dirname(real(path))),
      path,
      repository: keys.get('Repository') || null,
      phase: phase[1],
      phase_text: phase[2] ?? '',
      waiting_on: waiting ? { who: who.trim(), what: what.join(':').trim() } : null,
      // A Waiting on line decides alone; without one, a plan awaiting approval waits on Victor.
      waits_on_victor: waiting ? mentionsVictor(who.trim()) : phase[1] === 'awaiting approval',
      items_done: done,
      items_total: total,
      holder_agent: held?.[0] ?? null,
      holder_session: held?.[1] ?? null,
      run: keys.get('Run') || null,
      page: pageUrl(keys.get('Page')),
      local_page: existsSync(page) ? page : null,
      old_folder: old !== null && real(dirname(dirname(path))) === old
    })
  }
  return { plans, unreadable, folders }
}
