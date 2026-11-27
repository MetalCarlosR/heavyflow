# Repository checks

<!-- heavyflow: guidance for the project-bootstrap skill, phase 6. Leave out
the section on the project's own checks when it has none, and the section on
pull requests when the workflow file was not installed. Delete every comment
like this one. -->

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
| `LinkedIssues` | On a branch named `<developer>/<ID>-<description>`, the pull request title starts with `<ID>: `, and the body contains `Closes #<issue>` or `Partial: #<issue>` for that item. Every other issue the pull request closes must be a tracker item. Runs only when a branch is given, as in the pull request workflow. |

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
run. `-RequireGitHub` turns those skips into failures, as the pull request
workflow does.

## On pull requests

The `Repository checks` workflow in `.github/workflows/RepoChecks.yml` runs
every check with `-RequireGitHub` when a pull request is opened, updated,
edited, or marked ready for review, and on demand. It uses the heavyflow
plugin's GitHub action, pinned to version <tag>; raising that pin is how the
project takes a newer version of the checks.

Related: the [team workflow](TeamWorkflow.md) and the
[agent tooling guide](AgentTooling.md).
