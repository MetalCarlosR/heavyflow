# Shared helpers for the heavyflow scripts and checks: the project config,
# tracker parsing, the GitHub CLI, and the decisions made from GitHub data.
#
# The functions that decide something (which items are ready, whether a pull
# request may merge) take their GitHub data as an argument, so tests can feed
# them recorded data without a network.
#
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII-only.

Set-StrictMode -Version 2.0

$script:HeavyflowConfigFile = '.claude/heavyflow.json'
$script:HeavyflowEfforts = @('low', 'medium', 'high', 'xhigh', 'max')

function Set-Utf8Console
{
    # gh prints UTF-8; Windows PowerShell 5.1 would otherwise decode it, and
    # encode this script's own output, with the console's legacy code page.
    try
    {
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    }
    catch
    {
        # No console is attached; nothing to set.
    }
}

function Get-PropertyValue
{
    # Reads an optional property of an object parsed from JSON. A list comes
    # back as PowerShell returns any list: nothing when empty, the item itself
    # when there is one. Callers that expect a list wrap the call in @().
    param($Object, [string] $Name, $Default = $null)

    if ($null -eq $Object)
    {
        return $Default
    }
    $value = $null
    if ($Object -is [System.Collections.IDictionary])
    {
        if ($Object.Contains($Name))
        {
            $value = $Object[$Name]
        }
    }
    else
    {
        $property = $Object.PSObject.Properties[$Name]
        if ($null -ne $property)
        {
            $value = $property.Value
        }
    }
    if ($null -eq $value)
    {
        return $Default
    }
    return $value
}

function ConvertTo-JsonText
{
    param($InputObject)

    return (ConvertTo-Json -InputObject $InputObject -Depth 20)
}

