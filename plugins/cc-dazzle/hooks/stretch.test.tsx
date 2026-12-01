import type { On, RenderSurface } from 'claude-code'
import { describe, expect, mock, test } from 'claude-code/testing'
import type { Engine } from 'claude-code/testing'

import { grow } from './stretch/grow'
import { GUIDE } from './stretch/guide'
import { THEME as t } from './theme'
import { layout, link, linkAt, tint, widthOf } from './stretch/layout'
import { hideLongForms, newStreamState, paragraphsOf, parse, stretches } from './stretch/parse'

/** A conversation whose prompts already carried the stretchtext guide, as the model's next request reads it. */
const GUIDED = [{ role: 'user' as const, content: [{ type: 'text', text: GUIDE }] }]

const REPLY = [
  'The build fails {{on a stale cache|because the cache key hashes only `package.json`{{, set in one file|, set in `ci/cache.ts`}}}}.',
  'Braces in code stay: `{{a|b}}`.',
  '',
  '{{The fix is one line.|Add the lockfile to the key:',
  '```yaml',
  'key: {{hash}}',
  '```',
  '}}',
].join('\n')

const FULLSCREEN = { columns: 100, rows: 40, isFullscreen: true }
const MAIN_SCREEN = { columns: 100, rows: 40, isFullscreen: false }
const HREF = 'https://cc-dazzle.invalid/'
const FIRST = 'paragraph-0'

const mountReply = ($: Engine, viewport: typeof FULLSCREEN, text = REPLY, surface: 'terminal' | 'desktop' = 'terminal', requestId = 'reply-1') =>
  $.ui.mount({
    plugin: 'cc-dazzle',
    surface,
    component: 'AssistantMessage',
    props: { text, isFirstOfReply: true },
    requestId,
    viewport,
  })
type Mounted = Awaited<ReturnType<typeof mountReply>>

const shown = async (ui: Mounted) => (await ui.find({ type: 'Markdown' }))?.text ?? ''

/** Every Text piece a reply draws, joined: what cc-dazzle's own markdown shows. */
const allText = async (ui: Mounted) => (await ui.findAll({ type: 'Text' })).map(piece => piece.text ?? '').join('')

// Stretchtext is a setting, off by default.
const ON = { options: { stretch: true } }

/** Whether the reply carries the note saying why its stretches are open. */
const hasNote = async (ui: Mounted) => (await ui.findAll({ type: 'Text' })).some(piece => piece.text?.includes('NO_FLICKER') === true)

/** The text a node shows, its children's strings joined. */
const textOf = (node: unknown): string => {
  if (typeof node === 'string' || typeof node === 'number') return String(node)
  if (Array.isArray(node)) return node.map(textOf).join('')
  if (typeof node === 'object' && node !== null && 'children' in node) return textOf(node.children)
  return ''
}

/** The rows a paragraph's Client draws, as plain text, with the two-cell gutter in front. */
const gutteredRowsOf = async (ui: Mounted, key = FIRST): Promise<string[]> => {
  const tree = await ui.drawn({ in: key })
  const children: unknown = 'children' in tree ? tree.children : []
  return (Array.isArray(children) ? children.flat(Infinity) : [children]).map(textOf)
}
const GUTTER = 2
/** The rows a paragraph's Client draws, as plain text, without the gutter. */
const rowsOf = async (ui: Mounted, key = FIRST): Promise<string[]> => (await gutteredRowsOf(ui, key)).map(row => row.slice(GUTTER))
const textIn = async (ui: Mounted, key = FIRST) => (await rowsOf(ui, key)).join('\n')

/** Presses `phrase` where the Client drew it, as a mouse does: down, then up. The last one when `last`. */
const pressOn = async (ui: Mounted, phrase: string, { key = FIRST, last = false } = {}) => {
  const rows = await rowsOf(ui, key)
  const y = last ? rows.findLastIndex(row => row.includes(phrase)) : rows.findIndex(row => row.includes(phrase))
  if (y === -1) throw new Error(`"${phrase}" is not drawn:\n${rows.join('\n')}`)
  const row = rows[y] ?? ''
  const x = GUTTER + widthOf(row.slice(0, last ? row.lastIndexOf(phrase) : row.indexOf(phrase)))
  await ui.pointer({ type: 'down', x, y, button: 'left', in: key })
  await ui.pointer({ type: 'up', x, y, button: 'left', in: key })
}

