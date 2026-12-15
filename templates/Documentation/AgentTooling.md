# Agent tooling

<!-- heavyflow: guidance for the project-bootstrap skill, phase 6. Describe
what this project actually has: leave out the hook section when no hook was
installed, and list the permission rules as they are in
.claude/settings.json. Delete every comment like this one. -->

**Status:** Current guide, created <YYYY-MM-DD>.
**Scope:** What Claude Code sessions have in this repository: the heavyflow
plugin, the project's config and settings, the protective hook, the reviewer
agent, and the task commands. How these fit into the pull request pipeline
is described in the [team workflow](TeamWorkflow.md).

## The heavyflow plugin

The task commands, the reviewer agent, the orchestrator procedure, and the
checks come from the heavyflow plugin, version <version>. It is installed
per developer, not stored in this repository; the
[development setup guide](DevelopmentSetup.md#heavyflow-plugin) says how.

`.claude/heavyflow.json` holds the project facts the plugin needs: the
repository and the GitHub Project, the trackers, the document paths, the
validation commands, the models, and the protected paths. Change project
facts there, not in the plugin.

## Settings and permissions

`.claude/settings.json` is shared by every session. Personal overrides go in
`.claude/settings.local.json`, which Git ignores.

| List | Commands |
| --- | --- |
| **Allow** (no prompt) | The project's validation commands; read-only Git commands; `git push` to a task branch; read-only GitHub CLI commands; GitHub CLI commands that open or update pull requests, issues, and Project items; the heavyflow scripts that only read; the repository checks; and `gh pr merge`, which agents run only after the developer answers the merge question in the session. |
| **Ask** (the developer approves each one) | `gh pr merge` with `--admin`, `--auto`, `--merge`, or `--rebase`; the desktop app's "Merge when ready" and the GitHub server's merge tool, which would merge past the merge gate; pushes that name `<main>`; force, delete, mirror, and prune pushes; `git reset --hard`, `git clean`, and deleting local branches. |

`gh pr merge` is allowed without a prompt because `/heavyflow:task-merge`
asks the developer in the session first; a prompt would repeat a yes already
given. Move the rule to the ask list to have both.

The heavyflow scripts and the checks are allowed for the Bash tool only, and
the skills run them there. Claude Code's PowerShell tool asks every time a
script is started, whatever the rules say.

## Protective hook

`.claude/hooks/Protect-Paths.ps1` runs before every file edit or write by an
agent and blocks, with a message naming the rule, any change to the paths
listed in `protectedPaths` of `.claude/heavyflow.json`:

- <pattern>: <reason>

It protects this project's checkouts, including Git worktrees and
submodules, and blocks an edit it cannot resolve. It guards file edits only;
shell commands can still reach these paths, and the reviewer covers the
rest. `.claude/hooks/Test-ProtectPaths.ps1` tests it.

## Reviewer agent

`heavyflow:reviewer` reviews a branch against `<main>`. It uses read-only
tools, runs the repository checks first, and reviews four areas against the
documents listed in `documents.reviewAgainst` of the config: boundaries,
documentation and tracking, conventions, and correctness.

Its report has a fixed form, which `/heavyflow:task-finish` posts on the
pull request and `/heavyflow:task-merge` reads:

```text
Reviewed <full commit SHA> on <model> against <main>
Rules read: <files>

## Boundaries
- [blocking|major|minor] <file>:<line>: <problem> - <fix>

## Documentation and tracking
## Conventions
## Correctness

Result: clean
```

| Severity | Meaning |
| --- | --- |
| `blocking` | Breaks an agreed rule or decision, a repository check failed, or a correctness bug. |
| `major` | Likely to cause problems or rework; added to the pull request as a follow-up for the developer to decide. |
| `minor` | Polish that can wait. |

The last line is `Result: clean` when there are no blocking findings, and
`Result: changes needed` otherwise.

## Task commands

| Command | Does |
| --- | --- |
| `/heavyflow:task-start <ID>` | Checks the item is ready, creates its branch, pushes, opens the draft pull request, then assigns the issue, sets it `In progress`, and sets its start date to today when it has none. `--check` only reports readiness. |
| `/heavyflow:task-finish` | Runs the validation commands, updates current-state guides, runs the checks and the reviewer once, fixes blocking findings and adds the others to the pull request as follow-ups, pushes, marks the pull request ready, and posts the review. Works on branches without a tracker ID too, skipping the issue steps. |
| `/heavyflow:task-merge [number]` | Checks the [merge gate](TeamWorkflow.md#merge-gate), asks the developer, squash merges, deletes the branch, and confirms the issues are closed and `Done`. |
| `/heavyflow:tracker-sync` | Gives tracker rows added later their issues and Project items, after a dry run. |
| `/heavyflow:plan-dates [IDs or milestone]` | Proposes start and target dates for items, discusses them with the developer, and sets them on the Project after a dry run and their yes. |
| `/heavyflow:orchestrate` | Makes the session the project's orchestrator. |

The commands push and update pull requests without asking, as the
[light workflow](TeamWorkflow.md#light-workflow) allows. Merging waits for
the developer's yes to the one merge question, which also covers deleting
the merged branch; every other branch deletion still asks.

Related: the [team workflow](TeamWorkflow.md), the
[orchestrator guide](OrchestratorGuide.md), and the
[repository checks](RepoChecks.md).
