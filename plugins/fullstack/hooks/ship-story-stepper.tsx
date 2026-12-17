// Ship-story stepper: one line under the prompt while /fullstack:ship-story runs.
//   DMTM-1234  ●──●──●──○──○──○──○──○  Approval · waiting for you · 4/8
// ship-story writes work/<KEY>/progress.json at each step ({ "stage", "state" }); this module
// watches those writes and draws the line. Nothing is read from disk and nothing else is changed.
import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, RenderElement } from 'claude-code'

import type { StepperRun, StepperState } from '../types'

const STAGES = ['task', 'plan', 'review', 'approval', 'branch', 'implement', 'check', 'report']
const LABELS = ['Task', 'Plan', 'Review', 'Approval', 'Branch', 'Implement', 'Check', 'Report']
const STATES: readonly StepperState[] = ['running', 'waiting', 'failed', 'done']
const PROGRESS = /[\\/]work[\\/]([^\\/]+)[\\/]progress\.json$/
const BLINK_MS = 500
const DONE_SHOWN_MS = 60_000

const run = atom({ plugin: 'fullstack', key: 'run' } as const, null)
const frame = atom({ plugin: 'fullstack', key: 'frame' } as const, 0)

// The JSON ship-story wrote, as a run; null for anything else.
export function parseProgress(key: string, content: string): StepperRun | null {
  try {
    const value: unknown = JSON.parse(content)
    if (typeof value !== 'object' || value === null) return null
    const { stage, state } = value as { stage?: unknown; state?: unknown }
    const index = STAGES.indexOf(String(stage).toLowerCase())
    const status = STATES.find((s) => s === String(state).toLowerCase())
    return index < 0 || !status ? null : { key, stage: index, state: status }
  } catch {
    return null
  }
}

// Timers live with the module; a reload starts them again from the stored run.
let blink: { cancel: () => void } | undefined
let expire: { cancel: () => void } | undefined

// Store the run, then start or stop the blink and the clean-up after a finished run.
async function show($: EngineInterface, next: StepperRun | null) {
  blink?.cancel(); blink = undefined
  expire?.cancel(); expire = undefined
  await update($, run, () => next)
  if (next?.state === 'running') {
    blink = $.clock.every(BLINK_MS, () => { void update($, frame, (f) => (f + 1) % 2) })
  } else if (next?.state === 'done') {
    expire = $.clock.after(DONE_SHOWN_MS, () => { void show($, null) })
  }
}

export const register: Register = (on) => {

  // After a reload the module's timers are gone; the stored run is not.
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    await show($, await read($, run))
    return result
  })

  on('tool.call', { tool: 'Write' }, async ($, e, next) => {
    const result = await next(e)
    try {
      const match = PROGRESS.exec(e.file_path)
      const wrote = result.deny === undefined && result.isError !== true
      const parsed = match && wrote ? parseProgress(match[1] ?? '', e.content) : null
      if (parsed) await show($, parsed)
    } catch {
      // the stepper is decoration: a failure here never touches the write
    }
    return result
  }).catch(($, e, next) => next(e)) // never in the write's way, even if this hook breaks

  on('ui.render', { component: 'StatusLine' }, async ($, e, next) => {
    const current = await read($, run)
    if (!current || e.props.maxRows < 1) return next(e)

    const tick = await read($, frame)
    const { Box, Text } = $.ui.resolve(e)
    const finished = (i: number) => i < current.stage || (i === current.stage && current.state === 'done')

    const parts: RenderElement[] = []
    STAGES.forEach((_, i) => {
      if (i > 0) {
        parts.push(<Text color={finished(i - 1) ? 'success' : 'inactive'}>──</Text>)
      }
      if (finished(i)) parts.push(<Text color="success">●</Text>)
      else if (i !== current.stage) parts.push(<Text color="inactive">○</Text>)
      else if (current.state === 'waiting') parts.push(<Text color="warning">◉</Text>)
      else if (current.state === 'failed') parts.push(<Text color="error">✖</Text>)
      else parts.push(<Text color="suggestion">{tick === 0 ? '●' : '○'}</Text>)
    })

    const note = { running: '', waiting: ' · waiting for you', failed: ' · stopped', done: ' · done' }[current.state]
    const line = (
      <Box flexDirection="row">
        <Text dimColor>{`${current.key}  `}</Text>
        {parts}
        <Text>{`  ${LABELS[current.stage]}${note} · ${current.stage + 1}/${STAGES.length}`}</Text>
      </Box>
    )

    // keep the person's own status line under it when there is room for both
    if (e.props.text === null || e.props.maxRows < 2) return line
    return (
      <Box flexDirection="column">
        {line}
        {await next(e)}
      </Box>
    )
  })
}
