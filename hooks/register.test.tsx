import { expect, test } from 'claude-code/testing'

const PANE = {
  plugin: 'heavyflow',
  component: 'Pane',
  requestId: 'heavyflow-next-tasks',
  props: {
    title: 'Next tasks',
    isFocused: false,
    bodyColumns: 40,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 30 },
    view: {},
  },
} as const

const BAND = {
  plugin: 'heavyflow',
  component: 'AbovePrompt',
  props: {
    hasSurvey: false,
    isCollapsed: false,
    isWorking: false,
    maxRows: 10,
    bodyColumns: 80,
    scroll: { offset: 0, bodyRows: 9 },
    view: {},
  },
} as const

const TOOL = 'mcp__heavyflow__next_tasks'

const POSTED = {
  tool: TOOL,
  tasks: [
    {
      id: 'A1',
      title: 'Add the farewell function',
      model: 'Sonnet 5.5',
      effort: 'medium',
      reason: 'Copies an existing function.',
    },
    { id: 'C2', title: 'Write the setup guide', model: 'Haiku 5.5', effort: 'low' },
  ],
  models: ['Sonnet 5.5', 'Haiku 5.5'],
  efforts: ['medium', 'high', 'xhigh', 'max'],
}

// The hooks here stand for the engine, beneath the plugin.
type On = Parameters<Parameters<typeof test>[1]>[1]

const engine = (on: On) => {
  // What reached the message box, with what the plugin submitted itself
  // (nothing, ever), the panes it opened and the toasts it raised.
  const sent: { text: string; mode: string }[] & {
    submitted: string[]
    opened: string[]
    toasts: string[]
    isBoxOpen: boolean
  } = Object.assign([], {
    submitted: [] as string[],
    opened: [] as string[],
    toasts: [] as string[],
    isBoxOpen: true,
  })
  on('command.register', () => ({ value: { command: 'next-tasks' } }))
  on('tool.register', () => ({ value: { tool: TOOL } }))
  // What the engine draws in the band where the plugin draws no row: nothing.
  on('ui.render', { component: 'AbovePrompt' }, () => ({ type: 'engine', ref: 0 }))
  on('ui.open', (_, e) => {
    sent.opened.push(e.id)

    return { value: { isPlaced: true } }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('prompt.submit', (_, e) => {
    sent.submitted.push(e.text)

    return { text: e.text }
  })
  on('prompt.fill', (_, e) => {
    if (!sent.isBoxOpen) {
      return { isFilled: false, refusal: 'dialog' }
    }
    sent.push({ text: e.text, mode: e.mode })

    return { isFilled: true, text: e.text, cursor: e.text.length }
  })
  on('ui.toast', (_, e) => {
    sent.toasts.push(String(e.text))

    return { value: undefined }
  })

  return sent
}

test('an empty pane says where its tasks come from', async ($, on) => {
  engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })

  for (const surface of ['terminal', 'desktop'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })

    expect((await ui.find({ type: 'Text', text: /No tasks/ }))?.text).toBe(
      'No tasks proposed yet.',
    )
    await ui.unmount()
  }
})

test('the tasks the orchestrator posts are listed, on every surface', async ($, on) => {
  engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  const answer = await $.tool.call(POSTED)

  expect(String(answer.result)).toMatch(/lists 2 task\(s\)/)

  for (const surface of ['terminal', 'desktop', 'vscode', 'mobile'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })

    expect(await ui.find({ type: 'Text', text: /A1 +Add the farewell function/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /Copies an existing function/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /C2 +Write the setup guide/ })).toBeDefined()
    expect(await ui.find({ key: 'start-A1' })).toBeDefined()
    expect(await ui.find({ key: 'start-C2' })).toBeDefined()
    await ui.unmount()
  }
})

test('each task is drawn in a box of its own, under a count', async ($, on) => {
  engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  for (const surface of ['terminal', 'desktop', 'vscode', 'mobile'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    // drawn() rejects where the surface refuses the tree, so this also says
    // that every surface takes the boxes' borders and spacing.
    const drawn = (await ui.drawn()) as unknown as {
      children: { type?: string; props?: Record<string, unknown> }[]
    }
    const boxes = drawn.children.filter(
      one => one.type === 'Box' && one.props?.borderStyle === 'round',
    )

    expect(boxes.length).toBe(2)
    expect(
      (await ui.find({ type: 'Text', text: /ready to start/ }))?.text,
    ).toBe('2 tasks ready to start')
    await ui.unmount()
  }

  await $.tool.call({ ...POSTED, tasks: POSTED.tasks.slice(0, 1) })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })

  expect(
    (await ui.find({ type: 'Text', text: /ready to start/ }))?.text,
  ).toBe('1 task ready to start')
  await ui.unmount()
})

