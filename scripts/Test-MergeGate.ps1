<#
.SYNOPSIS
Reports whether a pull request meets every condition for merging.

.DESCRIPTION
Reads a pull request and the repository's collaborators with the GitHub CLI
and prints one JSON object with each condition, whether it passes, and why:

  open         the pull request is open
  not a draft  it is marked ready for review
  mergeable    GitHub reports no conflict with the base branch
  checks       for each check name, its latest run on the latest commit
               succeeded, was neutral, or was skipped, and every check named
               in merge.requiredChecks of the config ran and succeeded. A
               required check that is missing or skipped does not pass,
               unless its entry lists unlessOnlyPaths and the pull request
               changes only files under those paths.
  approval     as merge.approval in the config says:
               "review": other developers approved it, as many as
               merge.approvals says, and none of them asks for changes in
               their latest review.
               "reviewer": the most recent reviewer report posted as a
               comment is for a commit of this pull request, has the form
               the reviewer agent writes, and its result line is
               "Result: clean". A report that was summarized or rearranged
               is refused.
               "auto", the default: "review" when the project has two or
               more developers, "reviewer" when it has one.

The developers are the logins in team.developers of the config, or, when
that list is empty, the repository's collaborators.

The report also gives:

  mode               the approval that applies: "review" or "reviewer"
  approvalsRequired  merge.approvals
  developers         who counts as a developer
  reviewRequest      the logins task-finish asks for a review, as
                     merge.requestReview says: the other developers
                     ("others"), nobody ("none"), or the logins it lists,
                     in each case without the pull request's author

"pass" is true only when every condition passes. The script never merges: the
task-merge skill asks the developer and runs the merge.

  -PullRequest <n>   the pull request; the current branch's when omitted

This script only reads. Exits 0 when the report was printed, whether or not
the gate passes, and 1 when the config or GitHub could not be read.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $PullRequest = '',
    [string] $Root = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')
Set-Utf8Console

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
    $problems = @(Test-HeavyflowConfig -Config $config -Root $Root -Require @('repository'))
    if ($problems.Count -gt 0)
    {
        foreach ($problem in $problems)
        {
            Write-Output "heavyflow config: $problem"
        }
        exit 1
    }
    $repository = "$($config.repository.owner)/$($config.repository.name)"

    $fields = 'number,title,body,state,isDraft,mergeable,headRefOid,headRefName,baseRefName,author,reviews,comments,commits,files,statusCheckRollup,url'
    $viewArguments = @('pr', 'view')
    if ($PullRequest)
    {
        $viewArguments += @($PullRequest, '--repo', $repository)
    }
    $viewArguments += @('--json', $fields)
    $pullRequestData = Invoke-GhJson -Location $Root -Arguments $viewArguments

    $collaborators = @()
    try
    {
        $logins = Invoke-GhText -Location $Root -Arguments @('api', "repos/$repository/collaborators", '--paginate', '--jq', '.[].login')
        $collaborators = @($logins -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    catch
    {
        # Left empty: the report then says the approval condition cannot be decided.
        $collaborators = @()
    }

    Write-Output (ConvertTo-JsonText (Get-MergeGateReport -Config $config -PullRequest $pullRequestData -Collaborators $collaborators))
    exit 0
}
catch
{
    Write-Output "heavyflow: $($_.Exception.Message)"
    exit 1
}
