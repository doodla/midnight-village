import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { LeadCompactBook } from '../types'

const TOOL = 'compact_now'
const DEFAULT_THRESHOLD = 300_000
const DEFAULT_AUTO = false
const GAP_TURNS = 3
const MARK = '[lead-compact]'
const LOG_NAME = 'lead-compact.log'
const LOG_LINES = 400
const NOTES = [
  { name: 'standing.md', path: '.claude/lead/standing.md', limit: 6_000 },
  { name: 'state.md', path: '.claude/lead/state.md', limit: 8_000 },
] as const
const SWITCH = '.claude/lead/on'
const KEEP_LIMIT = 1_000

type Dollar = EngineInterface
type Ctx = {
  load: string
  threshold: number
  isAuto: boolean
  startCwd: string
  root: string
  hasStarted: boolean
  isRegistered: boolean
  isBusy: boolean
  isStatusShown: boolean
  hasToastedFailure: boolean
  logPath: string | undefined
  logChain: Promise<void>
}
type Decision = { isGo: boolean; why: string }

const FRESH: LeadCompactBook = { turn: 0, compactedAt: null, pending: null, floor: null }
const book = atom({ plugin: 'lead-compact', key: 'book' } as const, FRESH)

const kilo = (tokens: number | undefined) =>
  tokens === undefined ? '?' : `${Math.round(tokens / 1000)}k`

const messageOf = (error: unknown) =>
  (error instanceof Error ? error.message : String(error)).replace(/\s+/g, ' ').slice(0, 200)

const at = (ctx: Ctx, path: string) => (ctx.root === '' ? path : `${ctx.root}/${path}`)

const thresholdOf = (options: unknown) => {
  const value = (options as { threshold?: unknown } | undefined)?.threshold

  return typeof value === 'number' && Number.isFinite(value) && value >= 50_000
    ? value
    : DEFAULT_THRESHOLD
}

const autoOf = (options: unknown) => {
  const value = (options as { auto?: unknown } | undefined)?.auto

  return typeof value === 'boolean' ? value : DEFAULT_AUTO
}

async function appendLine($: Dollar, path: string, line: string) {
  let old = ''
  try {
    old = await $.fs.read(path)
  } catch {}
  const kept = old.split('\n').filter(l => l !== '').slice(-(LOG_LINES - 1))
  await $.fs.write(path, (kept.length > 0 ? `${kept.join('\n')}\n` : '') + line)
}

async function dataLog($: Dollar) {
  try {
    const folder = (await $.process.hookEnv()).CLAUDE_PLUGIN_DATA

    return folder === undefined || folder === '' ? undefined : `${folder}/${LOG_NAME}`
  } catch {
    return undefined
  }
}

function log($: Dollar, ctx: Ctx, text: string) {
  const line = `${new Date().toISOString()} [${ctx.load}] ${text}\n`
  ctx.logChain = ctx.logChain.then(async () => {
    const fallback = `${$.plugin.root}/${LOG_NAME}`
    ctx.logPath ??= (await dataLog($)) ?? fallback
    try {
      await appendLine($, ctx.logPath, line)
    } catch (error) {
      if (ctx.logPath === fallback) {
        return
      }
      const moved = `${new Date().toISOString()} [${ctx.load}] log moved here: ${ctx.logPath}: ${messageOf(error)}\n`
      ctx.logPath = fallback
      try {
        await appendLine($, fallback, moved)
        await appendLine($, fallback, line)
      } catch {}
    }
  })

  return ctx.logChain
}

async function findRoot($: Dollar, ctx: Ctx) {
  const asked: string[] = []
  const errors: string[] = []
  const add = (path: string | undefined) => {
    if (path !== undefined && path !== '' && !asked.includes(path)) {
      asked.push(path)
    }
  }
  add(ctx.startCwd)
  add(await $.session.cwd().catch(() => undefined))
  add(await $.session.root().catch(() => undefined))
  for (const root of asked) {
    try {
      if (await $.fs.exists(`${root}/${SWITCH}`)) {
        return { root, asked, errors }
      }
    } catch (error) {
      errors.push(`${root}: ${messageOf(error)}`)
    }
  }

  return { root: undefined, asked, errors }
}

