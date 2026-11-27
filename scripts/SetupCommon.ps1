# Planning and text helpers for the two setup scripts, which create the
# GitHub Project and the issues of a project's tracker items. Loaded after
# Common.ps1.
#
# The functions here decide and format; they call nothing on GitHub, so tests
# run them on recorded data.
#
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.

Set-StrictMode -Version 2.0

function Get-ProjectSetupPlan
{
    # The steps that bring GitHub in line with the config: milestones, the
    # Project, its link to the repository, its fields, and its Status options.
    # -Existing describes what GitHub has now:
    #   milestones  titles of the repository's milestones
    #   project     the Project as "gh project list" returns it, or $null
    #   itemCount   how many items the Project holds; -1 when unknown
    #   fields      the Project's fields, as "gh project field-list" returns them
    param(
        [Parameter(Mandatory = $true)] $Config,
        [string[]] $Systems = @(),
        [Parameter(Mandatory = $true)] $Existing
    )

    $steps = @()
    $existingMilestones = @(Get-PropertyValue $Existing 'milestones' @())
    foreach ($milestone in @($Config.tracker.milestones))
    {
        $name = [string](Get-PropertyValue $milestone 'name' '')
        if ($name -and ($existingMilestones -cnotcontains $name))
        {
            $dueOn = [string](Get-PropertyValue $milestone 'dueOn' '')
            $text = "create milestone '$name'"
            if ($dueOn)
            {
                $text += ", due $dueOn"
            }
            $steps += [pscustomobject]@{ kind = 'milestone'; text = $text; name = $name; dueOn = $dueOn }
        }
    }

    $project = Get-PropertyValue $Existing 'project'
    $isNewProject = ($null -eq $project)
    if ($isNewProject)
    {
        $steps += [pscustomobject]@{
            kind = 'project'; text = "create Project '$($Config.project.title)' for $($Config.project.owner)"
            title = [string]$Config.project.title
        }
    }
    $steps += [pscustomobject]@{
        kind = 'link'; text = "link the Project to $($Config.repository.owner)/$($Config.repository.name)"
    }

    $fieldByName = @{}
    foreach ($field in @(Get-PropertyValue $Existing 'fields' @()))
    {
        $fieldByName[[string]$field.name] = $field
    }

    $wanted = @(
        [pscustomobject]@{ name = [string]$Config.project.fields.system; dataType = 'SINGLE_SELECT'; options = @($Systems) },
        [pscustomobject]@{ name = [string]$Config.project.fields.trackerId; dataType = 'TEXT'; options = @() },
        [pscustomobject]@{ name = [string]$Config.project.fields.startDate; dataType = 'DATE'; options = @() },
        [pscustomobject]@{ name = [string]$Config.project.fields.targetDate; dataType = 'DATE'; options = @() }
    )
    foreach ($field in $wanted)
    {
        if (-not $fieldByName.ContainsKey($field.name))
        {
            $text = "add field '$($field.name)' ($($field.dataType.ToLowerInvariant().Replace('_', ' ')))"
            if (@($field.options).Count -gt 0)
            {
                $text += " with options: $(@($field.options) -join ', ')"
            }
            $steps += [pscustomobject]@{
                kind = 'field'; text = $text; name = $field.name; dataType = $field.dataType; options = @($field.options)
            }
            continue
        }
        if ($field.dataType -eq 'SINGLE_SELECT')
        {
            $present = @(@(Get-PropertyValue $fieldByName[$field.name] 'options' @()) | ForEach-Object { [string]$_.name })
            $missing = @(@($field.options) | Where-Object { $present -cnotcontains $_ })
            if ($missing.Count -gt 0)
            {
                # Replacing a field's options through the API clears the values
                # already set on items, so adding one is left to the developer.
                $steps += [pscustomobject]@{
                    kind = 'manual'
                    text = "add the option(s) $($missing -join ', ') to the '$($field.name)' field in the Project's settings"
                }
            }
        }
    }

    $statusNames = @(
        [string]$Config.project.statuses.todo, [string]$Config.project.statuses.inProgress,
        [string]$Config.project.statuses.decisionNeeded, [string]$Config.project.statuses.done
    )
    $currentNames = @()
    if ($fieldByName.ContainsKey('Status'))
    {
        $currentNames = @(@(Get-PropertyValue $fieldByName['Status'] 'options' @()) | ForEach-Object { [string]$_.name })
    }
    if (($currentNames -join '|') -cne ($statusNames -join '|'))
    {
        $itemCount = [int](Get-PropertyValue $Existing 'itemCount' -1)
        if ($isNewProject -or ($itemCount -eq 0))
        {
            $steps += [pscustomobject]@{
                kind = 'statusOptions'; text = "set the Status options to: $($statusNames -join ', ')"; names = $statusNames
            }
        }
        else
        {
            $steps += [pscustomobject]@{
                kind = 'manual'
                text = "the Status options are '$($currentNames -join ', ')', not '$($statusNames -join ', ')'; the Project already has items, so change them in its settings, or change project.statuses in the config"
            }
        }
    }
    return $steps
}