describe('grow', () => {
  const NELSON = 'Stretchtext, a kind of hypertext, is basically a form of writing closely related to other prose.'
  const plain = (text: string, progress: number, short = 'Stretchtext is a form of writing.') =>
    grow(short, parse(text), progress, () => '')

  test('starts from the short form and ends at the long form', ON, async () => {
    expect(plain(NELSON, 0)).toBe('Stretchtext, is a form of writing')
    expect(plain(NELSON, 1)).toBe(NELSON)
  })

  test('opens every seam at once, keeping the anchors in order', ON, async () => {
    const half = plain(NELSON, 0.5)
    expect(half).toMatch(/^Stretchtext, a .*is .*a form of writing closely/)
    expect(half.split(/\s+/).every(word => NELSON.includes(word))).toBe(true)
    expect(half.length).toBeGreaterThan(plain(NELSON, 0).length)
    expect(half.length).toBeLessThan(NELSON.length)
  })

  test('grows to the left of an anchor and to the right of the last', ON, async () => {
    expect(grow('cache', parse('the stale cache'), 0.5, () => '')).toBe('stale cache')
    expect(grow('cache', parse('cache of old modules'), 0.5, () => '')).toBe('cache of ')
  })

  test('a nested stretch holding the short words anchors them, and a later repeat does not', ON, async () => {
    const long = parse('wraps values, plus {{a way to chain|two operations, a way to chain}} functions. You have to try it.')
    const shown = grow('wraps values, plus a way to chain functions.', long, 0, nested => `[${nested.short}]`)
    expect(shown).toBe('wraps values, plus [a way to chain] functions.')
  })

  test('punctuation standing after an anchor stays with it', ON, async () => {
    const long = parse('In short, it returns {{a value|a value, wrapped}} .')
    expect(grow('it returns a value.', long, 0, nested => `[${nested.short}]`)).toBe('it returns [a value] .')
  })

  test('a long form without the short words arrives in reading order', ON, async () => {
    expect(grow('x', parse('one two three four'), 0.5, () => '')).toBe('one two ')
  })
})

describe('streaming', () => {
  test('shows each stretch as its short form, across flushes, and drops lines of hidden depth', ON, async () => {
    const state = newStreamState()
    expect(hideLongForms('The build fails {{on a stale cache|because the cache key', state)).toBe('The build fails on a stale cache')
    expect(hideLongForms('hashes only `package.json`.\nStill hidden.\n}}, written {{x|y}} there.\n\nNext `{{a|b}}` line.', state)).toBe(', written x there.\n\nNext `{{a|b}}` line.')
    expect(hideLongForms('}} done.', { ...newStreamState(), open: [{ isLong: true }] })).toBe(' done.')
  })

  for (const surfaces of [['terminal'], ['terminal', 'mobile'], ['terminal', 'vscode']] satisfies RenderSurface[][]) {
    test(`the display of a streaming reply never shows the markup with ${surfaces.join(' and ')} attached`, ON, async ($, on) => {
      on('classic.MessageDisplay', () => ({}))
      on('session.surfaces', () => ({ value: surfaces }))
      const flush = (index: number, delta: string, final = false) =>
        $.classic.MessageDisplay({ turn_id: 't', message_id: 'm', index, final, delta })
      expect((await flush(0, 'A monad is {{a wrapper|a wrapper, like')).displayContent).toBe('A monad is a wrapper')
      expect((await flush(1, 'Maybe or List,}} with two operations.', true)).displayContent).toBe(' with two operations.')
    })
  }

  test('teamPlan leaves the streaming filter out', { options: { stretch: true, teamPlan: true } }, async ($, on) => {
    on('classic.MessageDisplay', () => ({}))
    on('session.surfaces', () => ({ value: ['terminal'] }))
    const r = await $.classic.MessageDisplay({ turn_id: 't', message_id: 'm', index: 0, final: true, delta: 'A monad is {{a wrapper|a wrapper, like}}' })
    expect(r.displayContent).toBeUndefined()
  })

  test('a message keeps the filter it started with when the desktop attaches or leaves midway', ON, async ($, on) => {
    let surfaces: RenderSurface[] = ['terminal']
    on('classic.MessageDisplay', () => ({}))
    on('session.surfaces', () => ({ value: surfaces }))
    const flush = (message: string, index: number, delta: string, final = false) =>
      $.classic.MessageDisplay({ turn_id: 't', message_id: message, index, final, delta })
    expect((await flush('m1', 0, 'A monad is {{a wrapper|a wrapper, like')).displayContent).toBe('A monad is a wrapper')
    surfaces = ['terminal', 'desktop']
    expect((await flush('m1', 1, 'Maybe or List,}} with two operations.', true)).displayContent).toBe(' with two operations.')

    expect((await flush('m2', 0, 'A monad is {{a wrapper|a wrapper, like')).displayContent).toBeUndefined()
    surfaces = ['terminal']
    expect((await flush('m2', 1, 'Maybe or List,}} with two operations.', true)).displayContent).toBeUndefined()
  })

  test('flushes of one message that run at once are filtered in order', ON, async ($, on) => {
    on('classic.MessageDisplay', () => ({}))
    on('session.surfaces', () => ({ value: ['terminal'] }))
    const flush = (index: number, delta: string, final = false) =>
      $.classic.MessageDisplay({ turn_id: 't', message_id: 'm', index, final, delta })
    const [opening, last] = await Promise.all([flush(0, 'A monad is {{a wrapper|a wrapper, like\n'), flush(1, 'Maybe or List,}} with two operations.', true)])
    expect(opening.displayContent).toBe('A monad is a wrapper\n')
    expect(last.displayContent).toBe(' with two operations.')
  })
})

