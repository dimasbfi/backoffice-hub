import { expect, test } from 'claude-code/testing'

import { advance, inferFromPath, parseProgress } from './ship-story-stepper'

const STATUS_LINE = {
  plugin: 'fullstack',
  component: 'StatusLine',
  surface: 'terminal',
  props: { text: null, isManaged: false, isWorking: true, maxRows: 5, columns: 140 },
} as const

const write = (content: string) => ({
  tool: 'Write' as const,
  file_path: '/ws/work/DMTM-1234/progress.json',
  content,
})

test('progress files are read, anything else is not', () => {
  expect(parseProgress('K-1', '{"stage":"approval","state":"waiting"}')).toEqual({ key: 'K-1', stage: 3, state: 'waiting' })
  expect(parseProgress('K-1', '{"stage":"Report","state":"DONE"}')).toEqual({ key: 'K-1', stage: 7, state: 'done' })
  expect(parseProgress('K-1', '{"stage":"deploy","state":"running"}')).toBe(null)
  expect(parseProgress('K-1', 'not json')).toBe(null)
})

test('the stepper follows the progress file and stays out of the way otherwise', async ($, on) => {
  on('tool.call', () => ({ result: {} }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>engine line</Text>
  })

  // no run yet: the status line is the engine's
  let ui = await $.ui.mount(STATUS_LINE)
  expect((await ui.find({ type: 'Text', text: /engine line/ }))?.text).toBe('engine line')
  await ui.unmount()

  // a write elsewhere changes nothing
  await $.tool.call({ tool: 'Write', file_path: '/ws/notes.json', content: '{"stage":"plan","state":"running"}' })
  ui = await $.ui.mount(STATUS_LINE)
  expect(await ui.find({ type: 'Text', text: /DMTM-1234/ })).toBe(undefined)
  await ui.unmount()

  // ship-story stops for approval
  await $.tool.call(write('{"stage":"approval","state":"waiting"}'))
  ui = await $.ui.mount(STATUS_LINE)
  expect((await ui.find({ type: 'Text', text: /DMTM-1234/ }))?.text).toBe('DMTM-1234  ')
  expect((await ui.find({ type: 'Text', text: /Approval/ }))?.text).toBe('  Approval · waiting for you · 4/8')
  expect((await ui.find({ type: 'Text', text: '◉' }))?.text).toBe('◉')
  await ui.unmount()

  // a failure shows the red cross
  await $.tool.call(write('{"stage":"branch","state":"failed"}'))
  ui = await $.ui.mount(STATUS_LINE)
  expect((await ui.find({ type: 'Text', text: /Branch/ }))?.text).toBe('  Branch · stopped · 5/8')
  expect((await ui.find({ type: 'Text', text: '✖' }))?.text).toBe('✖')
  await ui.unmount()
})

test('pipeline files set the stage, only forward within a story', () => {
  expect(inferFromPath('/ws/work/K-1/01-brief.md')).toEqual({ key: 'K-1', stage: 1, state: 'running' })
  expect(inferFromPath('/ws/work/K-1/02-plan.md')).toEqual({ key: 'K-1', stage: 2, state: 'running' })
  expect(inferFromPath('/ws/work/K-1/03-impl-be.md')).toEqual({ key: 'K-1', stage: 5, state: 'running' })
  expect(inferFromPath('/ws/work/K-1/notes.md')).toBe(null)
  expect(inferFromPath('/ws/src/02-plan.md')).toBe(null)

  const atApproval = { key: 'K-1', stage: 3, state: 'waiting' as const }
  expect(advance(atApproval, { key: 'K-1', stage: 2, state: 'running' })).toBe(null)
  expect(advance(atApproval, { key: 'K-1', stage: 5, state: 'running' })).toEqual({ key: 'K-1', stage: 5, state: 'running' })
  expect(advance(atApproval, { key: 'K-2', stage: 1, state: 'running' })).toEqual({ key: 'K-2', stage: 1, state: 'running' })
  expect(advance(null, { key: 'K-1', stage: 1, state: 'running' })).toEqual({ key: 'K-1', stage: 1, state: 'running' })
})

test('a subagent writing the plan moves the line to Review', async ($, on) => {
  on('tool.call', () => ({ result: {} }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)
    return <Text>engine line</Text>
  })

  await $.tool.call({ tool: 'Write' as const, file_path: '/ws/work/DMTM-7/02-plan.md', content: '# plan', agentId: 'planner-1' })
  const ui = await $.ui.mount(STATUS_LINE)
  expect((await ui.find({ type: 'Text', text: /Review/ }))?.text).toBe('  Review · 3/8')
  await ui.unmount()
})