test('a row above the message box opens the pane while tasks wait', async ($, on) => {
  const sent = engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })

  // Nothing proposed: no row.
  const empty = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await empty.find({ key: 'open-next-tasks' })).toBeUndefined()
  await empty.unmount()

  await $.tool.call(POSTED)

  for (const surface of ['terminal', 'desktop', 'vscode', 'mobile'] as const) {
    const band = await $.ui.mount({ ...BAND, surface })

    expect(
      (await band.find({ type: 'Text', text: /ready to start/ }))?.text,
    ).toBe('2 tasks ready to start')
    const opens = sent.opened.length
    await band.press({ key: 'open-next-tasks' })
    expect(sent.opened.length).toBe(opens + 1)
    expect(sent.opened.at(-1)).toBe('heavyflow-next-tasks')
    expect(sent.length).toBe(0)
    await band.unmount()
  }

  // A survey has the band: the row gives way.
  const survey = await $.ui.mount({
    ...BAND,
    props: { ...BAND.props, hasSurvey: true },
    surface: 'desktop',
  })
  expect(await survey.find({ key: 'open-next-tasks' })).toBeUndefined()
  await survey.unmount()

  // Every task was started: nothing waits, so no row.
  const pane = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await pane.press({ key: 'start-A1' })
  await pane.press({ key: 'start-C2' })
  await pane.unmount()
  const done = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await done.find({ key: 'open-next-tasks' })).toBeUndefined()
  await done.unmount()
})

test('Start writes the task with its model and effort into the message box, once', async ($, on) => {
  const sent = engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'start-A1' })

  expect(sent.length).toBe(1)
  expect(sent[0]?.text).toBe(
    'Start the task "A1: Add the farewell function" now, as you proposed it, with model Sonnet 5.5 and effort medium.',
  )
  // Appended, so that a draft in the box is kept; and the plugin submits
  // nothing itself: the developer sends it.
  expect(sent[0]?.mode).toBe('append')
  expect(sent.submitted.length).toBe(0)
  expect(await ui.find({ key: 'start-A1' })).toBeUndefined()
  expect(
    (await ui.find({ type: 'Text', text: /In the message box/ }))?.text,
  ).toBe('In the message box: Sonnet 5.5, medium. Send it to start.')
  // The other task is still there to start.
  expect(await ui.find({ key: 'start-C2' })).toBeDefined()

  // The developer cleared the box without sending: Start comes back.
  await ui.press({ key: 'again-A1' })
  expect(await ui.find({ key: 'start-A1' })).toBeDefined()
  expect(sent.length).toBe(1)
  await ui.unmount()
})

test('a message box that cannot take the request leaves the task to start', async ($, on) => {
  const sent = engine(on)
  sent.isBoxOpen = false
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'start-A1' })

  expect(sent.length).toBe(0)
  expect(sent.submitted.length).toBe(0)
  expect(sent.toasts.length).toBe(1)
  expect(sent.toasts[0]).toMatch(/could not take the request/)
  expect(await ui.find({ key: 'start-A1' })).toBeDefined()
  await ui.unmount()
})

test('a model and effort the developer picks replace the recommendation', async ($, on) => {
  const sent = engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  for (const surface of ['terminal', 'desktop'] as const) {
    await $.tool.call(POSTED)
    const ui = await $.ui.mount({ ...PANE, surface })
    await ui.select({ key: 'model-C2', value: 'Sonnet 5.5' })
    await ui.select({ key: 'effort-C2', value: 'high' })
    await ui.press({ key: 'start-C2' })

    expect(sent.at(-1)?.text).toMatch(/"C2: Write the setup guide"/)
    expect(sent.at(-1)?.text).toMatch(/model Sonnet 5\.5 and effort high/)
    await ui.unmount()
  }
})

test('Remove takes a task off the list and sends nothing', async ($, on) => {
  const sent = engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'remove-A1' })

  expect(await ui.find({ key: 'start-A1' })).toBeUndefined()
  expect(await ui.find({ key: 'start-C2' })).toBeDefined()
  expect(sent.length).toBe(0)
  await ui.unmount()
})

test('a new post replaces the list, and what the model sends is not trusted', async ($, on) => {
  engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)
  await $.tool.call({
    tool: TOOL,
    tasks: [
      { id: 'B7', title: 'Review the parser' },
      { id: 'B7', title: 'The same ID again' },
      { title: 'No ID' },
      'not a task',
    ],
    efforts: ['enormous', 'high'],
  })

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })

  expect(await ui.find({ key: 'start-A1' })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: /B7 +Review the parser/ })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: /The same ID again/ })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: /No ID/ })).toBeUndefined()
  // No model was named, so there is no model picker; the effort picker
  // offers only efforts that exist.
  expect(await ui.find({ key: 'model-B7' })).toBeUndefined()
  expect(await ui.find({ key: 'effort-B7' })).toBeDefined()
  await ui.unmount()

  const cleared = await $.tool.call({ tool: TOOL, tasks: [] })
  expect(String(cleared.result)).toMatch(/now empty/)
})

test('a board an earlier version stored is declined', async ($, on) => {
  engine(on)
  on('state.get', () => ({
    value: { value: { tasks: [{ name: 'old shape' }] }, version: 1 },
  }))

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })

  expect((await ui.find({ type: 'Text', text: /No tasks/ }))?.text).toBe(
    'No tasks proposed yet.',
  )
  await ui.unmount()
})
