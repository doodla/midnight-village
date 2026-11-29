import { expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'

const TOOL = 'mcp__lead-compact__compact_now'
const ROOT = '/repo'
const DATA = '/plugin-data'
const STANDING = 'Owner, 2026-11-20: keep the lobby to one screen.'
const STATE = 'In flight: PR #812 (night screen), helper a1b2 on the vote tally.'

const TRANSCRIPT = [
  { role: 'user' as const, text: 'Start the night screen.', toolUses: [] },
  { role: 'assistant' as const, text: 'Opened PR #812.', toolUses: [] },
]
const SUMMARY = [{ role: 'user' as const, text: 'Summary: PR #812 is open.', toolUses: [] }]

type World = {
  lead: boolean
  tokens: number | undefined
  after: number | undefined
  breaks: boolean
  compactions: (string | undefined)[]
  toasts: string[]
  statuses: (string | undefined)[]
  tools: string[]
  log: string
  logPath: string
  logRefused: boolean
  noData: boolean
}

const world = (on: On, start: Partial<World> = {}) => {
  const w: World = {
    lead: true,
    tokens: 100_000,
    after: 40_000,
    breaks: false,
    compactions: [],
    toasts: [],
    statuses: [],
    tools: [],
    log: '',
    logPath: '',
    logRefused: false,
    noData: false,
    ...start,
  }
  const clock = mock.clock(on, { now: 1_700_000_000_000 })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.cwd', () => ({ value: ROOT }))
  on('session.root', () => ({ value: ROOT }))
  on('fs.exists', (_, e) => ({
    value:
      e.path === `${ROOT}/.claude/lead/state.md` ||
      (w.lead && e.path === `${ROOT}/.claude/lead/on`),
  }))
  on('fs.read', (_, e) => {
    if (e.path.endsWith('.log')) {
      if (w.log === '') {
        throw new Error('ENOENT')
      }

      return { value: w.log }
    }

    return { value: e.path.endsWith('standing.md') ? STANDING : STATE }
  })
  on('process.hookEnv', () => {
    if (w.noData) {
      throw new Error('no data folder')
    }

    return { value: { CLAUDE_PLUGIN_DATA: DATA } }
  })
  on('fs.write', (_, e) => {
    if (w.logRefused && e.path.startsWith(`${DATA}/`)) {
      throw new Error('refused')
    }
    w.log = e.text
    w.logPath = e.path

    return { value: undefined }
  })
  on('fs.stat', () => ({
    value: { kind: 'file', size: 10, mtimeMs: 1_700_000_000_000, isLink: false },
  }))
  on('session.usage', () => ({
    value: { startedAt: 0, context: { tokens: w.tokens, window: 1_000_000 }, rateLimits: [] },
  }))
  on('tool.register', (_, e) => {
    w.tools.push(e.name)

    return { value: { tool: TOOL } }
  })
  on('ui.toast', (_, e) => {
    w.toasts.push(e.text)

    return { value: undefined }
  })
  on('ui.status', (_, e) => {
    w.statuses.push(e.text)

    return { value: undefined }
  })
  on('turn.complete', () => ({ text: '' }))
  on('session.messages', () => ({ value: TRANSCRIPT }))
  on('session.compact', (_, e) => {
    if (w.breaks) {
      throw new Error('summariser unavailable')
    }
    w.compactions.push(e.instructions)
    const before = w.tokens
    w.tokens = undefined

    return { messages: SUMMARY, tokensBefore: before, tokensAfter: w.after }
  })

  return { w, clock }
}

const startAt = (cwd: string) => ({ cwd, surface: null, isInteractive: true })

const AUTO = { options: { auto: true } }

const turn = (id: string, reason: 'answer' | 'aborted' = 'answer') => ({
  answer: 'done',
  durationMs: 1000,
  isAborted: reason === 'aborted',
  turnId: id,
  reason,
})

test('without lead mode it registers nothing, shows nothing and never compacts', async ($, on) => {
  const { w, clock } = world(on, { lead: false, tokens: 900_000 })
  await $.session.start(startAt(ROOT))
  const answered = await $.tool.run({ tool: TOOL, tool_use_id: 't1', keep: 'x' })
  for (const id of ['1', '2', '3', '4']) {
    await $.turn.complete(turn(id))
    await clock.settle()
  }

  expect(answered.result).toBe('Lead mode is off: nothing recorded.')
  expect(w.tools).toEqual([])
  expect(w.statuses).toEqual([])
  expect(w.toasts).toEqual([])
  expect(w.compactions).toEqual([])
})

test('after lead mode is switched off the notes stay but nothing acts', async ($, on) => {
  const { w, clock } = world(on, { tokens: 900_000 })
  await $.session.start(startAt(ROOT))
  w.lead = false
  const answered = await $.tool.run({ tool: TOOL, tool_use_id: 't1', keep: 'x' })
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(answered.result).toBe('Lead mode is off: nothing recorded.')
  expect(w.compactions).toEqual([])
  expect(w.log).toContain('turn end: not lead mode (no .claude/lead/on under /repo')
})

test('compact_now then the turn ending compacts once, after the turn, with the notes and keep', async ($, on) => {
  const { w, clock } = world(on, { tokens: 120_000 })
  await $.session.start(startAt(ROOT))
  const answered = await $.tool.run({ tool: TOOL, tool_use_id: 't1', keep: 'PR #812 stays open.' })
  await $.turn.complete(turn('1'))

  expect(w.compactions).toEqual([])
  await clock.settle()

  expect(answered.result).toContain('compacts when this turn ends')
  expect(w.tools).toEqual(['compact_now'])
  expect(w.compactions.length).toBe(1)
  const told = w.compactions[0] ?? ''
  expect(told).toContain('[lead-compact]')
  expect(told).toContain(STANDING)
  expect(told).toContain(STATE)
  expect(told).toContain('PR #812 stays open.')
  expect(told).toContain('open pull request with its number')
  expect(told).toContain('running helper or agent with its id')
  expect(told).toContain('in his own words')
  expect(told).toContain('file path in the scratchpad')
  expect(w.toasts).toEqual(['Compacted 120k -> 40k tokens'])

  for (const id of ['2', '3', '4', '5']) {
    w.tokens = 60_000
    await $.turn.complete(turn(id))
    await clock.settle()
  }
  expect(w.compactions.length).toBe(1)
})

test('a turn ending over the threshold compacts and one under it does not', AUTO, async ($, on) => {
  const { w, clock } = world(on, { tokens: 290_000 })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.compactions.length).toBe(0)
  expect(w.statuses.at(-1)).toBe('lead 290k / 300k')

  w.tokens = 412_000
  await $.turn.complete(turn('2'))
  expect(w.statuses.at(-1)).toBe('lead 412k / 300k')
  await clock.settle()

  expect(w.compactions.length).toBe(1)
  expect(w.toasts).toEqual(['Compacted 412k -> 40k tokens'])
  expect(w.statuses.at(-1)).toBe('lead 40k / 300k')
})

