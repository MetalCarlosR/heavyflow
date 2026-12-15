<#
.SYNOPSIS
Prints a project's heavyflow config, with defaults applied, as JSON.

.DESCRIPTION
Finds the project that contains the working directory, also from a Git
worktree, reads .claude/heavyflow.json, fills in the default of every key the
file leaves out, and validates the result.

-Require names the groups of values the caller needs filled in:
repository, project, tracker. Several are given separated by commas.

The models block is the project's and is shared. A developer's own choice,
for the sub-sessions they start, comes from their Git settings and takes its
place in the output:

    git config --local heavyflow.models "<model>, <model>"
    git config --local heavyflow.minimumEffort <effort>
    git config --local heavyflow.maximumEffort <effort>

With --global instead of --local a setting holds for every project on the
machine. The reviewer's model and effort are never replaced.

Two more Git settings switch what the Claude desktop app does with a pull
request once task-finish has made it ready. Both are off unless set:

    git config --local heavyflow.autoFix true
    git config --local heavyflow.autoArchive true

Prints one JSON object with the project folder, the config, and
pullRequestMonitor, which holds those two switches, and exits 0.
When a developer's settings replaced anything, the object also has
personalModels: which values were replaced, and the project's own values.
When the file is missing or a value is wrong or missing, prints one line per
problem, each starting with "heavyflow config:", and exits 1.

This script only reads.

Examples:
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts/Get-WorkflowConfig.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts/Get-WorkflowConfig.ps1 -Require repository,project,tracker

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $Root = '',
    [string[]] $Require = @()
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

    # Allow -Require a,b as well as -Require a -Require b, from both hosts.
    $required = @()
    foreach ($entry in $Require)
    {
        $required += @($entry.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }

    $config = Read-HeavyflowConfig -Root $Root
    if ($null -eq $config)
    {
        Write-Output "heavyflow config: no .claude/heavyflow.json in $($Root.Replace('\', '/')). Run /heavyflow:project-bootstrap to set the project up."
        exit 1
    }
    $problems = @(Test-HeavyflowConfig -Config $config -Root $Root -Require $required)
    if ($problems.Count -gt 0)
    {
        foreach ($problem in $problems)
        {
            Write-Output "heavyflow config: $problem"
        }
        exit 1
    }

    # The developer's own models and effort, from their Git settings.
    $personal = [pscustomobject]@{ models = ''; minimumEffort = ''; maximumEffort = '' }
    foreach ($name in @('models', 'minimumEffort', 'maximumEffort'))
    {
        try
        {
            $personal.$name = Invoke-ToolText -Name 'git' -Arguments @('config', '--get', "heavyflow.$name") -Location $Root
        }
        catch
        {
            # Not set, or no Git: the project's value stays.
            $personal.$name = ''
        }
    }
    $choice = Set-PersonalModelChoice -Config $config -Personal $personal
    if (@($choice.problems).Count -gt 0)
    {
        foreach ($problem in @($choice.problems))
        {
            Write-Output "heavyflow config: $problem"
        }
        exit 1
    }

    # What the desktop app should do with a ready pull request.
    $switches = [ordered]@{}
    $switchProblems = @()
    foreach ($name in @('autoFix', 'autoArchive'))
    {
        $value = ''
        try
        {
            $value = Invoke-ToolText -Name 'git' -Arguments @('config', '--get', "heavyflow.$name") -Location $Root
        }
        catch
        {
            # Not set, or no Git: the switch is off.
            $value = ''
        }
        $switch = Read-PersonalSwitch -Name $name -Value $value
        $switches[$name] = $switch.on
        if ($switch.problem)
        {
            $switchProblems += $switch.problem
        }
    }
    if ($switchProblems.Count -gt 0)
    {
        foreach ($problem in $switchProblems)
        {
            Write-Output "heavyflow config: $problem"
        }
        exit 1
    }

    $output = [ordered]@{
        root = $Root.Replace('\', '/')
        configFile = '.claude/heavyflow.json'
        config = $config
        pullRequestMonitor = [pscustomobject]$switches
    }
    if (@($choice.applied).Count -gt 0)
    {
        $output['personalModels'] = [pscustomobject]@{
            applied = @($choice.applied)
            from = 'the Git settings heavyflow.models, heavyflow.minimumEffort, and heavyflow.maximumEffort'
            project = $choice.project
        }
    }
    Write-Output (ConvertTo-JsonText ([pscustomobject]$output))
    exit 0
}
catch
{
    Write-Output "heavyflow config: $($_.Exception.Message)"
    exit 1
}
