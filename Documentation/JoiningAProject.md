# Joining a project that uses heavyflow

A guide for a developer who joins a project that a colleague has already set
up with heavyflow. It covers what the setup did, what you do once, and how
the daily work goes.

heavyflow is a plugin for Claude Code. You type its commands, such as
`/heavyflow:task-start`, in a Claude Code session opened in the project's
folder.

## What the setup already did

One developer ran `/heavyflow:project-bootstrap` once. You do not run it
again: everything it produced is shared through the repository and GitHub.

| Where | What is there |
| --- | --- |
| The repository | The charter (`AGENTS.md`), the conventions, one decision document per topic, the roadmap, and the tracker: a table of work items, each with an ID such as `A1`, a milestone, and the items it depends on. |
| `.claude/` in the repository | `heavyflow.json`, with the project's facts: the repository and Project, the build and test commands, who the developers are, and how pull requests are approved. `settings.json`, with the permission rules. |
| GitHub | One issue per tracker item, and a GitHub Project with a table, a board, and a roadmap view. |

The tracker document is the plan. The issues and the Project show its live
state: who has claimed what, and what is done.

## What you do once

You need Windows, Git for Windows, the GitHub CLI 2.72 or newer, and Claude
Code. Your colleague gives you write access to the repository and to the
GitHub Project; these are two separate settings on GitHub.

1. Get your team's project, the one you will work in: clone its
   repository, or pull if you already have it. This is not the heavyflow
   repository; the plugin itself needs no clone.
2. Install the plugin, from any folder. Claude Code fetches it from GitHub
   and keeps its own copy:

   ```powershell
   claude plugin marketplace add MetalCarlosR/heavyflow
   claude plugin install heavyflow@heavyflow
   ```

3. Sign in to the GitHub CLI, with the scope that GitHub Projects need:

   ```powershell
   gh auth login
   gh auth refresh -s project
   ```

4. Open Claude Code in the project's folder and ask:

   > The setup was made by my colleague. What is left for me?

   `/heavyflow:project-bootstrap status` asks the same. The answer has
   three lists: what is in place, what you do yourself, and what you need
   from your colleague.

   | It checks | If it is missing |
   | --- | --- |
   | The GitHub CLI and your sign-in | You run the command it gives. |
   | Write access to the repository and the Project | You ask their owner. |
   | Your login in the config's list of developers | The team agrees and adds it in a pull request. |
   | Your branch prefix, a short name in front of your branch names | You give a name and the session stores it. |
   | Your Git user name and email | You set them. |

5. Read the documents the answer names, starting with `AGENTS.md`. The
   development setup guide lists the tools the project itself needs.

## The daily work

One tracker item becomes one branch and one pull request. Four commands
carry it from start to merge:

| Step | Command | What happens |
| --- | --- | --- |
| 1. Claim | `/heavyflow:task-start A1` | Checks that the item is free and that what it depends on is done. Creates your branch, opens a draft pull request, assigns the issue to you, and sets it to in progress on the Project. With `--check` it only reports. |
| 2. Work | | You and Claude implement the item on that branch. |
| 3. Finish | `/heavyflow:task-finish` | Runs the project's build and test commands, the repository checks, and a reviewer agent. Marks the pull request ready and, if the team chose so, asks the other developers for a review. |
| 4. Merge | `/heavyflow:task-merge` | Checks that everything required has passed, asks you once, squash merges, and cleans up. |

To see the whole picture, or to run several items at once, use
`/heavyflow:orchestrate`. It shows what is in progress, ready, and blocked,
and can hand ready items to separate sessions, each of which works through
the four steps above.

Two developers do not collide: an item that has an assignee, an open pull
request, or the status in progress is someone's, and `task-start` refuses
it.

## Adding new work

New work is added to the tracker, not typed into GitHub by hand.

1. If the work needs a decision that is not written down yet, write the
   decision document first and agree it with the other developers.
2. Add a row per item to the tracker document: a new ID, the item's text, a
   milestone, the IDs it depends on, a reference to the decision it
   implements, and an empty issue cell.
3. Run `/heavyflow:tracker-sync`. It shows a dry run of the issues it would
   create. On your yes it creates them, adds them to the Project, and writes
   the issue links into the tracker, on a branch.
4. Merge that branch's pull request like any other. Until it is merged, the
   new items cannot be started.
5. Run `/heavyflow:plan-dates` to give the new items start and target
   dates, so that they show on the roadmap view.

This works for one item and for a large batch. A new tracker section or a
new milestone needs a small addition to the config or the Project first;
`tracker-sync` says which.

## Your own models and effort

The project's config names the models and the effort range the orchestrator
recommends from. They are shared. To use others for the sub-sessions you
start, set your own; nobody else is affected:

```powershell
git config --local heavyflow.models "<model>, <model>"
git config --local heavyflow.minimumEffort <effort>
git config --local heavyflow.maximumEffort <effort>
```

Efforts are `low`, `medium`, `high`, `xhigh`, and `max`. With `--global`
instead of `--local`, a setting holds for every project on your machine.
The reviewer agent's model and effort stay the project's for everyone,
because its report can be what approves a pull request. The model of the
session you type in is your own choice in Claude Code, as always.

## Pull requests that look after themselves

In the Claude desktop app, two settings have the app look after a session's
pull request once `/heavyflow:task-finish` has made it ready. Both are off
unless you set them, and they affect only your own sessions:

```powershell
git config --local heavyflow.autoFix true
```

The app wakes the session when a check fails, the branch conflicts, or
someone comments. The session fixes what belongs to its task, has the
reviewer look again, and reports. Anything else it raises with you.

```powershell
git config --local heavyflow.autoArchive true
```

The app archives a sub-session once its pull request is merged or closed,
and removes its worktree. Files there that Git does not track can be lost.

The app may ask you to approve each switch. Neither one merges anything:
you are still asked before every merge.

## What is always asked

Whatever else is automated, a session asks you before it merges a pull
request, force pushes, runs `git reset --hard` or `git clean`, or deletes a
branch. It never types, reads, or stores a password or token; you sign in
yourself.

How a pull request is approved is the team's choice, recorded in the
project's team workflow document: by the reviewer agent's report, or by a
review from another developer.

## Keeping the plugin up to date

```powershell
claude plugin update heavyflow@heavyflow
```

Restart Claude Code afterwards. The [changelog](../CHANGELOG.md) says what
each version changed, and the [README](../README.md) describes the plugin
as a whole.
