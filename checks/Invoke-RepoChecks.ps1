<#
.SYNOPSIS
Runs the heavyflow repository checks, and the project's own checks, on a
project.

.DESCRIPTION
Runs every check in the Checks folder next to this script, plus the checks
the project keeps in the folder its config names (checks.projectChecks), or
only those named with -Check, and prints one line per finding:

    <Check>: <File>:<Line>: <Message>

The project is -Root, or the project that contains the working directory.

A project check is a .ps1 file that defines one function,
Test-<Name> -Root <path> -Rules <object> -Context <hashtable>, and returns
findings made with New-Finding. -Rules is the content of RepoChecks.json in
the same folder, if there is one. A Common.ps1 in that folder is loaded first.

-PullRequest <number> checks one pull request on this computer as the pull
request workflow does on GitHub: it reads the branch, the title, the body, and
the issues the pull request closes from GitHub, which the LinkedIssues check
needs, and turns -RequireGitHub on. The project folder must be at the pull
request's latest commit without uncommitted changes, because the checks read
files, not a commit.

Exits 0 with no findings, 1 when there is any finding, and 2 when the run
could not be made: an unknown -Check name, or a folder or pull request that
-PullRequest cannot use. Checks that need GitHub report "skipped: ..." when
the GitHub CLI is unavailable; those are printed as warnings and do not fail
the run unless -RequireGitHub is given.

Examples:
    powershell -NoProfile -ExecutionPolicy Bypass -File checks/Invoke-RepoChecks.ps1
    pwsh ./checks/Invoke-RepoChecks.ps1 -Check DocumentationLinks,TrackerIntegrity
    powershell -NoProfile -ExecutionPolicy Bypass -File checks/Invoke-RepoChecks.ps1 -PullRequest 12

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $Root = '',
    [string[]] $Check = @(),
    # The number of a pull request to read the next four values from.
    [int] $PullRequest = 0,
    [string] $Branch = '',
    [string] $PullRequestTitle = '',
    [string] $PullRequestBody = '',
    # GitHub's list of issues the pull request closes, as numbers separated by
    # commas or spaces; the pull request workflow passes it.
    [string] $ClosingIssues = '',
    [switch] $RequireGitHub
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts') 'Common.ps1')
. (Join-Path $PSScriptRoot 'Common.ps1')
Set-Utf8Console

if (-not $Root)
{
    $Root = Get-RepositoryRoot
}
$Root = [System.IO.Path]::GetFullPath($Root)

$config = Read-HeavyflowConfig -Root $Root
if ($null -eq $config)
{
    Write-Output 'warning: no .claude/heavyflow.json in this project; the checks use the default paths and no tracker'
    $config = Get-HeavyflowDefault
    $config.tracker.files = @()
}
Set-CheckExcludedPath -Paths @($config.checks.excludedPaths)

$hasClosingIssues = $PSBoundParameters.ContainsKey('ClosingIssues')
if ($PSBoundParameters.ContainsKey('PullRequest'))
{
    foreach ($name in @('Branch', 'PullRequestTitle', 'PullRequestBody', 'ClosingIssues'))
    {
        if ($PSBoundParameters.ContainsKey($name))
        {
            [Console]::Error.WriteLine("-PullRequest reads the branch, title, body, and closing issues from GitHub; leave out -$name")
            exit 2
        }
    }
    try
    {
        $viewArguments = @('pr', 'view', [string]$PullRequest)
        if ($config.repository.owner -and $config.repository.name)
        {
            $viewArguments += @('--repo', "$($config.repository.owner)/$($config.repository.name)")
        }
        $viewArguments += @('--json', 'headRefOid,headRefName,title,body,closingIssuesReferences')
        $pullRequestData = Invoke-GhJson -Location $Root -Arguments $viewArguments
        $head = (Invoke-ToolText -Name 'git' -Location $Root -Arguments @('rev-parse', 'HEAD')).Trim()
        $changes = @((Invoke-ToolText -Name 'git' -Location $Root -Arguments @('status', '--porcelain')) -split "`n" | Where-Object { $_ })
    }
    catch
    {
        [Console]::Error.WriteLine("pull request $PullRequest could not be read: $($_.Exception.Message)")
        exit 2
    }
    if ($head -ne [string]$pullRequestData.headRefOid)
    {
        [Console]::Error.WriteLine("this folder is at $head, and pull request $PullRequest is at $($pullRequestData.headRefOid). Run the checks in a checkout of the pull request's latest commit, or name it with -Root. Right after a push GitHub may still report the commit before it; then run this again.")
        exit 2
    }
    $untracked = @($changes | Where-Object { $_.StartsWith('??') })
    if ($changes.Count -gt $untracked.Count)
    {
        [Console]::Error.WriteLine("this folder has uncommitted changes, which are not in pull request ${PullRequest}: $(@($changes | Where-Object { -not $_.StartsWith('??') } | ForEach-Object { $_.Substring(3) }) -join ', ')")
        exit 2
    }
    if ($untracked.Count -gt 0)
    {
        # A link to such a file resolves here and not on GitHub.
        Write-Output "warning: $($untracked.Count) file(s) here are not in Git, so not in the pull request: $(@($untracked | ForEach-Object { $_.Substring(3) }) -join ', ')"
    }
    $Branch = [string]$pullRequestData.headRefName
    $PullRequestTitle = [string]$pullRequestData.title
    $PullRequestBody = [string]$pullRequestData.body
    $ClosingIssues = @(Get-PropertyValue $pullRequestData 'closingIssuesReferences' @() | ForEach-Object { $_.number }) -join ','
    $hasClosingIssues = $true
    $RequireGitHub = $true
    Write-Output "Checking pull request $PullRequest, branch $Branch, at $head"
}

