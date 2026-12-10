# Exercise workflow install/uninstall in temporary homes using Windows PowerShell 5.1.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'scripts\Qwen.Workflow.ps1')
$script:Utf8 = New-Object System.Text.UTF8Encoding $false
$installer = [Management.Automation.Language.Parser]::ParseFile((Join-Path $repo 'install.ps1'), [ref]$null, [ref]$null)
foreach ($name in 'Read-Utf8File','Write-Utf8File','Backup-UserFile') {
    $fn = $installer.Find({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true)
    . ([ScriptBlock]::Create($fn.Extent.Text))
}
$templates = Join-Path $repo 'templates'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('qwen-workflow-test-' + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($tmp)
try {
    $custom = Join-Path $tmp 'custom home'
    $fresh = Join-Path $tmp 'fresh home'
    $existing = Join-Path $tmp 'existing block'
    $partial = Join-Path $tmp 'partial'
    $noNewline = Join-Path $tmp 'append test'
    $unmodified = Join-Path $tmp 'unchanged text'
    $agents = Join-Path $custom 'AGENTS.md'
    $ordinary = Join-Path $custom 'agents\critic.toml'
    $edited = Join-Path $custom 'agents\architect.toml'
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $ordinary))
    $original = "User rules`nKeep my trailing space  "
    [IO.File]::WriteAllText($agents, $original, [Text.Encoding]::Unicode)
    # Even byte-identical preexisting files belong to the user.
    [IO.File]::Copy((Join-Path $templates 'agents\critic.toml'), $ordinary)
    Install-QwenWorkflow $tmp $custom $templates
    if (![IO.File]::ReadAllText($agents).StartsWith($original)) { throw 'Existing AGENTS.md whitespace changed.' }
    [IO.File]::AppendAllText($agents, "`r`nMore user rules`n", [Text.Encoding]::Unicode)
    [IO.File]::AppendAllText($edited, '# customized')
    Install-QwenWorkflow $tmp $custom $templates
    Install-QwenWorkflow $tmp $fresh $templates
    $originalBlock = [IO.File]::ReadAllText((Join-Path $templates 'AGENTS.qwen.md'))
    Write-Utf8File (Join-Path $existing 'AGENTS.md') $originalBlock
    Install-QwenWorkflow $tmp $existing $templates
    foreach ($fixture in $noNewline,$unmodified) {
        Write-Utf8File (Join-Path $fixture 'AGENTS.md') 'original'
        Install-QwenWorkflow $tmp $fixture $templates
    }
    Add-Content -LiteralPath (Join-Path $noNewline 'AGENTS.md') -Value 'appended'

    # Simulate an install failing partway through, then retry the uninstaller.
    Write-Utf8File (Join-Path $partial 'skills') 'preexisting file'
    $failed = $false
    try { Install-QwenWorkflow $tmp $partial $templates } catch { $failed = $true }
    if (!$failed -or !(Test-Path (Join-Path $partial 'agents\architect.toml'))) { throw 'Partial install fixture failed.' }

    Remove-QwenWorkflow $tmp
    Remove-QwenWorkflow $tmp
    if (!(Test-Path $ordinary) -or !(Test-Path $edited) -or ![IO.File]::ReadAllText($edited).EndsWith('# customized')) {
        throw 'Preexisting or user-edited role was removed.'
    }
    $expected = $original + "`r`nMore user rules`n"
    $bytes = [Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes($expected)
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($agents)) -ne [Convert]::ToBase64String($bytes)) {
        throw 'AGENTS.md surrounding content or encoding changed.'
    }
    if ([IO.File]::ReadAllText((Join-Path $existing 'AGENTS.md')) -cne $originalBlock) { throw 'Unowned block changed.' }
    if ([IO.File]::ReadAllText((Join-Path $noNewline 'AGENTS.md')) -cne "original`r`nappended`r`n") {
        throw 'An ordinary Add-Content append lost its line boundary.'
    }
    if ([IO.File]::ReadAllText((Join-Path $unmodified 'AGENTS.md')) -cne 'original') { throw 'Extra newline after cleanup.' }
    foreach ($path in "$fresh\AGENTS.md","$fresh\agents\critic.toml","$custom\skills\flagship-code\SKILL.md",
                         "$partial\agents\architect.toml","$tmp\qwen.workflow.json") {
        if (Test-Path -LiteralPath $path) { throw "Cleanup left $path" }
    }
    if (!(Test-Path -LiteralPath "$partial\skills" -PathType Leaf)) { throw 'Unrelated file removed.' }
    # A manifest failure must leave no untracked content in the home.
    & {
        function Save-QwenWorkflowManifest { throw 'simulated manifest write failure' }
        $failedHome = Join-Path $tmp 'failed home'
        $rulesPath = Join-Path $failedHome 'AGENTS.md'
        Write-Utf8File $rulesPath 'keep'
        foreach ($phase in 'role','rules') {
            if ($phase -eq 'rules') {
                foreach ($relative in $script:QwenWorkflowFiles) { Write-Utf8File (Join-Path $failedHome $relative) 'mine' }
            }
            $failed = $false
            try { Install-QwenWorkflow $tmp $failedHome $templates }
            catch { if ($_.Exception.Message -ne 'simulated manifest write failure') { throw }; $failed = $true }
            if (!$failed -or (Read-Utf8File $rulesPath) -cne 'keep') { throw "Untracked changes in $phase phase." }
            if ($phase -eq 'role' -and (Test-Path (Join-Path $failedHome $script:QwenWorkflowFiles[0]))) { throw 'Untracked role.' }
        }
    }
    Write-Output 'Workflow install, reinstall, partial-install cleanup, custom homes and edit preservation passed.'
} finally {
    $testRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $target = (Resolve-Path -LiteralPath $tmp).Path
    if ((Split-Path -Parent $target) -eq $testRoot -and (Split-Path -Leaf $target) -like 'qwen-workflow-test-*') {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
}