describe('parse', () => {
  test('keys nested stretches by their short forms and leaves braces in code as text', ON, async () => {
    const found = stretches(parse(REPLY))
    expect(found.map(s => [s.key, s.short])).toEqual([
      ['on a stale cache', 'on a stale cache'],
      ['on a stale cache › , set in one file', ', set in one file'],
      ['The fix is one line.', 'The fix is one line.'],
    ])
    expect(JSON.stringify(found[2]?.long)).toContain('key: {{hash}}')
    expect(stretches(parse('{{a|1}} {{a|2}}')).map(s => s.key)).toEqual(['a', 'a~2'])
  })

  test('a stretch still streaming is not closed, and one with no long form opens nothing', ON, async () => {
    const [, partial] = parse('Lead {{partial|long so far')
    expect(typeof partial !== 'string' && partial).toMatchObject({ short: 'partial', isClosed: false })
    const [, plain] = parse('Lead {{plain}} end')
    expect(typeof plain !== 'string' && plain).toMatchObject({ short: 'plain', long: undefined, isClosed: true })
  })
})

describe('layout', () => {
  test('wraps words to the width and keeps a pressable phrase findable by its cells', ON, async () => {
    const rows = layout(`one two three ${link('open', 'k', 'four five')} six`, 12)
    expect(rows.map(row => row.map(run => run.text).join(''))).toEqual(['one two', 'three four', 'five six'])
    expect(linkAt(rows, 6, 1)).toEqual({ action: 'open', key: 'k' })
    expect(linkAt(rows, 0, 1)).toBeUndefined()
    expect(linkAt(rows, 0, 2)).toEqual({ action: 'open', key: 'k' })
  })

  test('a press a cell beside a one-cell closer lands on it', ON, async () => {
    const rows = layout(`done ${link('close', 'k', '«')}`, 40)
    expect(linkAt(rows, 5, 0)).toEqual({ action: 'close', key: 'k' })
    expect(linkAt(rows, 6, 0)).toEqual({ action: 'close', key: 'k' })
    expect(linkAt(rows, 4, 0)).toEqual({ action: 'close', key: 'k' })
  })

  test('draws bold, code and list items, and keeps a fenced block as written', ON, async () => {
    const rows = layout(['- **bold** and `code`', '```', 'let x = {{y}}', '```'].join('\n'), 40)
    expect(rows[0]?.map(run => [run.text, run.bold === true, run.code === true])).toEqual([
      ['• ', false, false],
      ['bold', true, false],
      [' and ', false, false],
      ['code', false, true],
    ])
    expect(rows[1]?.map(run => run.text).join('')).toBe('  let x = {{y}}')
  })

  test('marks numbers and paths as cc-dazzle does, and draws H1 over a heavy rule', ON, async () => {
    const runs = layout('Run 20 jobs in ./ci/cache.ts now', 60)[0] ?? []
    expect(runs.filter(run => run.kind).map(run => [run.text, run.kind])).toEqual([['20', 'number'], ['./ci/cache.ts', 'path']])
    const heading = layout('# Fix', 60)
    expect(heading[0]?.[0]).toMatchObject({ text: 'Fix', bold: true, color: t.heading })
    expect(heading[1]?.[0]).toMatchObject({ text: '━━━', color: t.heading })
  })

  test('a code span or a link label tinted word by word draws whole, and the tint ends where its words do', ON, async () => {
    const added = (word: string) => tint('#d3bdff', word)
    const text = `${added('Run')} ${added('`claude')} ${added('plugin')} install\` and ${added('[the')} ${added('docs')} page](https://x.invalid/a) now`
    const runs = layout(text, 80)[0] ?? []
    expect(runs.map(run => run.text).join('')).toBe('Run claude plugin install and the docs page now')
    expect(runs.filter(run => run.code).map(run => run.text)).toEqual(['claude plugin install'])
    expect(runs.filter(run => run.href).map(run => [run.text, run.tint, run.href])).toEqual([
      ['the docs ', '#d3bdff', 'https://x.invalid/a'],
      ['page', undefined, 'https://x.invalid/a'],
    ])
    expect(runs.find(run => run.text.includes('and'))?.tint).toBeUndefined()
  })

  test('counts wide characters as two cells', ON, async () => {
    expect(widthOf('漢字ab')).toBe(6)
    expect(layout('漢字漢字 漢字', 8).map(row => row.map(run => run.text).join(''))).toEqual(['漢字漢字', '漢字'])
  })
})

describe('paragraphs', () => {
  test('cuts at blank lines outside stretches and fences, and keeps plain neighbours together', ON, async () => {
    const text = ['Plain one.', '', 'Plain two.', '', 'With {{a|a long', '', 'form}}.', '', '```', '', '```', 'After.'].join('\n')
    expect(paragraphsOf(text)).toEqual([
      { text: 'Plain one.\n\nPlain two.', hasStretch: false },
      { text: 'With {{a|a long\n\nform}}.', hasStretch: true },
      { text: '```\n\n```\nAfter.', hasStretch: false },
    ])
  })
})

test('a press grows a stretch in place, nested ones too, and « shrinks it back', ON, async $ => {
  const ui = await mountReply($, FULLSCREEN)
  expect(await textIn(ui)).toBe('The build fails on a stale cache.\nBraces in code stay: {{a|b}}.')
  expect(await textIn(ui, 'paragraph-1')).toBe('The fix is one line.')
  expect((await gutteredRowsOf(ui))[0]).toMatch(/^● /)
  // A pressable phrase is underlined; code beside it is not.
  const pieces = await ui.findAll({ type: 'Text', in: FIRST })
  expect(pieces.find(piece => piece.text === 'on a stale cache')?.props).toMatchObject({ underline: true })
  expect(pieces.find(piece => piece.text === '{{a|b}}')?.props).toMatchObject({ color: t.inlineCode })
  expect(pieces.find(piece => piece.text === '{{a|b}}')?.props).not.toHaveProperty('underline')

  await pressOn(ui, 'on a stale cache')
  // The first frames show the short form's words, not the whole long form.
  expect(await textIn(ui)).not.toContain('hashes only')
  await ui.advance(300)
  expect(await textIn(ui)).not.toContain('because the cache key hashes only package.json')
  await ui.advance(2000)
  expect(await textIn(ui)).toContain('because the cache key hashes only package.json, set in one file «.')

  await pressOn(ui, ', set in one file')
  await ui.advance(2000)
  expect(await textIn(ui)).toContain(', set in ci/cache.ts « «.')

  await pressOn(ui, '«', { last: true })
  await ui.advance(300)
  expect(await textIn(ui)).not.toContain('«')
  expect(await textIn(ui)).not.toContain('on a stale cache')
  await ui.advance(2000)
  expect(await textIn(ui)).toBe('The build fails on a stale cache.\nBraces in code stay: {{a|b}}.')

  // Shrinking the outer stretch closed the one inside it too.
  await pressOn(ui, 'on a stale cache')
  await ui.advance(2000)
  expect(await textIn(ui)).toContain(', set in one file «.')
  await ui.unmount()
})

test('what the reader opened survives the reply being drawn again', ON, async $ => {
  const first = await mountReply($, FULLSCREEN)
  await pressOn(first, 'The fix is one line.', { key: 'paragraph-1' })
  await first.advance(2000)
  await first.unmount()

  const again = await mountReply($, FULLSCREEN)
  expect(await textIn(again, 'paragraph-1')).toContain('Add the lockfile to the key:')
  expect(await textIn(again, 'paragraph-1')).toContain('  key: {{hash}}')
  expect(await textIn(again)).toContain('on a stale cache.')
  await again.unmount()
})

test('in the terminal, a « after a rule or a code fence goes on its own line and stays pressable', ON, async $ => {
  const text = ['{{Status.|---', '', '- [x] Done', '', '---}}', '', 'Then {{the fix|the fix:', '```', 'key: 1', '```', '}}'].join('\n')
  const ui = await mountReply($, FULLSCREEN, text)
  await pressOn(ui, 'Status.')
  await pressOn(ui, 'the fix', { key: 'paragraph-1' })
  await ui.advance(2000)
  const rows = await rowsOf(ui)
  expect(rows.at(-2)).toMatch(/^─+$/)
  expect(rows.at(-1)).toBe('«')
  expect((await rowsOf(ui, 'paragraph-1')).slice(-2)).toEqual(['  key: 1', '«'])
  await pressOn(ui, '«', { last: true })
  await ui.advance(2000)
  expect(await textIn(ui)).toBe('Status.')
  await ui.unmount()
})

test('the rows holding the newest added words get a grey gutter bar, the words keep their colour, and the bar goes once another opens or the reader writes again', ON, async ($, on) => {
    mock.clock(on, { now: 0 })
    mock.env(on, {})
  const text = 'Intro.\n\nOne {{cat|cat, black,}} here.\nTwo {{dog|dog, brown,}} there.'
  on('session.messages', (_, e) => (e.as === 'api' ? { value: GUIDED } : { value: [{ role: 'assistant', text, toolUses: [] }] }))
  on('prompt.submit', (_, e) => ({ text: e.text, context: e.context }))
  const ui = await mountReply($, FULLSCREEN, text)
  const key = 'paragraph-1'
  const pieces = async () => ui.findAll({ type: 'Text', in: key })
  const marks = async () => (await gutteredRowsOf(ui, key)).map(row => row.slice(0, GUTTER))
  await pressOn(ui, 'cat', { key })
  await ui.advance(2000)
  expect(await textIn(ui, key)).toBe('One cat, black, « here.\nTwo dog there.')
  expect(await marks()).toEqual(['▎ ', '  '])
  expect((await pieces()).find(piece => piece.text?.trim() === 'black,')?.props.color).toBeUndefined()
  expect((await pieces()).find(piece => piece.text === '«')?.props).toMatchObject({ color: t.bullet, underline: true })

  await pressOn(ui, 'dog', { key })
  await ui.advance(2000)
  expect(await marks()).toEqual(['  ', '▎ '])

  await $.prompt.submit({ text: 'ok', wait: false, origin: { kind: 'composer' } })
  expect(await marks()).toEqual(['  ', '  '])
  await ui.unmount()
})

test('a short form written over several lines is drawn open in the terminal too', ON, async $ => {
  const ui = await mountReply($, FULLSCREEN, ['Two steps: {{- one', '- two|- one, first', '- two, second}}'].join('\n'))
  expect(await textIn(ui)).toBe('Two steps: - one, first\n• two, second')
  await ui.unmount()
})

test('on the main screen, every stretch is drawn open, and the first such reply says why', ON, async $ => {
  const ui = await mountReply($, MAIN_SCREEN)
  expect(await allText(ui)).toContain(', set in ci/cache.ts')
  expect(await allText(ui)).toContain('key: {{hash}}')
  expect(await ui.find({ type: 'Client' })).toBeUndefined()
  expect(await hasNote(ui)).toBe(true)
  await ui.unmount()

  const later = await mountReply($, MAIN_SCREEN, REPLY, 'terminal', 'reply-2')
  expect(await hasNote(later)).toBe(false)
  await later.unmount()
  // Drawn again, the first reply keeps it.
  const again = await mountReply($, MAIN_SCREEN)
  expect(await hasNote(again)).toBe(true)
  await again.unmount()
})

test('in fullscreen or the phone app, no reply says why stretches are open', ON, async $ => {
  const ui = await mountReply($, FULLSCREEN)
  expect(await hasNote(ui)).toBe(false)
  await ui.unmount()
  // The phone app also reports it is not fullscreen, and has no /tui to run.
  const phone = await $.ui.mount({
    plugin: 'cc-dazzle',
    surface: 'mobile',
    component: 'AssistantMessage',
    props: { text: REPLY, isFirstOfReply: true },
    requestId: 'reply-1',
    viewport: MAIN_SCREEN,
  })
  expect((await phone.findAll({ type: 'Text' })).some(piece => piece.text?.includes('NO_FLICKER') === true)).toBe(false)
  await phone.unmount()
})

describe('desktop app', () => {
  // A link names its stretch by its place among the reply's stretches.
  const linkTo = (action: 'open' | 'close', key: string, text = REPLY) =>
    `${HREF}${action}/${stretches(parse(text)).findIndex(stretch => stretch.key === key)}`
  const OUTER = 'on a stale cache'
  const INNER = `${OUTER} › , set in one file`

  test('a stretch is a link that grows in place, and « shrinks it with what it holds', ON, async $ => {
    const ui = await mountReply($, FULLSCREEN, REPLY, 'desktop')
    const press = (action: 'open' | 'close', key: string) => ui.press({ key: 'stretch', link: { href: linkTo(action, key) } })
    expect(await ui.find({ type: 'Client' })).toBeUndefined()
    expect(await shown(ui)).toContain(`The build fails [on a stale cache](${linkTo('open', OUTER)}).`)
    expect(await shown(ui)).not.toContain('`package.json`')

    await press('open', OUTER)
    expect(await shown(ui)).toContain(
      `The build fails because the cache key hashes only \`package.json\`[, set in one file](${linkTo('open', INNER)}) [«](${linkTo('close', OUTER)}).`,
    )
    await press('open', INNER)
    expect(await shown(ui)).toContain(', set in `ci/cache.ts`')

    await press('close', OUTER)
    expect(await shown(ui)).toContain(`The build fails [on a stale cache](${linkTo('open', OUTER)}).`)
    await press('open', OUTER)
    expect(await shown(ui)).not.toContain('ci/cache.ts')
    // Code keeps its braces, and a stretch holding a fence opens to it whole.
    expect(await shown(ui)).toContain('Braces in code stay: `{{a|b}}`.')
    await press('open', 'The fix is one line.')
    expect(await shown(ui)).toContain('key: {{hash}}')
    await ui.unmount()
  })

  test('a short form written over several lines is drawn open, as a link cannot span them', ON, async $ => {
    const list = ['{{- Admin: https://admin.example.com', '- `example.com` is a test address.|}}'].join('\n')
    const listed = ['{{- one', '- two|- one, first', '- two, second}}'].join('\n')
    const ui = await mountReply($, FULLSCREEN, `${list}\n\n${listed}`, 'desktop')
    expect(await shown(ui)).toBe(['- Admin: https://admin.example.com', '- `example.com` is a test address.', '', '- one, first', '- two, second'].join('\n'))
    await ui.unmount()
  })

  test('a short form with brackets, a link, code or hundreds of characters still opens', ON, async $ => {
    const long = '缓存'.repeat(150)
    const text = [
      'Steps: {{1) install|1) install the plugin}}.',
      'Cause: {{`arr[0]` is empty|`arr[0]` is empty when the list is}}.',
      'Read {{the [guide](https://example.com/g)|the [guide](https://example.com/g), part two}}.',
      `Note: {{${long}|${long}, and more}}.`,
    ].join('\n\n')
    const ui = await mountReply($, FULLSCREEN, text, 'desktop')
    const drawn = await shown(ui)
    expect(drawn).toContain(`[1) install](${linkTo('open', '1) install', text)})`)
    expect(drawn).toContain(`[\`arr[0]\` is empty](${linkTo('open', '`arr[0]` is empty', text)})`)
    expect(drawn).toContain(`[the guide (https://example.com/g)](${linkTo('open', 'the [guide](https://example.com/g)', text)})`)
    for (const key of ['1) install', '`arr[0]` is empty', long]) {
      await ui.press({ key: 'stretch', link: { href: linkTo('open', key, text) } })
    }
    expect(await shown(ui)).toContain('1) install the plugin [«]')
    expect(await shown(ui)).toContain('`arr[0]` is empty when the list is [«]')
    expect(await shown(ui)).toContain(`${long}, and more [«]`)
    await ui.unmount()
  })

  test('a « after a rule or a code fence goes on its own line', ON, async $ => {
    const text = ['{{Status.|---', '', '- [x] Done', '', '---}}', '', 'Then {{the fix|the fix:', '```', 'key: {{hash}}', '```', '}}'].join('\n')
    const ui = await mountReply($, FULLSCREEN, text, 'desktop')
    await ui.press({ key: 'stretch', link: { href: linkTo('open', 'Status.', text) } })
    await ui.press({ key: 'stretch', link: { href: linkTo('open', 'the fix', text) } })
    expect(await shown(ui)).toContain(`- [x] Done\n\n---\n\n[«](${linkTo('close', 'Status.', text)})`)
    expect(await shown(ui)).toContain(`key: {{hash}}\n\`\`\`\n\n[«](${linkTo('close', 'the fix', text)})`)
    await ui.unmount()
  })

  test('a short form over several lines is neither opened nor unopened in the next note', ON, async ($, on) => {
    mock.clock(on, { now: 0 })
    mock.env(on, {})
    const text = ['Two steps: {{- one', '- two|- one, first', '- two, second}}', '', 'Then {{a stretch|a stretch, longer}}.'].join('\n')
    on('session.messages', (_, e) => (e.as === 'api' ? { value: GUIDED } : {
      value: [
        { role: 'user', text: 'how?', toolUses: [] },
        { role: 'assistant', text, toolUses: [] },
      ],
    }))
    let context: readonly string[] | undefined
    on('prompt.submit', ($, e) => {
      context = e.context
      return { text: e.text, context: e.context }
    })

    const ui = await mountReply($, FULLSCREEN, text, 'desktop')
    await ui.press({ key: 'stretch', link: { href: linkTo('open', 'a stretch', text) } })
    await $.prompt.submit({ text: 'ok', wait: false, origin: { kind: 'composer' } })
    expect(context).toEqual(['Stretchtext: since your last reply the reader opened "a stretch".'])
    await ui.unmount()
  })

  test('what the reader opened is told to the model with the next prompt', ON, async ($, on) => {
    mock.clock(on, { now: 0 })
    mock.env(on, {})
    on('session.messages', (_, e) => (e.as === 'api' ? { value: GUIDED } : {
      value: [
        { role: 'user', text: 'why does CI fail?', toolUses: [] },
        { role: 'assistant', text: REPLY, toolUses: [] },
      ],
    }))
    let context: readonly string[] | undefined
    on('prompt.submit', ($, e) => {
      context = e.context
      return { text: e.text, context: e.context }
    })

    const ui = await mountReply($, FULLSCREEN, REPLY, 'desktop')
    await ui.press({ key: 'stretch', link: { href: linkTo('open', OUTER) } })
    await $.prompt.submit({ text: 'ok', wait: false, origin: { kind: 'composer' } })
    expect(context).toEqual([
      'Stretchtext: since your last reply the reader opened "on a stale cache". They did not open ", set in one file", "The fix is one line.".',
    ])
    await ui.unmount()
  })

  for (const surfaces of [['desktop'], ['terminal', 'desktop']] satisfies RenderSurface[][]) {
    test(`a reply streaming with ${surfaces.join(' and ')} attached keeps its markup, which the desktop's links are made from`, ON, async ($, on) => {
      on('classic.MessageDisplay', () => ({}))
      on('session.surfaces', () => ({ value: surfaces }))
      const flush = await $.classic.MessageDisplay({ turn_id: 't', message_id: 'm', index: 0, final: true, delta: 'A monad is {{a wrapper|a wrapper.}}' })
      expect(flush.displayContent).toBeUndefined()
    })
  }
})

test('paragraphs without a stretch stay with cc-dazzle\'s own markdown', ON, async $ => {
  const ui = await mountReply($, FULLSCREEN, ['Intro with `code`.', '', 'Then {{a stretch|a stretch, longer}}.'].join('\n'))
  expect(await allText(ui)).toContain('Intro with code.')
  expect(await textIn(ui, 'paragraph-1')).toBe('Then a stretch.')
  await ui.unmount()
})

test('a stretch still streaming shows its short form and none of its markup', ON, async $ => {
  const ui = await mountReply($, FULLSCREEN, 'Still streaming {{a stretch|its long form so f')
  expect(await textIn(ui)).toBe('Still streaming a stretch')
  await ui.unmount()
})

test('the guide rides on a prompt while the conversation does not hold it', ON, async ($, on) => {
  mock.clock(on, { now: 0 })
  mock.env(on, {})
  let api: typeof GUIDED = []
  on('session.messages', (_, e) => ({ value: e.as === 'api' ? api : [] }))
  let context: readonly string[] | undefined
  on('prompt.submit', ($, e) => {
    context = e.context
    return { text: e.text, context: e.context }
  })

  await $.prompt.submit({ text: 'hi', wait: false, origin: { kind: 'composer' } })
  expect(context).toEqual([GUIDE])
  api = [{ role: 'user', content: [{ type: 'text', text: `<system-reminder>\n${GUIDE}\n</system-reminder>` }] }]
  await $.prompt.submit({ text: 'and?', wait: false, origin: { kind: 'composer' } })
  expect(context ?? []).toEqual([])
  // A compaction leaves its summary in place of the prompts that carried the guide.
  api = [{ role: 'user', content: [{ type: 'text', text: 'This session is being continued from a previous conversation.' }] }]
  await $.prompt.submit({ text: 'more', wait: false, origin: { kind: 'composer' } })
  expect(context).toEqual([GUIDE])
})

test('the next prompt tells the model which stretches were opened and which not', ON, async ($, on) => {
    mock.clock(on, { now: 0 })
    mock.env(on, {})
  on('session.messages', (_, e) => (e.as === 'api' ? { value: GUIDED } : {
    value: [
      { role: 'user', text: 'why does CI fail?', toolUses: [] },
      { role: 'assistant', text: REPLY, toolUses: [] },
    ],
  }))
  let context: readonly string[] | undefined
  on('prompt.submit', ($, e) => {
    context = e.context
    return { text: e.text, context: e.context }
  })

  const ui = await mountReply($, FULLSCREEN)
  await pressOn(ui, 'on a stale cache')
  await $.prompt.submit({ text: 'ok', wait: false, origin: { kind: 'composer' } })
  expect(context).toEqual([
    'Stretchtext: since your last reply the reader opened "on a stale cache". They did not open ", set in one file", "The fix is one line.".',
  ])

  await $.prompt.submit({ text: 'and?', wait: false, origin: { kind: 'composer' } })
  expect(context).toEqual([
    'Stretchtext: no click on a stretch of your last reply was recorded. The reader may have read only the short forms; where clicks do not reach the plugin (the classic renderer, apps other than the terminal and the Claude desktop app), every stretch was drawn open.',
  ])
  await ui.unmount()
})

test('a finished reply handed over with its long forms filtered out still draws its stretches', ON, async ($, on) => {
  on('classic.MessageDisplay', () => ({}))
  on('session.surfaces', () => ({ value: ['terminal'] }))
  const text = 'A monad is {{a wrapper|a wrapper, like Maybe}} with two operations.'
  const flush = await $.classic.MessageDisplay({ turn_id: 't', message_id: 'm', index: 0, final: true, delta: text })
  expect(flush.displayContent).toBe('A monad is a wrapper with two operations.')
  const ui = await mountReply($, FULLSCREEN, flush.displayContent)
  await pressOn(ui, 'a wrapper')
  await ui.advance(2000)
  expect(await textIn(ui)).toBe('A monad is a wrapper, like Maybe « with two operations.')
  await ui.unmount()
})

test('a reply streamed before the module loaded is found among the session messages', ON, async ($, on) => {
  const text = 'Old reply with {{a stretch|a stretch, longer}}.'
  on('session.messages', (_, e) => (e.as === 'api' ? { value: GUIDED } : { value: [{ role: 'assistant', text, toolUses: [] }] }))
  const ui = await mountReply($, FULLSCREEN, 'Old reply with a stretch.')
  expect(await textIn(ui)).toBe('Old reply with a stretch.')
  await pressOn(ui, 'a stretch')
  await ui.advance(2000)
  expect(await textIn(ui)).toBe('Old reply with a stretch, longer «.')
  await ui.unmount()
})

describe('setting off', () => {
  test('a reply with markup draws every stretch open and no Client', async $ => {
    const ui = await mountReply($, FULLSCREEN)
    expect(await ui.find({ type: 'Client' })).toBeUndefined()
    expect(await allText(ui)).toContain(', set in ci/cache.ts')
    expect(await allText(ui)).not.toContain('{{on a stale cache')
    await ui.unmount()
  })

  test('a streaming reply keeps its text and the prompt gets no note', async ($, on) => {
    mock.clock(on, { now: 0 })
    mock.env(on, {})
    on('classic.MessageDisplay', () => ({}))
    on('session.messages', (_, e) => (e.as === 'api' ? { value: GUIDED } : { value: [{ role: 'assistant', text: REPLY, toolUses: [] }] }))
    let context: readonly string[] | undefined
    on('prompt.submit', ($, e) => {
      context = e.context
      return { text: e.text, context: e.context }
    })

    const flush = await $.classic.MessageDisplay({ turn_id: 't', message_id: 'm', index: 0, final: true, delta: 'A monad is {{a wrapper|a wrapper.}}' })
    expect(flush.displayContent).toBeUndefined()
    await $.prompt.submit({ text: 'ok', wait: false, origin: { kind: 'composer' } })
    expect(context ?? []).toEqual([])
  })

  test('turned off after the guide went out, the next prompt retracts it once', async ($, on) => {
    mock.clock(on, { now: 0 })
    mock.env(on, {})
    // What an earlier prompt stored while the setting was on, and what the mod writes over it.
    let guided = { value: true, version: 1 }
    on('state.get', (_, e, next) => (e.key === 'stretchGuided' ? { value: guided } : next(e)))
    on('state.set', (_, e, next) => {
      if (e.key !== 'stretchGuided') return next(e)
      guided = { value: e.value === true, version: guided.version + 1 }
      return { value: { isSet: true, version: guided.version } }
    })
    let context: readonly string[] | undefined
    on('prompt.submit', ($, e) => {
      context = e.context
      return { text: e.text, context: e.context }
    })

    await $.prompt.submit({ text: 'ok', wait: false, origin: { kind: 'composer' } })
    expect(context).toEqual(['Stretchtext replies are off now: write plain replies, with no `{{short|long}}` stretches.'])
    await $.prompt.submit({ text: 'and?', wait: false, origin: { kind: 'composer' } })
    expect(context ?? []).toEqual([])
  })
})
