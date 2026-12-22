# What a project already has, for the project-bootstrap skill: a survey of the
# repository's files, for each setup phase what is in place and what is
# missing, and what one developer still has to do in a project that is set
# up. Loaded after Common.ps1.
#
# The functions here read the project folder and decide; they call neither Git
# nor GitHub, so tests run them on a folder they build.
#
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.

Set-StrictMode -Version 2.0

$script:HeavyflowDocumentExtensions = @('.md', '.rst', '.adoc')
$script:HeavyflowBinaryExtensions = @(
    '.png', '.jpg', '.jpeg', '.gif', '.bmp', '.ico', '.webp', '.tga', '.psd', '.pdf', '.zip', '.gz', '.7z', '.tar', '.rar',
    '.dll', '.exe', '.pdb', '.so', '.dylib', '.a', '.lib', '.obj', '.o', '.bin', '.dat', '.ttf', '.otf', '.woff', '.woff2',
    '.mp3', '.wav', '.ogg', '.mp4', '.mov', '.avi', '.fbx', '.blend', '.glb', '.jar', '.class', '.pyc', '.nupkg'
)
$script:HeavyflowManifestNames = @(
    'package.json', 'CMakeLists.txt', 'pyproject.toml', 'requirements.txt', 'setup.py', 'Cargo.toml', 'go.mod', 'Makefile',
    'build.gradle', 'build.gradle.kts', 'pom.xml', 'Dockerfile', 'docker-compose.yml', 'meson.build', 'Gemfile', 'composer.json',
    'Package.swift', 'CMakePresets.json', 'vcpkg.json', 'conanfile.txt', 'conanfile.py', 'tsconfig.json', 'Directory.Build.props'
)
$script:HeavyflowManifestExtensions = @('.sln', '.csproj', '.vcxproj', '.fsproj', '.xcodeproj')

