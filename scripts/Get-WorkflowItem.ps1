<#
.SYNOPSIS
Reports the state of tracker items: issue, dependencies, Project status, open
pull requests, and whether each is ready to start.

.DESCRIPTION
Reads the project's trackers and, in a few GitHub CLI calls, its issues, open
pull requests, and GitHub Project, and prints one JSON object:

  repository   owner/name
  baseBranch   the branch tasks start from and merge into
  viewer       the signed-in GitHub user
  today        today's date as YYYY-MM-DD, for a date that a skill sets
  project      the identifiers a status or date change needs: projectId,
               statusFieldId, the option id of each status, and the ids of
               the start and target date fields
  summary      how many items are ready, in progress, blocked, waiting for a
               decision, and done
  items        one entry per item, with its dates on the Project
               (project.startDate, project.targetDate) and whether it is
               overdue: its target date has passed and it is not done

An item is ready when its issue exists, is open and unassigned, no open pull
request covers it, its Project status is the "todo" status, and every issue it
depends on is closed. "reasons" lists every condition that fails.

  -Id <ID>      report one item
  -All          report every item that is not done
  -IncludeDone  with -All, also list the items that are done

This script only reads. It needs the GitHub CLI, signed in with the project
scope (gh auth refresh -s project).

Exits 0 when the report was printed, also when an item is not ready, and 1
when the config or GitHub could not be read.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $Id = '',
    [switch] $All,
    [switch] $IncludeDone,
    [string] $Root = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')
Set-Utf8Console

try
{
    if ((-not $Id) -and (-not $All))
    {
        Write-Output 'heavyflow: give -Id <tracker ID> or -All.'
        exit 1
    }
    if (-not $Root)
    {
        $Root = Get-RepositoryRoot
    }
    $Root = [System.IO.Path]::GetFullPath($Root)

    $config = Read-HeavyflowConfig -Root $Root
    if ($null -eq $config)
    {
        Write-Output "heavyflow config: no .claude/heavyflow.json in $($Root.Replace('\', '/')). Run /heavyflow:project-bootstrap to set the project up."
        exit 1
    }
    $problems = @(Test-HeavyflowConfig -Config $config -Root $Root -Require @('repository', 'project', 'tracker'))
    if ($problems.Count -gt 0)
    {
        foreach ($problem in $problems)
        {
            Write-Output "heavyflow config: $problem"
        }
        exit 1
    }

    if ($Id -and ($Id -cnotmatch ('^(?:' + [string]$config.tracker.idPattern + ')$')))
    {
        Write-Output "heavyflow: '$Id' is not a tracker ID; IDs look like $($config.tracker.idPattern)."
        exit 1
    }

    $trackerItems = @(Get-ProjectTrackerItem -Config $config -Root $Root)
    $state = Get-GitHubState -Config $config -Location $Root
    $reports = @(Get-WorkflowItemReport -Config $config -TrackerItems $trackerItems -State $state -Id $Id)

    $summary = [ordered]@{ ready = 0; inProgress = 0; blocked = 0; decisionNeeded = 0; done = 0 }
    foreach ($report in $reports)
    {
        $summary[$report.state]++
    }
    if ($All -and (-not $IncludeDone))
    {
        $reports = @($reports | Where-Object { $_.state -ne 'done' })
    }

    Write-Output (ConvertTo-JsonText ([pscustomobject]@{
                repository = "$($config.repository.owner)/$($config.repository.name)"
                baseBranch = [string]$config.repository.baseBranch
                viewer = $state.viewer
                today = (Get-Date).ToString('yyyy-MM-dd')
                project = (Get-StatusEditTarget -Config $config -State $state)
                summary = [pscustomobject]$summary
                items = @($reports)
            }))
    exit 0
}
catch
{
    Write-Output "heavyflow: $($_.Exception.Message)"
    exit 1
}
