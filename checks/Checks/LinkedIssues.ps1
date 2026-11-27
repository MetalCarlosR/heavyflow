# On a branch named <developer>/<ID>-..., the pull request title starts with
# "<ID>: " and its body closes, or marks as partial, that item's issue. Every
# other issue it closes, with any of GitHub's closing keywords, or marks as
# partial must be a tracker item. A branch whose ID is written in the wrong
# letter case, such as dev/a1-first-item, is reported when that item exists.
# Runs only when a branch is given, as in the pull request workflow. Keep
# this file ASCII-only.

function Test-LinkedIssues
{
    param(
        [Parameter(Mandatory = $true)] [string] $Root,
        $Rules = $null,
        [hashtable] $Context = @{}
    )

    $config = Get-CheckConfig $Context
    $idPattern = [string]$config.tracker.idPattern
    $branchPattern = '^[a-z0-9-]+/(' + $idPattern + ')-'
    $titlePattern = '^(' + $idPattern + '): '

    $branch = ''
    if ($Context.ContainsKey('Branch'))
    {
        $branch = [string]$Context['Branch']
    }
    $isTrackerBranch = ($branch -cmatch $branchPattern)
    $trackerId = ''
    if ($isTrackerBranch)
    {
        $trackerId = $Matches[1]
    }
    # The same pattern without regard to case finds an ID typed in the wrong case.
    $miscasedBranch = (-not $isTrackerBranch) -and ($branch -match $branchPattern)
    $miscasedId = ''
    if ($miscasedBranch)
    {
        $miscasedId = $Matches[1]
    }
    if ((-not $isTrackerBranch) -and (-not $miscasedBranch))
    {
        return @()
    }

    # The title needs no GitHub data, so it is checked even without gh.
    $findings = @()
    if ($isTrackerBranch)
    {
        $title = ''
        if ($Context.ContainsKey('PullRequestTitle'))
        {
            $title = [string]$Context['PullRequestTitle']
        }
        if (-not $title.StartsWith("${trackerId}: "))
        {
            $findings += New-Finding -Check 'LinkedIssues' -File '' -Line 0 `
                -Message "pull request title must start with '${trackerId}: ' for branch $branch"
        }
    }

    $issues = Get-TrackerIssue -Context $Context -Root $Root
    if ($null -eq $issues)
    {
        if ($isTrackerBranch)
        {
            $findings += New-Finding -Check 'LinkedIssues' -File '' -Line 0 -Message 'skipped: GitHub CLI unavailable or signed out'
        }
        return $findings
    }
    $titles = @{}
    $issueById = @{}
    foreach ($issue in $issues)
    {
        $titles[[int]$issue.number] = [string]$issue.title
        if ([string]$issue.title -cmatch $titlePattern)
        {
            $issueById[$Matches[1]] = [int]$issue.number
        }
    }

    if ($miscasedBranch)
    {
        foreach ($existingId in @($issueById.Keys))
        {
            if ($existingId -ieq $miscasedId)
            {
                return @(New-Finding -Check 'LinkedIssues' -File '' -Line 0 `
                        -Message "branch $branch names tracker item $existingId in the wrong letter case; use <developer>/$existingId-<description>")
            }
        }
        return @()
    }

    $body = ''
    if ($Context.ContainsKey('PullRequestBody'))
    {
        $body = [string]$Context['PullRequestBody']
    }

    # The issues the pull request closes: references in the body with GitHub's
    # closing keywords (close, closes, closed, fix, fixes, fixed, resolve,
    # resolves, resolved, optionally followed by a colon), written as #n,
    # owner/repository#n, or an issue URL; plus GitHub's own list when the pull
    # request workflow passes it, in case the body uses a form not read here.
    $closingPattern = '(?i)\b(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved):?\s+' +
        '(?:https://github\.com/[\w.-]+/[\w.-]+/issues/|[\w.-]+/[\w.-]+#|#)([0-9]+)'
    $closed = @([regex]::Matches($body, $closingPattern) | ForEach-Object { [int]$_.Groups[2].Value })
    if ($Context.ContainsKey('ClosingIssues') -and ($null -ne $Context['ClosingIssues']))
    {
        $closed = @(@($closed) + @($Context['ClosingIssues'] | ForEach-Object { [int]$_ }))
    }
    $closed = @($closed | Select-Object -Unique)
    $partial = @([regex]::Matches($body, '(?i)\bpartial:\s*#([0-9]+)') | ForEach-Object { [int]$_.Groups[1].Value })

    if (-not $issueById.ContainsKey($trackerId))
    {
        $findings += New-Finding -Check 'LinkedIssues' -File '' -Line 0 -Message "no issue titled '${trackerId}: ...' exists"
    }
    else
    {
        $number = $issueById[$trackerId]
        if (($closed -notcontains $number) -and ($partial -notcontains $number))
        {
            $findings += New-Finding -Check 'LinkedIssues' -File '' -Line 0 `
                -Message "pull request body must contain 'Closes #$number' or 'Partial: #$number' for $trackerId"
        }
    }

    foreach ($number in @($closed) + @($partial))
    {
        if (-not $titles.ContainsKey($number))
        {
            $findings += New-Finding -Check 'LinkedIssues' -File '' -Line 0 -Message "refers to #$number, which does not exist"
        }
        elseif ($titles[$number] -cnotmatch $titlePattern)
        {
            $findings += New-Finding -Check 'LinkedIssues' -File '' -Line 0 `
                -Message "closes or marks #$number, which is not a tracker item ('$($titles[$number])')"
        }
    }
    return $findings
}
