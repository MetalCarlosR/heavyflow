<#
.SYNOPSIS
Tests the shared script functions: the project config, the item report, and
the merge gate.

.DESCRIPTION
The functions that decide something take their GitHub data as an argument,
so these tests feed them the recorded data in tests/Data and need no network.
Prints PASS or FAIL per test and exits 1 when any test fails.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $Filter = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path (Join-Path $repositoryRoot 'scripts') 'Common.ps1')
. (Join-Path (Join-Path $repositoryRoot 'scripts') 'SetupCommon.ps1')
. (Join-Path (Join-Path $repositoryRoot 'scripts') 'SetupStatus.ps1')

$dataRoot = Join-Path $PSScriptRoot 'Data'
$projectRoot = Join-Path $dataRoot 'Project'
$powershell = (Get-Process -Id $PID).Path
$temporaryRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('HeavyflowScriptTests' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temporaryRoot | Out-Null

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

function New-TestProject
{
    # A temporary project folder whose config is the given JSON text.
    param([string] $ConfigText)

    $folder = Join-Path $temporaryRoot ([guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $folder '.claude') -Force | Out-Null
    if ($ConfigText)
    {
        Write-Utf8File -Path (Join-Path (Join-Path $folder '.claude') 'heavyflow.json') -Text $ConfigText
    }
    return $folder
}

function Invoke-Script
{
    # Runs one of the plugin's scripts as its own process.
    param([string] $Script, [string[]] $Arguments)

    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $output = (& $powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path $repositoryRoot 'scripts') $Script) @Arguments 2>&1 |
        ForEach-Object { [string]$_ }) -join "`n"
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousPreference
    return [pscustomobject]@{ ExitCode = $exitCode; Output = $output }
}

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------

Test-Case 'Config: a project without a config file has none' {
    $folder = New-TestProject ''
    Assert-True ($null -eq (Read-HeavyflowConfig -Root $folder)) 'config'
}

Test-Case 'Config: defaults fill in what the file leaves out' {
    $folder = New-TestProject '{ "version": 1, "repository": { "owner": "example-owner", "name": "example-project" } }'
    $config = Read-HeavyflowConfig -Root $folder
    Assert-Equal 'main' $config.repository.baseBranch 'base branch'
    Assert-Equal 'example-owner' $config.project.owner 'project owner follows the repository owner'
    Assert-Equal 'Documentation/ImplementationTracker.md' (@($config.tracker.files) -join ',') 'tracker files'
    Assert-Equal 'Todo' $config.project.statuses.todo 'todo status'
    Assert-Equal 'orchestrator' $config.orchestrator.decisionsThrough 'routing'
    Assert-Equal 'high' $config.models.minimumEffort 'minimum effort'
    Assert-Equal 0 @($config.validation.commands).Count 'validation commands'
}

Test-Case 'Config: document paths follow documents.root' {
    $folder = New-TestProject '{ "version": 1, "documents": { "root": "docs" } }'
    $config = Read-HeavyflowConfig -Root $folder
    Assert-Equal 'docs/TeamWorkflow.md' $config.documents.teamWorkflow 'team workflow'
    Assert-Equal 'docs/ImplementationTracker.md' (@($config.tracker.files) -join ',') 'tracker files'
    Assert-Equal 'docs,AGENTS.md' (@($config.documents.linkCheckRoots) -join ',') 'link check roots'
}

Test-Case 'Config: a list in the file replaces the default list' {
    $folder = New-TestProject '{ "version": 1, "checks": { "excludedPaths": ["dist"] }, "tracker": { "files": [] } }'
    $config = Read-HeavyflowConfig -Root $folder
    Assert-Equal 'dist' (@($config.checks.excludedPaths) -join ',') 'excluded paths'
    Assert-Equal 0 @($config.tracker.files).Count 'tracker files'
}

Test-Case 'Config: a file that is not JSON is an error' {
    $folder = New-TestProject '{ "version": 1, '
    $message = ''
    try
    {
        [void](Read-HeavyflowConfig -Root $folder)
    }
    catch
    {
        $message = $_.Exception.Message
    }
    Assert-Contains @($message) 'not valid JSON' 'error message'
}

Test-Case 'Config: template placeholders count as missing values' {
    $templateText = [System.IO.File]::ReadAllText((Join-Path (Join-Path $repositoryRoot 'templates') 'heavyflow.json'))
    $folder = New-TestProject $templateText
    $config = Read-HeavyflowConfig -Root $folder
    $none = @(Test-HeavyflowConfig -Config $config -Root $folder)
    Assert-Equal 1 $none.Count 'problems without requirements (the placeholder due date)'
    $problems = @(Test-HeavyflowConfig -Config $config -Root $folder -Require @('repository', 'project', 'tracker'))
    Assert-Contains $problems 'repository.owner is not set' 'repository owner'
    Assert-Contains $problems 'repository.name is not set' 'repository name'
    Assert-Contains $problems 'project.number is not set' 'project number'
    Assert-Contains $problems "tracker.files names 'Documentation/ImplementationTracker.md'" 'tracker file'
}

Test-Case 'Config: wrong values are reported' {
    $folder = New-TestProject @'
{
  "version": 2,
  "tracker": { "idPattern": "[A-Z", "milestones": [ { "dueOn": "2030-01-31" }, { "name": "M2", "dueOn": "31 January" } ] },
  "models": { "minimumEffort": "max", "maximumEffort": "high", "reviewer": { "effort": "extreme" } },
  "orchestrator": { "decisionsThrough": "nobody" },
  "validation": { "commands": [ { "name": "Build" } ] },
  "protectedPaths": [ { "pattern": "out/" } ]
}
'@
    $config = Read-HeavyflowConfig -Root $folder
    $problems = @(Test-HeavyflowConfig -Config $config -Root $folder)
    Assert-Contains $problems "version is '2'" 'version'
    Assert-Contains $problems 'tracker.idPattern is not a valid regular expression' 'ID pattern'
    Assert-Contains $problems 'needs a name' 'milestone without a name'
    Assert-Contains $problems "dueOn of 'M2'" 'milestone date'
    Assert-Contains $problems 'minimumEffort is higher' 'effort range'
    Assert-Contains $problems 'models.reviewer.effort' 'reviewer effort'
    Assert-Contains $problems 'orchestrator.decisionsThrough' 'routing'
    Assert-Contains $problems 'validation.commands is a command as text, or an object' 'validation command'
    Assert-Contains $problems 'protectedPaths needs a pattern and a reason' 'protected path'
}

Test-Case 'Config: the sample project is valid' {
    $config = Read-HeavyflowConfig -Root $projectRoot
    $problems = @(Test-HeavyflowConfig -Config $config -Root $projectRoot -Require @('repository', 'project', 'tracker'))
    Assert-Equal 0 $problems.Count "problems ($($problems -join '; '))"
}

Test-Case 'Config: the project is found from a folder below it' {
    $below = Join-Path $projectRoot 'Documentation'
    Assert-Equal ([System.IO.Path]::GetFullPath($projectRoot)) (Get-RepositoryRoot -Start $below) 'root'
}

Test-Case 'Config script: prints the config as JSON' {
    $result = Invoke-Script 'Get-WorkflowConfig.ps1' @('-Root', $projectRoot, '-Require', 'repository,project,tracker')
    Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
    $parsed = $result.Output | ConvertFrom-Json
    Assert-Equal 'example-project' $parsed.config.repository.name 'repository name'
    Assert-Equal '.claude/heavyflow.json' $parsed.configFile 'config file'
    Assert-Equal 'checkpoint' (@($parsed.config.tracker.priorityLabels) -join ',') 'priority labels'
}

function Get-PersonalChoice
{
    # A config with the project's models, and one developer's settings applied.
    param([hashtable] $Personal)

    $config = Read-HeavyflowConfig -Root (New-TestProject '{ "version": 1, "models": { "preferred": ["Opus 5.5", "Fable"], "minimumEffort": "high", "maximumEffort": "max", "reviewer": { "model": "fable", "effort": "xhigh" } } }')
    $choice = Set-PersonalModelChoice -Config $config -Personal ([pscustomobject]$Personal)
    return [pscustomobject]@{ Config = $config; Choice = $choice }
}

Test-Case 'Personal models: without settings the project''s values stay' {
    $result = Get-PersonalChoice @{ models = ''; minimumEffort = ''; maximumEffort = '' }
    Assert-Equal 0 @($result.Choice.applied).Count 'nothing applied'
    Assert-Equal 0 @($result.Choice.problems).Count 'no problems'
    Assert-Equal 'Opus 5.5,Fable' (@($result.Config.models.preferred) -join ',') 'models'
    $none = Get-PersonalChoice @{}
    Assert-Equal 0 @($none.Choice.applied).Count 'settings that are absent'
}

Test-Case 'Personal models: a developer''s settings replace the project''s' {
    $result = Get-PersonalChoice @{ models = ' Sonnet 5.5 ,Haiku 5.5, '; minimumEffort = 'medium'; maximumEffort = '' }
    Assert-Equal 'preferred,minimumEffort' (@($result.Choice.applied) -join ',') 'applied'
    Assert-Equal 'Sonnet 5.5|Haiku 5.5' (@($result.Config.models.preferred) -join '|') 'models, trimmed'
    Assert-Equal 'medium' $result.Config.models.minimumEffort 'lowest effort'
    Assert-Equal 'max' $result.Config.models.maximumEffort 'the highest effort stays the project''s'
    Assert-Equal 'Opus 5.5,Fable' (@($result.Choice.project.preferred) -join ',') 'the project''s models are reported'
    Assert-Equal 'high' $result.Choice.project.minimumEffort 'the project''s lowest effort is reported'
}

Test-Case 'Personal models: the reviewer stays the project''s' {
    $result = Get-PersonalChoice @{ models = 'Haiku 5.5'; minimumEffort = 'low'; maximumEffort = 'low' }
    Assert-Equal 'fable' $result.Config.models.reviewer.model 'reviewer model'
    Assert-Equal 'xhigh' $result.Config.models.reviewer.effort 'reviewer effort'
}

Test-Case 'Personal models: a wrong effort and a range that does not fit are problems' {
    $wrong = Get-PersonalChoice @{ minimumEffort = 'extreme' }
    Assert-Contains @($wrong.Choice.problems) "your Git setting heavyflow.minimumEffort is 'extreme'" 'a wrong effort'
    Assert-Equal 'high' $wrong.Config.models.minimumEffort 'a wrong value is not applied'
    $range = Get-PersonalChoice @{ maximumEffort = 'medium' }
    Assert-Contains @($range.Choice.problems) 'the lowest effort, high, is higher than the highest, medium' 'the range'
}

Test-Case 'Personal switches: off unless set, and a wrong value is a problem' {
    foreach ($value in @('', $null, 'false', 'No', 'off', '0'))
    {
        $off = Read-PersonalSwitch -Name 'autoFix' -Value $value
        Assert-True (-not $off.on) "'$value' is off"
        Assert-Equal '' $off.problem "no problem with '$value'"
    }
    foreach ($value in @('true', 'Yes', 'on', '1', ' true '))
    {
        $on = Read-PersonalSwitch -Name 'autoFix' -Value $value
        Assert-True $on.on "'$value' is on"
        Assert-Equal '' $on.problem "no problem with '$value'"
    }
    $wrong = Read-PersonalSwitch -Name 'autoArchive' -Value 'sometimes'
    Assert-True (-not $wrong.on) 'a wrong value is not on'
    Assert-Contains @($wrong.problem) "your Git setting heavyflow.autoArchive is 'sometimes'; it must be true or false" 'problem'
}

