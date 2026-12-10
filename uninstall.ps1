<#
.SYNOPSIS
    Remove the local Qwen Codex setup this repo installed.

.DESCRIPTION
    Stops the server and catalog, removes logon tasks, the Tailscale firewall
    rule, the marked Codex provider block, the qwen profile functions, and the
    QWEN_API_KEY user variable. Backups are written before Codex files change.
    Model files stay unless you pass -RemoveFiles.
    OpenSSH Server is left installed. Firewall and DefaultShell changes are
    restored when this installer made them and the state file is still present.

.PARAMETER InstallDir
    Folder that contains qwen.config.json. If omitted, the script reads the
    path from your PowerShell profile, then tries C:\Qwen.

.PARAMETER RemoveFiles
    Delete the install folder, including the model. Refuses to delete a folder
    that does not contain qwen.config.json.

.PARAMETER Yes
    Skip the confirmation prompt. With -RemoveFiles, also skip the DELETE prompt.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 -InstallDir C:\Qwen -RemoveFiles

.NOTES
    Run from an Administrator PowerShell. This does not uninstall Tailscale,
    the Codex CLI, the Codex desktop app, Python, or the NVIDIA driver.
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$InstallDir = '',
    [switch]$RemoveFiles,
    [switch]$Yes
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (Get-Variable -Name PSNativeCommandUseErrorActionPreference -ErrorAction SilentlyContinue) {
    $PSNativeCommandUseErrorActionPreference = $false
}

# Keep these two lines identical in install.ps1.
$script:ManagedBegin = '# BEGIN qwen-local (managed by qwen4-local-codex install.ps1)'
$script:ManagedEnd = '# END qwen-local (managed by qwen4-local-codex install.ps1)'
$script:Utf8 = New-Object System.Text.UTF8Encoding $false

function Write-Step {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ''
    Write-Host "== $Message" -ForegroundColor Cyan
}

function Read-Utf8File {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    return [System.IO.File]::ReadAllText($Path, $script:Utf8)
}

function Write-Utf8File {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )
    [System.IO.File]::WriteAllText($Path, $Text, $script:Utf8)
}

function Backup-UserFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = "$Path.bak-$stamp"
    Copy-Item -LiteralPath $Path -Destination $dest
    Write-Host "Backed up to $dest"
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Remove-ManagedBlock {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $text = Read-Utf8File -Path $Path
    if (-not $text.Contains($script:ManagedBegin)) {
        return
    }
    if (-not $text.Contains($script:ManagedEnd)) {
        Write-Host "Skipped $Path because the managed block has a begin marker and no end marker."
        return
    }
    Backup-UserFile -Path $Path
    $pattern = [regex]::Escape($script:ManagedBegin) + '[\s\S]*?' + [regex]::Escape($script:ManagedEnd) + '\r?\n?'
    $updated = [regex]::Replace($text, $pattern, '', 1)
    Write-Utf8File -Path $Path -Text $updated
    Write-Host "Removed the managed block from $Path"
}

function Get-InstallDirFromProfile {
    $profiles = @(
        (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
        (Join-Path $env:USERPROFILE 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1')
    )
    foreach ($profileFile in $profiles) {
        $text = Read-Utf8File -Path $profileFile
        if ($text -match "'([^']+)\\qwen-codex\.ps1'") {
            return (Split-Path -Parent $Matches[1])
        }
    }
    return ''
}

function Stop-LlamaFromFolder {
    param([Parameter(Mandatory = $true)][string]$Root)
    $server = Join-Path $Root 'llama.cpp\llama-server.exe'
    $procs = @(Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue)
    foreach ($proc in $procs) {
        $path = $null
        try { $path = $proc.Path } catch { $path = $null }
        if ($path -and ($path -eq $server)) {
            Write-Host "Stopping llama-server PID $($proc.Id)"
            Stop-Process -Id $proc.Id -Force
        }
    }
}

function Stop-CatalogFromFolder {
    param([Parameter(Mandatory = $true)][string]$Root)
    $needle = $Root.ToLowerInvariant()
    $procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $null -ne $_.Name -and $_.Name -match '^(python|pythonw)\.exe$' -and $null -ne $_.CommandLine -and $_.CommandLine.ToLowerInvariant().Contains('catalog-server.py') -and $_.CommandLine.ToLowerInvariant().Contains($needle)
    })
    foreach ($proc in $procs) {
        Write-Host "Stopping catalog server PID $($proc.ProcessId)"
        Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
    }
}