function ConvertTo-StatusKey
{
    # The config key of a tracker's Status cell: todo, inProgress,
    # decisionNeeded, or done. $null for a text that is none of them.
    param([string] $TrackerStatus)

    switch ($TrackerStatus.Trim().ToLowerInvariant())
    {
        '' { return 'todo' }
        'not started' { return 'todo' }
        'todo' { return 'todo' }
        'in progress' { return 'inProgress' }
        'decision needed' { return 'decisionNeeded' }
        'done' { return 'done' }
    }
    return $null
}

function Get-TrackerSyncPlan
{
    # What each tracker item needs so that it has an issue on the Project:
    #   action        create (no issue yet), adopt (an issue that existed
    #                 before the tracker becomes the item's issue), link (an
    #                 issue exists but the tracker row has no link to it), or
    #                 none
    #   addToProject       the issue is not on the Project yet
    #   statusKey          the status a new Project item gets
    #   writeDependencies  the issue's "Depends on:" line is still to be
    #                      written: the issue is new, or an earlier run
    #                      stopped before writing it
    #   close              the tracker's Status column says Done and the
    #                      issue is not closed yet
    # -Adoptions maps a tracker ID to the number of an existing issue that
    # is to become that item's issue. The issue keeps its number, its text,
    # and its history; it gets the item's title, milestone, and tracker lines.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [object[]] $TrackerItems = @(),
        [Parameter(Mandatory = $true)] $State,
        [hashtable] $Adoptions = @{}
    )

    $titlePattern = '^(' + [string]$Config.tracker.idPattern + '): '
    $repository = "$($Config.repository.owner)/$($Config.repository.name)"
    $issueById = @{}
    $issueByNumber = @{}
    $ownerOfIssue = @{}
    foreach ($issue in @($State.issues))
    {
        $issueByNumber[[int]$issue.number] = $issue
        if ([string]$issue.title -cmatch $titlePattern)
        {
            $issueById[$Matches[1]] = $issue
            $ownerOfIssue[[int]$issue.number] = $Matches[1]
        }
    }
    $adoptedBy = @{}
    $onProject = @{}
    foreach ($projectItem in @($State.items))
    {
        $content = Get-PropertyValue $projectItem 'content'
        $number = Get-PropertyValue $content 'number'
        $itemRepository = Get-PropertyValue $content 'repository'
        if (($null -ne $number) -and ((-not $itemRepository) -or (([string]$itemRepository).ToLowerInvariant() -eq $repository.ToLowerInvariant())))
        {
            $onProject[[int]$number] = $true
        }
    }
    $knownIds = @{}
    foreach ($item in $TrackerItems)
    {
        $knownIds[$item.Id] = $true
    }

    $plan = @()
    foreach ($item in $TrackerItems)
    {
        $problems = @()
        $statusText = ''
        if ($null -ne $item.Status)
        {
            $statusText = [string]$item.Status
        }
        $statusKey = ConvertTo-StatusKey $statusText
        if ($null -eq $statusKey)
        {
            $problems += "status '$statusText' is not one of: Not started, In progress, Decision needed, Done"
            $statusKey = 'todo'
        }
        foreach ($dependency in @($item.DependsOn))
        {
            if (-not $knownIds.ContainsKey($dependency))
            {
                $problems += "depends on '$dependency', which is not a tracker item"
            }
        }

        $issue = $null
        if ($issueById.ContainsKey($item.Id))
        {
            $issue = $issueById[$item.Id]
        }
        $action = 'none'
        $number = $null
        $url = ''
        $addToProject = $false
        $isOpen = $true
        $pendingDependencies = $false
        $adoptedTitle = ''
        $adoptedBody = ''
        $issueBody = ''
        $issueMilestone = ''
        $adoptNumber = 0
        if ($Adoptions.ContainsKey($item.Id))
        {
            $adoptNumber = [int]$Adoptions[$item.Id]
        }
        if (($adoptNumber -gt 0) -and ($null -ne $issue) -and ([int]$issue.number -ne $adoptNumber))
        {
            $problems += "is to adopt #$adoptNumber, but issue #$($issue.number) is already titled '$($item.Id): ...'"
        }
        if (($adoptNumber -gt 0) -and ($null -eq $issue))
        {
            # An existing issue becomes this item's issue.
            if (-not $issueByNumber.ContainsKey($adoptNumber))
            {
                $problems += "is to adopt #$adoptNumber, which is not an issue of this repository"
                $action = 'create'
                $addToProject = $true
            }
            elseif ($ownerOfIssue.ContainsKey($adoptNumber))
            {
                $problems += "is to adopt #$adoptNumber, which is already the issue of $($ownerOfIssue[$adoptNumber])"
            }
            elseif ($adoptedBy.ContainsKey($adoptNumber))
            {
                $problems += "is to adopt #$adoptNumber, which $($adoptedBy[$adoptNumber]) adopts too"
            }
            else
            {
                $adopted = $issueByNumber[$adoptNumber]
                $adoptedBy[$adoptNumber] = $item.Id
                $action = 'adopt'
                $number = $adoptNumber
                $url = [string](Get-PropertyValue $adopted 'url' '')
                $adoptedTitle = [string]$adopted.title
                $adoptedBody = [string](Get-PropertyValue $adopted 'body' '')
                $isOpen = ([string](Get-PropertyValue $adopted 'state' 'OPEN') -ne 'CLOSED')
                if (-not $isOpen)
                {
                    $statusKey = 'done'
                }
                $addToProject = (-not $onProject.ContainsKey($number))
            }
        }
        elseif ($null -eq $issue)
        {
            $action = 'create'
            $addToProject = $true
        }
        else
        {
            $number = [int]$issue.number
            $url = [string](Get-PropertyValue $issue 'url' '')
            $isOpen = ([string](Get-PropertyValue $issue 'state' 'OPEN') -ne 'CLOSED')
            if (-not $isOpen)
            {
                $statusKey = 'done'
            }
            if ($null -eq $item.Issue)
            {
                $action = 'link'
            }
            elseif ([int]$item.Issue -ne $number)
            {
                $problems += "the tracker links #$($item.Issue), but the issue titled '$($item.Id): ...' is #$number"
            }
            $addToProject = (-not $onProject.ContainsKey($number))
            # An earlier run that stopped part-way leaves this placeholder.
            $issueBody = [string](Get-PropertyValue $issue 'body' '')
            $issueMilestone = [string](Get-PropertyValue (Get-PropertyValue $issue 'milestone') 'title' '')
            $pendingDependencies = ($issueBody -match '(?m)^Depends on: pending\s*$')
        }

        $plan += [pscustomobject]@{
            id = [string]$item.Id
            title = [string]$item.Title
            system = [string]$item.Section
            milestone = [string]$item.Milestone
            file = [string]$item.File
            action = $action
            issueNumber = $number
            issueUrl = $url
            addToProject = $addToProject
            statusKey = $statusKey
            writeDependencies = (($action -eq 'create') -or ($action -eq 'adopt') -or $pendingDependencies)
            adoptedTitle = $adoptedTitle
            adoptedBody = $adoptedBody
            issueOpen = $isOpen
            issueBody = $issueBody
            issueMilestone = $issueMilestone
            close = (($null -ne $item.Status) -and ($statusKey -eq 'done') -and $isOpen)
            dependsOn = @($item.DependsOn)
            reference = [string]$item.Reference
            problems = @($problems)
        }
    }
    return $plan
}

