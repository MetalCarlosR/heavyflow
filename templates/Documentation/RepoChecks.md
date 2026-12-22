# Repository checks

<!-- heavyflow: guidance for the project-bootstrap skill, phase 6. Leave out
the section on the project's own checks when it has none, and the paragraph
on the workflow file when it was not installed. In "For a pull request" keep
the form the developer chose in phase 6. Delete every comment like this
one. -->

**Status:** Current guide, created <YYYY-MM-DD>.
**Scope:** The scripted checks that run on this repository, how to run them,
and how to add a check of the project's own.

## What the checks enforce

The heavyflow plugin provides the checks that are about the workflow:

| Check | Rule |
| --- | --- |
| `DocumentationLinks` | Every relative link and anchor in the documents listed in `documents.linkCheckRoots` of the config resolves. Anchors follow GitHub's rules, including the `-1` suffix for repeated headings. |
| `TrackerIntegrity` | In the trackers: every row of an item table starts with a tracker ID and has as many cells as the table has columns, IDs are unique, every dependency names an existing item, no dependency chain leads back to its start, and every milestone is one the config lists. |
| `RoadmapLinks` | Every tracker item links to an issue whose title starts with the item's tracker ID, and the issue's `Depends on:` line and milestone match the tracker. Needs the GitHub CLI. |
| `LinkedIssues` | On a branch named `<developer>/<ID>-<description>`, the pull request title starts with `<ID>: `, and the body contains `Closes #<issue>` or `Partial: #<issue>` for that item. Every other issue the pull request closes must be a tracker item. Runs only for a pull request, as described under [For a pull request](#for-a-pull-request). |

The scans skip the folders in `checks.excludedPaths` of the config and
nested checkouts such as Git worktrees inside the repository.

## The project's own checks

<!-- List each check in the folder that checks.projectChecks names. -->

| Check | Rule |
| --- | --- |
| `<Name>` | <What it enforces.> |

They live in `<checks.projectChecks folder>`, one `.ps1` file per check. A
file defines one function, `Test-<Name> -Root <path> -Rules <object>
-Context <hashtable>`, and returns findings made with `New-Finding`. `-Rules`
is the content of `RepoChecks.json` in the same folder, which holds the rule
data that changes as the project grows. A `Common.ps1` in that folder is
loaded first. Change the rule data in the same pull request as the code that
needs the change, so the reviewer sees both.

## Running the checks

In Claude Code, ask the agent to run the heavyflow checks, or run the
plugin's entry script from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File <heavyflow folder>/checks/Invoke-RepoChecks.ps1
```

Run selected checks with `-Check`, for example
`-Check DocumentationLinks,TrackerIntegrity`.

Each finding prints as `<Check>: <File>:<Line>: <Message>`. The script exits
with 0 when there are no findings, 1 when there are, and 2 for an unknown
`-Check` name. `RoadmapLinks` and `LinkedIssues` need the GitHub CLI signed
in; without it they print a `warning: ... skipped` line and do not fail the
run. `-RequireGitHub` turns those skips into failures.

## For a pull request

With `-PullRequest <number>` the script also runs `LinkedIssues`, with the
pull request's branch, title, body, and closing issues read from GitHub, and
turns `-RequireGitHub` on. The folder must be at the pull request's latest
commit without uncommitted changes; `-Root <folder>` names another checkout.
The script exits with 2 when it cannot use the folder.

<!-- One of these two forms. -->

<Locally: the checks run on the developer's computer. `/heavyflow:task-finish`
runs them for the pull request before it marks it ready, and
`/heavyflow:task-merge` again before it asks to merge. A merge made in
another way is not checked.>

<On GitHub: the `Repository checks` workflow runs them when a pull request
is opened, updated, edited, or marked ready for review, and the merge gate
waits for it. `/heavyflow:task-finish` runs them locally first.>

The workflow is `.github/workflows/RepoChecks.yml`. <Locally: it starts by
hand only, from the repository's Actions page or with
`gh workflow run "Repository checks"`, and then runs every check but
`LinkedIssues`, on the base branch unless another is chosen.> It uses the heavyflow plugin's GitHub
action, pinned to version <tag>; raising that pin is how the workflow takes
a newer version of the checks. In a private repository each run spends
GitHub Actions minutes.

Related: the [team workflow](TeamWorkflow.md) and the
[agent tooling guide](AgentTooling.md).
