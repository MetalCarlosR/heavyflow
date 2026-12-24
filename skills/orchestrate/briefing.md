# Proposing, briefing, and starting a sub-session

Read by the `orchestrate` skill before it proposes a sub-session. Any
session that proposes a task for the developer to start follows the card
format here.

## Model and effort

Starting points, to adjust to the task. The table in the project's
orchestrator guide, if it has one, takes their place, unless the developer
set their own models or effort: then the table below is applied to their
values. Stay within `models.preferred` and between `models.minimumEffort`
and `models.maximumEffort`, as `Get-WorkflowConfig.ps1` prints them.

| Work | Model | Effort |
| --- | --- | --- |
| Interface and architecture design, concurrency, changes across systems, reviews | The strongest preferred model | The upper part of the range |
| Implementation within agreed interfaces, tests, debugging with a clear cause | Any preferred model | The middle of the range |
| Documentation and tracking work | The lighter preferred model | The lowest effort of the range |

Give the recommendation with a one-line reason, and name an alternative
when there is a sensible one. Do not promise lower cost or better results
without evidence.

## Session cards

Where the environment can propose a session as a card that the developer
starts, such as the Claude desktop app, the card carries the recommendation:

- End the card's title with it, for example
  `A1: Result types - use <model>, effort <level>`.
- Open the brief with `Recommended: <model>, effort <level> - <reason>`.
- Pre-set the card's model and effort to the recommendation, also when it is
  above this session's own. The environment lowers what it does not allow.

### Cards that start below the recommendation

The desktop app starts a card at this session's model or a cheaper one, and
at this session's effort or lower. It lowers a stronger setting without
saying so, neither to you nor on the card, so the title may say `xhigh`
while the session starts at `high`. The developer has to hear it from you.

Before you post cards, find this session's effort: run
`echo "$CLAUDE_EFFORT"` in the Bash tool. The levels, from low to high, are
`low`, `medium`, `high`, `xhigh`, `max`. If a recommendation is above this
session's effort, or its model is stronger than this session's, end the
message that posts the cards with this, after the last card:

```text
**Raise before starting: <ID> to <effort>, <ID> to <effort>.** The app
starts a card no higher than this session, which runs at <effort>. Set it in
the card's options before you click Start, or tell me "start <ID>" and I
raise it for you. To have the next cards arrive already set, switch this
session to <the highest effort recommended> and ask for the cards again.
```

Name the model in the same way where it is the model that is limited. If the
command prints nothing, write the same message without this session's
effort: the cards may start lower than their titles say.

### Starting a card on the developer's word

The developer can start a card by saying so, such as "start A1" or "start
the second one", instead of clicking it. Start the proposal that is already
there, where the environment can do that: in the Claude desktop app, call
the tool that starts sessions with the proposal's ID and nothing else, no
title, brief, or kind of start. Write no new brief and post no second card.

Check first that the card still holds:

- The item report (`Get-WorkflowItem.ps1 -All`) still shows the item as
  ready. If someone took it, say so and withdraw the card.
- No session that started since works on the same files. If one does, say
  which, and leave the card where it is.
- The card is set to the model and effort the developer is choosing. That is
  the recommendation on the card, unless they name others. If the card could
  not be set that high, or they name others, withdraw the card and start a
  session, as "Starting on a stronger model or a higher effort" below
  describes. Take the card's brief without what it says about the card.
- The brief is still right. If not, or the card has expired, withdraw the
  card if it is still there, and start a session with the brief brought up
  to date.

Where a card is withdrawn first, start the session only once the withdrawal
is confirmed. If it fails, the developer may just have clicked the card, and
a second session would do the same task.

When the words could mean more than one card, ask which.

### Where a card cannot be used

A card starts its session in this project's folder. A session that has to
run in another folder cannot be a card: it is started directly. Ask the
developer for its model and effort first, as a choice.

Where there are no cards, present the available models and efforts as a
choice, with the recommended option first and its reason. Where the
environment cannot start sessions at all, give the developer the brief as
text to paste into a new session in a new worktree.

## The next tasks list

A card scrolls away as the conversation goes on. Where this session has a
tool whose name ends in `next_tasks`, from the heavyflow plugin, also post
the proposals there. The developer then sees, above their message box, how
many tasks wait to be started, and can open a pane that lists them.

- Call it whenever you propose tasks to start, with every task that can be
  started now: its tracker ID, its title, the model and effort you
  recommend, and the one-line reason.
- Call it again whenever that list changes: a task was started or
  finished, or another became ready. Each call replaces the whole list; an
  empty list clears it.
- The list only informs. A task starts from its card, or when the
  developer says so in the chat.

When the cards are out of sight, the developer runs
`/heavyflow:next-tasks`, and you post them again as that skill describes.

Where the session has no such tool, nothing changes: the proposals are in
the chat.

## Starting on a stronger model or a higher effort

A session cannot change its own model or effort, and in the environments
seen so far a sub-session can start only at the orchestrator's model or a
cheaper one, and at its effort or lower. The orchestrator can switch a
sub-session it started afterwards; the developer approves the switch, and it
applies from the sub-session's next turn.