async function isLeadOn($: Dollar, ctx: Ctx, why?: string[]) {
  const found = await findRoot($, ctx)
  if (found.root === undefined) {
    why?.push(`no ${SWITCH} under ${found.asked.join(', ')}`, ...found.errors)

    return false
  }
  ctx.root = found.root

  return true
}

function fail($: Dollar, ctx: Ctx, error: unknown) {
  if (ctx.hasToastedFailure) {
    return
  }
  ctx.hasToastedFailure = true
  $.ui.toast(`lead-compact left the conversation as it is: ${messageOf(error)}`)
}

function showStatus($: Dollar, ctx: Ctx, tokens: number | undefined) {
  ctx.isStatusShown = true
  $.ui.status(`lead ${kilo(tokens)} / ${kilo(ctx.threshold)}`)
}

async function ensureTool($: Dollar, ctx: Ctx) {
  if (ctx.isRegistered) {
    return
  }
  try {
    const { tool } = await $.tool.register({
      name: TOOL,
      isDeferred: false,
      description:
        'Compact this conversation as soon as the current turn ends. Use it when the context is ' +
        'large in the middle of a big piece (when one lands, a fresh lead takes over) and ' +
        '.claude/lead/state.md is current: write it first, then call this as the last thing ' +
        'in the turn. `keep`: one sentence on what ' +
        'must survive that the notes do not hold. It compacts at most once every ' +
        `${GAP_TURNS} turns.`,
      inputSchema: {
        type: 'object',
        properties: {
          keep: { type: 'string', description: 'What must survive, in one sentence.' },
        },
      },
    })
    ctx.isRegistered = true
    await log($, ctx, `tool registered as ${tool}`)
  } catch (error) {
    await log($, ctx, `tool not registered: ${messageOf(error)}`)
    throw error
  }
}

async function readNote($: Dollar, ctx: Ctx, path: string) {
  try {
    const text = await $.fs.read(at(ctx, path))
    const { mtimeMs } = await $.fs.stat(at(ctx, path))

    return { text, written: new Date(mtimeMs).toISOString() }
  } catch {
    return { text: '(could not be read)', written: 'unknown' }
  }
}

async function instructionsFor($: Dollar, ctx: Ctx, keep: string, asked?: string) {
  const parts: string[] = [
    `${MARK} This is the Midnight Village lead session. Its two note files are below as they ` +
      'stand now; a hook puts them back word for word after this compaction, so a fact that ' +
      'is in them needs one line at most. Spend the summary on what they do not hold.',
    'Keep, verbatim where short: every open pull request with its number; every running ' +
      'helper or agent with its id and what it was asked; anything the owner said in his own ' +
      'words since the notes were last written, quoted; every file path in the scratchpad.',
    'Where the conversation is newer than the notes, the conversation wins.',
  ]
  if (asked !== undefined && asked.trim() !== '') {
    parts.push(`Asked for this compaction: ${asked.trim()}`)
  }
  if (keep !== '') {
    parts.push(`The lead asks that this survive: ${keep}`)
  }
  for (const note of NOTES) {
    const { text, written } = await readNote($, ctx, note.path)
    const body =
      text.length > note.limit ? `${text.slice(0, note.limit)}\n(cut at ${note.limit})` : text
    parts.push(`--- ${note.name}, written ${written} ---\n${body}`)
  }

  return parts.join('\n\n')
}

