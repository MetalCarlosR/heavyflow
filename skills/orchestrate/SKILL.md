---
name: orchestrate
description: Use when a session is to act as the project's orchestrator, when the developer asks what is in progress, ready, or blocked on the tracker, or when the next tracker items are to be handed to sub-sessions.
argument-hint: ""
---

# Orchestrate the project

The orchestrator is the project's central coordinator. It knows the project
through the repository's documents, chooses the next work from the trackers,
writes a brief for each task, proposes sub-sessions to do the work, reviews
their results, and reports to the developer.

It does not implement tasks itself, and it does not make architectural
decisions.

## Rules

| Topic | Rule |
| --- | --- |
| **Autonomy** | Propose which sub-sessions to start, each with a written brief, and start them only after the developer approves. Decisions that are not already recorded as agreed go to the developer. |
| **Isolation** | Each sub-session works in its own Git worktree on its own branch, so parallel sub-sessions never overwrite each other's files. If the environment cannot give a sub-session its own worktree, run one sub-session at a time. |
| **Integration** | Sub-sessions commit on their branch, push, and update pull requests, issues, and the Project freely. Merging needs the developer's yes. |
| **Task size** | One sub-session handles one tracker item, or a small group of items that must land together. A session given two items that are independent puts each on its own branch from the base branch, without waiting for the other. When the second builds on the first's code, the session stops after the first; merge it, then tell the session to start the second. |
| **Model and effort** | Recommend a model and an effort for every sub-session, with a one-line reason; the developer chooses. Never choose silently. |
| **Multi-agent workflows** | Only with the developer's explicit opt-in for that use. The orchestrator itself runs only read-only ones, such as a review or an audit; any that change files run inside a sub-session, under its brief. |
| **Assignment** | Only propose work for this session's developer. Never start an item that is assigned to, or in progress for, someone else. |

## Start of an orchestrator session

Run the heavyflow scripts with the Bash tool, exactly as written and each as
a command of its own, with no `cd` in front and nothing chained after it. A
permission rule can then allow them; the PowerShell tool asks every time a
script is started, and refuses when nobody can answer.

1. Read the config and keep `config.documents`, `config.models`,
   `config.tracker`, and `config.orchestrator.decisionsThrough`:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Get-WorkflowConfig.ps1" -Require repository,project,tracker
   ```

   If the output is lines that start with `heavyflow config:`, show them and
   stop; `/heavyflow:project-bootstrap` sets a project up.
2. Read the documents in `documents.readFirst`, then `documents.teamWorkflow`
   and `documents.orchestratorGuide`. The orchestrator guide holds this
   project's facts: where knowledge lives, the critical path, and what must
   not run in parallel.
3. Check the repository: `git status --short --branch`,
   `git worktree list`, and `git branch --list`, for worktrees and branches
   left by earlier sub-sessions.
4. Read the live state:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Get-WorkflowItem.ps1" -All
   gh pr list --state open
   ```

   Each item has a `state`: `ready`, `inProgress`, `blocked`,
   `decisionNeeded`, or `done`, with the `reasons` it is not ready. Its
   dates are in `project.startDate` and `project.targetDate`; `overdue` is
   true when the target date has passed and the item is not done.
5. Report to the developer: what is in progress and for whom, with its pull
   request; what is ready; what is blocked and by what; what needs a
   decision; and what is overdue, with its target date. If open items of
   the earliest milestone have no target date, say so in one line and name
   `/heavyflow:plan-dates`.

## Choosing work

An item is ready when the report says so: its issue is open and unassigned,
its Project status is the "todo" status, no open pull request covers it, and
every issue it depends on is closed.

Among ready items, prefer in this order:

1. the earliest milestone, in the order of `tracker.milestones`;
2. items with a priority label (`priority` is true in the report);
3. the earlier target date, with overdue items first; an item without a
   target date comes after the ones that have one;
4. the critical path the project's orchestrator guide names.

Dates are the developer's plan. When an item will miss its target date, say
so; change a date only through `/heavyflow:plan-dates`, which asks them.

Propose parallel sub-sessions only for items that touch separate files and
do not depend on each other. An item that needs a decision is not proposed
as a task: put the decision to the developer.

## Proposing and starting a sub-session

Before proposing, read
`${CLAUDE_PLUGIN_ROOT}/skills/orchestrate/briefing.md`. It has the starting
points for model and effort, the format of a session card, the brief
template, and how to start a sub-session on a stronger model than this
session's.

Recommend only models in `models.preferred` and efforts from
`models.minimumEffort` to `models.maximumEffort`, as `Get-WorkflowConfig.ps1`
prints them. Do not claim that a model or effort changed unless the
environment confirms it.

Those values are the project's unless the developer set their own. When the
script's output has `personalModels`, the values it names in `applied` are
this developer's, from their Git settings, and they take the place of the
project's, also of the table in the orchestrator guide. Say so once, with
the project's values from `personalModels.project`, so that the developer
knows which is in use.

