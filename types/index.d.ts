// The values the heavyflow hooks module keeps for a session: the next tasks
// the orchestrator proposed, as the row above the message box counts them
// and the pane beside the chat lists them.

export type NextTask = {
  // A tracker ID such as A1, or a short name for work that has none.
  id: string
  title: string
  // The model and effort the orchestrator recommends; empty when it named
  // none.
  model: string
  effort: string
  // One line: why this model and effort.
  reason: string
}

export type NextTaskBoard = {
  tasks: NextTask[]
}

declare module 'claude-code' {
  interface PluginState {
    heavyflow: { board: Shaped<NextTaskBoard> }
  }
}
