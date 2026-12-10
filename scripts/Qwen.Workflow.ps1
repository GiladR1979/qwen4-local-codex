# Shared by the Windows installer and uninstaller. Ownership lives with the
# installation so uninstall still finds a custom CODEX_HOME after it changes.
$script:QwenWorkflowFiles = @(
    'agents\architect.toml', 'agents\implementer.toml', 'agents\test_oracle.toml',
    'agents\critic.toml', 'skills\flagship-code\SKILL.md', 'skills\flagship-code\scripts\read_only.py'
)
$script:QwenRulesBegin = '<!-- qwen-local-coding:begin -->'
$script:QwenRulesEnd = '<!-- qwen-local-coding:end -->'

function Get-QwenWorkflowText {
    param([string]$Path)
    $utf8 = New-Object System.Text.UTF8Encoding $false
    if (!(Test-Path -LiteralPath $Path)) { return @{ Text = ''; Encoding = $utf8 } }
    $reader = New-Object System.IO.StreamReader($Path, $utf8, $true)
    try {
        $text = $reader.ReadToEnd()
        return @{ Text = $text; Encoding = $reader.CurrentEncoding }
    } finally { $reader.Dispose() }
}

function Save-QwenWorkflowManifest {
    param([string]$Path, [object[]]$Homes)
    $temp = Join-Path ([IO.Path]::GetDirectoryName($Path)) ("qwen-workflow-{0}.tmp" -f [guid]::NewGuid())
    try {
        Write-Utf8File $temp (@{ homes = $Homes } | ConvertTo-Json -Depth 6)
        if (Test-Path -LiteralPath $Path) {
            [IO.File]::Replace($temp, $Path, [System.Management.Automation.Language.NullString]::Value)
        } else { [IO.File]::Move($temp, $Path) }
    } finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force } }
}

function Install-QwenWorkflow {
    param([string]$InstallDir, [string]$CodexHome, [string]$Templates)
    $manifest = Join-Path $InstallDir 'qwen.workflow.json'
    $homes = @()
    if (Test-Path -LiteralPath $manifest) {
        $homes = @((Read-Utf8File $manifest | ConvertFrom-Json).homes)
    }
    $CodexHome = [IO.Path]::GetFullPath([IO.Path]::Combine($CodexHome, '.'))
    $record = $homes | Where-Object { $_.home -eq $CodexHome }
    if (!$record) {
        $record = [pscustomobject]@{ home = $CodexHome; files = @(); rules = $null }
        $homes += $record
    }

    foreach ($relative in $script:QwenWorkflowFiles) {
        $target = Join-Path $CodexHome $relative
        if (Test-Path -LiteralPath $target) { continue }
        $source = Join-Path $Templates $relative
        $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        $previousFiles = $record.files
        $record.files = @($record.files | Where-Object { $_.path -ne $relative }) + @(@{ path = $relative; hash = $hash })
        Save-QwenWorkflowManifest $manifest $homes
        try { [IO.File]::Copy($source, $target) }
        catch {
            $record.files = $previousFiles
            Save-QwenWorkflowManifest $manifest $homes
            throw
        }
    }
    $agents = Join-Path $CodexHome 'AGENTS.md'
    $document = Get-QwenWorkflowText $agents
    $addRules = !$document.Text.Contains($script:QwenRulesBegin) -and !$document.Text.Contains($script:QwenRulesEnd)
    if ($addRules) {
        $rules = (Read-Utf8File (Join-Path $Templates 'AGENTS.qwen.md')).TrimEnd([char[]]"`r`n")
        if (!$rules.StartsWith($script:QwenRulesBegin) -or !$rules.EndsWith($script:QwenRulesEnd)) {
            throw 'The Qwen coding rules template is missing its managed markers.'
        }
        $joiner = ''
        if ($document.Text -and !$document.Text.EndsWith("`n")) { $joiner = "`r`n" }
        $ending = "`r`n"
        $created = !(Test-Path -LiteralPath $agents)
        Backup-UserFile $agents
        $previousRules = $record.rules
        $record.rules = @{ created = $created; joiner = $joiner; ending = $ending }
        Save-QwenWorkflowManifest $manifest $homes
        try { [IO.File]::AppendAllText($agents, ($joiner + $rules + $ending), $document.Encoding) }
        catch {
            $record.rules = $previousRules
            Save-QwenWorkflowManifest $manifest $homes
            throw
        }
    }
}

function Remove-QwenWorkflow {
    param([string]$InstallDir)
    $manifest = Join-Path $InstallDir 'qwen.workflow.json'
    if (!(Test-Path -LiteralPath $manifest)) { return }
    foreach ($record in (Read-Utf8File $manifest | ConvertFrom-Json).homes) {
        foreach ($entry in $record.files) {
            if ($entry.path -notin $script:QwenWorkflowFiles) { throw "Unexpected managed workflow path: $($entry.path)" }
            $target = Join-Path $record.home $entry.path
            if ((Test-Path -LiteralPath $target -PathType Leaf) -and
                (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -eq $entry.hash) {
                Remove-Item -LiteralPath $target -Force
            }
        }
        $agents = Join-Path $record.home 'AGENTS.md'
        if (!$record.rules -or !(Test-Path -LiteralPath $agents -PathType Leaf)) { continue }
        $document = Get-QwenWorkflowText $agents
        $text = $document.Text
        $begin = [regex]::Escape($script:QwenRulesBegin)
        $end = [regex]::Escape($script:QwenRulesEnd)
        if ([regex]::Matches($text, "(?m)^$begin\r?$").Count -ne 1 -or
            [regex]::Matches($text, "(?m)^$end\r?$").Count -ne 1) { continue }
        $block = [regex]::Match($text, "(?ms)^$begin\r?\n.*?^$end(?=\r?$)")
        if (!$block.Success) { continue }
        $before = $text.Substring(0, $block.Index)
        $after = $text.Substring($block.Index + $block.Length)
        if ($record.rules.ending -and $after.StartsWith($record.rules.ending)) {
            $after = $after.Substring($record.rules.ending.Length)
        }
        # Keep the line break when a later append depends on it to separate
        # two user-authored lines. Otherwise restore the original end of file.
        if ($record.rules.joiner -and $before.EndsWith($record.rules.joiner) -and
            (!$after -or $after.StartsWith("`r") -or $after.StartsWith("`n"))) {
            $before = $before.Substring(0, $before.Length - $record.rules.joiner.Length)
        }
        Backup-UserFile $agents
        if ($record.rules.created -and !$before -and !$after) { Remove-Item -LiteralPath $agents -Force }
        else { [IO.File]::WriteAllText($agents, ($before + $after), $document.Encoding) }
    }
    Remove-Item -LiteralPath $manifest -Force
}
