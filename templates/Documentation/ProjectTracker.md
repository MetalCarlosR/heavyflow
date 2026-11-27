# Project tracker

<!-- heavyflow: guidance for the project-bootstrap skill. Written in phase 5
with the totals; the section "Where status lives" is filled in phase 7, when
the GitHub Project exists. Delete every comment like this one. -->

**Status:** Active summary, created <YYYY-MM-DD>. Totals last updated
<YYYY-MM-DD>.
**Scope:** A one-page view of all planned work in the repository.

## Where status lives

Every work item is a GitHub issue titled `<ID>: <item>`, in the
[<Project title> project](<Project URL>) and in the repository milestone of
its tracker row. The Project's Status field (`Todo`, `In progress`,
`Decision needed`, `Done`), the issue's assignee, and its linked pull
request show what is planned, claimed, in progress, and done. Use the
Project's board view for current work, its roadmap view for milestones, and
its table view for filtering by System or Tracker ID.

The Project's `Start date` and `Target date` fields place an item on the
roadmap view's timeline. The target date is the last day by which the item
should be merged; the start date is optional. `/heavyflow:plan-dates`
proposes the dates, discusses them with the developer, and sets them after
their yes. `/heavyflow:task-start` sets the start date to the day an item is
claimed, when it has none. The dates live only on the Project.

From the command line:

```powershell
gh project item-list <number> --owner <owner> --limit 200
gh issue list --milestone "<M1>" --state open
```

Claiming and finishing items follows the [team workflow](TeamWorkflow.md).

## Components

| Component | Roadmap | Items |
| --- | --- | --- |
| <Component> | [Implementation tracker](ImplementationTracker.md) | <n> |

## Items by milestone

| Milestone | Items |
| --- | --- |
| <M1> (<target>) | <n> |
| Later | <n> |

## Keeping this page current

- When items are added to or removed from a tracker, update the totals here
  in the same change, together with their issues.
- When a component gains its own tracker, add a row that links to it, and
  add the file to `tracker.files` in `.claude/heavyflow.json`.
- Statuses are not copied here; the GitHub Project is the only place that
  tracks them.

Related: the [roadmap](Roadmap.md) and the [documentation index](README.md).