function Remove-UserPathEntry {
    param([Parameter(Mandatory = $true)][string]$Entry)
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ([string]::IsNullOrWhiteSpace($userPath)) { return }
    $norm = $Entry.TrimEnd('\')
    $kept = @($userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and $_.TrimEnd('\') -ne $norm })
    [Environment]::SetEnvironmentVariable('Path', ($kept -join ';'), 'User')
}

try {
    if ($env:OS -ne 'Windows_NT') {
        throw 'uninstall.ps1 runs on Windows.'
    }
    if (-not (Test-IsAdministrator)) {
        throw "Run uninstall.ps1 from an Administrator PowerShell:`n  powershell -ExecutionPolicy Bypass -File .\uninstall.ps1"
    }

    $root = $InstallDir
    if ([string]::IsNullOrWhiteSpace($root)) {
        $root = Get-InstallDirFromProfile
    }
    if ([string]::IsNullOrWhiteSpace($root) -and (Test-Path -LiteralPath 'C:\Qwen\qwen.config.json')) {
        $root = 'C:\Qwen'
    }
    if ([string]::IsNullOrWhiteSpace($root)) {
        throw 'Could not find the install folder. Re-run with -InstallDir C:\Qwen (or the folder you chose).'
    }
    $root = [System.IO.Path]::GetFullPath($root)
    $statePath = Join-Path $root 'qwen.install-state.json'
    $state = $null
    if (Test-Path -LiteralPath $statePath) {
        $state = Read-Utf8File -Path $statePath | ConvertFrom-Json
    }

    Write-Host "This will remove the Qwen Codex setup in $root" -ForegroundColor Yellow
    Write-Host '- Stop the server and the catalog'
    Write-Host '- Remove the Qwen server, Qwen catalog, and Qwen GPU power limit tasks'
    Write-Host '- Remove the Tailscale firewall rule for the Qwen port'
    Write-Host '- Remove the qwen functions from your PowerShell profiles'
    Write-Host '- Remove the managed provider block from Codex config.toml (a backup is made first)'
    Write-Host '- Remove installed, unchanged Qwen coding roles and skill files and the managed AGENTS.md section'
    Write-Host '- Remove the QWEN_API_KEY user environment variable'
    if ($RemoveFiles) {
        Write-Host "- DELETE the folder $root, including the model" -ForegroundColor Red
    } else {
        Write-Host "- Leave the files in $root (pass -RemoveFiles to delete them)"
    }
    Write-Host 'OpenSSH, Tailscale, Codex, and Python are not uninstalled.'
    if (-not $Yes) {
        $answer = Read-Host 'Proceed? (yes / no)'
        if ($answer.Trim() -notmatch '^(y|yes)$') {
            Write-Host 'Stopped. Nothing was changed.'
            exit 0
        }
    }

    Write-Step 'Stopping processes'
    Stop-LlamaFromFolder -Root $root
    Stop-CatalogFromFolder -Root $root

    Write-Step 'Removing scheduled tasks'
    foreach ($taskName in @('Qwen server', 'Qwen catalog', 'Qwen GPU power limit')) {
        $existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
        if ($existing) {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
            Write-Host "Removed task: $taskName"
        }
    }

    Write-Step 'Removing the Qwen firewall rule'
    $rule = @(Get-NetFirewallRule -DisplayName 'Qwen llama-server (Tailscale only)' -ErrorAction SilentlyContinue)
    if ($rule.Count -gt 0) {
        Remove-NetFirewallRule -DisplayName 'Qwen llama-server (Tailscale only)'
        Write-Host 'Removed the Qwen Tailscale firewall rule.'
    }

    if ($null -ne $state) {
        Write-Step 'Restoring SSH changes recorded by the installer'
        $rules = @()
        $rulesProp = $state.PSObject.Properties['openSshRules']
        if ($null -ne $rulesProp -and $null -ne $rulesProp.Value) {
            $rules = @($rulesProp.Value)
        }
        foreach ($entry in $rules) {
            $nameProp = $entry.PSObject.Properties['Name']
            if ($null -eq $nameProp) { continue }
            $ruleName = [string]$nameProp.Value
            $created = $false
            $createdProp = $entry.PSObject.Properties['Created']
            if ($null -ne $createdProp) { $created = [bool]$createdProp.Value }
            if ($created) {
                $live = Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue
                if ($live) {
                    Remove-NetFirewallRule -Name $ruleName
                    Write-Host "Removed firewall rule $ruleName that this installer created."
                }
            } else {
                $remoteProp = $entry.PSObject.Properties['RemoteAddress']
                if ($null -ne $remoteProp -and $null -ne $remoteProp.Value) {
                    $remote = @($remoteProp.Value)
                    Set-NetFirewallRule -Name $ruleName -RemoteAddress $remote
                    Write-Host "Restored firewall rule $ruleName to its previous remote address."
                }
            }
        }
        $setShell = $false
        $setProp = $state.PSObject.Properties['setDefaultShell']
        if ($null -ne $setProp) { $setShell = [bool]$setProp.Value }
        if ($setShell) {
            $reg = 'HKLM:\SOFTWARE\OpenSSH'
            $previous = $null
            $prevProp = $state.PSObject.Properties['previousDefaultShell']
            if ($null -ne $prevProp) { $previous = $prevProp.Value }
            if ([string]::IsNullOrWhiteSpace([string]$previous)) {
                Remove-ItemProperty -Path $reg -Name DefaultShell -ErrorAction SilentlyContinue
                Write-Host 'Removed the OpenSSH DefaultShell value this installer set.'
            } else {
                New-ItemProperty -Path $reg -Name DefaultShell -Value ([string]$previous) -PropertyType String -Force | Out-Null
                Write-Host 'Restored the previous OpenSSH DefaultShell.'
            }
        }
        $installedSsh = $false
        $sshProp = $state.PSObject.Properties['openSshInstalledByUs']
        if ($null -ne $sshProp) { $installedSsh = [bool]$sshProp.Value }
        if ($installedSsh) {
            Write-Host 'OpenSSH Server was installed by the Qwen installer and was left in place.'
            Write-Host 'Remove it in Settings, Optional features, if you do not want it.'
        }
        $policyChanged = $false
        $policyProp = $state.PSObject.Properties['executionPolicyChanged']
        if ($null -ne $policyProp) { $policyChanged = [bool]$policyProp.Value }
        if ($policyChanged) {
            $previousPolicy = 'Undefined'
            $prevPolicyProp = $state.PSObject.Properties['previousExecutionPolicy']
            if ($null -ne $prevPolicyProp -and -not [string]::IsNullOrWhiteSpace([string]$prevPolicyProp.Value)) {
                $previousPolicy = [string]$prevPolicyProp.Value
            }
            Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy $previousPolicy -Force
            Write-Host "Restored the current-user execution policy to $previousPolicy."
        }
        $confCreated = $false
        $confProp = $state.PSObject.Properties['psmuxConfCreated']
        if ($null -ne $confProp) { $confCreated = [bool]$confProp.Value }
        if ($confCreated) {
            $confPath = Join-Path $env:USERPROFILE '.psmux.conf'
            $template = Join-Path $PSScriptRoot 'templates\psmux.conf'
            $expected = ''
            if (Test-Path -LiteralPath $template) {
                $expected = (Read-Utf8File -Path $template).Trim()
            }
            $current = (Read-Utf8File -Path $confPath).Trim()
            if ($current.Length -gt 0 -and $current -eq $expected) {
                Remove-Item -LiteralPath $confPath -Force
                Write-Host "Removed $confPath"
            } else {
                Write-Host "Left $confPath in place because it is not the one line this installer wrote."
            }
        }
    } else {
        Write-Host 'No qwen.install-state.json was found. SSH firewall and DefaultShell were not changed by this uninstall.'
    }

    Write-Step 'Codex config and PowerShell profile'
    . (Join-Path $PSScriptRoot 'scripts\Qwen.Workflow.ps1')
    Remove-QwenWorkflow -InstallDir $root
    $codexHomes = @()
    if (-not [string]::IsNullOrWhiteSpace($env:CODEX_HOME)) { $codexHomes += $env:CODEX_HOME }
    $codexHomes += (Join-Path $env:USERPROFILE '.codex')
    foreach ($codexHome in $codexHomes) {
        Remove-ManagedBlock -Path (Join-Path $codexHome 'config.toml')
        $profileToml = Join-Path $codexHome 'qwen-local.config.toml'
        if (Test-Path -LiteralPath $profileToml) {
            Backup-UserFile -Path $profileToml
            Remove-Item -LiteralPath $profileToml -Force
            Write-Host "Removed $profileToml"
        }
    }
    foreach ($profileFile in @(
        (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
        (Join-Path $env:USERPROFILE 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1')
    )) {
        Remove-ManagedBlock -Path $profileFile
    }

    Remove-UserPathEntry -Entry (Join-Path $root 'tools\psmux')
    [Environment]::SetEnvironmentVariable('QWEN_API_KEY', $null, 'User')
    Write-Host 'Removed the QWEN_API_KEY user environment variable.'

    $desktop = [Environment]::GetFolderPath('Desktop')
    $shortcutNames = @('Start Qwen.lnk', 'Stop Qwen.lnk', 'Qwen Codex.lnk')
    $shell = New-Object -ComObject WScript.Shell
    foreach ($name in $shortcutNames) {
        $linkPath = Join-Path $desktop $name
        if (-not (Test-Path -LiteralPath $linkPath)) { continue }
        $link = $shell.CreateShortcut($linkPath)
        if ($link.Arguments -like "*$root*") {
            Remove-Item -LiteralPath $linkPath -Force
            Write-Host "Removed shortcut $linkPath"
        }
    }
    $urlPath = Join-Path $desktop 'Qwen Chat.url'
    if (Test-Path -LiteralPath $urlPath) {
        $urlText = Read-Utf8File -Path $urlPath
        if ($urlText -match '127\.0\.0\.1:\d+') {
            Remove-Item -LiteralPath $urlPath -Force
            Write-Host "Removed $urlPath"
        }
    }

    if ($RemoveFiles) {
        $settings = Join-Path $root 'qwen.config.json'
        if (-not (Test-Path -LiteralPath $settings)) {
            throw "Refusing to delete $root because qwen.config.json is not there."
        }
        $windows = [System.IO.Path]::GetFullPath($env:SystemRoot)
        if ($root.Length -lt 4 -or $root.TrimEnd('\') -eq 'C:' -or $root.StartsWith($windows)) {
            throw "Refusing to delete $root."
        }
        if (-not $Yes) {
            $typed = Read-Host "Type DELETE to remove $root and the model files"
            if ($typed.Trim() -ne 'DELETE') {
                Write-Host 'The folder was kept.'
                $RemoveFiles = $false
            }
        }
        if ($RemoveFiles) {
            Remove-Item -LiteralPath $root -Recurse -Force
            Write-Host "Deleted $root"
        }
    }

    Write-Host ''
    Write-Host 'Uninstall finished.' -ForegroundColor Green
    Write-Host 'administrators_authorized_keys was left in place if remote access had been set up.'
    Write-Host 'Open a new terminal so the old qwen function is gone from the session.'
    exit 0
} catch {
    Write-Host ''
    Write-Host 'Uninstall stopped.' -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    if ($_.ScriptStackTrace) { Write-Host $_.ScriptStackTrace }
    exit 1
}
