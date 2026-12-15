<#
.SYNOPSIS
A stand-in for the GitHub CLI, for running the heavyflow skills and scripts
end to end without GitHub.

.DESCRIPTION
Answers the gh commands the plugin uses from one JSON state file, and writes
the changes those commands make back into it. Nothing reaches GitHub.

  HEAVYFLOW_FAKE_GH_STATE   path of the state file (required)

Every call is appended to "<state file>.log", one line per call, so a run can
be checked afterwards. A command this script does not know fails with exit
code 1 and a message that starts with "fake gh:", rather than pretending.

Build-FakeGh.ps1 compiles a gh.exe that starts this script, so that both
PowerShell and Git Bash find it as "gh" when its folder is first on PATH.

The state file holds: repository, viewer, collaborators, milestones,
settings, issues, pullRequests, project, items, and fields, in the shapes the
real CLI prints. New-ScratchProject.ps1 writes a starting state. An optional
"access" object limits what the viewer may do: repositoryRead,
repositoryPush, projectScope, projectRead, and projectUpdate, each true
unless set to false.

--json prints whole objects, whatever fields are asked for. --jq knows only
the few expressions the plugin uses.

Runs on Windows PowerShell 5.1. Keep this file ASCII-only.
#>
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
try
{
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
}
catch
{
}

$utf8 = New-Object System.Text.UTF8Encoding($false)
$arguments = @($args | ForEach-Object { [string]$_ })

function Stop-Fake
{
    param([string] $Message)

    [Console]::Error.WriteLine("fake gh: $Message")
    exit 1
}

$statePath = $env:HEAVYFLOW_FAKE_GH_STATE
if ((-not $statePath) -or (-not (Test-Path -LiteralPath $statePath -PathType Leaf)))
{
    Stop-Fake 'HEAVYFLOW_FAKE_GH_STATE does not name a state file'
}
[System.IO.File]::AppendAllText("$statePath.log", ((Get-Date).ToString('HH:mm:ss') + ' gh ' + ($arguments -join ' ') + "`n"), $utf8)
$state = [System.IO.File]::ReadAllText($statePath) | ConvertFrom-Json

function Save-State
{
    [System.IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $state -Depth 30), $utf8)
}

function Write-Json
{
    param($Value)

    Write-Output (ConvertTo-Json -InputObject $Value -Depth 30)
}

function Get-Value
{
    param($Object, [string] $Name, $Default = $null)

    if (($null -eq $Object) -or ($null -eq $Object.PSObject.Properties[$Name]) -or ($null -eq $Object.$Name))
    {
        return $Default
    }
    return $Object.$Name
}

function Set-Value
{
    param($Object, [string] $Name, $Value)

    if ($null -eq $Object.PSObject.Properties[$Name])
    {
        Add-Member -InputObject $Object -MemberType NoteProperty -Name $Name -Value $Value
    }
    else
    {
        $Object.$Name = $Value
    }
}

# Split the arguments into options with their values, flags, and the rest.
$valueOptions = @('--json', '--jq', '--state', '--limit', '--search', '--repo', '--title', '--body-file', '--body', '--base',
    '--head', '--milestone', '--add-assignee', '--add-reviewer', '--owner', '--format', '--id', '--project-id', '--field-id',
    '--single-select-option-id', '--text', '--date', '--url', '--name', '--data-type', '--single-select-options', '--reason',
    '--subject', '--match-head-commit', '-f', '-F', '-X', '--method', '--commit', '--label', '--color', '--description')
$options = @{}
$flags = @()
$positional = @()
for ($index = 0; $index -lt $arguments.Count; $index++)
{
    $argument = $arguments[$index]
    if ($valueOptions -ccontains $argument)
    {
        $value = ''
        if (($index + 1) -lt $arguments.Count)
        {
            $value = $arguments[$index + 1]
            $index++
        }
        if (-not $options.ContainsKey($argument))
        {
            $options[$argument] = @()
        }
        $options[$argument] += $value
    }
    elseif ($argument.StartsWith('-'))
    {
        $flags += $argument
    }
    else
    {
        $positional += $argument
    }
}

