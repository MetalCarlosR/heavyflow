---
name: tracker-sync
description: Use when rows were added to an implementation tracker and need their GitHub issues and Project items, when a tracker row's milestone, dependencies, or reference changed and its issue should follow, when the roadmap check reports a tracker item without an issue link, or when the trackers are first turned into issues.
argument-hint: ""
---

# Give new tracker items their issues

A tracker row is only a plan until it has an issue on the GitHub Project:
`/heavyflow:task-start` and the orchestrator read the issue, not the row.
This skill creates what is missing and writes the links back into the
tracker. It changes GitHub, so it shows a dry run first and waits for the
developer.

Run each `git` and `gh` command on its own, from the working directory, with
no `cd` in front.

Run the heavyflow scripts with the Bash tool, exactly as written and each as
a command of its own, with no `cd` in front and nothing chained after it. A
permission rule can then allow the reading ones; the PowerShell tool asks
every time a script is started, and refuses when nobody can answer. If a
script cannot be run, say so and stop: do not create issues by hand instead.

## 1. Check the trackers

1. Read the config:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Get-WorkflowConfig.ps1" -Require repository,project,tracker
   ```

   If the output is lines that start with `heavyflow config:`, show them and
   stop.
2. Check that the trackers are consistent:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/checks/Invoke-RepoChecks.ps1" -Check TrackerIntegrity
   ```

   Fix every finding first, asking the developer where the fix is a
   decision, such as which item a dependency was meant to name.
3. A new row needs an ID that no other row has, the item's text without a
   `|` character, a milestone the config lists, the IDs it depends on, a
   reference to the decision it implements, and an empty issue cell.

## 2. Dry run

```text
powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Sync-TrackerIssues.ps1" -DryRun
```

If a new row describes work that already has an issue under another title,
that issue can become the row's issue instead of a new one being created.
Ask the developer first, since it renames the issue. Then write a JSON file
in a temporary folder outside the repository, such as
`[ { "id": "A3", "issue": 12 } ]`, and add `-AdoptFile "<file>"` to the dry
run and to the real run.

The dry run also lists open issues it would update because their tracker
row changed its milestone, dependencies, or reference since the issue was
written. Only the tracker lines at the top of such an issue are rewritten;
text below them stays.

Show the developer the output and ask whether to create these on GitHub.
Continue only on a clear yes. If the dry run says nothing is to be created,
adopted, linked, added, or updated, report that and stop.

If the tracker gained a new section, also run the Project setup as a dry
run. It names the option the developer must add to the Project's System
field:

```text
powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Initialize-GitHubProject.ps1" -DryRun
```

## 3. Create

1. The run edits the tracker documents, so work on a branch, not on the base
   branch: `git switch -c <prefix>/tracker-<short-description> origin/<base branch>`,
   with the prefix from `git config --get heavyflow.branchPrefix`. If the new
   rows are uncommitted changes, they come along to the new branch.
2. Run the sync for real:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Sync-TrackerIssues.ps1"
   ```

3. Pass on every line that starts with `For the developer:`.
4. If the run stops part-way, run it again: items that already have an issue
   are not created twice.

## 4. Finish

1. Update the totals: the summary table in each tracker and the one-page
   summary the config names in `tracker.summary`.
2. Run the checks and fix every finding:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/checks/Invoke-RepoChecks.ps1"
   ```

3. Commit, push the branch, and open a pull request that lists the new
   items. `/heavyflow:task-finish` then validates and reviews it like any
   other branch without a tracker ID.
4. Report the issues created, with their numbers, and the pull request URL.
   Say that the new items are not ready to start until this pull request is
   merged: an item is ready only when its tracker row is on the base
   branch, and until then `/heavyflow:task-start` refuses it.
