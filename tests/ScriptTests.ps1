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

$dataRoot = Join-Path $PSScriptRoot 'Data'
$projectRoot = Join-Path $dataRoot 'Project'
$powershell = (Get-Process -Id $PID).Path
$temporaryRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('HeavyflowScriptTests' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $temporaryRoot | Out-Null

$script:Passed = 0
$script:Failed = 0
$script:Problems = @()

function Assert-Equal
{
    param($Expected, $Actual, [string] $What)

    if ([string]$Expected -cne [string]$Actual)
    {
        $script:Problems += "${What}: expected '$Expected', got '$Actual'"
    }
}

function Assert-True
{
    param($Condition, [string] $What)

    if (-not $Condition)
    {
        $script:Problems += "${What}: expected true"
    }
}

function Assert-Contains
{
    # One of the texts contains the fragment.
    param([string[]] $Texts, [string] $Fragment, [string] $What)

    if (@($Texts | Where-Object { $_ -like "*$Fragment*" }).Count -eq 0)
    {
        $script:Problems += "${What}: nothing contains '$Fragment' in: $($Texts -join ' | ')"
    }
}

function Test-Case
{
    param([string] $Name, [scriptblock] $Body)

    if ($Filter -and ($Name -notlike "*$Filter*"))
    {
        return
    }
    $script:Problems = @()
    try
    {
        & $Body
    }
    catch
    {
        $script:Problems += "error: $($_.Exception.Message)"
    }
    if ($script:Problems.Count -eq 0)
    {
        $script:Passed++
        Write-Output "PASS $Name"
    }
    else
    {
        $script:Failed++
        Write-Output "FAIL $Name"
        foreach ($problem in $script:Problems)
        {
            Write-Output "    $problem"
        }
    }
}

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
    Assert-Contains $problems 'validation.commands needs a name and a run value' 'validation command'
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

# ---------------------------------------------------------------------------
# Merge gate
# ---------------------------------------------------------------------------

$headCommit = '1111111111111111111111111111111111111111'
$cleanReport = "Reviewed $headCommit on Fable against main`nRules read: AGENTS.md`n`n## Boundaries`n- None.`n`nResult: clean`n"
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
    Assert-Equal 'solo' $report.mode 'mode'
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

Test-Case 'Gate, two developers: an approval by the other developer passes' {
    $review = @{ author = @{ login = 'dev-two' }; state = 'APPROVED'; submittedAt = '2030-01-01T12:00:00Z' }
    $report = Get-Gate @{ reviews = @($review); comments = @() } @('dev-one', 'dev-two')
    Assert-Equal 'two-developer' $report.mode 'mode'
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
}

Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
Write-Output "$($script:Passed) passed, $($script:Failed) failed"
if (($script:Failed -gt 0) -or (($script:Passed + $script:Failed) -eq 0))
{
    exit 1
}
exit 0