test('the threshold comes from the plugin option', { options: { threshold: 200_000, auto: true } }, async ($, on) => {
  const { w, clock } = world(on, { tokens: 250_000 })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.compactions.length).toBe(1)
  expect(w.statuses[0]).toBe('lead 250k / 200k')
})

test('an interrupted turn or a subagent turn never compacts', async ($, on) => {
  const { w, clock } = world(on, { tokens: 500_000 })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1', 'aborted'))
  await $.turn.complete({ ...turn('2'), agentId: 'helper-1' })
  await clock.settle()

  expect(w.compactions.length).toBe(0)
})

test('a compaction that leaves it over the threshold does not compact again until it has grown', AUTO, async ($, on) => {
  const { w, clock } = world(on, { tokens: 400_000, after: 320_000 })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()
  expect(w.compactions.length).toBe(1)

  for (const id of ['2', '3', '4', '5', '6', '7']) {
    w.tokens = 360_000
    await $.turn.complete(turn(id))
    await clock.settle()
  }
  expect(w.compactions.length).toBe(1)

  w.tokens = 430_000
  await $.turn.complete(turn('8'))
  await clock.settle()
  expect(w.compactions.length).toBe(2)
})

test('right after a compaction, with no new size yet, nothing compacts', AUTO, async ($, on) => {
  const { w, clock } = world(on, { tokens: 400_000 })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()
  for (const id of ['2', '3', '4', '5']) {
    await $.turn.complete(turn(id))
    await clock.settle()
  }

  expect(w.tokens).toBe(undefined)
  expect(w.compactions.length).toBe(1)
})

