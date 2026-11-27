<#
.SYNOPSIS
Creates a scratch project for running the heavyflow skills end to end
without GitHub.

.DESCRIPTION
Creates, under -Path:

  origin.git    a bare repository that stands in for the GitHub remote
  project       a small project, already set up for heavyflow: charter,
                documents, a tracker whose items link issues, and
                .claude/heavyflow.json. Its base branch is pushed to origin.
  FakeGh        the stand-in GitHub CLI (gh.exe and FakeGh.ps1)
  GitHub.json   the stand-in's state: three issues on a Project, no pull
                requests

and prints the lines that point a shell at the stand-in. With those set,
every gh call the skills and scripts make is answered from GitHub.json, and
git pushes go to origin.git. Nothing reaches GitHub.

The project is a few PowerShell functions with a test script, so it needs no
toolchain. Item A1 is ready to start; A2 waits for A1; B1 needs a decision.

Needs Windows PowerShell 5.1 and Git. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $Path
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if (Test-Path -LiteralPath $Path)
{
    throw "$Path already exists; give a folder that does not exist yet."
}
New-Item -ItemType Directory -Path $Path -Force | Out-Null
$Path = [System.IO.Path]::GetFullPath($Path)
$project = Join-Path $Path 'project'
$origin = Join-Path $Path 'origin.git'
$statePath = Join-Path $Path 'GitHub.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$repository = 'example-owner/scratch-project'
$issueUrl = "https://github.com/$repository/issues"

function Write-ProjectFile
{
    param([string] $RelativePath, [string] $Text)

    $full = Join-Path $project $RelativePath
    $folder = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $folder))
    {
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($full, ($Text.Replace("`r`n", "`n").TrimEnd("`n") + "`n"), $utf8)
}

function Invoke-GitQuiet
{
    param([string] $Folder, [string[]] $Arguments)

    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $output = @(& git -C $Folder @Arguments 2>&1 | ForEach-Object { [string]$_ })
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    if ($code -ne 0)
    {
        throw "git $($Arguments -join ' ') failed: $($output -join ' ')"
    }
}

# ---------------------------------------------------------------- the project
Write-ProjectFile '.gitattributes' '* text=auto eol=lf'
Write-ProjectFile '.gitignore' @'
.claude/settings.local.json
.claude/worktrees/
'@

Write-ProjectFile 'AGENTS.md' @'
# Scratch Greetings - Project Scope and Agent Instructions

## 1. Project overview

**Project name:** Scratch Greetings
**Project type:** A tiny library of greeting functions, used to try the heavyflow workflow
**Primary language and tools:** PowerShell

## 2. Architectural principles

### Functions return, they do not print

A function in `Source/` returns its text. It never writes to the host or to
the output of the caller in any other way.

### Every function is tested

Each function in `Source/` has at least one test in `Tests/Run.ps1`.

## 3. Instructions for AI agents

Read this charter, then `Documentation/README.md`,
`Documentation/Conventions.md`, and `Documentation/DevelopmentSetup.md`
before proposing changes. Follow `Documentation/TeamWorkflow.md` for
branches, commit messages, pull requests, and claiming work.

Planned work is tracked as GitHub issues.
`Documentation/ImplementationTracker.md` links each item to its issue.

## 4. Current project status

**Status:** One function, `Get-Greeting`, with its test.
'@
Write-ProjectFile 'CLAUDE.md' '@AGENTS.md'

Write-ProjectFile 'Documentation/README.md' @'
# Scratch Greetings documentation

**Status:** Documentation index.

Start with the [charter](../AGENTS.md).

| Document | Content |
| --- | --- |
| [Conventions](Conventions.md) | Text, naming, and how decisions are written. |
| [Development setup](DevelopmentSetup.md) | How to run the tests. |
| [Team workflow](TeamWorkflow.md) | Branches, pull requests, and the merge gate. |
| [Greetings](Greetings.md) | The agreed decisions about the greeting functions, and the guide to what exists. |
| [Implementation tracker](ImplementationTracker.md) | Planned work items and their issues. |
'@

Write-ProjectFile 'Documentation/Conventions.md' @'
# Repository conventions

Agreed on 2030-01-01.

## Text and whitespace

- UTF-8 without a byte-order mark, LF line endings, 4 spaces, a newline at
  the end of each file.

## PowerShell code conventions

- Functions are named `Verb-Noun`, with an approved verb.
- Parameters are PascalCase and typed.
- Braces go on their own line.

## Documentation and decisions

Document implemented work in current-state guides and update them when
behaviour changes. A document whose status says agreed is a decision record;
change it only with the developer's approval.
'@

Write-ProjectFile 'Documentation/DevelopmentSetup.md' @'
# Development setup

**Status:** Current guide.

## Build and test

There is nothing to build. Run the tests from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File Tests/Run.ps1
```
'@

Write-ProjectFile 'Documentation/TeamWorkflow.md' @'
# Team workflow

**Status:** Agreed on 2030-01-01 and in use.

- `main` is the only long-lived branch. Every task gets a branch
  `<developer>/<tracker-id>-<short-description>` and returns through a pull
  request.
- Commit subjects are imperative, at most 72 characters, and start with the
  tracker ID for tracker work: `A1: Add the farewell function`.
- A pull request's body lists its objectives as a checklist and closes its
  item's issue with `Closes #<issue>`.
