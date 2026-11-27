# Helpers shared by this project's checks. The entry script loads it first.

function Get-MarkerLine
{
    param([string] $Path, [string] $Marker)

    $numbers = @()
    $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8)
    for ($index = 0; $index -lt $lines.Count; $index++)
    {
        if ($lines[$index].Contains($Marker))
        {
            $numbers += ($index + 1)
        }
    }
    return $numbers
}
