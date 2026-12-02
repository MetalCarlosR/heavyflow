// The "next tasks" pane: the tasks an orchestrator session proposed, kept
// beside the chat so that they stay in sight while the conversation moves on.
//
// The orchestrator posts its proposals with the tool this module registers.
// The pane lists them, each with the model and effort it would start with,
// and a Start button. Start writes the request into the message box, and the
// developer sends it; the session then starts the sub-session the way the
// orchestrate skill describes. The pane starts nothing by itself, and submits
// nothing: the desktop app starts sessions only on the developer's own words,
// and refuses a start on a prompt a plugin submitted.
//
// EARLY ACCESS: Claude Code's function hooks may change between releases.
// If this module does not load, the plugin's skills and scripts still do.

import { atom, read, update } from 'claude-code'
import type { Register } from 'claude-code'

import type { NextTask, NextTaskBoard } from '../types'

const PANE = 'heavyflow-next-tasks'
const TITLE = 'Next tasks'
const COMMAND = 'next-tasks'
const TOOL_NAME = 'next_tasks'
// The registered tool's full name: mcp__<plugin>__<name>.
const TOOL = 'mcp__heavyflow__next_tasks'
const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max']

const EMPTY: NextTaskBoard = { tasks: [], models: [], efforts: [] }
// Change the tag when the board's fields change: it declines what an earlier
// version stored, which outlives a reload.
const board = atom({ plugin: 'heavyflow', key: 'board' } as const, EMPTY, {
  shape: 'board-1',
})

const text = (value: unknown, limit: number): string =>
  typeof value === 'string' ? value.trim().slice(0, limit) : ''

const texts = (value: unknown, limit: number): string[] =>
  Array.isArray(value)
    ? [...new Set(value.map(one => text(one, limit)).filter(Boolean))]
    : []

// The tool's input as the model sent it, made into a board. Nothing in it is
// trusted to have the right shape.
const boardFrom = (input: Record<string, unknown>): NextTaskBoard => {
  const tasks: NextTask[] = []
  const seen = new Set<string>()

  for (const one of Array.isArray(input.tasks) ? input.tasks.slice(0, 30) : []) {
    const row = (one ?? {}) as Record<string, unknown>
    const id = text(row.id, 40)

    if (!id || seen.has(id)) {
      continue
    }
    seen.add(id)
    tasks.push({
      id,
      title: text(row.title, 200),
      model: text(row.model, 60),
      effort: text(row.effort, 20),
      reason: text(row.reason, 300),
      isRequested: false,
    })
  }

  const efforts = texts(input.efforts, 20).filter(one => EFFORTS.includes(one))

  return { tasks, models: texts(input.models, 60), efforts }
}

// The options of a picker: the board's list, and the task's own value when the
// list lacks it, so that the recommendation is always one of them.
const optionsOf = (list: readonly string[], own: string) =>
  [...new Set([own, ...list].filter(Boolean))].map(value => ({ value }))