function Write-Utf8File
{
    # UTF-8 without a byte-order mark, with LF line endings.
    param([string] $Path, [string] $Text)

    [System.IO.File]::WriteAllText($Path, $Text.Replace("`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))
}

# ---------------------------------------------------------------------------
# Project config
# ---------------------------------------------------------------------------

function Get-RepositoryRoot
{
    # The project folder that contains -Start: the nearest folder holding the
    # heavyflow config, otherwise the nearest folder with a .git entry, which
    # is a repository or one of its worktrees.
    param([string] $Start = '')

    if (-not $Start)
    {
        $Start = (Get-Location).Path
    }
    $first = [System.IO.Path]::GetFullPath($Start)
    foreach ($marker in @($script:HeavyflowConfigFile, '.git'))
    {
        $folder = $first
        while ($folder)
        {
            if (Test-Path -LiteralPath (Join-Path $folder $marker))
            {
                return $folder
            }
            $parent = [System.IO.Path]::GetDirectoryName($folder)
            if ((-not $parent) -or ($parent -eq $folder))
            {
                break
            }
            $folder = $parent
        }
    }
    return $first
}

function Get-HeavyflowDefault
{
    # Every key of the config with its default. {root} is the documentation
    # folder, so document paths follow it unless the project sets them.
    param([string] $DocumentsRoot = 'Documentation')

    $json = @'
{
  "version": 1,
  "repository": { "owner": "", "name": "", "baseBranch": "main" },
  "project": {
    "owner": "",
    "number": 0,
    "title": "",
    "statuses": { "todo": "Todo", "inProgress": "In progress", "decisionNeeded": "Decision needed", "done": "Done" },
    "fields": { "system": "System", "trackerId": "Tracker ID", "startDate": "Start date", "targetDate": "Target date" }
  },
  "tracker": {
    "files": ["{root}/ImplementationTracker.md"],
    "summary": "{root}/ProjectTracker.md",
    "idPattern": "[A-Z][0-9]+",
    "milestones": [],
    "priorityLabels": []
  },
  "documents": {
    "root": "{root}",
    "charter": "AGENTS.md",
    "readFirst": ["AGENTS.md", "{root}/README.md", "{root}/Conventions.md", "{root}/DevelopmentSetup.md"],
    "teamWorkflow": "{root}/TeamWorkflow.md",
    "orchestratorGuide": "{root}/OrchestratorGuide.md",
    "reviewAgainst": ["AGENTS.md", "{root}/Conventions.md", "{root}/TeamWorkflow.md"],
    "reviewFocus": "",
    "projectSurvey": "",
    "linkCheckRoots": ["{root}", "AGENTS.md"]
  },
  "validation": { "commands": [] },
  "checks": { "projectChecks": "", "excludedPaths": [".git", "out", "build", "node_modules"] },
  "merge": { "requiredChecks": [], "approval": "auto", "approvals": 1, "requestReview": "others" },
  "team": { "developers": [] },
  "models": {
    "preferred": ["Opus 5.5", "Fable"],
    "minimumEffort": "high",
    "maximumEffort": "max",
    "reviewer": { "model": "fable", "effort": "xhigh" }
  },
  "orchestrator": { "decisionsThrough": "orchestrator" },
  "protectedPaths": [],
  "setup": { "completedPhases": [] }
}
'@
    return ($json.Replace('{root}', $DocumentsRoot) | ConvertFrom-Json)
}

function Merge-ConfigObject
{
    # Values of -Actual win; keys it lacks take the default. Arrays are
    # replaced as a whole, never merged.
    param($Default, $Actual)

    if ($null -eq $Actual)
    {
        if ($Default -is [array])
        {
            return , $Default
        }
        return $Default
    }
    $bothObjects = ($Default -is [System.Management.Automation.PSCustomObject]) -and
        ($Actual -is [System.Management.Automation.PSCustomObject])
    if (-not $bothObjects)
    {
        if ($Actual -is [array])
        {
            return , $Actual
        }
        return $Actual
    }

    $result = New-Object psobject
    foreach ($property in $Default.PSObject.Properties)
    {
        $actualProperty = $Actual.PSObject.Properties[$property.Name]
        $actualValue = $null
        if ($null -ne $actualProperty)
        {
            $actualValue = $actualProperty.Value
        }
        $value = Merge-ConfigObject $property.Value $actualValue
        Add-Member -InputObject $result -MemberType NoteProperty -Name $property.Name -Value $value
    }
    foreach ($property in $Actual.PSObject.Properties)
    {
        if ($null -eq $result.PSObject.Properties[$property.Name])
        {
            Add-Member -InputObject $result -MemberType NoteProperty -Name $property.Name -Value $property.Value
        }
    }
    return $result
}

function Read-HeavyflowConfig
{
    # Returns the project's config with defaults applied, or $null when the
    # project has no config file. Throws when the file is not valid JSON.
    param([Parameter(Mandatory = $true)] [string] $Root)

    $path = Join-Path $Root $script:HeavyflowConfigFile
    if (-not (Test-Path -LiteralPath $path -PathType Leaf))
    {
        return $null
    }
    $text = [System.IO.File]::ReadAllText($path)
    try
    {
        $actual = $text | ConvertFrom-Json
    }
    catch
    {
        throw "$($script:HeavyflowConfigFile) is not valid JSON: $($_.Exception.Message)"
    }

    $documentsRoot = 'Documentation'
    $documents = Get-PropertyValue $actual 'documents'
    $configuredRoot = Get-PropertyValue $documents 'root'
    if ($configuredRoot)
    {
        $documentsRoot = ([string]$configuredRoot).Replace('\', '/').TrimEnd('/')
    }
    $config = Merge-ConfigObject (Get-HeavyflowDefault -DocumentsRoot $documentsRoot) $actual

    # The Project belongs to the repository's owner unless the config says otherwise.
    if (-not $config.project.owner)
    {
        $config.project.owner = $config.repository.owner
    }
    $config.validation.commands = @(ConvertTo-ValidationCommand -Commands @($config.validation.commands))
    return $config
}

function ConvertTo-ValidationCommand
{
    # Gives every validation command the same form: a name, the command to
    # run, and the shell that runs it. An entry may be written as the command
    # alone, and may leave the shell out.
    #
    # The shell is "powershell" unless the entry says otherwise: build tools
    # for Windows need the Windows PATH, and in Git Bash Git's own link.exe,
    # find.exe, and sort.exe come before the Windows ones. A command that
    # starts a PowerShell script gets "bash", because Claude Code's
    # PowerShell tool asks every time a script is started, whatever the
    # permission rules say.
    param([object[]] $Commands = @())

    $result = @()
    foreach ($command in $Commands)
    {
        if ($null -eq $command)
        {
            continue
        }
        if ($command -is [string])
        {
            $name = $command
            $run = $command
            $shell = ''
        }
        else
        {
            $name = [string](Get-PropertyValue $command 'name' '')
            $run = [string](Get-PropertyValue $command 'run' '')
            $shell = [string](Get-PropertyValue $command 'shell' '')
        }
        if (-not $shell)
        {
            $shell = 'powershell'
            if ($run -match '^\s*(powershell|pwsh)(\.exe)?\s')
            {
                $shell = 'bash'
            }
        }
        $result += [pscustomobject]@{ name = $name; run = $run; shell = $shell }
    }
    return $result
}

function Test-ConfigValueSet
{
    # A value is set when it is not empty and is not a template placeholder
    # such as <owner>.
    param($Value)

    $text = [string]$Value
    return ($text -and ($text -notmatch '[<>]'))
}

function Test-HeavyflowConfig
{
    # Returns the problems found, as text; none means the config is usable.
    # -Require names the groups of values the caller needs: repository,
    # project, tracker.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [Parameter(Mandatory = $true)] [string] $Root,
        [string[]] $Require = @()
    )

    $problems = @()
    if ([string]$Config.version -ne '1')
    {
        $problems += "version is '$($Config.version)'; this plugin reads version 1"
    }

    try
    {
        [void][regex]::new([string]$Config.tracker.idPattern)
    }
    catch
    {
        $problems += "tracker.idPattern is not a valid regular expression: $($Config.tracker.idPattern)"
    }

    if (@('orchestrator', 'sub-session') -notcontains [string]$Config.orchestrator.decisionsThrough)
    {
        $problems += "orchestrator.decisionsThrough must be 'orchestrator' or 'sub-session'"
    }

    $minimum = [array]::IndexOf($script:HeavyflowEfforts, [string]$Config.models.minimumEffort)
    $maximum = [array]::IndexOf($script:HeavyflowEfforts, [string]$Config.models.maximumEffort)
    if (($minimum -lt 0) -or ($maximum -lt 0))
    {
        $problems += "models.minimumEffort and models.maximumEffort must each be one of: $($script:HeavyflowEfforts -join ', ')"
    }
    elseif ($minimum -gt $maximum)
    {
        $problems += 'models.minimumEffort is higher than models.maximumEffort'
    }
    if ([array]::IndexOf($script:HeavyflowEfforts, [string]$Config.models.reviewer.effort) -lt 0)
    {
        $problems += "models.reviewer.effort must be one of: $($script:HeavyflowEfforts -join ', ')"
    }

    foreach ($command in @($Config.validation.commands))
    {
        if ((-not (Get-PropertyValue $command 'name')) -or (-not (Get-PropertyValue $command 'run')))
        {
            $problems += 'every entry of validation.commands is a command as text, or an object such as { "name": "Build", "run": "<command>" }; one has no name or no run value'
        }
        elseif (@('powershell', 'bash') -notcontains [string](Get-PropertyValue $command 'shell' ''))
        {
            $problems += "validation.commands: the shell of '$(Get-PropertyValue $command 'name')' must be powershell or bash"
        }
    }
    foreach ($rule in @($Config.protectedPaths))
    {
        if ((-not (Get-PropertyValue $rule 'pattern')) -or (-not (Get-PropertyValue $rule 'reason')))
        {
            $problems += 'every entry of protectedPaths needs a pattern and a reason'
        }
    }
    foreach ($entry in @($Config.merge.requiredChecks))
    {
        $isName = ($entry -is [string]) -and $entry
        $isObject = (-not ($entry -is [string])) -and (Get-PropertyValue $entry 'name')
        if (-not ($isName -or $isObject))
        {
            $problems += 'every entry of merge.requiredChecks is a check name, or an object with a name and optional unlessOnlyPaths'
        }
    }
    # Who works on the project, and how a pull request is approved.
    $developers = @(@($Config.team.developers) | Where-Object { $null -ne $_ })
    foreach ($developer in $developers)
    {
        if ((-not ($developer -is [string])) -or (-not $developer))
        {
            $problems += 'every entry of team.developers is a GitHub login'
        }
    }
    $approval = [string]$Config.merge.approval
    if (@('auto', 'reviewer', 'review') -notcontains $approval)
    {
        $problems += "merge.approval must be 'auto', 'reviewer', or 'review'"
    }
    $approvals = 0
    if ((-not [int]::TryParse([string]$Config.merge.approvals, [ref]$approvals)) -or ($approvals -lt 1))
    {
        $problems += 'merge.approvals must be a whole number, 1 or more'
    }
    elseif (($approval -eq 'review') -and ($developers.Count -gt 0) -and (($developers.Count - 1) -lt $approvals))
    {
        $problems += "merge.approval is 'review' with $approvals approval(s), but team.developers names $($developers.Count) developer(s), so at most $($developers.Count - 1) can approve another's pull request"
    }
    $requestReview = $Config.merge.requestReview
    if ($requestReview -is [string])
    {
        if (@('others', 'none') -notcontains $requestReview)
        {
            $problems += "merge.requestReview must be 'others', 'none', or a list of GitHub logins"
        }
    }
    else
    {
        foreach ($login in @($requestReview))
        {
            if ((-not ($login -is [string])) -or (-not $login))
            {
                $problems += "merge.requestReview must be 'others', 'none', or a list of GitHub logins"
            }
        }
    }

    foreach ($milestone in @($Config.tracker.milestones))
    {
        $name = Get-PropertyValue $milestone 'name'
        if (-not $name)
        {
            $problems += 'every entry of tracker.milestones needs a name'
            continue
        }
        $dueOn = Get-PropertyValue $milestone 'dueOn'
        if ($dueOn -and ([string]$dueOn -notmatch '^\d{4}-\d{2}-\d{2}$'))
        {
            $problems += "tracker.milestones: dueOn of '$name' must be a date written as YYYY-MM-DD"
        }
    }

    if ($Require -contains 'repository')
    {
        if (-not (Test-ConfigValueSet $Config.repository.owner))
        {
            $problems += 'repository.owner is not set'
        }
        if (-not (Test-ConfigValueSet $Config.repository.name))
        {
            $problems += 'repository.name is not set'
        }
        if (-not (Test-ConfigValueSet $Config.repository.baseBranch))
        {
            $problems += 'repository.baseBranch is not set'
        }
    }
    if ($Require -contains 'project')
    {
        if (-not (Test-ConfigValueSet $Config.project.owner))
        {
            $problems += 'project.owner is not set'
        }
        $number = 0
        if ((-not [int]::TryParse([string]$Config.project.number, [ref]$number)) -or ($number -le 0))
        {
            $problems += 'project.number is not set; it is written when the GitHub Project is created'
        }
    }
    if ($Require -contains 'tracker')
    {
        $files = @($Config.tracker.files)
        if ($files.Count -eq 0)
        {
            $problems += 'tracker.files lists no tracker document'
        }
        foreach ($file in $files)
        {
            if (-not (Test-Path -LiteralPath (Join-Path $Root $file) -PathType Leaf))
            {
                $problems += "tracker.files names '$file', which does not exist"
            }
        }
    }
    return $problems
}

function Set-PersonalModelChoice
{
    # Applies one developer's own choice of models and effort to the config.
    #
    # The models block of the config is the project's and is shared. A
    # developer who wants other models, or another effort range, for the
    # sub-sessions they start sets it for themselves as Git settings, like
    # the branch prefix: Git settings are personal, are never committed, and
    # are the same in every worktree of a clone.
    #
    #   heavyflow.models         the preferred models, separated by commas
    #   heavyflow.minimumEffort  the lowest effort
    #   heavyflow.maximumEffort  the highest effort
    #
    # The reviewer's model and effort stay the project's: its report can be
    # what approves a pull request, so it is the same for every developer.
    #
    # Changes $Config.models and returns which values were replaced, the
    # project's own values, and the problems found in the settings.
    param(
        [Parameter(Mandatory = $true)] $Config,
        $Personal
    )

    $project = [pscustomobject]@{
        preferred = @($Config.models.preferred)
        minimumEffort = [string]$Config.models.minimumEffort
        maximumEffort = [string]$Config.models.maximumEffort
    }
    $applied = @()
    $problems = @()

    $models = @(([string](Get-PropertyValue $Personal 'models' '')).Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($models.Count -gt 0)
    {
        $Config.models.preferred = $models
        $applied += 'preferred'
    }
    foreach ($name in @('minimumEffort', 'maximumEffort'))
    {
        $value = ([string](Get-PropertyValue $Personal $name '')).Trim()
        if (-not $value)
        {
            continue
        }
        if ([array]::IndexOf($script:HeavyflowEfforts, $value) -lt 0)
        {
            $problems += "your Git setting heavyflow.$name is '$value'; it must be one of: $($script:HeavyflowEfforts -join ', ')"
            continue
        }
        $Config.models.$name = $value
        $applied += $name
    }
    if (($problems.Count -eq 0) -and ($applied.Count -gt 0))
    {
        $minimum = [array]::IndexOf($script:HeavyflowEfforts, [string]$Config.models.minimumEffort)
        $maximum = [array]::IndexOf($script:HeavyflowEfforts, [string]$Config.models.maximumEffort)
        if ($minimum -gt $maximum)
        {
            $problems += "with your Git settings the lowest effort, $($Config.models.minimumEffort), is higher than the highest, $($Config.models.maximumEffort); set heavyflow.minimumEffort and heavyflow.maximumEffort so that they fit together"
        }
    }

    return [pscustomobject]@{
        applied = @($applied)
        project = $project
        problems = @($problems)
    }
}

# ---------------------------------------------------------------------------
# Trackers
# ---------------------------------------------------------------------------

function Read-PersonalSwitch
{
    # Reads one on-or-off choice of a developer, kept as a Git setting like
    # the branch prefix. Returns whether it is on, and a problem when the
    # value is neither on nor off. A setting that is absent is off.
    param(
        [Parameter(Mandatory = $true)] [string] $Name,
        $Value
    )

    $text = ([string]$Value).Trim().ToLowerInvariant()
    $on = (@('true', 'yes', 'on', '1') -contains $text)
    $problem = ''
    if ((-not $on) -and (@('', 'false', 'no', 'off', '0') -notcontains $text))
    {
        $problem = "your Git setting heavyflow.$Name is '$(([string]$Value).Trim())'; it must be true or false"
    }
    return [pscustomobject]@{ on = $on; problem = $problem }
}

function Split-MarkdownRow
{
    param([string] $Text)

    $cells = $Text.Trim().Split('|')
    # A row "| a | b |" splits into an empty first and last element.
    $result = @()
    for ($index = 1; $index -lt ($cells.Length - 1); $index++)
    {
        $result += $cells[$index].Trim()
    }
    return , $result
}

function Get-TrackerItem
{
    # The items of one tracker document, in file order. An item is a table
    # row whose first cell is a tracker ID, in a table whose header starts
    # with an ID column. Columns are found by their header names.
    param(
        [Parameter(Mandatory = $true)] [string] $Path,
        [string] $IdPattern = '[A-Z][0-9]+'
    )

    $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8)
    $rowPattern = '^\|\s*(?:' + $IdPattern + ')\s*\|'
    $section = ''
    $columns = $null
    $items = @()

    for ($index = 0; $index -lt $lines.Count; $index++)
    {
        $text = $lines[$index]
        if ($text -match '^##\s+(.+?)\s*$')
        {
            $section = $Matches[1]
            $columns = $null
            continue
        }
        if ($text -match '^\|\s*ID\s*\|')
        {
            $columns = Split-MarkdownRow $text
            continue
        }
        if (($null -eq $columns) -or ($text -cnotmatch $rowPattern))
        {
            continue
        }

        $cells = Split-MarkdownRow $text
        $values = @{}
        for ($column = 0; $column -lt $columns.Length; $column++)
        {
            $value = ''
            if ($column -lt $cells.Length)
            {
                $value = $cells[$column]
            }
            $values[$columns[$column]] = $value
        }

        $dependsOn = @()
        if ($values.ContainsKey('Depends on'))
        {
            foreach ($part in $values['Depends on'].Split(','))
            {
                $trimmed = $part.Trim()
                if ($trimmed)
                {
                    $dependsOn += $trimmed
                }
            }
        }

        $status = $null
        if ($values.ContainsKey('Status'))
        {
            $status = $values['Status']
        }

        $issue = $null
        if ($values.ContainsKey('Issue') -and ($values['Issue'] -match '#([0-9]+)'))
        {
            $issue = [int]$Matches[1]
        }

        $milestone = ''
        if ($values.ContainsKey('Milestone'))
        {
            $milestone = $values['Milestone']
        }
        $reference = ''
        if ($values.ContainsKey('Reference'))
        {
            $reference = $values['Reference']
        }
        $title = ''
        if ($values.ContainsKey('Item'))
        {
            $title = $values['Item']
        }

        $items += [pscustomobject]@{
            Id = $values['ID']
            Title = $title
            Section = $section
            Milestone = $milestone
            Status = $status
            DependsOn = $dependsOn
            Reference = $reference
            Issue = $issue
            HasIssueColumn = $values.ContainsKey('Issue')
            Line = $index + 1
        }
    }

    return $items
}

function Get-ProjectTrackerItem
{
    # The items of every tracker document the config lists, each with the
    # repository-relative path of its document.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [Parameter(Mandatory = $true)] [string] $Root
    )

    $all = @()
    foreach ($file in @($Config.tracker.files))
    {
        $path = Join-Path $Root $file
        if (-not (Test-Path -LiteralPath $path -PathType Leaf))
        {
            continue
        }
        foreach ($item in @(Get-TrackerItem -Path $path -IdPattern ([string]$Config.tracker.idPattern)))
        {
            Add-Member -InputObject $item -MemberType NoteProperty -Name File -Value ([string]$file).Replace('\', '/')
            $all += $item
        }
    }
    return $all
}

# ---------------------------------------------------------------------------
# GitHub CLI
# ---------------------------------------------------------------------------

function ConvertTo-CommandLineArgument
{
    # Quotes one argument by the rules programs parse a command line with, so
    # that spaces, double quotes, and trailing backslashes arrive unchanged.
    param([string] $Value)

    if ($Value -and ($Value -notmatch '[\s"]'))
    {
        return $Value
    }
    $backslash = [char]92
    $quote = [char]34
    $result = New-Object System.Text.StringBuilder
    [void]$result.Append($quote)
    $index = 0
    while ($true)
    {
        $backslashes = 0
        while (($index -lt $Value.Length) -and ($Value[$index] -eq $backslash))
        {
            $index++
            $backslashes++
        }
        if ($index -eq $Value.Length)
        {
            [void]$result.Append($backslash, $backslashes * 2)
            break
        }
        if ($Value[$index] -eq $quote)
        {
            [void]$result.Append($backslash, $backslashes * 2 + 1)
            [void]$result.Append($quote)
        }
        else
        {
            [void]$result.Append($backslash, $backslashes)
            [void]$result.Append($Value[$index])
        }
        $index++
    }
    [void]$result.Append($quote)
    return $result.ToString()
}

function Invoke-ToolText
{
    # Runs a command-line tool, gh or git, and returns its standard output as
    # text. Throws, with the tool's own message, when it is missing or fails.
    param(
        [Parameter(Mandatory = $true)] [string] $Name,
        [Parameter(Mandatory = $true)] [string[]] $Arguments,
        [string] $Location = '',
        [string] $MissingMessage = ''
    )

    $command = Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $command)
    {
        if (-not $MissingMessage)
        {
            $MissingMessage = "$Name is not installed or is not on PATH."
        }
        throw $MissingMessage
    }

    # The tool is started as a process of its own, not through the PowerShell
    # pipeline: its output is read as UTF-8 whatever the console's code page
    # is, its notices on standard error stay out of the output, and Windows
    # PowerShell 5.1 neither rewrites the arguments nor turns standard error
    # into error records.
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $command.Path
    $start.Arguments = (@($Arguments | ForEach-Object { ConvertTo-CommandLineArgument $_ }) -join ' ')
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = $encoding
    $start.StandardErrorEncoding = $encoding
    if ($Location)
    {
        $start.WorkingDirectory = $Location
    }
    else
    {
        $start.WorkingDirectory = (Get-Location).Path
    }

    $process = [System.Diagnostics.Process]::Start($start)
    try
    {
        # Nothing is typed into the tool; closing its input keeps it from waiting.
        $process.StandardInput.Close()
        $errorTask = $process.StandardError.ReadToEndAsync()
        $output = $process.StandardOutput.ReadToEnd()
        $process.WaitForExit()
        $errorText = ([string]$errorTask.Result).Trim()
        $exitCode = $process.ExitCode
    }
    finally
    {
        $process.Dispose()
    }
    if ($exitCode -ne 0)
    {
        throw "$Name $($Arguments -join ' ') failed: $errorText"
    }
    return $output.Replace("`r`n", "`n").TrimEnd("`n")
}

function Invoke-GhText
{
    # Runs gh and returns its standard output as text. Throws, with gh's own
    # message, when gh is missing or fails.
    param(
        [Parameter(Mandatory = $true)] [string[]] $Arguments,
        [string] $Location = ''
    )

    return (Invoke-ToolText -Name 'gh' -Arguments $Arguments -Location $Location -MissingMessage 'The GitHub CLI (gh) is not installed or is not on PATH.')
}

function Invoke-GhJson
{
    param(
        [Parameter(Mandatory = $true)] [string[]] $Arguments,
        [string] $Location = ''
    )

    $text = Invoke-GhText -Arguments $Arguments -Location $Location
    if (-not $text)
    {
        return $null
    }
    return , ($text | ConvertFrom-Json)
}

function Get-GitHubState
{
    # Everything the item report needs from GitHub, read in a few calls:
    # issues, open pull requests, the Project with its items and fields, and
    # the signed-in user.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [string] $Location = ''
    )

    $repository = "$($Config.repository.owner)/$($Config.repository.name)"
    $projectOwner = [string]$Config.project.owner
    $projectNumber = [string]$Config.project.number

    $issues = Invoke-GhJson -Location $Location -Arguments @('issue', 'list', '--repo', $repository, '--state', 'all',
        '--limit', '2000', '--json', 'number,title,state,assignees,milestone,body,url,labels')
    $pullRequests = Invoke-GhJson -Location $Location -Arguments @('pr', 'list', '--repo', $repository, '--state', 'open',
        '--limit', '200', '--json', 'number,title,headRefName,isDraft,url,closingIssuesReferences')
    $projectList = Invoke-GhJson -Location $Location -Arguments @('project', 'list', '--owner', $projectOwner,
        '--format', 'json', '--limit', '100')
    $project = $null
    foreach ($candidate in @(Get-PropertyValue $projectList 'projects' @()))
    {
        if ([string]$candidate.number -eq $projectNumber)
        {
            $project = $candidate
        }
    }
    if ($null -eq $project)
    {
        throw "GitHub Project $projectNumber of $projectOwner was not found. Check project.owner and project.number, and that gh has the project scope (gh auth refresh -s project)."
    }
    $itemList = Invoke-GhJson -Location $Location -Arguments @('project', 'item-list', $projectNumber, '--owner', $projectOwner,
        '--format', 'json', '--limit', '2000')
    $fieldList = Invoke-GhJson -Location $Location -Arguments @('project', 'field-list', $projectNumber, '--owner', $projectOwner,
        '--format', 'json', '--limit', '100')
    $viewer = (Invoke-GhText -Location $Location -Arguments @('api', 'user', '--jq', '.login')).Trim()

    return [pscustomobject]@{
        issues = @($issues)
        pullRequests = @($pullRequests)
        project = $project
        items = @(Get-PropertyValue $itemList 'items' @())
        fields = @(Get-PropertyValue $fieldList 'fields' @())
        viewer = $viewer
    }
}

