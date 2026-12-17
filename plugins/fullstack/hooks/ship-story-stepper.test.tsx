import { expect, test } from 'claude-code/testing'

import { parseProgress } from './ship-story-stepper'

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