const startPrompt = (task: NextTask): string => {
  const what = task.title ? `${task.id}: ${task.title}` : task.id
  const how = [
    task.model && `model ${task.model}`,
    task.effort && `effort ${task.effort}`,
  ].filter(Boolean)

  // The developer reads this in their message box before sending it, so it
  // is one short sentence.
  return [
    `Start the task "${what}" now, as you proposed it,`,
    how.length > 0
      ? `with ${how.join(' and ')}.`
      : 'with the model and effort you recommend.',
  ].join(' ')
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: COMMAND,
      description: 'Show the next tasks the orchestrator proposed, in a pane',
    })
    await $.tool.register({
      name: TOOL_NAME,
      title: 'Post the next tasks',
      description: [
        'Shows the developer the tasks that can be started next, in a pane that',
        'stays beside the chat. Call it whenever you propose tasks to start as',
        'sub-sessions, and again whenever that list changes: a task was started',
        'or finished, or another became ready. Each call replaces the whole',
        'list; an empty list clears the pane. The pane only shows the list: when',
        'the developer presses Start there, the request is written into their',
        'message box and they send it, so it reaches you as their own message',
        'naming the task with the model and effort they picked, and you start',
        'it then.',
      ].join(' '),
      isReadOnly: true,
      inputSchema: {
        type: 'object',
        required: ['tasks'],
        properties: {
          tasks: {
            type: 'array',
            description: 'Every task that can be started now, most urgent first.',
            items: {
              type: 'object',
              required: ['id', 'title'],
              properties: {
                id: {
                  type: 'string',
                  description: 'The tracker ID, such as A1, or a short name.',
                },
                title: { type: 'string', description: 'The task in one line.' },
                model: { type: 'string', description: 'The model you recommend.' },
                effort: {
                  type: 'string',
                  enum: EFFORTS,
                  description: 'The effort you recommend.',
                },
                reason: {
                  type: 'string',
                  description: 'One line: why this model and effort.',
                },
              },
            },
          },
          models: {
            type: 'array',
            items: { type: 'string' },
            description:
              'The models the developer may pick from: models.preferred of the config.',
          },
          efforts: {
            type: 'array',
            items: { type: 'string', enum: EFFORTS },
            description:
              'The efforts the developer may pick from: the range of the config.',
          },
        },
      },
    })

    return next(e)
  })

  on('command.run', { command: COMMAND }, async $ => {
    const { isPlaced } = await $.ui.open({ id: PANE, title: TITLE })
    const { tasks } = await read($, board)

    if (!isPlaced) {
      return { text: 'This surface shows no panes; the tasks stay in the chat.' }
    }

    return {
      text:
        tasks.length > 0
          ? `Next tasks pane opened: ${tasks.length} task(s).`
          : 'Next tasks pane opened. It fills when the orchestrator proposes tasks.',
    }
  })

  // Served ahead of the permission check: the call only changes what the pane
  // shows, so the developer is not asked about it.
  on('tool.call', { tool: TOOL }, async ($, e) => {
    const posted = boardFrom(e as unknown as Record<string, unknown>)
    await update($, board, () => posted)

    if (posted.tasks.length === 0) {
      return { result: 'The next tasks pane is now empty.' }
    }

    const { isPlaced } = await $.ui.open({ id: PANE, title: TITLE })

    return {
      result: isPlaced
        ? `The next tasks pane lists ${posted.tasks.length} task(s). The developer starts one there or in the chat.`
        : `Kept ${posted.tasks.length} task(s), but this surface shows no pane: propose them in the chat as well.`,
    }
  })

  // A row above the message box while tasks wait to be started, so that the
  // pane is one press away after it was closed. With nothing to start there
  // is no row.
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const { tasks } = await read($, board)
    const waiting = tasks.filter(one => !one.isRequested).length

    if (e.props.hasSurvey || waiting === 0) {
      return next(e)
    }

    const { Box, Button, Text } = $.ui.resolve(e)

    return (
      <Box flexDirection="row" gap="sm" alignItems="center">
        <Text dimColor>
          {waiting === 1
            ? '1 task ready to start'
            : `${waiting} tasks ready to start`}
        </Text>
        <Button
          key="open-next-tasks"
          label="Next tasks"
          onPress={async () => {
            await $.ui.open({ id: PANE, title: TITLE })
          }}
        />
      </Box>
    )
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Button, Select, Text } = $.ui.resolve(e)
    const { tasks, models, efforts } = await read($, board)

    const change = (id: string, field: 'model' | 'effort') => (value: string) =>
      update($, board, now => ({
        ...now,
        tasks: now.tasks.map(one =>
          one.id === id ? { ...one, [field]: value } : one,
        ),
      }))

    const mark = (id: string, isRequested: boolean) =>
      update($, board, now => ({
        ...now,
        tasks: now.tasks.map(one =>
          one.id === id ? { ...one, isRequested } : one,
        ),
      }))

    const start = (id: string) => async () => {
      // Read the task as it stands at the press, not as it was drawn.
      let picked: NextTask | undefined
      await update($, board, now => {
        picked = now.tasks.find(one => one.id === id)

        return now
      })

      if (picked === undefined || picked.isRequested) {
        return
      }

      // Appended, so that a draft the developer was typing is not lost.
      const { isFilled } = await $.prompt.fill({
        text: startPrompt(picked),
        mode: 'append',
      })

      if (!isFilled) {
        $.ui.toast(
          'The message box could not take the request. Ask for the task in the chat.',
        )

        return
      }

      await mark(id, true)
    }

    const remove = (id: string) => () =>
      update($, board, now => ({
        ...now,
        tasks: now.tasks.filter(one => one.id !== id),
      }))

    if (tasks.length === 0) {
      return (
        <Box flexDirection="column">
          <Text dimColor>No tasks proposed yet.</Text>
          <Text dimColor>
            Ask the orchestrator what is ready; its proposals appear here.
          </Text>
        </Box>
      )
    }

    // One box per task, so that each task's pickers and buttons plainly
    // belong to it. Spacing is in step names: every surface sizes them its
    // own way, and on the terminal the small ones cost no rows.
    return (
      <Box flexDirection="column" gap="md">
        <Text dimColor>
          {tasks.length === 1
            ? '1 task ready to start'
            : `${tasks.length} tasks ready to start`}
        </Text>
        {tasks.map(task => (
          <Box
            flexDirection="column"
            gap="md"
            borderStyle="round"
            borderDimColor
            paddingX="md"
            paddingY="sm"
          >
            <Box flexDirection="column" gap="xs">
              <Text bold>
                {task.id}
                {task.title ? `  ${task.title}` : ''}
              </Text>
              {task.reason !== '' && <Text dimColor>{task.reason}</Text>}
            </Box>
            {task.isRequested ? (
              <Box flexDirection="column" gap="sm">
                <Text color="success">
                  {`In the message box: ${task.model || 'recommended model'}, ${
                    task.effort || 'recommended effort'
                  }. Send it to start.`}
                </Text>
                <Box flexDirection="row" gap="sm">
                  <Button
                    key={`again-${task.id}`}
                    label="Show Start again"
                    onPress={() => mark(task.id, false)}
                  />
                </Box>
              </Box>
            ) : (
              <Box flexDirection="column" gap="sm">
                <Box flexDirection="row" flexWrap="wrap" columnGap="lg" rowGap="sm">
                  {optionsOf(models, task.model).length > 0 && (
                    <Select
                      key={`model-${task.id}`}
                      label="Model"
                      options={optionsOf(models, task.model)}
                      value={task.model || undefined}
                      onSelect={change(task.id, 'model')}
                    />
                  )}
                  {optionsOf(efforts, task.effort).length > 0 && (
                    <Select
                      key={`effort-${task.id}`}
                      label="Effort"
                      options={optionsOf(efforts, task.effort)}
                      value={task.effort || undefined}
                      onSelect={change(task.id, 'effort')}
                    />
                  )}
                </Box>
                <Box flexDirection="row" gap="sm">
                  <Button
                    key={`start-${task.id}`}
                    label="Start"
                    variant="primary"
                    onPress={start(task.id)}
                  />
                  <Button
                    key={`remove-${task.id}`}
                    label="Remove"
                    onPress={remove(task.id)}
                  />
                </Box>
              </Box>
            )}
          </Box>
        ))}
      </Box>
    )
  })
}
