# Changelog

Each release raises `version` in `.claude-plugin/plugin.json` and gets a Git
tag, `v` followed by the version, which projects pin in their pull request
workflow.

## 0.1.9 - 2026-12-24

- Changed: a task no longer runs unnoticed below its recommended effort. The
  desktop app starts a card at the orchestrator's own effort at most, and
  lowers a higher one without saying so. The orchestrator now names, after
  the cards, each one to raise before you start it, and a task's session
  checks its effort first and waits for you if it is too low.

## 0.1.8 - 2026-12-22

- Changed: the setup asks where the repository checks run, instead of always
  installing a GitHub Actions workflow and requiring it. On your computer is
  recommended for a private repository, where every run on GitHub spends
  Actions minutes; on GitHub for a public one. For a private project that is
  already set up, `/heavyflow:project-bootstrap refresh` asks the same.
- New: `Invoke-RepoChecks.ps1 -PullRequest <number>` checks a pull request
  locally as the workflow on GitHub does, with its title and the issues it
  closes. `/heavyflow:task-finish` runs it before it marks a pull request
  ready, and `/heavyflow:task-merge` before it asks to merge when the checks
  did not run on GitHub.
- Changed: `/heavyflow:project-bootstrap status` says whether the workflow
  runs on pull requests or by hand only, and reports a required check whose
  workflow never runs.

## 0.1.7 - 2026-12-15

- New: `/heavyflow:next-tasks` has the orchestrator post the cards of the
  tasks that can be started again, at the current point of the chat.
- Changed: the next tasks pane only lists the tasks, with the recommended
  model and effort; its pickers and its Start and Remove buttons are gone.
  Start submitted a prompt of the plugin's own, and the desktop app refused
  to start a session on it. The pane opens with `/task-list`, no longer
  with `/next-tasks`, and no longer opens by itself.
- Changed: the row above the message box has two buttons. **Show cards**
  writes `/heavyflow:next-tasks` into the message box for you to send, and
  **List** opens the pane.
- New: say "start A1" and the orchestrator starts the card it already
  posted, without writing the brief again.
- New, off unless you set them, for the Claude desktop app:
  `heavyflow.autoFix` has the app wake a session when its pull request has a
  failed check, a conflict, or a comment, and `heavyflow.autoArchive` has it
  archive a sub-session when its pull request closes. Both are Git settings
  of your own.
- Changed: the merge gate says how many commits were pushed after the
  reviewed one, and `/heavyflow:task-merge` does not ask to merge while one
  of them needs a review. The merge names the commit the gate passed, so
  GitHub refuses it when something was pushed in between.
- Changed: the settings template asks before the desktop app's "Merge when
  ready" and before the GitHub server's merge tool. Both merge without the
  merge gate. Run `/heavyflow:project-bootstrap refresh` to add these rules
  to a project that is already set up.
- Tested with Claude Code 2.1.345.

## 0.1.6 - 2026-12-02

- The next tasks pane draws each task in a box of its own, with the model
  and effort pickers side by side, and says how many tasks are ready.
- While tasks wait to be started, a row above the message box has a
  **Next tasks** button that opens the pane, so a closed pane needs no
  command.

## 0.1.5 - 2026-12-02

- Prototype: a "next tasks" pane beside the chat. The orchestrator posts
  its proposals to it, each with the recommended model and effort, and
  Start there sends the choice to the orchestrator session. Opens with
  `/next-tasks`. Built on Claude Code's function hooks, an early access
  interface; without it, proposals stay in the chat as before.

## 0.1.4 - 2026-11-30

- Each developer can choose their own models and effort range for the
  sub-sessions they start, with the Git settings `heavyflow.models`,
  `heavyflow.minimumEffort`, and `heavyflow.maximumEffort`. They take the
  place of the project's for that developer alone; the reviewer's model and
  effort stay the project's.

## 0.1.3 - 2026-11-29

- [Joining a project](Documentation/JoiningAProject.md): a short guide to
  share with a developer who joins a project that is already set up.

## 0.1.2 - 2026-11-28

- The setup no longer says that the settings and the hook it writes take
  effect only in the next session. Claude Code applies them to the running
  session, so the session that ran the setup can orchestrate right away.