Test-Case 'Config script: reports a missing config and exits 1' {
    $folder = New-TestProject ''
    $result = Invoke-Script 'Get-WorkflowConfig.ps1' @('-Root', $folder)
    Assert-Equal 1 $result.ExitCode 'exit code'
    Assert-Contains @($result.Output) 'no .claude/heavyflow.json' 'message'
    Assert-Contains @($result.Output) '/heavyflow:project-bootstrap' 'what to do'
}

Test-Case 'Config script: reports missing values and exits 1' {
    $folder = New-TestProject '{ "version": 1 }'
    $result = Invoke-Script 'Get-WorkflowConfig.ps1' @('-Root', $folder, '-Require', 'repository')
    Assert-Equal 1 $result.ExitCode 'exit code'
    Assert-Contains @($result.Output) 'heavyflow config: repository.owner is not set' 'message'
}

# ---------------------------------------------------------------------------
# Item report
# ---------------------------------------------------------------------------

$sampleConfig = Read-HeavyflowConfig -Root $projectRoot
$sampleState = [System.IO.File]::ReadAllText((Join-Path $dataRoot 'GitHubState.json')) | ConvertFrom-Json
$sampleItems = @(Get-ProjectTrackerItem -Config $sampleConfig -Root $projectRoot)

function Get-Report
{
    param([string] $Id)

    return @(Get-WorkflowItemReport -Config $sampleConfig -TrackerItems $sampleItems -State $sampleState -Id $Id)[0]
}

Test-Case 'Items: every tracker row is reported' {
    $reports = @(Get-WorkflowItemReport -Config $sampleConfig -TrackerItems $sampleItems -State $sampleState)
    Assert-Equal 'A1,A2,B1,B2,B3,C1,C2,C3' (@($reports | ForEach-Object { $_.id }) -join ',') 'IDs in tracker order'
    Assert-Equal 'A2' (@($reports | Where-Object { $_.ready } | ForEach-Object { $_.id }) -join ',') 'ready items'
}

Test-Case 'Items: an open, unassigned Todo item with closed dependencies is ready' {
    $report = Get-Report 'A2'
    Assert-True $report.ready 'ready'
    Assert-Equal 'ready' $report.state 'state'
    Assert-Equal 0 @($report.reasons).Count 'reasons'
    Assert-Equal 2 $report.issue.number 'issue'
    Assert-Equal 'PVTI_2' $report.project.itemId 'Project item of this repository, not of another'
    Assert-Equal 'CLOSED' @($report.dependsOn)[0].state 'dependency state'
    Assert-Equal 'Alpha' $report.system 'system'
    Assert-Contains @($report.reference) 'Design.md' 'reference from the issue'
}

Test-Case 'Items: a closed item is done, not ready' {
    $report = Get-Report 'A1'
    Assert-Equal 'done' $report.state 'state'
    Assert-True (-not $report.ready) 'not ready'
    Assert-Contains $report.reasons 'issue #1 is closed' 'reason'
}

Test-Case 'Items: an open dependency blocks' {
    $report = Get-Report 'B1'
    Assert-Equal 'blocked' $report.state 'state'
    Assert-Contains $report.reasons 'depends on #2 (A2: Second alpha item), which is open' 'reason'
    Assert-Equal 1 @($report.reasons).Count 'only that reason'
}

Test-Case 'Items: an assigned item with a pull request is in progress' {
    $report = Get-Report 'B2'
    Assert-Equal 'inProgress' $report.state 'state'
    Assert-Contains $report.reasons 'issue #4 is assigned to dev-one' 'assignee'
    Assert-Contains $report.reasons 'pull request #20' 'pull request'
    Assert-Contains $report.reasons "its Project status is 'In progress', not 'Todo'" 'status'
    Assert-Equal 20 @($report.openPullRequests)[0].number 'pull request number'
}

Test-Case 'Items: an item another pull request closes is taken' {
    $report = Get-Report 'B3'
    Assert-Equal 'inProgress' $report.state 'state'
    Assert-Contains $report.reasons 'pull request #20' 'pull request'
    Assert-Equal 1 @($report.reasons).Count 'only that reason'
}

Test-Case 'Items: a decision is needed, and the priority label is seen' {
    $report = Get-Report 'C1'
    Assert-Equal 'decisionNeeded' $report.state 'state'
    Assert-True $report.priority 'priority'
    Assert-Contains $report.reasons "its Project status is 'Decision needed', not 'Todo'" 'status'
}

Test-Case 'Items: an item without an issue is blocked' {
    $report = Get-Report 'C2'
    Assert-Equal 'blocked' $report.state 'state'
    Assert-Contains $report.reasons "no issue titled 'C2: ...' exists" 'reason'
    Assert-True ($null -eq $report.issue) 'no issue'
}

Test-Case 'Items: an issue outside the Project is blocked' {
    $report = Get-Report 'C3'
    Assert-Equal 'blocked' $report.state 'state'
    Assert-Contains $report.reasons 'issue #8 is not in Project 1' 'reason'
}

Test-Case 'Items: an ID with no tracker row and no issue' {
    $report = Get-Report 'Z9'
    Assert-True (-not $report.ready) 'not ready'
    Assert-Contains $report.reasons 'Z9 has no row in a tracker document' 'no row'
    Assert-Contains $report.reasons "no issue titled 'Z9: ...' exists" 'no issue'
}

Test-Case 'Items: without a Depends on line, the tracker row decides' {
    $state = [System.IO.File]::ReadAllText((Join-Path $dataRoot 'GitHubState.json')) | ConvertFrom-Json
    foreach ($issue in $state.issues)
    {
        if ($issue.number -eq 3)
        {
            $issue.body = 'No dependency line.'
        }
    }
    $report = @(Get-WorkflowItemReport -Config $sampleConfig -TrackerItems $sampleItems -State $state -Id 'B1')[0]
    Assert-Contains $report.reasons 'depends on #2' 'reason from the tracker row'
}

Test-Case 'Items: the identifiers for a status change' {
    $target = Get-StatusEditTarget -Config $sampleConfig -State $sampleState
    Assert-Equal 'PVT_example' $target.projectId 'project id'
    Assert-Equal 'PVTSSF_status' $target.statusFieldId 'status field id'
    Assert-Equal 'option_progress' $target.statuses.inProgress.optionId 'in progress option'
    Assert-Equal 'option_done' $target.statuses.done.optionId 'done option'
    Assert-Equal 'Decision needed' $target.statuses.decisionNeeded.name 'decision needed name'
}

Test-Case 'Items: a row that is not on the base branch yet is not ready' {
    $onBase = @($sampleItems | ForEach-Object { $_.Id } | Where-Object { $_ -ne 'A2' })
    $reports = @(Get-WorkflowItemReport -Config $sampleConfig -TrackerItems $sampleItems -State $sampleState -BaseBranchIds $onBase)
    $second = @($reports | Where-Object { $_.id -eq 'A2' })[0]
    Assert-True (-not $second.ready) 'A2 is not ready'
    Assert-Contains @($second.reasons) 'its tracker row is not on main yet; merge the tracker change first' 'the reason'
    $unchecked = @(Get-WorkflowItemReport -Config $sampleConfig -TrackerItems $sampleItems -State $sampleState)
    $same = @(Get-WorkflowItemReport -Config $sampleConfig -TrackerItems $sampleItems -State $sampleState -BaseBranchIds @($sampleItems | ForEach-Object { $_.Id }))
    Assert-Equal (@($unchecked | Where-Object { $_.ready } | ForEach-Object { $_.id }) -join ',') (@($same | Where-Object { $_.ready } | ForEach-Object { $_.id }) -join ',') 'with every row on the base branch, nothing changes'
    Assert-True (@($unchecked | Where-Object { $_.id -eq 'A2' })[0].reasons -notcontains 'its tracker row is not on main yet; merge the tracker change first') 'unknown base branch: the condition is not checked'
}

Test-Case 'Config: a validation command may be plain text, and each gets a shell' {
    $folder = New-TestProject '{ "version": 1, "validation": { "commands": [ "cargo build", { "name": "Test", "run": "cargo test" }, { "name": "Script", "run": "powershell -NoProfile -File Tests/Run.ps1" }, { "name": "Forced", "run": "make all", "shell": "bash" } ] } }'
    $config = Read-HeavyflowConfig -Root $folder
    $commands = @($config.validation.commands)
    Assert-Equal 4 $commands.Count 'commands'
    Assert-Equal 'cargo build' $commands[0].name 'plain text names itself'
    Assert-Equal 'cargo build' $commands[0].run 'plain text is the command'
    Assert-Equal 'powershell,powershell,bash,bash' (@($commands | ForEach-Object { $_.shell }) -join ',') 'shells'
    Assert-Equal 0 @(Test-HeavyflowConfig -Config $config -Root $folder).Count 'problems'
    $wrong = New-TestProject '{ "version": 1, "validation": { "commands": [ { "name": "Build", "run": "make", "shell": "fish" } ] } }'
    $problems = @(Test-HeavyflowConfig -Config (Read-HeavyflowConfig -Root $wrong) -Root $wrong)
    Assert-Contains $problems "the shell of 'Build' must be powershell or bash" 'an unknown shell'
}

# ---------------------------------------------------------------------------
# Dates
# ---------------------------------------------------------------------------

# The recorded data has dates around January 2030; "today" is fixed so that
# what is overdue or in the past does not depend on when the tests run.
$fixedToday = '2030-01-01'

function Get-DatedReport
{
    return @(Get-WorkflowItemReport -Config $sampleConfig -TrackerItems $sampleItems -State $sampleState -Today $fixedToday)
}

function Get-DatePlanEntry
{
    # The plan entries for requests written as @{ id; start; target }.
    param([hashtable[]] $Requests)

    $objects = @($Requests | ForEach-Object { [pscustomobject]$_ })
    return @(Get-ItemDatePlan -Config $sampleConfig -Reports (Get-DatedReport) -Requests $objects -Today $fixedToday)
}

Test-Case 'Dates: the item report shows them, and what is overdue' {
    $reports = Get-DatedReport
    $byId = @{}
    foreach ($report in $reports)
    {
        $byId[$report.id] = $report
    }
    Assert-Equal '2030-01-20' $byId['A2'].project.targetDate 'A2 target'
    Assert-Equal '' $byId['A2'].project.startDate 'A2 has no start date'
    Assert-Equal '2030-01-21' $byId['B1'].project.startDate 'B1 start'
    Assert-Equal '2030-01-31' $byId['B1'].project.targetDate 'B1 target'
    Assert-Equal '' $byId['C1'].project.targetDate 'C1 has no target date'
    Assert-True $byId['B2'].overdue 'B2, open with a target in the past, is overdue'
    Assert-True (-not $byId['A1'].overdue) 'A1 is done, so not overdue'
    Assert-True (-not $byId['A2'].overdue) 'A2 is not overdue yet'
    $target = Get-StatusEditTarget -Config $sampleConfig -State $sampleState
    Assert-Equal 'PVTF_start' $target.startDateFieldId 'start date field'
    Assert-Equal 'PVTF_target' $target.targetDateFieldId 'target date field'
}

Test-Case 'Dates: a new date is a change, the same date is not' {
    $entry = (Get-DatePlanEntry @(@{ id = 'A2'; target = '2030-01-25' }))[0]
    Assert-True $entry.changeTarget 'target changes'
    Assert-True (-not $entry.changeStart) 'start does not'
    Assert-Equal '2030-01-20' $entry.currentTarget 'current target'
    Assert-Equal '2030-01-25' $entry.newTarget 'new target'
    Assert-Equal 'PVTI_2' $entry.itemId 'Project item'
    Assert-Equal 0 (@($entry.errors).Count + @($entry.warnings).Count) 'errors and warnings'
    $same = (Get-DatePlanEntry @(@{ id = 'A2'; target = '2030-01-20' }))[0]
    Assert-True (-not $same.changeTarget) 'the same date is no change'
}