function ConvertTo-AbsoluteLink
{
    # Turns the relative Markdown links of a tracker cell into links to the
    # file on GitHub, so they still work inside an issue.
    param(
        [string] $Markdown,
        [Parameter(Mandatory = $true)] [string] $Repository,
        [string] $Branch = 'main',
        # Repository-relative folder of the document the links are written in.
        [string] $Folder = ''
    )

    $pattern = '\]\(([^)\s]+)\)'
    $evaluator = [System.Text.RegularExpressions.MatchEvaluator] {
        param($match)

        $target = $match.Groups[1].Value
        if ($target -match '^([a-zA-Z][a-zA-Z0-9+.-]*:|#)')
        {
            return $match.Value
        }
        $path = $target
        $anchor = ''
        $hashIndex = $target.IndexOf('#')
        if ($hashIndex -ge 0)
        {
            $path = $target.Substring(0, $hashIndex)
            $anchor = $target.Substring($hashIndex)
        }
        $parts = New-Object System.Collections.ArrayList
        foreach ($part in ($Folder + '/' + $path).Split('/'))
        {
            if ($part -eq '..')
            {
                if ($parts.Count -gt 0)
                {
                    $parts.RemoveAt($parts.Count - 1)
                }
            }
            elseif ($part -and ($part -ne '.'))
            {
                [void]$parts.Add($part)
            }
        }
        return "](https://github.com/$Repository/blob/$Branch/$($parts -join '/')$anchor)"
    }
    return [regex]::Replace($Markdown, $pattern, $evaluator)
}