- Pull requests are squash merged. While the repository has one
  collaborator, the merge gate is a reviewer report with no blocking
  findings and the developer's yes.
'@

Write-ProjectFile 'Documentation/Greetings.md' @'
# Greetings

**Status:** Agreed on 2030-01-01. The section "What exists" is the
current-state guide and is updated when a function is added.
**Decision date:** 2030-01-01.
**Scope:** What the greeting functions are and how they behave.

## Agreed decisions

| Topic | Decision | Rationale and consequences |
| --- | --- | --- |
| **Form** | Each greeting is a function in `Source/` that takes a `-Name` and returns one sentence that ends with an exclamation mark. | Simple to test. |
| **Farewell** | `Get-Farewell -Name <name>` returns `Goodbye, <name>!`. | Mirrors `Get-Greeting`. |
| **Missing name** | A greeting called without a name, or with an empty one, uses `friend`. | A greeting never fails. |

## What exists

| Function | File | Returns |
| --- | --- | --- |
| `Get-Greeting` | `Source/Greeting.ps1` | `Hello, <name>!` |
'@

Write-ProjectFile 'Documentation/ImplementationTracker.md' @"
# Implementation tracker

**Status:** Roadmap of planned work. Each item is a GitHub issue.

## Greetings

| ID | Item | Milestone | Issue | Depends on | Reference |
| --- | --- | --- | --- | --- | --- |
| A1 | Add the farewell function, ``Get-Farewell``, with its test | M1 | [#1]($issueUrl/1) | | [Greetings](Greetings.md#agreed-decisions) |
| A2 | Add a greeting for the time of day | M1 | [#2]($issueUrl/2) | A1 | [Greetings](Greetings.md) |

## Languages

| ID | Item | Milestone | Issue | Depends on | Reference |
| --- | --- | --- | --- | --- | --- |
| B1 | Decide which languages the greetings support | Later | [#3]($issueUrl/3) | | [Greetings](Greetings.md) |
"@

Write-ProjectFile 'Source/Greeting.ps1' @'
function Get-Greeting
{
    param([string] $Name)

    if (-not $Name)
    {
        $Name = 'friend'
    }
    return "Hello, $Name!"
}
'@

Write-ProjectFile 'Tests/Run.ps1' @'
# Runs every test. Exits 1 when a test fails.
$ErrorActionPreference = 'Stop'
foreach ($file in Get-ChildItem -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'Source') -Filter '*.ps1')
{
    . $file.FullName
}

$failed = 0
function Assert-Equal
{
    param([string] $Expected, [string] $Actual, [string] $Name)

    if ($Expected -ceq $Actual)
    {
        Write-Output "PASS $Name"
    }
    else
    {
        $script:failed++
        Write-Output "FAIL ${Name}: expected '$Expected', got '$Actual'"
    }
}

Assert-Equal 'Hello, Ada!' (Get-Greeting -Name 'Ada') 'Get-Greeting greets by name'
Assert-Equal 'Hello, friend!' (Get-Greeting) 'Get-Greeting without a name'

if ($failed -gt 0)
{
    exit 1
}
exit 0
'@

Write-ProjectFile '.claude/heavyflow.json' @'
{
  "version": 1,
  "repository": { "owner": "example-owner", "name": "scratch-project", "baseBranch": "main" },
  "project": { "owner": "example-owner", "number": 1, "title": "Scratch" },
  "tracker": {
    "files": ["Documentation/ImplementationTracker.md"],
    "milestones": [
      { "name": "M1", "dueOn": "2030-06-30" },
      { "name": "Later" }
    ]
  },
  "documents": {
    "readFirst": ["AGENTS.md", "Documentation/README.md", "Documentation/Conventions.md", "Documentation/DevelopmentSetup.md"],
    "reviewAgainst": ["AGENTS.md", "Documentation/Conventions.md", "Documentation/TeamWorkflow.md", "Documentation/Greetings.md"]
  },
  "validation": {
    "commands": [
      { "name": "Tests", "run": "powershell -NoProfile -ExecutionPolicy Bypass -File Tests/Run.ps1" }
    ]
  },
  "merge": { "requiredChecks": [] },
  "models": {
    "preferred": ["Opus 5.5", "Fable"],
    "minimumEffort": "high",
    "maximumEffort": "max",
    "reviewer": { "model": "fable", "effort": "high" }
  }
}
'@

# ---------------------------------------------------------------- Git
& git init --quiet --bare --initial-branch=main $origin
& git init --quiet --initial-branch=main $project
Invoke-GitQuiet $project @('config', '--local', 'user.name', 'Scratch Developer')
Invoke-GitQuiet $project @('config', '--local', 'user.email', 'scratch@example.com')
Invoke-GitQuiet $project @('config', '--local', 'heavyflow.branchPrefix', 'dev')
Invoke-GitQuiet $project @('remote', 'add', 'origin', $origin)
Invoke-GitQuiet $project @('add', '-A')
Invoke-GitQuiet $project @('commit', '--quiet', '-m', 'Set up the scratch project')
Invoke-GitQuiet $project @('push', '--quiet', '-u', 'origin', 'main')

# ---------------------------------------------------------------- the stand-in GitHub
$branchUrl = "https://github.com/$repository/blob/main/Documentation"
$state = [ordered]@{
    repository = $repository
    viewer = 'dev-one'
    collaborators = @('dev-one')
    milestones = @('M1', 'Later')
    settings = [ordered]@{ allow_squash_merge = $true; allow_merge_commit = $true; allow_rebase_merge = $true; delete_branch_on_merge = $false }
    issues = @(
        [ordered]@{
            number = 1; title = 'A1: Add the farewell function, `Get-Farewell`, with its test'; state = 'OPEN'; assignees = @()
            milestone = [ordered]@{ title = 'M1' }
            body = "Tracker ID: A1`nMilestone: M1`nSystem: Greetings`nDepends on: none`nReference: [Greetings]($branchUrl/Greetings.md#agreed-decisions)`n`nFrom the [tracker]($branchUrl/ImplementationTracker.md)."
            url = "$issueUrl/1"; labels = @()
        },
        [ordered]@{
            number = 2; title = 'A2: Add a greeting for the time of day'; state = 'OPEN'; assignees = @()
            milestone = [ordered]@{ title = 'M1' }
            body = "Tracker ID: A2`nMilestone: M1`nSystem: Greetings`nDepends on: #1`nReference: [Greetings]($branchUrl/Greetings.md)`n`nFrom the [tracker]($branchUrl/ImplementationTracker.md)."
            url = "$issueUrl/2"; labels = @()
        },
        [ordered]@{
            number = 3; title = 'B1: Decide which languages the greetings support'; state = 'OPEN'; assignees = @()
            milestone = [ordered]@{ title = 'Later' }
            body = "Tracker ID: B1`nMilestone: Later`nSystem: Languages`nDepends on: none`nReference: [Greetings]($branchUrl/Greetings.md)`n`nFrom the [tracker]($branchUrl/ImplementationTracker.md)."
            url = "$issueUrl/3"; labels = @()
        }
    )
    pullRequests = @()
    project = [ordered]@{ id = 'PVT_scratch'; number = 1; title = 'Scratch' }
    items = @(
        [ordered]@{ id = 'PVTI_scratch_1'; status = 'Todo'; content = [ordered]@{ type = 'Issue'; number = 1; repository = $repository; url = "$issueUrl/1" } },
        [ordered]@{ id = 'PVTI_scratch_2'; status = 'Todo'; content = [ordered]@{ type = 'Issue'; number = 2; repository = $repository; url = "$issueUrl/2" } },
        [ordered]@{ id = 'PVTI_scratch_3'; status = 'Decision needed'; content = [ordered]@{ type = 'Issue'; number = 3; repository = $repository; url = "$issueUrl/3" } }
    )
    fields = @(
        [ordered]@{ id = 'PVTF_scratch_title'; name = 'Title'; type = 'ProjectV2Field' },
        [ordered]@{
            id = 'PVTSSF_scratch_status'; name = 'Status'; type = 'ProjectV2SingleSelectField'
            options = @(
                [ordered]@{ id = 'option_todo'; name = 'Todo' },
                [ordered]@{ id = 'option_progress'; name = 'In progress' },
                [ordered]@{ id = 'option_decision'; name = 'Decision needed' },
                [ordered]@{ id = 'option_done'; name = 'Done' }
            )
        },
        [ordered]@{
            id = 'PVTSSF_scratch_system'; name = 'System'; type = 'ProjectV2SingleSelectField'
            options = @(
                [ordered]@{ id = 'option_greetings'; name = 'Greetings' },
                [ordered]@{ id = 'option_languages'; name = 'Languages' }
            )
        },
        [ordered]@{ id = 'PVTF_scratch_tracker'; name = 'Tracker ID'; type = 'ProjectV2Field' },
        [ordered]@{ id = 'PVTF_scratch_start'; name = 'Start date'; type = 'ProjectV2Field' },
        [ordered]@{ id = 'PVTF_scratch_target'; name = 'Target date'; type = 'ProjectV2Field' }
    )
    views = @()
}
[System.IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $state -Depth 30), $utf8)

& (Join-Path (Join-Path $PSScriptRoot 'FakeGh') 'Build-FakeGh.ps1') -Output (Join-Path $Path 'FakeGh') | Out-Null

Write-Output "Scratch project: $project"
Write-Output 'To point a PowerShell session at the stand-in GitHub CLI:'
Write-Output ("    `$env:HEAVYFLOW_FAKE_GH_STATE = '{0}'" -f $statePath)
Write-Output ("    `$env:PATH = '{0};' + `$env:PATH" -f (Join-Path $Path 'FakeGh'))
Write-Output "    `$env:GH_TOKEN = 'not-a-real-token'    # so that the real gh, if it is reached by mistake, cannot sign in"
