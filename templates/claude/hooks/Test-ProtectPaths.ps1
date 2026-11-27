<#
.SYNOPSIS
Tests the Protect-Paths hook by piping sample hook input into it.

.DESCRIPTION
Each case sends the JSON a PreToolUse hook receives and checks the exit
code: 2 blocks the edit, 0 allows it. Every case runs against a project
built in a temporary folder with its own rules, so the tests give the same
result wherever this file is kept: in the heavyflow plugin or in a project's
.claude/hooks folder.

Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.
#>
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$hookPath = Join-Path $PSScriptRoot 'Protect-Paths.ps1'
$powershell = (Get-Process -Id $PID).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

$rulesText = @'
{
  "version": 1,
  "protectedPaths": [
    { "pattern": "out/", "reason": "out/ holds build output; change the sources instead." },
    { "pattern": "ThirdParty/pinned/", "reason": "ThirdParty/pinned is a pinned submodule; change the pin instead." },
    { "pattern": "*.generated.txt", "reason": "Generated files are rewritten by the build." },
    { "pattern": "Settings/Locked.json", "reason": "Locked.json is maintained by hand by the developer." },
    { "pattern": "Vendor", "reason": "Vendor holds copied third-party code." }
  ]
}
'@

function New-ProjectFolder
{
    # A folder with a config; -GitDirectory makes it a repository, and
    # -GitFile gives it a .git file with that content instead.
    param([string] $Path, [string] $Config = $rulesText, [switch] $GitDirectory, [string] $GitFile = '')

    New-Item -ItemType Directory -Path (Join-Path $Path '.claude') -Force | Out-Null
    if ($Config)
    {
        [System.IO.File]::WriteAllText((Join-Path (Join-Path $Path '.claude') 'heavyflow.json'), $Config, $utf8)
    }
    if ($GitDirectory)
    {
        New-Item -ItemType Directory -Path (Join-Path $Path '.git') -Force | Out-Null
    }
    if ($GitFile)
    {
        [System.IO.File]::WriteAllText((Join-Path $Path '.git'), $GitFile, $utf8)
    }
    return $Path
}

$temporaryRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('HeavyflowHookTest' + [guid]::NewGuid().ToString('N'))

