# A project check: no text file under Source contains the marker that the
# rule data names.

function Test-NoMarker
{
    param(
        [Parameter(Mandatory = $true)] [string] $Root,
        $Rules = $null,
        [hashtable] $Context = @{}
    )

    $findings = @()
    foreach ($file in Get-RepoFile -Root $Root -Under 'Source' -Include @('*.txt'))
    {
        foreach ($line in @(Get-MarkerLine -Path (Join-Path $Root $file) -Marker ([string]$Rules.marker)))
        {
            $findings += New-Finding -Check 'NoMarker' -File $file -Line $line -Message "contains $($Rules.marker)"
        }
    }
    return $findings
}