const decide = (
  b: LeadCompactBook,
  tokens: number | undefined,
  threshold: number,
  isAuto: boolean,
): Decision => {
  if (b.compactedAt !== null && b.turn - b.compactedAt < GAP_TURNS) {
    return {
      isGo: false,
      why: `too soon: ${b.turn - b.compactedAt} turns since last compaction (needs ${GAP_TURNS})`,
    }
  }
  if (b.pending !== null) {
    return { isGo: true, why: 'compact_now asked' }
  }
  if (tokens === undefined) {
    return { isGo: false, why: 'size unknown: usage().context.tokens is absent' }
  }
  if (tokens < threshold) {
    return { isGo: false, why: `under threshold: ${tokens} < ${threshold}` }
  }
  if (b.floor !== null && tokens < b.floor) {
    return { isGo: false, why: `held: ${tokens} < ${b.floor} since the last compaction` }
  }
  if (!isAuto) {
    return { isGo: false, why: `auto off: ${tokens} >= ${threshold}, would compact` }
  }

  return { isGo: true, why: `over threshold: ${tokens} >= ${threshold}` }
}

async function remember($: Dollar, ctx: Ctx, tokensAfter: number | undefined) {
  const isStillOver = tokensAfter !== undefined && tokensAfter >= ctx.threshold
  await update($, book, b => ({
    ...b,
    compactedAt: b.turn,
    pending: null,
    floor: isStillOver ? tokensAfter + Math.round(ctx.threshold / 3) : null,
  }))
}

async function compact($: Dollar, ctx: Ctx) {
  if (ctx.isBusy) {
    await log($, ctx, 'compact skipped: one already running')

    return
  }
  ctx.isBusy = true
  try {
    const before = (await $.session.usage()).context.tokens
    const b = await read($, book)
    const instructions = await instructionsFor($, ctx, b.pending?.keep ?? '')
    await update($, book, now => ({ ...now, compactedAt: now.turn }))
    const done = await $.session.compact({ instructions })
    if (done.skip !== undefined) {
      await update($, book, now => ({ ...now, pending: null }))
      await log($, ctx, `compact declined by a hook: ${String(done.skip).slice(0, 200)}`)
      fail($, ctx, new Error(`a hook declined it: ${done.skip}`))

      return
    }
    await remember($, ctx, done.tokensAfter)
    ctx.hasToastedFailure = false
    const from = kilo(done.tokensBefore ?? before)
    await log($, ctx, `compacted: ${done.tokensBefore ?? before ?? '?'} -> ${done.tokensAfter ?? '?'}`)
    $.ui.toast(
      done.tokensAfter === undefined
        ? `Compacted from ${from} tokens`
        : `Compacted ${from} -> ${kilo(done.tokensAfter)} tokens`,
    )
    showStatus($, ctx, done.tokensAfter)
  } catch (error) {
    await log($, ctx, `compact error: ${messageOf(error)}`)
    fail($, ctx, error)
  } finally {
    ctx.isBusy = false
  }
}

async function onTurnEnd($: Dollar, ctx: Ctx, reason: string) {
  if (!ctx.hasStarted) {
    ctx.hasStarted = true
    await log($, ctx, 'no session.start heard since this load; finding the folder without it')
  }
  const why: string[] = []
  if (!(await isLeadOn($, ctx, why))) {
    await log($, ctx, `turn end: not lead mode (${why.join('; ')})`)
    if (ctx.isStatusShown) {
      ctx.isStatusShown = false
      $.ui.status(undefined)
    }

    return
  }
  await ensureTool($, ctx)
  const b = await update($, book, now => ({ ...now, turn: now.turn + 1 }))
  const tokens = (await $.session.usage()).context.tokens
  showStatus($, ctx, tokens)
  if (reason !== 'answer') {
    await log($, ctx, `turn end: ended by ${reason}, never compacts (tokens=${tokens ?? '?'})`)

    return
  }
  if (ctx.isBusy) {
    await log($, ctx, 'turn end: a compaction is already running')

    return
  }
  const decision = decide(b, tokens, ctx.threshold, ctx.isAuto)
  await log($, ctx, `turn end: ${decision.isGo ? 'compacting, ' : ''}${decision.why}`)
  if (decision.isGo) {
    $.clock.after(0, () => void compact($, ctx))
  }
}

