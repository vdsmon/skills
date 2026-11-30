// The plans under way, as their files say now: the worker posts each change it sees in the plans folders.
import {
  atom,
  Badge,
  Callout,
  Card,
  EmptyState,
  Heading,
  KeyValue,
  plugin,
  read,
  Row,
  set,
  Skeleton,
  Stack,
  Text,
  type PanelContext,
  type Tone
} from 'orca'
import type { Plan } from './plans.ts'
import type { Snapshot } from './protocol.ts'

// Orca stops an idle worker, and its watch with it; asking again now and then starts it again.
const ASK_AGAIN_MS = 15_000
const PHASE_TONE: Record<string, Tone> = { grilling: 'accent', 'awaiting approval': 'warning', building: 'success' }

const shown = atom<Snapshot | null>(null)
const failure = atom<string | null>(null)

function message(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}

async function refresh(): Promise<void> {
  try {
    set(shown, await plugin.request('plans.read'))
    set(failure, null)
  } catch (error) {
    set(failure, message(error))
  }
}

export function setup(ctx: PanelContext): void {
  ctx.subscriptions.push(
    plugin.on('plans.changed', (next) => {
      set(shown, next)
      set(failure, null)
    })
  )
  const timer = setInterval(() => void refresh(), ASK_AGAIN_MS)
  ctx.signal.addEventListener('abort', () => clearInterval(timer))
  void refresh()
}

function holder(plan: Plan): string {
  if (!plan.holder_session) return 'nobody'
  const id = plan.holder_session
  return `${plan.holder_agent} ${id.length > 12 ? `${id.slice(0, 8)}…` : id}`
}

function PlanCard({ plan }: { plan: Plan }) {
  return (
    <Card title={plan.name} description={plan.phase_text || undefined}>
      <Stack gap="sm">
        <Row gap="xs" wrap>
          <Badge tone={PHASE_TONE[plan.phase] ?? 'neutral'}>{plan.phase}</Badge>
          {plan.waits_on_victor ? <Badge tone="danger">your move</Badge> : null}
          {plan.old_folder ? <Badge>old folder</Badge> : null}
        </Row>
        <KeyValue
          items={[
            {
              label: 'Waiting on',
              value: plan.waiting_on
                ? `${plan.waiting_on.who}${plan.waiting_on.what ? `: ${plan.waiting_on.what}` : ''}`
                : plan.waits_on_victor
                  ? 'Victor: approval'
                  : 'nothing',
              tone: plan.waits_on_victor ? 'danger' : undefined
            },
            { label: 'Held by', value: holder(plan), code: !!plan.holder_session },
            {
              label: 'Work items',
              value: plan.items_total ? `${plan.items_done} of ${plan.items_total} done` : 'none yet'
            },
            { label: 'Page', value: plan.page ?? (plan.local_page ? 'not published' : 'none yet') }
          ]}
        />
      </Stack>
    </Card>
  )
}

export default function Panel() {
  const now = read(shown)
  const error = read(failure)
  return (
    <Stack gap="md">
      <Row justify="between">
        <Heading>Plans under way</Heading>
        {now ? <Badge tone="accent">{String(now.plans.length)}</Badge> : null}
      </Row>
      {error ? (
        <Callout tone="danger" title="The plans could not be read">
          <Text>{error}</Text>
        </Callout>
      ) : null}
      {now === null ? (
        error ? null : <Skeleton lines={3} label="Reading the plans" />
      ) : now.plans.length === 0 ? (
        <EmptyState icon="file-text" title="No plan under way" description={`Plans are read from ${now.folders.join(' and ')}.`} />
      ) : (
        now.plans.map((plan) => <PlanCard key={plan.path} plan={plan} />)
      )}
      {now && now.unreadable.length ? (
        <Callout tone="warning" title="Plan files that cannot be read">
          <Stack gap="xs">
            {now.unreadable.map((u) => (
              <Text key={u.path} size="sm">
                {u.name}: {u.why}
              </Text>
            ))}
          </Stack>
        </Callout>
      ) : null}
    </Stack>
  )
}
