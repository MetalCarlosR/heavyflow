// The values the heavyflow hooks module keeps for a session: the next tasks
// the orchestrator proposed, as the pane beside the chat lists them.

export type NextTask = {
  // A tracker ID such as A1, or a short name for work that has none.
  id: string
  title: string
  // The model and effort the task starts with: the orchestrator's
  // recommendation until the developer picks another.
  model: string
  effort: string
  // One line: why this model and effort.
  reason: string
  // True once the developer pressed Start and the request was written into
  // the message box, for them to send.
  isRequested: boolean
}

export type NextTaskBoard = {
  tasks: NextTask[]
  // What the developer may pick from: the config's preferred models and the
  // efforts of its range, or the developer's own.
  models: string[]
  efforts: string[]
}

declare module 'claude-code' {
  interface PluginState {
    heavyflow: { board: Shaped<NextTaskBoard> }
  }
}
