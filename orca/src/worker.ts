// Answers the panel from the plan files, which it only reads: plans.py alone writes them.
import { execFile } from 'node:child_process'
import { createHash } from 'node:crypto'
import { existsSync, watch, type FSWatcher } from 'node:fs'
import type { OrcaWorkerApi } from 'orca/worker'
import { readPlans } from './plans.ts'
import type { Snapshot } from './protocol.ts'

const SETTLE_MS = 150

const watchers = new Map<string, FSWatcher>()
let settle: ReturnType<typeof setTimeout> | undefined
let last = ''

function snapshot(): Snapshot {
  const plans = readPlans()
  last = createHash('sha1').update(JSON.stringify(plans)).digest('hex')
  return { ...plans, stamp: last }
}

/** Watches each plans folder that exists and is not watched yet: the folders, not the files,
 * since plans.py saves by putting a new file in the old one's place. */
function watchFolders(orca: OrcaWorkerApi, folders: string[]): void {
  for (const folder of folders) {
    if (watchers.has(folder) || !existsSync(folder)) continue
    try {
      const watcher = watch(folder, { recursive: true }, () => {
        clearTimeout(settle)
        settle = setTimeout(() => {
          const before = last
          const now = snapshot()
          if (now.stamp !== before) orca.panels.post('plans.changed', now)
        }, SETTLE_MS)
      })
      watcher.on('error', () => {
        watcher.close()
        watchers.delete(folder)
      })
      watchers.set(folder, watcher)
    } catch {
      // Read again on the panel's next plans.read.
    }
  }
}

function openFile(path: string): Promise<void> {
  const [command, args] =
    process.platform === 'darwin'
      ? ['open', [path]]
      : process.platform === 'win32'
        ? ['cmd', ['/c', 'start', '', path]]
        : ['xdg-open', [path]]
  return new Promise((resolve, reject) => execFile(command, args, (error) => (error ? reject(error) : resolve())))
}

export default function activate(orca: OrcaWorkerApi): void {
  // Nothing is read or watched before a panel asks, so `orca plugin check` never reaches the real plans.
  orca.panels.handle('plans.read', () => {
    const now = snapshot()
    watchFolders(orca, now.folders)
    return now
  })

  orca.panels.handle('plans.openPage', async ({ name }) => {
    // The path comes from the plan files, never from the panel.
    const plan = readPlans().plans.find((p) => p.name === name)
    if (!plan) return { opened: false, reason: `no plan under way is named ${name}` }
    if (!plan.local_page) return { opened: false, reason: `${name} has no page.html beside its plan file` }
    try {
      await openFile(plan.local_page)
      return { opened: true }
    } catch (error) {
      return { opened: false, reason: error instanceof Error ? error.message : String(error) }
    }
  })
}

export function deactivate(): void {
  clearTimeout(settle)
  for (const watcher of watchers.values()) watcher.close()
  watchers.clear()
}
