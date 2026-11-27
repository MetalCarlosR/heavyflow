---
name: plan-dates
description: Use when tracker items should get or change their start or target dates on the GitHub Project, when the developer asks by when an item or a milestone should be finished, when the roadmap view shows items without dates, or when the item report marks items as overdue.
argument-hint: "[tracker IDs or a milestone]"
---

# Plan the dates of tracker items

Each item on the GitHub Project can have a start date and a target date.
The target date is the one that matters: the last day by which the item
should be merged. The start date is optional; an item with both shows as a
bar on the Project's roadmap view.

The dates live only on the Project, like an item's status. No document
copies them, so this skill changes no file and needs no branch or commit.

The developer decides every date. This skill proposes dates, discusses them,
and sets them on GitHub only after the developer agrees.

Run each `gh` command on its own, from the working directory, with no `cd`
in front.

Run the heavyflow scripts with the Bash tool, exactly as written and each as
a command of its own, with no `cd` in front and nothing chained after it. A
permission rule can then allow the reading ones; the PowerShell tool asks
every time a script is started, and refuses when nobody can answer. If a
script cannot be run, say so and stop: do not set dates by hand instead.

## 1. Read the current state

1. Read the config and keep `config.tracker.milestones`, which gives each
   milestone's due date as `dueOn`:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Get-WorkflowConfig.ps1" -Require repository,project,tracker
   ```

   If the output is lines that start with `heavyflow config:`, show them and
   stop.
2. Read the items:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Get-WorkflowItem.ps1" -All
   ```

   Each item has its `milestone`, the issues it depends on in `dependsOn`,
   its `state`, its dates in `project.startDate` and `project.targetDate`
   (empty when not set), and `overdue`, which is true when the target date
   has passed and the item is not done.

## 2. Choose the items

Plan the items the developer named: tracker IDs, or every open item of a
milestone. If they named none, plan the open items that have no target date
and the ones that are overdue, starting with the earliest milestone. Take
one milestone at a time when there are more than about fifteen items.

Items that are done get no dates.

## 3. Ask what cannot be read

How long the work takes is the developer's knowledge, not yours. Before
proposing, ask in one message for what the proposal needs and the
repository does not say:

- how much time they have for the project, for example hours per week, and
  days they are away;
- how many items they want in progress at the same time;
- any date that is already fixed, such as a release or a demonstration;
- when `config.team.developers` names more than one developer: who takes
  which items, and each one's time. Plan each developer's items against
  their own time, and do not assume that one person does everything. An
  item that is assigned on GitHub belongs to its assignee.

Skip a question the conversation has already answered.

## 4. Propose and discuss

Propose a target date for each item, and a start date where the developer
wants bars on the roadmap view. A proposal follows these rules:

| Rule | Reason |
| --- | --- |
| The target date is not after the due date of the item's milestone. | The milestone is the agreed limit. |
| The target date is not before the target date of an item it depends on, and the start date is after that date. | The item cannot start before its dependency is merged. |
| Items that cannot be in progress at the same time do not overlap. | The developer said how many items run in parallel. |
| An item that is in progress keeps its start date. | The work has already begun; `/heavyflow:task-start` set the date when the item was claimed. |
| An item that is not started needs no start date. | `/heavyflow:task-start` sets it on the day the item is claimed. Propose one only where the developer wants the planned bars on the roadmap view. |

Show the proposal as one table: ID, item, milestone with its due date, the
items it depends on, the current target date, the proposed start date, the
proposed target date, and the reason for the date. Say which size estimates
are your assumptions, so the developer can correct them.

If the items do not fit before a milestone's due date, say so plainly and
show which items go past it. Do not shorten the estimates to make them fit.
Changing a milestone's due date is a change to the roadmap document and the
config, made on a branch like any other change; this skill does not make it.

Discuss until the developer agrees. Their dates win, also against a rule
above: the dry run then prints a note, and the date is still set.

## 5. Dry run

1. Write the agreed dates as a JSON file in a temporary folder outside the
   repository. A date is written as `YYYY-MM-DD`; `none` removes a date; a
   date that is left out stays as it is:

   ```json
   [
     { "id": "A1", "target": "2030-03-15" },
     { "id": "A2", "start": "2030-03-16", "target": "2030-03-31" },
     { "id": "B1", "target": "none" }
   ]
   ```

2. Run the dry run, which changes nothing:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Set-ItemDates.ps1" -PlanFile "<file>" -DryRun
   ```

   For a single item, the dates can be given directly instead of a file:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Set-ItemDates.ps1" -Id A1 -Target 2030-03-15 -DryRun
   ```

3. Lines that start with `heavyflow:` are errors, and nothing can be set
   until they are fixed: correct the plan with the developer and run the dry
   run again. Lines that start with `note:` are for the developer to weigh.
4. Show the developer the output, with every note, and ask whether to set
   these dates on the Project. Continue only on a clear yes. A yes to the
   proposal in step 4 is not a yes to this.

## 6. Set the dates

1. Run the same command without `-DryRun`.
2. Report what was set, the notes that remain, and the Project's URL:
   `gh project view <number> --owner <owner> --format json --jq .url`, with
   the number and owner from `config.project`.

If the run stops part-way, run it again: a date that is already set is not
a change.
