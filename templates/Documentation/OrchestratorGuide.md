# Orchestrator guide

<!-- heavyflow: guidance for the project-bootstrap skill, phase 6. The
orchestrator's procedure is in the heavyflow plugin's orchestrate skill.
This document holds only what is true of this project: fill it from the
project's own documents and keep it short. Delete every comment like this
one. -->

**Status:** Current guide, created <YYYY-MM-DD>.
**Scope:** This project's facts for an orchestrator session, which plans work
and launches a separate sub-session for each task. The procedure itself is
the `/heavyflow:orchestrate` skill; other agents follow the
[charter](../AGENTS.md) and may skip this guide.

## Project at a glance

Verify these facts against the linked documents before relying on them; the
documents are the source of truth, and this section may lag behind them.

- **What:** <one or two sentences, with a link to the charter>.
- **Team:** <who works on the project>.
- **Milestones:** <the milestones and their targets, with a link to the
  [roadmap](Roadmap.md)>.
- **Current state:** <what exists today, with links to the current-state
  guides>.
- **Work tracking:** every item is a GitHub issue in the
  [<Project title> project](<Project URL>), which holds its status and
  assignee. The [implementation tracker](ImplementationTracker.md) is the
  roadmap linking items to issues, and the
  [project tracker](ProjectTracker.md) summarizes it.

## Where knowledge lives

| Need | Document |
| --- | --- |
| Charter, principles, agent rules | [AGENTS.md](../AGENTS.md) |
| Documentation index | [README](README.md) |
| Text, naming, language rules, decisions | [Conventions](Conventions.md) |
| Tools, build and test commands | [Development setup](DevelopmentSetup.md) |
| Branches, pull requests, merge gate, claiming work | [Team workflow](TeamWorkflow.md) |
| Settings, hook, reviewer agent, task commands | [Agent tooling](AgentTooling.md) |
| Scripted repository checks | [Repository checks](RepoChecks.md) |
| What to do next | [Project tracker](ProjectTracker.md), [implementation tracker](ImplementationTracker.md) |
| <Need> | [<Document>](<Document>.md) |

Documents distinguish agreed decisions from proposals. Treat "Proposed"
sections as not agreed: a sub-session may implement them only if the
developer confirms them first.

## Choosing work in this project

<!-- What the skill's general order cannot know: the critical path between
systems, labels that mark work for an internal checkpoint, areas that must
not run in parallel because they touch the same files. -->

- **Critical path:** <which systems come first, and why>.
- **Priority labels:** <labels listed in tracker.priorityLabels, and what
  each means>.
- **Not in parallel:** <areas whose items touch the same files>.

## Models and effort in this project

The developer chose these when the project was set up; they are recorded in
`models` of `.claude/heavyflow.json`.

| Work | Model | Effort |
| --- | --- | --- |
| Interface and architecture design, concurrency, changes across systems, reviews | <model> | <effort> |
| Implementation within agreed interfaces, tests, debugging with a clear cause | <model> | <effort> |
| Documentation and tracking work | <model> | <effort> |

## Pending items that affect orchestration

- <Anything undecided or unverified that an orchestrator must know.>

## Maintaining this guide

Update this guide in the same change as any decision that alters its facts
or its document map. Keep it a guide to the documents, not a copy of them.
