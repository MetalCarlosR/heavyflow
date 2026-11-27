<#
.SYNOPSIS
Creates, or completes, the GitHub side of a project: milestones, the GitHub
Project, its fields, and its Status options.

.DESCRIPTION
Reads the project's config and trackers, looks at what GitHub already has,
and does only what is missing:

  - the repository milestones the config lists, with their due dates;
  - the GitHub Project, found by project.number or, when that is 0, by
    project.title, and created when there is none;
  - the link between the Project and the repository;
  - the fields System (single select, one option per tracker section),
    Tracker ID (text), Start date, and Target date;
  - the Status options the config names, on a new or empty Project.

It is safe to run again. Anything it will not change on its own, such as the
options of a field that items already use, is printed as a step for the
developer to do in the Project's settings.

It cannot create the Project's views: GitHub has no API for that.

  -DryRun   print the steps and change nothing

THIS SCRIPT WRITES TO GITHUB. Run it with -DryRun first and show the output
to the developer; run it for real only after they agree.

Prints the Project's number at the end; the config's project.number must be
set to it.

Requires the GitHub CLI, signed in with the project scope:
    gh auth refresh -s project

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [switch] $DryRun,
    [string] $Root = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'SetupCommon.ps1')
Set-Utf8Console

$temporaryFolder = Join-Path ([System.IO.Path]::GetTempPath()) ('HeavyflowSetup' + [guid]::NewGuid().ToString('N'))

