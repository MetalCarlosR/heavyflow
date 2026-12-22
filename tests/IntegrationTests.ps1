<#
.SYNOPSIS
Runs the plugin's scripts end to end in a scratch project, against the
stand-in GitHub CLI.

.DESCRIPTION
Creates a scratch project with New-ScratchProject.ps1, points this process
at the stand-in gh, and then does what the skills do, step by step: reads
the items, claims one with git and gh, checks the pull request's links,
evaluates the merge gate before and after a review, adds a tracker row and
syncs it into an issue, and sets up a Project from nothing.

Nothing reaches GitHub: gh is the stand-in, and git pushes go to a bare
repository in the scratch folder. Needs Windows PowerShell 5.1 and Git.

Prints PASS or FAIL per case and exits 1 when any case fails.
Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $Filter = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$powershell = (Get-Process -Id $PID).Path
$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('HeavyflowIntegration' + [guid]::NewGuid().ToString('N'))
$project = Join-Path $scratch 'project'
$statePath = Join-Path $scratch 'GitHub.json'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Invoke-Tool
{
    # Runs a program in the scratch project and returns its exit code and output.
    param([string] $Program, [string[]] $Arguments)

    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Push-Location -LiteralPath $project
    try
    {
        $output = (& $Program @Arguments 2>&1 | ForEach-Object { [string]$_ }) -join "`n"
        $exitCode = $LASTEXITCODE
    }
    finally
    {
        Pop-Location
        $ErrorActionPreference = $previousPreference
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Output = $output }
}

function Invoke-Plugin
{
    # Runs one of the plugin's scripts, by its path relative to the plugin.
    param([string] $RelativeScript, [string[]] $Arguments = @())

    return (Invoke-Tool $powershell (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $repositoryRoot $RelativeScript)) + $Arguments))
}

function Get-State
{
    return ([System.IO.File]::ReadAllText($statePath) | ConvertFrom-Json)
}

function New-TextFile
{
    param([string] $Text)

    $path = Join-Path $scratch ([guid]::NewGuid().ToString('N') + '.txt')
    [System.IO.File]::WriteAllText($path, $Text.Replace("`r`n", "`n"), $utf8)
    return $path
}

