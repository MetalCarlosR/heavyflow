<#
.SYNOPSIS
Reports what a project already has of what the heavyflow setup produces, and
what is still missing.

.DESCRIPTION
Prints one JSON object:

  root        the project folder
  repository  facts from Git: whether it is a repository, the number of
              commits, the dates of the first and the last one, the current
              branch, and whether a remote named origin exists
  survey      a summary of the files Git tracks: how many, per top-level
              folder and per extension; the build and workflow files; the
              documentation files with their sizes; and the size of the code,
              with a rough token count (bytes divided by four) that says what
              reading all of it would cost
  setup       for each setup phase, 0 to 9: its state, whether the developer
              confirmed it, what was found, what is missing, and notes

A phase's state is:

  notStarted   nothing of what the phase produces is there
  incomplete   something is missing
  unconfirmed  nothing is found missing, but the phase is not recorded as
               confirmed in setup.completedPhases of the config
  done         confirmed, and nothing is found missing

The script sees whether the pieces exist, not whether their content is right.
It does not contact GitHub: for phase 7 it reports what the config and the
trackers show, and the dry runs of Initialize-GitHubProject.ps1 and
Sync-TrackerIssues.ps1 say what GitHub itself still lacks.

A project without a config is reported too, against the default paths.

  -NoSurvey   leave the file survey out

This script only reads.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [switch] $NoSurvey,
    [string] $Root = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'SetupCommon.ps1')
. (Join-Path $PSScriptRoot 'SetupStatus.ps1')
Set-Utf8Console

function Invoke-GitText
{
    # git's output, or '' when git fails, as it does for a question a new
    # repository cannot answer, such as the date of its first commit.
    param([string[]] $Arguments)

    try
    {
        return (Invoke-ToolText -Name 'git' -Arguments $Arguments -Location $Root)
    }
    catch
    {
        return ''
    }
}

try
{
    if (-not $Root)
    {
        $Root = Get-RepositoryRoot
    }
    $Root = [System.IO.Path]::GetFullPath($Root)

    # The config. A broken config is reported as a problem of phase 0, and
    # the rest is then judged against the defaults.
    $config = $null
    $configProblems = @()
    try
    {
        $config = Read-HeavyflowConfig -Root $Root
    }
    catch
    {
        $configProblems += $_.Exception.Message
        $config = Get-HeavyflowDefault
    }
    if (($null -ne $config) -and ($configProblems.Count -eq 0))
    {
        $configProblems = @(Test-HeavyflowConfig -Config $config -Root $Root)
    }

    $trackerItems = @()
    if ($null -ne $config)
    {
        $trackerItems = @(Get-ProjectTrackerItem -Config $config -Root $Root)
    }

    # Git.
    $isRepository = ((Invoke-GitText @('rev-parse', '--is-inside-work-tree')) -eq 'true')
    $commits = 0
    $firstCommit = ''
    $lastCommit = ''
    $branch = ''
    $hasRemote = $false
    $files = @()
    if ($isRepository)
    {
        [void][int]::TryParse((Invoke-GitText @('rev-list', '--count', 'HEAD')), [ref]$commits)
        if ($commits -gt 0)
        {
            $lastCommit = Invoke-GitText @('log', '-1', '--format=%cs')
            $firstCommit = @((Invoke-GitText @('log', '--reverse', '--format=%cs')) -split "`n")[0]
        }
        $branch = Invoke-GitText @('branch', '--show-current')
        $hasRemote = [bool](Invoke-GitText @('remote', 'get-url', 'origin'))
        if (-not $NoSurvey)
        {
            # Tracked files, and new files Git does not ignore.
            $listed = Invoke-GitText @('-c', 'core.quotepath=false', 'ls-files', '--cached', '--others', '--exclude-standard')
            foreach ($path in @($listed -split "`n"))
            {
                if (-not $path)
                {
                    continue
                }
                $full = Join-Path $Root $path
                if (Test-Path -LiteralPath $full -PathType Leaf)
                {
                    $files += [pscustomobject]@{ Path = $path; Bytes = (Get-Item -LiteralPath $full -Force).Length }
                }
            }
        }
    }
    elseif (-not $NoSurvey)
    {
        # Not a repository: every file, apart from the folders the checks skip.
        $excluded = @('.git', 'out', 'build', 'node_modules')
        if ($null -ne $config)
        {
            $excluded = @($config.checks.excludedPaths)
        }
        $rootLength = $Root.TrimEnd('\', '/').Length + 1
        foreach ($file in @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force))
        {
            $path = $file.FullName.Substring($rootLength).Replace('\', '/')
            $skip = $false
            foreach ($part in $path.Split('/'))
            {
                if ($excluded -contains $part)
                {
                    $skip = $true
                }
            }
            if (-not $skip)
            {
                $files += [pscustomobject]@{ Path = $path; Bytes = $file.Length }
            }
        }
    }

    $survey = $null
    if (-not $NoSurvey)
    {
        $survey = Get-RepositorySurvey -Files $files
    }
    $status = Get-SetupStatusReport -Config $config -ConfigProblems $configProblems -Root $Root -TrackerItems $trackerItems

    Write-Output (ConvertTo-JsonText ([pscustomobject]@{
                root = $Root.Replace('\', '/')
                repository = [pscustomobject]@{
                    isRepository = $isRepository
                    commits = $commits
                    firstCommit = $firstCommit
                    lastCommit = $lastCommit
                    branch = $branch
                    hasRemote = $hasRemote
                }
                survey = $survey
                setup = $status
            }))
    exit 0
}
catch
{
    Write-Output "heavyflow: $($_.Exception.Message)"
    exit 1
}