# ---------------------------------------------------------------------------
# Item report: what is ready, in progress, and blocked
# ---------------------------------------------------------------------------

function Get-StatusEditTarget
{
    # The identifiers a status change needs: the Project, its Status field,
    # and the option behind each configured status name.
    param([Parameter(Mandatory = $true)] $Config, [Parameter(Mandatory = $true)] $State)

    $statusField = $null
    foreach ($field in @($State.fields))
    {
        if ([string](Get-PropertyValue $field 'name') -eq 'Status')
        {
            $statusField = $field
        }
    }
    $options = [ordered]@{}
    foreach ($key in @('todo', 'inProgress', 'decisionNeeded', 'done'))
    {
        $name = [string]$Config.project.statuses.$key
        $optionId = $null
        foreach ($option in @(Get-PropertyValue $statusField 'options' @()))
        {
            if ([string]$option.name -eq $name)
            {
                $optionId = [string]$option.id
            }
        }
        $options[$key] = [pscustomobject]@{ name = $name; optionId = $optionId }
    }
    $dateFieldIds = @{}
    foreach ($key in @('startDate', 'targetDate'))
    {
        $dateFieldIds[$key] = ''
        foreach ($field in @($State.fields))
        {
            if ([string](Get-PropertyValue $field 'name') -eq [string]$Config.project.fields.$key)
            {
                $dateFieldIds[$key] = [string](Get-PropertyValue $field 'id' '')
            }
        }
    }
    return [pscustomobject]@{
        owner = [string]$Config.project.owner
        number = [int]$Config.project.number
        projectId = [string](Get-PropertyValue $State.project 'id' '')
        statusFieldId = [string](Get-PropertyValue $statusField 'id' '')
        statuses = [pscustomobject]$options
        startDateFieldId = $dateFieldIds['startDate']
        targetDateFieldId = $dateFieldIds['targetDate']
    }
}

