<#
.SYNOPSIS
    Start the local server if needed, then open Codex with the qwen-local profile.

.DESCRIPTION
    This is what the qwen command runs. Extra arguments are passed to the Codex CLI.
    Examples: qwen resume --last
              qwen -c model_reasoning_effort=xhigh

.PARAMETER Path
    Project folder Codex should open. Defaults to the current folder.

.PARAMETER Rest
    Remaining arguments, forwarded to codex.
#>
[CmdletBinding()]
param(
    [string]$Path = (Get-Location).Path,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Rest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$common = Join-Path $PSScriptRoot 'Qwen.Common.ps1'
if (-not (Test-Path -LiteralPath $common)) {
    throw "Missing $common. Keep the Qwen scripts in the same folder."
}
. $common

$settings = Get-QwenConfig -InstallDir $PSScriptRoot
$port = [int](Get-QwenSetting $settings 'port' 8090)
$catalogPort = [int](Get-QwenSetting $settings 'catalogPort' 8091)

function Test-QwenHealth {
    try {
        $health = Invoke-RestMethod -Uri "http://127.0.0.1:$port/health" -TimeoutSec 2
        if ($null -eq $health) { return $false }
        $prop = $health.PSObject.Properties['status']
        if ($null -eq $prop) { return $false }
        return ("$($prop.Value)" -eq 'ok')
    } catch {
        return $false
    }
}

$up = Test-QwenHealth
if (-not $up) {
    Write-Host 'Starting Qwen server (takes about 40 seconds on the tested PC)...' -ForegroundColor Yellow
    $startScript = Join-Path $PSScriptRoot 'start-qwen.ps1'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $startScript
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    for ($i = 0; $i -lt 60 -and -not $up; $i++) {
        Start-Sleep -Seconds 3
        $up = Test-QwenHealth
        if (-not $up -and (($i % 5) -eq 4)) {
            $waited = ($i + 1) * 3
            Write-Host "Still loading... ${waited}s"
        }
    }
    if (-not $up) {
        $log = Join-Path $PSScriptRoot 'logs\llama-server.log'
        Write-Host "Server did not come up. See $log" -ForegroundColor Red
        if (Test-Path -LiteralPath $log) {
            Write-Host '--- last lines of llama-server.log ---'
            Get-Content -LiteralPath $log -Tail 40 | ForEach-Object { Write-Host $_ }
        }
        exit 1
    }
}

function Test-CatalogUp {
    try {
        $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$catalogPort/codex/models" -UseBasicParsing -TimeoutSec 2
        return ($resp.StatusCode -eq 200)
    } catch {
        return $false
    }
}

# Codex on this PC talks to the proxy, not to llama-server directly.
if (-not (Test-CatalogUp)) {
    Write-Host "Starting the catalog proxy on port $catalogPort..."
    try {
        Start-ScheduledTask -TaskName 'Qwen catalog' -ErrorAction Stop
    } catch {
        Write-Host 'The Qwen catalog scheduled task did not start. Trying start-catalog.ps1.'
    }
    Start-Sleep -Seconds 3
    if (-not (Test-CatalogUp)) {
        $startCatalog = Join-Path $PSScriptRoot 'start-catalog.ps1'
        if (Test-Path -LiteralPath $startCatalog) {
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $startCatalog | Out-Null
        }
    }
    if (-not (Test-CatalogUp)) {
        Write-Host "The catalog proxy is not answering on port $catalogPort. Codex goal mode and app tools need it. See logs\catalog-server.log and logs\proxy.log." -ForegroundColor Red
        exit 1
    }
}

if (-not $env:QWEN_API_KEY) {
    $env:QWEN_API_KEY = [Environment]::GetEnvironmentVariable('QWEN_API_KEY', 'User')
}
if (-not $env:QWEN_API_KEY) {
    Write-Host 'QWEN_API_KEY is not set. The auth command reads that user variable. Run install.ps1 again.' -ForegroundColor Red
    exit 1
}

$codex = Get-Command codex -ErrorAction SilentlyContinue
if (-not $codex) {
    Write-Host 'codex was not found on PATH.' -ForegroundColor Red
    Write-Host 'Install the Codex CLI, open a new terminal, and run qwen again.'
    Write-Host 'Tested CLI version: 0.175.'
    Write-Host 'Official Windows install:'
    Write-Host '  powershell -ExecutionPolicy ByPass -c "irm https://chatgpt.com/codex/install.ps1 | iex"'
    exit 1
}

if (-not (Test-Path -LiteralPath $Path)) {
    throw "Folder not found: $Path"
}
Set-Location -LiteralPath $Path
if ($null -eq $Rest) {
    $Rest = @()
}
& $codex.Source --profile qwen-local @Rest
exit $LASTEXITCODE
