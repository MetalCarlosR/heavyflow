# Development setup

<!-- heavyflow: guidance for the project-bootstrap skill. Fill in the tools
and commands from the developer's answers and from what the repository
already has. Write only commands that were run and worked, or mark them as
not yet verified. The commands under "Build and test" must be the same as
validation.commands in .claude/heavyflow.json, and the JSON example must show
the project's own entries. If the project has nothing to build yet, say so,
keep the example, and say that the first item that adds a build adds its
commands in that form. Delete every comment like this one. -->

**Status:** Current guide, created <YYYY-MM-DD>.
**Scope:** The tools a developer needs, how to build and test, and how the
GitHub CLI and the heavyflow plugin are set up.

## Tools

| Tool | Version | Used for |
| --- | --- | --- |
| Git | <version> | Version control |
| GitHub CLI (`gh`) | 2.72 or newer | Issues, pull requests, and the GitHub Project |
| <Tool> | <version> | <purpose> |

## Build and test

```powershell
<build command>
<test command>
```

`/heavyflow:task-finish` runs exactly these commands before it marks a pull
request ready. It reads them from `validation.commands` in
`.claude/heavyflow.json`, where each entry has a name and the command:

```json
"validation": {
  "commands": [
    { "name": "Build", "run": "<build command>" },
    { "name": "Test", "run": "<test command>" }
  ]
}
```

Agents run each command with the PowerShell tool, which has the Windows
PATH. In the Bash tool, Git's own `link.exe`, `find.exe`, and `sort.exe`
come before the Windows ones, and a build can fail there for that reason
alone. An entry can name its tool with `"shell": "powershell"` or
`"shell": "bash"`; a command that starts a PowerShell script uses `bash`
unless it says otherwise.

## GitHub CLI

Install the GitHub CLI and sign in. The `project` scope is needed to read
and change the GitHub Project:

```powershell
winget install --id GitHub.cli
gh auth login
gh auth refresh -s project
```

Run these yourself. No agent asks for, types, or stores your credentials.

## heavyflow plugin

The task commands, the reviewer agent, and the checks come from the
heavyflow plugin for Claude Code:

```powershell
claude plugin marketplace add <heavyflow-repository>
claude plugin install heavyflow@heavyflow
```

Set your branch prefix once per clone; `/heavyflow:task-start` asks for it
if it is missing:

```powershell
git config --local heavyflow.branchPrefix <your-short-name>
```

The models and the effort range the orchestrator recommends from are the
project's, in `models` of `.claude/heavyflow.json`. To use others for the
sub-sessions you start, set your own; the reviewer's model and effort stay
the project's:

```powershell
git config --local heavyflow.models "<model>, <model>"
git config --local heavyflow.minimumEffort <effort>
git config --local heavyflow.maximumEffort <effort>
```

In the Claude desktop app two more settings, both off unless you set them,
have the app look after a session's pull request once it is ready:

```powershell
git config --local heavyflow.autoFix true
git config --local heavyflow.autoArchive true
```

With `autoFix` the app wakes the session to fix a failed check, a conflict,
or a review comment. With `autoArchive` it archives a sub-session and
removes its worktree once the pull request is merged or closed.

The project is already set up; you do not run the setup again. To see what
is still missing on your side, such as access to the repository or to the
GitHub Project, ask in Claude Code what is left for you to do, or run
`/heavyflow:project-bootstrap status`.

## Repository checks

See the [repository checks guide](RepoChecks.md). In Claude Code, ask the
agent to run the heavyflow checks.
