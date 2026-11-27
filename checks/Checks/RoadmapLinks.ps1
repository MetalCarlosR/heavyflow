# Every item in the project's trackers links to an existing issue with the
# same tracker ID, and the issue's "Depends on:" line and milestone match the
# tracker, since task-start trusts the issue. A tracker that has no Issue
# column yet, because its items have not been turned into issues, is left
# alone. Needs GitHub; reports "skipped" without it. Keep this file ASCII-only.

function Test-RoadmapLinks
{
    param(
        [Parameter(Mandatory = $true)] [string] $Root,
        $Rules = $null,
        [hashtable] $Context = @{}
    )

    $config = Get-CheckConfig $Context
    $items = @(Get-ProjectTrackerItem -Config $config -Root $Root | Where-Object { $_.HasIssueColumn })
    if ($items.Count -eq 0)
    {
        return @()
    }

    $issues = Get-TrackerIssue -Context $Context -Root $Root
    if ($null -eq $issues)
    {
        return @(New-Finding -Check 'RoadmapLinks' -File '' -Line 0 -Message 'skipped: GitHub CLI unavailable or signed out')
    }
    $issueByNumber = @{}
    foreach ($issue in $issues)
    {
        $issueByNumber[[int]$issue.number] = $issue
    }

    $issueById = @{}
    foreach ($item in $items)
    {
        if ($null -ne $item.Issue)
        {
            $issueById[$item.Id] = $item.Issue
        }
    }

    $findings = @()
    foreach ($item in $items)
    {
        if ($null -eq $item.Issue)
        {
            $findings += New-Finding -Check 'RoadmapLinks' -File $item.File -Line $item.Line `
                -Message "$($item.Id) has no issue link"
            continue
        }
        if (-not $issueByNumber.ContainsKey($item.Issue))
        {
            $findings += New-Finding -Check 'RoadmapLinks' -File $item.File -Line $item.Line `
                -Message "$($item.Id) links to issue #$($item.Issue), which does not exist"
            continue
        }
        $issue = $issueByNumber[$item.Issue]
        $title = [string]$issue.title
        if (-not $title.StartsWith("$($item.Id): "))
        {
            $findings += New-Finding -Check 'RoadmapLinks' -File $item.File -Line $item.Line `
                -Message "$($item.Id) links to issue #$($item.Issue), whose title is '$title'"
            continue
        }

        $expectedDepends = @($item.DependsOn | ForEach-Object {
                if ($issueById.ContainsKey($_)) { $issueById[$_] } else { -1 }
            } | Sort-Object)
        $actualDepends = $null
        if ([string](Get-PropertyValue $issue 'body' '') -match '(?m)^Depends on: *(.*?)\s*$')
        {
            $actualDepends = @([regex]::Matches($Matches[1], '#([0-9]+)') | ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object)
        }
        if ($null -eq $actualDepends)
        {
            $findings += New-Finding -Check 'RoadmapLinks' -File $item.File -Line $item.Line `
                -Message "issue #$($item.Issue) for $($item.Id) has no 'Depends on:' line"
        }
        elseif (($expectedDepends -join ',') -ne ($actualDepends -join ','))
        {
            $findings += New-Finding -Check 'RoadmapLinks' -File $item.File -Line $item.Line `
                -Message "$($item.Id) depends on '$($item.DependsOn -join ', ')' in the tracker, but issue #$($item.Issue) depends on '$(($actualDepends | ForEach-Object { '#' + $_ }) -join ', ')'"
        }

        $milestone = [string](Get-PropertyValue (Get-PropertyValue $issue 'milestone') 'title' '')
        if ($milestone -ne $item.Milestone)
        {
            $findings += New-Finding -Check 'RoadmapLinks' -File $item.File -Line $item.Line `
                -Message "$($item.Id) is in milestone '$($item.Milestone)' in the tracker, but issue #$($item.Issue) is in milestone '$milestone'"
        }
    }
    return $findings
}
