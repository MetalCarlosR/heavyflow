<#
.SYNOPSIS
Runs the repository check fixtures.

.DESCRIPTION
Each folder under Fixtures/<Group>/<Case>/ holds a small fake project and an
Expected.json file:

  { "Function": "<name>", "Arguments": { ... }, "Findings": [ ... ] }
  { "Function": "<name>", "Arguments": { ... }, "Result": [ ... ] }
  { "Script": "<file>", "Arguments": [ ... ], "ExitCode": <n>, "OutputContains": "..." }

Arguments named Path or Root are resolved relative to the case folder.
Test-* functions also receive -Rules, the case's Rules.json if present, and
-Context: the Context argument as a hashtable, to which the runner adds
Config, the case's .claude/heavyflow.json with defaults applied, or the
defaults alone when the case has no config.

"Findings" lists the expected findings by Check, File, and Line, in any
order; an optional MessageContains must appear in the message. "Result"
lists expected objects in order; only the properties given are compared.

A "Script" case runs that script from the checks folder as its own process,
with the Arguments list, in which {CaseDirectory} stands for the case folder,
and compares its exit code and output.

"CreateFiles" maps case-relative paths to contents for files that Git cannot
store, such as a nested worktree's .git file. They are written before the
case runs and removed afterwards.

  -Filter <text>   run only the cases whose name contains the text

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [string] $Filter = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$testsRoot = $PSScriptRoot
$checksRoot = Split-Path -Parent $testsRoot

. (Join-Path (Join-Path (Split-Path -Parent $checksRoot) 'scripts') 'Common.ps1')
. (Join-Path $checksRoot 'Common.ps1')
foreach ($checkFile in Get-ChildItem -LiteralPath (Join-Path $checksRoot 'Checks') -Filter '*.ps1')
{
    . $checkFile.FullName
}

function ConvertTo-ContextTable
{
    # The Context argument as a hashtable. Its values stay as parsed from
    # JSON, the same shape the GitHub CLI's output has.
    param($InputObject)

    $table = @{}
    if ($null -ne $InputObject)
    {
        foreach ($property in $InputObject.PSObject.Properties)
        {
            $table[$property.Name] = $property.Value
        }
    }
    return $table
}

function Test-ValueEqual
{
    param($Expected, $Actual)

    if ($null -eq $Expected)
    {
        return ($null -eq $Actual)
    }
    if (($Expected -is [System.Collections.IEnumerable]) -and -not ($Expected -is [string]))
    {
        $expectedItems = @($Expected)
        $actualItems = @($Actual)
        if ($expectedItems.Count -ne $actualItems.Count)
        {
            return $false
        }
        for ($index = 0; $index -lt $expectedItems.Count; $index++)
        {
            if (-not (Test-ValueEqual $expectedItems[$index] $actualItems[$index]))
            {
                return $false
            }
        }
        return $true
    }
    if ($null -eq $Actual)
    {
        return $false
    }
    return ([string]$Expected -ceq [string]$Actual)
}

function Compare-Result
{
    param($Expected, $Actual)

    $problems = @()
    $expectedItems = @($Expected)
    $actualItems = @($Actual)
    if ($expectedItems.Count -ne $actualItems.Count)
    {
        $problems += "expected $($expectedItems.Count) item(s), got $($actualItems.Count)"
        return $problems
    }
    for ($index = 0; $index -lt $expectedItems.Count; $index++)
    {
        $expectedItem = $expectedItems[$index]
        $actualItem = $actualItems[$index]
        foreach ($property in $expectedItem.PSObject.Properties)
        {
            $actualValue = $null
            if ($null -ne $actualItem.PSObject.Properties[$property.Name])
            {
                $actualValue = $actualItem.($property.Name)
            }
            if (-not (Test-ValueEqual $property.Value $actualValue))
            {
                $problems += "item $index $($property.Name): expected '$($property.Value -join ',')', got '$($actualValue -join ',')'"
            }
        }
    }
    return $problems
}

function Compare-Finding
{
    param($Expected, $Actual)

    $problems = @()
    $expectedItems = @($Expected)
    $remaining = New-Object System.Collections.ArrayList
    foreach ($finding in @($Actual))
    {
        [void]$remaining.Add($finding)
    }
    foreach ($expectedFinding in $expectedItems)
    {
        $match = $null
        foreach ($candidate in $remaining)
        {
            $sameCheck = ($candidate.Check -ceq $expectedFinding.Check)
            $sameFile = ($candidate.File -ceq $expectedFinding.File)
            $sameLine = ([int]$candidate.Line -eq [int]$expectedFinding.Line)
            $messageOk = $true
            if ($null -ne $expectedFinding.PSObject.Properties['MessageContains'])
            {
                $messageOk = ($candidate.Message -like "*$($expectedFinding.MessageContains)*")
            }
            if ($sameCheck -and $sameFile -and $sameLine -and $messageOk)
            {
                $match = $candidate
                break
            }
        }
        if ($null -eq $match)
        {
            $problems += "missing finding $($expectedFinding.Check) $($expectedFinding.File):$($expectedFinding.Line)"
        }
        else
        {
            [void]$remaining.Remove($match)
        }
    }
    foreach ($extra in $remaining)
    {
        $problems += "unexpected finding $($extra.Check) $($extra.File):$($extra.Line): $($extra.Message)"
    }
    return $problems
}

