# Every relative link and anchor in the documents the config lists
# (documents.linkCheckRoots: folders, searched for *.md, and single files)
# resolves. Keep this file ASCII-only.

function Test-DocumentationLinks
{
    param(
        [Parameter(Mandatory = $true)] [string] $Root,
        $Rules = $null,
        [hashtable] $Context = @{}
    )

    $config = Get-CheckConfig $Context
    $files = @()
    foreach ($entry in @($config.documents.linkCheckRoots))
    {
        $relative = ([string]$entry).Replace('\', '/').Trim('/')
        if (-not $relative)
        {
            continue
        }
        $full = Join-Path $Root $relative
        if (Test-Path -LiteralPath $full -PathType Container)
        {
            $files += @(Get-RepoFile -Root $Root -Under $relative -Include @('*.md'))
        }
        elseif (Test-Path -LiteralPath $full -PathType Leaf)
        {
            $files += $relative
        }
    }
    $files = @($files | Select-Object -Unique)

    $anchorCache = @{}
    $findings = @()
    foreach ($file in $files)
    {
        $lines = Get-MarkdownLine -Path (Join-Path $Root $file)
        $folder = ''
        if ($file.Contains('/'))
        {
            $folder = $file.Substring(0, $file.LastIndexOf('/'))
        }
        for ($index = 0; $index -lt $lines.Count; $index++)
        {
            # Ignore inline code, which may show link syntax as an example.
            $text = [regex]::Replace($lines[$index], '`[^`]*`', '')
            foreach ($link in [regex]::Matches($text, '\]\(([^)\s]+)\)'))
            {
                $target = $link.Groups[1].Value
                if ($target -match '^[a-zA-Z][a-zA-Z0-9+.-]*:')
                {
                    continue
                }
                $pathPart = $target
                $anchor = ''
                $hashIndex = $target.IndexOf('#')
                if ($hashIndex -ge 0)
                {
                    $pathPart = $target.Substring(0, $hashIndex)
                    $anchor = $target.Substring($hashIndex + 1)
                }
                $pathPart = [System.Uri]::UnescapeDataString($pathPart)

                $resolved = $file
                if ($pathPart)
                {
                    $combined = $pathPart
                    if ($folder)
                    {
                        $combined = "$folder/$pathPart"
                    }
                    $parts = New-Object System.Collections.ArrayList
                    foreach ($part in $combined.Split('/'))
                    {
                        if ($part -eq '..')
                        {
                            if ($parts.Count -gt 0)
                            {
                                $parts.RemoveAt($parts.Count - 1)
                            }
                        }
                        elseif ($part -and ($part -ne '.'))
                        {
                            [void]$parts.Add($part)
                        }
                    }
                    $resolved = $parts -join '/'
                }

                $fullPath = Join-Path $Root $resolved
                if (-not (Test-Path -LiteralPath $fullPath))
                {
                    $findings += New-Finding -Check 'DocumentationLinks' -File $file -Line ($index + 1) `
                        -Message "link target '$target' does not exist"
                    continue
                }
                if ($anchor -and $resolved.EndsWith('.md'))
                {
                    if (-not $anchorCache.ContainsKey($resolved))
                    {
                        $anchorCache[$resolved] = Get-MarkdownAnchor -Path $fullPath
                    }
                    if ($anchorCache[$resolved] -notcontains $anchor.ToLowerInvariant())
                    {
                        $findings += New-Finding -Check 'DocumentationLinks' -File $file -Line ($index + 1) `
                            -Message "anchor '#$anchor' does not exist in $resolved"
                    }
                }
            }
        }
    }
    return $findings
}