function Get-WorkflowItemReport
{
    # One report per tracker item: its issue, dependencies, Project status,
    # open pull requests, and whether it is ready to start, with every reason
    # it is not. -Id limits the report to one item, which need not be in a
    # tracker as long as its issue exists.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [object[]] $TrackerItems = @(),
        [Parameter(Mandatory = $true)] $State,
        [string] $Id = '',
        # The day an item counts as overdue against, as YYYY-MM-DD; today
        # when empty. Tests give a fixed day.
        [string] $Today = '',
        # The tracker IDs whose rows are on the base branch. An item whose
        # row is only on another branch, as after a tracker sync that is not
        # merged yet, is not ready. $null when the base branch could not be
        # read; the condition is then not checked.
        $BaseBranchIds = $null
    )

    if (-not $Today)
    {
        $Today = (Get-Date).ToString('yyyy-MM-dd')
    }
    $idPattern = [string]$Config.tracker.idPattern
    $titlePattern = '^(' + $idPattern + '): '
    $todo = [string]$Config.project.statuses.todo
    $inProgress = [string]$Config.project.statuses.inProgress
    $decisionNeeded = [string]$Config.project.statuses.decisionNeeded
    $repository = "$($Config.repository.owner)/$($Config.repository.name)"
    $priorityLabels = @($Config.tracker.priorityLabels)

    $issueByNumber = @{}
    $issueById = @{}
    foreach ($issue in @($State.issues))
    {
        $issueByNumber[[int]$issue.number] = $issue
        if ([string]$issue.title -cmatch $titlePattern)
        {
            $issueById[$Matches[1]] = $issue
        }
    }

    $projectItemByIssue = @{}
    foreach ($projectItem in @($State.items))
    {
        $content = Get-PropertyValue $projectItem 'content'
        $number = Get-PropertyValue $content 'number'
        if ($null -eq $number)
        {
            continue
        }
        # A Project can hold issues of several repositories.
        $itemRepository = Get-PropertyValue $content 'repository'
        if ($itemRepository -and (([string]$itemRepository).ToLowerInvariant() -ne $repository.ToLowerInvariant()))
        {
            continue
        }
        $projectItemByIssue[[int]$number] = $projectItem
    }

    $selected = @($TrackerItems)
    if ($Id)
    {
        $selected = @($TrackerItems | Where-Object { $_.Id -ceq $Id })
        if ($selected.Count -eq 0)
        {
            $selected = @([pscustomobject]@{
                    Id = $Id; Title = ''; Section = ''; Milestone = ''; Status = $null; DependsOn = @()
                    Reference = ''; Issue = $null; HasIssueColumn = $false; Line = 0; File = ''
                })
        }
    }

    $reports = @()
    foreach ($item in $selected)
    {
        $reasons = @()
        if (-not $item.File)
        {
            $reasons += "$($item.Id) has no row in a tracker document"
        }
        elseif (($null -ne $BaseBranchIds) -and (@($BaseBranchIds) -cnotcontains $item.Id))
        {
            $reasons += "its tracker row is not on $($Config.repository.baseBranch) yet; merge the tracker change first"
        }

        $issue = $null
        if ($issueById.ContainsKey($item.Id))
        {
            $issue = $issueById[$item.Id]
        }
        $issueReport = $null
        $dependencies = @()
        $pullRequests = @()
        $projectReport = $null
        $reference = [string]$item.Reference
        $isPriority = $false
        # Not named $state: PowerShell variable names ignore case, so that
        # would overwrite the -State parameter.
        $itemState = 'blocked'
        $isOverdue = $false

        if ($null -eq $issue)
        {
            $reasons += "no issue titled '$($item.Id): ...' exists"
        }
        else
        {
            $number = [int]$issue.number
            $assignees = @(@(Get-PropertyValue $issue 'assignees' @()) | ForEach-Object { [string]$_.login })
            $labels = @(@(Get-PropertyValue $issue 'labels' @()) | ForEach-Object { [string]$_.name })
            $milestone = [string](Get-PropertyValue (Get-PropertyValue $issue 'milestone') 'title' '')
            $body = [string](Get-PropertyValue $issue 'body' '')
            $isClosed = ([string]$issue.state -eq 'CLOSED')
            foreach ($label in $labels)
            {
                if ($priorityLabels -contains $label)
                {
                    $isPriority = $true
                }
            }
            $issueReport = [pscustomobject]@{
                number = $number
                title = [string]$issue.title
                state = [string]$issue.state
                url = [string](Get-PropertyValue $issue 'url' '')
                assignees = $assignees
                milestone = $milestone
                labels = $labels
            }

            if ($isClosed)
            {
                $reasons += "issue #$number is closed"
            }
            if ($assignees.Count -gt 0)
            {
                $reasons += "issue #$number is assigned to $($assignees -join ', ')"
            }

            # Dependencies: the issue's "Depends on:" line, which the roadmap
            # check keeps equal to the tracker; the tracker row otherwise.
            $dependencyNumbers = @()
            if ($body -match '(?m)^Depends on: *(.*?)\s*$')
            {
                $dependencyNumbers = @([regex]::Matches($Matches[1], '#([0-9]+)') | ForEach-Object { [int]$_.Groups[1].Value })
            }
            else
            {
                foreach ($dependencyId in @($item.DependsOn))
                {
                    if ($issueById.ContainsKey($dependencyId))
                    {
                        $dependencyNumbers += [int]$issueById[$dependencyId].number
                    }
                    else
                    {
                        $reasons += "depends on $dependencyId, which has no issue"
                    }
                }
            }
            foreach ($dependencyNumber in $dependencyNumbers)
            {
                if (-not $issueByNumber.ContainsKey($dependencyNumber))
                {
                    $dependencies += [pscustomobject]@{ number = $dependencyNumber; title = ''; state = 'MISSING' }
                    $reasons += "depends on #$dependencyNumber, which does not exist"
                    continue
                }
                $dependency = $issueByNumber[$dependencyNumber]
                $dependencies += [pscustomobject]@{
                    number = $dependencyNumber
                    title = [string]$dependency.title
                    state = [string]$dependency.state
                }
                if ([string]$dependency.state -ne 'CLOSED')
                {
                    $reasons += "depends on #$dependencyNumber ($($dependency.title)), which is open"
                }
            }

            if ($body -match '(?m)^Reference: *(.+?)\s*$')
            {
                $reference = $Matches[1]
            }

            foreach ($pullRequest in @($State.pullRequests))
            {
                $closes = @(@(Get-PropertyValue $pullRequest 'closingIssuesReferences' @()) | ForEach-Object { [int]$_.number })
                $branch = [string](Get-PropertyValue $pullRequest 'headRefName' '')
                $covers = ([string]$pullRequest.title).StartsWith("$($item.Id): ") -or
                    $branch.Contains("/$($item.Id)-") -or ($closes -contains $number)
                if ($covers)
                {
                    $pullRequests += [pscustomobject]@{
                        number = [int]$pullRequest.number
                        title = [string]$pullRequest.title
                        headRefName = $branch
                        isDraft = [bool](Get-PropertyValue $pullRequest 'isDraft' $false)
                        url = [string](Get-PropertyValue $pullRequest 'url' '')
                    }
                    $reasons += "pull request #$($pullRequest.number) ('$($pullRequest.title)') already covers it"
                }
            }

            $status = ''
            if ($projectItemByIssue.ContainsKey($number))
            {
                $projectItem = $projectItemByIssue[$number]
                $status = [string](Get-PropertyValue $projectItem 'status' '')
                # gh names a field's value after the field; property names
                # ignore case, so "Target date" finds "target date".
                $startDate = [string](Get-PropertyValue $projectItem ([string]$Config.project.fields.startDate) '')
                $targetDate = [string](Get-PropertyValue $projectItem ([string]$Config.project.fields.targetDate) '')
                $projectReport = [pscustomobject]@{
                    itemId = [string]$projectItem.id; status = $status; startDate = $startDate; targetDate = $targetDate
                }
                $isOverdue = [bool]($targetDate -and (-not $isClosed) -and ([string]::CompareOrdinal($targetDate, $Today) -lt 0))
                if ($status -ne $todo)
                {
                    $reasons += "its Project status is '$status', not '$todo'"
                }
            }
            else
            {
                $reasons += "issue #$number is not in Project $($Config.project.number)"
            }

            if ($isClosed)
            {
                $itemState = 'done'
            }
            elseif (($status -eq $inProgress) -or ($assignees.Count -gt 0) -or ($pullRequests.Count -gt 0))
            {
                $itemState = 'inProgress'
            }
            elseif ($status -eq $decisionNeeded)
            {
                $itemState = 'decisionNeeded'
            }
        }

        $ready = ($reasons.Count -eq 0)
        if ($ready)
        {
            $itemState = 'ready'
        }
        $reports += [pscustomobject]@{
            id = [string]$item.Id
            title = [string]$item.Title
            system = [string]$item.Section
            milestone = [string]$item.Milestone
            trackerFile = [string]$item.File
            state = $itemState
            ready = $ready
            reasons = @($reasons)
            priority = $isPriority
            overdue = $isOverdue
            issue = $issueReport
            dependsOn = @($dependencies)
            reference = $reference
            project = $projectReport
            openPullRequests = @($pullRequests)
        }
    }
    return $reports
}

