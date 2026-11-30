// The panel <-> worker contract, declared once: src/panel.tsx and src/worker.ts both read it.
import type { Plans } from './plans.ts'

/** The plans as read at one moment; stamp changes exactly when what is shown would. */
export type Snapshot = Plans & { stamp: string }

declare module 'orca' {
  interface PluginRequests {
    /** The plans under way now; from then on the worker watches the plans folders. */
    'plans.read': { output: Snapshot }
  }
  interface PluginPanelEvents {
    /** Posted to every open panel when a change in the plans folders changes what they show. */
    'plans.changed': Snapshot
  }
}