Test-Case 'Dates: none removes a date, and a date left out stays' {
    $entry = (Get-DatePlanEntry @(@{ id = 'B1'; start = 'none' }))[0]
    Assert-True $entry.changeStart 'start changes'
    Assert-Equal '' $entry.newStart 'start is removed'
    Assert-True (-not $entry.changeTarget) 'target stays'
    Assert-Equal '2030-01-31' $entry.newTarget 'target'
}

Test-Case 'Dates: what cannot be carried out is an error' {
    $plan = Get-DatePlanEntry @(
        @{ id = 'Z9'; target = '2030-01-10' }, @{ id = 'C2'; target = '2030-01-10' }, @{ id = 'C3'; target = '2030-01-10' },
        @{ id = 'A2'; target = '20-01-2030' }, @{ id = 'C1'; target = '2030-02-30' },
        @{ id = 'B1'; start = '2030-02-05' }, @{ id = 'A2'; start = '2030-01-02' }
    )
    Assert-Contains @($plan[0].errors) 'is not a tracker item with an issue on the Project' 'an unknown ID'
    Assert-Contains @($plan[1].errors) 'is not a tracker item with an issue on the Project' 'an item without an issue'
    Assert-Contains @($plan[2].errors) 'is not a tracker item with an issue on the Project' 'an issue outside the Project'
    Assert-Contains @($plan[3].errors) "'20-01-2030' is not a date" 'a date in another form'
    Assert-Contains @($plan[4].errors) "'2030-02-30' is not a date" 'a day that does not exist'
    Assert-Contains @($plan[5].errors) 'the start date 2030-02-05 is after the target date 2030-01-31' 'a start after the target'
    Assert-Contains @($plan[6].errors) 'is requested twice' 'the same item twice'
}

Test-Case 'Dates: what the developer should weigh is a warning' {
    $late = (Get-DatePlanEntry @(@{ id = 'A2'; target = '2030-02-10' }))[0]
    Assert-Contains @($late.warnings) "is after 2030-01-31, when milestone 'M1' is due" 'after the milestone'
    Assert-Equal 0 @($late.errors).Count 'a warning is not an error'

    $early = (Get-DatePlanEntry @(@{ id = 'B1'; start = 'none'; target = '2030-01-15' }))[0]
    Assert-Contains @($early.warnings) 'is before 2030-01-20, the target of A2, which it depends on' 'before its dependency'

    $together = Get-DatePlanEntry @(@{ id = 'B1'; start = 'none'; target = '2030-01-15' }, @{ id = 'A2'; target = '2030-01-10' })
    Assert-Equal 0 @($together[0].warnings).Count "the dependency's new target counts, whatever the order"

    $past = (Get-DatePlanEntry @(@{ id = 'A2'; target = '2029-12-15' }))[0]
    Assert-Contains @($past.warnings) 'is in the past' 'in the past'

    $done = (Get-DatePlanEntry @(@{ id = 'A1'; target = '2030-01-05' }))[0]
    Assert-Contains @($done.warnings) 'the item is already done' 'done'

    $free = (Get-DatePlanEntry @(@{ id = 'C1'; target = '2031-06-01' }))[0]
    Assert-Equal 0 @($free.warnings).Count 'a milestone without a due date sets no limit'
}

# ---------------------------------------------------------------------------
# Merge gate
# ---------------------------------------------------------------------------

$headCommit = '1111111111111111111111111111111111111111'
$cleanReport = "Reviewed $headCommit on Fable against main`nRules read: AGENTS.md`n`n## Boundaries`n- None.`n`n## Documentation and tracking`n- [minor] Documentation/Guide.md:3: a typo - fix it`n`n## Conventions`n- None.`n`n## Correctness`n- None.`n`nResult: clean`n"
$passingCheck = @{
    __typename = 'CheckRun'; name = 'Repository checks'; status = 'COMPLETED'; conclusion = 'SUCCESS'
    startedAt = '2030-01-01T10:00:00Z'; completedAt = '2030-01-01T10:01:00Z'
}

function New-PullRequestData
{
    # A pull request as "gh pr view --json ..." returns it, with overrides.
    param([hashtable] $Overrides = @{})

    $data = @{
        number = 20
        title = 'A2: Add the second alpha item'
        body = "Adds it.`n`nCloses #2"
        state = 'OPEN'
        isDraft = $false
        mergeable = 'MERGEABLE'
        headRefOid = $headCommit
        headRefName = 'dev/A2-second-alpha-item'
        baseRefName = 'main'
        author = @{ login = 'dev-one' }
        reviews = @()
        comments = @(@{ author = @{ login = 'dev-one' }; body = $cleanReport; createdAt = '2030-01-01T11:00:00Z' })
        commits = @(@{ oid = '0000000000000000000000000000000000000000' }, @{ oid = $headCommit })
        statusCheckRollup = @($passingCheck)
        url = 'https://github.com/example-owner/example-project/pull/20'
    }
    foreach ($key in $Overrides.Keys)
    {
        $data[$key] = $Overrides[$key]
    }
    return ((ConvertTo-Json -InputObject $data -Depth 10) | ConvertFrom-Json)
}

function Get-Gate
{
    param([hashtable] $Overrides = @{}, [string[]] $Collaborators = @('dev-one'))

    return (Get-MergeGateReport -Config $sampleConfig -PullRequest (New-PullRequestData $Overrides) -Collaborators $Collaborators)
}

function Get-Condition
{
    param($Report, [string] $Name)

    return @($Report.conditions | Where-Object { $_.name -eq $Name })[0]
}

Test-Case 'Gate: a ready pull request with a clean review passes, solo' {
    $report = Get-Gate
    Assert-True $report.pass "pass ($(@($report.conditions | Where-Object { -not $_.pass } | ForEach-Object { $_.detail }) -join '; '))"
    Assert-Equal 'reviewer' $report.mode 'mode'
    Assert-Equal 5 @($report.conditions).Count 'conditions'
    Assert-Equal $headCommit $report.pullRequest.headCommit 'head commit'
}

Test-Case 'Gate: a draft does not pass' {
    $report = Get-Gate @{ isDraft = $true }
    Assert-True (-not $report.pass) 'fails'
    Assert-True (-not (Get-Condition $report 'not a draft').pass) 'draft condition'
}

Test-Case 'Gate: a conflict does not pass' {
    $report = Get-Gate @{ mergeable = 'CONFLICTING' }
    Assert-True (-not (Get-Condition $report 'mergeable').pass) 'mergeable condition'
    Assert-Contains @((Get-Condition $report 'mergeable').detail) 'CONFLICTING' 'detail'
}

Test-Case 'Gate: a merged pull request does not pass' {
    $report = Get-Gate @{ state = 'MERGED' }
    Assert-True (-not (Get-Condition $report 'open').pass) 'open condition'
}

Test-Case 'Gate: a failing check does not pass' {
    $failing = @{ __typename = 'CheckRun'; name = 'Build'; status = 'COMPLETED'; conclusion = 'FAILURE'; startedAt = '2030-01-01T10:00:00Z' }
    $report = Get-Gate @{ statusCheckRollup = @($passingCheck, $failing) }
    Assert-True (-not (Get-Condition $report 'checks').pass) 'checks condition'
    Assert-Contains @((Get-Condition $report 'checks').detail) "'Build' is FAILURE" 'detail'
}

Test-Case 'Gate: a check still running does not pass' {
    $running = @{ __typename = 'CheckRun'; name = 'Build'; status = 'IN_PROGRESS'; conclusion = ''; startedAt = '2030-01-01T10:00:00Z' }
    $report = Get-Gate @{ statusCheckRollup = @($passingCheck, $running) }
    Assert-Contains @((Get-Condition $report 'checks').detail) "'Build' is IN_PROGRESS" 'detail'
}

Test-Case 'Gate: only the latest run of a check counts' {
    $cancelled = @{ __typename = 'CheckRun'; name = 'Build'; status = 'COMPLETED'; conclusion = 'CANCELLED'; startedAt = '2030-01-01T09:00:00Z' }
    $rerun = @{ __typename = 'CheckRun'; name = 'Build'; status = 'COMPLETED'; conclusion = 'SUCCESS'; startedAt = '2030-01-01T09:30:00Z' }
    $skipped = @{ __typename = 'CheckRun'; name = 'Optional'; status = 'COMPLETED'; conclusion = 'SKIPPED'; startedAt = '2030-01-01T09:30:00Z' }
    $status = @{ __typename = 'StatusContext'; context = 'external/status'; state = 'SUCCESS'; startedAt = '2030-01-01T09:30:00Z' }
    $report = Get-Gate @{ statusCheckRollup = @($rerun, $cancelled, $passingCheck, $skipped, $status) }
    Assert-True (Get-Condition $report 'checks').pass "checks condition ($((Get-Condition $report 'checks').detail))"
}

Test-Case 'Gate: a required check that has not run does not pass' {
    $other = @{ __typename = 'CheckRun'; name = 'Build'; status = 'COMPLETED'; conclusion = 'SUCCESS'; startedAt = '2030-01-01T10:00:00Z' }
    $report = Get-Gate @{ statusCheckRollup = @($other) }
    Assert-Contains @((Get-Condition $report 'checks').detail) "required check 'Repository checks' has not run" 'detail'
}

Test-Case 'Gate: a required check that was skipped does not pass' {
    $skipped = @{ __typename = 'CheckRun'; name = 'Repository checks'; status = 'COMPLETED'; conclusion = 'SKIPPED'; startedAt = '2030-01-01T10:00:00Z' }
    $report = Get-Gate @{ statusCheckRollup = @($skipped) }
    Assert-Contains @((Get-Condition $report 'checks').detail) "required check 'Repository checks' is SKIPPED" 'detail'
}