# ---------------------------------------------------------------------------
# Dates: start and target dates of items on the Project
# ---------------------------------------------------------------------------

function ConvertTo-PlanDate
{
    # Reads one requested date. Returns an object with:
    #   Kind   'keep' (nothing asked), 'clear' (asked to remove the date),
    #          'set', or 'invalid'
    #   Value  the date as YYYY-MM-DD when Kind is 'set'
    param([string] $Text)

    $trimmed = ([string]$Text).Trim()
    if (-not $trimmed)
    {
        return [pscustomobject]@{ Kind = 'keep'; Value = '' }
    }
    if ($trimmed -ieq 'none')
    {
        return [pscustomobject]@{ Kind = 'clear'; Value = '' }
    }
    $parsed = [datetime]::MinValue
    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $style = [System.Globalization.DateTimeStyles]::None
    if ([datetime]::TryParseExact($trimmed, 'yyyy-MM-dd', $culture, $style, [ref]$parsed))
    {
        return [pscustomobject]@{ Kind = 'set'; Value = $trimmed }
    }
    return [pscustomobject]@{ Kind = 'invalid'; Value = $trimmed }
}

function Get-ItemDatePlan
{
    # Checks requested start and target dates against the items' current
    # state and returns one entry per request, with what would change.
    # -Requests are objects with id, and start and target as YYYY-MM-DD,
    # "none" to remove a date, or empty to leave it as it is.
    #
    # An error means the request cannot be carried out. A warning is for the
    # developer to weigh: a target after its milestone's due date, before the
    # target of an item it depends on, or in the past, and an item that is
    # already done.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [object[]] $Reports = @(),
        [object[]] $Requests = @(),
        [string] $Today = ''
    )

    if (-not $Today)
    {
        $Today = (Get-Date).ToString('yyyy-MM-dd')
    }
    $reportById = @{}
    $reportByIssue = @{}
    foreach ($report in $Reports)
    {
        $reportById[[string]$report.id] = $report
        if ($null -ne $report.issue)
        {
            $reportByIssue[[int]$report.issue.number] = $report
        }
    }
    $dueByMilestone = @{}
    foreach ($milestone in @($Config.tracker.milestones))
    {
        $name = [string](Get-PropertyValue $milestone 'name' '')
        $dueOn = [string](Get-PropertyValue $milestone 'dueOn' '')
        if ($name -and $dueOn)
        {
            $dueByMilestone[$name] = $dueOn
        }
    }

    # First pass: read every request, so that a dependency's new target is
    # known whatever the order of the requests.
    $entries = @()
    $seen = @{}
    foreach ($request in $Requests)
    {
        $id = [string](Get-PropertyValue $request 'id' '')
        $errors = @()
        $start = ConvertTo-PlanDate ([string](Get-PropertyValue $request 'start' ''))
        $target = ConvertTo-PlanDate ([string](Get-PropertyValue $request 'target' ''))
        if ($start.Kind -eq 'invalid')
        {
            $errors += "the start date '$($start.Value)' is not a date written as YYYY-MM-DD, or none"
        }
        if ($target.Kind -eq 'invalid')
        {
            $errors += "the target date '$($target.Value)' is not a date written as YYYY-MM-DD, or none"
        }
        if ($seen.ContainsKey($id))
        {
            $errors += 'is requested twice'
        }
        $seen[$id] = $true

        $report = $null
        if ($reportById.ContainsKey($id))
        {
            $report = $reportById[$id]
        }
        $currentStart = ''
        $currentTarget = ''
        $itemId = ''
        if (($null -eq $report) -or ($null -eq $report.project))
        {
            $errors += 'is not a tracker item with an issue on the Project'
        }
        else
        {
            $itemId = [string]$report.project.itemId
            $currentStart = [string]$report.project.startDate
            $currentTarget = [string]$report.project.targetDate
        }

        $newStart = $currentStart
        if ($start.Kind -eq 'set')
        {
            $newStart = $start.Value
        }
        elseif ($start.Kind -eq 'clear')
        {
            $newStart = ''
        }
        $newTarget = $currentTarget
        if ($target.Kind -eq 'set')
        {
            $newTarget = $target.Value
        }
        elseif ($target.Kind -eq 'clear')
        {
            $newTarget = ''
        }
        if ($newStart -and $newTarget -and ([string]::CompareOrdinal($newStart, $newTarget) -gt 0))
        {
            $errors += "the start date $newStart is after the target date $newTarget"
        }

        $title = ''
        if ($null -ne $report)
        {
            $title = [string]$report.title
        }
        $entries += [pscustomobject]@{
            id = $id
            title = $title
            itemId = $itemId
            currentStart = $currentStart
            currentTarget = $currentTarget
            newStart = $newStart
            newTarget = $newTarget
            changeStart = ($newStart -cne $currentStart)
            changeTarget = ($newTarget -cne $currentTarget)
            errors = @($errors)
            warnings = @()
        }
    }

    # Second pass: the warnings, which compare an item with others.
    $newTargetById = @{}
    foreach ($entry in $entries)
    {
        $newTargetById[$entry.id] = $entry.newTarget
    }
    foreach ($entry in $entries)
    {
        if (-not $reportById.ContainsKey($entry.id))
        {
            continue
        }
        $report = $reportById[$entry.id]
        $warnings = @()
        if ([string]$report.state -eq 'done')
        {
            $warnings += 'the item is already done'
        }
        if ($entry.newTarget -and $entry.changeTarget)
        {
            if ([string]::CompareOrdinal($entry.newTarget, $Today) -lt 0)
            {
                $warnings += "the target date $($entry.newTarget) is in the past"
            }
            $milestone = [string]$report.milestone
            if ($dueByMilestone.ContainsKey($milestone) -and
                ([string]::CompareOrdinal($entry.newTarget, $dueByMilestone[$milestone]) -gt 0))
            {
                $warnings += "the target date $($entry.newTarget) is after $($dueByMilestone[$milestone]), when milestone '$milestone' is due"
            }
        }
        if ($entry.newTarget)
        {
            foreach ($dependency in @($report.dependsOn))
            {
                if (-not $reportByIssue.ContainsKey([int]$dependency.number))
                {
                    continue
                }
                $other = $reportByIssue[[int]$dependency.number]
                if ([string]$other.state -eq 'done')
                {
                    continue
                }
                $otherTarget = ''
                if ($newTargetById.ContainsKey([string]$other.id))
                {
                    $otherTarget = $newTargetById[[string]$other.id]
                }
                elseif ($null -ne $other.project)
                {
                    $otherTarget = [string]$other.project.targetDate
                }
                if ($otherTarget -and ([string]::CompareOrdinal($entry.newTarget, $otherTarget) -lt 0))
                {
                    $warnings += "the target date $($entry.newTarget) is before $otherTarget, the target of $($other.id), which it depends on"
                }
            }
        }
        $entry.warnings = @($warnings)
    }
    return $entries
}