test('a failing compaction leaves the conversation and shows one toast, then waits', async ($, on) => {
  const { w, clock } = world(on, { tokens: 450_000, breaks: true })
  await $.session.start(startAt(ROOT))
  const answered = await $.tool.run({ tool: TOOL, tool_use_id: 't1', keep: 'helper a1b2' })
  for (const id of ['1', '2', '3', '4', '5', '6', '7']) {
    await $.turn.complete(turn(id))
    await clock.settle()
  }

  expect(answered.result).toContain('Recorded')
  expect(w.compactions).toEqual([])
  expect(w.toasts.length).toBe(1)
  expect(w.toasts[0]).toContain('left the conversation as it is')
  expect(w.tokens).toBe(450_000)

  w.breaks = false
  for (const id of ['8', '9']) {
    await $.turn.complete(turn(id))
    await clock.settle()
  }
  expect(w.compactions.length).toBe(0)
  await $.turn.complete(turn('10'))
  await clock.settle()
  expect(w.compactions.length).toBe(1)
  expect(w.compactions[0]).toContain('helper a1b2')
})

test('by default it never compacts by itself and logs the size it read', async ($, on) => {
  const { w, clock } = world(on, { tokens: 412_345 })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.compactions).toEqual([])
  expect(w.statuses.at(-1)).toBe('lead 412k / 300k')
  expect(w.log).toContain('load: register ran, session.start cwd=/repo')
  expect(w.log).toContain('tool registered as mcp__lead-compact__compact_now')
  expect(w.log).toContain('turn end: auto off: 412345 >= 300000, would compact')

  w.tokens = 120_000
  await $.turn.complete(turn('2'))
  await clock.settle()
  expect(w.log).toContain('turn end: under threshold: 120000 < 300000')
})

test('compact_now still compacts with auto off', async ($, on) => {
  const { w, clock } = world(on, { tokens: 120_000 })
  await $.session.start(startAt(ROOT))
  await $.tool.run({ tool: TOOL, tool_use_id: 't1', keep: 'x' })
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.compactions.length).toBe(1)
  expect(w.log).toContain('turn end: compacting, compact_now asked')
  expect(w.log).toContain('compacted: 120000 -> 40000')
})

test('a load that never hears session.start finds the lead folder and registers the tool', async ($, on) => {
  const { w, clock } = world(on, { tokens: 350_000 })
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.tools).toEqual(['compact_now'])
  expect(w.statuses.at(-1)).toBe('lead 350k / 300k')
  expect(w.log).toContain('no session.start heard since this load')
  expect(w.log).toContain('turn end: auto off: 350000')
})

test('outside lead mode each turn end says why', async ($, on) => {
  const { w, clock } = world(on, { lead: false })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.log).toContain('load: not lead mode, no tool (no .claude/lead/on under /repo')
  expect(w.log).toContain('turn end: not lead mode')
})

test('it logs in the plugin data folder', async ($, on) => {
  const { w, clock } = world(on)
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.logPath).toBe(`${DATA}/lead-compact.log`)
  expect(w.log).toContain('turn end: under threshold: 100000 < 300000')
})

test('a log it cannot write in the data folder moves beside the mod and says so', async ($, on) => {
  const { w, clock } = world(on, { logRefused: true })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.logPath).toEndWith('/lead-compact.log')
  expect(w.logPath).not.toStartWith(DATA)
  expect(w.log).toContain(`log moved here: ${DATA}/lead-compact.log`)
  expect(w.log).toContain('turn end: under threshold: 100000 < 300000')
})

test('without a data folder it logs beside the mod', async ($, on) => {
  const { w, clock } = world(on, { noData: true })
  await $.session.start(startAt(ROOT))
  await $.turn.complete(turn('1'))
  await clock.settle()

  expect(w.logPath).toEndWith('/lead-compact.log')
  expect(w.logPath).not.toStartWith(DATA)
  expect(w.log).toContain('turn end: under threshold: 100000 < 300000')
})
