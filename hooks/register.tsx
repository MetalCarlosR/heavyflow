// The "next tasks" list: the tasks an orchestrator session proposed and that
// still wait to be started, kept in sight while the conversation moves on.
//
// The orchestrator posts its proposals with the tool this module registers.
// A row above the message box then says how many tasks wait, with two
// buttons: one writes the command that posts their cards again into the
// message box, the other opens a pane that lists them.
//
// Nothing here starts a task, and nothing here submits a prompt: tasks are
// started from their cards in the chat, on the developer's own word. The
// desktop app starts sessions only on those, and refuses a start on a prompt
// a plugin submitted.
//
// EARLY ACCESS: Claude Code's function hooks may change between releases.
// If this module does not load, the plugin's skills and scripts still do.

import { atom, read, update } from 'claude-code'
import type { Register } from 'claude-code'

import type { NextTask, NextTaskBoard } from '../types'

const PANE = 'heavyflow-next-tasks'
const TITLE = 'Next tasks'
// Not "tasks": Claude Code has a command of that name.
const COMMAND = 'task-list'
const TOOL_NAME = 'next_tasks'
// The registered tool's full name: mcp__<plugin>__<name>.
const TOOL = 'mcp__heavyflow__next_tasks'
// The skill that posts the cards again, as the developer types it.
const CARDS_COMMAND = '/heavyflow:next-tasks'
const EFFORTS = ['low', 'medium', 'high', 'xhigh', 'max']

const EMPTY: NextTaskBoard = { tasks: [] }
// Change the tag when the board's fields change: it declines what an earlier
// version stored, which outlives a reload.
const board = atom({ plugin: 'heavyflow', key: 'board' } as const, EMPTY, {
  shape: 'board-2',
})

const text = (value: unknown, limit: number): string =>
  typeof value === 'string' ? value.trim().slice(0, limit) : ''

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

    const effort = text(row.effort, 20)

    tasks.push({
      id,
      title: text(row.title, 200),
      model: text(row.model, 60),
      effort: EFFORTS.includes(effort) ? effort : '',
      reason: text(row.reason, 300),
    })
  }

  return { tasks }
}

const countOf = (count: number): string =>
  count === 1 ? '1 task ready to start' : `${count} tasks ready to start`

// What the orchestrator recommends for a task, in one line.
const recommendationOf = (task: NextTask): string => {
  const parts = [task.model, task.effort && `effort ${task.effort}`].filter(
    Boolean,
  )

  return parts.length > 0 ? `Recommended: ${parts.join(', ')}` : ''
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: COMMAND,
      description: 'List the tasks the orchestrator proposed, in a pane',
    })
    await $.tool.register({
      name: TOOL_NAME,
      title: 'Post the next tasks',
      description: [
        'Keeps the list of the tasks that can be started next, which the',
        'developer sees as a count above the message box and as a list in a',
        'pane. Call it whenever you propose tasks to start as sub-sessions,',
        'and again whenever that list changes: a task was started or finished,',
        'or another became ready. Each call replaces the whole list; an empty',
        'list clears it. The list only informs: the developer starts a task',
        `from its card in the chat, and ${CARDS_COMMAND} posts the cards again.`,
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
        },
      },
    })

    return next(e)
  })

  on('command.run', { command: COMMAND }, async $ => {
    const { isPlaced } = await $.ui.open({ id: PANE, title: TITLE })
    const { tasks } = await read($, board)

    if (!isPlaced) {
      return { text: 'This surface shows no panes; the tasks are in the chat.' }
    }

    return {
      text:
        tasks.length > 0
          ? `Next tasks pane opened: ${tasks.length} task(s).`
          : 'Next tasks pane opened. It fills when the orchestrator proposes tasks.',
    }
  })

  // Served ahead of the permission check: the call only changes what the list
  // shows, so the developer is not asked about it.
  on('tool.call', { tool: TOOL }, async ($, e) => {
    const posted = boardFrom(e as unknown as Record<string, unknown>)
    await update($, board, () => posted)

    return {
      result:
        posted.tasks.length === 0
          ? 'The next tasks list is now empty.'
          : `The next tasks list holds ${posted.tasks.length} task(s). The developer starts one from its card in the chat.`,
    }
  })

  // A row above the message box while tasks wait to be started. With nothing
  // to start there is no row.
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const { tasks } = await read($, board)

    if (e.props.hasSurvey || tasks.length === 0) {
      return next(e)
    }

    const { Box, Button, Text } = $.ui.resolve(e)

    // The command goes into the message box and the developer sends it, so
    // that the cards are posted on their own word. It is written only into an
    // empty box: a command has to open the message, and a draft is not ours to
    // write over.
    const showCards = async () => {
      const draft = await $.prompt.read()

      if (draft.text.trim() !== '') {
        $.ui.toast(
          `Send or clear your draft first, then press Show cards again, or type ${CARDS_COMMAND}.`,
        )

        return
      }

      const { isFilled } = await $.prompt.fill({
        text: CARDS_COMMAND,
        mode: 'replace',
      })

      if (!isFilled) {
        $.ui.toast(`The message box could not take it. Type ${CARDS_COMMAND}.`)
      }
    }

    return (
      <Box flexDirection="row" gap="sm" alignItems="center">
        <Text dimColor>{countOf(tasks.length)}</Text>
        <Button key="show-cards" label="Show cards" onPress={showCards} />
        <Button
          key="open-task-list"
          label="List"
          onPress={async () => {
            await $.ui.open({ id: PANE, title: TITLE })
          }}
        />
      </Box>
    )
  })

  // The pane only informs: it has no buttons.
  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const { tasks } = await read($, board)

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

    // One box per task. Spacing is in step names: every surface sizes them
    // its own way, and on the terminal the small ones cost no rows.
    return (
      <Box flexDirection="column" gap="md">
        <Text dimColor>{countOf(tasks.length)}</Text>
        {tasks.map(task => (
          <Box
            flexDirection="column"
            gap="xs"
            borderStyle="round"
            borderDimColor
            paddingX="md"
            paddingY="sm"
          >
            <Text bold>
              {task.id}
              {task.title ? `  ${task.title}` : ''}
            </Text>
            {recommendationOf(task) !== '' && (
              <Text>{recommendationOf(task)}</Text>
            )}
            {task.reason !== '' && <Text dimColor>{task.reason}</Text>}
          </Box>
        ))}
        <Text dimColor>
          {`Start a task from its card in the chat. ${CARDS_COMMAND} posts the cards again.`}
        </Text>
      </Box>
    )
  })
}
