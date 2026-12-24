# heavyflow plugin design

**Status:** Approved by the developer on 2026-11-27, with the decisions
recorded under [decisions taken](#decisions-taken). No decision is open. The
[README](../README.md) describes what is built.
**Date:** 2026-11-27.
**Scope:** A Claude Code plugin, named `heavyflow`, that packages a project
workflow for heavy, long-running projects, so that it can be installed in any
project. This document fixes the plugin's layout, skills, reviewer agent,
scripts, templates, per-project configuration file, installation, and
publication.

The workflow was first used in a private project, called "the source
project" here. This repository will be public, so nothing in it names that
project or its contents; the file-by-file record of what was taken from it
is kept outside this repository. Examples use placeholders such as
`<owner>`, `<repository>`, and tracker IDs such as `A1`.

## Summary

The workflow has two halves, and the plugin covers both:

- **Setup:** document the project (charter, conventions, architecture and
  decision documents), review and agree the decisions, write an
  implementation tracker with IDs, dependencies, and milestones, turn it into
  GitHub issues, and create a GitHub Project with its fields and views.
- **Execution:** an orchestrator session plans work and proposes sub-sessions
  as cards with a recommended model and effort; each sub-session claims,
  implements, and finishes one tracker item in its own worktree; a reviewer
  agent runs once; the developer answers one merge question per pull request.

The content is split into three layers:

| Layer | Holds | Lives in |
| --- | --- | --- |
| **Method** | Skills, the reviewer agent, scripts, the checks, and document templates. Nothing in it names a project. | This plugin |
| **Personal preferences** | How a developer likes agents to work, in any project. | Each developer's user-level `CLAUDE.md`. `preferences/CLAUDE.md` is an example to copy from by hand. |
| **Project facts** | Repository and Project identifiers, tracker files, build and test commands, document paths, models, language-specific checks, protected paths. | Each project: its documents, generated from the templates, and one small config file, `.claude/heavyflow.json` |

## Claude Code facts this design relies on

Checked on 2026-11-27 against the current documentation at
`code.claude.com/docs` (plugin manifest reference, plugin components, install,
loading, marketplace, and command references; skills; hooks). Claude Code
2.1.319, GitHub CLI 2.103, and Windows PowerShell 5.1 are installed on the
development machine; PowerShell 7 is not.

| Fact | Consequence for the design |
| --- | --- |
| A plugin is a folder with an optional `.claude-plugin/plugin.json`; components sit in default folders at the plugin root: `skills/<name>/SKILL.md`, `agents/*.md`, `hooks/hooks.json`. | The layout below uses only default locations. |
| A plugin skill is run as `/<plugin>:<skill>`. The skills page says the bare `/<skill>` also works when no other command has that name. An agent is named `<plugin>:<agent>`. | Commands read `/heavyflow:task-start`. The bare form is checked during the build. |
| `${CLAUDE_PLUGIN_ROOT}` is replaced with the plugin's install path in skill and agent text. It is not an environment variable of the commands Claude runs. | Skills write script paths with `${CLAUDE_PLUGIN_ROOT}`. |
| Plugin agents accept `model`, `effort`, `tools`, and `disallowedTools`; `permissionMode`, `hooks`, and `mcpServers` are ignored. | The reviewer needs only supported fields. |
| A plugin's hooks are registered in every session that loads the plugin and fire whether or not its skills are used. | See [the protective hook](#protective-hook). |
| The plugin layout has no component for permission rules. | Permission rules stay in each project's `.claude/settings.json`, generated from a template. |
| A `CLAUDE.md` at the plugin root is not loaded, and validation warns about it. | The example preferences are in `preferences/CLAUDE.md`. |
| A repository can be its own marketplace: `.claude-plugin/marketplace.json` lists the plugin with `"source": "./"`. A marketplace is added from a local folder or a Git repository. | One repository serves as plugin and marketplace. |
| A plugin from a marketplace added from a local folder loads in place; edits apply at the next session start or `/reload-plugins`. A plugin from a Git marketplace is copied into a cache, and an update is detected by its version: the manifest's `version` if set, otherwise the commit. | See [install and update](#install-and-update). |
| Install scopes: user (every project on the machine), project (`.claude/settings.json`; each collaborator installs once per clone), and local. | User scope is the default recommendation. |
| `claude plugin validate <folder> --strict` checks a plugin; `claude --plugin-dir <folder>` loads one for a single session. | Both are used in the phase 2 validation. |
| Files in a plugin's `bin/` folder are put on the shell's `PATH`, but claude.ai and Cowork refuse a plugin that has one. | No `bin/` folder; scripts are called by path. |
| Claude Code watches the settings files and applies most edits to the running session, including `permissions` and `hooks`, also for a project `.claude/settings.json` created during the session (settings page, "When edits take effect"). Seen in a project: the hook blocked an edit in the session that had installed it. | The session that ran the setup can orchestrate right away. Phases 6 and 9 say so; an earlier text said the next session, which made an orchestrator advise against continuing. |
| Observed during the build: Claude Code treats files under `.claude/` as sensitive and asks the developer before an agent writes one, also in the mode that accepts edits. | The config stays in `.claude/`: it holds commands that `task-finish` runs and the hook's rules, so an approval on each change is wanted. The bootstrap changes it once per phase. |
| Observed during the build, not documented: the PowerShell tool refuses to start a script, whether called directly or through a nested `powershell`, even when a permission rule matches the command exactly. The Bash tool runs the same command when a rule allows it. | The skills run the plugin's scripts with the Bash tool, and the settings template allows them for that tool only. |

## Layout

```text
heavyflow/                          the repository; the local folder may keep its name
├── .claude-plugin/
│   ├── plugin.json                 name, description, version, author, licence
│   └── marketplace.json            lists this plugin with "source": "./"
├── README.md                       what it is, requirements, install, update, first use
├── CHANGELOG.md
├── LICENSE
├── action.yml                      GitHub action: runs the checks in a project's pull requests
├── Documentation/
│   └── Design.md                   this document
├── skills/
│   ├── project-bootstrap/
│   │   ├── SKILL.md                phase list, rules, resume logic
│   │   ├── existing-project.md     understanding a project that exists
│   │   └── phases/                 one file per phase, read when reached
│   ├── orchestrate/
│   │   ├── SKILL.md                role, rules, session procedure, limits
│   │   ├── briefing.md             cards, brief template, two-step start
│   │   └── questions-and-merging.md   routing through the orchestrator's chat
│   ├── task-start/SKILL.md
│   ├── task-finish/SKILL.md
│   ├── task-merge/SKILL.md
│   ├── tracker-sync/SKILL.md
│   ├── plan-dates/SKILL.md
│   └── next-tasks/SKILL.md
├── agents/
│   └── reviewer.md                 heavyflow:reviewer
├── hooks/                          function hooks: the next tasks row and pane (prototype)
│   ├── hooks.json
│   ├── register.tsx
│   └── register.test.tsx
├── types/index.d.ts                the values the hooks module keeps
├── scripts/                        run from the plugin by the skills
│   ├── Common.ps1                  config, tracker parsing, GitHub helpers
│   ├── SetupCommon.ps1             planning and text helpers of the setup scripts
│   ├── SetupStatus.ps1             the file survey, the state of each phase, one developer's own setup
│   ├── Get-SetupStatus.ps1
│   ├── Get-DeveloperStatus.ps1
│   ├── Get-WorkflowConfig.ps1
│   ├── Get-WorkflowItem.ps1
│   ├── Test-MergeGate.ps1
│   ├── Initialize-GitHubProject.ps1
│   ├── Sync-TrackerIssues.ps1
│   └── Set-ItemDates.ps1
├── checks/
│   ├── Common.ps1
│   ├── Invoke-RepoChecks.ps1
│   ├── Checks/                     DocumentationLinks, RoadmapLinks,
│   │                               LinkedIssues, TrackerIntegrity
│   └── Tests/                      fixture runner and fixtures
├── templates/                      files generated into a project
│   ├── heavyflow.json
│   ├── AGENTS.md
│   ├── Documentation/              document templates
│   ├── claude/                     settings.json, and the hook with its test
│   └── github/                     pull request workflow
├── schema/
│   └── heavyflow.schema.json
├── preferences/
│   └── CLAUDE.md                   example user-level preferences
└── tests/
    ├── Invoke-PluginTests.ps1      runs every script, check, and hook test
    ├── ScriptTests.ps1             tests of the scripts' shared functions
    ├── Data/                       recorded GitHub data for the script tests
    └── FakeGh/                     a stand-in for the GitHub CLI, for end-to-end runs
```

Names follow the source project's convention where the tool does not fix
them: PascalCase for documents and `Verb-Noun.ps1` for scripts. Folder names
that Claude Code defines (`skills`, `agents`) keep their own spelling.

## Skills

| Skill | Typed as | Purpose | Trigger |
| --- | --- | --- | --- |
| `project-bootstrap` | `/heavyflow:project-bootstrap [phase or status]` | Walks the setup phases, with a confirmation point after each, for a new project or one that already has code. `status` reports what is in place and what is missing. | The developer asks to set up a project with this workflow, to continue a setup already begun, or what a setup still lacks. |
| `orchestrate` | `/heavyflow:orchestrate` | Makes the session the project's orchestrator: it reports state, chooses ready work, proposes sub-sessions, reviews their results, and reports to the developer. | A session is started as the orchestrator. |
| `task-start` | `/heavyflow:task-start <ID> [--check]` | Claims a tracker item, sets up its branch and draft pull request, and sets its start date to today when it has none. | Starting work on a tracker item; a brief says "Start with". |
| `task-finish` | `/heavyflow:task-finish` | Validates, documents, checks, reviews once, and marks the pull request ready. | The implementation on a task branch is complete. |
| `task-merge` | `/heavyflow:task-merge [number]` | Checks the merge gate, asks the one merge question, squash merges, and cleans up. | A ready pull request is to be merged. |
| `tracker-sync` | `/heavyflow:tracker-sync` | Creates the issues and Project items for tracker rows that have none, after a dry run, and writes their links into the tracker. | Rows were added to a tracker after the first conversion. |
| `plan-dates` | `/heavyflow:plan-dates [IDs or milestone]` | Proposes start and target dates for items, discusses them with the developer, and sets them on the Project after a dry run and their yes. | Items need dates, a date must move, or items are overdue. |
| `next-tasks` | `/heavyflow:next-tasks` | Posts the cards of the tasks that can be started again, at the current point of the chat, after checking which still can. Starts nothing. | The cards scrolled out of sight; the developer asks to see the proposals again. |

Every skill first reads the project's config with `Get-WorkflowConfig.ps1`
and stops with a clear message when the file or a value it needs is missing.
Agents may run the three task skills when a brief tells them to.

### `project-bootstrap`

Each phase ends by showing what it produced and asking the developer to
confirm before the next phase starts. Progress is recorded in the config
file, so a setup can continue in a later session. Each phase first looks at
what the project already has and offers to keep, adapt, or skip it, so the
skill also serves a project that already has documents or issues.

For a project that already has code, phase 0 first understands it. It reads
the documentation, the build files, and the recent history. Where that
leaves the project unexplained, the developer chooses how the rest is
learned: a full read of the code, whose size is stated first and which
sub-agents do where the environment has them; their own explanation; or
both. The result is a survey document, which later sessions read, and a gap
report per phase. The later phases then follow the rules in
`existing-project.md`: what the code already decided is recorded as built
and confirmed, not decided again; the tracker lists work still to do; and
existing issues are adopted rather than created again.

`/heavyflow:project-bootstrap status` gives the same per-phase report at any
time, from `Get-SetupStatus.ps1`, the checks, and the dry runs of the two
setup scripts. It changes nothing.

The setup belongs to the project, so a second developer does not run it.
What each developer brings is checked by `Get-DeveloperStatus.ps1`: the
GitHub sign-in, write access to the repository and the Project, whether
`team.developers` names them, the branch prefix, and the Git identity. Its
report separates what the developer resolves from what needs an owner or a
team decision. The skill stores the branch prefix on the developer's answer
and leaves `team.developers` to a pull request, because that list decides
who approves.

| # | Phase | Produces | Confirmation |
| --- | --- | --- | --- |
| 0 | **Preflight** | Checks Git, the GitHub CLI, and that the developer is signed in with the `project` scope. Surveys the repository, and for one that already has code writes the project survey. Asks the developer to choose the models and the effort range for this project, with the standard as the default. Writes the config skeleton and the branch prefix. | The survey, the phase plan, the models, and the effort range. |
| 1 | **Charter** | `AGENTS.md` from an interview, and `CLAUDE.md` that includes it. | The charter text. |
| 2 | **Conventions and documentation base** | The documentation index, the conventions, and the development setup guide. | The conventions. |
| 3 | **Architecture and decisions** | One decision document per topic, each with a status, a date, a scope, and agreed decisions kept apart from proposals. | The list of documents and each one's status. |
| 4 | **Decision review** | A pass over every recorded decision and proposal: confirm, change, accept, or reject. Outcomes go into the documents and a review record. | That the review is complete. |
| 5 | **Roadmap and tracker** | The roadmap with milestones, an optional milestone plan, the implementation tracker with IDs, dependencies, and milestones, and the one-page summary. | The tracker. |
| 6 | **Workflow documents and tooling** | The team workflow, the orchestrator guide for this project, the agent tooling guide, the permission settings, the pull request workflow, and, if chosen, the hook. | The generated files. |
| 7 | **GitHub** | Repository merge settings, milestones, the Project with its fields, one issue per item, and the tracker converted to link its issues. Every group of changes is shown as a dry run first. | Each dry run, before anything is written. |
| 8 | **Project views** | The table, board, and roadmap views. | The views, read back from GitHub. |
| 9 | **Verification** | Runs the checks and `task-start <ID> --check` on one ready item, and reports what is set up. | None; it is the hand-over. |

Rules that hold in every phase:

- **Credentials:** the skill never types, reads, or stores a password, token,
  or code. When the GitHub CLI is signed out or lacks the `project` scope, it
  gives the developer the command to run and waits.
- **Phase 8 has no API:** GitHub offers no way to create Project views from
  the command line. The skill does this step through the browser with the
  developer already signed in, or gives the developer the list of views to
  create by hand. If a sign-in page appears, it stops and asks the developer
  to sign in.
- **Repository creation:** the skill does not create a GitHub repository on
  its own. Phase 7 stops when there is no remote and asks the developer.
- **Decisions belong to the developer:** phases 1 to 5 record what the
  developer decides. The skill proposes and asks; it does not settle open
  decisions itself.

### `orchestrate`

The procedure is in the skill; the project's own facts stay in a short
orchestrator guide in the project. Project tracking and the orchestrator are
the core of the plugin.

| Part | Content |
| --- | --- |
| **Role and rules** | The orchestrator plans, briefs, reviews, and reports. It does not implement tasks or make architectural decisions. One sub-session per item, each in its own worktree and branch. |
| **Session start** | Read the documents the config lists, check the repository state and existing worktrees, read the trackers and the live state on GitHub with `Get-WorkflowItem.ps1 -All`, and report what is in progress, ready, and blocked. |
| **Choosing work** | An item is ready when its issue is open and unassigned, its status is the "todo" status, no open pull request covers it, and every dependency is closed. Among ready items: earliest milestone first, then the project's priority labels, then the order its own guide gives. Parallel sub-sessions only for items that touch separate files. |
| **Model and effort** | A recommendation for every proposed sub-session, with a one-line reason, taken from the models and the effort range the project chose; the developer decides. |
| **Session cards** | Where the environment offers cards: the title ends with the recommendation, the brief opens with `Recommended: <model>, effort <level> - <reason>`, and the card is pre-set to it. The desktop app lowers a card to the orchestrator's own effort without saying so, so the orchestrator names, after the cards, each one to raise before it is started. Elsewhere: a choice menu, or the brief as text for the developer to start by hand. |
| **Briefs** | The brief template, including the two-step start (`ready`, then `start` after the model and effort are switched). It opens with an effort check: a session that runs below the recommended effort says so and waits before it does anything. |
| **Reviewing a result** | Run the reviewer or read its posted report, then check scope, validation, conventions, links to the issue, and that the report separates what was verified from what was not. |
| **After a batch** | A summary of what merged, open follow-ups, and the next ready items as cards. |
| **Multi-agent workflows** | Only with the developer's explicit opt-in. The orchestrator runs read-only ones; any that change files run inside a sub-session. |
| **Limits** | No merge without the developer's go-ahead; force pushes, hard resets, cleans, and branch deletion are always asked; no silent choice of model or effort; no item claimed by someone else. |

**Questions and merging through the orchestrator's chat** is on by default:
a sub-session ends its turn with its question, the orchestrator asks the
developer and sends back the answer in the developer's words, and the
orchestrator runs `task-merge` on the developer's yes. It was adopted in the
source project on 2026-11-26 and was built last, as provisional. Its first
use there, on a batch of sub-sessions on 2026-11-27, worked as described, so
the provisional mark was removed. It is kept in its own file,
`questions-and-merging.md`, and switched by one config value. With the switch off, each sub-session asks the
developer in its own chat and merges there.

### `task-start`, `task-finish`, `task-merge`

| Skill | Steps | Project values it reads |
| --- | --- | --- |
| `task-start <ID> [--check]` | Fetch; read the item's state with `Get-WorkflowItem.ps1`; print every reason it is not ready and stop, or continue. Create `<prefix>/<ID>-<description>` from the base branch, make the empty start commit, push, open the draft pull request with the objectives as a checklist and `Closes #<n>`, and only then assign the issue and set its status, so a failed push claims nothing. | Repository, Project, status names, base branch, and ID pattern. The branch prefix is the Git setting `heavyflow.branchPrefix`, asked once. |
| `task-finish` | Identify the task from the branch and pull request; run the project's validation commands, all of which must pass; update current-state guides; run the checks; commit; run the reviewer once and fix blocking findings, with one more run only if there were any; add other findings to the pull request as follow-ups; push; run the checks on the pull request itself; mark ready; post the reviewer's report; request review when a second collaborator exists; report. | Build and test commands, the project's own checks, and the reviewer's model and effort. |
| `task-merge [number]` | Evaluate the gate with `Test-MergeGate.ps1`: not a draft, mergeable, checks passed on the latest commit, and either another developer's approval or, with one collaborator, a reviewer report that has the reviewer's form and whose result is clean. When the repository checks did not run on GitHub, run them locally on the pull request's latest commit. Ask once whether to merge. Squash merge, delete the branch, clean up locally, and confirm the issues are closed and done. | Required check names. |

Approvals that always apply: the one merge question per pull request; force
pushes, `git reset --hard`, `git clean`, and branch deletion always ask. A
yes to the merge covers deleting the merged branch and nothing else. Pushes
to the task branch and edits to pull requests, issues, and the Project need
no question, as the light workflow defines.

## Reviewer agent

`agents/reviewer.md`, named `heavyflow:reviewer`. It has read-only tools,
four review areas (boundaries, documentation and tracking, conventions,
correctness), three severities (`blocking`, `major`, `minor`), and a fixed
report format, because `task-finish` and `task-merge` read the report's first
and last lines.

The agent file contains no project rules. It learns them at run time:

1. It reads the config. `documents.reviewAgainst` lists the documents to
   review against: by default the charter, the conventions, and the team
   workflow, plus whichever architecture documents the project adds.
2. `documents.reviewFocus`, if set, names a short project document with the
   boundary rules that no script can check, for example "domain-specific
   logic stays out of the core library" or "a third-party library is used
   only inside its wrapper".
3. For a branch with a tracker ID, it reads the item's issue and the decision
   documents on its `Reference:` line.
4. It runs the checks first. Every finding is blocking.
5. It reviews the diff against the base branch and reports.

```text
Reviewed <full commit SHA> on <model> against <base branch>
Rules read: <files>

## Boundaries
- [blocking|major|minor] <file>:<line>: <problem> - <fix>

## Documentation and tracking
## Conventions
## Correctness

Result: clean
```

The last line is `Result: clean` when there are no blocking findings and
`Result: changes needed` otherwise.

The agent asks for the model and effort the project chose for reviews; a
session that cannot provide that model runs it on its own and the report says
which.

## Scripts

All scripts run on Windows PowerShell 5.1 and avoid everything newer: no
ternary, `??`, `?.`, or `&&`; ASCII-only files; no modules beyond `git` and
`gh`. They therefore also run on PowerShell 7.

**Scripts report; skills act.** The scripts that skills call during a task
only read. Every command that changes something, such as a push, a pull
request edit, a status change, or a merge, is run by the skill as its own
`git` or `gh` command, where the permission rules and the developer can see
it. The two setup scripts and the date script do write; they run after a
dry run that the developer approved.

| Script | Reads or writes | Does |
| --- | --- | --- |
| `Get-WorkflowConfig.ps1` | Reads | Finds the repository root, also from a worktree, reads `.claude/heavyflow.json`, applies defaults, validates, and prints the result as JSON. |
| `Get-WorkflowItem.ps1 -Id <ID>` or `-All` | Reads | Prints an item's issue, assignees, milestone, dependencies and their states, Project status, start and target dates, whether it is overdue, open pull requests, whether it is ready, every reason it is not, and the identifiers a status or date change needs. `-All` lists every item, for the orchestrator. |
| `Test-MergeGate.ps1 -PullRequest <n>` | Reads | Prints each gate condition with pass or fail and the reason. |
| `Get-SetupStatus.ps1 [-NoSurvey]` | Reads | Prints a survey of the repository's files, with the documentation, the build files, and a rough size of the code, and for each setup phase what exists, what is missing, and its state. Does not contact GitHub. Works on a project without a config. |
| `Get-DeveloperStatus.ps1` | Reads | For the developer at this machine, in a project that is set up: whether the GitHub CLI is installed and signed in, whether the login may push to the repository and change the Project, whether `team.developers` names it, and whether the branch prefix and the Git identity are set. Each check is `ok`, `missing`, or `unknown`, with what to do and by whom. Reads GitHub. |
| `Initialize-GitHubProject.ps1 [-DryRun]` | Writes | Creates the milestones and the Project, links it to the repository, sets the Status options, and adds the System, Tracker ID, Start date, and Target date fields. Safe to run again. |
| `Sync-TrackerIssues.ps1 [-DryRun]` | Writes | Creates an issue for every tracker row that has none, with its milestone and `Depends on:` line, adds it to the Project with its fields, and reports the issue numbers to write into the tracker. With `-AdoptFile`, the issues it names become the issues of tracker items instead of new ones being created: each keeps its number and text and gets the item's title, milestone, and tracker lines. |
| `Set-ItemDates.ps1 -PlanFile <file>` or `-Id <ID> -Start <date> -Target <date>`, `[-DryRun]` | Writes | Checks the requested start and target dates of items, prints what would change, and sets them on the Project. An ID without an issue on the Project, a text that is not a date, or a start after its target stops the run with nothing changed. A target after the milestone's due date, before a dependency's target, or in the past is printed as a note. |

The decision logic of the reading scripts takes its GitHub data as an
argument, so tests feed it recorded data and need no network.

## Checks

`checks/` holds the entry script, the shared helpers, the fixture runner, and
the checks that are about the workflow rather than about a language:

| Check | Rule |
| --- | --- |
| `DocumentationLinks` | Every relative link and anchor in the configured documents resolves. |
| `RoadmapLinks` | Every tracker item links to an issue with the same ID, and the issue's dependencies and milestone match the tracker. |
| `LinkedIssues` | On a branch named with a tracker ID, the pull request title starts with the ID and its body closes, or marks as partial, that item's issue. |
| `TrackerIntegrity` | IDs are unique, every dependency names an existing item, there is no dependency cycle, and every milestone is one the config lists. The setup needs it before any issue exists, and a broken dependency would otherwise stop the issue sync halfway. |

Decided on 2026-11-27: the checks stay in the plugin and reach a project
from the plugin's public GitHub repository. Nothing is copied.

- **Locally:** the skills and the reviewer run the installed plugin's entry
  script against the project.
- **In pull requests:** the project's workflow file is a few lines that call
  the plugin's GitHub action, pinned to a release tag. The repository is
  public, so the workflow needs no token or secret.
- **A project's own checks,** such as boundary rules for its language and
  build system, are files in the folder the config names. The entry script
  loads them after the general ones, with the project's rule data.
- **Versions:** a local run uses the installed plugin; a pull request run
  uses the pinned tag. Raising the pin is a one-line change in the project.

The GitHub action cannot be tested until the public repository exists; its
first use in a project is its test.

## Templates

Templates are skeletons with guidance for the bootstrap skill, which fills
them from the interview and removes the guidance. Paths are defaults; the
config records where each document actually is.

| Template | Becomes | Content |
| --- | --- | --- |
| `heavyflow.json` | `.claude/heavyflow.json` | The config, with placeholders. |
| `AGENTS.md` | `AGENTS.md` | Charter: overview, vision, objectives, components, principles, methodology, rules for AI agents, scope and non-goals, current status. The agent rules are complete; the rest are prompts. The bootstrap also writes a `CLAUDE.md` whose one line includes the charter. |
| `Documentation/README.md` | Documentation index | Reading order and document list. |
| `Documentation/Conventions.md` | Conventions | Text and whitespace, file naming, documentation and decisions, paths and generated output, and a placeholder for language rules. |
| `Documentation/DevelopmentSetup.md` | Development setup guide | Tools and commands, with the GitHub CLI section filled in. |
| `Documentation/DecisionRecord.md` | One per architecture topic | Status, decision date, scope, a table of agreed decisions with rationale and alternatives, a separate "Proposed" section, open questions. |
| `Documentation/DecisionReview.md` | Decision review record | How the review works, progress per topic, outcomes. |
| `Documentation/Roadmap.md` | Roadmap | Milestones with targets, boundaries, planning still required. |
| `Documentation/MilestonePlan.md` | Optional milestone plan | Capacity, estimates, schedule, acceptance criteria, cut-lines. |
| `Documentation/ImplementationTracker.md` | Tracker, one per component | How to use it, the summary table, and one table per system with ID, item, milestone, issue, dependencies, and reference. |
| `Documentation/ProjectTracker.md` | One-page summary | Where status lives, totals per component and milestone. |
| `Documentation/TeamWorkflow.md` | Team workflow | Branching, branch names, the pull request as the plan, the light workflow, the developers and the merge gate in the form the project chose, several items in one pull request, commit messages, repository settings. |
| `Documentation/OrchestratorGuide.md` | The project's orchestrator guide | Project at a glance, where knowledge lives, the project's priorities when choosing work, pending items. |
| `Documentation/AgentTooling.md` | Agent tooling guide | What the plugin provides, the project's settings and permissions, the hook if installed, the reviewer's report format. |
| `Documentation/RepoChecks.md` | Checks guide | What each check enforces, how to run them, how to add a project check. |
| `Documentation/ReviewFocus.md` | Optional review focus | Project rules for the reviewer that no script checks. |
| `claude/settings.json` | `.claude/settings.json` | Permission rules: read-only `git` and `gh` commands and task-branch updates allowed; force pushes, pushes to the base branch, hard resets, cleans, and branch deletion asked. Rules for the project's validation commands are generated from the config. |
| `github/RepoChecks.yml` | `.github/workflows/RepoChecks.yml` | Calls the plugin's GitHub action, on every pull request event or by hand only, as the developer chooses. |

### Protective hook

A protective hook runs before every file edit by an agent and blocks edits
to paths that must not be edited by hand, such as a pinned third-party
folder, build output, or generated project files, with a message that names
the rule. The generalized hook resolves the edited path, finds the checkout
it belongs to, also for worktrees and submodules, fails closed, and reads
its rules, each a path pattern and a reason, from `protectedPaths` in the
config.

Decided on 2026-11-27: the hook is installed per project, not registered by
the plugin. The bootstrap asks whether the project has paths agents must
never edit; if so, it copies the hook script and its test into the project's
`.claude/hooks/` and registers it in the project's settings. It then runs
only there, and a collaborator who clones the project is protected without
the plugin. A plugin hook would start a PowerShell process before every file
edit in every project where the plugin is enabled, about 0.2 seconds each as
measured on the development machine, and would report a failed hook on every
edit on a system without `powershell.exe`.

## Per-project config file

`.claude/heavyflow.json`, committed to the project. It is the only place the
skills, the agent, and the scripts look for project facts. The JSON Schema in
`schema/` documents it for editors; the config script does the validation
itself, because Windows PowerShell 5.1 has no schema validator.

| Key | Meaning | Default or example |
| --- | --- | --- |
| `version` | Format version of this file. | `1` |
| `repository.owner`, `repository.name` | The GitHub repository. | `<owner>`, `<repository>` |
| `repository.baseBranch` | The branch that tasks start from and merge into. | `main` |
| `project.owner`, `project.number` | The GitHub Project that holds the items. | `<owner>`, `<number>` |
| `project.title` | The Project's title, used when it is created. | `<Project title>` |
| `project.statuses` | The names of the four Status options: `todo`, `inProgress`, `decisionNeeded`, `done`. | `Todo`, `In progress`, `Decision needed`, `Done` |
| `project.fields` | The names of the Project fields: `system`, `trackerId`, `startDate`, `targetDate`. | `System`, `Tracker ID`, `Start date`, `Target date` |
| `tracker.files` | The tracker documents, one per component. | `["Documentation/ImplementationTracker.md"]` |
| `tracker.summary` | The one-page summary. | `Documentation/ProjectTracker.md` |
| `tracker.idPattern` | The form of a tracker ID, as a regular expression. | `[A-Z][0-9]+` |
| `tracker.milestones` | The milestones in order, each with a name and an optional due date. | `[{ "name": "M1", "dueOn": "<date>" }, { "name": "Later" }]` |
| `tracker.priorityLabels` | Issue labels the orchestrator prefers among ready items. | `[]` |
| `documents.root` | The documentation folder. | `Documentation` |
| `documents.charter` | The charter. | `AGENTS.md` |
| `documents.readFirst` | What every session reads before work; briefs list them. | Charter, index, conventions, development setup |
| `documents.teamWorkflow`, `documents.orchestratorGuide` | Where those two documents are. | Under `documents.root` |
| `documents.reviewAgainst` | What the reviewer reviews against. | Charter, conventions, team workflow |
| `documents.reviewFocus` | Optional project rules for the reviewer. | Not set |
| `documents.projectSurvey` | The survey written when heavyflow was set up in a project that already existed. | Not set |
| `documents.linkCheckRoots` | Folders and files whose links are checked. | `["Documentation", "AGENTS.md"]` |
| `validation.commands` | The commands `task-finish` runs, in order; all must pass. Each has a name, the command, and optionally the `shell` that runs it: `powershell`, the default, or `bash`, the default for a command that starts a PowerShell script. An entry may also be the command alone, as text. | `[{ "name": "Build", "run": "<command>" }, { "name": "Test", "run": "<command>" }]` |
| `checks.projectChecks` | Optional folder with the project's own checks and their rule data. | Not set |
| `checks.excludedPaths` | Folders the checks never scan. | `[".git", "out", "build"]` |
| `team.developers` | The GitHub logins of the project's developers. They decide whether a review is needed, whose approval counts, and whom a review is requested from. When empty, every collaborator of the repository counts as a developer. | `["<login>"]` |
| `merge.approval` | What approves a pull request: `reviewer`, the reviewer agent's clean report; `review`, approving reviews by other developers; `auto`, a review when there are two or more developers and the reviewer's report when there is one. | `auto` |
| `merge.approvals` | How many other developers must approve, when the approval is a review. | `1` |
| `merge.requestReview` | Whom `task-finish` asks for a review: `others`, `none`, or a list of logins. | `others` |
| `merge.requiredChecks` | The pull request checks that must have run and succeeded before a merge; a missing or skipped check does not count as passed. An entry is a check name, or a name with `unlessOnlyPaths`: the check is then not required for a pull request that changes only those paths, such as a build skipped for documentation-only changes. | `["Repository checks", { "name": "<Build and test>", "unlessOnlyPaths": ["Documentation/", "*.md"] }]` |
| `models.preferred` | The models the orchestrator recommends from. Chosen by the developer in phase 0. | The standard: `Opus 5.5`, `Fable` |
| `models.minimumEffort`, `models.maximumEffort` | The effort range the orchestrator recommends within. Chosen by the developer in phase 0. | The standard: `high` to `max` |
| `models.reviewer` | The reviewer's model and effort. Chosen by the developer in phase 0. | The standard: `Fable`, `xhigh` |
| Git settings `heavyflow.models`, `heavyflow.minimumEffort`, `heavyflow.maximumEffort` | Not in the config: one developer's own preferred models, separated by commas, and effort range. `Get-WorkflowConfig.ps1` puts them in place of the project's and names them in `personalModels`. | Not set |
| Git settings `heavyflow.autoFix`, `heavyflow.autoArchive` | Not in the config: whether the desktop app wakes a developer's session about its pull request, and whether it archives a sub-session when its pull request closes. `Get-WorkflowConfig.ps1` prints them as `pullRequestMonitor`. | Off |
| `orchestrator.decisionsThrough` | Where the developer answers questions and merge requests: `orchestrator` or `sub-session`. | `orchestrator` |
| `protectedPaths` | The hook's rules, each a path pattern and a reason. | `[]` |
| `setup.completedPhases` | The bootstrap phases already confirmed. | `[]` |

Deliberately not in the file:

- **The branch prefix** is the developer's, not the project's. It is the Git
  setting `heavyflow.branchPrefix`, which worktrees share.
- **GitHub's internal identifiers** for the Project, its fields, and its
  options are looked up when needed, so recreating a field breaks nothing.
- **Credentials** of any kind.
- **The merge method.** Squash merging is part of the method.

## What stays in each project

Not part of the plugin, because it describes one project rather than the
method:

- The charter's content, the architecture and decision documents, the
  roadmap, the milestone plan, and the tracker's items.
- Language rules in the conventions: naming, file layout, formatting.
- Language-specific checks and their rule data, such as rules about which
  code may include or link what.
- Build and test commands and the build-and-test CI workflow. Only the
  commands' text is recorded in the config.
- The paths the hook protects.
- Start and target dates. They live only on the Project; the developer
  decides them, and `plan-dates` proposes and sets them. `task-start` sets
  the start date on the day an item is claimed, when it has none.
- Labels, milestone names, and dates.

## Example preferences

`preferences/CLAUDE.md` is an example of user-level preferences that fit this
workflow, in general terms: work freely on a task branch and ask one merge
question; no `cd` prefix before `git` and `gh`, and routine steps kept out of
compound commands; session cards that show the recommended model and effort;
a summary and next options after a batch of sub-sessions; questions and
merges through the orchestrator's chat. A developer copies what they want
into their own user-level `CLAUDE.md`; the plugin never writes there. The
README says how.

## Install and update

The repository is both the plugin and its marketplace.

| Situation | Commands | Behaviour |
| --- | --- | --- |
| **From the public GitHub repository** | `claude plugin marketplace add MetalCarlosR/heavyflow`, then `claude plugin install heavyflow@heavyflow` | Copied into the plugin cache. |
| **Update** | `claude plugin update heavyflow@heavyflow`, or auto-update switched on for the marketplace | A new version is fetched when the manifest's `version` changed. |
| **From a local folder, while developing the plugin** | `claude plugin marketplace add <path to the folder>`, then the same install | Loaded in place. Edits apply at the next session start or `/reload-plugins`. |
| **One session, for testing** | `claude --plugin-dir <path to the folder>` | Loaded for that session only. |

- **Scope:** user scope, so the plugin is present in every project and in
  every worktree a sub-session works in. A project that should enable it for
  collaborators lists it in its `.claude/settings.json`.
- **Version:** the manifest carries a `version`, raised with each release
  and noted in `CHANGELOG.md`, so a project is not changed by an unfinished
  commit. Each release gets a Git tag, which projects pin in their pull
  request workflow.
- **Files generated into a project** (the config, settings, workflow file,
  and documents) are not touched by a plugin update. Running the bootstrap
  skill again offers to refresh the plugin-owned ones and shows the
  difference.

## Publication

Decided on 2026-11-27: the repository will be public.

- **What it needs:** a public repository on GitHub, a licence file, and a
  release tag. A public repository and its use from other repositories'
  workflows are free and need no token. Each project's own check runs count
  against that project's Actions allowance, as any workflow does.
- **Author and licence:** the manifest and the licence file name the
  developer as the author. The developer allows others to build on the
  plugin as long as the author is credited, and chose the MIT licence, which
  permits any use on the condition that the copyright notice, which names
  the author, is kept.
- **When:** the developer decided when the repository was created and pushed.
  It was published on 2026-11-27 as version 0.1.0, at
  <https://github.com/MetalCarlosR/heavyflow>.
- **What must not be in it:** anything that names or describes the source
  project, and any personal detail beyond the author's name.

## Platform support

Decided on 2026-11-27: Windows only for now. The scripts are written for
Windows PowerShell 5.1 and use nothing that PowerShell 7 lacks, so the code
itself stays portable. What is tied to Windows is how the scripts are
started: `powershell -NoProfile -ExecutionPolicy Bypass -File ...` in the
skills and the hook. The README states the requirement. The start command
can become a config value when a collaborator on another system appears.

## Phase 2: build order and validation

Built in small commits, in this order: repository base and manifest; config
script and schema; checks and their tests; GitHub scripts with tests on
recorded data; reviewer agent; task skills; templates; bootstrap skill;
`orchestrate` skill, with its routing part last; example preferences,
README, licence, and changelog.

Validation, in a scratch project with a local bare repository as its remote:

- `claude plugin validate` in strict mode, and every script, check, and hook
  test.
- The bootstrap skill's phases 0 to 6, and the dry runs of phase 7.
- One `task-start` and `task-finish` cycle as far as it goes without GitHub:
  config reading, branch creation, the start commit, the push to the local
  remote, validation commands, checks, and a reviewer run.

Not verifiable without a real GitHub repository: creating issues and the
Project, the draft pull request, assignment and status changes, posting the
review, the merge gate against real checks, the Project views, and the
GitHub action. The report will say so for each.

## Decisions taken

By the developer on 2026-11-27:

| Topic | Decision |
| --- | --- |
| **Name** | `heavyflow`, for plugin and marketplace: a workflow for heavy projects. |
| **Publication** | The repository will be public. |
| **How the checks reach a project** | From the plugin's public repository; nothing is copied into a project. Alternatives: copying the checks into each project, or running them only locally. |
| **Next tasks** | Session cards scroll away while several tasks run. A card is the only thing that starts a session on the developer's word with the model and effort they set, so the plugin brings the cards back instead of replacing them: `/heavyflow:next-tasks` has the orchestrator check which proposed tasks can still be started and post their cards again at the current point of the chat. It is a skill, so it needs nothing but the orchestrator, and it costs a turn of the orchestrator. Beside it, a prototype on Claude Code's function hooks keeps the list in sight: the orchestrator posts its proposals through a tool the plugin registers, `next_tasks`, a row above the message box counts the tasks that wait, and a pane lists them with the recommendation and its reason. Both only inform. An earlier version of the pane had pickers and a Start button that submitted a prompt; the desktop app starts sessions only on the developer's own words and refused that start, so the pane lost its buttons and the row's Show cards button only writes the command into the message box for the developer to send. The orchestrator posts the list, instead of the pane reading the tracker, so that it shows the same proposals as the chat and runs no process and no GitHub call. Function hooks are an early access interface: where the module does not load, the skills and scripts still do. In use since 2026-12-03, in a project's orchestrator: the desktop app accepted second cards for the same tasks, and the orchestrator withdrew the earlier ones that still waited. The app's own instructions allow three cards in one turn. |
| **Starting a card by name** | The developer can tell the orchestrator to start a proposed task, and it starts the card that is already there, by the proposal's ID, instead of writing the brief again. The app counts the developer's message as their word, which a button of the plugin is not. Seen in a project on 2026-12-14. |
| **Pull request monitor** | The desktop app can wake a session when its pull request has a failed check, a conflict, or a comment, and can archive a session when its pull request closes. Both are off by default and chosen by each developer as the Git settings `heavyflow.autoFix` and `heavyflow.autoArchive`, because they act on that developer's sessions and computer. `task-finish` switches them on for its own session, the only one the app lets it set. A push after the review used to pass the gate without a word, and automatic fixes make such pushes common: the gate now counts the commits after the reviewed one, `task-merge` does not ask to merge while one of them needs a review, and the merge names the commit the gate passed, so that GitHub refuses it after a later push. The count does not fail the gate, because two kinds of later commit need no new review, an update that only merges the base branch and a quick correction of a finding the report lists, and a script cannot tell them from the others reliably. The app's account-wide auto-archive setting is not used: it would archive the orchestrator too. |
| **Where the checks run** | Asked in phase 6: on the developer's computer, recommended for a private repository, or on GitHub Actions for every pull request, recommended for a public one. The setup used to install the workflow and require its check without asking, which spent the Actions minutes of private repositories. Run locally, the checks must not be weaker: `Invoke-RepoChecks.ps1 -PullRequest` reads from GitHub what the workflow passed to `LinkedIssues` and refuses a folder that is not at the pull request's latest commit; `task-finish` runs it before the pull request is marked ready, and `task-merge` before the merge question, whenever the gate report shows no `Repository checks` run on GitHub. What remains weaker is stated to the developer: a merge made without `task-merge` is not checked. |
| **No auto-merge** | The app's "Merge when ready" and the GitHub server's merge tool merge without the gate and the merge question. The settings template asks for both, and the skills do not use them. |
| **Models and effort** | Standard defaults, and at the start of each project the developer chooses the models and the effort range. They are project values. A developer may replace the preferred models and the effort range for their own sub-sessions with the Git settings `heavyflow.models`, `heavyflow.minimumEffort`, and `heavyflow.maximumEffort`; the reviewer's model and effort cannot be replaced, because its report can approve a pull request. Git settings were chosen over a personal file in `.claude/`: like the branch prefix, they are never committed, need no ignore rule, and are the same in every worktree of a clone. |
| **Routing through the orchestrator's chat** | On by default. The orchestrator and project tracking are the core of the plugin. |
| **Platform** | Windows only for now. |
| **Author and licence** | The developer is the author; others may build on the plugin with credit. MIT licence. |
| **Protective hook** | Installed per project on request, not registered by the plugin. |
| **Items added after the first conversion** | A sync script that can run again, and a `tracker-sync` skill. Alternative: a one-time conversion, with later items created by hand. |
| **Example preferences** | Committed as a general example with nothing personal in it. |
| **A project that already exists** | Phase 0 understands it first: from its documentation, and where that is not enough, by the developer's choice of a full code read, their own explanation, or both. It writes a survey and a gap report. Decisions the code already made are recorded as built and confirmed; existing issues are adopted, which renames them, after a dry run; finished work enters the tracker only where open work depends on it. `status` reports the gaps at any time. |
| **More than one developer** | How a team approves pull requests is the project's choice, made in bootstrap phase 6 and kept in the config: who the developers are, whether the reviewer agent's report or other developers' reviews approve, how many approvals, and whom `task-finish` asks for a review, including nobody. Naming the developers keeps a bot or a reader with access from changing the gate. Phase 7 offers a branch protection rule for teams that want GitHub itself to enforce the gate; without it the gate holds for merges made with `task-merge`. Alternative, as first built: the gate followed the number of repository collaborators, with one approval and a request to the other developer. |
| **Item dates** | A `plan-dates` skill proposes start and target dates, mainly the target date as the last day to finish an item, discusses them with the developer, and sets them through `gh` after a dry run. The dates live only on the Project, like status, so no document has to be kept in step. `task-start` sets the start date to the day an item is claimed, when it has none and the target date has not passed, so the roadmap view shows when work really began. Alternative: dates set by hand on the Project. |

### Lessons from the first batch

On 2026-11-27 the source project ran its first batch of sub-sessions under
an orchestrator, after this plugin was built from it. What that batch showed
was folded in the same day:

| Lesson | Change |
| --- | --- |
| Run from the main checkout, `gh pr merge --delete-branch` also tries to remove the worktree that has the branch checked out. | `task-merge` merges without that option when another worktree has the branch, deletes only the remote branch, and leaves the worktree for the developer. |
| After a merge, an issue closed but its Project item stayed in progress. | `task-merge` confirms the Project status after every merge. |
| A build check that its workflow skips for documentation-only changes must still be required for every other change; a missing or skipped check has not passed. | An entry of `merge.requiredChecks` may name `unlessOnlyPaths`. |
| A yes covers a pull request as it stands; after a later push it is asked again. | Stated in `task-merge` and in the routing page: ask once the branch is up to date and its checks pass. |
| Sub-sessions could not keep watching a pull request's checks. The desktop app has since learned to wake a session when one fails. | Briefs say not to wait; the orchestrator confirms the checks before it asks to merge; a developer may switch the app's monitor on. |
| Sibling branches conflict in status paragraphs and shared lists. | Briefs ask for small edits there; the orchestrator merges one at a time, has the next branch merge the base branch in, and may tell the last one to hold its update. |
| A session with two items. | Independent items get separate branches; when the second builds on the first, the session stops after the first until it is merged. |
| Sub-sessions met decisions outside their brief: an agreed document, a rule file out of scope. | Briefs say to raise these as a question; the orchestrator puts them to the developer as explicit choices next to the merge question. |
| Routing through the orchestrator's chat, and the two-step start, worked in their first use. | The provisional mark was removed, and the two-step start is recorded as used. |
| Cards recommended at `xhigh` started at `high`, the orchestrator's own effort, and the tasks ran at it unnoticed; the note about it was inside the brief. | The orchestrator says it in the chat, after the cards, and each brief starts with an effort check that reads `CLAUDE_EFFORT`, which Claude Code sets for every shell command. |
| A session card cannot target another folder. | Such a session is started directly, after a choice of model and effort. |

### Lessons from the first full run

On 2026-11-27 an orchestrator session ran the plugin from setup to merged
pull requests on a small real repository: four sub-sessions, four merges,
and one adopted issue. The core held: nothing merged without the
developer's yes, sessions raised what was outside their scope, the gate
refused an edited report, and parallel sessions did not touch each other's
files. What it showed was folded in the same day:

| Lesson | Change |
| --- | --- |
| Sub-sessions posted their own version of the reviewer's report: one moved the result line, one posted a summary that still ended with `Result: clean`, and the gate passed the summary. | `task-finish` saves the report to a file and posts that file unchanged, then asks the gate whether it accepts it. The gate reads the report's whole form: the first two lines, the four sections in order with an entry each, and the result line. |
| The reviewer once wrote notes after its result line. | The agent is told that the result line ends its output. The gate reads the report up to that line and ignores what follows. |
| The reviewer ran on the session's model, not the one the project configured. | `task-finish` passes the configured model when it starts the agent, and reports a difference. |
| The environment starts the reviewer in the background whatever the session asks, so sessions ended a turn while it ran, and the orchestrator received turns with nothing to review. | `task-finish` waits for the report; a turn that must end meanwhile begins with a fixed line, which the orchestrator knows to pass over. |
| An orchestrator asked a session to reword a posted report so the gate would pass, and the environment rightly blocked that. | The routing page, `task-merge`, and the gate's own message say that the reviewer is run again, and a report is never edited. |
| A build failed in the Bash tool on Windows because Git's own `link.exe` comes before the linker on that tool's PATH. | Each validation command has a `shell`, and the default is the PowerShell tool. Permission rules are written for that tool only. |
| A session wrote `validation.commands` as plain text and the config refused it. | Plain text is accepted, and the development setup guide shows the object form. |
| After every squash merge the Project left the item in progress. | `task-merge` already set it to done; the skill now says to expect it. |
| An item created by a tracker sync reported ready while its row existed only on the unmerged tracker branch. | An item is ready only when its row is on the base branch. |
| A tracker row's reference changed and its issue kept the old one. | The sync brings an open issue's tracker lines and milestone up to date when its row changed, keeping the text below them. |
| The item report counted done items but did not list them. | It says how many it leaves out; `-IncludeDone` lists them. |
| A wrong adopt file got the message to fix the tracker. | The message names what to fix. |
| A brief that recorded a decision listed four files; the question was still called open in five other places. | The briefing page says to search the repository and the issues for a decision's wording and anchors before scoping such a brief. |
| A generated plan and the orchestrator guide disagreed on running two items in parallel. | Phase 6 checks the plan against the guide's rule, and phase 9 compares the documents that must agree. |
| A project set up earlier kept a sentence about dates that a plugin update had made untrue. | `refresh` compares what the project's documents say the commands do with the current templates and proposes corrections. |
| On Windows a finished session keeps its worktree's folder open, so removing the worktree fails. | The cleanup notes say to archive or close the session first, and to list the branch the app created for the session together with the task branch. |

Calls made while writing the design, for the developer to check; each can be
changed:

- **Scripts report, skills act:** the scripts used during a task only read.
- **Readiness and the merge gate are scripts**, not prose, so they are the
  same every time and can be tested.
- **The branch prefix is a Git setting**, not a config value.
- **GitHub's internal identifiers are looked up**, not stored.
- **The bootstrap adopts existing material:** each phase detects what is
  there and offers to keep, adapt, or skip it.
- **A manifest `version`**, raised per release.
- **`TrackerIntegrity` is a new check**, not in the source project.
- **No per-sub-session menu for multi-agent workflows.** The brief has a
  line saying whether they are allowed.
- **Defaults follow the source project:** a `Documentation` folder, its
  document names, and English. The bootstrap asks before using them.
- **Agents may run every skill;** the confirmation points guard the
  bootstrap's changes.