function Get-ProjectFieldList
{
    param([string] $Owner, [string] $Number)

    $fieldList = Invoke-GhJson -Arguments @('project', 'field-list', $Number, '--owner', $Owner, '--format', 'json', '--limit', '100')
    return @(Get-PropertyValue $fieldList 'fields' @())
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
    $problems = @(Test-HeavyflowConfig -Config $config -Root $Root -Require @('repository', 'tracker'))
    if (-not (Test-ConfigValueSet $config.project.owner))
    {
        $problems += 'project.owner is not set'
    }
    if (([int]$config.project.number -le 0) -and (-not (Test-ConfigValueSet $config.project.title)))
    {
        $problems += 'project.title is not set, and there is no project.number to find an existing Project by'
    }
    if ($problems.Count -gt 0)
    {
        foreach ($problem in $problems)
        {
            Write-Output "heavyflow config: $problem"
        }
        exit 1
    }

    $repository = "$($config.repository.owner)/$($config.repository.name)"
    $owner = [string]$config.project.owner
    $trackerItems = @(Get-ProjectTrackerItem -Config $config -Root $Root)
    $systems = @($trackerItems | ForEach-Object { $_.Section } | Where-Object { $_ } | Select-Object -Unique)
    foreach ($system in $systems)
    {
        if ($system.Contains(','))
        {
            Write-Output "heavyflow: the tracker section '$system' contains a comma, which a System option cannot; rename the section."
            exit 1
        }
    }

    # What GitHub has now.
    $milestoneList = Invoke-GhJson -Arguments @('api', "repos/$repository/milestones?state=all&per_page=100")
    $existingMilestones = @(@($milestoneList) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_.title })

    $projectList = Invoke-GhJson -Arguments @('project', 'list', '--owner', $owner, '--format', 'json', '--limit', '100')
    $project = $null
    foreach ($candidate in @(Get-PropertyValue $projectList 'projects' @()))
    {
        if ([int]$config.project.number -gt 0)
        {
            if ([int]$candidate.number -eq [int]$config.project.number)
            {
                $project = $candidate
            }
        }
        elseif ([string]$candidate.title -ceq [string]$config.project.title)
        {
            $project = $candidate
        }
    }
    if (([int]$config.project.number -gt 0) -and ($null -eq $project))
    {
        Write-Output "heavyflow: GitHub Project $($config.project.number) of $owner was not found. Check project.owner and project.number, and that gh has the project scope (gh auth refresh -s project)."
        exit 1
    }

    $fields = @()
    $itemCount = -1
    if ($null -ne $project)
    {
        $fields = @(Get-ProjectFieldList -Owner $owner -Number ([string]$project.number))
        $itemCount = [int](Get-PropertyValue (Get-PropertyValue $project 'items') 'totalCount' -1)
    }

    $steps = @(Get-ProjectSetupPlan -Config $config -Systems $systems -Existing ([pscustomobject]@{
                milestones = $existingMilestones
                project = $project
                itemCount = $itemCount
                fields = $fields
            }))

    if ($null -eq $project)
    {
        Write-Output "No Project titled '$($config.project.title)' exists for $owner yet."
    }
    else
    {
        Write-Output "Project $($project.number) of ${owner}: '$($project.title)'."
    }

    if ($DryRun)
    {
        foreach ($step in $steps)
        {
            if ($step.kind -eq 'manual')
            {
                Write-Output "For the developer: $($step.text)"
            }
            else
            {
                Write-Output "Would $($step.text)"
            }
        }
        Write-Output 'Views (table, board, roadmap) are created in the browser; GitHub has no API for them.'
        Write-Output 'Dry run: nothing was changed.'
        exit 0
    }

    $projectNumber = ''
    if ($null -ne $project)
    {
        $projectNumber = [string]$project.number
    }
    foreach ($step in $steps)
    {
        switch ($step.kind)
        {
            'milestone'
            {
                $arguments = @('api', "repos/$repository/milestones", '-f', "title=$($step.name)")
                if ($step.dueOn)
                {
                    $arguments += @('-f', "due_on=$($step.dueOn)T23:59:59Z")
                }
                [void](Invoke-GhText -Arguments $arguments)
                Write-Output "Created milestone '$($step.name)'"
            }
            'project'
            {
                $project = Invoke-GhJson -Arguments @('project', 'create', '--owner', $owner, '--title', $step.title, '--format', 'json')
                $projectNumber = [string]$project.number
                Write-Output "Created Project $projectNumber"
            }
            'link'
            {
                try
                {
                    [void](Invoke-GhText -Arguments @('project', 'link', $projectNumber, '--owner', $owner, '--repo', $repository))
                    Write-Output "Linked the Project to $repository"
                }
                catch
                {
                    # gh reports an error when the link already exists.
                    Write-Output "Link to ${repository}: $($_.Exception.Message)"
                }
            }
            'field'
            {
                $arguments = @('project', 'field-create', $projectNumber, '--owner', $owner, '--name', $step.name, '--data-type', $step.dataType)
                if (@($step.options).Count -gt 0)
                {
                    $arguments += @('--single-select-options', (@($step.options) -join ','))
                }
                [void](Invoke-GhText -Arguments $arguments)
                Write-Output "Added field '$($step.name)'"
            }
            'statusOptions'
            {
                $statusField = $null
                foreach ($field in @(Get-ProjectFieldList -Owner $owner -Number $projectNumber))
                {
                    if ([string]$field.name -eq 'Status')
                    {
                        $statusField = $field
                    }
                }
                if ($null -eq $statusField)
                {
                    Write-Output 'For the developer: the Project has no Status field; add one in its settings.'
                    continue
                }
                $optionText = (@($step.names) | ForEach-Object { '{name: "' + $_.Replace('"', '') + '", color: GRAY, description: ""}' }) -join ', '
                $mutation = 'mutation { updateProjectV2Field(input: {fieldId: "' + $statusField.id + '", singleSelectOptions: [' +
                    $optionText + ']}) { projectV2Field { ... on ProjectV2SingleSelectField { id } } } }'
                # The query contains double quotes, which Windows PowerShell 5.1
                # does not pass intact to native commands, so it goes through a file.
                if (-not (Test-Path -LiteralPath $temporaryFolder))
                {
                    New-Item -ItemType Directory -Path $temporaryFolder | Out-Null
                }
                $queryFile = Join-Path $temporaryFolder 'StatusOptions.graphql'
                Write-Utf8File -Path $queryFile -Text $mutation
                [void](Invoke-GhText -Arguments @('api', 'graphql', '-F', "query=@$queryFile"))
                Write-Output "Set the Status options to: $(@($step.names) -join ', ')"
            }
            'manual'
            {
                Write-Output "For the developer: $($step.text)"
            }
        }
    }

    Write-Output 'Views (table, board, roadmap) are created in the browser; GitHub has no API for them.'
    Write-Output "Project number: $projectNumber"
    exit 0
}
catch
{
    Write-Output "heavyflow: $($_.Exception.Message)"
    exit 1
}
finally
{
    if (Test-Path -LiteralPath $temporaryFolder)
    {
        Remove-Item -LiteralPath $temporaryFolder -Recurse -Force -ErrorAction SilentlyContinue
    }
}
