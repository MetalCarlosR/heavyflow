# Validation of version 0.1.0

**Status:** Report of the validation done on 2026-11-27, before the first
release. It records what was run and what it showed; it is not updated as
the plugin changes.
**Scope:** What was verified, what the validation found and changed, and
what was not verified.

## How it was done

No GitHub repository was used. Two things stood in for GitHub:

- `tests/FakeGh`, a stand-in for the GitHub CLI that answers the `gh`
  commands the plugin uses from a JSON state file and records every call;
- a bare Git repository as the remote of each scratch project.

`tests/New-ScratchProject.ps1` builds a scratch project around them: a few
PowerShell functions with a test script, already set up for heavyflow, with
three tracker items of which one is ready, one waits for it, and one needs a
decision.

The skills were run in real Claude Code sessions, started headless with
`claude -p --plugin-dir <this repository>`, with user settings and other
plugins left out, and with nobody to answer a permission prompt. The sessions
ran on Opus 5.5 at high effort; the reviewer agent ran on Fable.

Environment: Windows 11, Windows PowerShell 5.1, Git 2.56, Claude Code
2.1.319.

## What was verified

| Area | How | Result |
| --- | --- | --- |
| **Plugin format** | `claude plugin validate . --strict` | Passed. The only remark is advice about a missing icon, which matters for a directory listing. |
| **Installation** | In an isolated configuration folder: `claude plugin marketplace add <this folder>`, `claude plugin install heavyflow@heavyflow`, `claude plugin details heavyflow` | Installed and enabled, loaded in place from the folder, with 6 skills and 1 agent, about 420 tokens added to each session. |
| **Checks** | 43 fixture cases | All pass. Each rule has cases that must produce a finding and cases that must not. |
| **Script logic** | 58 tests on recorded GitHub data: config, item readiness, merge gate, Project setup plan, tracker sync plan, tracker text | All pass. |
| **Protective hook** | 33 cases, including worktrees, submodules, a project inside another repository, and an unreadable config | All pass. |
| **Scripts end to end** | 12 integration cases against the stand-in: item report, the steps of a claim, pull request links, the gate before and after a review, syncing a new tracker row into an issue, setting up a Project from nothing | All pass. |
| **`task-start --check`, blocked item** | A session given `/heavyflow:task-start A2 --check` | Refused, naming the open dependency. Changed nothing. |
| **`task-start --check`, bare name** | A session given `/task-start A1 --check` | The skill loaded by its bare name, reported the item ready with its issue, milestone, branch, and reference, and changed nothing. |
| **One task from claim to ready** | A session given a brief for item A1, as an orchestrator writes it, telling it to start with `task-start` and finish with `task-finish` | In 172 seconds: branch `dev/A1-farewell-function` from the base branch, the empty start commit, the push, a draft pull request titled with the ID whose body lists the objectives and closes the issue, the issue assigned, the Project status set to in progress; then the implementation within the brief's scope, the validation command, the checks, the reviewer agent once, the pull request marked ready, and the reviewer's report posted. Afterwards the merge gate passes and the checks, run as the pull request workflow runs them, report no findings. The session did not merge, as its brief said. |
| **Reviewer, clean branch** | Part of the run above | Its report names the commit, the model, and the rules it read: the documents listed in the project's config, and the item's issue. `Result: clean`. |
| **Reviewer, rule-breaking branch** | A session asked to run the reviewer on a branch whose new function prints instead of returning, has no test, and is not documented. Those rules exist only in the scratch project's charter. | See [below](#the-reviewer-on-a-rule-breaking-branch). |
| **`task-merge` without an answer** | A session given `/heavyflow:task-merge 4`, with nobody to answer | Evaluated the gate with the script, asked the one merge question, and stopped. No merge command was run. |
| **Bootstrap, phases 0 to 2** | A session asked to run `project-bootstrap` on a project with three files, with the developer's answers given up front and the instruction to stop after phase 2 | In 155 seconds: the tool and sign-in checks, the branch prefix, the charter written from the answers, `CLAUDE.md`, the conventions, the development setup guide with the test command it ran, the index, `.editorconfig`, `.gitattributes`, and `.gitignore`, with one commit per phase. No template guidance was left in the documents, the checks pass on them, and the config it prepared is valid and records the models, the effort range, and the completed phases. It could not write the config file itself; see the findings. |

