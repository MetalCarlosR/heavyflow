# The project's trackers are consistent on their own, before any issue
# exists: every tracker document exists, every row of an item table starts
# with a tracker ID and has as many cells as the table has columns, IDs are
# unique, every dependency names an existing item, no dependency chain leads
# back to its start, and every milestone is one the config lists. Needs no
# GitHub. Keep this file ASCII-only.

function Test-TrackerIntegrity
{
    param(
        [Parameter(Mandatory = $true)] [string] $Root,
        $Rules = $null,
        [hashtable] $Context = @{}
    )

    $config = Get-CheckConfig $Context
    $idPattern = [string]$config.tracker.idPattern
    $rowPattern = '^\|\s*(?:' + $idPattern + ')\s*\|'
    $findings = @()

    # Table shape, read line by line.
    foreach ($file in @($config.tracker.files))
    {
        $relative = ([string]$file).Replace('\', '/')
        $path = Join-Path $Root $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf))
        {
            $findings += New-Finding -Check 'TrackerIntegrity' -File $relative -Line 0 `
                -Message 'tracker document listed in the config does not exist'
            continue
        }
        $lines = @(Get-Content -LiteralPath $path -Encoding UTF8)
        $columnCount = 0
        for ($index = 0; $index -lt $lines.Count; $index++)
        {
            $text = $lines[$index]
            if ($text -match '^\|\s*ID\s*\|')
            {
                $columnCount = (Split-MarkdownRow $text).Length
                continue
            }
            if ($text -notmatch '^\|')
            {
                # A line that is not a table row ends the table.
                $columnCount = 0
                continue
            }
            if (($columnCount -eq 0) -or ($text -match '^\|\s*:?-{3,}'))
            {
                continue
            }
            if ($text -cnotmatch $rowPattern)
            {
                $findings += New-Finding -Check 'TrackerIntegrity' -File $relative -Line ($index + 1) `
                    -Message "row does not start with a tracker ID; IDs look like $idPattern"
                continue
            }
            $cellCount = (Split-MarkdownRow $text).Length
            if ($cellCount -ne $columnCount)
            {
                $findings += New-Finding -Check 'TrackerIntegrity' -File $relative -Line ($index + 1) `
                    -Message "row has $cellCount cells, but the table has $columnCount columns; a cell must not contain '|'"
            }
        }
    }

    $items = @(Get-ProjectTrackerItem -Config $config -Root $Root)

    # Unique IDs.
    $itemById = @{}
    foreach ($item in $items)
    {
        if ($itemById.ContainsKey($item.Id))
        {
            $first = $itemById[$item.Id]
            $findings += New-Finding -Check 'TrackerIntegrity' -File $item.File -Line $item.Line `
                -Message "$($item.Id) is already defined at $($first.File):$($first.Line)"
            continue
        }
        $itemById[$item.Id] = $item
    }

    # Dependencies name existing items.
    foreach ($item in $items)
    {
        foreach ($dependency in @($item.DependsOn))
        {
            if (-not $itemById.ContainsKey($dependency))
            {
                $findings += New-Finding -Check 'TrackerIntegrity' -File $item.File -Line $item.Line `
                    -Message "$($item.Id) depends on '$dependency', which is not a tracker item"
            }
        }
    }

    # No dependency cycles. Each cycle is reported once, at its first item in
    # file order. state: 1 while an item is on the current path, 2 when done.
    $state = @{}
    $reported = @{}
    foreach ($start in $items)
    {
        if ($state.ContainsKey($start.Id))
        {
            continue
        }
        $path = New-Object System.Collections.ArrayList
        $pending = New-Object System.Collections.Stack
        $pending.Push(@($start.Id, 0))
        [void]$path.Add($start.Id)
        $state[$start.Id] = 1
        while ($pending.Count -gt 0)
        {
            $frame = $pending.Pop()
            $currentId = $frame[0]
            $position = $frame[1]
            $dependencies = @($itemById[$currentId].DependsOn | Where-Object { $itemById.ContainsKey($_) })
            if ($position -ge $dependencies.Count)
            {
                $state[$currentId] = 2
                $path.RemoveAt($path.Count - 1)
                continue
            }
            $pending.Push(@($currentId, ($position + 1)))
            $next = $dependencies[$position]
            if (-not $state.ContainsKey($next))
            {
                $state[$next] = 1
                [void]$path.Add($next)
                $pending.Push(@($next, 0))
            }
            elseif ($state[$next] -eq 1)
            {
                $cycle = @($path[$path.IndexOf($next)..($path.Count - 1)])
                $key = (@($cycle | Sort-Object) -join ',')
                if (-not $reported.ContainsKey($key))
                {
                    $reported[$key] = $true
                    $first = $items | Where-Object { $cycle -contains $_.Id } | Select-Object -First 1
                    $findings += New-Finding -Check 'TrackerIntegrity' -File $first.File -Line $first.Line `
                        -Message "dependency cycle: $(($cycle + $next) -join ' -> ')"
                }
            }
        }
    }

    # Milestones are ones the config lists, when it lists any.
    $milestones = @(@($config.tracker.milestones) | ForEach-Object { [string](Get-PropertyValue $_ 'name' '') } | Where-Object { $_ })
    if ($milestones.Count -gt 0)
    {
        foreach ($item in $items)
        {
            if ($milestones -cnotcontains $item.Milestone)
            {
                $findings += New-Finding -Check 'TrackerIntegrity' -File $item.File -Line $item.Line `
                    -Message "$($item.Id) is in milestone '$($item.Milestone)', which the config does not list ($($milestones -join ', '))"
            }
        }
    }

    return $findings
}
