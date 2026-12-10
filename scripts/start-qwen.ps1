<#
.SYNOPSIS
    Start the local llama.cpp server for Qwen4-35B-A3B.

.DESCRIPTION
    Flags match the tested Windows setup (llama.cpp b13145, CUDA 12.4, RTX 3090).
    The install folder is the folder this script lives in. Values you do not pass
    come from qwen.config.json in that folder.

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
    The RAM cap is not applied in this mode. The tested script caps only the hidden process.

.PARAMETER MaxRamGB
    Hard cap on llama-server physical RAM (working set), in GB. -1 uses the settings
    file, which defaults to 8. 0 turns the cap off. This is not a commit limit.
    On the tested PC the working set went from about 20 GB to 8 GB, and generation
    went from about 122 tok/s to about 110 tok/s.
#>
[CmdletBinding()]
param(
    [int]$Ctx = 0,
    [int]$Port = 0,
    [string]$BindHost = '',
    [int]$CpuMoe = -1,
    [double]$MaxRamGB = -1,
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
if ($MaxRamGB -lt 0) { $MaxRamGB = [double](Get-QwenSetting $settings 'maxRamGB' 8) }

# Hard working-set cap (physical RAM). Uses SetProcessWorkingSetSizeEx with QUOTA_LIMITS_HARDWS_MAX_ENABLE.
# This limits resident RAM only, not commit, so CUDA host and pinned allocations are not refused.
function Set-QwenRamCap {
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process]$Proc,
        [Parameter(Mandatory = $true)]
        [double]$Gb
    )
    if ($Gb -le 0) {
        Write-Host 'RAM cap: disabled (-MaxRamGB 0)'
        return
    }
    try {
        if (-not ('QwenRamCap' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class QwenRamCap {
  [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetProcessWorkingSetSizeEx(IntPtr h, UIntPtr min, UIntPtr max, uint flags);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetProcessWorkingSetSizeEx(IntPtr h, out UIntPtr min, out UIntPtr max, out uint flags);
  const uint PROCESS_SET_QUOTA = 0x0100, PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;
  const uint HARDWS_MIN_DISABLE = 0x2, HARDWS_MAX_ENABLE = 0x4;
  public static string Apply(int pid, ulong maxBytes) {
    IntPtr h = OpenProcess(PROCESS_SET_QUOTA | PROCESS_QUERY_LIMITED_INFORMATION, false, pid);
    if (h == IntPtr.Zero) return "FAILED: OpenProcess error " + Marshal.GetLastWin32Error();
    try {
      if (!SetProcessWorkingSetSizeEx(h, (UIntPtr)1048576UL, (UIntPtr)maxBytes, HARDWS_MAX_ENABLE | HARDWS_MIN_DISABLE))
        return "FAILED: SetProcessWorkingSetSizeEx error " + Marshal.GetLastWin32Error();
      UIntPtr mn, mx; uint fl;
      if (!GetProcessWorkingSetSizeEx(h, out mn, out mx, out fl)) return "applied, but could not read back";
      bool hard = (fl & HARDWS_MAX_ENABLE) != 0;
      return string.Format("{0}: hard max {1} MB (flags 0x{2:X})", hard ? "OK" : "WARNING not hard", mx.ToUInt64() / 1048576, fl);
    } finally { CloseHandle(h); }
  }
}
'@
        }
        $result = [QwenRamCap]::Apply($Proc.Id, [uint64]($Gb * 1GB))
        if ($result -like 'OK*') {
            Write-Host "RAM cap: $Gb GB physical RAM limit on llama-server (PID $($Proc.Id)): $result"
        } else {
            Write-Warning "RAM cap could not be applied to llama-server (PID $($Proc.Id)): $result. Server keeps running without the cap."
        }
    } catch {
        Write-Warning "RAM cap could not be applied: $($_.Exception.Message). Server keeps running without the cap."
    }
}
$aliasName = [string](Get-QwenSetting $settings 'modelAlias' 'qwen4-35b-a3b')
$relativeModel = [string](Get-QwenSetting $settings 'modelRelativePath' 'models\Qwen4-35B-A3B-GGUF\UD-IQ4_XS\Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf')
$gpuLayers = [int](Get-QwenSetting $settings 'gpuLayers' 99)
$kvType = [string](Get-QwenSetting $settings 'kvCacheType' 'q8_0')
$mtpOn = [bool](Get-QwenSetting $settings 'mtp' $true)
$mtpDraft = [int](Get-QwenSetting $settings 'mtpDraftMax' 2)
$loadMode = [string](Get-QwenSetting $settings 'loadMode' 'mmap')
$lazyMode = [string](Get-QwenSetting $settings 'lazyMode' 'on')
if ($loadMode -notin @('none', 'mmap')) { throw "loadMode must be none or mmap." }
if ($lazyMode -notin @('off', 'on')) { throw "lazyMode must be off or on." }
$fitMode = ([string](Get-QwenSetting $settings 'fit' 'off')).ToLowerInvariant()
if ($fitMode -notin @('off', 'on')) { throw "fit must be off or on." }
if ($PSBoundParameters.ContainsKey('NoThink')) {
    $thinkingOn = -not [bool]$NoThink
} else {
    $thinkingOn = [bool](Get-QwenSetting $settings 'thinking' $true)
}

$server = Join-Path $PSScriptRoot 'llama.cpp\llama-server.exe'
if ([System.IO.Path]::IsPathRooted($relativeModel)) {
    $model = $relativeModel
} else {
    $model = Join-Path $PSScriptRoot $relativeModel
}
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

function Get-ModelAsset([string]$SettingName) {
    $asset = [string](Get-QwenSetting $settings $SettingName '')
    if (!$asset -or [IO.Path]::IsPathRooted($asset)) { return $asset }
    return (Join-Path $PSScriptRoot $asset)
}

$engram = Get-ModelAsset 'engramRelativePath'
if ($engram -and !(Test-Path -LiteralPath $engram -PathType Leaf)) { throw "Missing configured engram: $engram" }
$slots = [int](Get-QwenSetting $settings 'parallelSlots' 1)
if ($slots -lt 1) { throw 'parallelSlots must be positive.' }

# llama.cpp discovers the remaining shards beside the first file.
if (!$engram -and (Split-Path -Leaf $model) -match '^(.*)-00001-of-(\d{5})\.gguf$') {
    $lastShard = '{0}-{1}-of-{1}.gguf' -f $Matches[1], $Matches[2]
    if (-not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $model) $lastShard))) {
        throw "Missing model shard: $lastShard. Run install.ps1 to finish the download."
    }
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
    '-np', "$slots", '--kv-unified',
    '--cache-ram', "$(Get-QwenSetting $settings 'cacheRamMiB' 4096)",
    '--ctx-checkpoints', "$(Get-QwenSetting $settings 'ctxCheckpoints' 16)",
    '--checkpoint-min-step', "$(Get-QwenSetting $settings 'checkpointMinStep' 2048)",
    '--slot-prompt-similarity', "$(Get-QwenSetting $settings 'slotPromptSimilarity' 0.5)",
    '-b', "$(Get-QwenSetting $settings 'batchSize' 2048)",
    '-ub', "$(Get-QwenSetting $settings 'ubatchSize' 512)",
    '-ngl', "$gpuLayers", '--fit', $fitMode, '-lv', '4',
    '-fa', 'on',
    '-ctk', $kvType,
    '-ctv', $kvType,
    '--load-mode', $loadMode,
    '--lazy-mode', $lazyMode,
    '-ot', 'per_layer_token_embd=CPU',
    '--jinja',
    '--metrics'
)
if ($engram) { $sargs += @('--ple', $engram) }
$mmproj = Get-ModelAsset 'mmprojRelativePath'
if ([bool](Get-QwenSetting $settings 'vision' $false)) {
    if (!$mmproj -or !(Test-Path -LiteralPath $mmproj -PathType Leaf)) { throw 'Missing configured vision projector.' }
    $sargs += @('--mmproj', $mmproj)
} else {
    $sargs += '--no-mmproj'
}
$lora = Get-ModelAsset 'loraRelativePath'
if ($lora) {
    if (!(Test-Path -LiteralPath $lora -PathType Leaf)) { throw "Missing configured LoRA: $lora" }
    $sargs += @('--lora', $lora)
}
$dflash = Get-ModelAsset 'dflashRelativePath'
$spec = [string](Get-QwenSetting $settings 'specType' 'draft-mtp')
if ($mtpOn -and $spec -eq 'draft-dflash2' -and $dflash -and (Test-Path -LiteralPath $dflash -PathType Leaf)) {
    $sargs += @('-md', $dflash, '--spec-type', 'draft-dflash2')
} elseif ($mtpOn) {
    $sargs += @('--spec-type', 'draft-mtp', '--spec-draft-n-max', "$mtpDraft")
}
if ($CpuMoe -gt 0) {
    $sargs += @('--n-cpu-moe', "$CpuMoe")
}
if (-not $thinkingOn) {
    $sargs += @(
        '--reasoning', 'off',
        '--temp', "$(Get-QwenSettingPath $settings 'sampling.noThink.temp' 0.7)",
        '--top-p', "$(Get-QwenSettingPath $settings 'sampling.noThink.topP' 0.8)",
        '--top-k', "$(Get-QwenSettingPath $settings 'sampling.noThink.topK' 20)",
        '--min-p', "$(Get-QwenSettingPath $settings 'sampling.noThink.minP' 0)",
        '--presence-penalty', "$(Get-QwenSettingPath $settings 'sampling.noThink.presencePenalty' 1.5)"
    )
} else {
    $sargs += @(
        '--temp', "$(Get-QwenSettingPath $settings 'sampling.thinking.temp' 1.0)",
        '--top-p', "$(Get-QwenSettingPath $settings 'sampling.thinking.topP' 0.95)",
        '--top-k', "$(Get-QwenSettingPath $settings 'sampling.thinking.topK' 20)",
        '--min-p', "$(Get-QwenSettingPath $settings 'sampling.thinking.minP' 0)",
        '--presence-penalty', "$(Get-QwenSettingPath $settings 'sampling.thinking.presencePenalty' 0)",
        '--repeat-penalty', "$(Get-QwenSettingPath $settings 'sampling.thinking.repeatPenalty' 1.0)"
    )
}

if ($Foreground) {
    Write-Host 'Foreground mode does not apply the RAM cap. The tested script caps only the hidden server process.'
    & $server @sargs
    if ($null -eq $LASTEXITCODE) { exit 0 }
    exit $LASTEXITCODE
}

$logDir = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'llama-server.log'
$outLog = Join-Path $logDir 'llama-server.out.log'

# Start-Process joins its argument array with spaces before invoking Windows.
$quotedArgs = foreach ($arg in $sargs) { '"{0}"' -f $arg }
$proc = Start-Process -FilePath $server -ArgumentList $quotedArgs -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -RedirectStandardError $log -RedirectStandardOutput $outLog -PassThru
Write-Host "llama-server started (PID $($proc.Id))."
Write-Host "Log: $log"
Write-Host "API: http://127.0.0.1:$Port/v1"
Set-QwenRamCap -Proc $proc -Gb $MaxRamGB
if ($BindHost -ne '127.0.0.1' -and $BindHost -ne 'localhost') {
    Write-Host "Listening on ${BindHost}:$Port. The API key is required. Use the Tailscale firewall rule for remote access."
}