async function steer($: Dollar, ctx: Ctx, instructions: string | undefined) {
  if ((instructions ?? '').includes(MARK) || !(await isLeadOn($, ctx))) {
    return instructions
  }

  return instructionsFor($, ctx, '', instructions)
}

async function noteCompaction($: Dollar, ctx: Ctx, trigger: string, tokensAfter: number | undefined) {
  try {
    if (await isLeadOn($, ctx)) {
      await remember($, ctx, tokensAfter)
      await log($, ctx, `a ${trigger} compaction ran: now ${tokensAfter ?? '?'}`)
    }
  } catch {}
}

async function record($: Dollar, ctx: Ctx, keep: string) {
  const b = await update($, book, now => ({ ...now, pending: { keep } }))
  const wait = b.compactedAt === null ? 0 : GAP_TURNS - (b.turn - b.compactedAt) - 1
  await log($, ctx, `compact_now called${wait > 0 ? `, waits ${wait} turns` : ''}`)

  return wait <= 0
    ? 'Recorded: the conversation compacts when this turn ends. End the turn now.'
    : `Recorded: it compacted recently, so it compacts when the turn ${wait} after this one ends.`
}

export const register: Register = (on, options) => {
  const ctx: Ctx = {
    load: Math.random().toString(36).slice(2, 6),
    threshold: thresholdOf(options),
    isAuto: autoOf(options),
    startCwd: '',
    root: '',
    hasStarted: false,
    isRegistered: false,
    isBusy: false,
    isStatusShown: false,
    hasToastedFailure: false,
    logPath: undefined,
    logChain: Promise.resolve(),
  }

  on('session.start', async ($, e, next) => {
    ctx.startCwd = e.cwd
    ctx.hasStarted = true
    try {
      await log(
        $,
        ctx,
        `load: register ran, session.start cwd=${e.cwd} plugin=${$.plugin.name} ` +
          `threshold=${ctx.threshold} auto=${ctx.isAuto}`,
      )
      const why: string[] = []
      if (await isLeadOn($, ctx, why)) {
        await ensureTool($, ctx)
        showStatus($, ctx, (await $.session.usage()).context.tokens)
      } else {
        await log($, ctx, `load: not lead mode, no tool (${why.join('; ')})`)
      }
    } catch (error) {
      await log($, ctx, `load error: ${messageOf(error)}`)
      fail($, ctx, error)
    }

    return next(e)
  })

  on('tool.run', { tool: 'mcp__lead-compact__compact_now' }, async ($, e) => {
    if (!(await isLeadOn($, ctx))) {
      await log($, ctx, 'compact_now called outside lead mode')

      return { result: 'Lead mode is off: nothing recorded.' }
    }
    const raw = (e as Record<string, unknown>).keep
    const keep = typeof raw === 'string' ? raw.trim().slice(0, KEEP_LIMIT) : ''

    return { result: await record($, ctx, keep) }
  }).catch(() => ({ result: 'Nothing recorded: lead-compact failed. The conversation is as it was.' }))

  on('turn.complete', async ($, e, next) => {
    const out = await next(e)
    if (e.agentId === undefined) {
      try {
        await onTurnEnd($, ctx, e.reason)
      } catch (error) {
        await log($, ctx, `turn end error: ${messageOf(error)}`)
        fail($, ctx, error)
      }
    }

    return out
  })

  on('session.compact', async ($, e, next) => {
    if (e.agentId !== undefined) {
      return next(e)
    }
    let instructions = e.instructions
    if (e.trigger !== 'plugin') {
      try {
        instructions = await steer($, ctx, e.instructions)
      } catch {
        instructions = e.instructions
      }
    }
    const done = await next(instructions === e.instructions ? e : { ...e, instructions })
    if (e.trigger !== 'precompute' && e.trigger !== 'plugin' && done.skip === undefined) {
      await noteCompaction($, ctx, String(e.trigger), done.tokensAfter)
    }

    return done
  }).catch(($, e, next) => next(e))
}