$buildCheckConfig = Read-HeavyflowConfig -Root (New-TestProject @'
{
  "version": 1,
  "merge": {
    "requiredChecks": [
      "Repository checks",
      { "name": "Build and test", "unlessOnlyPaths": ["Documentation/", "*.md"] }
    ]
  }
}
'@)
$buildSuccess = @{ __typename = 'CheckRun'; name = 'Build and test'; status = 'COMPLETED'; conclusion = 'SUCCESS'; startedAt = '2030-01-01T10:00:00Z' }

function Get-BuildGate
{
    # The checks condition of a gate whose config also requires a build check,
    # except for changes that touch only documentation.
    param([string[]] $Files, [object[]] $Checks)

    $overrides = @{ statusCheckRollup = @($Checks) }
    if ($null -ne $Files)
    {
        $overrides['files'] = @($Files | ForEach-Object { @{ path = $_ } })
    }
    $report = Get-MergeGateReport -Config $buildCheckConfig -PullRequest (New-PullRequestData $overrides) -Collaborators @('dev-one')
    return (Get-Condition $report 'checks')
}

Test-Case 'Gate: a build check is not required for a documentation-only change' {
    $checks = Get-BuildGate @('Documentation/Guide.md', 'README.md', 'Documentation/Sub/Note.md') @($passingCheck)
    Assert-True $checks.pass "checks condition ($($checks.detail))"
    Assert-Contains @($checks.detail) "'Build and test' is not required for this change" 'detail'
}

Test-Case 'Gate: a build check is required as soon as one other file changes' {
    $checks = Get-BuildGate @('Documentation/Guide.md', 'Source/Module.cs') @($passingCheck)
    Assert-True (-not $checks.pass) 'checks condition'
    Assert-Contains @($checks.detail) "required check 'Build and test' has not run" 'detail'
    $both = Get-BuildGate @('Documentation/Guide.md', 'Source/Module.cs') @($passingCheck, $buildSuccess)
    Assert-True $both.pass "passes once the build check succeeded ($($both.detail))"
}

Test-Case 'Gate: a skipped build check does not pass for a change that needs it' {
    $skipped = @{ __typename = 'CheckRun'; name = 'Build and test'; status = 'COMPLETED'; conclusion = 'SKIPPED'; startedAt = '2030-01-01T10:00:00Z' }
    $checks = Get-BuildGate @('Source/Module.cs') @($passingCheck, $skipped)
    Assert-Contains @($checks.detail) "required check 'Build and test' is SKIPPED" 'detail'
    $documentation = Get-BuildGate @('README.md') @($passingCheck, $skipped)
    Assert-True $documentation.pass "a skipped build check is fine for a documentation-only change ($($documentation.detail))"
}

Test-Case 'Gate: a build check that ran and failed fails any change' {
    $failed = @{ __typename = 'CheckRun'; name = 'Build and test'; status = 'COMPLETED'; conclusion = 'FAILURE'; startedAt = '2030-01-01T10:00:00Z' }
    $checks = Get-BuildGate @('README.md') @($passingCheck, $failed)
    Assert-Contains @($checks.detail) "'Build and test' is FAILURE" 'detail'
}

Test-Case 'Gate: without the list of changed files, every required check is required' {
    $checks = Get-BuildGate $null @($passingCheck)
    Assert-Contains @($checks.detail) "required check 'Build and test' has not run" 'detail'
}

Test-Case 'Gate: path patterns' {
    Assert-True (Test-PathPattern 'Documentation/Sub/Note.md' 'Documentation/') 'a folder covers what is below it'
    Assert-True (Test-PathPattern 'documentation/Guide.md' 'Documentation/') 'case does not matter'
    Assert-True (-not (Test-PathPattern 'DocumentationTools/a.md' 'Documentation/')) 'a folder is not a name prefix'
    Assert-True (Test-PathPattern 'Source/Deep/Read.md' '*.md') 'a wildcard crosses folders'
    Assert-True (-not (Test-PathPattern 'Source/Read.md.txt' '*.md')) 'a wildcard covers the whole path'
    Assert-True (Test-PathPattern 'LICENSE' 'LICENSE') 'one file'
    Assert-True (-not (Test-PathPattern 'Source/a.cs' '')) 'an empty pattern matches nothing'
}

Test-Case 'Config: a required check is a name, or an object with a name' {
    $folder = New-TestProject '{ "version": 1, "merge": { "requiredChecks": [ "Checks", { "unlessOnlyPaths": ["*.md"] } ] } }'
    $problems = @(Test-HeavyflowConfig -Config (Read-HeavyflowConfig -Root $folder) -Root $folder)
    Assert-Contains $problems 'every entry of merge.requiredChecks' 'entry without a name'
    $none = @(Test-HeavyflowConfig -Config $buildCheckConfig -Root $folder)
    Assert-Equal 0 $none.Count "a valid list ($($none -join '; '))"
}

Test-Case 'Gate, solo: no reviewer report' {
    $report = Get-Gate @{ comments = @(@{ author = @{ login = 'dev-one' }; body = 'Looks fine to me.'; createdAt = '2030-01-01T11:00:00Z' }) }
    Assert-Contains @((Get-Condition $report 'approval').detail) 'no reviewer report' 'detail'
}

Test-Case 'Gate, solo: a report for a commit of another pull request' {
    $body = $cleanReport.Replace($headCommit, '2222222222222222222222222222222222222222')
    $report = Get-Gate @{ comments = @(@{ author = @{ login = 'dev-one' }; body = $body; createdAt = '2030-01-01T11:00:00Z' }) }
    Assert-Contains @((Get-Condition $report 'approval').detail) 'not a commit of this pull request' 'detail'
}

Test-Case 'Gate, solo: the latest report decides' {
    $needsChanges = $cleanReport.Replace('Result: clean', 'Result: changes needed')
    $older = @{ author = @{ login = 'dev-one' }; body = $needsChanges; createdAt = '2030-01-01T11:00:00Z' }
    $newer = @{ author = @{ login = 'dev-one' }; body = $cleanReport; createdAt = '2030-01-01T12:00:00Z' }
    Assert-True (Get-Condition (Get-Gate @{ comments = @($newer, $older) }) 'approval').pass 'clean after changes'
    $older.body = $cleanReport
    $newer.body = $needsChanges
    $report = Get-Gate @{ comments = @($older, $newer) }
    Assert-Contains @((Get-Condition $report 'approval').detail) "ends with 'Result: changes needed'" 'changes after clean'
}

Test-Case 'Gate, solo: a report on an earlier commit of the pull request still counts' {
    $body = $cleanReport.Replace($headCommit, '0000000000000000000000000000000000000000')
    $report = Get-Gate @{ comments = @(@{ author = @{ login = 'dev-one' }; body = $body; createdAt = '2030-01-01T11:00:00Z' }) }
    Assert-True (Get-Condition $report 'approval').pass 'approval'
}

Test-Case 'Gate, solo: commits pushed after the reviewed one are counted' {
    $current = Get-Gate
    Assert-Equal 0 $current.commitsAfterReview 'the report is for the latest commit'
    Assert-True (-not (Get-Condition $current 'approval').detail.Contains('not reviewed')) 'nothing to say then'

    $fixOne = '3333333333333333333333333333333333333333'
    $fixTwo = '2222222222222222222222222222222222222222'
    $later = Get-Gate @{ headRefOid = $fixTwo; commits = @(@{ oid = $headCommit }, @{ oid = $fixOne }, @{ oid = $fixTwo }) }
    Assert-True (Get-Condition $later 'approval').pass 'the gate leaves the judgement to the one who merges'
    Assert-Equal 2 $later.commitsAfterReview 'two commits'
    Assert-Contains @((Get-Condition $later 'approval').detail) '2 later commit(s) are not reviewed' 'detail'

    $review = Get-Gate @{ reviews = @(@{ author = @{ login = 'dev-two' }; state = 'APPROVED'; submittedAt = '2030-01-01T12:00:00Z' }) } @('dev-one', 'dev-two')
    Assert-Equal 0 $review.commitsAfterReview 'not counted when other developers approve'
}

Test-Case 'Gate, solo: a report posted inside a code fence is still read' {
    $fenced = '```text' + "`n" + $cleanReport + '```' + "`n"
    $report = Get-Gate @{ comments = @(@{ author = @{ login = 'dev-one' }; body = $fenced; createdAt = '2030-01-01T11:00:00Z' }) }
    Assert-True (Get-Condition $report 'approval').pass "approval ($((Get-Condition $report 'approval').detail))"
    $fencedChanges = $fenced.Replace('Result: clean', 'Result: changes needed')
    $report = Get-Gate @{ comments = @(@{ author = @{ login = 'dev-one' }; body = $fencedChanges; createdAt = '2030-01-01T11:00:00Z' }) }
    Assert-Contains @((Get-Condition $report 'approval').detail) "ends with 'Result: changes needed'" 'changes needed inside a fence'
}

function Get-ApprovalOf
{
    # The approval condition for a pull request whose only comment is -Body.
    param([string] $Body)

    $report = Get-Gate @{ comments = @(@{ author = @{ login = 'dev-one' }; body = $Body; createdAt = '2030-01-01T11:00:00Z' }) }
    return (Get-Condition $report 'approval')
}

Test-Case 'Gate, solo: a report that was summarized or rearranged does not count' {
    $summary = "Reviewed $headCommit on Fable against main`n`nThe change is fine; one typo in the guide.`n`nResult: clean`n"
    $approval = Get-ApprovalOf $summary
    Assert-True (-not $approval.pass) 'a summary that keeps the first and last line'
    Assert-Contains @($approval.detail) "its second line is not the 'Rules read:' line" 'the reason for the summary'
    Assert-Contains @($approval.detail) 'Run the reviewer again and post its report unchanged' 'what to do'

    $moved = $cleanReport.Replace("Rules read: AGENTS.md`n", "Rules read: AGENTS.md`nResult: clean`n")
    $approval = Get-ApprovalOf $moved
    Assert-True (-not $approval.pass) 'a result line moved to the top'
    Assert-Contains @($approval.detail) "the section '## Boundaries' is missing before the Result line" 'the reason for the moved line'

    $dropped = $cleanReport.Replace("## Conventions`n- None.`n`n", '')
    Assert-Contains @((Get-ApprovalOf $dropped).detail) "the section '## Conventions' is missing" 'a section left out'

    $empty = $cleanReport.Replace("## Correctness`n- None.`n", "## Correctness`n")
    Assert-Contains @((Get-ApprovalOf $empty).detail) "the section '## Correctness' has no entry" 'a section without an entry'

    $noResult = $cleanReport.Replace('Result: clean', 'All good.')
    Assert-Contains @((Get-ApprovalOf $noResult).detail) "it has no line 'Result: clean' or 'Result: changes needed'" 'no result line'
}

Test-Case 'Gate, solo: text after the result line is not part of the report' {
    $withNotes = $cleanReport + "`nNotes for the caller: the earlier run found two problems, both fixed.`n"
    $approval = Get-ApprovalOf $withNotes
    Assert-True $approval.pass "approval ($($approval.detail))"
    $changes = $cleanReport.Replace('Result: clean', 'Result: changes needed') + "`nResult: clean`n"
    Assert-Contains @((Get-ApprovalOf $changes).detail) "ends with 'Result: changes needed'" 'a second result line does not replace the first'
}

Test-Case 'Gate, solo: a comment that is not a report is passed over' {
    Assert-True ($null -eq (Read-ReviewerReport -Text "Looks good to me.`nResult: clean")) 'an ordinary comment'
    $read = Read-ReviewerReport -Text $cleanReport
    Assert-Equal $headCommit $read.commit 'commit'
    Assert-Equal 'Result: clean' $read.result 'result'
    Assert-Equal '' $read.problem 'problem'
}

Test-Case 'Gate, two developers: an approval by the other developer passes' {
    $review = @{ author = @{ login = 'dev-two' }; state = 'APPROVED'; submittedAt = '2030-01-01T12:00:00Z' }
    $report = Get-Gate @{ reviews = @($review); comments = @() } @('dev-one', 'dev-two')
    Assert-Equal 'review' $report.mode 'mode'
    Assert-True $report.pass 'pass'
    Assert-Contains @((Get-Condition $report 'approval').detail) 'approved by dev-two' 'detail'
}

Test-Case 'Gate, two developers: a clean reviewer report is not an approval' {
    $report = Get-Gate @{} @('dev-one', 'dev-two')
    Assert-Contains @((Get-Condition $report 'approval').detail) 'no review by another developer' 'detail'
}

Test-Case "Gate, two developers: the author's own review does not count" {
    $review = @{ author = @{ login = 'dev-one' }; state = 'APPROVED'; submittedAt = '2030-01-01T12:00:00Z' }
    $report = Get-Gate @{ reviews = @($review) } @('dev-one', 'dev-two')
    Assert-True (-not (Get-Condition $report 'approval').pass) 'approval'
}

Test-Case 'Gate, two developers: a later request for changes withdraws the approval' {
    $approved = @{ author = @{ login = 'dev-two' }; state = 'APPROVED'; submittedAt = '2030-01-01T12:00:00Z' }
    $changes = @{ author = @{ login = 'dev-two' }; state = 'CHANGES_REQUESTED'; submittedAt = '2030-01-01T13:00:00Z' }
    $comment = @{ author = @{ login = 'dev-two' }; state = 'COMMENTED'; submittedAt = '2030-01-01T14:00:00Z' }
    $report = Get-Gate @{ reviews = @($changes, $approved, $comment) } @('dev-one', 'dev-two')
    Assert-Contains @((Get-Condition $report 'approval').detail) 'requested changes' 'detail'
    $changes.submittedAt = '2030-01-01T11:00:00Z'
    Assert-True (Get-Condition (Get-Gate @{ reviews = @($changes, $approved, $comment) } @('dev-one', 'dev-two')) 'approval').pass 'approval after the changes'
}

function Get-TeamGate
{
    # The gate report for a config whose merge and team parts are given as
    # JSON text, such as '"merge": { "approval": "review" }'.
    param([string] $Settings, [hashtable] $Overrides = @{}, [string[]] $Collaborators = @('dev-one'))

    $folder = New-TestProject ('{ "version": 1, ' + $Settings + ' }')
    $config = Read-HeavyflowConfig -Root $folder
    $overridesWithChecks = @{ statusCheckRollup = @() }
    foreach ($key in $Overrides.Keys)
    {
        $overridesWithChecks[$key] = $Overrides[$key]
    }
    return (Get-MergeGateReport -Config $config -PullRequest (New-PullRequestData $overridesWithChecks) -Collaborators $Collaborators)
}

function New-Review
{
    param([string] $Login, [string] $State = 'APPROVED', [string] $Time = '2030-01-01T12:00:00Z')

    return @{ author = @{ login = $Login }; state = $State; submittedAt = $Time }
}

Test-Case 'Gate, team: named developers decide the mode, not the collaborator list' {
    $solo = Get-TeamGate '"team": { "developers": ["dev-one"] }' @{} @('dev-one', 'a-bot', 'a-reader')
    Assert-Equal 'reviewer' $solo.mode 'one named developer stays solo, whoever else has access'
    Assert-True (Get-Condition $solo 'approval').pass 'and the clean reviewer report approves'
    $pair = Get-TeamGate '"team": { "developers": ["dev-one", "dev-two"] }' @{} @('dev-one')
    Assert-Equal 'review' $pair.mode 'two named developers need a review'
    $unknown = Get-TeamGate '"team": { "developers": ["dev-one", "dev-two"] }' @{ reviews = @((New-Review 'dev-two')) } @()
    Assert-True (Get-Condition $unknown 'approval').pass 'named developers make the gate independent of the collaborator list'
}

Test-Case 'Gate, team: the approval can be fixed to the reviewer report or to a review' {
    $report = Get-TeamGate '"merge": { "approval": "reviewer" }' @{} @('dev-one', 'dev-two')
    Assert-Equal 'reviewer' $report.mode 'the reviewer report, with two developers'
    Assert-True (Get-Condition $report 'approval').pass 'a clean report approves'
    $review = Get-TeamGate '"merge": { "approval": "review" }' @{} @('dev-one')
    Assert-Equal 'review' $review.mode 'a review, with one collaborator'
    Assert-Contains @((Get-Condition $review 'approval').detail) 'no review by another developer' 'a clean report is then not enough'
}

Test-Case 'Gate, team: several approvals, counted per developer' {
    $settings = '"team": { "developers": ["dev-one", "dev-two", "dev-three", "dev-four"] }, "merge": { "approvals": 2 }'
    $none = Get-TeamGate $settings
    Assert-Contains @((Get-Condition $none 'approval').detail) '2 approvals are needed' 'none yet'
    $one = Get-TeamGate $settings @{ reviews = @((New-Review 'dev-two')) }
    Assert-Contains @((Get-Condition $one 'approval').detail) '1 of 2 approvals: approved by dev-two' 'one of two'
    $two = Get-TeamGate $settings @{ reviews = @((New-Review 'dev-two'), (New-Review 'dev-three' 'APPROVED' '2030-01-01T13:00:00Z')) }
    Assert-True (Get-Condition $two 'approval').pass 'two of two'
    Assert-Equal 2 $two.approvalsRequired 'approvals required'
    $twice = Get-TeamGate $settings @{ reviews = @((New-Review 'dev-two'), (New-Review 'dev-two' 'APPROVED' '2030-01-01T13:00:00Z')) }
    Assert-True (-not (Get-Condition $twice 'approval').pass) 'one developer approving twice is one approval'
    $objection = Get-TeamGate $settings @{ reviews = @((New-Review 'dev-two'), (New-Review 'dev-three'), (New-Review 'dev-four' 'CHANGES_REQUESTED' '2030-01-01T14:00:00Z')) }
    Assert-Contains @((Get-Condition $objection 'approval').detail) 'dev-four requested changes' 'a request for changes blocks, whatever the count'
    $outsider = Get-TeamGate $settings @{ reviews = @((New-Review 'dev-two'), (New-Review 'a-reader' 'APPROVED' '2030-01-01T13:00:00Z')) }
    Assert-True (-not (Get-Condition $outsider 'approval').pass) 'a review by someone who is not a developer does not count'
}

Test-Case 'Gate, team: whom to ask for a review' {
    $others = Get-TeamGate '"team": { "developers": ["dev-one", "dev-two", "dev-three"] }'
    Assert-Equal 'dev-two,dev-three' ($others.reviewRequest -join ',') 'the other developers, by default'
    $nobody = Get-TeamGate '"team": { "developers": ["dev-one", "dev-two"] }, "merge": { "requestReview": "none" }'
    Assert-Equal 0 @($nobody.reviewRequest).Count 'nobody'
    $listed = Get-TeamGate '"merge": { "requestReview": ["dev-lead", "dev-one"] }' @{} @('dev-one', 'dev-two', 'dev-lead')
    Assert-Equal 'dev-lead' ($listed.reviewRequest -join ',') 'the listed logins, without the author'
    $alone = Get-TeamGate '"team": { "developers": ["dev-one"] }'
    Assert-Equal 0 @($alone.reviewRequest).Count 'a developer working alone asks nobody'
}

Test-Case 'Config: team and approval settings are checked' {
    $folder = New-TestProject '{ "version": 1, "team": { "developers": ["dev-one", "dev-two"] }, "merge": { "approval": "review", "approvals": 2, "requestReview": "sometimes" } }'
    $problems = @(Test-HeavyflowConfig -Config (Read-HeavyflowConfig -Root $folder) -Root $folder)
    Assert-Contains $problems "names 2 developer(s), so at most 1 can approve another's pull request" 'more approvals than other developers'
    Assert-Contains $problems "merge.requestReview must be 'others', 'none', or a list of GitHub logins" 'an unknown request setting'
    $wrong = New-TestProject '{ "version": 1, "merge": { "approval": "always", "approvals": 0 } }'
    $problems = @(Test-HeavyflowConfig -Config (Read-HeavyflowConfig -Root $wrong) -Root $wrong)
    Assert-Contains $problems "merge.approval must be 'auto', 'reviewer', or 'review'" 'an unknown approval'
    Assert-Contains $problems 'merge.approvals must be a whole number, 1 or more' 'zero approvals'
    $defaults = Read-HeavyflowConfig -Root (New-TestProject '{ "version": 1 }')
    Assert-Equal 'auto' $defaults.merge.approval 'default approval'
    Assert-Equal 1 $defaults.merge.approvals 'default approvals'
    Assert-Equal 'others' $defaults.merge.requestReview 'default request'
    Assert-Equal 0 @($defaults.team.developers).Count 'default developers'
}

Test-Case 'Gate: unknown collaborators cannot be decided' {
    $report = Get-Gate @{} @()
    Assert-True (-not $report.pass) 'fails'
    Assert-Contains @((Get-Condition $report 'approval').detail) 'could not be read' 'detail'
}

Test-Case 'Gate: without required checks, passing checks are enough' {
    $folder = New-TestProject '{ "version": 1 }'
    $config = Read-HeavyflowConfig -Root $folder
    $report = Get-MergeGateReport -Config $config -PullRequest (New-PullRequestData @{ statusCheckRollup = @() }) -Collaborators @('dev-one')
    Assert-True (Get-Condition $report 'checks').pass 'checks condition'
    Assert-Equal 0 @($report.githubChecks).Count 'no check is named'
    $withCheck = Get-MergeGateReport -Config $config -PullRequest (New-PullRequestData @{ statusCheckRollup = @($passingCheck) }) -Collaborators @('dev-one')
    Assert-Equal 'Repository checks' (@($withCheck.githubChecks) -join ',') 'a check that passed on GitHub is named'
    Assert-Equal 'no check ran on GitHub, and the config requires none' (Get-Condition $report 'checks').detail 'detail'
}

# ---------------------------------------------------------------------------
# Setup: the GitHub Project plan
# ---------------------------------------------------------------------------

$sampleSystems = @('Alpha', 'Beta', 'Gamma')

function New-Field
{
    param([string] $Name, [string[]] $Options = @())

    return ((ConvertTo-Json -InputObject @{
                id = "field_$Name"; name = $Name
                options = @($Options | ForEach-Object { @{ id = "option_$_"; name = $_ } })
            } -Depth 5) | ConvertFrom-Json)
}

Test-Case 'Setup: a project with nothing on GitHub gets everything' {
    $existing = [pscustomobject]@{ milestones = @('M1'); project = $null; itemCount = -1; fields = @() }
    $steps = @(Get-ProjectSetupPlan -Config $sampleConfig -Systems $sampleSystems -Existing $existing)
    Assert-Equal 'milestone,project,link,field,field,field,field,statusOptions' (@($steps | ForEach-Object { $_.kind }) -join ',') 'steps'
    $texts = @($steps | ForEach-Object { $_.text })
    Assert-Contains $texts "create milestone 'Later'" 'milestone'
    Assert-Contains $texts "create Project 'Example' for example-owner" 'project'
    Assert-Contains $texts "add field 'System' (single select) with options: Alpha, Beta, Gamma" 'system field'
    Assert-Contains $texts "add field 'Start date' (date)" 'start date field'
    Assert-Contains $texts 'set the Status options to: Todo, In progress, Decision needed, Done' 'status options'
    Assert-True (@($texts | Where-Object { $_ -like "*milestone 'M1'*" }).Count -eq 0) 'the existing milestone is not created again'
}

Test-Case 'Setup: a complete Project needs nothing but the link' {
    $existing = [pscustomobject]@{
        milestones = @('M1', 'Later')
        project = [pscustomobject]@{ id = 'PVT_example'; number = 1; title = 'Example' }
        itemCount = 8
        fields = @(
            (New-Field 'Status' @('Todo', 'In progress', 'Decision needed', 'Done')),
            (New-Field 'System' $sampleSystems), (New-Field 'Tracker ID'), (New-Field 'Start date'), (New-Field 'Target date')
        )
    }
    $steps = @(Get-ProjectSetupPlan -Config $sampleConfig -Systems $sampleSystems -Existing $existing)
    Assert-Equal 'link' (@($steps | ForEach-Object { $_.kind }) -join ',') 'steps'
}

Test-Case 'Setup: options of a Project that has items are left to the developer' {
    $existing = [pscustomobject]@{
        milestones = @('M1', 'Later')
        project = [pscustomobject]@{ id = 'PVT_example'; number = 1; title = 'Example' }
        itemCount = 8
        fields = @(
            (New-Field 'Status' @('Todo', 'In Progress', 'Done')),
            (New-Field 'System' @('Alpha', 'Beta')), (New-Field 'Tracker ID'), (New-Field 'Start date'), (New-Field 'Target date')
        )
    }
    $steps = @(Get-ProjectSetupPlan -Config $sampleConfig -Systems $sampleSystems -Existing $existing)
    Assert-Equal 'link,manual,manual' (@($steps | ForEach-Object { $_.kind }) -join ',') 'steps'
    $texts = @($steps | ForEach-Object { $_.text })
    Assert-Contains $texts "add the option(s) Gamma to the 'System' field" 'system option'
    Assert-Contains $texts 'the Project already has items' 'status options'
}

Test-Case 'Setup: an empty existing Project gets its Status options set' {
    $existing = [pscustomobject]@{
        milestones = @('M1', 'Later')
        project = [pscustomobject]@{ id = 'PVT_example'; number = 1; title = 'Example' }
        itemCount = 0
        fields = @((New-Field 'Status' @('Todo', 'In Progress', 'Done')))
    }
    $steps = @(Get-ProjectSetupPlan -Config $sampleConfig -Systems $sampleSystems -Existing $existing)
    Assert-Equal 'link,field,field,field,field,statusOptions' (@($steps | ForEach-Object { $_.kind }) -join ',') 'steps'
}

# ---------------------------------------------------------------------------
# Setup: the tracker sync plan and the tracker text
# ---------------------------------------------------------------------------

Test-Case 'Sync: only what is missing is planned' {
    $plan = @(Get-TrackerSyncPlan -Config $sampleConfig -TrackerItems $sampleItems -State $sampleState)
    Assert-Equal 8 $plan.Count 'entries'
    Assert-Equal 'C2' (@($plan | Where-Object { $_.action -eq 'create' } | ForEach-Object { $_.id }) -join ',') 'to create'
    Assert-Equal 'C2,C3' (@($plan | Where-Object { $_.addToProject } | ForEach-Object { $_.id }) -join ',') 'to add to the Project'
    Assert-Equal 0 @($plan | Where-Object { $_.close }).Count 'to close'
    Assert-Equal 0 @($plan | ForEach-Object { $_.problems }).Count 'problems'
    Assert-Equal 'C2' (@($plan | Where-Object { $_.writeDependencies } | ForEach-Object { $_.id }) -join ',') 'dependencies to write'
}

$statusTrackerText = @'
# Tracker

## Alpha

| ID | Item | Milestone | Status | Depends on | Reference |
| --- | --- | --- | --- | --- | --- |
| A1 | First item | M1 | Done | | [Plan](Plan.md) |
| A2 | Second item | M1 | Not started | A1 | [Plan](../Plans/Plan.md#scope) |

## Beta

| ID | Item | Milestone | Status | Depends on | Reference |
| --- | --- | --- | --- | --- | --- |
| B1 | Third item | Later | Decision needed | A2 | [Plan](Plan.md) |
'@

function New-StatusTrackerProject
{
    $folder = New-TestProject '{ "version": 1, "repository": { "owner": "example-owner", "name": "example-project" }, "project": { "number": 1 } }'
    New-Item -ItemType Directory -Path (Join-Path $folder 'Documentation') | Out-Null
    Write-Utf8File -Path (Join-Path (Join-Path $folder 'Documentation') 'ImplementationTracker.md') -Text $statusTrackerText
    return $folder
}

$emptyState = '{ "issues": [], "pullRequests": [], "project": { "id": "PVT_example", "number": 1 }, "items": [], "fields": [], "viewer": "dev-one" }' | ConvertFrom-Json

Test-Case 'Sync: a tracker that has no issues yet is converted whole' {
    $folder = New-StatusTrackerProject
    $config = Read-HeavyflowConfig -Root $folder
    $items = @(Get-ProjectTrackerItem -Config $config -Root $folder)
    $plan = @(Get-TrackerSyncPlan -Config $config -TrackerItems $items -State $emptyState)
    Assert-Equal 'create,create,create' (@($plan | ForEach-Object { $_.action }) -join ',') 'actions'
    Assert-Equal 'done,todo,decisionNeeded' (@($plan | ForEach-Object { $_.statusKey }) -join ',') 'statuses'
    Assert-Equal 'A1' (@($plan | Where-Object { $_.close } | ForEach-Object { $_.id }) -join ',') 'to close'
}

Test-Case 'Sync: an unknown status and a missing dependency are problems' {
    $folder = New-StatusTrackerProject
    $path = Join-Path (Join-Path $folder 'Documentation') 'ImplementationTracker.md'
    Write-Utf8File -Path $path -Text $statusTrackerText.Replace('| Not started | A1 |', '| Almost | X9 |')
    $config = Read-HeavyflowConfig -Root $folder
    $items = @(Get-ProjectTrackerItem -Config $config -Root $folder)
    $plan = @(Get-TrackerSyncPlan -Config $config -TrackerItems $items -State $emptyState)
    $problems = @($plan | ForEach-Object { $_.problems })
    Assert-Contains $problems "status 'Almost'" 'status'
    Assert-Contains $problems "depends on 'X9'" 'dependency'
}

Test-Case 'Sync: a run that stopped part-way is picked up' {
    $folder = New-StatusTrackerProject
    $config = Read-HeavyflowConfig -Root $folder
    $items = @(Get-ProjectTrackerItem -Config $config -Root $folder)
    $state = @'
{
  "issues": [
    { "number": 1, "title": "A1: First item", "state": "OPEN", "body": "Tracker ID: A1\nDepends on: pending", "url": "https://github.com/example-owner/example-project/issues/1" }
  ],
  "pullRequests": [], "project": { "id": "PVT_example", "number": 1 }, "items": [], "fields": [], "viewer": "dev-one"
}
'@ | ConvertFrom-Json
    $first = @(Get-TrackerSyncPlan -Config $config -TrackerItems $items -State $state)[0]
    Assert-Equal 'link' $first.action 'action'
    Assert-True $first.writeDependencies 'dependencies still to write'
    Assert-True $first.addToProject 'still to add to the Project'
    Assert-True $first.close 'still to close'
}

$adoptState = @'
{
  "issues": [
    { "number": 7, "title": "Second thing is broken", "state": "OPEN", "body": "Seen on Monday.", "url": "https://github.com/example-owner/example-project/issues/7" },
    { "number": 8, "title": "Old request", "state": "CLOSED", "body": "", "url": "https://github.com/example-owner/example-project/issues/8" },
    { "number": 9, "title": "A1: First item", "state": "OPEN", "body": "Tracker ID: A1\nDepends on: none", "url": "https://github.com/example-owner/example-project/issues/9" }
  ],
  "pullRequests": [], "project": { "id": "PVT_example", "number": 1 }, "fields": [], "viewer": "dev-one",
  "items": [ { "id": "PVTI_7", "content": { "type": "Issue", "number": 7, "repository": "example-owner/example-project" } } ]
}
'@ | ConvertFrom-Json

function Get-AdoptPlan
{
    param([hashtable] $Adoptions)

    $folder = New-StatusTrackerProject
    $config = Read-HeavyflowConfig -Root $folder
    $items = @(Get-ProjectTrackerItem -Config $config -Root $folder)
    return @(Get-TrackerSyncPlan -Config $config -TrackerItems $items -State $adoptState -Adoptions $Adoptions)
}

Test-Case 'Sync: an existing issue is adopted by the item that names it' {
    $plan = Get-AdoptPlan @{ A2 = 7; B1 = 8 }
    Assert-Equal 'link,adopt,adopt' (@($plan | ForEach-Object { $_.action }) -join ',') 'actions'
    Assert-Equal 0 @($plan | ForEach-Object { $_.problems }).Count 'problems'
    $second = $plan[1]
    Assert-Equal 7 $second.issueNumber 'issue number'
    Assert-Equal 'Second thing is broken' $second.adoptedTitle 'the title it had'
    Assert-Equal 'Seen on Monday.' $second.adoptedBody 'the text it had'
    Assert-True $second.writeDependencies 'its tracker lines are to be written'
    Assert-True (-not $second.addToProject) 'it is on the Project already'
    Assert-Equal 'todo' $second.statusKey 'status'
    $third = $plan[2]
    Assert-True $third.addToProject 'a closed one is still added to the Project'
    Assert-Equal 'done' $third.statusKey 'a closed issue is done'
    Assert-True (-not $third.close) 'and needs no closing'
}

Test-Case 'Sync: an adoption that cannot be carried out is a problem' {
    $missing = @((Get-AdoptPlan @{ A2 = 99 }) | ForEach-Object { $_.problems })
    Assert-Contains $missing 'is to adopt #99, which is not an issue of this repository' 'an issue that does not exist'
    $taken = @((Get-AdoptPlan @{ A2 = 9 }) | ForEach-Object { $_.problems })
    Assert-Contains $taken 'is to adopt #9, which is already the issue of A1' "another item's issue"
    $twice = @((Get-AdoptPlan @{ A2 = 7; B1 = 7 }) | ForEach-Object { $_.problems })
    Assert-Contains $twice 'is to adopt #7, which A2 adopts too' 'one issue for two items'
    $other = @((Get-AdoptPlan @{ A1 = 7 }) | ForEach-Object { $_.problems })
    Assert-Contains $other "is to adopt #7, but issue #9 is already titled 'A1: ...'" 'an item that has its issue'
    $same = Get-AdoptPlan @{ A1 = 9 }
    Assert-Equal 'link' $same[0].action 'an item that names its own issue is left as it is'
    Assert-Equal 0 @($same | ForEach-Object { $_.problems }).Count 'without a problem'
}

function Get-RefreshOf
{
    # The refresh of item A2 of the status tracker, whose issue has -Body and
    # -Milestone, after the tracker text was changed with -Replace.
    param([string] $Body, [string] $Milestone = 'M1', [string[]] $Replace = @(), [string] $IssueState = 'OPEN', [string] $DependsOnText = '#1')

    $folder = New-StatusTrackerProject
    if ($Replace.Count -eq 2)
    {
        $path = Join-Path (Join-Path $folder 'Documentation') 'ImplementationTracker.md'
        Write-Utf8File -Path $path -Text $statusTrackerText.Replace($Replace[0], $Replace[1])
    }
    $config = Read-HeavyflowConfig -Root $folder
    $items = @(Get-ProjectTrackerItem -Config $config -Root $folder)
    $gitHub = [pscustomobject]@{
        issues = @(
            [pscustomobject]@{ number = 1; title = 'A1: First item'; state = 'CLOSED'; body = ''; url = 'https://github.com/example-owner/example-project/issues/1' },
            [pscustomobject]@{ number = 2; title = 'A2: Second item'; state = $IssueState; body = $Body; url = 'https://github.com/example-owner/example-project/issues/2'; milestone = [pscustomobject]@{ title = $Milestone } }
        )
        pullRequests = @(); project = [pscustomobject]@{ id = 'PVT_example'; number = 1 }; items = @(); fields = @(); viewer = 'dev-one'
    }
    $entry = @(Get-TrackerSyncPlan -Config $config -TrackerItems $items -State $gitHub)[1]
    return (Get-IssueRefresh -Config $config -PlanItem $entry -DependsOnText $DependsOnText)
}

$writtenBody = "Tracker ID: A2`nMilestone: M1`nSystem: Alpha`nDepends on: #1`nReference: [Plan](https://github.com/example-owner/example-project/blob/main/Plans/Plan.md#scope)`n`nFrom the [tracker](https://github.com/example-owner/example-project/blob/main/Documentation/ImplementationTracker.md)."

Test-Case 'Sync: an issue that matches its tracker row is left alone' {
    Assert-True ($null -eq (Get-RefreshOf $writtenBody)) 'the body the sync wrote'
    Assert-True ($null -eq (Get-RefreshOf ($writtenBody + "`n`n---`n`nNotes someone added."))) 'with text below the tracker lines'
}

Test-Case 'Sync: an issue is brought up to date when its tracker row changed' {
    $refresh = Get-RefreshOf ($writtenBody + "`n`n---`n`n- [ ] A checklist someone added.") -Replace @('[Plan](../Plans/Plan.md#scope)', '[Plan](../Plans/Plan.md)')
    Assert-Equal 'reference' ($refresh.changed -join ',') 'what changed'
    Assert-Contains @($refresh.body) 'Reference: [Plan](https://github.com/example-owner/example-project/blob/main/Plans/Plan.md)' 'the new reference'
    Assert-True (-not $refresh.body.Contains('#scope')) 'the old anchor is gone'
    Assert-Contains @($refresh.body) "ImplementationTracker.md).`n`n---`n`n- [ ] A checklist someone added." 'the text below is kept'
    Assert-Equal '' $refresh.setMilestone 'the milestone stays'

    $moved = Get-RefreshOf $writtenBody -Replace @('| A2 | Second item | M1 |', '| A2 | Second item | Later |')
    Assert-Equal 'milestone line,milestone' ($moved.changed -join ',') 'a moved milestone'
    Assert-Equal 'Later' $moved.setMilestone 'the milestone to set'

    $depends = Get-RefreshOf $writtenBody -DependsOnText 'none'
    Assert-Equal 'dependencies' ($depends.changed -join ',') 'changed dependencies'
    $pending = Get-RefreshOf $writtenBody -DependsOnText ''
    Assert-Equal 'dependencies' ($pending.changed -join ',') 'a dependency whose issue comes in this run'
}

Test-Case 'Sync: a closed issue, and a body the sync did not write, are not touched' {
    $changedRow = @('[Plan](../Plans/Plan.md#scope)', '[Plan](../Plans/Plan.md)')
    Assert-True ($null -eq (Get-RefreshOf $writtenBody -Replace $changedRow -IssueState 'CLOSED')) 'a closed issue'
    Assert-True ($null -eq (Get-RefreshOf 'Written by hand, with no tracker lines.' -Replace $changedRow)) 'a body written by hand'
}

Test-Case 'Sync: the issue body' {
    $folder = New-StatusTrackerProject
    $config = Read-HeavyflowConfig -Root $folder
    $items = @(Get-ProjectTrackerItem -Config $config -Root $folder)
    $second = @(Get-TrackerSyncPlan -Config $config -TrackerItems $items -State $emptyState)[1]
    $body = Get-IssueBody -Config $config -PlanItem $second -DependsOnText '#1'
    $lines = @($body -split "`n")
    Assert-Equal 'Tracker ID: A2' $lines[0] 'first line'
    Assert-Equal 'Milestone: M1' $lines[1] 'milestone line'
    Assert-Equal 'System: Alpha' $lines[2] 'system line'
    Assert-Equal 'Depends on: #1' $lines[3] 'dependency line'
    Assert-Equal 'Reference: [Plan](https://github.com/example-owner/example-project/blob/main/Plans/Plan.md#scope)' $lines[4] 'reference line'
    Assert-Contains @($body) 'blob/main/Documentation/ImplementationTracker.md' 'link to the tracker'
}

Test-Case 'Sync: relative links become links to GitHub' {
    $text = 'See [a](Other.md), [b](../Up.md#part), [c](https://example.com/x), and [d](#here).'
    $result = ConvertTo-AbsoluteLink -Markdown $text -Repository 'example-owner/example-project' -Branch 'trunk' -Folder 'docs/sub'
    Assert-Equal 'See [a](https://github.com/example-owner/example-project/blob/trunk/docs/sub/Other.md), [b](https://github.com/example-owner/example-project/blob/trunk/docs/Up.md#part), [c](https://example.com/x), and [d](#here).' $result 'links'
}

$newLink = [pscustomobject]@{ number = 31; url = 'https://github.com/example-owner/example-project/issues/31' }

Test-Case 'Tracker text: an empty Issue cell is filled, nothing else changes' {
    $path = Join-Path (Join-Path $projectRoot 'Documentation') 'ImplementationTracker.md'
    $text = [System.IO.File]::ReadAllText($path)
    $result = Update-TrackerIssueLink -Text $text -Links @{ C2 = $newLink; A1 = $newLink }
    Assert-Equal 1 $result.Changed 'rows changed'
    Assert-Equal 0 @($result.Warnings).Count 'warnings'
    $before = @($text -split "`n")
    $after = @($result.Text -split "`n")
    $different = @(0..($before.Count - 1) | Where-Object { $before[$_] -cne $after[$_] })
    Assert-Equal 1 $different.Count 'lines that differ'
    Assert-Equal '| C2 | Has no issue yet | Later | [#31](https://github.com/example-owner/example-project/issues/31) | | [Design](Design.md) |' $after[$different[0]] 'the filled row'
}

Test-Case 'Tracker text: a Status column becomes the Issue column' {
    $links = @{
        A1 = [pscustomobject]@{ number = 1; url = 'https://github.com/example-owner/example-project/issues/1' }
        A2 = [pscustomobject]@{ number = 2; url = 'https://github.com/example-owner/example-project/issues/2' }
        B1 = [pscustomobject]@{ number = 3; url = 'https://github.com/example-owner/example-project/issues/3' }
    }
    $result = Update-TrackerIssueLink -Text $statusTrackerText -Links $links
    Assert-Equal 3 $result.Changed 'rows changed'
    $lines = @($result.Text -split "`n")
    Assert-Equal '| ID | Item | Milestone | Issue | Depends on | Reference |' $lines[4] 'header'
    Assert-Equal '| A1 | First item | M1 | [#1](https://github.com/example-owner/example-project/issues/1) | | [Plan](Plan.md) |' $lines[6] 'first row'
    Assert-Equal '| B1 | Third item | Later | [#3](https://github.com/example-owner/example-project/issues/3) | A2 | [Plan](Plan.md) |' $lines[13] 'last row'
    Assert-True ($result.Text -notmatch 'Status') 'no Status column is left'
}

Test-Case 'Tracker text: a table is not converted until all its items have issues' {
    $links = @{ A1 = [pscustomobject]@{ number = 1; url = 'https://github.com/example-owner/example-project/issues/1' } }
    $result = Update-TrackerIssueLink -Text $statusTrackerText -Links $links
    Assert-Equal 0 $result.Changed 'rows changed'
    Assert-Equal ($statusTrackerText.Replace("`r", '')) $result.Text 'text'
    Assert-Contains $result.Warnings 'A2 has no issue yet' 'first table'
    Assert-Contains $result.Warnings 'B1 has no issue yet' 'second table'
}

# ---------------------------------------------------------------------------
# Setup: the survey of an existing repository, and the state of each phase
# ---------------------------------------------------------------------------

Test-Case 'Survey: files are counted by folder, kind, and size' {
    $files = @(
        @{ Path = 'README.md'; Bytes = 400 }, @{ Path = 'docs/Guide.md'; Bytes = 1200 }, @{ Path = 'docs/Notes.rst'; Bytes = 800 },
        @{ Path = 'src/Main.cs'; Bytes = 4000 }, @{ Path = 'src/Util/Text.cs'; Bytes = 2000 }, @{ Path = 'src/App.csproj'; Bytes = 600 },
        @{ Path = 'assets/Logo.png'; Bytes = 90000 }, @{ Path = '.github/workflows/build.yml'; Bytes = 300 }, @{ Path = 'Makefile'; Bytes = 100 }
    ) | ForEach-Object { [pscustomobject]$_ }
    $survey = Get-RepositorySurvey -Files $files
    Assert-Equal 9 $survey.files 'files'
    Assert-Equal 3 $survey.documentation.files 'documentation files'
    Assert-Equal 600 $survey.documentation.estimatedTokens 'documentation tokens'
    Assert-Equal 'docs/Guide.md' $survey.documentation.listed[0].path 'the largest document comes first'
    Assert-Equal 5 $survey.code.files 'code files: everything that is neither a document nor binary'
    Assert-Equal 1750 $survey.code.estimatedTokens 'code tokens'
    Assert-Equal 1 $survey.otherFiles 'binary files'
    Assert-Equal '.github/workflows/build.yml,Makefile,src/App.csproj' ($survey.manifests -join ',') 'build and workflow files'
    Assert-Equal 'assets' $survey.folders[0].folder 'the largest folder comes first'
    $source = @($survey.folders | Where-Object { $_.folder -eq 'src' })[0]
    Assert-Equal 3 $source.files 'files under src, at any depth'
    Assert-Equal 2 (@($survey.folders | Where-Object { $_.folder -eq '(root)' })[0].files) 'files at the root'
}

Test-Case 'Survey: an empty repository' {
    $survey = Get-RepositorySurvey -Files @()
    Assert-Equal 0 $survey.files 'files'
    Assert-Equal 0 $survey.code.estimatedTokens 'code tokens'
    Assert-Equal 0 @($survey.folders).Count 'folders'
}

function Get-PhaseStatus
{
    # The status report of a project folder, as the script builds it.
    param([string] $Folder)

    $config = Read-HeavyflowConfig -Root $Folder
    $problems = @()
    $items = @()
    if ($null -ne $config)
    {
        $problems = @(Test-HeavyflowConfig -Config $config -Root $Folder)
        $items = @(Get-ProjectTrackerItem -Config $config -Root $Folder)
    }
    return (Get-SetupStatusReport -Config $config -ConfigProblems $problems -Root $Folder -TrackerItems $items)
}

Test-Case 'Status: a repository without heavyflow has nothing started' {
    $folder = Join-Path $temporaryRoot ([guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $folder | Out-Null
    Write-Utf8File -Path (Join-Path $folder 'README.md') -Text "# Something`n"
    $status = Get-PhaseStatus $folder
    Assert-True (-not $status.hasConfig) 'no config'
    Assert-Equal 0 $status.nextPhase 'next phase'
    Assert-Equal 10 @($status.phases).Count 'phases'
    Assert-Equal 'notStarted' (@($status.phases | ForEach-Object { $_.state } | Select-Object -Unique) -join ',') 'every state'
    Assert-Contains @($status.phases[0].missing) 'the config: .claude/heavyflow.json does not exist' 'phase 0'
    Assert-Contains @($status.phases[1].notes) 'README.md exists and may hold what the charter needs' 'the README is pointed out'
}

Test-Case 'Status: what exists is found, what is missing is named' {
    $folder = New-StatusTrackerProject
    Write-Utf8File -Path (Join-Path $folder 'AGENTS.md') -Text "# Charter`n`n<!-- heavyflow: guidance -->`n"
    Write-Utf8File -Path (Join-Path $folder 'CLAUDE.md') -Text "Notes only.`n"
    $documentation = Join-Path $folder 'Documentation'
    Write-Utf8File -Path (Join-Path $documentation 'README.md') -Text "# Index`n"
    Write-Utf8File -Path (Join-Path $documentation 'Design.md') -Text "# Design`n`n**Status:** Agreed on 2030-01-01`n"
    Write-Utf8File -Path (Join-Path $documentation 'Plan.md') -Text "# Plan`n`n**Status:** Proposed`n"
    $status = Get-PhaseStatus $folder
    $byNumber = @{}
    foreach ($phase in $status.phases)
    {
        $byNumber[$phase.number] = $phase
    }
    Assert-Equal 'unconfirmed' $byNumber[0].state 'phase 0: the config is there, not confirmed'
    Assert-Equal 'incomplete' $byNumber[1].state 'phase 1'
    Assert-Contains @($byNumber[1].found) 'the charter: AGENTS.md' 'the charter is found'
    Assert-Contains @($byNumber[1].missing) 'template guidance is left in AGENTS.md' 'template guidance'
    Assert-Contains @($byNumber[1].missing) 'does not include the charter with the line @AGENTS.md' 'CLAUDE.md'
    Assert-Contains @($byNumber[2].found) 'read-first document: Documentation/README.md' 'the index is found'
    Assert-Contains @($byNumber[2].missing) 'read-first document: Documentation/Conventions.md does not exist' 'the conventions are missing'
    Assert-Contains @($byNumber[2].notes) 'no validation commands are recorded' 'validation commands'
    Assert-Equal 'unconfirmed' $byNumber[3].state 'phase 3'
    Assert-Contains @($byNumber[3].found) '1 document(s) whose status is Agreed' 'agreed documents'
    Assert-Contains @($byNumber[3].notes) 'still proposed: Documentation/Plan.md' 'proposed documents'
    Assert-Equal 'notStarted' $byNumber[4].state 'phase 4'
    Assert-Equal 'incomplete' $byNumber[5].state 'phase 5'
    Assert-Contains @($byNumber[5].found) '3 tracker item(s)' 'items'
    Assert-Contains @($byNumber[5].missing) 'tracker.milestones in the config is empty' 'milestones'
    Assert-Contains @($byNumber[5].notes) '1 item(s) need a decision: B1' 'items that need a decision'
    Assert-Contains @($byNumber[7].found) 'the Project number in the config: 1' 'Project number'
    Assert-Contains @($byNumber[7].missing) '3 tracker item(s) have no issue link' 'issue links'
    Assert-Equal 0 $status.nextPhase 'next phase'
}

Test-Case 'Status: a confirmed phase is done, unless something of it is missing' {
    $folder = New-TestProject '{ "version": 1, "setup": { "completedPhases": [0, 1, 4, 9] } }'
    Write-Utf8File -Path (Join-Path $folder 'AGENTS.md') -Text "# Charter`n"
    $status = Get-PhaseStatus $folder
    Assert-Equal 'done' $status.phases[0].state 'phase 0'
    Assert-Equal 'incomplete' $status.phases[1].state 'phase 1, confirmed but without CLAUDE.md'
    Assert-True $status.phases[1].confirmed 'phase 1 is recorded as confirmed'
    Assert-Equal 'done' $status.phases[4].state 'phase 4, which a script cannot look into'
    Assert-Equal 'done' $status.phases[9].state 'phase 9'
    Assert-Equal 1 $status.nextPhase 'the first phase that is not done'
    Assert-Equal '0,1,4,9' ($status.confirmedPhases -join ',') 'confirmed phases'
}

Test-Case 'Status: where the repository checks run is read from the workflow file' {
    $template = [System.IO.File]::ReadAllText((Join-Path (Join-Path (Join-Path $repositoryRoot 'templates') 'github') 'RepoChecks.yml'))
    $onPullRequests = New-TestProject '{ "version": 1, "merge": { "requiredChecks": ["Repository checks"] } }'
    $byHand = New-TestProject '{ "version": 1 }'
    $neverRuns = New-TestProject '{ "version": 1, "merge": { "requiredChecks": ["Repository checks"] } }'
    $manualText = $template -replace '(?m)^    pull_request:\r?\n        types: .*\r?\n', ''
    Assert-True ($manualText -ne $template) 'the template has the pull request trigger to remove'
    foreach ($entry in @(@($onPullRequests, $template), @($byHand, $manualText), @($neverRuns, $manualText)))
    {
        $folder = Join-Path (Join-Path $entry[0] '.github') 'workflows'
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        Write-Utf8File -Path (Join-Path $folder 'RepoChecks.yml') -Text $entry[1]
    }
    $phase = (Get-PhaseStatus $onPullRequests).phases[6]
    Assert-Contains @($phase.found) 'RepoChecks.yml, on every pull request' 'on pull requests'
    $phase = (Get-PhaseStatus $byHand).phases[6]
    Assert-Contains @($phase.found) 'RepoChecks.yml, started by hand only' 'by hand'
    Assert-Contains @($phase.notes) 'merge.requiredChecks is empty' 'nothing required'
    Assert-True ((@($phase.missing) -join ' ') -notmatch 'requiredChecks') 'which is not a gap'
    $phase = (Get-PhaseStatus $neverRuns).phases[6]
    Assert-Contains @($phase.missing) "merge.requiredChecks names 'Repository checks', but" 'a required check that never runs'
}

Test-Case 'Status: the script reports a project and its repository' {
    $folder = New-StatusTrackerProject
    $result = Invoke-Script 'Get-SetupStatus.ps1' @('-Root', $folder)
    Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
    $report = ($result.Output -join "`n") | ConvertFrom-Json
    Assert-True (-not $report.repository.isRepository) 'the folder is not a repository'
    Assert-Equal 2 $report.survey.files 'the config and the tracker'
    Assert-Equal 1 $report.survey.documentation.files 'documents'
    Assert-Equal 10 @($report.setup.phases).Count 'phases'
    $short = Invoke-Script 'Get-SetupStatus.ps1' @('-Root', $folder, '-NoSurvey')
    Assert-True ($null -eq (($short.Output -join "`n") | ConvertFrom-Json).survey) 'no survey when it is left out'
}

# ---------------------------------------------------------------------------
# One developer's own setup
# ---------------------------------------------------------------------------

function Get-DeveloperChecks
{
    # The developer report for a config text and facts, with its checks by name.
    param([string] $ConfigText, [hashtable] $Facts)

    $all = @{
        ghInstalled = $true; login = 'dev-two'; loginError = ''; repositoryWrite = $true; repositoryError = ''
        projectFound = $true; projectCanUpdate = $true; projectError = ''; branchPrefix = 'two'; gitName = 'Two'; gitEmail = 'two@example.com'
    }
    foreach ($key in $Facts.Keys)
    {
        $all[$key] = $Facts[$key]
    }
    $config = Read-HeavyflowConfig -Root (New-TestProject $ConfigText)
    $report = Get-DeveloperStatusReport -Config $config -Facts ([pscustomobject]$all)
    $byName = @{}
    foreach ($check in $report.checks)
    {
        $byName[$check.name] = $check
    }
    return [pscustomobject]@{ Report = $report; Check = $byName }
}

$developerConfig = '{ "version": 1, "repository": { "owner": "example-owner", "name": "example" }, "project": { "number": 3 }, "team": { "developers": ["dev-one", "Dev-Two"] } }'

Test-Case 'Developer: everything in place is ready' {
    $result = Get-DeveloperChecks $developerConfig @{}
    Assert-True $result.Report.ready 'ready'
    Assert-Equal 0 @($result.Report.forYou).Count 'nothing for the developer'
    Assert-Equal 0 @($result.Report.forTheTeam).Count 'nothing for the team'
    Assert-Equal 'dev-two is named in team.developers' $result.Check['teamMember'].found 'the login is compared without regard to case'
    Assert-Equal 'Project 3 of example-owner can be read and changed' $result.Check['projectAccess'].found 'the Project belongs to the repository owner by default'
}

Test-Case 'Developer: the settings of the clone are theirs to set' {
    $result = Get-DeveloperChecks $developerConfig @{ branchPrefix = ''; gitEmail = '' }
    Assert-True (-not $result.Report.ready) 'not ready'
    Assert-Equal 'branchPrefix,gitIdentity' (@($result.Report.forYou) -join ',') 'for the developer'
    Assert-Equal 0 @($result.Report.forTheTeam).Count 'nothing for the team'
    Assert-Contains @($result.Check['branchPrefix'].todo) 'git config --local heavyflow.branchPrefix <name>' 'the command'
}

Test-Case 'Developer: access and team membership need someone else' {
    $result = Get-DeveloperChecks $developerConfig @{ login = 'dev-three'; repositoryWrite = $false; projectCanUpdate = $false }
    Assert-Equal 'repositoryAccess,projectAccess,teamMember' (@($result.Report.forTheTeam) -join ',') 'for the team'
    Assert-Equal 0 @($result.Report.forYou).Count 'nothing for the developer'
    Assert-Contains @($result.Check['teamMember'].found) 'dev-three is not named in team.developers (dev-one, Dev-Two)' 'who is named'
    Assert-Contains @($result.Check['teamMember'].todo) "merge.approval is 'auto'" 'why it is a team decision'
    Assert-Equal 'read access to example-owner/example, but no write access' $result.Check['repositoryAccess'].found 'the repository'
}

Test-Case 'Developer: a missing scope is theirs, a Project they cannot see is not' {
    $scope = Get-DeveloperChecks $developerConfig @{ projectFound = $false; projectError = "Your token has not been granted the required scopes to execute this query." }
    Assert-Equal 'you' $scope.Check['projectAccess'].by 'a missing scope'
    Assert-Contains @($scope.Check['projectAccess'].todo) 'gh auth refresh -s project' 'the command'
    $hidden = Get-DeveloperChecks $developerConfig @{ projectFound = $false; projectError = 'Could not resolve to a ProjectV2 with the number 3.' }
    Assert-Equal 'team' $hidden.Check['projectAccess'].by 'a Project that is not visible'
    Assert-Contains @($hidden.Check['projectAccess'].found) 'Could not resolve to a ProjectV2' 'the message from GitHub is kept'
    $repository = Get-DeveloperChecks $developerConfig @{ repositoryWrite = $null; repositoryError = 'Not Found (HTTP 404)' }
    Assert-Equal 'example-owner/example could not be read: Not Found (HTTP 404)' $repository.Check['repositoryAccess'].found 'a repository that is not visible'
    Assert-Equal 'team' $repository.Check['repositoryAccess'].by 'who resolves it'
}

Test-Case 'Developer: without a sign-in, what depends on it is unknown' {
    $signedOut = Get-DeveloperChecks $developerConfig @{ login = ''; loginError = 'To get started with GitHub CLI, please run: gh auth login' }
    Assert-Equal 'signIn' (@($signedOut.Report.forYou) -join ',') 'for the developer'
    Assert-Equal 'unknown,unknown,unknown' (@('repositoryAccess', 'projectAccess', 'teamMember' | ForEach-Object { $signedOut.Check[$_].state }) -join ',') 'the rest'
    Assert-True (-not $signedOut.Report.ready) 'not ready'
    $noCli = Get-DeveloperChecks $developerConfig @{ ghInstalled = $false; login = '' }
    Assert-Equal 'gitHubCli' (@($noCli.Report.forYou) -join ',') 'without the GitHub CLI'
    Assert-Equal 'unknown' $noCli.Check['signIn'].state 'the sign-in is then not checked'
}

Test-Case 'Developer: a setup that has not reached GitHub, and a team that names nobody' {
    $result = Get-DeveloperChecks '{ "version": 1 }' @{}
    Assert-Equal 'unknown' $result.Check['repositoryAccess'].state 'no repository in the config'
    Assert-Equal 'unknown' $result.Check['projectAccess'].state 'no Project in the config'
    Assert-Equal 'ok' $result.Check['teamMember'].state 'an empty list counts every collaborator'
    Assert-True (-not $result.Report.ready) 'not ready while something is unknown'
    Assert-Equal 0 (@($result.Report.forYou).Count + @($result.Report.forTheTeam).Count) 'but nothing is missing'
}

# ---------------------------------------------------------------------------
# GitHub CLI
# ---------------------------------------------------------------------------

Test-Case 'GitHub CLI: arguments are quoted for the command line' {
    Assert-Equal 'plain' (ConvertTo-CommandLineArgument 'plain') 'a plain word'
    Assert-Equal '"two words"' (ConvertTo-CommandLineArgument 'two words') 'spaces'
    Assert-Equal '"say \"hi\""' (ConvertTo-CommandLineArgument 'say "hi"') 'double quotes'
    Assert-Equal '"C:\My Folder\\"' (ConvertTo-CommandLineArgument 'C:\My Folder\') 'a trailing backslash before the closing quote'
    Assert-Equal 'C:\Plain\' (ConvertTo-CommandLineArgument 'C:\Plain\') 'backslashes without spaces'
    Assert-Equal '""' (ConvertTo-CommandLineArgument '') 'an empty argument'
}

Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
Write-TestTotal
exit (Get-TestExitCode)
