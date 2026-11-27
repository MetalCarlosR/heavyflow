<#
.SYNOPSIS
Gives every tracker item an issue on the GitHub Project, and writes the issue
links into the trackers.

.DESCRIPTION
For each row of the project's trackers:

  - an item with no issue gets one, titled "<ID>: <item>", in its milestone,
    with a body that names its tracker ID, system, dependencies, and
    reference;
  - an issue that is not on the Project is added to it, with its Status,
    System, and Tracker ID fields set;
  - an item whose tracker says Done gets its new issue closed;
  - an open issue whose tracker row changed its milestone, dependencies, or
    reference gets its tracker lines and milestone brought up to date; text
    below those lines stays;
  - the tracker row gets the link to its issue. A table that still has a
    Status column, from before its items were issues, has that column turned
    into the Issue column.

Rows that already link an issue on the Project are left alone, so the script
does the first conversion and, run again later, picks up rows added since.

An issue that existed before the tracker can become an item's issue instead
of a new one being created. Name those in a JSON file:

    -AdoptFile <file>

    [
      { "id": "A3", "issue": 12 },
      { "id": "B1", "issue": 27 }
    ]

The adopted issue keeps its number, its comments, and its text. It gets the
item's title, "<ID>: <item>", and its milestone, and the tracker lines are
put above its text.

  -DryRun   print what would be done and change nothing

THIS SCRIPT WRITES TO GITHUB AND TO THE TRACKER DOCUMENTS. Run it with -DryRun
first and show the output to the developer; run it for real only after they
agree. Run the TrackerIntegrity check before it: a dependency on a missing
item stops it.

The Project and its fields must exist; Initialize-GitHubProject.ps1 creates
them. Requires the GitHub CLI, signed in with the project scope:
    gh auth refresh -s project

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $AdoptFile = '',
    [switch] $DryRun,
    [string] $Root = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'SetupCommon.ps1')
Set-Utf8Console

$temporaryFolder = Join-Path ([System.IO.Path]::GetTempPath()) ('HeavyflowSync' + [guid]::NewGuid().ToString('N'))