- A developer who joins a project that is already set up can ask what is
  left for them. `Get-DeveloperStatus.ps1` checks their sign-in, their
  access to the repository and the Project, whether `team.developers` names
  them, their branch prefix, and their Git identity, and
  `/heavyflow:project-bootstrap status` reports it: what they do
  themselves, apart from what needs an owner or a team decision.
- `/heavyflow:project-bootstrap refresh` lists permission rules for
  heavyflow scripts that the template has and the project's settings lack.

## 0.1.1 - 2026-11-27

- Shorter paths in the test fixtures, and a test that keeps every path in
  the repository to 75 characters or fewer. The longest was 95; Windows
  refuses a path of 260 or more, so an install below a long profile folder
  could fail.

## 0.1.0 - 2026-11-27

First version.

- Skills: `project-bootstrap`, `orchestrate`, `task-start`, `task-finish`,
  `task-merge`, `tracker-sync`, and `plan-dates`.
- The `reviewer` agent.
- Scripts that read a project's config, tracker items, and merge gate, and
  that set up a GitHub Project and its issues.
- Checks for documentation links, roadmap links, linked issues, and tracker
  integrity, with a GitHub action that runs them on pull requests.
- Templates for a project's documents, settings, protective hook, and pull
  request workflow.
- Tests that need no network: fixtures for the checks, tests of the scripts
  on recorded data, tests of the hook, and integration tests against a
  stand-in for the GitHub CLI.
- Lessons from the first batch of sub-sessions run under an orchestrator:
  `task-merge` no longer lets `gh` remove a sub-session's worktree and
  confirms the Project status after every merge; a required check may be
  exempt for paths such as documentation; briefs tell sub-sessions not to
  wait for checks, to keep shared edits small, and to raise out-of-scope
  changes as questions; routing through the orchestrator's chat is no longer
  marked provisional.
- Item dates: the `plan-dates` skill proposes start and target dates,
  discusses them with the developer, and sets them on the GitHub Project
  with `Set-ItemDates.ps1` after a dry run. The item report shows each
  item's dates and whether it is overdue, and the orchestrator reports
  overdue items and prefers earlier target dates. `task-start` sets an
  item's start date to the day it is claimed, when it has none.
- A project that already has code: phase 0 of the bootstrap reads its
  documentation and, by the developer's choice, its code or their
  explanation, and writes a project survey and a gap report. Later phases
  record what the code already decided as built, and
  `Sync-TrackerIssues.ps1 -AdoptFile` turns existing issues into tracker
  items instead of creating new ones. `/heavyflow:project-bootstrap status`
  and `Get-SetupStatus.ps1` report what a setup has and what it lacks.
- Documentation of finished work: the orchestrator's brief names the
  document in which a sub-session describes what it built, and
  `task-finish` and the reviewer check that it says what is true after the
  change, not what was changed.
- Lessons from the first full run on a real repository:
  - the merge gate reads the reviewer report's whole form and refuses one
    that was summarized or rearranged; `task-finish` posts the report from
    a file, unchanged, and checks the gate's answer; a report is never
    edited, the reviewer is run again;
  - `task-finish` passes the configured reviewer model, and waits for a
    reviewer that runs in the background;
  - each validation command has a `shell`, PowerShell by default, and may
    be written as plain text;
  - an item is ready only when its tracker row is on the base branch;
  - the sync updates an open issue whose tracker row changed;
  - the item report says how many done items it leaves out;
  - briefs that change a decision cover every place that mentions it;
  - `refresh` proposes corrections where a project document describes a
    command that has changed.
- Teams: `team.developers`, `merge.approval`, `merge.approvals`, and
  `merge.requestReview` say who the developers are, what approves a pull
  request, how many approvals it needs, and whom `task-finish` asks for a
  review. Bootstrap phase 6 asks, and phase 7 offers a branch protection
  rule. Approvals are counted per developer, and a request for changes by
  any of them blocks the merge.

First used on a real repository on 2026-11-27, with real GitHub: the setup
with its Project and views, issues, claiming, finishing, the reviewer, the
merge gate, squash merges, the start date, and the adoption of an existing
issue. Not yet verified there: the GitHub action and the pull request
workflow template, required checks from real workflow runs, target dates set
by `plan-dates`, the later phases of setting up a repository that already
has code, approval by other developers' reviews, and the branch protection
rule. The [validation report](Documentation/Validation.md) says
what was verified before that first use.