# The project: a repository with the rules above.
$project = New-ProjectFolder (Join-Path $temporaryRoot 'Project') -GitDirectory
$projectForward = $project.Replace('\', '/')
$projectGit = (Join-Path $project '.git').Replace('\', '/')

$cases = @(
    @{ Name = 'Absolute Windows path under a protected folder'; Path = (Join-Path $project 'ThirdParty\pinned\README.md'); Expected = 2 },
    @{ Name = 'Absolute forward-slash path under a protected folder'; Path = "$projectForward/ThirdParty/pinned/ports/x.json"; Expected = 2 },
    @{ Name = 'Relative path under a protected folder'; Path = 'out/build/x.txt'; Expected = 2 },
    @{ Name = 'The protected folder itself'; Path = 'out'; Expected = 2 },
    @{ Name = 'Wildcard at the root'; Path = 'Model.generated.txt'; Expected = 2 },
    @{ Name = 'Wildcard in a subfolder, in upper case'; Path = 'SOURCE/CORE/MODEL.GENERATED.TXT'; Expected = 2 },
    @{ Name = 'One named file'; Path = 'Settings/Locked.json'; Expected = 2 },
    @{ Name = 'A folder named without a trailing slash'; Path = 'Vendor/lib/a.c'; Expected = 2 },
    @{ Name = 'Notebook under a protected folder'; Field = 'notebook_path'; Path = 'out/x.ipynb'; Expected = 2 },
    @{ Name = 'Path through .. into a protected folder'; Path = 'Source/../out/x.txt'; Expected = 2 },
    @{ Name = 'Ordinary source file'; Path = 'Source/Core/Core.txt'; Expected = 0 },
    @{ Name = 'Absolute ordinary source file'; Path = (Join-Path $project 'Source\Core\Core.txt'); Expected = 0 },
    @{ Name = 'File whose name starts like a protected folder'; Path = 'outline.md'; Expected = 0 },
    @{ Name = 'Folder whose name starts like a protected folder'; Path = 'Vendors/list.txt'; Expected = 0 },
    @{ Name = 'Another file beside the named one'; Path = 'Settings/Open.json'; Expected = 0 },
    @{ Name = 'File that only resembles the wildcard'; Path = 'Model.generated.txt.bak'; Expected = 0 },
    @{ Name = 'The config file'; Path = '.claude/heavyflow.json'; Expected = 0 }
)

# A worktree of the project elsewhere, in a folder with a non-ASCII name: its
# own out/ is protected. The name is built from a character code so this file
# stays ASCII-only. Worktree .git files point into
# <repository>/.git/worktrees/<name>.
$worktree = New-ProjectFolder (Join-Path $temporaryRoot ('W' + [char]0x00F6 + 'rktree')) -GitFile "gitdir: $projectGit/worktrees/w1`n"
$cases += @{ Name = 'Out folder of a project worktree with a non-ASCII path'; Path = (Join-Path (Join-Path $worktree 'out') 'x.txt'); Expected = 2 }
# A session whose project folder is itself a worktree protects both that
# worktree and the repository's main checkout.
$cases += @{ Name = 'Project folder that is a worktree'; Path = (Join-Path (Join-Path $worktree 'out') 'x.txt'); Expected = 2; ProjectDirectory = $worktree }
$cases += @{ Name = 'Main checkout seen from a worktree project'; Path = (Join-Path $project 'Model.generated.txt'); Expected = 2; ProjectDirectory = $worktree }
# A worktree checked out at a commit that has no config yet uses the project's rules.
$bareWorktree = New-ProjectFolder (Join-Path $temporaryRoot 'BareWorktree') -Config '' -GitFile "gitdir: $projectGit/worktrees/w2`n"
$cases += @{ Name = 'Worktree without its own config'; Path = (Join-Path (Join-Path $bareWorktree 'out') 'x.txt'); Expected = 2 }

# Outside any checkout, and other repositories on the machine: not this project's.
$plainFolder = Join-Path $temporaryRoot 'Plain'
New-Item -ItemType Directory -Path $plainFolder | Out-Null
$cases += @{ Name = 'Out folder outside any checkout'; Path = (Join-Path (Join-Path $plainFolder 'out') 'x.txt'); Expected = 0 }
$unrelated = New-ProjectFolder (Join-Path $temporaryRoot 'Unrelated') -GitDirectory
$unrelatedWorktree = New-ProjectFolder (Join-Path $temporaryRoot 'UnrelatedWorktree') -GitFile "gitdir: $($unrelated.Replace('\', '/'))/.git/worktrees/u1`n"
$cases += @{ Name = 'Out folder of an unrelated repository'; Path = (Join-Path (Join-Path $unrelated 'out') 'x.txt'); Expected = 0 }
$cases += @{ Name = 'Generated file in a worktree of an unrelated repository'; Path = (Join-Path $unrelatedWorktree 'Other.generated.txt'); Expected = 0 }

# Submodules, whose .git file points into .git/modules/, inside the project
# and inside a worktree, where Git keeps them under .git/worktrees/<name>/modules/.
function New-SubmoduleFolder
{
    param([string] $Parent, [string] $GitDirectory)

    $folder = Join-Path (Join-Path $Parent 'ThirdParty') 'pinned'
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $folder '.git'), "gitdir: $GitDirectory`n", $utf8)
    return $folder
}
$projectSubmodule = New-SubmoduleFolder $project '../../.git/modules/ThirdParty/pinned'
$worktreeSubmodule = New-SubmoduleFolder $worktree "$projectGit/worktrees/w1/modules/ThirdParty/pinned"
$cases += @{ Name = 'Submodule file inside the project'; Path = (Join-Path $projectSubmodule 'README.md'); Expected = 2 }
$cases += @{ Name = 'Submodule file inside a worktree'; Path = (Join-Path $worktreeSubmodule 'README.md'); Expected = 2 }

