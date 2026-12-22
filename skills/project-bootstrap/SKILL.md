---
name: project-bootstrap
description: Use when a project, new or with existing code, is to be set up with the heavyflow workflow (charter, conventions, decisions, tracker, GitHub issues and Project), when a setup begun earlier is to be continued, when the developer asks what a setup still lacks, when a developer joins a project that a colleague already set up and asks what is left for them to do, or when the files heavyflow generated in a project should be refreshed after a plugin update.
argument-hint: "[phase number | status | refresh]"
---

# Set up a project with heavyflow

The setup has ten phases, 0 to 9, done in order. Each phase ends with a
confirmation point: show the developer what the phase produced and start the
next phase only after they confirm.

The setup records what the developer decides. Propose, explain, and ask;
never settle an open decision yourself, and never write a decision, a date,
or a target the developer did not give.

Arguments: `$ARGUMENTS`. A number runs that phase, again if it was already
done. `status` and `refresh` are described under [status](#status) and
[refresh](#refresh). With no argument, continue with the first phase that is
not completed.

One request is not a phase at all: a developer who says that someone else
set the project up, and asks what is left for them, gets the answer under
[A developer who joins](#a-developer-who-joins), whatever phase the setup
is at.

The setup works for a new project and for one that already has code or
documentation. For the second, phase 0 first understands the project and
writes a survey, and every later phase starts from what exists; the rules
are in `existing-project.md`.

## The plugin's files

The plugin folder is `${CLAUDE_PLUGIN_ROOT}`. The phase files call it
`<plugin>`:

| Path | Content |
| --- | --- |
| `<plugin>/skills/project-bootstrap/phases/` | One instruction file per phase |
| `<plugin>/skills/project-bootstrap/existing-project.md` | Understanding a project that already exists, and the rules that differ for it |
| `<plugin>/templates/` | The files generated into a project |
| `<plugin>/scripts/` | Config, item, merge gate, and setup scripts |
| `<plugin>/checks/Invoke-RepoChecks.ps1` | The repository checks |

Scripts are run as
`powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/<name>.ps1"`,
with the Bash tool, each as a command of its own, with no `cd` in front and
nothing chained after it. A permission rule can then allow them; the
PowerShell tool asks every time a script is started, and refuses when nobody
can answer.

## How to run a phase

1. Find where the setup stands: `setup.completedPhases` in
   `.claude/heavyflow.json`, if the file exists. Tell the developer which
   phase comes next and what it will produce.
2. Read that phase's file in full, and only that one, before starting. If
   the config names a survey in `documents.projectSurvey`, the project
   existed before the setup: also read the survey and the phase's row under
   "Rules for the later phases" in `existing-project.md`.
3. Look first at what the project already has of what the phase produces. For
   each existing piece, offer to keep it, adapt it, or replace it. Never
   overwrite or delete an existing file without the developer's yes. A phase
   the project already satisfies is confirmed with the developer, not done
   again.
4. Do the phase's steps.
5. Show what was produced, as a list of files with one line each, and ask the
   developer to confirm. Change what they ask for and ask again.
6. On their yes, add the phase's number to `setup.completedPhases`, in the
   same edit as the phase's other changes to the config, and commit the
   phase's files with a message that says which phase it was.

A setup can stop after any phase and continue in a later session.

| # | Phase | File | Produces |
| --- | --- | --- | --- |
| 0 | Preflight | `00-preflight.md` | Tool and sign-in checks, the models and effort range, the config |
| 1 | Charter | `01-charter.md` | `AGENTS.md` and `CLAUDE.md` |
| 2 | Conventions and documentation base | `02-conventions.md` | Documentation index, conventions, development setup guide |
| 3 | Architecture and decisions | `03-decisions.md` | One decision document per topic |
| 4 | Decision review | `04-decision-review.md` | The decision review record |
| 5 | Roadmap and tracker | `05-roadmap-tracker.md` | Roadmap, trackers, one-page summary |
| 6 | Workflow documents and tooling | `06-workflow-tooling.md` | Team workflow, guides, settings, optional hook, where the checks run |
| 7 | GitHub | `07-github.md` | Merge settings, milestones, the Project, issues, converted trackers |
| 8 | Project views | `08-project-views.md` | Table, board, and roadmap views |
| 9 | Verification | `09-verification.md` | A report of what is set up |

## Rules in every phase

- **Credentials:** never type, read, ask for, or store a password, token, or
  code. When the GitHub CLI is signed out or lacks a scope, give the
  developer the command to run themselves and wait.
- **Writing to GitHub:** show a dry run or the exact command first, and run
  it only after the developer's yes to that step. A yes to one step does not
  cover the next.
- **Repository creation:** do not create a GitHub repository. When the
  project has none, stop and ask the developer.
- **Files under `.claude/`:** Claude Code asks the developer before an agent
  writes there, which covers the config, the settings, and the hook. That is
  intended: the config holds commands that `/heavyflow:task-finish` runs. So
  change the config once per phase, at its end, and tell the developer that
  an approval prompt is coming. If the write is refused, stop and say so:
  the phase is not complete without it.
- **Templates:** copy the template, fill it from what the developer said and
  what the repository shows, use the project's own names and paths, and
  delete every `<!-- heavyflow: ... -->` comment and every unused
  placeholder. A placeholder left in a document is a defect.
- **Paths:** the templates assume a `Documentation` folder. When the project
  uses another folder or other file names, use those, and record the actual
  paths in the config.
- **Text:** UTF-8 without a byte-order mark, LF line endings, a newline at
  the end of each file.
- **Verified or not:** say which commands you ran and what they printed. Do
  not describe a command as working unless it was run.

## Status

`/heavyflow:project-bootstrap status` reports where the setup stands, for a
project at any point, also one that has never been set up. It changes
nothing.

1. Run the status script:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Get-SetupStatus.ps1" -NoSurvey
   ```

2. If the project has a config and trackers, run the checks and note their
   findings:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/checks/Invoke-RepoChecks.ps1"
   ```

3. If the GitHub CLI is signed in and the config names the repository, run
   the dry runs of `Initialize-GitHubProject.ps1` and
   `Sync-TrackerIssues.ps1`, which change nothing. They say what GitHub
   still lacks: milestones, the Project, its fields, and issues. Lines that
   start with `heavyflow` say why a dry run could not answer yet.
4. Report one row per phase: its state, what exists, what is missing, and
   what needs the developer's decision, such as open proposals and items
   marked `Decision needed`. Then name the next phase and what it will
   produce.
5. If the project has a config, also report the developer's own setup, as
   under [A developer who joins](#a-developer-who-joins).

The script sees whether the pieces exist, not whether their content is
right; say so when a phase is `unconfirmed`.

## A developer who joins

The setup belongs to the project, not to a person: its documents, config,
and settings come with the repository, and its issues and Project are on
GitHub. A developer who joins a project that is already set up does not run
the phases again. What is theirs is a GitHub sign-in with access, and a few
Git settings in their clone.

1. Run the developer check, which only reads:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Get-DeveloperStatus.ps1"
   ```

   If it prints a line that starts with `heavyflow:`, show it and stop: the
   project has no setup to join yet.
2. Report three lists from its output:
   - **In place:** the checks whose state is `ok`, one line each.
   - **For you:** the checks named in `forYou`, each with its `todo`. A
     command that signs in or changes a scope is the developer's to run;
     give it and wait, as the credentials rule says.
   - **For the team:** the checks named in `forTheTeam`, each with its
     `todo` and whom to ask: an owner of the repository or of the Project,
     or the other developers.
   A check whose state is `unknown` could not be answered; say why, from
   its `found`. When the config names no repository or no Project, the
   project's own setup is unfinished, and whoever runs it continues it.
3. The branch prefix is the one thing to set here. If it is missing, ask
   the developer for a short lowercase name and store it, on their answer,
   with `git config --local heavyflow.branchPrefix <name>`.
4. Do not add the developer to `team.developers` yourself. It changes who
   approves a pull request, so the developers decide it together. If the
   developer says the team has agreed, make the change on a branch with the
   team workflow's "Merge gate" section brought in line, and open a pull
   request for the others, as for any other change.
5. Say that the models and the effort range in the config are the
   project's, and that the developer may choose their own for the
   sub-sessions they start, with the Git settings `heavyflow.models`
   (names separated by commas), `heavyflow.minimumEffort`, and
   `heavyflow.maximumEffort`. Set them only if the developer asks, with
   `git config --local`. The reviewer's model and effort stay the
   project's. In the Claude desktop app they may also switch on
   `heavyflow.autoFix` and `heavyflow.autoArchive`, which
   `/heavyflow:task-finish` explains; both are off unless set.
6. Close with where to go next: the documents the config lists in
   `documents.readFirst`, which include the development setup guide with
   the project's own tools; `/heavyflow:task-start <ID> --check` to see
   whether an item is free; and `/heavyflow:orchestrate` to plan work.

## Refresh

`/heavyflow:project-bootstrap refresh` brings the files that came from the
plugin up to date after a plugin update. It changes none of the project's
documents by itself; it proposes corrections where a document describes a
heavyflow command that has since changed.

1. Compare, where the project has them: `.claude/hooks/Protect-Paths.ps1`
   and `.claude/hooks/Test-ProtectPaths.ps1` with the ones in
   `<plugin>/templates/claude/hooks/`, and the release tag in
   `.github/workflows/RepoChecks.yml` with `version` in
   `<plugin>/.claude-plugin/plugin.json`. When that workflow starts on pull
   requests, the repository is private (`gh repo view --json visibility`),
   and the team workflow does not say that the developer chose this, put the
   choice of phase 6, step 8, to them: setups made before version 0.1.8 were
   not asked. Leave a workflow that starts by hand as it is; its triggers
   are the project's choice, not a difference from the template.

   When they choose to run the checks on this computer, change together, in
   one pull request: the workflow's triggers and comment, the entry
   `Repository checks` in `merge.requiredChecks`, and what the team workflow
   and the repository checks guide say. Two things follow, so tell the developer:
   - That pull request no longer starts the check that the base branch's
     config still requires. Merge it with `/heavyflow:task-merge` from the
     checkout of its own branch, whose config no longer requires it.
   - If a branch protection rule requires `Repository checks`
     (`gh api repos/<owner>/<name>/branches/<base branch>/protection`),
     GitHub would refuse every merge from then on. Show the rule and offer
     to take that check out of it, as phase 7 does, before the merge.
2. Compare the allow rules for the heavyflow scripts in
   `.claude/settings.json` with those in
   `<plugin>/templates/claude/settings.json`, and list the rules the
   template has and the settings lack. A script without its rule still
   runs; Claude Code then asks each time. Compare the ask rules the same
   way, with `<baseBranch>` filled in, and list those first: an ask rule
   that is missing means an action the developer should approve, such as
   merging past the gate, may run without a question.
3. Run `Get-WorkflowConfig.ps1` and report any problem it prints. Report it
   too when `merge.requiredChecks` names `Repository checks` and the workflow
   starts by hand only: no pull request can pass the gate. Compare the
   config's keys with `<plugin>/templates/heavyflow.json` and list keys the
   template has and the config lacks, with their defaults. Where a missing
   key is a choice about how the team works, such as `team.developers` or
   the `merge.approval` settings, put the choice to the developer as phase
   6 does, instead of writing the default.
4. Compare what the project's own documents say the heavyflow commands do
   with what they do now: the project tracker, the team workflow, and the
   agent tooling guide against their templates in
   `<plugin>/templates/Documentation/`, and against
   `<plugin>/CHANGELOG.md`. A statement that a plugin update made untrue,
   such as which command sets an item's dates, is listed with the corrected
   sentence. The project's own content in those documents is not compared.
5. Show the differences and ask which to apply. Apply them on a branch and
   open a pull request, as for any other change.
