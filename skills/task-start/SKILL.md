---
name: task-start
description: Use when starting work on a tracker item (an ID such as A1), when a brief says to start with task-start, or, with --check, to find out whether an item is free and ready to start.
argument-hint: "<tracker-id> [--check]"
---

# Start a tracker item

Arguments: `$ARGUMENTS`. The first argument is the tracker ID. `--check`
means: report only, change nothing.

Claiming an item makes it visibly taken: a pushed branch, a draft pull
request, the issue assigned, its Project status set to in progress, and its
start date set to today. The pull request comes before the assignment and
the status, so a failed push never leaves an item claimed without one.

Run each `git` and `gh` command on its own, from the working directory, with
no `cd` in front.

Run the heavyflow script with the Bash tool, exactly as written and as a
command of its own, with no `cd` in front and nothing chained after it. A
permission rule can then allow it; the PowerShell tool asks every time a
script is started, and refuses when nobody can answer. If the script cannot
be run, say so and stop: do not replace it with commands of your own, which
would not check everything it checks.

## 1. Read the item

1. `git fetch origin`
2. Run:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Get-WorkflowItem.ps1" -Id <ID>
   ```

   If the output is lines that start with `heavyflow`, show them and stop:
   the project's config or GitHub could not be read.
3. From the JSON keep `items[0]` (the item), `project` (the identifiers a
   status or date change needs), `baseBranch`, `viewer`, and `today`.

## 2. Check readiness

If `items[0].ready` is false, print every entry of `items[0].reasons`, one
per line, and stop. Change nothing. Do not work around a reason: an item
that is assigned, covered by a pull request, waiting for a dependency or a
decision, or whose tracker row is not on the base branch yet is not yours
to start.

## 3. Plan the branch

1. Read the branch prefix: `git config --get heavyflow.branchPrefix`. If it
   is empty, ask the developer for a short lowercase name, such as their
   first name, and store it with
   `git config --local heavyflow.branchPrefix <name>`. Storing this setting
   is the one change `--check` may make. A session that cannot reach the
   developer ends its turn with the question instead of inventing a name.
2. Make a description of two to five lowercase words joined by hyphens from
   the issue title, such as `result-types`.
3. The branch is `<prefix>/<ID>-<description>`. The ID keeps its letter
   case.

With `--check`, report that the item is ready, its issue, its milestone, the
branch you would create, and the documents on `items[0].reference`. Then
stop; change nothing.

## 4. Claim and set up

1. Stop if `git status --porcelain` shows uncommitted changes; ask the
   developer to commit or stash them.
2. `git switch -c <branch> origin/<baseBranch>`
3. Make the first commit:
   `git commit --allow-empty -m "<ID>: Start <description>"`, with the
   description as words, such as `A1: Start result types`, followed by a
   blank line and the agent's `Co-Authored-By` line. Keep the subject within
   72 characters.
4. `git push -u origin <branch>`, without asking. If the push fails, stop:
   nothing has been claimed yet.
5. Write the pull request body to a file outside the repository, such as in
   the system's temporary folder. It holds one sentence saying why the change
   is made, the objectives as a checklist (`- [ ] ...`) taken from the issue
   and the documents it refers to, and `Closes #<issue number>` on its own
   line. Then:
   `gh pr create --draft --base <baseBranch> --title "<ID>: <summary>" --body-file <file>`.
   The title is at most 72 characters, in the imperative mood. If this
   fails, stop and report; the pushed branch alone does not claim the item.
6. Assign the issue: `gh issue edit <issue number> --add-assignee <viewer>`
7. Set the Project status to in progress, with the identifiers from step 1:

   ```text
   gh project item-edit --id <items[0].project.itemId> --project-id <project.projectId> --field-id <project.statusFieldId> --single-select-option-id <project.statuses.inProgress.optionId>
   ```

8. Set the item's start date to today, so the Project's roadmap view shows
   when the work began. Do this only when all three hold; otherwise skip the
   step and say in the report which one did not:

   - `items[0].project.startDate` is empty: a start date that is already
     set stays;
   - `project.startDateFieldId` is not empty: the Project has the field;
   - `items[0].project.targetDate` is empty or not before `today`: a start
     after the target would turn the item's bar around. Such an item is
     overdue; say so, and that `/heavyflow:plan-dates` moves its dates.

   ```text
   gh project item-edit --id <items[0].project.itemId> --project-id <project.projectId> --field-id <project.startDateFieldId> --date <today>
   ```

## 5. Report

Report the issue, the branch, the pull request URL, the start date that was
set or why none was, the item's target date if it has one, and the documents
to read before implementing: `items[0].reference` and what it points to. Say
that `/heavyflow:task-finish` ends the task. Commit subjects on this branch
start with `<ID>: `.
