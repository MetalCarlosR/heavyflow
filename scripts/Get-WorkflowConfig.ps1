<#
.SYNOPSIS
Prints a project's heavyflow config, with defaults applied, as JSON.

.DESCRIPTION
Finds the project that contains the working directory, also from a Git
worktree, reads .claude/heavyflow.json, fills in the default of every key the
file leaves out, and validates the result.

-Require names the groups of values the caller needs filled in:
repository, project, tracker. Several are given separated by commas.

Prints one JSON object with the project folder and the config, and exits 0.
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

    Write-Output (ConvertTo-JsonText ([pscustomobject]@{
                root = $Root.Replace('\', '/')
                configFile = '.claude/heavyflow.json'
                config = $config
            }))
    exit 0
}
catch
{
    Write-Output "heavyflow config: $($_.Exception.Message)"
    exit 1
}