function Get-IssueBody
{
    # The body of a tracker item's issue. task-start and the roadmap check
    # read its "Depends on:" line, so its form must not change.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [Parameter(Mandatory = $true)] $PlanItem,
        # "#1, #2", "none", or "pending" while the issues are being created.
        [Parameter(Mandatory = $true)] [string] $DependsOnText
    )

    $repository = "$($Config.repository.owner)/$($Config.repository.name)"
    $branch = [string]$Config.repository.baseBranch
    $folder = ''
    if ($PlanItem.file.Contains('/'))
    {
        $folder = $PlanItem.file.Substring(0, $PlanItem.file.LastIndexOf('/'))
    }
    $lines = @(
        "Tracker ID: $($PlanItem.id)",
        "Milestone: $($PlanItem.milestone)",
        "System: $($PlanItem.system)",
        "Depends on: $DependsOnText"
    )
    if ($PlanItem.reference)
    {
        $lines += "Reference: $(ConvertTo-AbsoluteLink -Markdown $PlanItem.reference -Repository $repository -Branch $branch -Folder $folder)"
    }
    $lines += ''
    $lines += "From the [tracker](https://github.com/$repository/blob/$branch/$($PlanItem.file))."
    return ($lines -join "`n")
}

function Get-IssueRefresh
{
    # What an existing issue needs so that it matches its tracker row again,
    # after the row's milestone, dependencies, or reference changed. Returns
    # $null when nothing differs, and otherwise:
    #   body          the issue's new body: the tracker lines as they should
    #                 be, followed by whatever text came after them
    #   setMilestone  the milestone to set, or '' to leave it
    #   changed       what differs, as words for the developer
    # Only a body that starts with the tracker lines this plugin writes is
    # touched, and only an open issue: a closed one is finished work.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [Parameter(Mandatory = $true)] $PlanItem,
        # "#1, #2" or "none"; '' when a dependency has no issue number yet.
        [string] $DependsOnText = ''
    )

    if ((-not $PlanItem.issueOpen) -or ($null -eq $PlanItem.issueNumber))
    {
        return $null
    }
    $current = ([string]$PlanItem.issueBody).Replace("`r`n", "`n")
    if (-not $current.StartsWith("Tracker ID: $($PlanItem.id)`n"))
    {
        return $null
    }

    $dependsForBody = $DependsOnText
    if (-not $dependsForBody)
    {
        $dependsForBody = 'pending'
    }
    $expected = Get-IssueBody -Config $Config -PlanItem $PlanItem -DependsOnText $dependsForBody

    # The tracker lines end with the line that links the tracker.
    $currentLines = @($current -split "`n")
    $blockEnd = -1
    for ($index = 0; $index -lt $currentLines.Count; $index++)
    {
        if ($currentLines[$index].StartsWith('From the [tracker]('))
        {
            $blockEnd = $index
            break
        }
    }
    if ($blockEnd -lt 0)
    {
        return $null
    }
    $rest = ''
    if (($blockEnd + 1) -lt $currentLines.Count)
    {
        $rest = "`n" + (@($currentLines[($blockEnd + 1)..($currentLines.Count - 1)]) -join "`n")
    }

    $changed = @()
    $words = [ordered]@{
        'Milestone: ' = 'milestone line'; 'System: ' = 'system'; 'Depends on: ' = 'dependencies'
        'Reference: ' = 'reference'; 'From the [tracker](' = 'tracker link'
    }
    $expectedLines = @($expected -split "`n")
    foreach ($prefix in $words.Keys)
    {
        $was = @($currentLines[0..$blockEnd] | Where-Object { $_.StartsWith($prefix) }) -join "`n"
        $now = @($expectedLines | Where-Object { $_.StartsWith($prefix) }) -join "`n"
        if ($was -cne $now)
        {
            $changed += $words[$prefix]
        }
    }

    $setMilestone = ''
    if ($PlanItem.milestone -and ([string]$PlanItem.issueMilestone -cne [string]$PlanItem.milestone))
    {
        $setMilestone = [string]$PlanItem.milestone
        $changed += 'milestone'
    }
    if ($changed.Count -eq 0)
    {
        return $null
    }
    return [pscustomobject]@{
        body = $expected + $rest
        setMilestone = $setMilestone
        changed = @($changed)
    }
}