function New-TemporaryTextFile
{
    param([string] $Text)

    if (-not (Test-Path -LiteralPath $temporaryFolder))
    {
        New-Item -ItemType Directory -Path $temporaryFolder | Out-Null
    }
    $path = Join-Path $temporaryFolder ([guid]::NewGuid().ToString('N') + '.txt')
    Write-Utf8File -Path $path -Text $Text
    return $path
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

    $repository = "$($config.repository.owner)/$($config.repository.name)"
    $owner = [string]$config.project.owner
    $projectNumber = [string]$config.project.number
    $trackerItems = @(Get-ProjectTrackerItem -Config $config -Root $Root)
    if ($trackerItems.Count -eq 0)
    {
        Write-Output 'heavyflow: the trackers hold no items.'
        exit 1
    }

    # The existing issues to adopt, by tracker ID.
    $adoptions = @{}
    $planProblems = @()
    if ($AdoptFile)
    {
        if (-not (Test-Path -LiteralPath $AdoptFile -PathType Leaf))
        {
            Write-Output "heavyflow: the adopt file '$AdoptFile' does not exist."
            exit 1
        }
        try
        {
            # Windows PowerShell 5.1 passes a JSON array on as one object, so
            # it is stored first and only then made a list.
            $parsed = [System.IO.File]::ReadAllText($AdoptFile) | ConvertFrom-Json
            $requests = @($parsed)
        }
        catch
        {
            Write-Output "heavyflow: the adopt file is not valid JSON: $($_.Exception.Message)"
            exit 1
        }
        $knownIds = @($trackerItems | ForEach-Object { $_.Id })
        foreach ($request in $requests)
        {
            $id = [string](Get-PropertyValue $request 'id' '')
            $number = 0
            if ((-not $id) -or (-not [int]::TryParse([string](Get-PropertyValue $request 'issue' ''), [ref]$number)) -or ($number -le 0))
            {
                $planProblems += 'the adopt file: every entry needs an id and an issue number'
            }
            elseif ($knownIds -cnotcontains $id)
            {
                $planProblems += "the adopt file: '$id' is not a tracker item"
            }
            elseif ($adoptions.ContainsKey($id))
            {
                $planProblems += "the adopt file: '$id' is listed twice"
            }
            else
            {
                $adoptions[$id] = $number
            }
        }
    }

    $state = Get-GitHubState -Config $config -Location $Root
    $plan = @(Get-TrackerSyncPlan -Config $config -TrackerItems $trackerItems -State $state -Adoptions $adoptions)

    foreach ($entry in $plan)
    {
        foreach ($problem in @($entry.problems))
        {
            $planProblems += "$($entry.id): $problem"
        }
    }
    if ($planProblems.Count -gt 0)
    {
        foreach ($problem in $planProblems)
        {
            Write-Output "heavyflow: $problem"
        }
        # Say which of the two inputs has to be corrected.
        $aboutAdoption = @($planProblems | Where-Object { $_ -match '(the adopt file:|is to adopt #)' })
        $toFix = 'the tracker'
        if ($aboutAdoption.Count -eq $planProblems.Count)
        {
            $toFix = 'the adopt file'
        }
        elseif ($aboutAdoption.Count -gt 0)
        {
            $toFix = 'the tracker and the adopt file'
        }
        Write-Output "Nothing was changed. Fix $toFix and run again."
        exit 1
    }

    # Existing issues whose tracker row changed since they were written.
    $numberById = @{}
    foreach ($entry in $plan)
    {
        if ($null -ne $entry.issueNumber)
        {
            $numberById[$entry.id] = [int]$entry.issueNumber
        }
    }
    $refreshById = @{}
    foreach ($entry in @($plan | Where-Object { (@('none', 'link') -contains $_.action) -and (-not $_.writeDependencies) }))
    {
        $dependsText = 'none'
        $numbers = @()
        foreach ($dependency in @($entry.dependsOn))
        {
            if ($numberById.ContainsKey($dependency))
            {
                $numbers += '#' + $numberById[$dependency]
            }
            else
            {
                # The dependency gets its issue in this run.
                $dependsText = ''
            }
        }
        if (($dependsText -ne '') -and ($numbers.Count -gt 0))
        {
            $dependsText = $numbers -join ', '
        }
        $refresh = Get-IssueRefresh -Config $config -PlanItem $entry -DependsOnText $dependsText
        if ($null -ne $refresh)
        {
            $refreshById[$entry.id] = $refresh
        }
    }

    $toCreate = @($plan | Where-Object { $_.action -eq 'create' })
    $toAdopt = @($plan | Where-Object { $_.action -eq 'adopt' })
    $toLink = @($plan | Where-Object { $_.action -eq 'link' })
    $toAdd = @($plan | Where-Object { $_.addToProject })
    $unchanged = @($plan | Where-Object { ($_.action -eq 'none') -and (-not $_.addToProject) })

    if ($DryRun)
    {
        foreach ($entry in $plan)
        {
            $statusName = [string]$config.project.statuses.($entry.statusKey)
            $depends = 'none'
            if (@($entry.dependsOn).Count -gt 0)
            {
                $depends = @($entry.dependsOn) -join ', '
            }
            if ($entry.action -eq 'create')
            {
                $closing = ''
                if ($entry.close)
                {
                    $closing = ', then close it'
                }
                Write-Output ("Would create issue '{0}: {1}' [{2}, {3}, {4}; depends on {5}]{6}" -f
                    $entry.id, $entry.title, $entry.milestone, $entry.system, $statusName, $depends, $closing)
            }
            elseif ($entry.action -eq 'adopt')
            {
                Write-Output ("Would adopt issue #{0} '{1}' as '{2}: {3}' [{4}, {5}, {6}; depends on {7}]" -f
                    $entry.issueNumber, $entry.adoptedTitle, $entry.id, $entry.title, $entry.milestone, $entry.system, $statusName, $depends)
            }
            elseif ($entry.action -eq 'link')
            {
                Write-Output "Would link $($entry.id) to its existing issue #$($entry.issueNumber) in the tracker"
            }
            if ($entry.addToProject -and ($entry.action -ne 'create'))
            {
                Write-Output "Would add issue #$($entry.issueNumber) ($($entry.id)) to Project $projectNumber as '$statusName'"
            }
            if ($entry.close -and ($entry.action -ne 'create'))
            {
                Write-Output "Would close issue #$($entry.issueNumber) ($($entry.id)), which the tracker marks as done"
            }
            if ($refreshById.ContainsKey($entry.id))
            {
                Write-Output "Would update issue #$($entry.issueNumber) ($($entry.id)) to match its tracker row: $($refreshById[$entry.id].changed -join ', ')"
            }
        }
        if ($refreshById.Count -gt 0)
        {
            Write-Output "$($refreshById.Count) issue(s) to update."
        }
        if ($toAdopt.Count -gt 0)
        {
            Write-Output "$($toAdopt.Count) existing issue(s) to adopt."
        }
        Write-Output "$($toCreate.Count) issue(s) to create, $($toLink.Count) to link, $($toAdd.Count) to add to Project $projectNumber, $($unchanged.Count) item(s) already in place."
        Write-Output 'Dry run: nothing was changed.'
        exit 0
    }

    # The Project's fields and options.
    $fieldByName = @{}
    foreach ($field in @($state.fields))
    {
        $fieldByName[[string]$field.name] = $field
    }
    $systemFieldName = [string]$config.project.fields.system
    $trackerIdFieldName = [string]$config.project.fields.trackerId
    foreach ($name in @('Status', $systemFieldName, $trackerIdFieldName))
    {
        if (-not $fieldByName.ContainsKey($name))
        {
            Write-Output "heavyflow: Project $projectNumber has no '$name' field. Run Initialize-GitHubProject.ps1 first."
            exit 1
        }
    }
    $projectId = [string](Get-PropertyValue $state.project 'id' '')

    function Get-OptionId
    {
        param([string] $FieldName, [string] $OptionName)

        foreach ($option in @(Get-PropertyValue $fieldByName[$FieldName] 'options' @()))
        {
            if ([string]$option.name -ceq $OptionName)
            {
                return [string]$option.id
            }
        }
        return ''
    }

    # 1. Create the missing issues. Their dependencies are written in step 2,
    #    once every issue has a number.
    $links = @{}
    foreach ($entry in $plan)
    {
        if ($null -ne $entry.issueNumber)
        {
            $links[$entry.id] = [pscustomobject]@{ number = [int]$entry.issueNumber; url = [string]$entry.issueUrl }
        }
    }
    foreach ($entry in $toCreate)
    {
        $bodyFile = New-TemporaryTextFile (Get-IssueBody -Config $config -PlanItem $entry -DependsOnText 'pending')
        $arguments = @('issue', 'create', '--repo', $repository, '--title', "$($entry.id): $($entry.title)", '--body-file', $bodyFile)
        if ($entry.milestone)
        {
            $arguments += @('--milestone', $entry.milestone)
        }
        $url = (Invoke-GhText -Arguments $arguments).Trim() -split "`n" | Select-Object -Last 1
        $number = [int]($url.Trim() -replace '^.*/', '')
        $links[$entry.id] = [pscustomobject]@{ number = $number; url = $url.Trim() }
        Write-Output "Created #$number $($entry.id): $($entry.title)"
    }

    # 2. Dependencies of the new issues, and of issues an earlier run that
    #    stopped part-way left without them. An adopted issue gets its title,
    #    milestone, and tracker lines in the same single edit, so a run that
    #    stops never leaves it half adopted.
    foreach ($entry in @($plan | Where-Object { $_.writeDependencies }))
    {
        $dependsText = 'none'
        if (@($entry.dependsOn).Count -gt 0)
        {
            $dependsText = (@($entry.dependsOn | ForEach-Object { '#' + $links[$_].number })) -join ', '
        }
        $body = Get-IssueBody -Config $config -PlanItem $entry -DependsOnText $dependsText
        $arguments = @('issue', 'edit', [string]$links[$entry.id].number, '--repo', $repository)
        if ($entry.action -eq 'adopt')
        {
            if ($entry.adoptedBody.Trim())
            {
                $body = $body + "`n`n---`n`n" + $entry.adoptedBody.Replace("`r`n", "`n").Trim()
            }
            $arguments += @('--title', "$($entry.id): $($entry.title)")
            if ($entry.milestone)
            {
                $arguments += @('--milestone', $entry.milestone)
            }
        }
        $arguments += @('--body-file', (New-TemporaryTextFile $body))
        [void](Invoke-GhText -Arguments $arguments)
        if ($entry.action -eq 'adopt')
        {
            Write-Output "Adopted #$($links[$entry.id].number) '$($entry.adoptedTitle)' as $($entry.id): $($entry.title)"
        }
    }

    # 2b. Existing issues whose tracker row changed. A dependency that got
    #     its issue in this run has its number only now.
    foreach ($entry in @($plan | Where-Object { $refreshById.ContainsKey($_.id) }))
    {
        $dependsText = 'none'
        if (@($entry.dependsOn).Count -gt 0)
        {
            $dependsText = (@($entry.dependsOn | ForEach-Object { '#' + $links[$_].number })) -join ', '
        }
        $refresh = Get-IssueRefresh -Config $config -PlanItem $entry -DependsOnText $dependsText
        if ($null -eq $refresh)
        {
            continue
        }
        $arguments = @('issue', 'edit', [string]$entry.issueNumber, '--repo', $repository, '--body-file', (New-TemporaryTextFile $refresh.body))
        if ($refresh.setMilestone)
        {
            $arguments += @('--milestone', $refresh.setMilestone)
        }
        [void](Invoke-GhText -Arguments $arguments)
        Write-Output "Updated #$($entry.issueNumber) $($entry.id) to match its tracker row: $($refresh.changed -join ', ')"
    }

    # 3. Project items and their fields.
    foreach ($entry in $toAdd)
    {
        $link = $links[$entry.id]
        $added = Invoke-GhJson -Arguments @('project', 'item-add', $projectNumber, '--owner', $owner, '--url', $link.url, '--format', 'json')
        $itemId = [string]$added.id
        $statusName = [string]$config.project.statuses.($entry.statusKey)
        $edits = @()
        $statusOption = Get-OptionId 'Status' $statusName
        if ($statusOption)
        {
            $edits += , @('--field-id', [string]$fieldByName['Status'].id, '--single-select-option-id', $statusOption)
        }
        else
        {
            Write-Output "For the developer: the Status field has no option '$statusName'; #$($link.number) was added without a status."
        }
        $systemOption = Get-OptionId $systemFieldName $entry.system
        if ($systemOption)
        {
            $edits += , @('--field-id', [string]$fieldByName[$systemFieldName].id, '--single-select-option-id', $systemOption)
        }
        else
        {
            Write-Output "For the developer: the '$systemFieldName' field has no option '$($entry.system)'; add it in the Project's settings and set it on #$($link.number)."
        }
        $edits += , @('--field-id', [string]$fieldByName[$trackerIdFieldName].id, '--text', $entry.id)
        foreach ($edit in $edits)
        {
            [void](Invoke-GhText -Arguments (@('project', 'item-edit', '--id', $itemId, '--project-id', $projectId) + $edit))
        }
        Write-Output "Added #$($link.number) $($entry.id) to Project $projectNumber as '$statusName'"
    }

    # 4. Items the tracker already marks as done.
    foreach ($entry in @($plan | Where-Object { $_.close }))
    {
        [void](Invoke-GhText -Arguments @('issue', 'close', [string]$links[$entry.id].number, '--repo', $repository, '--reason', 'completed'))
        Write-Output "Closed #$($links[$entry.id].number) $($entry.id), which the tracker marks as done"
    }

    # 5. The links in the tracker documents.
    foreach ($file in @($config.tracker.files))
    {
        $path = Join-Path $Root $file
        $result = Update-TrackerIssueLink -Text ([System.IO.File]::ReadAllText($path)) -Links $links -IdPattern ([string]$config.tracker.idPattern)
        foreach ($warning in @($result.Warnings))
        {
            Write-Output "For the developer: ${file}: $warning"
        }
        if ($result.Changed -gt 0)
        {
            Write-Utf8File -Path $path -Text $result.Text
            Write-Output "Wrote $($result.Changed) issue link(s) into $file"
        }
    }

    if ($toAdopt.Count -gt 0)
    {
        Write-Output "$($toAdopt.Count) existing issue(s) adopted."
    }
    if ($refreshById.Count -gt 0)
    {
        Write-Output "$($refreshById.Count) issue(s) updated."
    }
    Write-Output "$($toCreate.Count) issue(s) created, $($toLink.Count) linked, $($toAdd.Count) added to Project $projectNumber, $($unchanged.Count) item(s) were already in place."
    exit 0
}
catch
{
    Write-Output "heavyflow: $($_.Exception.Message)"
    Write-Output 'The run stopped part-way. It is safe to run again: items that already have an issue are not created twice.'
    exit 1
}
finally
{
    if (Test-Path -LiteralPath $temporaryFolder)
    {
        Remove-Item -LiteralPath $temporaryFolder -Recurse -Force -ErrorAction SilentlyContinue
    }
}
