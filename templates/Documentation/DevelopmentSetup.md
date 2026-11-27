# Development setup

<!-- heavyflow: guidance for the project-bootstrap skill. Fill in the tools
and commands from the developer's answers and from what the repository
already has. Write only commands that were run and worked, or mark them as
not yet verified. The commands under "Build and test" must be the same as
validation.commands in .claude/heavyflow.json. Delete every comment like
this one. -->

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
request ready.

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

## Repository checks

See the [repository checks guide](RepoChecks.md). In Claude Code, ask the
agent to run the heavyflow checks.
