<#
.SYNOPSIS
Reports what the developer at this machine still has to do before working in
a project that is already set up with heavyflow.

.DESCRIPTION
The setup of a project is shared: its documents, config, and settings come
with the repository, and its issues and Project are on GitHub. What each
developer brings is their own: a GitHub sign-in with access, and a few Git
settings in their clone. This script checks those and prints one JSON object:

  root        the project folder
  login       the signed-in GitHub login, or ''
  ready       true when no check is missing or unknown
  forYou      the names of the missing checks this developer resolves
  forTheTeam  the names of the missing checks that need someone else: an
              owner of the repository or the Project, or a team decision
  checks      one entry per check: name, state (ok, missing, unknown), what
              was found, what to do, and by whom (you or team)

The checks:

  gitHubCli         the GitHub CLI is installed
  signIn            it is signed in
  repositoryAccess  the login may push to the config's repository
  projectAccess     the login may change the config's GitHub Project, which
                    also needs the project scope
  teamMember        the login is named in team.developers, when that lists
                    anyone
  branchPrefix      the Git setting heavyflow.branchPrefix
  gitIdentity       the Git settings user.name and user.email

It reads GitHub with the signed-in account and reads no credential. A
project whose setup has not reached GitHub is reported too: the checks that
need the repository or the Project are then unknown.

This script only reads.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $Root = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'SetupCommon.ps1')
. (Join-Path $PSScriptRoot 'SetupStatus.ps1')
Set-Utf8Console

function Get-ToolAnswer
{
    # A tool's output and its failure message; one of the two is ''.
    param([string] $Name, [string[]] $Arguments)

    try
    {
        return [pscustomobject]@{ Text = (Invoke-ToolText -Name $Name -Arguments $Arguments -Location $Root).Trim(); Error = '' }
    }
    catch
    {
        # The message is "<tool> <arguments> failed: <the tool's own words>".
        $message = [string]$_.Exception.Message
        $at = $message.IndexOf(' failed: ')
        if ($at -ge 0)
        {
            $message = $message.Substring($at + 9)
        }
        $message = ((($message -split "`n")[0]).Trim() -replace '^gh: ', '')
        if (-not $message)
        {
            $message = 'no answer'
        }
        return [pscustomobject]@{ Text = ''; Error = $message }
    }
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
        Write-Output 'heavyflow: this project has no .claude/heavyflow.json, so it is not set up yet. Run /heavyflow:project-bootstrap to set it up.'
        exit 1
    }

    $facts = [pscustomobject]@{
        ghInstalled = ($null -ne (Get-Command -Name 'gh' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1))
        login = ''
        loginError = ''
        repositoryWrite = $null
        repositoryError = ''
        projectFound = $false
        projectCanUpdate = $false
        projectError = ''
        branchPrefix = (Get-ToolAnswer 'git' @('config', '--get', 'heavyflow.branchPrefix')).Text
        gitName = (Get-ToolAnswer 'git' @('config', '--get', 'user.name')).Text
        gitEmail = (Get-ToolAnswer 'git' @('config', '--get', 'user.email')).Text
    }

    if ($facts.ghInstalled)
    {
        $answer = Get-ToolAnswer 'gh' @('api', 'user', '--jq', '.login')
        $facts.login = $answer.Text
        $facts.loginError = $answer.Error
    }
    if ($facts.login)
    {
        if ((Test-ConfigValueSet $config.repository.owner) -and (Test-ConfigValueSet $config.repository.name))
        {
            $answer = Get-ToolAnswer 'gh' @('api', "repos/$($config.repository.owner)/$($config.repository.name)", '--jq', '.permissions.push')
            if ($answer.Error)
            {
                $facts.repositoryError = $answer.Error
            }
            else
            {
                $facts.repositoryWrite = ($answer.Text -eq 'true')
            }
        }
        $projectNumber = 0
        if ([int]::TryParse([string]$config.project.number, [ref]$projectNumber) -and ($projectNumber -gt 0))
        {
            # The owner is a user or an organization; both own Projects.
            $query = 'query($owner:String!,$number:Int!){repositoryOwner(login:$owner){... on ProjectV2Owner{projectV2(number:$number){title viewerCanUpdate}}}}'
            $answer = Get-ToolAnswer 'gh' @('api', 'graphql', '-f', "query=$query", '-f', "owner=$($config.project.owner)", '-F', "number=$projectNumber")
            if ($answer.Error)
            {
                $facts.projectError = $answer.Error
            }
            else
            {
                $parsed = $answer.Text | ConvertFrom-Json
                $project = Get-PropertyValue (Get-PropertyValue (Get-PropertyValue $parsed 'data') 'repositoryOwner') 'projectV2'
                if ($null -eq $project)
                {
                    $facts.projectError = 'GitHub shows this account no such Project'
                }
                else
                {
                    $facts.projectFound = $true
                    $facts.projectCanUpdate = [bool](Get-PropertyValue $project 'viewerCanUpdate' $false)
                }
            }
        }
    }

    $report = Get-DeveloperStatusReport -Config $config -Facts $facts
    Write-Output (ConvertTo-JsonText ([pscustomobject]@{
                root = $Root.Replace('\', '/')
                login = $report.login
                ready = $report.ready
                forYou = $report.forYou
                forTheTeam = $report.forTheTeam
                checks = $report.checks
            }))
    exit 0
}
catch
{
    Write-Output "heavyflow: $($_.Exception.Message)"
    exit 1
}
