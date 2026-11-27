# A minimal test harness shared by the plugin's test scripts: named cases,
# assertions that collect problems instead of stopping, and a final count.
# The script that loads it may define $Filter to run only matching cases.
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.

Set-StrictMode -Version 2.0

$script:Passed = 0
$script:Failed = 0
$script:Problems = @()

function Assert-Equal
{
    param($Expected, $Actual, [string] $What)

    if ([string]$Expected -cne [string]$Actual)
    {
        $script:Problems += "${What}: expected '$Expected', got '$Actual'"
    }
}

function Assert-True
{
    param($Condition, [string] $What)

    if (-not $Condition)
    {
        $script:Problems += "${What}: expected true"
    }
}

function Assert-Contains
{
    # One of the texts contains the fragment.
    param([string[]] $Texts, [string] $Fragment, [string] $What)

    # A plain substring test: -like would read [ and ] as wildcards.
    if (@($Texts | Where-Object { ([string]$_).Contains($Fragment) }).Count -eq 0)
    {
        $script:Problems += "${What}: nothing contains '$Fragment' in: $($Texts -join ' | ')"
    }
}

function Test-Case
{
    param([string] $Name, [scriptblock] $Body)

    $filterVariable = Get-Variable -Name 'Filter' -Scope Script -ErrorAction SilentlyContinue
    if (($null -ne $filterVariable) -and $filterVariable.Value -and ($Name -notlike "*$($filterVariable.Value)*"))
    {
        return
    }
    $script:Problems = @()
    try
    {
        & $Body
    }
    catch
    {
        $script:Problems += "error: $($_.Exception.Message)"
    }
    if ($script:Problems.Count -eq 0)
    {
        $script:Passed++
        Write-Output "PASS $Name"
    }
    else
    {
        $script:Failed++
        Write-Output "FAIL $Name"
        foreach ($problem in $script:Problems)
        {
            Write-Output "    $problem"
        }
    }
}

function Write-TestTotal
{
    Write-Output "$($script:Passed) passed, $($script:Failed) failed"
}

function Get-TestExitCode
{
    # 1 when a case failed or none ran. Kept apart from Write-TestTotal: a
    # function's printed text and its return value share one output, so a
    # single function would hand the caller both.
    if (($script:Failed -gt 0) -or (($script:Passed + $script:Failed) -eq 0))
    {
        return 1
    }
    return 0
}
