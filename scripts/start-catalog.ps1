<#
.SYNOPSIS
    Start the localhost Codex model catalog if it is not already serving.

.DESCRIPTION
    Serves codex\models.json on 127.0.0.1 only. The tested port is 8091.
    The Codex desktop app reads this URL from config.toml. The process is hidden
    and writes logs\catalog-server.log. The tested notes used pythonw with no log.
    This script uses python.exe so a failure is visible in that log.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$common = Join-Path $PSScriptRoot 'Qwen.Common.ps1'
if (-not (Test-Path -LiteralPath $common)) {
    throw "Missing $common. Keep the Qwen scripts in the same folder."
}
. $common

$settings = Get-QwenConfig -InstallDir $PSScriptRoot
$port = [int](Get-QwenSetting $settings 'catalogPort' 8091)
$python = [string](Get-QwenSetting $settings 'pythonExe' '')
$scriptPath = Join-Path $PSScriptRoot 'codex\catalog-server.py'
$catalog = Join-Path $PSScriptRoot 'codex\models.json'

if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "Catalog server script not found: $scriptPath"
}
if (-not (Test-Path -LiteralPath $catalog)) {
    throw "Model catalog not found: $catalog"
}

function Test-CatalogUp {
    try {
        $resp = Invoke-WebRequest -Uri "http://127.0.0.1:$port/codex/models" -UseBasicParsing -TimeoutSec 2
        return ($resp.StatusCode -eq 200)
    } catch {
        return $false
    }
}

if (Test-CatalogUp) {
    Write-Host "Catalog server already running on http://127.0.0.1:$port/codex/models"
    return
}

if ([string]::IsNullOrWhiteSpace($python) -or -not (Test-Path -LiteralPath $python)) {
    throw "Python was not found. Install Python 3 from python.org, then run install.ps1 again so it can record python.exe."
}

$logDir = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'catalog-server.log'
$outLog = Join-Path $logDir 'catalog-server.out.log'
$work = Split-Path -Parent $scriptPath

$proc = Start-Process -FilePath $python -ArgumentList @($scriptPath, '--port', "$port") -WorkingDirectory $work -WindowStyle Hidden -RedirectStandardError $log -RedirectStandardOutput $outLog -PassThru
Start-Sleep -Seconds 1
if (Test-CatalogUp) {
    Write-Host "Catalog server started (PID $($proc.Id)) on http://127.0.0.1:$port/codex/models"
    return
}
Write-Host "Catalog server did not answer on port $port. See $log" -ForegroundColor Red
if (Test-Path -LiteralPath $log) {
    Get-Content -LiteralPath $log -Tail 40 | ForEach-Object { Write-Host $_ }
}
exit 1
