<#
.SYNOPSIS
    Start the localhost Codex model catalog if it is not already serving.

.DESCRIPTION
    Serves catalog\models.json and proxies /v1 to llama-server. Listens on 127.0.0.1
    only. The tested port is 8091. Codex on this PC uses that proxy as its base_url.
    The process is hidden. The proxy writes logs\proxy.log. This script also redirects
    the process streams to logs\catalog-server.log. The tested logon task used pythonw.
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
$scriptPath = Join-Path $PSScriptRoot 'catalog\catalog-server.py'
$catalog = Join-Path $PSScriptRoot 'catalog\models.json'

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

# The proxy binds QWEN_PROXY_PORT. INSTALL_ROOT and QWEN_ROOT both name this install folder.
$env:INSTALL_ROOT = $PSScriptRoot
$env:QWEN_ROOT = $PSScriptRoot
$env:QWEN_PROXY_PORT = "$port"
$env:QWEN_LLAMA_PORT = "$([int](Get-QwenSetting $settings 'port' 8090))"
$proc = Start-Process -FilePath $python -ArgumentList ('"{0}"' -f $scriptPath) -WorkingDirectory $work -WindowStyle Hidden -RedirectStandardError $log -RedirectStandardOutput $outLog -PassThru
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
