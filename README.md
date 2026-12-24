# heavyflow

A Claude Code plugin that packages a workflow for heavy, long-running
projects: decisions are written down and agreed before work is planned, the
plan is a tracker whose items are GitHub issues on a GitHub Project, and an
orchestrator session hands those items to sub-sessions that each claim,
implement, review, and finish one item behind a single merge question.

It has two halves:

- **Setup.** `/heavyflow:project-bootstrap` walks a project from its charter
  to a GitHub Project with issues, in ten phases with a confirmation point
  after each.
- **Execution.** `/heavyflow:orchestrate` plans the work, and
  `/heavyflow:task-start`, `/heavyflow:task-finish`, and
  `/heavyflow:task-merge` carry one tracker item from claim to merge.

## Requirements

- Windows, with Windows PowerShell 5.1. The scripts also avoid everything
  PowerShell 7 lacks, but only Windows is supported and tested.
- Git for Windows, including Git Bash: the skills run the plugin's scripts
  through Claude Code's Bash tool, where a permission rule can allow them.
  Claude Code's PowerShell tool asks every time a script is started.
- The GitHub CLI (`gh`) 2.72 or newer, signed in with the `project` scope:
  `gh auth refresh -s project`.
- Claude Code. Tested with version 2.1.345, the one the Claude desktop app
  ran on 2026-12-15.
- A project on GitHub. The workflow uses issues, pull requests, and a GitHub
  Project.

## Install

The repository is both the plugin and its marketplace.

From GitHub:

```powershell
claude plugin marketplace add MetalCarlosR/heavyflow
claude plugin install heavyflow@heavyflow
```

From a local clone, which loads the plugin in place so that edits apply at
the next session start:

```powershell
claude plugin marketplace add <path to the clone>
claude plugin install heavyflow@heavyflow
```

The install is at user scope, so the plugin is available in every project
and in every Git worktree a sub-session works in. To try it for one session
without installing: `claude --plugin-dir <path to the clone>`.

Update with `claude plugin update heavyflow@heavyflow`. A new version is
picked up when `version` in `.claude-plugin/plugin.json` changes; see the
[changelog](CHANGELOG.md).

## Setting up a project

In the project's folder, run `/heavyflow:project-bootstrap`. It can stop
after any phase and continue in a later session.
`/heavyflow:project-bootstrap status` shows at any time what is in place
and what is still missing, without changing anything.

| # | Phase | Produces |
| --- | --- | --- |
| 0 | Preflight | Tool and sign-in checks, the models and effort range you choose, the config |
| 1 | Charter | `AGENTS.md`, and a `CLAUDE.md` that includes it |
| 2 | Conventions | Documentation index, conventions, development setup guide |
| 3 | Architecture and decisions | One decision document per topic, agreed apart from proposed |
| 4 | Decision review | A pass over every decision and proposal |
| 5 | Roadmap and tracker | Milestones, and a tracker with IDs, dependencies, and milestones |
| 6 | Workflow and tooling | Team workflow, guides, permission settings, optional hook, where the checks run |
| 7 | GitHub | Merge settings, milestones, the Project and its fields, one issue per item |
| 8 | Project views | Table, board, and roadmap views, created in the browser |
| 9 | Verification | A report of what is set up |

### A repository that already has code

The same command sets up a project that already exists. Phase 0 then starts
by understanding it:

- It reads the documentation, the build files, and the recent Git history.
- If that leaves the project unexplained, it asks you to choose: let it read
  the whole code, with the size of that read stated first; explain the
  project yourself in text; or explain first and let it read only the parts
  that stay unclear.
- It writes what it learned as a project survey, which you correct, and a
  gap report: for each phase, what the project already has, what is missing,
  and what needs your decision.

The later phases then start from what exists. What the code already decided
is recorded as built for you to confirm, not decided again. The tracker
lists the work still to do, and finished work only where open work depends
on it. Issues that already exist can become tracker items and keep their
number and text, instead of being created again.

The bootstrap never types, reads, or stores a credential; you sign in to the
GitHub CLI and the browser yourself. Before anything is written to GitHub it
shows a dry run and waits for your yes. It does not create a GitHub
repository.

### More than one developer

The plugin works for one developer and for a team. Bootstrap phase 6 asks
how your team approves pull requests, and records the answers in
`.claude/heavyflow.json`:

| Setting | Meaning |
| --- | --- |
| `team.developers` | The GitHub logins of the developers. A bot or a reader with access to the repository does not count unless you list it. |
| `merge.approval` | `reviewer`: the reviewer agent's report approves. `review`: other developers approve on GitHub. `auto`, the default: a review once there are two or more developers. |
| `merge.approvals` | How many developers must approve. |
| `merge.requestReview` | Whom `/heavyflow:task-finish` asks for a review: every other developer, nobody, or the logins you list. |

One developer runs the setup; the others do not run it again, because
everything it produces is shared through the repository and GitHub. Each
other developer installs the plugin, signs in to the GitHub CLI, and sets
their own branch prefix. To see what is still missing on their side, they
ask in the project, in plain words or with
`/heavyflow:project-bootstrap status`. The answer lists what they do
themselves, such as the sign-in and the branch prefix, apart from what needs
someone else: write access to the repository or the Project, or the team's
agreement to list them in `team.developers`.
[Joining a project](Documentation/JoiningAProject.md) is a short guide to
share with them: what the setup did, what they do once, and the daily work.

Issue assignees and the Project's status show who has claimed what, and
nobody's session starts an item that is someone else's. Phase 7 can add a
branch protection rule if you want GitHub itself to enforce the gate.

## Working with it

| Command | Use it to |
| --- | --- |
| `/heavyflow:orchestrate` | Make a session the project's orchestrator: see what is in progress, ready, and blocked, and hand ready items to sub-sessions with a recommended model and effort. |
| `/heavyflow:next-tasks` | In the orchestrator session: post the cards of the tasks that can be started again, at the current point of the chat. |
| `/heavyflow:task-start <ID>` | Claim a tracker item: check it is ready, create its branch, open its draft pull request, assign its issue, set its start date. `--check` only reports. |
| `/heavyflow:task-finish` | Run the project's validation commands, the checks, and the reviewer once; mark the pull request ready. |
| `/heavyflow:task-merge [number]` | Check the merge gate, ask you once, squash merge, and clean up. |
| `/heavyflow:tracker-sync` | Give tracker rows added later their issues and Project items. |
| `/heavyflow:plan-dates [IDs or milestone]` | Propose start and target dates for items, discuss them with you, and set them on the GitHub Project after a dry run and your yes. |

The `heavyflow:reviewer` agent reviews a branch in four areas: boundaries,
documentation and tracking, conventions, and correctness. It carries no
project rules of its own; it reads the documents your project's config
lists.

### Finding the next tasks again

A card the orchestrator proposes scrolls away as the conversation goes on,
most of all while several tasks run at once. You can still reach the
proposals:

- `/heavyflow:next-tasks` has the orchestrator post the cards again, at the
  current point of the chat. It checks first which tasks can still be
  started, so a card it posts is one you can start. This takes a turn of
  the orchestrator, not an instant.
- You do not need the card to start its task: tell the orchestrator, for
  example "start A1", and it starts that same card.
- While tasks wait to be started, a row above the message box says how
  many. **Show cards** there writes `/heavyflow:next-tasks` into the
  message box for you to send, and **List** opens a pane that lists the
  tasks with the recommended model and effort. `/task-list` opens the same
  pane.

The pane and the row only inform: a task starts from its card, or when you
say so in the chat.

The row and the pane are a prototype. They use Claude Code's function
hooks, an early access interface that may change between Claude Code
releases; their tests pass on version 2.1.345. Where the hooks do
not load, nothing else changes: the proposals are in the chat as before,
and `/heavyflow:next-tasks` works without them. Their code is
`hooks/register.tsx`, and its tests run with `claude plugin test .`.

### Pull requests that look after themselves

In the Claude desktop app, two Git settings of your own have the app look
after a sub-session's pull request once it is ready. Both are off unless you
set them:

- `git config --local heavyflow.autoFix true`: the app wakes the session to
  fix a failed check, a conflict, or a review comment, and the reviewer
  looks again at what it pushed.
- `git config --local heavyflow.autoArchive true`: the app archives the
  session and removes its worktree once the pull request is merged or
  closed. Files there that Git does not track can be lost.

Neither merges anything. The app also has a "Merge when ready" switch;
heavyflow does not use it, because it merges without your yes at that moment
and without the merge gate.

