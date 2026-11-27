<#
.SYNOPSIS
Claude Code PreToolUse hook that blocks edits to the paths a project protects.

.DESCRIPTION
Reads the hook input from standard input as UTF-8 and blocks, with exit code
2 and a message naming the rule, any edit or write to a path that matches one
of the rules in protectedPaths of the project's .claude/heavyflow.json:

    "protectedPaths": [
      { "pattern": "out/", "reason": "out/ holds build output; change the sources instead." },
      { "pattern": "*.generated.cs", "reason": "Generated files are rewritten by the build." }
    ]

A pattern is matched, without regard to case, against the path relative to
the checkout that contains the file:
  - "folder/" covers the folder and everything in it;
  - a pattern with * or ? is a wildcard over the whole relative path, and *
    also matches across folders, so "*.generated.cs" covers every such file;
  - anything else names one file, or a folder and everything in it.

The path is resolved to a full path, including any ".." segments. Its
checkout is found by walking up from the file:
  - the nearest Git worktree, whose .git file points into
    <repository>/.git/worktrees/<name>;
  - otherwise the project folder (CLAUDE_PROJECT_DIR) when the file is
    inside it, even if an enclosing repository exists above it;
  - otherwise the outermost folder with a .git entry.
Submodules, whose .git file points into .git/modules/ or
.git/worktrees/<name>/modules/, are never checkouts for this purpose, so
their files are matched relative to the repository that contains them.

Only this project's checkouts are protected: the project folder, the
worktrees of the project's repository, and that repository's main checkout.
Other repositories on the machine, and paths outside any checkout, are
allowed. Without CLAUDE_PROJECT_DIR, every checkout is treated as the
project's.

The rules are read from the checkout that contains the file, or from the
project folder when that checkout has no config. A project with no config or
no rules allows everything.

If the path cannot be resolved, or the config cannot be read, the edit is
blocked: failing closed is safer than letting an unknown path through. The
config file itself can always be edited, so a broken config can be repaired.

This file comes from the heavyflow plugin. Change the rules in the config,
not here; the plugin's bootstrap can refresh this file.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$configFile = '.claude/heavyflow.json'

