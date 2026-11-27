<#
.SYNOPSIS
Builds the stand-in GitHub CLI into a folder: a small gh.exe that starts
FakeGh.ps1, and a copy of that script beside it.

.DESCRIPTION
A real executable is needed because Git Bash finds "gh" only as gh or gh.exe,
never as a .cmd or .ps1 file. The launcher passes its arguments on unchanged
and returns the script's exit code.

Put the output folder first on PATH, and set HEAVYFLOW_FAKE_GH_STATE to a
state file, to make every "gh" call in that environment use the stand-in.

Needs Windows PowerShell 5.1, which compiles the launcher with the .NET
Framework's C# compiler. Keep this file ASCII-only.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string] $Output
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$source = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;

public static class FakeGhLauncher
{
    // Quotes one argument by the rules Windows programs parse command lines with.
    private static string Quote(string argument)
    {
        if (argument.Length > 0 && argument.IndexOfAny(new[] { ' ', '\t', '\n', '\v', '"' }) < 0)
        {
            return argument;
        }
        var result = new StringBuilder();
        result.Append('"');
        for (int index = 0; ; index++)
        {
            int backslashes = 0;
            while (index < argument.Length && argument[index] == '\\')
            {
                index++;
                backslashes++;
            }
            if (index == argument.Length)
            {
                result.Append('\\', backslashes * 2);
                break;
            }
            if (argument[index] == '"')
            {
                result.Append('\\', backslashes * 2 + 1);
                result.Append('"');
            }
            else
            {
                result.Append('\\', backslashes);
                result.Append(argument[index]);
            }
        }
        result.Append('"');
        return result.ToString();
    }

    public static int Main(string[] arguments)
    {
        string folder = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        var commandLine = new StringBuilder("-NoProfile -ExecutionPolicy Bypass -File ");
        commandLine.Append(Quote(Path.Combine(folder, "FakeGh.ps1")));
        foreach (string argument in arguments)
        {
            commandLine.Append(' ');
            commandLine.Append(Quote(argument));
        }
        var start = new ProcessStartInfo("powershell.exe", commandLine.ToString());
        start.UseShellExecute = false;
        using (Process process = Process.Start(start))
        {
            process.WaitForExit();
            return process.ExitCode;
        }
    }
}
'@

if (-not (Test-Path -LiteralPath $Output))
{
    New-Item -ItemType Directory -Path $Output -Force | Out-Null
}
$Output = [System.IO.Path]::GetFullPath($Output)
$executable = Join-Path $Output 'gh.exe'
if (Test-Path -LiteralPath $executable)
{
    Remove-Item -LiteralPath $executable -Force
}
Add-Type -TypeDefinition $source -OutputAssembly $executable -OutputType ConsoleApplication
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'FakeGh.ps1') -Destination (Join-Path $Output 'FakeGh.ps1') -Force
Write-Output "Built $executable"