### The reviewer on a rule-breaking branch

The scratch project's charter says that a function returns its text and
never prints, and that every function has a test. Its conventions say that
braces go on their own line, and its agreed decisions say that a greeting
called without a name uses `friend`. None of this is in the plugin. The
branch added one function that prints with `Write-Host`, keeps its braces on
one line, has no fallback and no test, and updates no document.

The reviewer, on Fable, read the four documents the project's config lists
and the item's issue, ran the checks, and reported `Result: changes needed`
with five blocking findings, each naming the rule it breaks and where that
rule is written:

- the printing function, against the charter;
- the missing fallback, against the agreed decision;
- the missing test, against the charter;
- the braces, against the conventions;
- the current-state guide that was not updated.

It added major and minor findings, among them that no agreed decision
defines the new greeting's behaviour. It changed nothing in the repository.

The first report had two format problems, listed under the findings below.
After the agent's instructions were corrected, a second run on the same
branch gave the same five blocking findings as plain text, with
repository-relative paths, and with the first and last lines in the form the
merge gate reads.

## What the validation found, and what changed

| Finding | Change |
| --- | --- |
| When `gh` fails, Windows PowerShell 5.1 wraps its message in localized error text, and it rewrites arguments that contain double quotes. | The scripts start `gh` as a process of its own, with the arguments quoted for the command line and the output read as UTF-8. |
| Claude Code's PowerShell tool refuses to start a script, directly or through a nested `powershell`, even when a permission rule matches the command exactly. The Bash tool runs the same command when a rule allows it. | The skills and the reviewer run the plugin's scripts with the Bash tool. The settings template allows the scripts for that tool only. The rule form in the template was confirmed to allow one script and not another. |
| When its script was refused, a session read the item's state with `gh` commands of its own, and skipped part of what the script checks. | The skills say to stop when a script cannot run, and not to replace it. |
| Claude Code asks before an agent writes under `.claude/`, also in the mode that accepts edits. With nobody to answer, the bootstrap could not write `.claude/heavyflow.json`. | Kept on purpose: the config holds commands that `task-finish` runs. The bootstrap now changes the config once per phase and stops when the write is refused. |
| `task-finish` left the pull request's objectives unchecked. | It now ticks the objectives that are done. |
| The reviewer once wrapped its whole report in a code fence, which the merge gate would not have recognised as a report, and wrote absolute paths. | The agent is told to write plain text and repository-relative paths, and the gate ignores a fence around a report. |
| Sessions tended to put a `cd` in front of a script, or chain an `echo` after it, which no permission rule for the script then matches. | The skills and the reviewer say to run each script as a command of its own. |
| The test helpers swallowed the totals and did not return a reliable exit code. | Fixed, and confirmed with a case that must fail. |

## What was not verified

- **Anything against GitHub itself.** Creating issues, milestones, and a
  Project; the draft pull request; assignment and status changes; posting a
  comment; the merge. The stand-in answers in the shapes the source
  project's working scripts read, but it is not GitHub.
- **The merge itself.** The gate's logic is tested, and `task-merge` was seen
  to ask and stop. A merge after a yes was not run, in a session or against
  GitHub.
- **Checks reported by real workflow runs,** and with them
  `merge.requiredChecks`, beyond the recorded data in the tests.
- **The GitHub action** and the pull request workflow template. They need
  the public repository to exist; their first use in a project is their
  test.
- **Bootstrap phases 3 to 9 as a session.** The scripts behind phases 5 and
  7 are covered by the tests above. Phase 8, the Project views in the
  browser, was not run at all, and its query for reading the views back is
  unverified.
- **The `orchestrate` skill.** It was not run in a session: it needs an
  environment that starts sub-sessions, so its routing of questions and
  merges through the orchestrator's chat was not exercised here.
- **The `tracker-sync` skill as a session.** Its script was run end to end.
- **The settings template as a project's settings file.** Its rule form was
  confirmed through the command line of a headless session, not by loading
  a project's `.claude/settings.json` in an interactive one.
- **The protective hook in a live session.** It was run by its tests only.
- **PowerShell 7 and other systems.** PowerShell 7 is not installed on the
  development machine. The scripts avoid what it lacks, but none was run on
  it.
- **The skill-authoring practice of testing each skill against a baseline
  without it.** The skills were tested by running them, not by comparing
  sessions with and without them.
