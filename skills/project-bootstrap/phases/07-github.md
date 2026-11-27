# Phase 7: GitHub

Goal: the repository's merge settings, its milestones, the GitHub Project
with its fields, one issue per tracker item, and trackers that link their
issues.

Everything in this phase writes to GitHub. Each step shows a dry run or the
exact command first and runs only after the developer's yes to that step.

## Before starting

1. `gh auth status` must show a signed-in account with the `project` scope.
   If not, give the developer `gh auth login` or
   `gh auth refresh -s project` to run themselves, and wait.
2. The repository must exist on GitHub: `gh repo view --json nameWithOwner,url`.
   If there is no GitHub remote, stop and ask the developer; do not create a
   repository.
3. Set `repository.owner`, `repository.name`, `project.owner`, and
   `project.title` in the config, then check it:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Get-WorkflowConfig.ps1" -Require repository,tracker
   ```

4. Work on a branch, not on the base branch, if the project already uses
   pull requests: step C edits the trackers.

## A. Merge settings

Show the current settings:

```text
gh api repos/<owner>/<name> --jq "{allow_squash_merge, allow_merge_commit, allow_rebase_merge, delete_branch_on_merge}"
```

Propose that only squash merging is allowed, that the squash commit takes
the pull request's title and description, and that merged branches are
deleted. On the developer's yes:

```text
gh api -X PATCH repos/<owner>/<name> -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY
```

### Branch protection (optional)

Only when the developer chose, in phase 6, that GitHub itself enforces the
merge gate. Without it, the gate holds for merges made with
`/heavyflow:task-merge`, which is enough for most projects.

1. Show what the base branch has now; a "Not Found" answer means no rule:

   ```text
   gh api repos/<owner>/<name>/branches/<base branch>/protection
   ```

2. Write the rule as a JSON file in a temporary folder outside the
   repository, from the config:

   ```json
   {
     "required_status_checks": { "strict": false, "contexts": ["<check name>"] },
     "enforce_admins": false,
     "required_pull_request_reviews": { "required_approving_review_count": 1 },
     "restrictions": null
   }
   ```

   - `contexts`: the names in `merge.requiredChecks` that have no
     `unlessOnlyPaths`. A check that its workflow skips for some changes
     cannot be required here: GitHub would wait for it forever on those
     changes. With no such check, write `"required_status_checks": null`.
   - `required_approving_review_count`: `merge.approvals`. When a pull
     request is approved by the reviewer agent's report, which is
     `merge.approval` `reviewer`, or `auto` with one developer, write
     `"required_pull_request_reviews": null`: an author cannot approve
     their own pull request, so the rule would block every merge.
3. Show the developer the file and the command, and say what the rule will
   refuse. On their yes:

   ```text
   gh api -X PUT repos/<owner>/<name>/branches/<base branch>/protection --input <file>
   ```

4. GitHub may refuse the rule, for example for a private repository on a
   plan without branch protection. Then say so, record in the team workflow
   that GitHub enforces nothing, and go on.
5. Record what the rule requires in the team workflow's "Merge gate"
   section.

## B. Milestones and the Project

1. Dry run, and show the developer its output:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Initialize-GitHubProject.ps1" -DryRun
   ```

2. On their yes, run it again without `-DryRun`.
3. Write the number it prints as `Project number:` into `project.number` of
   the config.
4. Pass on every line that starts with `For the developer:`; those are
   changes the script will not make on its own.

## C. Issues

1. Check the trackers once more:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/checks/Invoke-RepoChecks.ps1" -Check TrackerIntegrity
   ```

2. **Existing issues.** If the project's survey lists issues with the outcome
   "Becomes item `<ID>`", those issues are adopted instead of new ones being
   created. Write them as a JSON file in a temporary folder outside the
   repository, and add `-AdoptFile "<file>"` to both runs below:

   ```json
   [
     { "id": "A3", "issue": 12 },
     { "id": "B1", "issue": 27 }
   ]
   ```

   An adopted issue keeps its number, its comments, and its text. It gets
   the item's title and milestone, and the tracker lines above its text.
   Tell the developer that this renames those issues on GitHub.
3. Dry run, and show the developer its output, including how many issues it
   would create and which it would adopt:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Sync-TrackerIssues.ps1" -DryRun
   ```

4. On their yes, run it again without `-DryRun`. It creates the issues,
   adopts the named ones, adds them to the Project, closes the ones the
   tracker marks as done, and replaces the tracker's Status column with an
   Issue column.
5. If it stops part-way, run it again; it does not create or adopt an issue
   twice.
6. Issues the survey marks "Covered by item `<ID>`" are the developer's to
   close. List them with the item that covers each; do not close them.

## D. Documents

1. In each tracker, replace the Status row of "How to use this tracker" with
   the Issue row, and add the paragraph about adding items, both given in
   the template's comment.
2. Fill "Where status lives" in the project tracker with the Project's title,
   URL, and number.
3. Put the Project's URL into the orchestrator guide.
4. If the config lists `tracker.priorityLabels`, offer to create those labels
   with `gh label create`, after showing the commands.

## E. Dates

Optional. Ask the developer whether to plan the items' dates now: mainly the
target date, the last day by which an item should be merged. If yes, read
`<plugin>/skills/plan-dates/SKILL.md` and follow it from its step 2, for the
earliest milestone first. If not, say that `/heavyflow:plan-dates` does this
at any later time.

## F. Check

```text
powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/checks/Invoke-RepoChecks.ps1"
```

`RoadmapLinks` must now pass: every tracker row links an issue whose
dependencies and milestone match it.

## Confirmation

Each dry run is confirmed before its real run. At the end, show the Project's
URL, the number of issues, how many items have a target date, and the check
results, and ask the developer to confirm the phase.