What is always asked, whatever else is automated: the merge of each pull
request, and every force push, `git reset --hard`, `git clean`, and branch
deletion.

## What a project holds

The plugin holds the method. Each project holds its own facts:

- `.claude/heavyflow.json`: the repository and Project, the trackers, the
  document paths, the build and test commands, the models and effort range,
  and the paths agents must not edit. The
  [schema](schema/heavyflow.schema.json) documents every key, and
  [the template](templates/heavyflow.json) shows them all.
  Claude Code asks you before an agent writes anything under `.claude/`, so
  you approve each change to this file. That is intended: it holds commands
  that `/heavyflow:task-finish` runs.
- Its documents, written from the [templates](templates/Documentation).
- `.claude/settings.json`, with the permission rules.
- Optionally, a protective hook in `.claude/hooks/`, which blocks agent
  edits to the paths the config lists.
- `.github/workflows/RepoChecks.yml`, which runs the checks through this
  repository's GitHub action: on every pull request, or only when you start
  it by hand. The setup asks which; see [Checks](#checks).
- Your branch prefix, as the Git setting `heavyflow.branchPrefix`.
- Optionally, your own models and effort range for the sub-sessions you
  start, as the Git settings `heavyflow.models`, `heavyflow.minimumEffort`,
  and `heavyflow.maximumEffort`. They take the place of the project's for
  you alone. The reviewer's model and effort are the project's for
  everyone.

## Checks

The plugin's checks are about the workflow, not about a language:

| Check | Rule |
| --- | --- |
| `DocumentationLinks` | Every relative link and anchor in the project's documents resolves. |
| `TrackerIntegrity` | Tracker IDs are unique, dependencies exist and do not form a cycle, and milestones are known. |
| `RoadmapLinks` | Every tracker item links an issue whose dependencies and milestone match it. |
| `LinkedIssues` | A task branch's pull request is titled with its tracker ID and closes its issue. |

A project adds checks of its own, such as rules about which code may use
what, in a folder its config names.

The setup asks where the checks run for a pull request:

- **On your computer**, recommended for a private repository.
  `/heavyflow:task-finish` and `/heavyflow:task-merge` run them, and nothing
  runs on GitHub by itself. By hand, in a checkout of the pull request's
  branch: `checks/Invoke-RepoChecks.ps1 -PullRequest <number>`.
- **On GitHub**, for every pull request. The merge gate waits for the
  result. In a private repository every run spends minutes of your account's
  monthly GitHub Actions allowance; in a public one they are free.

To change it later, edit two places together: the `pull_request` trigger in
`.github/workflows/RepoChecks.yml`, and `Repository checks` in
`merge.requiredChecks` of the config. Required without the trigger, no pull
request can pass the gate; `/heavyflow:project-bootstrap status` reports
that. `/heavyflow:project-bootstrap refresh` can make the change for you.

In a project's workflow:

```yaml
- uses: actions/checkout@v4
- uses: MetalCarlosR/heavyflow@v0.1.9
```

## Preferences

[preferences/CLAUDE.md](preferences/CLAUDE.md) is an example of user-level
preferences that fit this workflow. Copy what you want into your own
`~/.claude/CLAUDE.md`; the plugin never writes there.

## Developing the plugin

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/Invoke-PluginTests.ps1
claude plugin validate .
```

The tests need no network and no GitHub account. The scripts' decisions are
tested on recorded data, and the integration tests run the scripts in a
scratch project against a stand-in for the GitHub CLI, kept in
`tests/FakeGh`.

To run the skills themselves without GitHub, create that scratch project and
start Claude Code in it with the plugin loaded for the session:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/New-ScratchProject.ps1 -Path <an empty folder>
```

It prints the lines that put the stand-in `gh` first on `PATH`. In the
scratch project, item `A1` is ready to start, `A2` waits for it, and `B1`
needs a decision; pushes go to a bare repository beside it.

[Documentation/Design.md](Documentation/Design.md) records the design and
the decisions behind it, and
[Documentation/Validation.md](Documentation/Validation.md) what was verified
before the first release and what was not.

## Licence

MIT; see [LICENSE](LICENSE). You may use and build on heavyflow as long as
the copyright notice, which credits its author, Carlos Romero, is kept.