# ---------------------------------------------------------------------------
# Merge gate
# ---------------------------------------------------------------------------

function Test-PathPattern
{
    # Whether a repository-relative path matches a pattern, without regard to
    # case: "folder/" covers the folder and everything in it; a pattern with
    # * or ? is a wildcard over the whole path, and * also matches across
    # folders; anything else names one file, or a folder and its content.
    param([string] $RelativePath, [string] $Pattern)

    $path = $RelativePath.Replace('\', '/').ToLowerInvariant()
    $normalized = $Pattern.Replace('\', '/').ToLowerInvariant()
    while ($normalized.StartsWith('./'))
    {
        $normalized = $normalized.Substring(2)
    }
    if (-not $normalized.Trim('/'))
    {
        return $false
    }
    if ($normalized.EndsWith('/'))
    {
        $folder = $normalized.TrimEnd('/')
        return (($path -eq $folder) -or $path.StartsWith("$folder/"))
    }
    if (($normalized.IndexOf('*') -ge 0) -or ($normalized.IndexOf('?') -ge 0))
    {
        $options = [System.Management.Automation.WildcardOptions]::IgnoreCase
        $wildcard = New-Object System.Management.Automation.WildcardPattern($normalized, $options)
        return $wildcard.IsMatch($path)
    }
    return (($path -eq $normalized) -or $path.StartsWith("$normalized/"))
}

function Read-ReviewerReport
{
    # Reads a pull request comment as a reviewer report. Returns $null when
    # the comment is not one: its first line is not the reviewer's first
    # line. Otherwise returns the reviewed commit, the result line, and, when
    # the text does not have the form the reviewer agent writes, what is
    # wrong with it.
    #
    # The report runs from the "Reviewed" line through the first "Result:"
    # line, with the "Rules read:" line second and the four section headings
    # in their order, each with at least one entry. A summary or a reworded
    # report does not have that form. Blank lines, a code fence around the
    # report, and anything after the "Result:" line are not looked at.
    param([string] $Text)

    $lines = @($Text.Replace("`r", '') -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and ($_ -notmatch '^(```|~~~)') })
    if (($lines.Count -eq 0) -or ($lines[0] -notmatch '^Reviewed ([0-9a-f]{7,40}) on .+ against .+$'))
    {
        return $null
    }
    $commit = $Matches[1]

    $resultIndex = -1
    for ($index = 1; $index -lt $lines.Count; $index++)
    {
        if ($lines[$index] -match '^Result: (clean|changes needed)$')
        {
            $resultIndex = $index
            break
        }
    }
    if ($resultIndex -lt 0)
    {
        return [pscustomobject]@{ commit = $commit; result = ''; problem = "it has no line 'Result: clean' or 'Result: changes needed'" }
    }

    $problem = ''
    if (($lines.Count -lt 2) -or ($lines[1] -notmatch '^Rules read: .+'))
    {
        $problem = "its second line is not the 'Rules read:' line"
    }
    $position = 1
    foreach ($heading in @('## Boundaries', '## Documentation and tracking', '## Conventions', '## Correctness'))
    {
        if ($problem)
        {
            break
        }
        $found = -1
        for ($index = $position + 1; $index -lt $resultIndex; $index++)
        {
            if ($lines[$index] -ceq $heading)
            {
                $found = $index
                break
            }
        }
        if ($found -lt 0)
        {
            $problem = "the section '$heading' is missing before the Result line, or out of order"
        }
        elseif ((($found + 1) -ge $resultIndex) -or (-not $lines[$found + 1].StartsWith('- ')))
        {
            $problem = "the section '$heading' has no entry"
        }
        $position = $found
    }
    return [pscustomobject]@{ commit = $commit; result = $lines[$resultIndex]; problem = $problem }
}

function Get-MergeGateReport
{
    # Evaluates every condition a pull request must meet before it is merged.
    # -PullRequest is the object "gh pr view --json ..." returns; -Collaborators
    # lists the repository's collaborator logins.
    param(
        [Parameter(Mandatory = $true)] $Config,
        [Parameter(Mandatory = $true)] $PullRequest,
        [string[]] $Collaborators = @()
    )

    $conditions = @()
    $author = [string](Get-PropertyValue (Get-PropertyValue $PullRequest 'author') 'login' '')
    $headCommit = [string](Get-PropertyValue $PullRequest 'headRefOid' '')

    $prState = [string](Get-PropertyValue $PullRequest 'state' 'OPEN')
    $conditions += [pscustomobject]@{
        name = 'open'; pass = ($prState -eq 'OPEN'); detail = "the pull request is $($prState.ToLowerInvariant())"
    }

    $isDraft = [bool](Get-PropertyValue $PullRequest 'isDraft' $false)
    $draftDetail = 'it is ready for review'
    if ($isDraft)
    {
        $draftDetail = 'it is still a draft'
    }
    $conditions += [pscustomobject]@{ name = 'not a draft'; pass = (-not $isDraft); detail = $draftDetail }

    $mergeable = [string](Get-PropertyValue $PullRequest 'mergeable' 'UNKNOWN')
    $conditions += [pscustomobject]@{
        name = 'mergeable'; pass = ($mergeable -eq 'MERGEABLE'); detail = "GitHub reports $mergeable"
    }

    # Checks: for each check name, only its latest run on the latest commit counts.
    $latest = @{}
    foreach ($check in @(Get-PropertyValue $PullRequest 'statusCheckRollup' @()))
    {
        $name = [string](Get-PropertyValue $check 'name' '')
        if (-not $name)
        {
            $name = [string](Get-PropertyValue $check 'context' '')
        }
        $time = [string](Get-PropertyValue $check 'startedAt' '')
        if (-not $time)
        {
            $time = [string](Get-PropertyValue $check 'completedAt' '')
        }
        if ((-not $latest.ContainsKey($name)) -or ([string]::CompareOrdinal($time, $latest[$name].time) -ge 0))
        {
            $latest[$name] = [pscustomobject]@{ time = $time; check = $check }
        }
    }
    $checkProblems = @()
    $outcomes = @{}
    foreach ($name in @($latest.Keys | Sort-Object))
    {
        $check = $latest[$name].check
        $outcome = [string](Get-PropertyValue $check 'conclusion' '')
        if (-not $outcome)
        {
            # A commit status has a state instead of a conclusion.
            $outcome = [string](Get-PropertyValue $check 'state' '')
        }
        $status = [string](Get-PropertyValue $check 'status' '')
        if ($status -and ($status -ne 'COMPLETED'))
        {
            $outcome = $status
        }
        $outcomes[$name] = $outcome
        if (@('SUCCESS', 'NEUTRAL', 'SKIPPED') -notcontains $outcome)
        {
            $checkProblems += "'$name' is $outcome"
        }
    }
    # Required checks must have run and succeeded: a check that is missing or
    # skipped is not a check that passed. An entry may name paths; the check
    # is then not required for a change that touches only those paths, such
    # as a build that a workflow skips for documentation-only changes.
    $changedFiles = @(@(Get-PropertyValue $PullRequest 'files' @()) | ForEach-Object { [string](Get-PropertyValue $_ 'path' '') } | Where-Object { $_ })
    $notRequired = @()
    foreach ($entry in @($Config.merge.requiredChecks))
    {
        $required = ''
        $patterns = @()
        if ($entry -is [string])
        {
            $required = $entry
        }
        else
        {
            $required = [string](Get-PropertyValue $entry 'name' '')
            $patterns = @(Get-PropertyValue $entry 'unlessOnlyPaths' @())
        }
        if (-not $required)
        {
            continue
        }
        if (($patterns.Count -gt 0) -and ($changedFiles.Count -gt 0))
        {
            $outside = @($changedFiles | Where-Object {
                    $file = $_
                    @($patterns | Where-Object { Test-PathPattern -RelativePath $file -Pattern ([string]$_) }).Count -eq 0
                })
            if ($outside.Count -eq 0)
            {
                $notRequired += $required
                continue
            }
        }
        if (-not $outcomes.ContainsKey($required))
        {
            $checkProblems += "required check '$required' has not run on the latest commit"
        }
        elseif ($outcomes[$required] -ne 'SUCCESS')
        {
            if ($checkProblems -notcontains "'$required' is $($outcomes[$required])")
            {
                $checkProblems += "required check '$required' is $($outcomes[$required])"
            }
        }
    }
    $checkDetail = "$($latest.Count) check(s) passed on the latest commit"
    if ($latest.Count -eq 0)
    {
        $checkDetail = 'no check ran on GitHub, and the config requires none'
    }
    foreach ($name in $notRequired)
    {
        $checkDetail += "; '$name' is not required for this change, which touches only the paths the config exempts"
    }
    if ($checkProblems.Count -gt 0)
    {
        $checkDetail = $checkProblems -join '; '
    }
    $conditions += [pscustomobject]@{ name = 'checks'; pass = ($checkProblems.Count -eq 0); detail = $checkDetail }

    # Who the developers are: the ones the config names, or else every
    # collaborator of the repository. Naming them keeps a bot or a reader
    # that was given access from counting as a developer.
    $developers = @(@($Config.team.developers) | ForEach-Object { [string]$_ } | Where-Object { $_ })
    $developersNamed = ($developers.Count -gt 0)
    if (-not $developersNamed)
    {
        $developers = @($Collaborators)
    }

    # Approval, as merge.approval says:
    #   reviewer  a clean reviewer report posted on the pull request
    #   review    approving reviews by other developers, merge.approvals of them
    #   auto      "review" when there are two or more developers, "reviewer"
    #             when there is one
    $approvalSetting = [string]$Config.merge.approval
    $mode = ''
    if (@('reviewer', 'review') -contains $approvalSetting)
    {
        $mode = $approvalSetting
    }
    elseif ($developers.Count -ge 2)
    {
        $mode = 'review'
    }
    elseif ($developers.Count -eq 1)
    {
        $mode = 'reviewer'
    }
    $approvalsRequired = 1
    [void][int]::TryParse([string]$Config.merge.approvals, [ref]$approvalsRequired)
    if ($approvalsRequired -lt 1)
    {
        $approvalsRequired = 1
    }

    # Whom task-finish asks for a review, as merge.requestReview says:
    # the other developers, nobody, or the logins it lists.
    $reviewRequest = @()
    $requestSetting = $Config.merge.requestReview
    if ($requestSetting -is [string])
    {
        if ($requestSetting -eq 'others')
        {
            $reviewRequest = @($developers)
        }
    }
    else
    {
        $reviewRequest = @(@($requestSetting) | ForEach-Object { [string]$_ } | Where-Object { $_ })
    }
    $reviewRequest = @($reviewRequest | Where-Object { $_ -ne $author })

    $approvalPass = $false
    $approvalDetail = ''
    $commitsAfterReview = 0
    if (-not $mode)
    {
        $approvalDetail = 'the list of collaborators could not be read, so the gate cannot tell which approval applies; naming the developers in team.developers of the config makes it independent of that list'
    }
    elseif ($mode -eq 'review')
    {
        # For each other developer, the latest review that approves or asks
        # for changes. A later comment does not withdraw either.
        $latest = [ordered]@{}
        $reviews = @(@(Get-PropertyValue $PullRequest 'reviews' @()) | Where-Object {
                @('APPROVED', 'CHANGES_REQUESTED') -contains [string](Get-PropertyValue $_ 'state' '')
            } | Sort-Object { [string](Get-PropertyValue $_ 'submittedAt' '') })
        foreach ($review in $reviews)
        {
            $reviewer = [string](Get-PropertyValue (Get-PropertyValue $review 'author') 'login' '')
            if ((-not $reviewer) -or ($reviewer -eq $author))
            {
                continue
            }
            if ($developersNamed -and ($developers -notcontains $reviewer))
            {
                continue
            }
            $latest[$reviewer] = [string]$review.state
        }
        $approvers = @($latest.Keys | Where-Object { $latest[$_] -eq 'APPROVED' })
        $objectors = @($latest.Keys | Where-Object { $latest[$_] -eq 'CHANGES_REQUESTED' })
        if ($objectors.Count -gt 0)
        {
            $approvalDetail = "$($objectors -join ', ') requested changes"
        }
        elseif ($approvers.Count -ge $approvalsRequired)
        {
            $approvalPass = $true
            $approvalDetail = "approved by $($approvers -join ', ')"
        }
        elseif ($approvers.Count -eq 0)
        {
            $approvalDetail = 'no review by another developer approves it yet'
            if ($approvalsRequired -gt 1)
            {
                $approvalDetail += "; $approvalsRequired approvals are needed"
            }
        }
        else
        {
            $approvalDetail = "$($approvers.Count) of $approvalsRequired approvals: approved by $($approvers -join ', ')"
        }
    }
    else
    {
        $commits = @(@(Get-PropertyValue $PullRequest 'commits' @()) | ForEach-Object { [string](Get-PropertyValue $_ 'oid' '') })
        if ($headCommit)
        {
            $commits += $headCommit
        }
        $report = $null
        $comments = @(@(Get-PropertyValue $PullRequest 'comments' @()) | Sort-Object { [string](Get-PropertyValue $_ 'createdAt' '') })
        foreach ($comment in $comments)
        {
            $candidate = Read-ReviewerReport -Text ([string](Get-PropertyValue $comment 'body' ''))
            if ($null -ne $candidate)
            {
                $report = $candidate
            }
        }
        if ($null -eq $report)
        {
            $approvalDetail = 'no reviewer report is posted on the pull request'
        }
        elseif ($report.problem)
        {
            $approvalDetail = "the latest reviewer report is not as the reviewer writes it: $($report.problem). Run the reviewer again and post its report unchanged; a report is never edited"
        }
        elseif (@($commits | Where-Object { $_.StartsWith($report.commit) }).Count -eq 0)
        {
            $approvalDetail = "the latest reviewer report is for commit $($report.commit), which is not a commit of this pull request"
        }
        elseif ($report.result -ne 'Result: clean')
        {
            $approvalDetail = "the latest reviewer report ends with '$($report.result)'"
        }
        else
        {
            $approvalPass = $true
            $approvalDetail = "the latest reviewer report, for commit $($report.commit), is clean"

            # Some later commits need no new review: one that only merges the
            # base branch, or a quick correction of a finding in the report.
            # So later commits do not fail the gate. They are counted, so
            # that whoever merges looks at them first.
            $ordered = @($commits | Select-Object -Unique)
            for ($index = 0; $index -lt $ordered.Count; $index++)
            {
                if ($ordered[$index].StartsWith($report.commit))
                {
                    $commitsAfterReview = $ordered.Count - 1 - $index
                    break
                }
            }
            if ($commitsAfterReview -gt 0)
            {
                $approvalDetail += "; $commitsAfterReview later commit(s) are not reviewed"
            }
        }
    }
    $conditions += [pscustomobject]@{ name = 'approval'; pass = $approvalPass; detail = $approvalDetail }

    return [pscustomobject]@{
        pullRequest = [pscustomobject]@{
            number = [int](Get-PropertyValue $PullRequest 'number' 0)
            title = [string](Get-PropertyValue $PullRequest 'title' '')
            url = [string](Get-PropertyValue $PullRequest 'url' '')
            headRefName = [string](Get-PropertyValue $PullRequest 'headRefName' '')
            baseRefName = [string](Get-PropertyValue $PullRequest 'baseRefName' '')
            headCommit = $headCommit
            author = $author
        }
        mode = $mode
        approvalsRequired = $approvalsRequired
        commitsAfterReview = $commitsAfterReview
        # The checks that passed on GitHub for the latest commit, by name.
        githubChecks = @($outcomes.Keys | Where-Object { $outcomes[$_] -eq 'SUCCESS' } | Sort-Object)
        developers = @($developers)
        reviewRequest = @($reviewRequest)
        collaborators = @($Collaborators)
        conditions = @($conditions)
        pass = (@($conditions | Where-Object { -not $_.pass }).Count -eq 0)
    }
}