# A repository stored below a folder named modules: its worktree is still a
# worktree, not a submodule.
$modulesProject = New-ProjectFolder (Join-Path (Join-Path $temporaryRoot 'modules') 'Project') -GitDirectory
$modulesWorktree = New-ProjectFolder (Join-Path $temporaryRoot 'ModulesWorktree') -GitFile "gitdir: $($modulesProject.Replace('\', '/'))/.git/worktrees/w3`n"
$cases += @{ Name = 'Worktree of a repository below a modules folder'; Path = (Join-Path (Join-Path $modulesWorktree 'out') 'x.txt'); Expected = 2; ProjectDirectory = $modulesProject }

# A project kept inside an enclosing repository protects its own out/.
$enclosing = New-ProjectFolder (Join-Path $temporaryRoot 'Enclosing') -Config '' -GitDirectory
$innerProject = New-ProjectFolder (Join-Path $enclosing 'Project') -GitDirectory
$cases += @{ Name = 'Project inside an enclosing repository'; Path = (Join-Path (Join-Path $innerProject 'out') 'x.txt'); Expected = 2; ProjectDirectory = $innerProject }

# Projects without rules allow everything.
$noConfig = New-ProjectFolder (Join-Path $temporaryRoot 'NoConfig') -Config '' -GitDirectory
$cases += @{ Name = 'Project without a config'; Path = 'out/x.txt'; Expected = 0; ProjectDirectory = $noConfig }
$noRules = New-ProjectFolder (Join-Path $temporaryRoot 'NoRules') -Config '{ "version": 1 }' -GitDirectory
$cases += @{ Name = 'Project whose config has no rules'; Path = 'out/x.txt'; Expected = 0; ProjectDirectory = $noRules }

# A config that cannot be read blocks edits, except to the config itself.
$broken = New-ProjectFolder (Join-Path $temporaryRoot 'Broken') -Config '{ "version": 1, ' -GitDirectory
$cases += @{ Name = 'Unreadable config blocks an edit'; Path = 'Source/a.txt'; Expected = 2; ProjectDirectory = $broken }
$cases += @{ Name = 'Unreadable config can itself be edited'; Path = '.claude/heavyflow.json'; Expected = 0; ProjectDirectory = $broken }

# A path Windows PowerShell 5.1 cannot resolve is blocked, not allowed. Newer
# .NET versions accept these characters, so the case runs on 5.1 only.
if ($PSVersionTable.PSEdition -eq 'Desktop')
{
    $cases += @{ Name = 'Path that cannot be resolved'; Path = 'Source/bad|name.txt'; Expected = 2 }
}

# Claude Code sends hook input as UTF-8; pipe it the same way.
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$failed = 0
foreach ($case in $cases)
{
    $env:CLAUDE_PROJECT_DIR = $project
    if ($case.ContainsKey('ProjectDirectory'))
    {
        $env:CLAUDE_PROJECT_DIR = $case.ProjectDirectory
    }
    $field = 'file_path'
    if ($case.ContainsKey('Field'))
    {
        $field = $case.Field
    }
    $toolInput = @{}
    $toolInput[$field] = $case.Path
    $json = @{ hook_event_name = 'PreToolUse'; tool_name = 'Edit'; tool_input = $toolInput } | ConvertTo-Json -Compress
    # Send non-ASCII characters as raw UTF-8, as Claude Code does, not as \u escapes.
    # [char]92 is a backslash; ConvertTo-Json may or may not escape the character.
    $json = $json.Replace(([string][char]92 + 'u00f6'), [string][char]0x00F6)
    # The hook writes its reason to stderr; under Windows PowerShell 5.1 that
    # would become a terminating error here, so relax the preference.
    $ErrorActionPreference = 'Continue'
    $null = $json | & $powershell -NoProfile -ExecutionPolicy Bypass -File $hookPath 2>&1
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($exitCode -eq $case.Expected)
    {
        Write-Output "PASS $($case.Name)"
    }
    else
    {
        $failed++
        Write-Output "FAIL $($case.Name): expected exit $($case.Expected), got $exitCode"
    }
}

Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue
Write-Output "$($cases.Count - $failed) passed, $failed failed"
if ($failed -gt 0)
{
    exit 1
}
exit 0
