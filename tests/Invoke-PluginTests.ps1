<#
.SYNOPSIS
Runs every test of the heavyflow plugin.

.DESCRIPTION
Runs, each as its own process:

  - the repository check fixtures (checks/Tests/Invoke-RepoCheckTests.ps1);
  - the script tests (tests/ScriptTests.ps1);
  - the protective hook's tests (templates/claude/hooks/Test-ProtectPaths.ps1);
  - the integration tests (tests/IntegrationTests.ps1), which run the scripts
    in a scratch project against a stand-in for the GitHub CLI;

and then checks the repository's own files: every PowerShell script is
ASCII-only without a byte-order mark, every JSON file parses, text files use
LF line endings and end with a newline, and no file's path is longer than 75
characters.

None of this needs a network or a GitHub account; the integration tests need
Git. Exits 1 when anything fails.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$powershell = (Get-Process -Id $PID).Path
$failedSuites = @()

function Invoke-Suite
{
    param([string] $Name, [string] $RelativePath)

    $path = Join-Path $repositoryRoot $RelativePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf))
    {
        Write-Output "== ${Name}: not present, skipped"
        return
    }
    Write-Output "== $Name"
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $lines = @(& $powershell -NoProfile -ExecutionPolicy Bypass -File $path 2>&1 | ForEach-Object { [string]$_ })
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousPreference
    # Show failures and the totals; passing cases stay quiet.
    foreach ($line in $lines)
    {
        if ($line -notmatch '^PASS ')
        {
            Write-Output "   $line"
        }
    }
    if ($exitCode -ne 0)
    {
        $script:failedSuites += $Name
    }
}

Invoke-Suite 'Repository check fixtures' 'checks/Tests/Invoke-RepoCheckTests.ps1'
Invoke-Suite 'Script tests' 'tests/ScriptTests.ps1'
Invoke-Suite 'Protective hook tests' 'templates/claude/hooks/Test-ProtectPaths.ps1'
Invoke-Suite 'Integration tests against the stand-in GitHub CLI' 'tests/IntegrationTests.ps1'

# The repository's own files.
Write-Output '== Repository files'
$problems = @()
# Windows refuses paths of 260 characters or more unless long paths are
# switched on, and Claude Code clones the plugin into a folder below the
# user's profile. Short paths here leave room for a long profile folder.
$longestPathAllowed = 75
$files = @(Get-ChildItem -LiteralPath $repositoryRoot -Recurse -File | Where-Object {
        $_.FullName.Substring($repositoryRoot.Length + 1).Replace('\', '/') -notmatch '^(\.git|tests/Output)/'
    })
foreach ($file in $files)
{
    $relative = $file.FullName.Substring($repositoryRoot.Length + 1).Replace('\', '/')
    if ($relative.Length -gt $longestPathAllowed)
    {
        $problems += "${relative}: its path has $($relative.Length) characters, more than $longestPathAllowed; shorten a folder or file name"
    }
    $extension = $file.Extension.ToLowerInvariant()
    $isText = @('.ps1', '.md', '.json', '.yml', '.yaml', '.txt') -contains $extension
    if ((-not $isText) -and ($file.Name -notmatch '^(LICENSE|\.gitattributes|\.gitignore|\.editorconfig)$'))
    {
        continue
    }
    $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
    if (($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF))
    {
        $problems += "${relative}: starts with a byte-order mark"
    }
    if ([array]::IndexOf($bytes, [byte]13) -ge 0)
    {
        $problems += "${relative}: has CR line endings; text files use LF"
    }
    if (($bytes.Length -gt 0) -and ($bytes[$bytes.Length - 1] -ne 10))
    {
        $problems += "${relative}: does not end with a newline"
    }
    if ($extension -eq '.ps1')
    {
        for ($index = 0; $index -lt $bytes.Length; $index++)
        {
            if ($bytes[$index] -gt 127)
            {
                $problems += "${relative}: has a non-ASCII character at byte $index; Windows PowerShell 5.1 would misread it"
                break
            }
        }
    }
    if ($extension -eq '.json')
    {
        try
        {
            [void]([System.IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json)
        }
        catch
        {
            $problems += "${relative}: is not valid JSON"
        }
    }
}
foreach ($problem in $problems)
{
    Write-Output "   $problem"
}
Write-Output "   $($files.Count) files looked at, $($problems.Count) problem(s)"
if ($problems.Count -gt 0)
{
    $failedSuites += 'Repository files'
}

# The hooks module's own tests run in Claude Code's test kit, so they need
# the claude command; without it they are skipped, and said to be.
Write-Output '== Next tasks pane (Claude Code plugin tests)'
$claude = Get-Command -Name 'claude' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -eq $claude)
{
    Write-Output '   skipped: the claude command is not on PATH'
}
else
{
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $paneOutput = @(& $claude.Path plugin test $repositoryRoot 2>&1 | ForEach-Object { [string]$_ })
    $paneExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousPreference
    $paneTotals = @($paneOutput | Where-Object { $_ -match '^\s*\d+ (pass|fail)\s*$' } | ForEach-Object { $_.Trim() })
    if ($paneExitCode -ne 0)
    {
        foreach ($line in $paneOutput)
        {
            Write-Output "   $line"
        }
        $failedSuites += 'Next tasks pane'
    }
    elseif ($paneTotals.Count -eq 0)
    {
        Write-Output '   skipped: this Claude Code has no plugin test command'
    }
    else
    {
        Write-Output "   $($paneTotals -join ', ')"
    }
}

if ($failedSuites.Count -gt 0)
{
    Write-Output "FAILED: $($failedSuites -join ', ')"
    exit 1
}
Write-Output 'All tests passed'
exit 0