function Join-MarkdownRow
{
    param([string[]] $Cells)

    $parts = @()
    foreach ($cell in $Cells)
    {
        if ($cell)
        {
            $parts += " $cell "
        }
        else
        {
            $parts += ' '
        }
    }
    return '|' + ($parts -join '|') + '|'
}

function Update-TrackerIssueLink
{
    # Writes issue links into a tracker's text. -Links maps a tracker ID to an
    # object with number and url. A table with an Issue column gets its empty
    # cells filled. A table that still has a Status column, from before its
    # items were issues, has that column turned into the Issue column, once
    # every item of the table has a link. Returns the new text, how many rows
    # changed, and warnings about tables left alone.
    param(
        [Parameter(Mandatory = $true)] [string] $Text,
        [Parameter(Mandatory = $true)] [hashtable] $Links,
        [string] $IdPattern = '[A-Z][0-9]+'
    )

    $lines = @($Text.Replace("`r", '') -split "`n")
    $rowPattern = '^\|\s*(' + $IdPattern + ')\s*\|'

    $tables = @()
    $current = $null
    for ($index = 0; $index -lt $lines.Count; $index++)
    {
        $line = $lines[$index]
        if ($line -match '^\|\s*ID\s*\|')
        {
            $current = @{ Header = $index; Columns = (Split-MarkdownRow $line); Rows = @() }
            $tables += $current
        }
        elseif ($line -notmatch '^\|')
        {
            $current = $null
        }
        elseif (($null -ne $current) -and ($line -cmatch $rowPattern))
        {
            $current.Rows += @{ Index = $index; Id = $Matches[1] }
        }
    }

    $changed = 0
    $warnings = @()
    foreach ($table in $tables)
    {
        $columns = [string[]]$table.Columns
        $issueIndex = [array]::IndexOf($columns, 'Issue')
        $statusIndex = [array]::IndexOf($columns, 'Status')
        $rows = @($table.Rows)
        if ($issueIndex -ge 0)
        {
            foreach ($row in $rows)
            {
                $cells = [string[]](Split-MarkdownRow $lines[$row.Index])
                if (($cells.Length -ne $columns.Length) -or $cells[$issueIndex] -or (-not $Links.ContainsKey($row.Id)))
                {
                    continue
                }
                $link = $Links[$row.Id]
                $cells[$issueIndex] = "[#$($link.number)]($($link.url))"
                $lines[$row.Index] = Join-MarkdownRow $cells
                $changed++
            }
        }
        elseif ($statusIndex -ge 0)
        {
            $unlinked = @($rows | Where-Object { -not $Links.ContainsKey($_.Id) } | ForEach-Object { $_.Id })
            if ($unlinked.Count -gt 0)
            {
                $warnings += "the table at line $($table.Header + 1) keeps its Status column: $($unlinked -join ', ') has no issue yet"
                continue
            }
            $columns[$statusIndex] = 'Issue'
            $lines[$table.Header] = Join-MarkdownRow $columns
            foreach ($row in $rows)
            {
                $cells = [string[]](Split-MarkdownRow $lines[$row.Index])
                if ($cells.Length -ne $columns.Length)
                {
                    $warnings += "the row at line $($row.Index + 1) has $($cells.Length) cells instead of $($columns.Length) and was left alone"
                    continue
                }
                $link = $Links[$row.Id]
                $cells[$statusIndex] = "[#$($link.number)]($($link.url))"
                $lines[$row.Index] = Join-MarkdownRow $cells
                $changed++
            }
        }
        elseif ($rows.Count -gt 0)
        {
            $warnings += "the table at line $($table.Header + 1) has neither an Issue nor a Status column and was left alone"
        }
    }

    return [pscustomobject]@{
        Text = ($lines -join "`n")
        Changed = $changed
        Warnings = @($warnings)
    }
}
