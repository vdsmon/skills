// The panel <-> worker contract, declared once: src/panel.tsx and src/worker.ts both read it.
import type { Plans } from './plans.ts'

/** The plans as read at one moment; stamp changes exactly when what is shown would. */
export type Snapshot = Plans & { stamp: string }

declare module 'orca' {
  interface PluginRequests {
    /** The plans under way now; from then on the worker watches the plans folders. */
    'plans.read': { output: Snapshot }
    /** Opens the page.html beside the named plan's file in the default browser. */
    'plans.openPage': { input: { name: string }; output: { opened: boolean; reason?: string } }
  }
  interface PluginPanelEvents {
    /** Posted to every open panel when a change in the plans folders changes what they show. */
    'plans.changed': Snapshot
  }
}