function Get-Option
{
    param([string] $Name)

    if ($options.ContainsKey($Name))
    {
        return [string]$options[$Name][0]
    }
    return ''
}

function Get-TextOption
{
    # The text of --body-file, or of --body.
    if ($options.ContainsKey('--body-file'))
    {
        return ([System.IO.File]::ReadAllText((Get-Option '--body-file'))).Replace("`r`n", "`n")
    }
    return (Get-Option '--body')
}

function Invoke-Git
{
    param([string[]] $GitArguments)

    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $output = @(& git @GitArguments 2>$null | ForEach-Object { [string]$_ })
    $code = $LASTEXITCODE
    $ErrorActionPreference = $previous
    if ($code -ne 0)
    {
        return @()
    }
    return $output
}

function Get-ClosingReference
{
    param([string] $Body)

    $pattern = '(?i)\b(close|closes|closed|fix|fixes|fixed|resolve|resolves|resolved):?\s+#([0-9]+)'
    return @([regex]::Matches($Body, $pattern) | ForEach-Object { [pscustomobject]@{ number = [int]$_.Groups[2].Value } })
}

function Get-NextNumber
{
    $highest = 0
    foreach ($entry in @($state.issues) + @($state.pullRequests))
    {
        if (($null -ne $entry) -and ([int]$entry.number -gt $highest))
        {
            $highest = [int]$entry.number
        }
    }
    return ($highest + 1)
}

function Find-Issue
{
    param([string] $Number)

    foreach ($issue in @($state.issues))
    {
        if ([string]$issue.number -eq $Number)
        {
            return $issue
        }
    }
    Stop-Fake "issue #$Number does not exist"
}