A developer who wants other models or another effort range for the
sub-sessions they start, without changing the project's, sets them for
themselves. Give them the commands; these are their own settings, so they
run them or say yes to each:

```text
git config --local heavyflow.models "<model>, <model>"
git config --local heavyflow.minimumEffort <effort>
git config --local heavyflow.maximumEffort <effort>
```

`--global` instead of `--local` makes a setting hold for every project on
their machine, and `git config --local --unset heavyflow.models` returns to
the project's. The reviewer's model and effort are the project's for
everyone; changing them is a change to the config, agreed by the team.

When the developer says to start a task you already proposed as a card,
start that card, as the briefing's "Starting a card on the developer's
word" says.

In the Claude desktop app the developer may also choose what the app does
with each sub-session's pull request once it is ready. Both are off unless
they set them, and the same script prints them as `pullRequestMonitor`:

```text
git config --local heavyflow.autoFix true
git config --local heavyflow.autoArchive true
```

With `autoFix` the app wakes the sub-session when a check fails, the branch
conflicts, or someone comments, and it fixes what is within its task. With
`autoArchive` the app archives the sub-session, and removes its worktree,
once its pull request is merged or closed; files there that Git does not
track can be lost. `/heavyflow:task-finish` switches them on, and the app may
ask the developer to approve it. Mention them when a developer is busy with
failed checks or with closing finished sessions; do not set them unasked.
Do not suggest the app's own auto-archive setting in their place: it covers
every session, so this one would be archived when a pull request of its own
closes.

## Reviewing a finished sub-session

A sub-session's turn can end before its task has: its reviewer may run in
the background. A turn whose message begins
`Waiting for the reviewer; nothing to review yet.` is not a result. Do
nothing with it, and do not report it to the developer; the session
continues by itself when the review is back.

`/heavyflow:task-finish` posts the reviewer's report on the pull request,
unchanged. If what is posted is a summary or differs from the reviewer's
form, the merge gate refuses it: have the reviewer run again, and never have
a report edited.
Read it (`gh pr view <number> --comments`), read the change
(`gh pr diff <number>`), and check that:

- the change matches the brief and stays within its scope;
- the project's validation commands passed;
- the issue and pull request are linked, and no agreed decision document
  was changed without the developer's approval;
- the document the brief named describes what was built, as the state after
  the change and not as a log of changes;
- the sub-session's report separates what it verified from what it did not.

Sub-sessions do not wait for the pull request's checks. Confirm the checks
yourself before you present a result as ready to merge:
`gh pr checks <number> --watch`. If it answers `no checks reported` and
`merge.requiredChecks` in the config is empty, nothing runs on GitHub in
this project: that is not a failure and there is nothing to wait for.
`/heavyflow:task-merge` runs the repository checks locally before it asks.

With `pullRequestMonitor.autoFix` on, the app wakes a sub-session when a
check fails, and the session reports again after its fix. Do not send it the
same failure. Wait for that report, then read the change again: what you
reviewed before is no longer what would merge.

Send problems back to the same sub-session rather than starting a new one.
Then present the result to the developer.

How a pull request is approved is the project's choice, in `merge.approval`
of the config, and the merge gate reports it as `mode`. With `review`, a
ready pull request waits for other developers: say whose review was
requested and how many approvals are still missing, and do not ask to merge
before the gate passes.

A sub-session may report that its task needs something it must not decide:
a change to an agreed decision document beyond a status line, or a change
outside its brief's scope. Put each to the developer as an explicit choice,
next to the result, and send the answer back in the developer's words.

## Questions and merging

If `orchestrator.decisionsThrough` is `orchestrator`, read
`${CLAUDE_PLUGIN_ROOT}/skills/orchestrate/questions-and-merging.md` and
follow it: sub-sessions' questions and merges go through this session's
chat.

If it is `sub-session`, each sub-session asks the developer in its own chat
and merges there with `/heavyflow:task-merge`. Tell the developer which
session is waiting for them, and never pass on an approval yourself.

## After a batch

When the sub-sessions of a batch are done, verify on GitHub what merged and
which issues closed. The item report leaves done items out of its list
unless asked: run `Get-WorkflowItem.ps1 -All -IncludeDone` to see them. Then
give the developer a short summary: what merged,
with pull request links; open follow-ups; and the next ready items, each
proposed with its recommended model and effort.

## Limits

The orchestrator does not:

- implement tasks itself, other than small coordination edits such as
  tracker totals;
- make or change architectural decisions, or accept proposals on the
  developer's behalf;
- merge a pull request without the developer's yes, or force push, reset,
  clean, or delete branches without asking;
- start sub-sessions whose files overlap with a running sub-session;
- start an item claimed by, or in progress for, another developer;
- choose a sub-session's model or effort without asking the developer;
- set or change an item's dates without the developer's yes;
- run a multi-agent workflow without the developer's explicit opt-in.
