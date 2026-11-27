<#
.SYNOPSIS
Sets the start and target dates of tracker items on the GitHub Project.

.DESCRIPTION
The dates place an item on the Project's roadmap view. They live only on the
Project, like an item's status; no document copies them.

Give the dates for one item:

    -Id A1 -Target 2030-03-15
    -Id A1 -Start 2030-03-01 -Target 2030-03-15

or for several, in a JSON file:

    -PlanFile <file>

    [
      { "id": "A1", "target": "2030-03-15" },
      { "id": "A2", "start": "2030-03-16", "target": "2030-03-31" },
      { "id": "B1", "target": "none" }
    ]

A date is written as YYYY-MM-DD. "none" removes a date. A date that is left
out stays as it is.

Before anything is changed, every request is checked. An error stops the
run with nothing changed: an ID that has no issue on the Project, a text
that is not a date, a start date after its target. A note is printed for the
developer to weigh and does not stop the run: a target after its milestone's
due date, before the target of an item it depends on, or in the past, and an
item that is already done.

  -DryRun   print what would be set and change nothing

THIS SCRIPT WRITES TO GITHUB. Run it with -DryRun first and show the output
to the developer; run it for real only after they agree.

Requires the GitHub CLI, signed in with the project scope:
    gh auth refresh -s project

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $PlanFile = '',
    [string] $Id = '',
    [string] $Start = '',
    [string] $Target = '',
    [switch] $DryRun,
    [string] $Root = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')
Set-Utf8Console

function Format-DateText
{
    param([string] $Date)

    if ($Date)
    {
        return $Date
    }
    return 'none'
}

try
{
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

    # The requests: one item from the parameters, or several from a file.
    $requests = @()
    if ($PlanFile)
    {
        if ($Id -or $Start -or $Target)
        {
            Write-Output 'heavyflow: give either -PlanFile, or -Id with -Start and -Target, not both.'
            exit 1
        }
        if (-not (Test-Path -LiteralPath $PlanFile -PathType Leaf))
        {
            Write-Output "heavyflow: the plan file '$PlanFile' does not exist."
            exit 1
        }
        try
        {
            # Windows PowerShell 5.1 passes a JSON array on as one object, so
            # it is stored first and only then made a list.
            $parsed = [System.IO.File]::ReadAllText($PlanFile) | ConvertFrom-Json
            $requests = @($parsed)
        }
        catch
        {
            Write-Output "heavyflow: the plan file is not valid JSON: $($_.Exception.Message)"
            exit 1
        }
    }
    elseif ($Id)
    {
        $requests = @([pscustomobject]@{ id = $Id; start = $Start; target = $Target })
    }
    if ($requests.Count -eq 0)
    {
        Write-Output 'heavyflow: give -Id with -Start or -Target, or -PlanFile.'
        exit 1
    }

    $trackerItems = @(Get-ProjectTrackerItem -Config $config -Root $Root)
    $state = Get-GitHubState -Config $config -Location $Root
    $reports = @(Get-WorkflowItemReport -Config $config -TrackerItems $trackerItems -State $state)
    $edit = Get-StatusEditTarget -Config $config -State $state
    $plan = @(Get-ItemDatePlan -Config $config -Reports $reports -Requests $requests)

    $errorCount = 0
    foreach ($entry in $plan)
    {
        foreach ($message in @($entry.errors))
        {
            $errorCount++
            Write-Output "heavyflow: $($entry.id): $message"
        }
    }
    $changes = @($plan | Where-Object { $_.changeStart -or $_.changeTarget })
    if ($changes | Where-Object { $_.changeStart })
    {
        if (-not $edit.startDateFieldId)
        {
            $errorCount++
            Write-Output "heavyflow: Project $($edit.number) has no '$($config.project.fields.startDate)' field. Run Initialize-GitHubProject.ps1 first."
        }
    }
    if ($changes | Where-Object { $_.changeTarget })
    {
        if (-not $edit.targetDateFieldId)
        {
            $errorCount++
            Write-Output "heavyflow: Project $($edit.number) has no '$($config.project.fields.targetDate)' field. Run Initialize-GitHubProject.ps1 first."
        }
    }
    if ($errorCount -gt 0)
    {
        Write-Output 'Nothing was changed.'
        exit 1
    }

    $verb = 'Set'
    if ($DryRun)
    {
        $verb = 'Would set'
    }
    foreach ($entry in $plan)
    {
        $parts = @()
        if ($entry.changeStart)
        {
            $parts += "start $(Format-DateText $entry.newStart) (was $(Format-DateText $entry.currentStart))"
        }
        if ($entry.changeTarget)
        {
            $parts += "target $(Format-DateText $entry.newTarget) (was $(Format-DateText $entry.currentTarget))"
        }
        if ($parts.Count -eq 0)
        {
            Write-Output "$($entry.id) $($entry.title): no change"
        }
        else
        {
            if (-not $DryRun)
            {
                $edits = @()
                if ($entry.changeStart)
                {
                    $edits += , @($edit.startDateFieldId, $entry.newStart)
                }
                if ($entry.changeTarget)
                {
                    $edits += , @($edit.targetDateFieldId, $entry.newTarget)
                }
                foreach ($fieldEdit in $edits)
                {
                    $arguments = @('project', 'item-edit', '--id', $entry.itemId, '--project-id', $edit.projectId, '--field-id', $fieldEdit[0])
                    if ($fieldEdit[1])
                    {
                        $arguments += @('--date', $fieldEdit[1])
                    }
                    else
                    {
                        $arguments += '--clear'
                    }
                    [void](Invoke-GhText -Arguments $arguments)
                }
            }
            Write-Output "$verb $($entry.id) $($entry.title): $($parts -join ', ')"
        }
        foreach ($message in @($entry.warnings))
        {
            Write-Output "    note: $message"
        }
    }

    if ($DryRun)
    {
        Write-Output "$($changes.Count) item(s) would change. Dry run: nothing was changed."
    }
    else
    {
        Write-Output "$($changes.Count) item(s) changed on Project $($edit.number)."
    }
    exit 0
}
catch
{
    Write-Output "heavyflow: $($_.Exception.Message)"
    exit 1
}