function Get-RepositorySurvey
{
    # A summary of a repository's files, cheap to produce and small to read:
    # how much there is, where it is, what documentation exists, and how much
    # a full read of the code would cost.
    #   -Files  one object per file, with Path (repository-relative, with /)
    #           and Bytes
    # Sizes in tokens are rough: bytes divided by four.
    param([object[]] $Files = @())

    $folders = @{}
    $extensions = @{}
    $documents = @()
    $manifests = @()
    $codeFiles = 0
    $codeBytes = [long]0
    $documentBytes = [long]0
    $otherFiles = 0

    foreach ($file in $Files)
    {
        $path = ([string]$file.Path).Replace('\', '/')
        $bytes = [long]$file.Bytes
        $slash = $path.IndexOf('/')
        $folder = '(root)'
        if ($slash -gt 0)
        {
            $folder = $path.Substring(0, $slash)
        }
        $name = $path.Substring($path.LastIndexOf('/') + 1)
        $dot = $name.LastIndexOf('.')
        $extension = '(none)'
        if ($dot -gt 0)
        {
            $extension = $name.Substring($dot).ToLowerInvariant()
        }

        if (-not $folders.ContainsKey($folder))
        {
            $folders[$folder] = [pscustomobject]@{ folder = $folder; files = 0; bytes = [long]0 }
        }
        $folders[$folder].files++
        $folders[$folder].bytes += $bytes
        if (-not $extensions.ContainsKey($extension))
        {
            $extensions[$extension] = [pscustomobject]@{ extension = $extension; files = 0; bytes = [long]0 }
        }
        $extensions[$extension].files++
        $extensions[$extension].bytes += $bytes

        $isWorkflow = $path.StartsWith('.github/workflows/')
        if (($script:HeavyflowManifestNames -contains $name) -or ($script:HeavyflowManifestExtensions -contains $extension) -or $isWorkflow)
        {
            $manifests += $path
        }

        if ($script:HeavyflowDocumentExtensions -contains $extension)
        {
            $documents += [pscustomobject]@{ path = $path; bytes = $bytes }
            $documentBytes += $bytes
        }
        elseif ($script:HeavyflowBinaryExtensions -contains $extension)
        {
            $otherFiles++
        }
        else
        {
            $codeFiles++
            $codeBytes += $bytes
        }
    }

    # The largest documents first, and no more than fit a short report.
    $listed = @($documents | Sort-Object -Property @{ Expression = 'bytes'; Descending = $true }, 'path' | Select-Object -First 60)
    return [pscustomobject]@{
        files = @($Files).Count
        folders = @($folders.Values | Sort-Object -Property @{ Expression = 'bytes'; Descending = $true }, 'folder')
        extensions = @($extensions.Values | Sort-Object -Property @{ Expression = 'files'; Descending = $true }, 'extension' | Select-Object -First 12)
        manifests = @($manifests | Sort-Object)
        documentation = [pscustomobject]@{
            files = $documents.Count
            bytes = $documentBytes
            estimatedTokens = [long][math]::Round($documentBytes / 4)
            listed = $listed
            notListed = ($documents.Count - $listed.Count)
        }
        code = [pscustomobject]@{
            files = $codeFiles
            bytes = $codeBytes
            estimatedTokens = [long][math]::Round($codeBytes / 4)
        }
        otherFiles = $otherFiles
    }
}

function Test-SetupDocument
{
    # Looks at one document a phase produces. Adds a line to $Found or to
    # $Missing, and returns whether the document exists.
    param(
        [string] $Root,
        [string] $Path,
        [string] $What,
        [System.Collections.ArrayList] $Found,
        [System.Collections.ArrayList] $Missing
    )

    if (-not $Path)
    {
        [void]$Missing.Add("$What is not named in the config")
        return $false
    }
    $full = Join-Path $Root $Path
    if (-not (Test-Path -LiteralPath $full -PathType Leaf))
    {
        [void]$Missing.Add("${What}: $Path does not exist")
        return $false
    }
    [void]$Found.Add("${What}: $Path")
    $text = [System.IO.File]::ReadAllText($full)
    if ($text.Contains('<!-- heavyflow:'))
    {
        [void]$Missing.Add("template guidance is left in $Path")
    }
    return $true
}

function Get-SetupStatusReport
{
    # For each setup phase: what the project has of what the phase produces,
    # what is missing, and a state:
    #   notStarted   nothing of it is there
    #   incomplete   something is missing
    #   unconfirmed  nothing is found missing, but the developer has not
    #                confirmed the phase
    #   done         confirmed, and nothing is found missing
    # A script cannot judge content, so "unconfirmed" and "done" say only that
    # the pieces exist. "notes" holds what the developer should look at.
    #   -Config          the config with defaults applied; $null when the
    #                    project has no config file
    #   -ConfigProblems  what Test-HeavyflowConfig reported
    param(
        $Config,
        [string[]] $ConfigProblems = @(),
        [Parameter(Mandatory = $true)] [string] $Root,
        [object[]] $TrackerItems = @()
    )

    $hasConfig = ($null -ne $Config)
    if (-not $hasConfig)
    {
        $Config = Get-HeavyflowDefault
    }
    $completed = @(@(Get-PropertyValue (Get-PropertyValue $Config 'setup') 'completedPhases' @()) | ForEach-Object { [int]$_ })
    $documents = $Config.documents
    $documentsRoot = [string]$documents.root
    $charter = [string]$documents.charter
    $phases = @()

    function Add-Phase
    {
        param([int] $Number, [string] $Name, $Found, $Missing, $Notes)

        $recorded = ($completed -contains $Number)
        $state = 'unconfirmed'
        if ($Missing.Count -gt 0)
        {
            $state = 'incomplete'
            if (($Found.Count -eq 0) -and (-not $recorded))
            {
                $state = 'notStarted'
            }
        }
        elseif ($recorded)
        {
            $state = 'done'
        }
        elseif ($Found.Count -eq 0)
        {
            $state = 'notStarted'
        }
        return [pscustomobject]@{
            number = $Number
            name = $Name
            state = $state
            confirmed = $recorded
            found = @($Found)
            missing = @($Missing)
            notes = @($Notes)
        }
    }

    # 0. Preflight.
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    if ($hasConfig)
    {
        [void]$found.Add("the config: $($script:HeavyflowConfigFile)")
        foreach ($problem in $ConfigProblems)
        {
            [void]$missing.Add("config: $problem")
        }
    }
    else
    {
        [void]$missing.Add("the config: $($script:HeavyflowConfigFile) does not exist")
    }
    $surveyPath = [string](Get-PropertyValue $documents 'projectSurvey' '')
    if ($surveyPath)
    {
        [void](Test-SetupDocument $Root $surveyPath 'the project survey' $found $missing)
    }
    $phases += Add-Phase 0 'Preflight' $found $missing $notes

    # 1. Charter.
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    $hasCharter = Test-SetupDocument $Root $charter 'the charter' $found $missing
    if ($charter -ne 'CLAUDE.md')
    {
        $claudePath = Join-Path $Root 'CLAUDE.md'
        if (-not (Test-Path -LiteralPath $claudePath -PathType Leaf))
        {
            [void]$missing.Add("CLAUDE.md, which includes the charter, does not exist")
        }
        elseif ([System.IO.File]::ReadAllText($claudePath).Contains("@$charter"))
        {
            [void]$found.Add("CLAUDE.md includes the charter")
        }
        else
        {
            [void]$missing.Add("CLAUDE.md exists but does not include the charter with the line @$charter")
        }
    }
    foreach ($candidate in @('README.md', 'CONTRIBUTING.md'))
    {
        if ((-not $hasCharter) -and (Test-Path -LiteralPath (Join-Path $Root $candidate) -PathType Leaf))
        {
            [void]$notes.Add("$candidate exists and may hold what the charter needs")
        }
    }
    $phases += Add-Phase 1 'Charter' $found $missing $notes

    # 2. Conventions and documentation base.
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    foreach ($path in @($documents.readFirst))
    {
        if ([string]$path -ne $charter)
        {
            [void](Test-SetupDocument $Root ([string]$path) 'read-first document' $found $missing)
        }
    }
    $commandCount = @($Config.validation.commands).Count
    if ($commandCount -gt 0)
    {
        [void]$found.Add("$commandCount validation command(s) in the config")
    }
    else
    {
        [void]$notes.Add('no validation commands are recorded, so task-finish builds and tests nothing')
    }
    $phases += Add-Phase 2 'Conventions and documentation base' $found $missing $notes

    # 3 and 4. Decisions and their review. Decision documents are recognised
    #    by the status line the conventions ask for.
    $agreed = @()
    $proposed = @()
    $reviewRecords = @()
    $rootFolder = Join-Path $Root $documentsRoot
    if ($documentsRoot -and (Test-Path -LiteralPath $rootFolder -PathType Container))
    {
        $rootLength = [System.IO.Path]::GetFullPath($Root).TrimEnd('\', '/').Length + 1
        foreach ($file in @(Get-ChildItem -LiteralPath $rootFolder -Recurse -File -Filter '*.md' | Sort-Object FullName))
        {
            $relative = $file.FullName.Substring($rootLength).Replace('\', '/')
            if ($file.Name -like '*DecisionReview*')
            {
                $reviewRecords += $relative
                continue
            }
            $head = @(Get-Content -LiteralPath $file.FullName -TotalCount 12 -Encoding UTF8)
            foreach ($line in $head)
            {
                if ($line -match '^\*\*Status:\*\*\s*(Agreed|Accepted)')
                {
                    $agreed += $relative
                    break
                }
                if ($line -match '^\*\*Status:\*\*\s*Proposed')
                {
                    $proposed += $relative
                    break
                }
            }
        }
    }
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    if ($agreed.Count -gt 0)
    {
        [void]$found.Add("$($agreed.Count) document(s) whose status is Agreed")
    }
    if ($proposed.Count -gt 0)
    {
        [void]$found.Add("$($proposed.Count) document(s) whose status is Proposed")
        [void]$notes.Add("still proposed: $($proposed -join ', ')")
    }
    if (($agreed.Count + $proposed.Count) -eq 0)
    {
        [void]$notes.Add("no document under $documentsRoot has a status line of Agreed or Proposed")
    }
    $phases += Add-Phase 3 'Architecture and decisions' $found $missing $notes

    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    foreach ($record in $reviewRecords)
    {
        [void]$found.Add("the decision review record: $record")
    }
    if ($reviewRecords.Count -eq 0)
    {
        [void]$notes.Add('no decision review record was found by its file name')
    }
    $phases += Add-Phase 4 'Decision review' $found $missing $notes

    # 5. Roadmap and tracker.
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    $trackerFiles = @($Config.tracker.files)
    $existingTrackers = 0
    foreach ($file in $trackerFiles)
    {
        if (Test-SetupDocument $Root ([string]$file) 'tracker' $found $missing)
        {
            $existingTrackers++
        }
    }
    if ($trackerFiles.Count -eq 0)
    {
        [void]$missing.Add('tracker.files in the config lists no tracker')
    }
    if ($existingTrackers -gt 0)
    {
        if (@($TrackerItems).Count -gt 0)
        {
            [void]$found.Add("$(@($TrackerItems).Count) tracker item(s)")
        }
        else
        {
            [void]$missing.Add('the trackers hold no items')
        }
        [void](Test-SetupDocument $Root ([string]$Config.tracker.summary) 'the one-page summary' $found $missing)
        if (@($Config.tracker.milestones).Count -gt 0)
        {
            [void]$found.Add("$(@($Config.tracker.milestones).Count) milestone(s) in the config")
        }
        else
        {
            [void]$missing.Add('tracker.milestones in the config is empty')
        }
    }
    $undecided = @($TrackerItems | Where-Object { ($null -ne $_.Status) -and ((ConvertTo-StatusKey ([string]$_.Status)) -eq 'decisionNeeded') })
    if ($undecided.Count -gt 0)
    {
        [void]$notes.Add("$($undecided.Count) item(s) need a decision: $(@($undecided | ForEach-Object { $_.Id }) -join ', ')")
    }
    $phases += Add-Phase 5 'Roadmap and tracker' $found $missing $notes

    # 6. Workflow documents and tooling.
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    [void](Test-SetupDocument $Root ([string]$documents.teamWorkflow) 'the team workflow' $found $missing)
    [void](Test-SetupDocument $Root ([string]$documents.orchestratorGuide) 'the orchestrator guide' $found $missing)
    if (Test-Path -LiteralPath (Join-Path $Root '.claude/settings.json') -PathType Leaf)
    {
        [void]$found.Add('the settings: .claude/settings.json')
    }
    else
    {
        [void]$missing.Add('the settings: .claude/settings.json does not exist')
    }
    $hasHook = Test-Path -LiteralPath (Join-Path $Root '.claude/hooks/Protect-Paths.ps1') -PathType Leaf
    if ($hasHook)
    {
        [void]$found.Add('the protective hook: .claude/hooks/Protect-Paths.ps1')
    }
    elseif (@($Config.protectedPaths).Count -gt 0)
    {
        [void]$missing.Add('the config lists protectedPaths, but the hook .claude/hooks/Protect-Paths.ps1 does not exist')
    }
    $workflowPath = Join-Path $Root '.github/workflows/RepoChecks.yml'
    if (Test-Path -LiteralPath $workflowPath -PathType Leaf)
    {
        # A trigger is written as "pull_request:", in a list, or alone after
        # "on:"; "github.event.pull_request.title" is not one.
        $workflowText = [System.IO.File]::ReadAllText($workflowPath)
        if ($workflowText -match '(?m)^[^#\r\n]*\bpull_request(_target)?[ \t]*([:,\]]|\r?$)')
        {
            [void]$found.Add('the workflow for the repository checks: .github/workflows/RepoChecks.yml, on every pull request')
        }
        else
        {
            [void]$found.Add('the workflow for the repository checks: .github/workflows/RepoChecks.yml, started by hand only')
            $requiredNames = @(@($Config.merge.requiredChecks) | ForEach-Object { if ($_ -is [string]) { $_ } else { [string](Get-PropertyValue $_ 'name' '') } })
            if ($requiredNames -contains 'Repository checks')
            {
                [void]$missing.Add("merge.requiredChecks names 'Repository checks', but its workflow does not run on pull requests, so no pull request can pass the merge gate")
            }
        }
    }
    else
    {
        [void]$notes.Add('no workflow for the repository checks; they run only locally, in /heavyflow:task-finish and in the reviewer')
    }
    if (@($Config.merge.requiredChecks).Count -eq 0)
    {
        [void]$notes.Add('merge.requiredChecks is empty, so the merge gate waits for no check')
    }
    $teamDevelopers = @(@(Get-PropertyValue (Get-PropertyValue $Config 'team') 'developers' @()) | Where-Object { $_ })
    if ($teamDevelopers.Count -gt 0)
    {
        [void]$found.Add("$($teamDevelopers.Count) developer(s) named in the config; a pull request is approved as merge.approval '$($Config.merge.approval)' says")
    }
    else
    {
        [void]$notes.Add('team.developers is empty, so every collaborator of the repository counts as a developer')
    }
    $phases += Add-Phase 6 'Workflow documents and tooling' $found $missing $notes

    # 7. GitHub, as far as the config and the trackers show it. The setup
    #    scripts' dry runs say what GitHub itself still lacks.
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    if ((Test-ConfigValueSet $Config.repository.owner) -and (Test-ConfigValueSet $Config.repository.name))
    {
        [void]$found.Add("the repository in the config: $($Config.repository.owner)/$($Config.repository.name)")
    }
    else
    {
        [void]$missing.Add('repository.owner and repository.name are not set in the config')
    }
    $projectNumber = 0
    if ([int]::TryParse([string]$Config.project.number, [ref]$projectNumber) -and ($projectNumber -gt 0))
    {
        [void]$found.Add("the Project number in the config: $projectNumber")
    }
    else
    {
        [void]$missing.Add('project.number is not set; it is written when the GitHub Project is created')
    }
    $linked = @($TrackerItems | Where-Object { $null -ne $_.Issue })
    $unlinked = @($TrackerItems | Where-Object { $null -eq $_.Issue })
    if ($linked.Count -gt 0)
    {
        [void]$found.Add("$($linked.Count) tracker item(s) link their issue")
    }
    if ($unlinked.Count -gt 0)
    {
        [void]$missing.Add("$($unlinked.Count) tracker item(s) have no issue link")
    }
    [void]$notes.Add('the dry runs of Initialize-GitHubProject.ps1 and Sync-TrackerIssues.ps1 say what GitHub itself still lacks')
    $phases += Add-Phase 7 'GitHub' $found $missing $notes

    # 8 and 9. Nothing a script can read.
    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    [void]$notes.Add("the Project's views cannot be read from the command line; the developer confirms them")
    $phases += Add-Phase 8 'Project views' $found $missing $notes

    $found = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $notes = New-Object System.Collections.ArrayList
    $phases += Add-Phase 9 'Verification' $found $missing $notes

    $next = -1
    foreach ($phase in $phases)
    {
        if (($next -lt 0) -and ($phase.state -ne 'done'))
        {
            $next = $phase.number
        }
    }
    return [pscustomobject]@{
        hasConfig = $hasConfig
        confirmedPhases = @($completed | Sort-Object)
        nextPhase = $next
        phases = $phases
    }
}

# ---------------------------------------------------------------------------
# One developer's own setup, for a project that is already set up
# ---------------------------------------------------------------------------

function Get-DeveloperStatusReport
{
    # What the developer at this machine still has to do before working in a
    # project that someone else set up. The facts are gathered by
    # Get-DeveloperStatus.ps1; this function only decides.
    #
    # Facts:
    #   ghInstalled        whether the GitHub CLI was found
    #   login              the signed-in GitHub login, or ''
    #   loginError         gh's message when the login could not be read
    #   repositoryWrite    $true, $false, or $null when it could not be read
    #   repositoryError    gh's message for the latter
    #   projectFound       whether the Project could be read
    #   projectCanUpdate   whether this developer may change the Project
    #   projectError       gh's message when the Project could not be read
    #   branchPrefix       the Git setting heavyflow.branchPrefix, or ''
    #   gitName, gitEmail  the Git settings user.name and user.email, or ''
    #
    # Each check has a state: ok, missing, or unknown. 'by' says who can
    # resolve a missing one: 'you', the developer at this machine, or
    # 'team', someone who owns the repository, the Project, or the config.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [Parameter(Mandatory = $true)] $Facts
    )

    $checks = New-Object System.Collections.ArrayList
    $add = {
        param([string] $Name, [string] $State, [string] $Found, [string] $Todo = '', [string] $By = '')

        [void]$checks.Add([pscustomobject]@{ name = $Name; state = $State; found = $Found.TrimEnd(' ', ':'); todo = $Todo; by = $By })
    }

    $ghInstalled = [bool](Get-PropertyValue $Facts 'ghInstalled' $false)
    $login = [string](Get-PropertyValue $Facts 'login' '')
    $repository = ''
    if ((Test-ConfigValueSet $Config.repository.owner) -and (Test-ConfigValueSet $Config.repository.name))
    {
        $repository = "$($Config.repository.owner)/$($Config.repository.name)"
    }
    $projectNumber = 0
    [void][int]::TryParse([string]$Config.project.number, [ref]$projectNumber)
    $projectName = "Project $projectNumber of $($Config.project.owner)"

    # The GitHub CLI and the sign-in.
    if ($ghInstalled)
    {
        & $add 'gitHubCli' 'ok' 'the GitHub CLI is installed'
    }
    else
    {
        & $add 'gitHubCli' 'missing' 'the GitHub CLI (gh) was not found on PATH' 'Install it: winget install --id GitHub.cli' 'you'
    }
    if (-not $ghInstalled)
    {
        & $add 'signIn' 'unknown' 'not checked without the GitHub CLI'
    }
    elseif ($login)
    {
        & $add 'signIn' 'ok' "signed in to GitHub as $login"
    }
    else
    {
        $loginError = [string](Get-PropertyValue $Facts 'loginError' '')
        & $add 'signIn' 'missing' "not signed in to GitHub: $loginError" 'Run these yourself: gh auth login, then gh auth refresh -s project' 'you'
    }

    # Write access to the repository: a task's branch is pushed to it.
    if (-not $repository)
    {
        & $add 'repositoryAccess' 'unknown' 'the config names no repository yet; the setup has not reached GitHub'
    }
    elseif (-not $login)
    {
        & $add 'repositoryAccess' 'unknown' 'not checked without a sign-in'
    }
    else
    {
        $write = Get-PropertyValue $Facts 'repositoryWrite' $null
        if ($null -eq $write)
        {
            $repositoryError = [string](Get-PropertyValue $Facts 'repositoryError' '')
            & $add 'repositoryAccess' 'missing' "$repository could not be read: $repositoryError" "Ask an owner of $repository for write access; a repository you cannot see reads as not found." 'team'
        }
        elseif ([bool]$write)
        {
            & $add 'repositoryAccess' 'ok' "write access to $repository"
        }
        else
        {
            & $add 'repositoryAccess' 'missing' "read access to $repository, but no write access" "Ask an owner of $repository for write access: a task's branch is pushed there." 'team'
        }
    }

    # The Project: claiming an item sets its status and start date on it.
    if ($projectNumber -le 0)
    {
        & $add 'projectAccess' 'unknown' 'the config names no GitHub Project yet; the setup has not created it'
    }
    elseif (-not $login)
    {
        & $add 'projectAccess' 'unknown' 'not checked without a sign-in'
    }
    elseif ([bool](Get-PropertyValue $Facts 'projectFound' $false))
    {
        if ([bool](Get-PropertyValue $Facts 'projectCanUpdate' $false))
        {
            & $add 'projectAccess' 'ok' "$projectName can be read and changed"
        }
        else
        {
            & $add 'projectAccess' 'missing' "$projectName can be read, but not changed" 'Ask the owner of the Project for write access to it: claiming an item sets its status and start date there.' 'team'
        }
    }
    else
    {
        $projectError = [string](Get-PropertyValue $Facts 'projectError' '')
        if ($projectError -match 'scope')
        {
            & $add 'projectAccess' 'missing' 'the GitHub CLI sign-in lacks the project scope' 'Run this yourself: gh auth refresh -s project' 'you'
        }
        else
        {
            & $add 'projectAccess' 'missing' "$projectName could not be read: $projectError" 'Ask the owner of the Project for write access to it; a Project you cannot see reads as not found.' 'team'
        }
    }

    # Whether the config counts this developer as one.
    $developers = @(@(Get-PropertyValue (Get-PropertyValue $Config 'team') 'developers' @()) | Where-Object { $_ } | ForEach-Object { [string]$_ })
    if (-not $login)
    {
        & $add 'teamMember' 'unknown' 'not checked without a sign-in'
    }
    elseif ($developers.Count -eq 0)
    {
        & $add 'teamMember' 'ok' 'team.developers is empty, so every collaborator of the repository counts as a developer'
    }
    elseif (@($developers | Where-Object { $_ -ieq $login }).Count -gt 0)
    {
        & $add 'teamMember' 'ok' "$login is named in team.developers"
    }
    else
    {
        & $add 'teamMember' 'missing' "$login is not named in team.developers ($($developers -join ', '))" "Agree with the other developers on adding $login to team.developers. It changes who approves a pull request (merge.approval is '$($Config.merge.approval)'), so it is a team decision, made in a pull request." 'team'
    }

    # Settings of this clone.
    $prefix = [string](Get-PropertyValue $Facts 'branchPrefix' '')
    if ($prefix)
    {
        & $add 'branchPrefix' 'ok' "branch prefix: $prefix"
    }
    else
    {
        & $add 'branchPrefix' 'missing' 'no branch prefix is set in this clone' 'Choose a short lowercase name and store it: git config --local heavyflow.branchPrefix <name>' 'you'
    }
    if ([string](Get-PropertyValue $Facts 'gitName' '') -and [string](Get-PropertyValue $Facts 'gitEmail' ''))
    {
        & $add 'gitIdentity' 'ok' 'Git has a user name and an email for commits'
    }
    else
    {
        & $add 'gitIdentity' 'missing' 'Git has no user name or no email, so a commit fails' 'Set them yourself: git config --global user.name "<name>" and git config --global user.email "<email>"' 'you'
    }

    $missing = @($checks | Where-Object { $_.state -eq 'missing' })
    $unknown = @($checks | Where-Object { $_.state -eq 'unknown' })
    return [pscustomobject]@{
        login = $login
        ready = (($missing.Count -eq 0) -and ($unknown.Count -eq 0))
        forYou = @($missing | Where-Object { $_.by -eq 'you' } | ForEach-Object { $_.name })
        forTheTeam = @($missing | Where-Object { $_.by -eq 'team' } | ForEach-Object { $_.name })
        checks = @($checks)
    }
}
