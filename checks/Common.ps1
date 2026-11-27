# Helpers for the repository checks: findings, file listing, and Markdown.
# The entry script and the test runner load scripts/Common.ps1 first, which
# provides the config, tracker parsing, and the GitHub CLI helpers.
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.

Set-StrictMode -Version 2.0

# Folders never scanned. The entry script replaces this list with the
# project's checks.excludedPaths. An entry without a slash matches a folder of
# that name at any depth; an entry with a slash matches that one folder.
# Nested checkouts, such as Git worktrees inside the repository, are always
# skipped: any folder below the root that contains a .git entry.
$script:CheckExcludedPaths = @('.git', 'out', 'build', 'node_modules')

function Set-CheckExcludedPath
{
    param([string[]] $Paths = @())

    $script:CheckExcludedPaths = @($Paths | ForEach-Object { ([string]$_).Replace('\', '/').Trim('/') } | Where-Object { $_ })
}

function New-Finding
{
    param(
        [Parameter(Mandatory = $true)] [string] $Check,
        [Parameter(Mandatory = $true)] [AllowEmptyString()] [string] $File,
        [int] $Line = 0,
        [Parameter(Mandatory = $true)] [string] $Message
    )

    return [pscustomobject]@{
        Check = $Check
        File = $File.Replace('\', '/')
        Line = $Line
        Message = $Message
    }
}

function Get-RelativePath
{
    param([string] $Root, [string] $Path)

    $rootFull = [System.IO.Path]::GetFullPath($Root).Replace('\', '/').TrimEnd('/')
    $pathFull = [System.IO.Path]::GetFullPath($Path).Replace('\', '/')
    return $pathFull.Substring($rootFull.Length + 1)
}

function Test-CheckExcludedPath
{
    param([string] $RelativePath)

    $name = $RelativePath.Substring($RelativePath.LastIndexOf('/') + 1)
    foreach ($excluded in $script:CheckExcludedPaths)
    {
        if ($excluded.Contains('/'))
        {
            if ($RelativePath -eq $excluded)
            {
                return $true
            }
        }
        elseif ($name -eq $excluded)
        {
            return $true
        }
    }
    return $false
}

function Get-RepoFile
{
    # Repository-relative paths, with forward slashes, of the files whose
    # names match one of the -Include wildcards, below -Under or the root.
    param(
        [Parameter(Mandatory = $true)] [string] $Root,
        [Parameter(Mandatory = $true)] [string[]] $Include,
        [string] $Under = ''
    )

    $start = $Root
    if ($Under)
    {
        $start = Join-Path $Root $Under
    }
    if (-not (Test-Path -LiteralPath $start -PathType Container))
    {
        return @()
    }

    $results = New-Object System.Collections.ArrayList
    $pending = New-Object System.Collections.Stack
    $pending.Push([System.IO.Path]::GetFullPath($start))
    while ($pending.Count -gt 0)
    {
        $directory = $pending.Pop()
        foreach ($file in [System.IO.Directory]::GetFiles($directory))
        {
            $name = [System.IO.Path]::GetFileName($file)
            foreach ($pattern in $Include)
            {
                if ($name -like $pattern)
                {
                    [void]$results.Add((Get-RelativePath $Root $file))
                    break
                }
            }
        }
        foreach ($child in [System.IO.Directory]::GetDirectories($directory))
        {
            $relative = Get-RelativePath $Root $child
            $isNestedCheckout = Test-Path -LiteralPath (Join-Path $child '.git')
            if ((-not (Test-CheckExcludedPath $relative)) -and (-not $isNestedCheckout))
            {
                $pending.Push($child)
            }
        }
    }
    return @($results | Sort-Object)
}

function Get-MarkdownLine
{
    # The file's lines with fenced code blocks blanked out, so headings and
    # links inside examples are ignored while line numbers hold.
    param([Parameter(Mandatory = $true)] [string] $Path)

    $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8)
    $inFence = $false
    for ($index = 0; $index -lt $lines.Count; $index++)
    {
        if ($lines[$index] -match '^\s*(```|~~~)')
        {
            $inFence = -not $inFence
            $lines[$index] = ''
            continue
        }
        if ($inFence)
        {
            $lines[$index] = ''
        }
    }
    return , $lines
}

function Get-MarkdownAnchor
{
    # GitHub-style heading anchors: lower case, punctuation removed, spaces to
    # hyphens, and -1, -2 appended to repeats.
    param([Parameter(Mandatory = $true)] [string] $Path)

    $anchors = New-Object System.Collections.ArrayList
    $seen = @{}
    # Get-MarkdownLine returns its lines as one array; assign it before looping.
    $lines = Get-MarkdownLine -Path $Path
    foreach ($line in $lines)
    {
        if ($line -notmatch '^#{1,6}\s+(.+?)\s*#*\s*$')
        {
            continue
        }
        $slug = $Matches[1].ToLowerInvariant()
        $slug = [regex]::Replace($slug, '[^\p{L}\p{Nd}\s_-]', '')
        $slug = [regex]::Replace($slug, '\s', '-')
        if ($seen.ContainsKey($slug))
        {
            $seen[$slug]++
            [void]$anchors.Add("$slug-$($seen[$slug])")
        }
        else
        {
            $seen[$slug] = 0
            [void]$anchors.Add($slug)
        }
    }
    return , @($anchors)
}

function Get-CheckConfig
{
    # The project's config, which the entry script and the test runner put
    # into the context of every check.
    param([hashtable] $Context = @{})

    if ($Context.ContainsKey('Config') -and ($null -ne $Context['Config']))
    {
        return $Context['Config']
    }
    return (Get-HeavyflowDefault)
}

function Get-TrackerIssue
{
    # The repository's issues, for the checks that need GitHub: from -Context
    # Issues in tests, otherwise from gh. Returns $null when gh is missing,
    # signed out, or fails.
    param([hashtable] $Context = @{}, [string] $Root = '')

    if ($Context.ContainsKey('Issues'))
    {
        return , @($Context['Issues'])
    }
    if ($Context.ContainsKey('GhAvailable') -and -not $Context['GhAvailable'])
    {
        return $null
    }
    $arguments = @('issue', 'list', '--state', 'all', '--limit', '2000', '--json', 'number,title,body,milestone')
    $config = Get-CheckConfig $Context
    if ((Test-ConfigValueSet $config.repository.owner) -and (Test-ConfigValueSet $config.repository.name))
    {
        $arguments += @('--repo', "$($config.repository.owner)/$($config.repository.name)")
    }
    try
    {
        $issues = Invoke-GhJson -Location $Root -Arguments $arguments
    }
    catch
    {
        return $null
    }
    return , @($issues)
}
