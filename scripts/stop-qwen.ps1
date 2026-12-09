<#
.SYNOPSIS
    Stop the llama-server started from this install folder.

.DESCRIPTION
    Stops llama-server only when its program path is this folder's copy.
    Other llama-server processes are left running.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$common = Join-Path $PSScriptRoot 'Qwen.Common.ps1'
if (-not (Test-Path -LiteralPath $common)) {
    throw "Missing $common. Keep the Qwen scripts in the same folder."
}
. $common

$server = Join-Path $PSScriptRoot 'llama.cpp\llama-server.exe'
$running = @(Get-QwenLlamaProcess -ServerPath $server)
if ($running.Count -eq 0) {
    Write-Host 'llama-server is not running from this folder.'
    return
}
foreach ($proc in $running) {
    Write-Host "Stopping llama-server PID $($proc.Id)"
    Stop-Process -Id $proc.Id -Force
}
