import { expect, test } from 'claude-code/testing'
import type { TestBody } from 'claude-code/testing'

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

const TOOL = 'mcp__heavyflow__next_tasks' as const
const CARDS_COMMAND = '/heavyflow:next-tasks'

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
}

// The hooks here stand for the engine, beneath the plugin.
type On = Parameters<TestBody>[1]

const engine = (on: On) => {
  // What the plugin did to the session: the texts it wrote into the message
  // box, the prompts it submitted itself (none, ever), the panes it opened
  // and the toasts it raised. `draft` is what the developer has typed, and
  // `isBoxOpen` whether the box can take a text.
  const seen = {
    filled: [] as { text: string; mode: string }[],
    submitted: [] as string[],
    opened: [] as string[],
    toasts: [] as string[],
    draft: '',
    isBoxOpen: true,
  }

  on('command.register', () => ({ value: { command: 'task-list' } }))
  on('tool.register', () => ({ value: { tool: TOOL } }))
  // What the engine draws in the band where the plugin draws no row: nothing.
  on('ui.render', { component: 'AbovePrompt' }, () => ({ type: 'engine', ref: 0 }))
  on('ui.open', (_, e) => {
    seen.opened.push(e.id)

    return { value: { isPlaced: true } }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('prompt.submit', (_, e) => {
    seen.submitted.push(e.text)

    return { text: e.text }
  })
  on('prompt.read', () => ({
    value: { text: seen.draft, cursor: seen.draft.length },
  }))
  on('prompt.fill', (_, e) => {
    if (!seen.isBoxOpen) {
      return { isFilled: false, refusal: 'dialog' }
    }
    seen.filled.push({ text: e.text, mode: e.mode })

    return { isFilled: true, text: e.text, cursor: e.text.length }
  })
  on('ui.toast', (_, e) => {
    seen.toasts.push(String(e.text))

    return { value: undefined }
  })

  return seen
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

test('posting tasks keeps them and opens nothing', async ($, on) => {
  const seen = engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  const answer = await $.tool.call(POSTED)

  expect(String(answer.result)).toMatch(/holds 2 task\(s\)/)
  expect(String(answer.result)).toMatch(/from its card in the chat/)
  // The pane is for when the developer asks: a post does not open it.
  expect(seen.opened.length).toBe(0)
})

test('the pane lists the tasks in boxes, with no buttons, on every surface', async ($, on) => {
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
    expect(await ui.find({ type: 'Text', text: /A1 +Add the farewell function/ })).toBeDefined()
    expect(
      (await ui.find({ type: 'Text', text: /Sonnet 5\.5/ }))?.text,
    ).toBe('Recommended: Sonnet 5.5, effort medium')
    expect(await ui.find({ type: 'Text', text: /Copies an existing function/ })).toBeDefined()
    expect(await ui.find({ type: 'Text', text: /C2 +Write the setup guide/ })).toBeDefined()
    expect(
      (await ui.find({ type: 'Text', text: /posts the cards again/ }))?.text,
    ).toBe(
      `Start a task from its card in the chat. ${CARDS_COMMAND} posts the cards again.`,
    )
    // It informs only: nothing in it can be pressed or picked.
    expect(await ui.find({ type: 'Button' })).toBeUndefined()
    expect(await ui.find({ type: 'Select' })).toBeUndefined()
    await ui.unmount()
  }

  await $.tool.call({ ...POSTED, tasks: POSTED.tasks.slice(0, 1) })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })

  expect(
    (await ui.find({ type: 'Text', text: /ready to start/ }))?.text,
  ).toBe('1 task ready to start')
  await ui.unmount()
})

test('a row above the message box counts the tasks while any wait', async ($, on) => {
  const seen = engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })

  // Nothing proposed: no row.
  const empty = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await empty.find({ type: 'Button' })).toBeUndefined()
  await empty.unmount()

  await $.tool.call(POSTED)

  for (const surface of ['terminal', 'desktop', 'vscode', 'mobile'] as const) {
    const band = await $.ui.mount({ ...BAND, surface })

    expect(
      (await band.find({ type: 'Text', text: /ready to start/ }))?.text,
    ).toBe('2 tasks ready to start')
    // List opens the pane.
    const opens = seen.opened.length
    await band.press({ key: 'open-task-list' })
    expect(seen.opened.length).toBe(opens + 1)
    expect(seen.opened.at(-1)).toBe('heavyflow-next-tasks')
    await band.unmount()
  }

  // A survey has the band: the row gives way.
  const survey = await $.ui.mount({
    ...BAND,
    props: { ...BAND.props, hasSurvey: true },
    surface: 'desktop',
  })
  expect(await survey.find({ type: 'Button' })).toBeUndefined()
  await survey.unmount()

  // The orchestrator cleared the list: no row.
  const cleared = await $.tool.call({ tool: TOOL, tasks: [] })
  expect(String(cleared.result)).toMatch(/now empty/)
  const done = await $.ui.mount({ ...BAND, surface: 'desktop' })
  expect(await done.find({ type: 'Button' })).toBeUndefined()
  await done.unmount()
})

test('Show cards writes the command into an empty message box and submits nothing', async ($, on) => {
  const seen = engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  const band = await $.ui.mount({ ...BAND, surface: 'desktop' })
  await band.press({ key: 'show-cards' })

  expect(seen.filled).toEqual([{ text: CARDS_COMMAND, mode: 'replace' }])
  // The developer sends it: the cards are posted on their own word.
  expect(seen.submitted.length).toBe(0)
  expect(seen.toasts.length).toBe(0)
  await band.unmount()
})

test('Show cards leaves a draft alone and says what to do', async ($, on) => {
  const seen = engine(on)
  seen.draft = 'half a sentence'
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  const band = await $.ui.mount({ ...BAND, surface: 'desktop' })
  await band.press({ key: 'show-cards' })

  expect(seen.filled.length).toBe(0)
  expect(seen.submitted.length).toBe(0)
  expect(seen.toasts.length).toBe(1)
  expect(seen.toasts[0]).toMatch(/Send or clear your draft first/)
  await band.unmount()
})

test('Show cards says so when the message box cannot take the command', async ($, on) => {
  const seen = engine(on)
  seen.isBoxOpen = false
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)

  const band = await $.ui.mount({ ...BAND, surface: 'desktop' })
  await band.press({ key: 'show-cards' })

  expect(seen.filled.length).toBe(0)
  expect(seen.submitted.length).toBe(0)
  expect(seen.toasts.length).toBe(1)
  expect(seen.toasts[0]).toMatch(/could not take it/)
  await band.unmount()
})

test('a new post replaces the list, and what the model sends is not trusted', async ($, on) => {
  engine(on)
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await $.tool.call(POSTED)
  await $.tool.call({
    tool: TOOL,
    tasks: [
      { id: 'B7', title: 'Review the parser', effort: 'enormous' },
      { id: 'B7', title: 'The same ID again' },
      { title: 'No ID' },
      'not a task',
    ],
  })

  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })

  expect(await ui.find({ type: 'Text', text: /A1 +Add/ })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: /B7 +Review the parser/ })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: /The same ID again/ })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: /No ID/ })).toBeUndefined()
  // No model was named and the effort is none that exists, so no
  // recommendation is shown.
  expect(await ui.find({ type: 'Text', text: /Recommended/ })).toBeUndefined()
  expect(
    (await ui.find({ type: 'Text', text: /ready to start/ }))?.text,
  ).toBe('1 task ready to start')
  await ui.unmount()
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