1. If the developer's choice is this session's model or a cheaper one, and
   its effort or lower, start the sub-session directly with those settings
   and the brief.
2. Otherwise start it with the full brief and this instruction as its first
   lines: reply only `ready`, read nothing, and wait for a message saying
   `start`. Then switch its model and effort, and once the switch is
   confirmed, send `start`. The brief's effort check runs after `start`.
3. If a switch is refused or does not apply, tell the developer, who changes
   the setting by hand in the sub-session before you send `start`.

A card whose model and effort the developer sets before starting it needs
none of this.

This sequence was first used on 2026-11-27 and worked as described: the
session started at an effort the orchestrator could set, replied `ready`,
had its effort raised, and began on `start`.

## The brief

A sub-session starts without this conversation's context, so the brief must
be complete. Write it from the item's issue and the decision documents it
refers to, in your own words; never refer to "the discussion above".

```text
Recommended: <model>, effort <level> - <reason>   (session cards only)
Effort check: before anything else, run `echo "$CLAUDE_EFFORT"` in the Bash
  tool. The levels, from low to high, are low, medium, high, xhigh, max. If
  it prints a level below <level>, read and change nothing, and end your turn
  with: "This session runs at effort <what it printed>; <level> was
  recommended for this task. Raise it in this session's effort setting and
  write `go`, or write `go` to work at this effort." On `go`, start, at
  whichever effort the session then has. If it prints nothing, start
Task: <tracker IDs and titles>
Owner: <the developer this task is assigned to>
Model and effort: <as chosen by the developer; on a card, "as set in the
  card's options">
Multi-agent workflows: <"allowed" if the developer chose that for this task;
  otherwise "not allowed; do not use multi-agent workflows">
Goal: <what done looks like, in observable terms>
Read first: <the documents in documents.readFirst>, and <the decision
  documents for this task>
Scope: <files and directories it may change>; do not change <others>
Outside the scope: if the task needs a change to an agreed decision document
  beyond its status line, or to anything outside the scope above, do not make
  it; raise it as a question
Shared places: keep edits to status paragraphs and to lists that other
  branches also edit as small as possible
Agreed decisions to follow: <links>
Not agreed: <proposals it must not implement without confirmation>
Documentation: describe what this task builds in <the current-state
  document of the component it changes, by its path under the documentation
  folder>: what now exists, how it is used, its requirements and limits. If
  that component has no document yet, create it where the conventions say
  and add it to the index. Write the state after the change, not a log of
  what was changed
Validation: <the project's validation commands, each with the tool its
  shell names>, <task-specific checks>
Start with: /heavyflow:task-start <ID>; commit subjects start with the
  tracker ID
Finish with: /heavyflow:task-finish, then end your turn with a report of what
  was verified and what was not. Do not wait for the pull request's checks.
  If the app wakes you about the pull request, follow that skill's section
  on it.
  <merge instruction>
Questions: <questions instruction>
```

Why the brief says these things:

- **Effort check.** A card can start below its recommendation without a word
  from the environment, and the session would then do the whole task at the
  lower effort. Every brief has the check, also one for a task without a
  tracker item. Its `<level>` is the recommendation on a card, and the
  developer's choice where they made one.
- **Outside the scope.** Sub-sessions meet decisions nobody foresaw: an
  agreed document that no longer matches, or a rule file outside their
  scope that the change needs. Those are the developer's to decide, so the
  session raises them and the orchestrator puts them to the developer.
- **Shared places.** Sibling branches conflict in predictable places: the
  status paragraphs of shared documents, and shared lists such as a list of
  test sources. Small edits there keep the conflicts easy to resolve.
- **The pull request's checks.** A session that waits for them does nothing
  else and holds back its report. In the desktop app, a developer who set
  `heavyflow.autoFix` has the app wake the session when one fails. Either
  way the orchestrator confirms them before it asks to merge.
- **Documentation.** The session that builds something knows it best, and
  the next session starts from the documents, not from this one's memory.
  `/heavyflow:task-finish` and the reviewer check that the guides were
  updated, but only the brief can name the document. Find it in the
  orchestrator guide's document map or the documentation index before
  writing the brief. The pull request and the Git history already record
  what changed; the document says what is true now.

A brief that records or changes a decision needs its whole reach in the
scope. Before writing it, search the repository and the open issues for the
decision's wording and for links to its heading: other documents may call
the question open, quote the old answer, or link to an anchor that the
change removes. The roadmap, the review record, plans, the review focus, the
trackers' reference cells, and issue bodies are the usual places. List every
place found in the brief's scope, so that one pull request settles the
decision everywhere. A tracker row whose reference changes is followed by
`/heavyflow:tracker-sync`, which brings the item's issue up to date.

A brief for two items says which case applies: independent items each get
their own branch from the base branch, without waiting for each other; when
the second builds on the first's code, the brief tells the session to stop
after the first and wait for the message to start the second.

The last two instructions depend on `orchestrator.decisionsThrough` in the
config:

- `sub-session`: the merge instruction is "The developer merges from this
  session: once the gate is met, run /heavyflow:task-merge, which asks
  them." The questions instruction is "ask the developer in this session."
- `orchestrator`: take both from `questions-and-merging.md`.