function Find-PullRequest
{
    # By number, or the open pull request of the current branch.
    param([string] $Number)

    if ($Number)
    {
        foreach ($pullRequest in @($state.pullRequests))
        {
            if ([string]$pullRequest.number -eq $Number)
            {
                return $pullRequest
            }
        }
        Stop-Fake "pull request #$Number does not exist"
    }
    $branch = [string](@(Invoke-Git @('branch', '--show-current')) | Select-Object -First 1)
    $found = $null
    foreach ($pullRequest in @($state.pullRequests))
    {
        if ([string]$pullRequest.headRefName -eq $branch)
        {
            $found = $pullRequest
        }
    }
    if ($null -eq $found)
    {
        [Console]::Error.WriteLine("no pull requests found for branch `"$branch`"")
        exit 1
    }
    return $found
}

function Update-PullRequestCommit
{
    # The head commit and the commit list follow the local branch.
    param($PullRequest)

    $head = [string]$PullRequest.headRefName
    $oid = [string](@(Invoke-Git @('rev-parse', '--verify', "refs/heads/$head")) | Select-Object -First 1)
    if ($oid)
    {
        Set-Value $PullRequest 'headRefOid' $oid
        $base = [string]$PullRequest.baseRefName
        $commits = @(Invoke-Git @('log', '--reverse', '--format=%H', "origin/$base..refs/heads/$head"))
        if ($commits.Count -eq 0)
        {
            $commits = @($oid)
        }
        Set-Value $PullRequest 'commits' @($commits | ForEach-Object { [pscustomobject]@{ oid = $_ } })
        $files = @(Invoke-Git @('diff', '--name-only', "origin/$base...refs/heads/$head"))
        Set-Value $PullRequest 'files' @($files | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ path = $_ } })
    }
}

$repository = [string]$state.repository
$now = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$group = ''
$command = ''
if ($positional.Count -gt 0)
{
    $group = $positional[0]
}
if ($positional.Count -gt 1)
{
    $command = $positional[1]
}
$third = ''
if ($positional.Count -gt 2)
{
    $third = $positional[2]
}

if (($flags -ccontains '--version') -and (-not $group))
{
    Write-Output 'gh version 2.103.0 (fake, for heavyflow tests)'
    exit 0
}

switch ("$group $command".Trim())
{
    'auth status'
    {
        Write-Output "github.com`n  Logged in to github.com account $($state.viewer) (fake)`n  Token scopes: 'project', 'repo'"
        exit 0
    }
    'repo view'
    {
        Write-Json ([pscustomobject]@{ nameWithOwner = $repository; url = "https://github.com/$repository" })
        exit 0
    }
    'issue list'
    {
        $issues = @($state.issues)
        $wanted = (Get-Option '--state').ToUpperInvariant()
        if ((-not $wanted) -or ($wanted -eq 'OPEN'))
        {
            $issues = @($issues | Where-Object { [string]$_.state -eq 'OPEN' })
        }
        elseif ($wanted -eq 'CLOSED')
        {
            $issues = @($issues | Where-Object { [string]$_.state -eq 'CLOSED' })
        }
        $search = Get-Option '--search'
        if ($search)
        {
            $text = ($search -replace '\s*in:title\s*', '').Trim().Trim('"')
            $issues = @($issues | Where-Object { ([string]$_.title).Contains($text) })
        }
        Write-Json @($issues)
        exit 0
    }
    'issue view'
    {
        Write-Json (Find-Issue $third)
        exit 0
    }
    'issue edit'
    {
        $issue = Find-Issue $third
        foreach ($login in @($options['--add-assignee']))
        {
            if (-not $login)
            {
                continue
            }
            if ($login -eq '@me')
            {
                $login = [string]$state.viewer
            }
            $current = @(@(Get-Value $issue 'assignees' @()) | Where-Object { $null -ne $_ })
            if (@($current | Where-Object { [string]$_.login -eq $login }).Count -eq 0)
            {
                Set-Value $issue 'assignees' @($current + [pscustomobject]@{ login = $login })
            }
        }
        if ($options.ContainsKey('--body-file') -or $options.ContainsKey('--body'))
        {
            Set-Value $issue 'body' (Get-TextOption)
        }
        if ($options.ContainsKey('--milestone'))
        {
            Set-Value $issue 'milestone' ([pscustomobject]@{ title = (Get-Option '--milestone') })
        }
        if ($options.ContainsKey('--title'))
        {
            Set-Value $issue 'title' (Get-Option '--title')
        }
        Save-State
        Write-Output $issue.url
        exit 0
    }
    'issue create'
    {
        $number = Get-NextNumber
        $milestone = $null
        if ($options.ContainsKey('--milestone'))
        {
            $milestone = [pscustomobject]@{ title = (Get-Option '--milestone') }
        }
        $issue = [pscustomobject]@{
            number = $number; title = (Get-Option '--title'); state = 'OPEN'; assignees = @(); milestone = $milestone
            body = (Get-TextOption); url = "https://github.com/$repository/issues/$number"; labels = @()
        }
        $state.issues = @(@($state.issues) + $issue)
        Save-State
        Write-Output $issue.url
        exit 0
    }
    'issue close'
    {
        $issue = Find-Issue $third
        $issue.state = 'CLOSED'
        Save-State
        Write-Output "Closed issue #$($issue.number)"
        exit 0
    }
    'pr list'
    {
        $pullRequests = @($state.pullRequests)
        $wanted = (Get-Option '--state').ToUpperInvariant()
        if ((-not $wanted) -or ($wanted -eq 'OPEN'))
        {
            $pullRequests = @($pullRequests | Where-Object { [string]$_.state -eq 'OPEN' })
        }
        foreach ($pullRequest in $pullRequests)
        {
            Update-PullRequestCommit $pullRequest
        }
        Write-Json @($pullRequests)
        exit 0
    }
    'pr view'
    {
        $pullRequest = Find-PullRequest $third
        Update-PullRequestCommit $pullRequest
        $jq = Get-Option '--jq'
        if ($jq -eq '.closingIssuesReferences[].number')
        {
            foreach ($reference in @(Get-Value $pullRequest 'closingIssuesReferences' @()))
            {
                Write-Output $reference.number
            }
            exit 0
        }
        if ($flags -ccontains '--comments')
        {
            Write-Output "$($pullRequest.title) #$($pullRequest.number)`n"
            foreach ($comment in @(Get-Value $pullRequest 'comments' @()))
            {
                Write-Output "--- comment by $($comment.author.login) at $($comment.createdAt)`n$($comment.body)`n"
            }
            exit 0
        }
        Write-Json $pullRequest
        exit 0
    }
    'pr create'
    {
        $branch = Get-Option '--head'
        if (-not $branch)
        {
            $branch = [string](@(Invoke-Git @('branch', '--show-current')) | Select-Object -First 1)
        }
        if (-not $branch)
        {
            Stop-Fake 'pr create: no current branch'
        }
        $onRemote = @(Invoke-Git @('ls-remote', '--heads', 'origin', $branch))
        if ($onRemote.Count -eq 0)
        {
            Stop-Fake "pr create: branch $branch is not on the remote; push it first"
        }
        $number = Get-NextNumber
        $body = Get-TextOption
        $base = Get-Option '--base'
        if (-not $base)
        {
            $base = 'main'
        }
        $pullRequest = [pscustomobject]@{
            number = $number; title = (Get-Option '--title'); body = $body; state = 'OPEN'
            isDraft = ($flags -ccontains '--draft'); mergeable = 'MERGEABLE'
            headRefName = $branch; baseRefName = $base; headRefOid = ''
            author = [pscustomobject]@{ login = [string]$state.viewer }
            reviews = @(); comments = @(); commits = @(); statusCheckRollup = @()
            url = "https://github.com/$repository/pull/$number"
            closingIssuesReferences = @(Get-ClosingReference $body)
        }
        Update-PullRequestCommit $pullRequest
        $state.pullRequests = @(@($state.pullRequests) + $pullRequest)
        Save-State
        Write-Output $pullRequest.url
        exit 0
    }
    'pr ready'
    {
        $pullRequest = Find-PullRequest $third
        $pullRequest.isDraft = $false
        Save-State
        Write-Output "Pull request #$($pullRequest.number) is marked as ready for review"
        exit 0
    }
    'pr edit'
    {
        $pullRequest = Find-PullRequest $third
        if ($options.ContainsKey('--body-file') -or $options.ContainsKey('--body'))
        {
            $pullRequest.body = Get-TextOption
            Set-Value $pullRequest 'closingIssuesReferences' @(Get-ClosingReference $pullRequest.body)
        }
        if ($options.ContainsKey('--title'))
        {
            $pullRequest.title = Get-Option '--title'
        }
        if ($options.ContainsKey('--add-reviewer'))
        {
            Set-Value $pullRequest 'reviewRequests' @($options['--add-reviewer'])
        }
        Save-State
        Write-Output $pullRequest.url
        exit 0
    }
    'pr comment'
    {
        $pullRequest = Find-PullRequest $third
        $comment = [pscustomobject]@{
            author = [pscustomobject]@{ login = [string]$state.viewer }; body = (Get-TextOption); createdAt = $now
        }
        Set-Value $pullRequest 'comments' @(@(Get-Value $pullRequest 'comments' @()) + $comment)
        Save-State
        Write-Output "$($pullRequest.url)#issuecomment-$(@($pullRequest.comments).Count)"
        exit 0
    }
    'pr checks'
    {
        $pullRequest = Find-PullRequest $third
        $checks = @(Get-Value $pullRequest 'statusCheckRollup' @())
        if ($checks.Count -eq 0)
        {
            [Console]::Error.WriteLine("no checks reported on the '$($pullRequest.headRefName)' branch")
            exit 1
        }
        foreach ($check in $checks)
        {
            Write-Output "$($check.name)`t$((Get-Value $check 'conclusion' 'PENDING').ToLowerInvariant())"
        }
        exit 0
    }
    'pr diff'
    {
        $pullRequest = Find-PullRequest $third
        Invoke-Git @('diff', "origin/$($pullRequest.baseRefName)...refs/heads/$($pullRequest.headRefName)") | ForEach-Object { Write-Output $_ }
        exit 0
    }
    'pr merge'
    {
        $pullRequest = Find-PullRequest $third
        Update-PullRequestCommit $pullRequest
        $expectedHead = Get-Option '--match-head-commit'
        if ($expectedHead -and ($expectedHead -ne [string]$pullRequest.headRefOid))
        {
            [Console]::Error.WriteLine('GraphQL: Head branch was modified. Review and try the merge again. (mergePullRequest)')
            exit 1
        }
        $pullRequest.state = 'MERGED'
        Set-Value $pullRequest 'mergeCommit' ([pscustomobject]@{ oid = [string]$pullRequest.headRefOid })
        $doneName = [string](Get-Value $state 'doneStatus' 'Done')
        foreach ($reference in @(Get-Value $pullRequest 'closingIssuesReferences' @()))
        {
            foreach ($issue in @($state.issues))
            {
                if ([int]$issue.number -eq [int]$reference.number)
                {
                    $issue.state = 'CLOSED'
                }
            }
            foreach ($item in @($state.items))
            {
                if ([string](Get-Value (Get-Value $item 'content') 'number' '') -eq [string]$reference.number)
                {
                    Set-Value $item 'status' $doneName
                }
            }
        }
        Save-State
        Write-Output "Squashed and merged pull request #$($pullRequest.number) (fake: no Git branch was changed)"
        exit 0
    }
    'project list'
    {
        $projects = @()
        if ($null -ne (Get-Value $state 'project'))
        {
            $project = $state.project
            $projects = @([pscustomobject]@{
                    id = $project.id; number = $project.number; title = $project.title
                    items = [pscustomobject]@{ totalCount = @($state.items).Count }
                })
        }
        Write-Json ([pscustomobject]@{ projects = $projects; totalCount = $projects.Count })
        exit 0
    }
    'project view'
    {
        Write-Json $state.project
        exit 0
    }
    'project item-list'
    {
        Write-Json ([pscustomobject]@{ items = @($state.items); totalCount = @($state.items).Count })
        exit 0
    }
    'project field-list'
    {
        Write-Json ([pscustomobject]@{ fields = @($state.fields); totalCount = @($state.fields).Count })
        exit 0
    }
    'project item-edit'
    {
        $itemId = Get-Option '--id'
        $item = $null
        foreach ($candidate in @($state.items))
        {
            if ([string]$candidate.id -eq $itemId)
            {
                $item = $candidate
            }
        }
        if ($null -eq $item)
        {
            Stop-Fake "project item-edit: item $itemId does not exist"
        }
        if ((Get-Option '--project-id') -ne [string]$state.project.id)
        {
            Stop-Fake "project item-edit: project $(Get-Option '--project-id') does not exist"
        }
        $field = $null
        foreach ($candidate in @($state.fields))
        {
            if ([string]$candidate.id -eq (Get-Option '--field-id'))
            {
                $field = $candidate
            }
        }
        if ($null -eq $field)
        {
            Stop-Fake "project item-edit: field $(Get-Option '--field-id') does not exist"
        }
        $value = Get-Option '--text'
        if ($options.ContainsKey('--date'))
        {
            $value = Get-Option '--date'
            if ($value -notmatch '^\d{4}-\d{2}-\d{2}$')
            {
                Stop-Fake "project item-edit: '$value' is not a date"
            }
        }
        if ($flags -ccontains '--clear')
        {
            $value = $null
        }
        if ($options.ContainsKey('--single-select-option-id'))
        {
            $value = $null
            foreach ($option in @(Get-Value $field 'options' @()))
            {
                if ([string]$option.id -eq (Get-Option '--single-select-option-id'))
                {
                    $value = [string]$option.name
                }
            }
            if ($null -eq $value)
            {
                Stop-Fake "project item-edit: option $(Get-Option '--single-select-option-id') does not exist in field $($field.name)"
            }
        }
        # The real CLI names a field's value after the field, with only its
        # first letter in lower case: "Tracker ID" becomes "tracker ID".
        $fieldName = [string]$field.name
        $key = $fieldName.Substring(0, 1).ToLowerInvariant() + $fieldName.Substring(1)
        if ($null -eq $value)
        {
            if ($null -ne $item.PSObject.Properties[$key])
            {
                $item.PSObject.Properties.Remove($key)
            }
        }
        else
        {
            Set-Value $item $key $value
        }
        Save-State
        Write-Json ([pscustomobject]@{ id = $itemId })
        exit 0
    }
    'project item-add'
    {
        $url = Get-Option '--url'
        $issue = $null
        foreach ($candidate in @($state.issues))
        {
            if ([string]$candidate.url -eq $url)
            {
                $issue = $candidate
            }
        }
        if ($null -eq $issue)
        {
            Stop-Fake "project item-add: no issue has the URL $url"
        }
        $item = [pscustomobject]@{
            id = "PVTI_fake_$($issue.number)"; status = ''
            content = [pscustomobject]@{ type = 'Issue'; number = [int]$issue.number; repository = $repository; url = $url }
        }
        $state.items = @(@($state.items) + $item)
        Save-State
        Write-Json ([pscustomobject]@{ id = $item.id })
        exit 0
    }
    'project create'
    {
        $project = [pscustomobject]@{ id = 'PVT_fake'; number = 1; title = (Get-Option '--title') }
        Set-Value $state 'project' $project
        $state.fields = @(
            [pscustomobject]@{ id = 'PVTF_fake_title'; name = 'Title'; type = 'ProjectV2Field' },
            [pscustomobject]@{
                id = 'PVTSSF_fake_status'; name = 'Status'; type = 'ProjectV2SingleSelectField'
                options = @(
                    [pscustomobject]@{ id = 'option_1'; name = 'Todo' },
                    [pscustomobject]@{ id = 'option_2'; name = 'In Progress' },
                    [pscustomobject]@{ id = 'option_3'; name = 'Done' }
                )
            }
        )
        Save-State
        Write-Json $project
        exit 0
    }
    'project link'
    {
        Write-Output "Linked project to $(Get-Option '--repo')"
        exit 0
    }
    'project field-create'
    {
        $name = Get-Option '--name'
        $field = [pscustomobject]@{ id = "PVTF_fake_$(@($state.fields).Count + 1)"; name = $name; type = (Get-Option '--data-type') }
        $choices = Get-Option '--single-select-options'
        if ($choices)
        {
            $number = 0
            Set-Value $field 'options' @($choices.Split(',') | ForEach-Object { $number++; [pscustomobject]@{ id = "option_${name}_$number"; name = $_.Trim() } })
        }
        $state.fields = @(@($state.fields) + $field)
        Save-State
        Write-Output "Created field $name"
        exit 0
    }
    'label create'
    {
        Write-Output "Label `"$third`" created"
        exit 0
    }
    'run list'
    {
        Write-Json @()
        exit 0
    }
}

if ($group -eq 'api')
{
    $endpoint = $command
    $method = (Get-Option '-X')
    if (-not $method)
    {
        $method = Get-Option '--method'
    }
    $fieldValues = @{}
    foreach ($entry in @($options['-f']) + @($options['-F']))
    {
        if ($entry -and $entry.Contains('='))
        {
            $fieldValues[$entry.Substring(0, $entry.IndexOf('='))] = $entry.Substring($entry.IndexOf('=') + 1)
        }
    }
    $jq = Get-Option '--jq'

    if ($endpoint -eq 'user')
    {
        if ($jq -eq '.login')
        {
            Write-Output $state.viewer
        }
        else
        {
            Write-Json ([pscustomobject]@{ login = [string]$state.viewer })
        }
        exit 0
    }
    if ($endpoint -eq 'graphql')
    {
        $query = [string]$fieldValues['query']
        if ($query.StartsWith('@'))
        {
            $query = [System.IO.File]::ReadAllText($query.Substring(1))
        }
        if ($query -match 'updateProjectV2Field')
        {
            $names = @([regex]::Matches($query, 'name:\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
            foreach ($field in @($state.fields))
            {
                if ([string]$field.name -eq 'Status')
                {
                    $number = 0
                    Set-Value $field 'options' @($names | ForEach-Object { $number++; [pscustomobject]@{ id = "option_status_$number"; name = $_ } })
                }
            }
            Save-State
            Write-Output '{"data":{"updateProjectV2Field":{"projectV2Field":{"id":"PVTSSF_fake_status"}}}}'
            exit 0
        }
        if ($query -match 'viewerCanUpdate')
        {
            # What one developer may do is in the state's "access" object;
            # without it, the viewer may read and change the Project.
            $access = Get-Value $state 'access' (New-Object psobject)
            if (-not [bool](Get-Value $access 'projectScope' $true))
            {
                Stop-Fake "Your token has not been granted the required scopes to execute this query. The 'title' field requires one of the following scopes: ['read:project']."
            }
            if (-not [bool](Get-Value $access 'projectRead' $true))
            {
                Stop-Fake "Could not resolve to a ProjectV2 with the number $($fieldValues['number'])."
            }
            Write-Json ([pscustomobject]@{ data = [pscustomobject]@{ repositoryOwner = [pscustomobject]@{ projectV2 = [pscustomobject]@{
                                title = [string](Get-Value $state.project 'title' '')
                                viewerCanUpdate = [bool](Get-Value $access 'projectUpdate' $true) } } } })
            exit 0
        }
        if ($query -match 'views\s*\(')
        {
            Write-Json ([pscustomobject]@{ data = [pscustomobject]@{ user = [pscustomobject]@{ projectV2 = [pscustomobject]@{
                                views = [pscustomobject]@{ nodes = @(Get-Value $state 'views' @()) } } } } })
            exit 0
        }
        Stop-Fake 'api graphql: this query is not supported'
    }
    if ($endpoint -match '^repos/[^/]+/[^/]+/collaborators')
    {
        $logins = @($state.collaborators)
        if ($jq -eq '.[].login')
        {
            $logins | ForEach-Object { Write-Output $_ }
        }
        elseif ($jq -eq 'length')
        {
            Write-Output $logins.Count
        }
        else
        {
            Write-Json @($logins | ForEach-Object { [pscustomobject]@{ login = $_ } })
        }
        exit 0
    }
    if ($endpoint -match '^repos/[^/]+/[^/]+/milestones')
    {
        if ($fieldValues.ContainsKey('title'))
        {
            $state.milestones = @(@($state.milestones) + [string]$fieldValues['title'])
            Save-State
            Write-Json ([pscustomobject]@{ title = [string]$fieldValues['title'] })
        }
        else
        {
            Write-Json @(@($state.milestones) | ForEach-Object { [pscustomobject]@{ title = $_ } })
        }
        exit 0
    }
    if (($endpoint -match '^repos/[^/]+/[^/]+$') -and ($jq -eq '.permissions.push'))
    {
        $access = Get-Value $state 'access' (New-Object psobject)
        if (-not [bool](Get-Value $access 'repositoryRead' $true))
        {
            Stop-Fake 'Not Found (HTTP 404)'
        }
        Write-Output ([string][bool](Get-Value $access 'repositoryPush' $true)).ToLowerInvariant()
        exit 0
    }
    if ($endpoint -match '^repos/[^/]+/[^/]+$')
    {
        $settings = Get-Value $state 'settings' (New-Object psobject)
        if ($method -eq 'PATCH')
        {
            foreach ($key in $fieldValues.Keys)
            {
                Set-Value $settings $key $fieldValues[$key]
            }
            Set-Value $state 'settings' $settings
            Save-State
        }
        Write-Json $settings
        exit 0
    }
    Stop-Fake "api: endpoint '$endpoint' is not supported"
}

Stop-Fake "unsupported command: gh $($arguments -join ' ')"
