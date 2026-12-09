<#
.SYNOPSIS
    Start the local llama.cpp server for Qwen4-35B-A3B.

.DESCRIPTION
    Flags match the tested Windows setup (llama.cpp b13098, CUDA 12.4, RTX 3090).
    The install folder is the folder this script lives in. Port, context, bind
    address, and CPU offload come from qwen.settings.json when you omit the
    matching parameter.

.PARAMETER Ctx
    Context length passed to llama-server -c. 0 uses the settings file.
    Tested values: 131072 and 65536.

.PARAMETER Port
    TCP port. 0 uses the settings file (default 8090).

.PARAMETER BindHost
    Address llama-server binds. Empty uses the settings file.
    127.0.0.1 keeps the port on this PC. 0.0.0.0 is for Tailscale, with the
    firewall limited to 100.64.0.0/10.

.PARAMETER CpuMoe
    How many MoE layers to place on the CPU (--n-cpu-moe). -1 uses the settings
    file. 0 leaves every layer on the GPU, which was the fastest tested setup.

.PARAMETER NoThink
    Use the tested non-thinking sampler (--reasoning off and the lower temperature).

.PARAMETER Foreground
    Run in this window instead of a hidden process. Logs stay on screen.
#>
[CmdletBinding()]
param(
    [int]$Ctx = 0,
    [int]$Port = 0,
    [string]$BindHost = '',
    [int]$CpuMoe = -1,
    [switch]$NoThink,
    [switch]$Foreground
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$common = Join-Path $PSScriptRoot 'Qwen.Common.ps1'
if (-not (Test-Path -LiteralPath $common)) {
    throw "Missing $common. Keep the Qwen scripts in the same folder."
}
. $common

$settings = Get-QwenConfig -InstallDir $PSScriptRoot
if ($Ctx -le 0) { $Ctx = [int](Get-QwenSetting $settings 'contextSize' 131072) }
if ($Port -le 0) { $Port = [int](Get-QwenSetting $settings 'port' 8090) }
if ([string]::IsNullOrWhiteSpace($BindHost)) { $BindHost = [string](Get-QwenSetting $settings 'bindHost' '127.0.0.1') }
if ($CpuMoe -lt 0) { $CpuMoe = [int](Get-QwenSetting $settings 'cpuMoe' 0) }
$aliasName = [string](Get-QwenSetting $settings 'modelAlias' 'qwen4-35b-a3b')
$relativeModel = [string](Get-QwenSetting $settings 'modelRelativePath' 'models\Qwen4-35B-A3B-GGUF\UD-IQ4_XS\Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf')

$server = Join-Path $PSScriptRoot 'llama.cpp\llama-server.exe'
$model = Join-Path $PSScriptRoot $relativeModel
$keyFile = Join-Path $PSScriptRoot 'api-key.txt'

if (-not (Test-Path -LiteralPath $server)) {
    throw "llama-server.exe was not found at $server. Run install.ps1 from the repo."
}
if (-not (Test-Path -LiteralPath $model)) {
    throw "Model file not found: $model. Run install.ps1. Point -m at the first split file only."
}
if (-not (Test-Path -LiteralPath $keyFile)) {
    throw "API key file not found: $keyFile. Run install.ps1. It generates the key."
}

$modelDir = Split-Path -Parent $model
$shardCount = @(Get-ChildItem -LiteralPath $modelDir -Filter '*.gguf' -ErrorAction SilentlyContinue).Count
if ($shardCount -lt 2) {
    Write-Host "Warning: expected two GGUF files next to the first shard. Found $shardCount in $modelDir."
    Write-Host 'llama.cpp loads the rest of a split model from that folder. The second file is the engram.'
}

$running = @(Get-QwenLlamaProcess -ServerPath $server)
if ($running.Count -gt 0) {
    Write-Host "llama-server already running (PID $($running[0].Id))"
    return
}

# Tested server flags.
# per_layer_token_embd is the engram. On this quant it is the second file
# (about 11.5 GB). Keeping it on the CPU is how the tested 24 GB GPU fit the model.
$sargs = @(
    '-m', $model,
    '--alias', $aliasName,
    '--host', $BindHost,
    '--port', "$Port",
    '--api-key-file', $keyFile,
    '-c', "$Ctx",
    '-np', '1',
    '-ngl', '99',
    '-fa', 'on',
    '-ctk', 'q8_0',
    '-ctv', 'q8_0',
    '--load-mode', 'mmap',
    '--lazy-mode', 'on',
    '-ot', 'per_layer_token_embd=CPU',
    '--spec-type', 'draft-mtp',
    '--spec-draft-n-max', '2',
    '--jinja',
    '--no-mmproj',
    '--metrics'
)
if ($CpuMoe -gt 0) {
    $sargs += @('--n-cpu-moe', "$CpuMoe")
}
if ($NoThink) {
    $sargs += @(
        '--reasoning', 'off',
        '--temp', '0.7',
        '--top-p', '0.8',
        '--top-k', '20',
        '--min-p', '0',
        '--presence-penalty', '1.5'
    )
} else {
    $sargs += @(
        '--temp', '1.0',
        '--top-p', '0.95',
        '--top-k', '20',
        '--min-p', '0'
    )
}

if ($Foreground) {
    & $server @sargs
    exit $LASTEXITCODE
}

$logDir = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'llama-server.log'
$outLog = Join-Path $logDir 'llama-server.out.log'

$proc = Start-Process -FilePath $server -ArgumentList $sargs -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -RedirectStandardError $log -RedirectStandardOutput $outLog -PassThru
Write-Host "llama-server started (PID $($proc.Id))."
Write-Host "Log: $log"
Write-Host "API: http://127.0.0.1:$Port/v1"
if ($BindHost -ne '127.0.0.1' -and $BindHost -ne 'localhost') {
    Write-Host "Listening on ${BindHost}:$Port. The API key is required. Use the Tailscale firewall rule for remote access."
}