function Get-NormalizedPath
{
    param([string] $Path)

    return [System.IO.Path]::GetFullPath($Path).Replace('\', '/').TrimEnd('/')
}

function Test-SamePath
{
    param([string] $Left, [string] $Right)

    return [string]::Equals($Left, $Right, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-Checkout
{
    # Describes the .git entry of a folder:
    #   Kind 'worktree'   a .git file pointing into <repository>/.git/worktrees/<name>
    #   Kind 'submodule'  a .git file pointing into .git/modules/ or
    #                     .git/worktrees/<name>/modules/
    #   Kind 'repository' a .git folder, or any other .git file
    #   Kind ''           no .git entry
    # CommonGitDirectory is the repository's .git folder, for worktrees and
    # repositories with a .git folder.
    param([string] $Folder)

    $result = [pscustomobject]@{ Kind = ''; CommonGitDirectory = '' }
    $gitPath = Join-Path $Folder '.git'
    if (Test-Path -LiteralPath $gitPath -PathType Container)
    {
        $result.Kind = 'repository'
        $result.CommonGitDirectory = Get-NormalizedPath $gitPath
        return $result
    }
    if (-not (Test-Path -LiteralPath $gitPath -PathType Leaf))
    {
        return $result
    }

    $result.Kind = 'repository'
    $content = [System.IO.File]::ReadAllText($gitPath)
    if ($content -notmatch '(?m)^gitdir:\s*(.+?)\s*$')
    {
        return $result
    }
    $gitDirectory = $Matches[1].Replace('\', '/')
    if (-not [System.IO.Path]::IsPathRooted($gitDirectory))
    {
        $gitDirectory = Join-Path $Folder $gitDirectory
    }
    $gitDirectory = Get-NormalizedPath $gitDirectory

    if (($gitDirectory -match '/\.git/modules/') -or ($gitDirectory -match '/\.git/worktrees/[^/]+/modules/'))
    {
        $result.Kind = 'submodule'
    }
    elseif ($gitDirectory -match '^(.*/\.git)/worktrees/[^/]+$')
    {
        $result.Kind = 'worktree'
        $result.CommonGitDirectory = $Matches[1]
    }
    return $result
}

function Test-ProtectedPattern
{
    # Whether a checkout-relative path, already in lower case with forward
    # slashes, matches one rule pattern.
    param([string] $RelativePath, [string] $Pattern)

    $normalized = $Pattern.Replace('\', '/').ToLowerInvariant()
    while ($normalized.StartsWith('./'))
    {
        $normalized = $normalized.Substring(2)
    }
    if (-not $normalized.Trim('/'))
    {
        return $false
    }
    if ($normalized.EndsWith('/'))
    {
        $folder = $normalized.TrimEnd('/')
        return (($RelativePath -eq $folder) -or $RelativePath.StartsWith("$folder/"))
    }
    if (($normalized.IndexOf('*') -ge 0) -or ($normalized.IndexOf('?') -ge 0))
    {
        $options = [System.Management.Automation.WildcardOptions]::IgnoreCase
        $wildcard = New-Object System.Management.Automation.WildcardPattern($normalized, $options)
        return $wildcard.IsMatch($RelativePath)
    }
    return (($RelativePath -eq $normalized) -or $RelativePath.StartsWith("$normalized/"))
}

$reader = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding($false)))
$inputText = $reader.ReadToEnd()
if (-not $inputText)
{
    exit 0
}
$hookInput = $inputText | ConvertFrom-Json

$path = $null
if ($null -ne $hookInput.PSObject.Properties['tool_input'])
{
    foreach ($fieldName in @('file_path', 'notebook_path'))
    {
        if ($null -ne $hookInput.tool_input.PSObject.Properties[$fieldName])
        {
            $path = [string]$hookInput.tool_input.$fieldName
            break
        }
    }
}
if (-not $path)
{
    exit 0
}

try
{
    # Resolve the full path. A relative path is relative to the project.
    $projectFolder = ''
    $projectGitDirectory = ''
    if ($env:CLAUDE_PROJECT_DIR)
    {
        $projectFolder = Get-NormalizedPath $env:CLAUDE_PROJECT_DIR
        $projectGitDirectory = (Get-Checkout $projectFolder).CommonGitDirectory
    }
    $base = $projectFolder
    if (-not $base)
    {
        $base = (Get-Location).Path
    }
    $candidate = $path.Replace('\', '/')
    if (-not [System.IO.Path]::IsPathRooted($candidate))
    {
        $candidate = Join-Path $base $candidate
    }
    $fullPath = Get-NormalizedPath $candidate

    # Find the checkout that contains the file, as the header describes.
    $root = $null
    $rootCheckout = $null
    $folder = [System.IO.Path]::GetDirectoryName($fullPath)
    while ($folder)
    {
        $checkout = Get-Checkout $folder
        if ($checkout.Kind -eq 'worktree')
        {
            $root = $folder
            $rootCheckout = $checkout
            break
        }
        if (($checkout.Kind -eq 'repository') -or ($checkout.Kind -eq 'submodule'))
        {
            $root = $folder
            $rootCheckout = $checkout
            if ($projectFolder -and (Test-SamePath (Get-NormalizedPath $folder) $projectFolder))
            {
                break
            }
        }
        $parent = [System.IO.Path]::GetDirectoryName($folder)
        if ((-not $parent) -or ($parent -eq $folder))
        {
            break
        }
        $folder = $parent
    }
    if (-not $root)
    {
        exit 0
    }
    $root = Get-NormalizedPath $root

    # Only this project's checkouts are protected.
    if ($projectFolder)
    {
        $isProject = Test-SamePath $root $projectFolder
        $isSameRepository = $projectGitDirectory -and $rootCheckout.CommonGitDirectory -and
            (Test-SamePath $rootCheckout.CommonGitDirectory $projectGitDirectory)
        if (-not ($isProject -or $isSameRepository))
        {
            exit 0
        }
    }

    $relative = $fullPath.Substring($root.Length).TrimStart('/')
}
catch
{
    [Console]::Error.WriteLine("Blocked by the heavyflow hook: could not resolve '$path' ($($_.Exception.Message)); blocked to be safe.")
    exit 2
}

# The config itself can always be edited.
if (Test-SamePath $relative $configFile)
{
    exit 0
}

# The rules: from the checkout that contains the file, else from the project.
$rules = @()
try
{
    $configPath = Join-Path $root $configFile
    if ((-not (Test-Path -LiteralPath $configPath -PathType Leaf)) -and $projectFolder)
    {
        $configPath = Join-Path $projectFolder $configFile
    }
    if (Test-Path -LiteralPath $configPath -PathType Leaf)
    {
        $config = [System.IO.File]::ReadAllText($configPath) | ConvertFrom-Json
        if (($null -ne $config) -and ($null -ne $config.PSObject.Properties['protectedPaths']) -and ($null -ne $config.protectedPaths))
        {
            $rules = @($config.protectedPaths)
        }
    }
}
catch
{
    [Console]::Error.WriteLine("Blocked by the heavyflow hook: $configFile could not be read ($($_.Exception.Message)); blocked to be safe. Repair that file first; it can always be edited.")
    exit 2
}

$lower = $relative.ToLowerInvariant()
foreach ($rule in $rules)
{
    if (($null -eq $rule) -or ($null -eq $rule.PSObject.Properties['pattern']) -or (-not $rule.pattern))
    {
        continue
    }
    if (Test-ProtectedPattern -RelativePath $lower -Pattern ([string]$rule.pattern))
    {
        $reason = 'This path is protected by the project.'
        if (($null -ne $rule.PSObject.Properties['reason']) -and $rule.reason)
        {
            $reason = [string]$rule.reason
        }
        [Console]::Error.WriteLine("Blocked by the heavyflow hook: $relative. $reason")
        exit 2
    }
}
exit 0