$savedPath = $env:PATH
$savedState = $env:HEAVYFLOW_FAKE_GH_STATE
$savedToken = $env:GH_TOKEN
try
{
    $setup = & $powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'New-ScratchProject.ps1') -Path $scratch 2>&1
    if ($LASTEXITCODE -ne 0)
    {
        Write-Output "FAIL the scratch project could not be created: $($setup -join ' ')"
        exit 1
    }
    $env:HEAVYFLOW_FAKE_GH_STATE = $statePath
    $env:PATH = (Join-Path $scratch 'FakeGh') + [System.IO.Path]::PathSeparator + $env:PATH
    # If the real gh were reached by mistake, it could not sign in.
    $env:GH_TOKEN = 'not-a-real-token'

    Test-Case 'gh is the stand-in' {
        $result = Invoke-Tool 'gh' @('--version')
        Assert-Contains @($result.Output) 'fake' 'version text'
    }

    Test-Case 'Items: the report lists every item with its state' {
        $result = Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-All')
        Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
        $report = $result.Output | ConvertFrom-Json
        Assert-Equal 1 $report.summary.ready 'ready'
        Assert-Equal 1 $report.summary.blocked 'blocked'
        Assert-Equal 1 $report.summary.decisionNeeded 'decision needed'
        Assert-Equal 'dev-one' $report.viewer 'viewer'
        Assert-Equal 'main' $report.baseBranch 'base branch'
        Assert-Equal 'option_progress' $report.project.statuses.inProgress.optionId 'in progress option'
    }

    Test-Case 'Items: an ID that is not a tracker ID is refused' {
        $result = Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-Id', 'a1')
        Assert-Equal 1 $result.ExitCode 'exit code'
        Assert-Contains @($result.Output) 'is not a tracker ID' 'message'
    }

    Test-Case 'Checks: every check passes, with GitHub required' {
        $result = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-RequireGitHub')
        Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
        Assert-Contains @($result.Output) 'No findings' 'output'
    }

    Test-Case 'Gate: a branch without a pull request gives a plain message' {
        $result = Invoke-Plugin 'scripts/Test-MergeGate.ps1'
        Assert-Equal 1 $result.ExitCode 'exit code'
        Assert-Contains @($result.Output) 'no pull requests found for branch "main"' 'message'
        Assert-True ($result.Output -notmatch 'NativeCommandError') 'no PowerShell error noise'
    }

    Test-Case 'Config: a developer''s Git settings choose their own models and effort' {
        $shared = (Invoke-Plugin 'scripts/Get-WorkflowConfig.ps1').Output | ConvertFrom-Json
        Assert-True ($null -eq $shared.PSObject.Properties['personalModels']) 'nothing personal without settings'
        Assert-Equal 'Opus 5.5,Fable' (@($shared.config.models.preferred) -join ',') 'the project''s models'
        try
        {
            [void](Invoke-Tool 'git' @('config', '--local', 'heavyflow.models', 'Sonnet 5.5, Haiku 5.5'))
            [void](Invoke-Tool 'git' @('config', '--local', 'heavyflow.minimumEffort', 'medium'))
            $result = Invoke-Plugin 'scripts/Get-WorkflowConfig.ps1'
            Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
            $own = $result.Output | ConvertFrom-Json
            Assert-Equal 'Sonnet 5.5|Haiku 5.5' (@($own.config.models.preferred) -join '|') 'their models'
            Assert-Equal 'medium' $own.config.models.minimumEffort 'their lowest effort'
            Assert-Equal 'max' $own.config.models.maximumEffort 'the highest effort stays the project''s'
            Assert-Equal 'fable' $own.config.models.reviewer.model 'the reviewer stays the project''s'
            Assert-Equal 'preferred,minimumEffort' (@($own.personalModels.applied) -join ',') 'what was replaced'
            Assert-Equal 'Opus 5.5,Fable' (@($own.personalModels.project.preferred) -join ',') 'the project''s models are still named'

            [void](Invoke-Tool 'git' @('config', '--local', 'heavyflow.maximumEffort', 'huge'))
            $wrong = Invoke-Plugin 'scripts/Get-WorkflowConfig.ps1'
            Assert-Equal 1 $wrong.ExitCode 'a wrong effort stops the script'
            Assert-Contains @($wrong.Output) "heavyflow config: your Git setting heavyflow.maximumEffort is 'huge'" 'message'
        }
        finally
        {
            foreach ($name in @('models', 'minimumEffort', 'maximumEffort'))
            {
                [void](Invoke-Tool 'git' @('config', '--local', '--unset', "heavyflow.$name"))
            }
        }
        $again = (Invoke-Plugin 'scripts/Get-WorkflowConfig.ps1').Output | ConvertFrom-Json
        Assert-True ($null -eq $again.PSObject.Properties['personalModels']) 'the project''s values again once unset'
    }

    Test-Case 'Config: a developer''s Git settings switch the pull request monitor' {
        $without = (Invoke-Plugin 'scripts/Get-WorkflowConfig.ps1').Output | ConvertFrom-Json
        Assert-True (-not $without.pullRequestMonitor.autoFix) 'auto-fix is off by default'
        Assert-True (-not $without.pullRequestMonitor.autoArchive) 'auto-archive is off by default'
        try
        {
            [void](Invoke-Tool 'git' @('config', '--local', 'heavyflow.autoFix', 'true'))
            $with = (Invoke-Plugin 'scripts/Get-WorkflowConfig.ps1').Output | ConvertFrom-Json
            Assert-True $with.pullRequestMonitor.autoFix 'auto-fix is on'
            Assert-True (-not $with.pullRequestMonitor.autoArchive) 'each is set on its own'

            [void](Invoke-Tool 'git' @('config', '--local', 'heavyflow.autoArchive', 'maybe'))
            $wrong = Invoke-Plugin 'scripts/Get-WorkflowConfig.ps1'
            Assert-Equal 1 $wrong.ExitCode 'a wrong value stops the script'
            Assert-Contains @($wrong.Output) "heavyflow config: your Git setting heavyflow.autoArchive is 'maybe'" 'message'
        }
        finally
        {
            foreach ($name in @('autoFix', 'autoArchive'))
            {
                [void](Invoke-Tool 'git' @('config', '--local', '--unset', "heavyflow.$name"))
            }
        }
    }

    Test-Case 'Developer: someone with access and a branch prefix is ready' {
        $result = Invoke-Plugin 'scripts/Get-DeveloperStatus.ps1'
        Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
        $report = $result.Output | ConvertFrom-Json
        Assert-Equal 'dev-one' $report.login 'login'
        Assert-True $report.ready 'ready'
        Assert-Equal 7 @($report.checks).Count 'checks'
        Assert-Equal 'ok' (@($report.checks | ForEach-Object { $_.state } | Select-Object -Unique) -join ',') 'every state'
        Assert-Contains @($report.checks | ForEach-Object { $_.found }) 'Project 1 of example-owner can be read and changed' 'the Project'
        Assert-Contains @($report.checks | ForEach-Object { $_.found }) 'write access to example-owner/scratch-project' 'the repository'
    }

    Test-Case 'Developer: what is missing is split into what they do and what the team does' {
        $original = [System.IO.File]::ReadAllText($statePath)
        try
        {
            $changed = $original | ConvertFrom-Json
            $changed.viewer = 'dev-two'
            Add-Member -InputObject $changed -MemberType NoteProperty -Name 'access' -Value ([pscustomobject]@{ repositoryPush = $false; projectUpdate = $false })
            [System.IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $changed -Depth 30), $utf8)
            [void](Invoke-Tool 'git' @('config', '--local', '--unset', 'heavyflow.branchPrefix'))

            $result = Invoke-Plugin 'scripts/Get-DeveloperStatus.ps1'
            Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
            $report = $result.Output | ConvertFrom-Json
            Assert-Equal 'dev-two' $report.login 'login'
            Assert-True (-not $report.ready) 'not ready'
            Assert-Equal 'branchPrefix' (@($report.forYou) -join ',') 'for the developer'
            Assert-Equal 'repositoryAccess,projectAccess' (@($report.forTheTeam) -join ',') 'for the team'

            $changed.access = [pscustomobject]@{ projectScope = $false }
            [System.IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $changed -Depth 30), $utf8)
            $report = (Invoke-Plugin 'scripts/Get-DeveloperStatus.ps1').Output | ConvertFrom-Json
            Assert-Equal 'projectAccess,branchPrefix' (@($report.forYou) -join ',') 'a missing scope is the developer''s own to fix'
            Assert-Contains @($report.checks | ForEach-Object { $_.todo }) 'gh auth refresh -s project' 'the command to run'
        }
        finally
        {
            [System.IO.File]::WriteAllText($statePath, $original, $utf8)
            [void](Invoke-Tool 'git' @('config', '--local', 'heavyflow.branchPrefix', 'dev'))
        }
        Assert-True ((Invoke-Plugin 'scripts/Get-DeveloperStatus.ps1').Output | ConvertFrom-Json).ready 'ready again once restored'
    }

    # What /heavyflow:task-start does, step by step.
    $branch = 'dev/A1-farewell-function'
    Test-Case 'Claim: branch, start commit, push, draft pull request, assignee, status, start date' {
        $report = (Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-Id', 'A1')).Output | ConvertFrom-Json
        Assert-True $report.items[0].ready 'A1 is ready before the claim'

        Assert-Equal 0 (Invoke-Tool 'git' @('switch', '--quiet', '-c', $branch, 'origin/main')).ExitCode 'git switch'
        Assert-Equal 0 (Invoke-Tool 'git' @('commit', '--quiet', '--allow-empty', '-m', 'A1: Start farewell function')).ExitCode 'git commit'
        Assert-Equal 0 (Invoke-Tool 'git' @('push', '--quiet', '-u', 'origin', $branch)).ExitCode 'git push'
        $body = New-TextFile "Adds the farewell function the greetings decision asks for.`n`n- [ ] Get-Farewell`n- [ ] Its test`n`nCloses #1`n"
        $created = Invoke-Tool 'gh' @('pr', 'create', '--draft', '--base', 'main', '--title', 'A1: Add the farewell function', '--body-file', $body)
        Assert-Equal 0 $created.ExitCode "gh pr create ($($created.Output))"
        Assert-Contains @($created.Output) '/pull/4' 'pull request URL'
        Assert-Equal 0 (Invoke-Tool 'gh' @('issue', 'edit', '1', '--add-assignee', $report.viewer)).ExitCode 'gh issue edit'
        $edit = Invoke-Tool 'gh' @('project', 'item-edit', '--id', $report.items[0].project.itemId, '--project-id', $report.project.projectId,
            '--field-id', $report.project.statusFieldId, '--single-select-option-id', $report.project.statuses.inProgress.optionId)
        Assert-Equal 0 $edit.ExitCode "gh project item-edit ($($edit.Output))"
        Assert-True ($report.today -match '^\d{4}-\d{2}-\d{2}$') 'the report says what day it is'
        Assert-Equal '' $report.items[0].project.startDate 'A1 has no start date before the claim'
        $started = Invoke-Tool 'gh' @('project', 'item-edit', '--id', $report.items[0].project.itemId, '--project-id', $report.project.projectId,
            '--field-id', $report.project.startDateFieldId, '--date', $report.today)
        Assert-Equal 0 $started.ExitCode "gh project item-edit for the start date ($($started.Output))"

        $after = ((Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-Id', 'A1')).Output | ConvertFrom-Json).items[0]
        Assert-Equal 'inProgress' $after.state 'state after the claim'
        Assert-Contains $after.reasons 'issue #1 is assigned to dev-one' 'assignee'
        Assert-Contains $after.reasons 'pull request #4' 'pull request'
        Assert-Contains $after.reasons "its Project status is 'In progress'" 'status'
        Assert-Equal $report.today $after.project.startDate 'start date after the claim'
    }

    Test-Case 'Checks: the pull request is linked to its issue' {
        $arguments = @('-RequireGitHub', '-Branch', $branch, '-PullRequestTitle', 'A1: Add the farewell function',
            '-PullRequestBody', "Adds it.`n`nCloses #1")
        $result = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' $arguments
        Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
        $wrong = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-RequireGitHub', '-Branch', $branch, '-PullRequestTitle', 'Add the farewell function', '-PullRequestBody', 'Adds it.')
        Assert-Equal 1 $wrong.ExitCode 'exit code without the ID and the closing line'
        Assert-Contains @($wrong.Output) "must start with 'A1: '" 'title finding'
        Assert-Contains @($wrong.Output) "must contain 'Closes #1'" 'body finding'
    }

    Test-Case 'Checks: -PullRequest runs every check locally on the pull request''s latest commit' {
        $result = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-PullRequest', '4')
        Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
        $head = (Invoke-Tool 'git' @('rev-parse', 'HEAD')).Output.Trim()
        Assert-Contains @($result.Output) "pull request 4, branch $branch, at $head" 'what was checked'
        Assert-Contains @($result.Output) 'No findings' 'result'

        Assert-Equal 0 (Invoke-Tool 'gh' @('pr', 'edit', '4', '--title', 'Add the farewell function')).ExitCode 'gh pr edit'
        $wrong = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-PullRequest', '4')
        Assert-Equal 1 $wrong.ExitCode "exit code with a wrong title ($($wrong.Output))"
        Assert-Contains @($wrong.Output) "must start with 'A1: '" 'the title is read from GitHub'
        Assert-Equal 0 (Invoke-Tool 'gh' @('pr', 'edit', '4', '--title', 'A1: Add the farewell function')).ExitCode 'gh pr edit back'
    }

    Test-Case 'Checks: -PullRequest refuses a checkout that is not the pull request''s latest commit' {
        $both = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-PullRequest', '4', '-Branch', $branch)
        Assert-Equal 2 $both.ExitCode 'exit code together with -Branch'
        Assert-Contains @($both.Output) '-PullRequest reads the branch' 'message together with -Branch'

        $charter = Join-Path $project 'AGENTS.md'
        $original = [System.IO.File]::ReadAllText($charter)
        [System.IO.File]::WriteAllText($charter, "$original`nNot committed.`n", $utf8)
        try
        {
            $changed = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-PullRequest', '4')
        }
        finally
        {
            [System.IO.File]::WriteAllText($charter, $original, $utf8)
        }
        Assert-Equal 2 $changed.ExitCode "exit code with an uncommitted change ($($changed.Output))"
        Assert-Contains @($changed.Output) 'uncommitted changes' 'message with an uncommitted change'

        $stray = Join-Path $project 'Stray.txt'
        [System.IO.File]::WriteAllText($stray, 'x', $utf8)
        try
        {
            $untracked = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-PullRequest', '4')
        }
        finally
        {
            [System.IO.File]::Delete($stray)
        }
        Assert-Equal 0 $untracked.ExitCode "an untracked file does not stop the run ($($untracked.Output))"
        Assert-Contains @($untracked.Output) 'warning: 1 file(s) here are not in Git' 'but it is named'

        $head = (Invoke-Tool 'git' @('rev-parse', 'HEAD')).Output.Trim()
        Assert-Equal 0 (Invoke-Tool 'git' @('switch', '--quiet', '--detach', 'origin/main')).ExitCode 'git switch'
        try
        {
            $elsewhere = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-PullRequest', '4')
        }
        finally
        {
            [void](Invoke-Tool 'git' @('switch', '--quiet', $branch))
        }
        Assert-Equal 2 $elsewhere.ExitCode "exit code at another commit ($($elsewhere.Output))"
        Assert-Contains @($elsewhere.Output) "pull request 4 is at $head" 'message at another commit'
    }

    Test-Case 'Gate: a draft without a review does not pass' {
        $result = Invoke-Plugin 'scripts/Test-MergeGate.ps1' @('-PullRequest', '4')
        Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
        $gate = $result.Output | ConvertFrom-Json
        Assert-True (-not $gate.pass) 'does not pass'
        Assert-Equal 'reviewer' $gate.mode 'mode'
        $failing = @($gate.conditions | Where-Object { -not $_.pass } | ForEach-Object { $_.name })
        Assert-Equal 'not a draft,approval' ($failing -join ',') 'failing conditions'
    }

    # What /heavyflow:task-finish does at its end.
    Test-Case 'Gate: ready, with a clean reviewer report on the latest commit, passes' {
        $head = (Invoke-Tool 'git' @('rev-parse', 'HEAD')).Output.Trim()
        Assert-Equal 0 (Invoke-Tool 'gh' @('pr', 'ready', '4')).ExitCode 'gh pr ready'
        $review = New-TextFile "Reviewed $head on a test model against main`nRules read: AGENTS.md`n`n## Boundaries`n- None.`n`n## Documentation and tracking`n- None.`n`n## Conventions`n- None.`n`n## Correctness`n- None.`n`nResult: clean`n"
        Assert-Equal 0 (Invoke-Tool 'gh' @('pr', 'comment', '4', '--body-file', $review)).ExitCode 'gh pr comment'
        $gate = (Invoke-Plugin 'scripts/Test-MergeGate.ps1' @('-PullRequest', '4')).Output | ConvertFrom-Json
        Assert-True $gate.pass "passes ($(@($gate.conditions | Where-Object { -not $_.pass } | ForEach-Object { $_.detail }) -join '; '))"
        Assert-Equal $head $gate.pullRequest.headCommit 'head commit'
        # The current branch's pull request is found without a number.
        $implicit = (Invoke-Plugin 'scripts/Test-MergeGate.ps1').Output | ConvertFrom-Json
        Assert-Equal 4 $implicit.pullRequest.number 'pull request of the current branch'
    }

    Test-Case 'Gate: commits pushed after the review are counted, and a merge for the reviewed commit is refused' {
        $reviewed = (Invoke-Tool 'git' @('rev-parse', 'HEAD')).Output.Trim()
        foreach ($subject in @('A1: Fix a check', 'A1: Fix it again'))
        {
            Assert-Equal 0 (Invoke-Tool 'git' @('commit', '--quiet', '--allow-empty', '-m', $subject)).ExitCode 'git commit'
        }
        Assert-Equal 0 (Invoke-Tool 'git' @('push', '--quiet')).ExitCode 'git push'
        $gate = (Invoke-Plugin 'scripts/Test-MergeGate.ps1' @('-PullRequest', '4')).Output | ConvertFrom-Json
        Assert-Equal 2 $gate.commitsAfterReview 'commits after the review'
        $refused = Invoke-Tool 'gh' @('pr', 'merge', '4', '--squash', '--match-head-commit', $reviewed, '--subject', 'A1')
        Assert-Equal 1 $refused.ExitCode 'a merge for the reviewed commit'
        Assert-Contains @($refused.Output) 'Head branch was modified' 'message'
        Assert-Equal 'OPEN' ((Invoke-Tool 'gh' @('pr', 'view', '4', '--json', 'state')).Output | ConvertFrom-Json).state 'still open'
    }

    # What /heavyflow:tracker-sync does.
    Test-Case 'Sync: a new tracker row becomes an issue on the Project' {
        $trackerPath = Join-Path (Join-Path $project 'Documentation') 'ImplementationTracker.md'
        $text = [System.IO.File]::ReadAllText($trackerPath)
        $marker = "`n`n## Languages"
        $newRow = "`n| A3 | Add a greeting with a `"quoted`" title | M1 | | A1, A2 | [Greetings](Greetings.md) |"
        [System.IO.File]::WriteAllText($trackerPath, $text.Replace($marker, $newRow + $marker), $utf8)

        $integrity = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-Check', 'TrackerIntegrity')
        Assert-Equal 0 $integrity.ExitCode "tracker integrity ($($integrity.Output))"

        $dryRun = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-DryRun')
        Assert-Equal 0 $dryRun.ExitCode "dry run exit code ($($dryRun.Output))"
        Assert-Contains @($dryRun.Output) "Would create issue 'A3: Add a greeting with a `"quoted`" title' [M1, Greetings, Todo; depends on A1, A2]" 'dry run line'
        Assert-Contains @($dryRun.Output) '1 issue(s) to create' 'dry run totals'
        Assert-Equal 3 @((Get-State).issues).Count 'the dry run created nothing'

        $run = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1'
        Assert-Equal 0 $run.ExitCode "exit code ($($run.Output))"
        Assert-Contains @($run.Output) 'Created #5 A3' 'created line'
        Assert-Contains @($run.Output) 'Wrote 1 issue link(s) into Documentation/ImplementationTracker.md' 'tracker line'

        $state = Get-State
        $issue = @($state.issues | Where-Object { $_.number -eq 5 })[0]
        Assert-Equal 'A3: Add a greeting with a "quoted" title' $issue.title 'issue title, with its quotes'
        Assert-Equal 'M1' $issue.milestone.title 'issue milestone'
        Assert-Contains @($issue.body) 'Depends on: #1, #2' 'issue dependencies'
        Assert-Contains @($issue.body) 'blob/main/Documentation/Greetings.md' 'issue reference'
        $item = @($state.items | Where-Object { $_.content.number -eq 5 })[0]
        Assert-Equal 'Todo' $item.status 'Project status'
        Assert-Equal 'A3' $item.'tracker ID' 'Tracker ID field'
        Assert-Equal 'Greetings' $item.system 'System field'
        Assert-Contains @([System.IO.File]::ReadAllText($trackerPath)) '| A3 | Add a greeting with a "quoted" title | M1 | [#5](https://github.com/example-owner/scratch-project/issues/5) | A1, A2 |' 'tracker row'

        $again = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-DryRun')
        Assert-Contains @($again.Output) '0 issue(s) to create, 0 to link, 0 to add' 'a second run finds nothing to do'
        $roadmap = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-RequireGitHub', '-Check', 'RoadmapLinks,TrackerIntegrity')
        Assert-Equal 0 $roadmap.ExitCode "roadmap check ($($roadmap.Output))"
    }

    # What /heavyflow:plan-dates does.
    Test-Case 'Dates: a plan is checked, shown, and set on the Project' {
        $planFile = New-TextFile '[ { "id": "A2", "start": "2030-03-01", "target": "2030-03-15" }, { "id": "A1", "target": "2030-02-20" } ]'
        $dryRun = Invoke-Plugin 'scripts/Set-ItemDates.ps1' @('-PlanFile', $planFile, '-DryRun')
        Assert-Equal 0 $dryRun.ExitCode "dry run exit code ($($dryRun.Output))"
        Assert-Contains @($dryRun.Output) 'Would set A2 Add a greeting for the time of day: start 2030-03-01 (was none), target 2030-03-15 (was none)' 'dry run line'
        Assert-Contains @($dryRun.Output) '2 item(s) would change. Dry run: nothing was changed.' 'dry run totals'
        $item = @((Get-State).items | Where-Object { $_.content.number -eq 2 })[0]
        Assert-True ($null -eq $item.PSObject.Properties['target date']) 'the dry run set nothing'

        $run = Invoke-Plugin 'scripts/Set-ItemDates.ps1' @('-PlanFile', $planFile)
        Assert-Equal 0 $run.ExitCode "exit code ($($run.Output))"
        Assert-Contains @($run.Output) 'target 2030-02-20 (was none)' 'line for A1'
        Assert-Contains @($run.Output) '2 item(s) changed on Project 1.' 'totals'
        $state = Get-State
        $first = @($state.items | Where-Object { $_.content.number -eq 1 })[0]
        $second = @($state.items | Where-Object { $_.content.number -eq 2 })[0]
        Assert-Equal '2030-02-20' $first.'target date' 'A1 target on the Project'
        Assert-Equal '2030-03-01' $second.'start date' 'A2 start on the Project'
        Assert-Equal '2030-03-15' $second.'target date' 'A2 target on the Project'

        $report = ((Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-Id', 'A2')).Output | ConvertFrom-Json)
        Assert-Equal '2030-03-15' $report.items[0].project.targetDate 'the item report shows the target'
        Assert-True ($report.project.targetDateFieldId) 'the item report names the target date field'

        $clear = Invoke-Plugin 'scripts/Set-ItemDates.ps1' @('-Id', 'A2', '-Target', 'none')
        Assert-Contains @($clear.Output) 'target none (was 2030-03-15)' 'removing a date'
        $second = @((Get-State).items | Where-Object { $_.content.number -eq 2 })[0]
        Assert-True ($null -eq $second.PSObject.Properties['target date']) 'the target is gone'
        Assert-Equal '2030-03-01' $second.'start date' 'the start stays'

        $wrong = Invoke-Plugin 'scripts/Set-ItemDates.ps1' @('-Id', 'A2', '-Target', '2030-02-01')
        Assert-Equal 1 $wrong.ExitCode 'a target before the start is refused'
        Assert-Contains @($wrong.Output) 'the start date 2030-03-01 is after the target date 2030-02-01' 'the reason'
        Assert-Contains @($wrong.Output) 'Nothing was changed.' 'nothing changed'

        $late = Invoke-Plugin 'scripts/Set-ItemDates.ps1' @('-Id', 'A2', '-Target', '2030-07-15', '-DryRun')
        Assert-Equal 0 $late.ExitCode 'a note does not stop the run'
        Assert-Contains @($late.Output) "note: the target date 2030-07-15 is after 2030-06-30, when milestone 'M1' is due" 'the note'
    }

    # What bootstrap phase 7 does for the Project.
    Test-Case 'Setup: an existing complete Project needs only its link' {
        $result = Invoke-Plugin 'scripts/Initialize-GitHubProject.ps1' @('-DryRun')
        Assert-Equal 0 $result.ExitCode "exit code ($($result.Output))"
        Assert-Contains @($result.Output) "Project 1 of example-owner: 'Scratch'" 'project line'
        Assert-Contains @($result.Output) 'Would link the Project to example-owner/scratch-project' 'link step'
        Assert-True ($result.Output -notmatch 'Would (create|add|set)') 'nothing else to do'
        Assert-Contains @($result.Output) 'Dry run: nothing was changed.' 'dry run line'
    }

    Test-Case 'Setup: a Project is created from nothing' {
        $state = Get-State
        $state.project = $null
        $state.items = @()
        $state.fields = @()
        $state.milestones = @('M1')
        [System.IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $state -Depth 30), $utf8)
        $configPath = Join-Path (Join-Path $project '.claude') 'heavyflow.json'
        $configText = [System.IO.File]::ReadAllText($configPath)
        [System.IO.File]::WriteAllText($configPath, $configText.Replace('"number": 1', '"number": 0'), $utf8)

        $dryRun = Invoke-Plugin 'scripts/Initialize-GitHubProject.ps1' @('-DryRun')
        Assert-Contains @($dryRun.Output) "Would create milestone 'Later'" 'milestone step'
        Assert-Contains @($dryRun.Output) "Would create Project 'Scratch' for example-owner" 'project step'
        Assert-True ($null -eq (Get-State).project) 'the dry run created nothing'

        $run = Invoke-Plugin 'scripts/Initialize-GitHubProject.ps1'
        Assert-Equal 0 $run.ExitCode "exit code ($($run.Output))"
        Assert-Contains @($run.Output) 'Project number: 1' 'project number line'
        $state = Get-State
        Assert-Equal 'M1,Later' (@($state.milestones) -join ',') 'milestones'
        $names = @($state.fields | ForEach-Object { $_.name })
        Assert-Equal 'Title,Status,System,Tracker ID,Start date,Target date' ($names -join ',') 'fields'
        $status = @($state.fields | Where-Object { $_.name -eq 'Status' })[0]
        Assert-Equal 'Todo,In progress,Decision needed,Done' (@($status.options | ForEach-Object { $_.name }) -join ',') 'Status options'
        $system = @($state.fields | Where-Object { $_.name -eq 'System' })[0]
        Assert-Equal 'Greetings,Languages' (@($system.options | ForEach-Object { $_.name }) -join ',') 'System options'

        # With the Project in place, the sync adds every existing issue to it.
        [System.IO.File]::WriteAllText($configPath, $configText, $utf8)
        $sync = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1'
        Assert-Equal 0 $sync.ExitCode "sync exit code ($($sync.Output))"
        Assert-Contains @($sync.Output) '0 issue(s) created, 0 linked, 4 added to Project 1' 'sync totals'
    }

    # What the bootstrap does with an issue that existed before the tracker.
    Test-Case 'Sync: an existing issue is adopted instead of a new one being created' {
        $body = New-TextFile "The greeting says good morning at night.`n`nSeen by a user."
        $created = Invoke-Tool 'gh' @('issue', 'create', '--title', 'Greeting is wrong at night', '--body-file', $body)
        Assert-Contains @($created.Output) '/issues/6' 'the existing issue'
        $trackerPath = Join-Path (Join-Path $project 'Documentation') 'ImplementationTracker.md'
        $text = [System.IO.File]::ReadAllText($trackerPath)
        $marker = "`n`n## Languages"
        $newRow = "`n| A4 | Fix the greeting at night | M1 | | A2 | [Greetings](Greetings.md) |"
        [System.IO.File]::WriteAllText($trackerPath, $text.Replace($marker, $newRow + $marker), $utf8)
        $adoptFile = New-TextFile '[ { "id": "A4", "issue": 6 } ]'

        $dryRun = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-AdoptFile', $adoptFile, '-DryRun')
        Assert-Equal 0 $dryRun.ExitCode "dry run exit code ($($dryRun.Output))"
        Assert-Contains @($dryRun.Output) "Would adopt issue #6 'Greeting is wrong at night' as 'A4: Fix the greeting at night' [M1, Greetings, Todo; depends on A2]" 'dry run line'
        Assert-Contains @($dryRun.Output) 'Would add issue #6 (A4) to Project 1' 'Project line'
        Assert-Contains @($dryRun.Output) '1 existing issue(s) to adopt.' 'adoption total'
        Assert-Contains @($dryRun.Output) '0 issue(s) to create' 'nothing is created'
        Assert-Equal 'Greeting is wrong at night' (@((Get-State).issues | Where-Object { $_.number -eq 6 })[0].title) 'the dry run changed nothing'

        $run = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-AdoptFile', $adoptFile)
        Assert-Equal 0 $run.ExitCode "exit code ($($run.Output))"
        Assert-Contains @($run.Output) "Adopted #6 'Greeting is wrong at night' as A4: Fix the greeting at night" 'adopted line'
        $state = Get-State
        Assert-Equal 5 @($state.issues).Count 'no issue was created'
        $issue = @($state.issues | Where-Object { $_.number -eq 6 })[0]
        Assert-Equal 'A4: Fix the greeting at night' $issue.title 'title'
        Assert-Equal 'M1' $issue.milestone.title 'milestone'
        $lines = @(([string]$issue.body) -split "`n")
        Assert-Equal 'Tracker ID: A4' $lines[0] 'the tracker lines come first'
        Assert-Contains @($issue.body) 'Depends on: #2' 'dependencies'
        Assert-Contains @($issue.body) "---`n`nThe greeting says good morning at night.`n`nSeen by a user." 'the original text is kept'
        $item = @($state.items | Where-Object { $_.content.number -eq 6 })[0]
        Assert-Equal 'A4' $item.'tracker ID' 'Tracker ID field'
        Assert-Contains @([System.IO.File]::ReadAllText($trackerPath)) '| A4 | Fix the greeting at night | M1 | [#6](https://github.com/example-owner/scratch-project/issues/6) | A2 |' 'tracker row'

        $again = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-AdoptFile', $adoptFile, '-DryRun')
        Assert-Contains @($again.Output) '0 issue(s) to create, 0 to link, 0 to add' 'a second run finds nothing to do'
        Assert-True ($again.Output -notmatch 'adopt') 'and adopts nothing again'
        $roadmap = Invoke-Plugin 'checks/Invoke-RepoChecks.ps1' @('-RequireGitHub', '-Check', 'RoadmapLinks,TrackerIntegrity')
        Assert-Equal 0 $roadmap.ExitCode "roadmap check ($($roadmap.Output))"

        $wrong = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-AdoptFile', (New-TextFile '[ { "id": "Z9", "issue": 6 } ]'), '-DryRun')
        Assert-Equal 1 $wrong.ExitCode 'an ID that is not in the tracker is refused'
        Assert-Contains @($wrong.Output) "the adopt file: 'Z9' is not a tracker item" 'the reason'
        Assert-Contains @($wrong.Output) 'Nothing was changed. Fix the adopt file and run again.' 'the message names the adopt file'
    }

    Test-Case 'Items: a synced row is not ready until it is on the base branch' {
        $report = (Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-Id', 'A4')).Output | ConvertFrom-Json
        Assert-True (-not $report.items[0].ready) 'A4, whose row is only in the working tree'
        Assert-Contains @($report.items[0].reasons) 'its tracker row is not on main yet; merge the tracker change first' 'the reason'
        $first = (Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-Id', 'A2')).Output | ConvertFrom-Json
        Assert-True (@($first.items[0].reasons) -notcontains 'its tracker row is not on main yet; merge the tracker change first') 'A2 is on the base branch'
        $all = (Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-All')).Output | ConvertFrom-Json
        Assert-Equal $all.summary.done $all.notListed.done 'the done items that are not listed are counted'
        Assert-Equal 0 @($all.items | Where-Object { $_.state -eq 'done' }).Count 'and are not in the list'
        $withDone = (Invoke-Plugin 'scripts/Get-WorkflowItem.ps1' @('-All', '-IncludeDone')).Output | ConvertFrom-Json
        Assert-Equal 0 $withDone.notListed.done 'with -IncludeDone nothing is left out'
    }

    Test-Case 'Sync: an issue follows its tracker row when the row changes' {
        $trackerPath = Join-Path (Join-Path $project 'Documentation') 'ImplementationTracker.md'
        $text = [System.IO.File]::ReadAllText($trackerPath)
        $row = @($text -split "`n" | Where-Object { $_.StartsWith('| A4 |') })[0]
        Assert-Contains @($row) '| A2 | [Greetings](Greetings.md) |' 'the row before the change'
        $changed = $row.Replace('| A2 | [Greetings](Greetings.md) |', '| A1, A2 | [Greetings](Greetings.md#agreed-decisions) |')
        [System.IO.File]::WriteAllText($trackerPath, $text.Replace($row, $changed), $utf8)

        $dryRun = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-DryRun')
        Assert-Equal 0 $dryRun.ExitCode "dry run exit code ($($dryRun.Output))"
        Assert-Contains @($dryRun.Output) 'Would update issue #6 (A4) to match its tracker row: dependencies, reference' 'dry run line'
        Assert-Contains @($dryRun.Output) '1 issue(s) to update.' 'dry run total'
        $before = @((Get-State).issues | Where-Object { $_.number -eq 6 })[0].body
        Assert-Contains @($before) 'Depends on: #2' 'the dry run changed nothing'

        $run = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1'
        Assert-Equal 0 $run.ExitCode "exit code ($($run.Output))"
        Assert-Contains @($run.Output) 'Updated #6 A4 to match its tracker row: dependencies, reference' 'updated line'
        $body = [string](@((Get-State).issues | Where-Object { $_.number -eq 6 })[0].body)
        Assert-Contains @($body) 'Depends on: #1, #2' 'the new dependencies'
        Assert-Contains @($body) 'Greetings.md#agreed-decisions' 'the new reference'
        Assert-Contains @($body) 'The greeting says good morning at night.' 'the text below the tracker lines is kept'

        $again = Invoke-Plugin 'scripts/Sync-TrackerIssues.ps1' @('-DryRun')
        Assert-True ($again.Output -notmatch 'update') 'a second run finds nothing to update'
    }
}
finally
{
    $env:PATH = $savedPath
    $env:HEAVYFLOW_FAKE_GH_STATE = $savedState
    $env:GH_TOKEN = $savedToken
    if (Test-Path -LiteralPath $scratch)
    {
        Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-TestTotal
exit (Get-TestExitCode)
