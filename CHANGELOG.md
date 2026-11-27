# Changelog

Each release raises `version` in `.claude-plugin/plugin.json` and gets a Git
tag, which projects pin in their pull request workflow.

## 0.1.0 - unreleased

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

Not yet verified against GitHub itself: creating issues and a Project,
setting item dates, the merge, the merge gate with real checks, the Project
views, and the GitHub action. The [validation report](Documentation/Validation.md) says what was
verified and what was not.
