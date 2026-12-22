# Team workflow

<!-- heavyflow: guidance for the project-bootstrap skill, phase 6. This is
the method the heavyflow skills carry out, so change a rule here only when
the developer decides to, and then say which skill behaviour no longer
matches. Fill in the dates, the base branch, the developers, and the names
of the pull request checks. Write the section "Team and merge gate" from
team.developers and merge.approval, merge.approvals, and merge.requestReview
in the config, keeping only the form that applies. Delete every comment like
this one. -->

**Status:** Agreed on <YYYY-MM-DD> and in use.
**Decision date:** <YYYY-MM-DD>.
**Scope:** How the developers, and the AI agents working for them, branch,
commit, review, merge, and claim work. It applies to every change in this
repository.

## Agreed decisions

| Topic | Decision | Rationale and consequences |
| --- | --- | --- |
| **Branching** | `<main>` is the only long-lived branch and always builds. Every task gets a short-lived branch from `<main>` and returns through a pull request. | The simplest model, and it matches the orchestrator's rule of one branch per sub-session. |
| **Branch names** | `<developer>/<tracker-id>-<short-description>`, with the description in lowercase with hyphens, for example `dev/A1-result-types`. Work without a tracker item omits the ID: `dev/fix-setup-script`. | Shows who owns a branch and which item it implements. |
| **Pull requests and review** | Every change goes through a pull request, including documentation. The pull request is the plan: its description lists the objectives as a checklist, which is ticked off as the work progresses. The `heavyflow:reviewer` agent reviews the work once it is finished; only blocking findings must be fixed, and other findings become checklist items or optional follow-ups. The [merge gate](#merge-gate) decides when it may merge. The author merges. | Routine steps do not wait for anyone, while every change is still reviewed and visible. |
| **Merge method** | Squash merge: each pull request becomes one commit on `<main>`, titled after the pull request. | Task branches of AI sessions often contain many small commits; `<main>` keeps one commit per task. The repository settings allow only squash merges. |
| **Commit messages** | An imperative subject of at most 72 characters, a blank line, and a body explaining why the change is made. Subjects of tracker work start with the tracker ID: `A1: Add result types`. AI-assisted commits end with the agent's `Co-Authored-By` line. Pull request bodies close the item's issue with `Closes #<issue>`, and open with a sentence explaining why the change is made, because the squash commit takes the description as its body. | The squash commit takes the pull request's title, so the ID lands in the history and each change is easy to find by item. |
| **Claiming work** | A developer claims an item by pushing its branch and opening a **draft pull request** titled with the tracker ID before doing the work. The developer is also assigned to the item's issue, whose GitHub Project status becomes `In progress`, and the draft pull request closes that issue. Nobody starts an item that already has an open pull request, an assignee, or `In progress` status. | Makes every claim visible before work starts, without committing directly to `<main>`. |

## Working on a task

The heavyflow skills carry out these steps in Claude Code.

1. **Claim, with `/heavyflow:task-start <ID>`:** it checks that the item's
   issue is open, unassigned, `Todo` on the GitHub Project, has no open pull
   request, and has every dependency closed. It then creates
   `<developer>/<ID>-<short-description>` from `origin/<main>`, pushes an
   empty `<ID>: Start <description>` commit, opens a draft pull request
   titled `<ID>: <summary>` whose body says `Closes #<issue>` and lists the
   objectives as a checklist, and only then assigns the issue and sets its
   Project status to `In progress`, so a failed push claims nothing.
   `/heavyflow:task-start <ID> --check` only reports whether the item is
   ready.
2. **Implement** in small commits whose subjects start with `<ID>: `.
3. **Finish, with `/heavyflow:task-finish`:** it runs the project's
   validation commands, updates current-state guides, runs the
   [repository checks](RepoChecks.md) and, once, the reviewer agent, fixes
   blocking findings, adds the others to the pull request as follow-ups,
   pushes, marks the pull request ready, posts the reviewer's report as a
   comment, and requests the reviews this project asks for, if any.
4. **Merge, with `/heavyflow:task-merge`:** once the gate below is met, it
   asks the developer, squash merges, deletes the branch, cleans up locally,
   and confirms the issue is closed and `Done` on the Project.

Without Claude Code, do the same steps by hand with `git` and `gh`.

## Light workflow

- **The pull request is the plan.** Its description lists the objectives as
  a checklist; agents tick items off and add follow-ups as they go.
- **Agents work freely on their own task branch:** they commit, push, and
  open or update pull requests, issues, and the Project without asking. None
  of this touches `<main>`, and all of it is easy to undo.
- **The reviewer runs once,** when the work is finished. Only `blocking`
  findings must be fixed before merging; `major` and `minor` findings are
  added to the pull request as checklist items or follow-ups, and the
  developer decides which to do.
- **One question per pull request:** the developer says whether to merge.
- **Always asked:** force pushes, `git reset --hard`, `git clean`, and
  deleting branches, which can lose work.
- **Agreed decisions are not re-confirmed** for wording or rationale; only
  genuinely new decisions go to the developer.

## Merge gate

**Developers:** <the GitHub logins in `team.developers`>.

<!-- Keep the one approval form this project chose, and delete the others.

Reviewer report (merge.approval "reviewer", or "auto" with one developer):

- **Approval:** a reviewer report posted on the pull request, unchanged,
  with no `blocking` findings (`Result: clean`). GitHub cannot provide an
  approval for a single developer, because authors cannot approve their own
  pull requests. Later commits that only address follow-ups need no new
  review.

Review by other developers (merge.approval "review", or "auto" with two or
more developers):

- **Approval:** <n> other developer(s) approve the pull request on GitHub,
  and none of them asks for changes in their latest review. An approval
  stays valid after later pushes, as GitHub does by default. The reviewer
  agent's report is still posted, for the reviewers to read.

With "auto", add: the form follows the number of developers in
`team.developers`, and changes when a second developer is added there. -->

- **Approval:** <the form this project chose>.
- **Review requests:** <`/heavyflow:task-finish` asks every other developer
  for a review / asks <logins> / asks nobody; reviews are requested by
  hand>.
- **Checks:** <Locally: the [repository checks](RepoChecks.md) pass on the
  latest commit, run by `/heavyflow:task-merge` on this computer before it
  asks; every check that ran on GitHub has passed, and the ones the config
  requires have run. / On GitHub: every check
  passes on the latest commit, and the required ones have run.>
- **The merge question:** the developer says yes to merging, once per pull
  request.
- **Enforced by GitHub:** <No; the gate holds for merges made with
  `/heavyflow:task-merge` / Yes; a branch protection rule on `<main>`
  requires <what it requires>>.

`/heavyflow:task-merge` checks the gate and refuses to merge when a
condition fails. The settings are `merge.approval`, `merge.approvals`,
`merge.requestReview`, and `team.developers` in `.claude/heavyflow.json`.

## Several items in one pull request

A branch and pull request title carry one main tracker ID. Other items that
the same pull request delivers are listed in its body, each with
`Closes #<issue>`. A pull request that delivers only part of an item says
`Partial: #<issue>` instead, and that issue stays open. When an item is
added to a pull request's body, assign its issue and set its Project status
to `In progress` too, so the claim is visible. The `LinkedIssues` check
verifies these lines.

## Pull request checks

<!-- Name each workflow, when it runs, and whether it must pass. The names
that must pass are merge.requiredChecks in the config. If a workflow skips
documentation-only changes, say so here, and give its entry in the config
the same paths as unlessOnlyPaths. -->

<Locally: the [repository checks](RepoChecks.md) run on the developer's
computer, not on GitHub Actions, by the developer's choice on <YYYY-MM-DD>:
<reason, such as the Actions minutes of a private repository>.
`/heavyflow:task-finish` and `/heavyflow:task-merge` run them. The
`Repository checks` workflow starts by hand only, and no merge waits for it.
/ On GitHub:
the `Repository checks` workflow runs the
[repository checks](RepoChecks.md) on every pull request event and must pass
before merging, by the developer's choice on <YYYY-MM-DD>.>

A required check must have run and succeeded on the pull request's latest
commit. A check that is missing or was skipped has not passed.

## Repository settings

- **Merge options:** only squash merging is allowed; the squash commit takes
  the pull request's title and description, and merged branches are deleted
  automatically.
- **Branch protection:** <what is enforced by GitHub, and what holds by
  agreement>.

## Orchestrators and agents

Orchestrator sessions and their sub-sessions follow this workflow. The
[orchestrator guide](OrchestratorGuide.md) holds this project's facts for
them: sub-session branches follow the naming rule, each sub-session's claim
is its draft pull request, and sub-sessions push and update pull requests
freely, while merging needs the developer's yes.

Related: the [conventions](Conventions.md), the
[development setup guide](DevelopmentSetup.md), and the
[project tracker](ProjectTracker.md).