function Invoke-ScriptCase
{
    # Runs a script from the checks folder as its own process and compares
    # its exit code and output.
    param($Expected, [string] $CaseDirectory)

    $problems = @()
    $scriptArguments = @()
    foreach ($argument in @($Expected.Arguments))
    {
        $scriptArguments += ([string]$argument).Replace('{CaseDirectory}', $CaseDirectory)
    }
    $powershell = (Get-Process -Id $PID).Path
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $output = (& $powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $checksRoot $Expected.Script) @scriptArguments 2>&1 |
        ForEach-Object { [string]$_ }) -join "`n"
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousPreference
    if ($exitCode -ne [int]$Expected.ExitCode)
    {
        $problems += "expected exit code $($Expected.ExitCode), got ${exitCode}: $output"
    }
    if ($null -ne $Expected.PSObject.Properties['OutputContains'] -and -not $output.Contains([string]$Expected.OutputContains))
    {
        $problems += "output does not contain '$($Expected.OutputContains)': $output"
    }
    return $problems
}

function Invoke-FunctionCase
{
    # Calls a check or helper function and compares its findings or result.
    param($Expected, [string] $CaseDirectory)

    $problems = @()
    $functionName = $Expected.Function
    if (-not (Get-Command -Name $functionName -CommandType Function -ErrorAction SilentlyContinue))
    {
        throw "function $functionName is not defined"
    }

    $arguments = @{}
    $root = $CaseDirectory
    if ($null -ne $Expected.PSObject.Properties['Arguments'])
    {
        foreach ($property in $Expected.Arguments.PSObject.Properties)
        {
            $value = $property.Value
            if (($property.Name -eq 'Path') -or ($property.Name -eq 'Root'))
            {
                $value = Join-Path $CaseDirectory $value
                if ($property.Name -eq 'Root')
                {
                    $root = $value
                }
            }
            elseif ($property.Name -eq 'Context')
            {
                $value = ConvertTo-ContextTable $value
            }
            $arguments[$property.Name] = $value
        }
    }
    if ($functionName -like 'Test-*')
    {
        $rules = New-Object psobject
        $rulesPath = Join-Path $CaseDirectory 'Rules.json'
        if (Test-Path -LiteralPath $rulesPath)
        {
            $rules = Get-Content -LiteralPath $rulesPath -Raw -Encoding UTF8 | ConvertFrom-Json
        }
        $arguments['Rules'] = $rules

        if (-not $arguments.ContainsKey('Context'))
        {
            $arguments['Context'] = @{}
        }
        $config = Read-HeavyflowConfig -Root $root
        if ($null -eq $config)
        {
            $config = Get-HeavyflowDefault
        }
        $arguments['Context']['Config'] = $config
        Set-CheckExcludedPath -Paths @($config.checks.excludedPaths)
    }

    $actual = @(& $functionName @arguments)

    if ($null -ne $Expected.PSObject.Properties['Findings'])
    {
        $problems += Compare-Finding $Expected.Findings $actual
    }
    if ($null -ne $Expected.PSObject.Properties['Result'])
    {
        $problems += Compare-Result $Expected.Result $actual
    }
    return $problems
}

$fixturesRoot = Join-Path $testsRoot 'Fixtures'
$caseFiles = @(Get-ChildItem -LiteralPath $fixturesRoot -Recurse -Filter 'Expected.json' | Sort-Object FullName)
$passed = 0
$failed = 0

foreach ($caseFile in $caseFiles)
{
    $caseDirectory = $caseFile.Directory.FullName
    $caseName = $caseDirectory.Substring($fixturesRoot.Length + 1).Replace('\', '/')
    if ($Filter -and ($caseName -notlike "*$Filter*"))
    {
        continue
    }

    $problems = @()
    try
    {
        $expected = Get-Content -LiteralPath $caseFile.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        $createdFiles = @()
        if ($null -ne $expected.PSObject.Properties['CreateFiles'])
        {
            foreach ($property in $expected.CreateFiles.PSObject.Properties)
            {
                $createdPath = Join-Path $caseDirectory $property.Name
                $createdFolder = Split-Path -Parent $createdPath
                if (-not (Test-Path -LiteralPath $createdFolder))
                {
                    New-Item -ItemType Directory -Path $createdFolder | Out-Null
                }
                [System.IO.File]::WriteAllText($createdPath, [string]$property.Value)
                $createdFiles += $createdPath
            }
        }
        try
        {
            if ($null -ne $expected.PSObject.Properties['Script'])
            {
                $problems += @(Invoke-ScriptCase $expected $caseDirectory)
            }
            else
            {
                $problems += @(Invoke-FunctionCase $expected $caseDirectory)
            }
        }
        finally
        {
            foreach ($createdPath in $createdFiles)
            {
                Remove-Item -LiteralPath $createdPath -Force -ErrorAction SilentlyContinue
            }
        }
    }
    catch
    {
        $problems += "error: $($_.Exception.Message)"
    }

    if ($problems.Count -eq 0)
    {
        $passed++
        Write-Output "PASS $caseName"
    }
    else
    {
        $failed++
        Write-Output "FAIL $caseName"
        foreach ($problem in $problems)
        {
            Write-Output "    $problem"
        }
    }
}

Write-Output "$passed passed, $failed failed"
if (($failed -gt 0) -or (($passed + $failed) -eq 0))
{
    exit 1
}
exit 0