$checkNames = @()
foreach ($checkFile in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'Checks') -Filter '*.ps1' | Sort-Object Name)
{
    . $checkFile.FullName
    $checkNames += $checkFile.BaseName
}

# The project's own checks and their rule data.
$rules = New-Object psobject
$projectChecks = [string]$config.checks.projectChecks
if ($projectChecks)
{
    $projectChecksFolder = Join-Path $Root $projectChecks
    if (-not (Test-Path -LiteralPath $projectChecksFolder -PathType Container))
    {
        [Console]::Error.WriteLine("checks.projectChecks names '$projectChecks', which does not exist")
        exit 2
    }
    $projectCommon = Join-Path $projectChecksFolder 'Common.ps1'
    if (Test-Path -LiteralPath $projectCommon -PathType Leaf)
    {
        . $projectCommon
    }
    foreach ($checkFile in Get-ChildItem -LiteralPath $projectChecksFolder -Filter '*.ps1' | Sort-Object Name)
    {
        if ($checkFile.Name -eq 'Common.ps1')
        {
            continue
        }
        . $checkFile.FullName
        if ($checkNames -notcontains $checkFile.BaseName)
        {
            $checkNames += $checkFile.BaseName
        }
    }
    $rulesPath = Join-Path $projectChecksFolder 'RepoChecks.json'
    if (Test-Path -LiteralPath $rulesPath -PathType Leaf)
    {
        $rules = Get-Content -LiteralPath $rulesPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
}

# Allow -Check A,B as well as -Check A -Check B, from both PowerShell hosts.
$requested = @()
foreach ($item in $Check)
{
    $requested += @($item.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
foreach ($name in $requested)
{
    if ($checkNames -notcontains $name)
    {
        # Write-Error would end the script under 'Stop' before exit 2 runs.
        [Console]::Error.WriteLine("Unknown check '$name'. Available: $($checkNames -join ', ')")
        exit 2
    }
}
if ($requested.Count -gt 0)
{
    $checkNames = @($checkNames | Where-Object { $requested -contains $_ })
}

$context = @{
    Config = $config
    Branch = $Branch
    PullRequestTitle = $PullRequestTitle
    PullRequestBody = $PullRequestBody
}
if ($hasClosingIssues)
{
    $context['ClosingIssues'] = @($ClosingIssues -split '[\s,]+' | Where-Object { $_ } | ForEach-Object { [int]$_ })
}

$failures = 0
$warnings = 0
foreach ($name in $checkNames)
{
    foreach ($finding in @(& "Test-$name" -Root $Root -Rules $rules -Context $context))
    {
        $location = $finding.File
        if ($finding.Line -gt 0)
        {
            $location = "$($finding.File):$($finding.Line)"
        }
        $isSkip = $finding.Message.StartsWith('skipped:')
        if ($isSkip -and -not $RequireGitHub)
        {
            $warnings++
            Write-Output "warning: $($finding.Check): $($finding.Message)"
            continue
        }
        $failures++
        if ($location)
        {
            Write-Output "$($finding.Check): ${location}: $($finding.Message)"
        }
        else
        {
            Write-Output "$($finding.Check): $($finding.Message)"
        }
    }
}

$warningText = ''
if ($warnings -gt 0)
{
    $warningText = " ($warnings check(s) skipped)"
}
if ($failures -eq 0)
{
    Write-Output "No findings$warningText"
    exit 0
}
Write-Output "$failures finding(s)$warningText"
exit 1
