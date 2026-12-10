<#
.SYNOPSIS
    Install local Qwen4-35B-A3B (llama.cpp) and wire it into Codex on Windows.

.DESCRIPTION
    One-shot installer for a native Windows PC. No WSL.
    It checks the NVIDIA GPU, downloads the pinned llama.cpp CUDA build and the
    Unsloth GGUF, creates start/stop scripts, a random API key, logon tasks,
    the Codex CLI profile, the desktop-app provider block, and PowerShell helpers.
    A GPU power cap and Tailscale-only remote access are optional.
    Re-running is safe: downloads resume, the API key is kept, and Codex edits
    stay inside a marked block. Your default Codex model is not changed.

.PARAMETER InstallDir
    Folder for the server, model, and scripts. Default C:\Qwen. The tested
    machine used a different drive; this default is only a starting point.

.PARAMETER Port
    llama-server port. Default 8090.

.PARAMETER CatalogPort
    Localhost model-catalog port. Default 8091.

.PARAMETER ContextSize
    Context length. 0 asks. Tested values are 131072 and 65536.
    NonInteractive with 0 uses 131072.

.PARAMETER CpuMoe
    MoE layers to put on the CPU. -1 asks. 0 keeps every layer on the GPU.
    NonInteractive with -1 uses 0.

.PARAMETER LlamaCppVersion
    llama.cpp release tag. Default b13145, the tested build.

.PARAMETER CudaVersion
    CUDA package to download. Default 12.4, the tested package.
    13.5 exists upstream and was not part of the tested setup.

.PARAMETER LlamaCppRepo
    GitHub repo for llama.cpp releases. Default ggml-org/llama.cpp.

.PARAMETER ModelRepo
    Hugging Face repo. Default unsloth/Qwen4-35B-A3B-GGUF.

.PARAMETER Quant
    Quant folder inside that repo. Default UD-IQ4_XS.

.PARAMETER PsmuxVersion
    psmux release tag, including the leading v. Default v3.4.0.
    The tested notes used psmux and did not record the build number.
    v3.4.0 is the current upstream release this installer pins.

.PARAMETER PsmuxSha256
    SHA-256 of the Windows x64 psmux zip. Checked when the version is v3.4.0,
    or when you pass this parameter yourself.

.PARAMETER GpuPowerLimitWatts
    -1 asks, 0 leaves the GPU power limit alone, any other value is checked against
    nvidia-smi and applied. The default is off. On the tested 3090 the task is 250 W
    now (it was 200, then 150). Only 200 W has a measured speed (about 99 tok/s).

.PARAMETER MaxRamGB
    Hard working-set cap in GB. -1 uses the suggestion (a quarter of system RAM, at most 8,
    and 0 when RAM is under 16 GB). 0 turns the cap off. 8 GB was measured on the 32 GB test PC.
    This is not a commit limit.

.PARAMETER GpuLayers
    llama-server -ngl. -1 uses 99. Lowering this was not benchmarked on its own.
    Use -CpuMoe to move MoE layers to RAM. That is the offload that was measured.

.PARAMETER KvCacheType
    KV cache type for -ctk and -ctv. Empty uses q8_0, which is what was tested.

.PARAMETER ToolMode
    search or triggers. Empty uses search. The proxy reads this from qwen.config.json.

.PARAMETER ModelDir
    Folder for the GGUF files. Empty uses models\<repo name> under the install folder.

.PARAMETER NoThink
    Start the server in the tested non-thinking sampler. Thinking is the default.

.PARAMETER NoMtp
    Do not pass the tested MTP draft flags. MTP is on unless you set this.

.PARAMETER NoCodexApps
    Leave Codex apps and plugins off in the qwen profile. The tested profile turns both on.

.PARAMETER SkipCodexAppProvider
    Do not add the qwen-local provider to the main Codex config.toml. The CLI profile is still written.

.PARAMETER BindHost
    Empty lets the installer choose: 127.0.0.1, or 0.0.0.0 when remote access is enabled.

.PARAMETER RemoteAccess
    Install OpenSSH, limit port 8090 and SSH to Tailscale (100.64.0.0/10), and set the SSH shell.

.PARAMETER SkipRemoteAccess
    Do not ask about remote access.

.PARAMETER SshPublicKey
    Optional public key file to append to administrators_authorized_keys.

.PARAMETER SessionStartDir
    Folder new psmux sessions start in. Empty asks. Default is your user profile.

.PARAMETER SkipModelDownload
    Skip the GGUF download. Use this only when the files are already in place.

.PARAMETER SkipLlamaDownload
    Skip the llama.cpp download.

.PARAMETER SkipPsmux
    Do not install psmux or the tm helpers.

.PARAMETER UpdateLlama
    Download llama.cpp again even if this version is already installed.

.PARAMETER VerifyChecksum
    SHA-256 the model files. This reads about 32 GB.

.PARAMETER SkipChecksum
    Do not offer the model SHA-256 check. Size and the GGUF header are still checked.

.PARAMETER NonInteractive
    Do not prompt. Missing choices use the defaults documented above.

.PARAMETER ShowKey
    Print the API key even when it already existed.

.PARAMETER NoShortcuts
    Do not create desktop shortcuts.

.PARAMETER NoLogonServer
    Do not create the logon tasks. qwen can still start the server on demand.

.PARAMETER InstallCodexCli
    Run the official Codex CLI install command without a prompt.
    That command downloads and runs a script from OpenAI.

.PARAMETER AllowSmallGpu
    Continue without a prompt when the GPU has under 20 GB.

.PARAMETER StartServer
    Load the model at the end without asking. NonInteractive does not load it unless this is set.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1 -NonInteractive -InstallDir C:\Qwen -ContextSize 131072 -CpuMoe 0 -GpuPowerLimitWatts 0

.NOTES
    Tested upstream setup: Windows 11, RTX 3090 24 GB, 32 GB RAM, llama.cpp b13145
    CUDA 12.4, Unsloth UD-IQ4_XS, Codex CLI 0.175, Codex Store app 26.1201.x.
    Run this from an Administrator PowerShell. It does not use WSL.
#>
#Requires -Version 5.1
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Script parameters are read from helper functions.')]
[CmdletBinding()]
param(
    [string]$InstallDir = '',
    [ValidateRange(1, 65535)]
    [int]$Port = 8090,
    [ValidateRange(1, 65535)]
    [int]$CatalogPort = 8091,
    [int]$ContextSize = 0,
    [int]$CpuMoe = -1,
    [string]$LlamaCppVersion = 'b13145',
    [string]$CudaVersion = '12.4',
    [string]$LlamaCppRepo = 'ggml-org/llama.cpp',
    [string]$ModelRepo = 'unsloth/Qwen4-35B-A3B-GGUF',
    [string]$Quant = 'UD-IQ4_XS',
    [string]$PsmuxVersion = 'v3.4.0',
    [ValidatePattern('^[a-fA-F0-9]{64}$')]
    [string]$PsmuxSha256,
    [int]$GpuPowerLimitWatts = -1,
    [double]$MaxRamGB = -1,
    [int]$GpuLayers = -1,
    [string]$KvCacheType = '',
    [string]$ToolMode = '',
    [string]$ModelDir = '',
    [string]$BindHost = '',
    [switch]$NoThink,
    [switch]$NoMtp,
    [switch]$NoCodexApps,
    [switch]$SkipCodexAppProvider,
    [switch]$RemoteAccess,
    [switch]$SkipRemoteAccess,
    [string]$SshPublicKey = '',
    [string]$SessionStartDir = '',
    [switch]$SkipModelDownload,
    [switch]$SkipLlamaDownload,
    [switch]$SkipPsmux,
    [switch]$UpdateLlama,
    [switch]$VerifyChecksum,
    [switch]$SkipChecksum,
    [switch]$NonInteractive,
    [switch]$ShowKey,
    [switch]$NoShortcuts,
    [switch]$NoLogonServer,
    [switch]$InstallCodexCli,
    [switch]$AllowSmallGpu,
    [switch]$StartServer
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (Get-Variable -Name PSNativeCommandUseErrorActionPreference -ErrorAction SilentlyContinue) {
    $PSNativeCommandUseErrorActionPreference = $false
}

# Keep these two lines identical in uninstall.ps1.
$script:ManagedBegin = '# BEGIN qwen-local (managed by qwen4-local-codex install.ps1)'
$script:ManagedEnd = '# END qwen-local (managed by qwen4-local-codex install.ps1)'
$script:Utf8 = New-Object System.Text.UTF8Encoding $false
$script:PsmuxDefaultVersion = 'v3.4.0'
$script:PsmuxDefaultSha = 'a66b6be7c13c6fa0dc3660a267b9e34eaa91a4eb7f07fbd55a0468018bd0f721'

$script:KnownShards = @(
    @{
        Name = 'Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf'
        Size = [int64]20516282464
        Sha256 = '9ac1d6d207656af457571f7acd06896f0af1a71c40cd14ea1c99d2c1d2bd1832'
    },
    @{
        Name = 'Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf'
        Size = [int64]11520258240
        Sha256 = '419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4'
    }
)

function Write-Step {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ''
    Write-Host "== $Message" -ForegroundColor Cyan
}

function Read-UserLine {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [string]$Default = ''
    )
    if ($NonInteractive) {
        return $Default
    }
    $suffix = ''
    if (-not [string]::IsNullOrWhiteSpace($Default)) {
        $suffix = " [$Default]"
    }
    $answer = Read-Host "$Prompt$suffix"
    if ([string]::IsNullOrWhiteSpace($answer)) {
        return $Default
    }
    return $answer.Trim()
}

function Read-UserYesNo {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [bool]$DefaultYes = $true
    )
    if ($NonInteractive) {
        return $DefaultYes
    }
    $hint = 'y/N'
    if ($DefaultYes) { $hint = 'Y/n' }
    $answer = Read-Host "$Prompt ($hint)"
    if ([string]::IsNullOrWhiteSpace($answer)) {
        return $DefaultYes
    }
    return ($answer.Trim() -match '^(y|yes)$')
}

function Read-UserInt {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [Parameter(Mandatory = $true)][int]$Default,
        [Parameter(Mandatory = $true)][int]$Min,
        [Parameter(Mandatory = $true)][int]$Max
    )
    while ($true) {
        $text = Read-UserLine -Prompt $Prompt -Default "$Default"
        $value = 0
        if (-not [int]::TryParse($text, [ref]$value)) {
            Write-Host 'Enter a whole number.'
            if ($NonInteractive) { throw "Expected a whole number for: $Prompt" }
            continue
        }
        if ($value -lt $Min -or $value -gt $Max) {
            Write-Host "Enter a number from $Min to $Max."
            if ($NonInteractive) { throw "Out of range for: $Prompt" }
            continue
        }
        return $value
    }
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-CurlPath {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (-not (Test-Path -LiteralPath $curl)) {
        throw "curl.exe was not found at $curl. Windows 10 and 11 include it. This installer does not use WSL."
    }
    return $curl
}

function Invoke-Curl {
    param([Parameter(Mandatory = $true)][string[]]$ArgumentList)
    $curl = Get-CurlPath
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $curl @ArgumentList
        return [int]$LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Write-Utf8File {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Text, $script:Utf8)
}

function Read-Utf8File {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    return [System.IO.File]::ReadAllText($Path, $script:Utf8)
}

function Backup-UserFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = "$Path.bak-$stamp"
    Copy-Item -LiteralPath $Path -Destination $dest
    Write-Host "Backed up to $dest"
}

function Expand-TemplateFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][hashtable]$Map
    )
    $text = Read-Utf8File -Path $Path
    foreach ($key in $Map.Keys) {
        $text = $text.Replace([string]$key, [string]$Map[$key])
    }
    if ($text -match '__[A-Z0-9_]+__') {
        throw "Template still has an unreplaced token ($($Matches[0])) in $Path"
    }
    return $text
}

function Get-AutoCompactLimit {
    param([Parameter(Mandatory = $true)][int]$Context)
    if ($Context -eq 131072) { return 96000 }
    if ($Context -eq 65536) { return 49000 }
    return [int][math]::Floor($Context * 0.75)
}

function New-QwenApiKey {
    $bytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    $builder = New-Object System.Text.StringBuilder
    foreach ($byte in $bytes) {
        [void]$builder.Append($byte.ToString('x2'))
    }
    return $builder.ToString()
}

function Protect-SecretFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    $acl = New-Object System.Security.AccessControl.FileSecurity
    $acl.SetAccessRuleProtection($true, $false)
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $system = New-Object Security.Principal.SecurityIdentifier('S-1-5-18')
    $admins = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($user, 'FullControl', 'Allow')))
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($system, 'FullControl', 'Allow')))
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($admins, 'FullControl', 'Allow')))
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Save-InstallState {
    param([Parameter(Mandatory = $true)][string]$Path)
    $json = ($script:State | ConvertTo-Json -Depth 8) + "`r`n"
    Write-Utf8File -Path $Path -Text $json
}

function Invoke-ResumeDownload {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination,
        [int64]$ExpectedSize = 0
    )
    $parent = Split-Path -Parent $Destination
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    if ((Test-Path -LiteralPath $Destination) -and $ExpectedSize -gt 0) {
        $have = [int64](Get-Item -LiteralPath $Destination).Length
        if ($have -eq $ExpectedSize) {
            Write-Host "Already complete: $Destination"
            return
        }
        if ($have -gt $ExpectedSize) {
            Write-Host "Removing an oversized file and downloading it again: $Destination"
            Remove-Item -LiteralPath $Destination -Force
        } else {
            Write-Host "Resuming at $have of $ExpectedSize bytes."
        }
    }
    Write-Host 'Downloading:'
    Write-Host "  $Url"
    Write-Host "  -> $Destination"
    $code = Invoke-Curl -ArgumentList @('-L', '--fail', '--retry', '5', '--retry-delay', '2', '-C', '-', '-o', $Destination, $Url)
    if ($code -eq 33) {
        Write-Host 'The server declined the range request. Restarting this file.'
        if (Test-Path -LiteralPath $Destination) {
            Remove-Item -LiteralPath $Destination -Force
        }
        $code = Invoke-Curl -ArgumentList @('-L', '--fail', '--retry', '5', '--retry-delay', '2', '-o', $Destination, $Url)
    }
    if ($code -ne 0) {
        throw "Download failed (curl exit $code): $Url. Run the installer again to resume."
    }
    if ($ExpectedSize -gt 0) {
        $have = [int64](Get-Item -LiteralPath $Destination).Length
        if ($have -ne $ExpectedSize) {
            throw "Downloaded $have bytes, expected $ExpectedSize, for $Destination. Run the installer again. It will resume."
        }
    }
}

function Expand-ZipInto {
    param(
        [Parameter(Mandatory = $true)][string]$ZipPath,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    $temp = Join-Path ([System.IO.Path]::GetTempPath()) ('qwen-expand-' + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Path $temp -Force | Out-Null
    try {
        Expand-Archive -LiteralPath $ZipPath -DestinationPath $temp -Force
        $items = @(Get-ChildItem -LiteralPath $temp)
        $source = $temp
        if ($items.Count -eq 1 -and $items[0].PSIsContainer) {
            $source = $items[0].FullName
        }
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
        Copy-Item -Path (Join-Path $source '*') -Destination $Destination -Recurse -Force
    } finally {
        if (Test-Path -LiteralPath $temp) {
            Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Test-GgufMagic {
    param([Parameter(Mandatory = $true)][string]$Path)
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $buf = New-Object byte[] 4
        $read = $stream.Read($buf, 0, 4)
        if ($read -lt 4) { return $false }
        return ([System.Text.Encoding]::ASCII.GetString($buf) -eq 'GGUF')
    } finally {
        $stream.Dispose()
    }
}

function Get-GitHubAssetSizeMap {
    param(
        [Parameter(Mandatory = $true)][string]$Repo,
        [Parameter(Mandatory = $true)][string]$Tag
    )
    $temp = Join-Path $env:TEMP ('qwen-gh-' + [guid]::NewGuid().ToString('n') + '.json')
    $uri = "https://api.github.com/repos/$Repo/releases/tags/$Tag"
    $code = Invoke-Curl -ArgumentList @(
        '-fsSL', '-A', 'qwen4-local-codex',
        '-H', 'Accept: application/vnd.github+json',
        '-o', $temp, $uri
    )
    if ($code -ne 0) {
        Write-Host "Could not read the GitHub release listing for $Tag. Downloads will not be size-checked up front."
        return $null
    }
    try {
        $release = Read-Utf8File -Path $temp | ConvertFrom-Json
    } finally {
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
    }
    $map = @{}
    if ($null -eq $release -or $null -eq $release.PSObject.Properties['assets']) {
        return $map
    }
    foreach ($asset in @($release.assets)) {
        $map[[string]$asset.name] = [int64]$asset.size
    }
    return $map
}

function Get-ModelFileListing {
    param(
        [Parameter(Mandatory = $true)][string]$Repo,
        [Parameter(Mandatory = $true)][string]$QuantName
    )
    $temp = Join-Path $env:TEMP ('qwen-hf-' + [guid]::NewGuid().ToString('n') + '.json')
    $uri = "https://huggingface.co/api/models/$Repo/tree/main/$QuantName"
    $code = Invoke-Curl -ArgumentList @('-fsSL', '-A', 'qwen4-local-codex', '-o', $temp, $uri)
    if ($code -ne 0) {
        return $null
    }
    try {
        $items = Read-Utf8File -Path $temp | ConvertFrom-Json
    } finally {
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
    }
    $files = @()
    foreach ($item in $items) {
        if ($null -eq $item -or "$($item.type)" -ne 'file') { continue }
        $path = [string]$item.path
        if ($path -notlike '*.gguf') { continue }
        # The tested server passes --no-mmproj. Skip a vision projector if one is published beside the shards.
        if ($path -like '*mmproj*') { continue }
        $sha = ''
        $lfsProp = $item.PSObject.Properties['lfs']
        if ($null -ne $lfsProp -and $null -ne $lfsProp.Value) {
            $oidProp = $lfsProp.Value.PSObject.Properties['oid']
            if ($null -ne $oidProp) { $sha = [string]$oidProp.Value }
        }
        $files += [pscustomobject]@{
            RelativePath = $path
            Size = [int64]$item.size
            Sha256 = $sha.ToLowerInvariant()
        }
    }
    return @($files | Sort-Object RelativePath)
}

function Get-RecordedModelFile {
    param([Parameter(Mandatory = $true)][string]$QuantName)
    if ($QuantName -ne 'UD-IQ4_XS') { return @() }
    $files = @()
    foreach ($shard in $script:KnownShards) {
        $files += [pscustomobject]@{
            RelativePath = ($QuantName + '/' + $shard.Name)
            Size = [int64]$shard.Size
            Sha256 = [string]$shard.Sha256
        }
    }
    return $files
}

function Find-PythonExecutable {
    $launcher = Get-Command py.exe -ErrorAction SilentlyContinue
    if ($launcher) {
        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $out = & py.exe -3 -c 'import sys; print(sys.executable)' 2>$null
            if ($LASTEXITCODE -eq 0 -and $out) {
                $exe = ([string](@($out) | Select-Object -Last 1)).Trim()
                if ($exe -and (Test-Path -LiteralPath $exe) -and ($exe -notmatch 'WindowsApps')) {
                    return $exe
                }
            }
        } finally {
            $ErrorActionPreference = $prev
        }
    }
    foreach ($name in @('python.exe', 'python3.exe')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source -notmatch 'WindowsApps' -and (Test-Path -LiteralPath $cmd.Source)) {
            return $cmd.Source
        }
    }
    return ''
}

function Get-NvidiaReport {
    $nvsmi = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
    if (-not (Test-Path -LiteralPath $nvsmi)) {
        $cmd = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
        if (-not $cmd) {
            throw "nvidia-smi was not found. Install a current NVIDIA driver, then run this installer again. The tested GPU was an RTX 3090 24 GB."
        }
        $nvsmi = $cmd.Source
    }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $query = @(& $nvsmi --query-gpu=name,memory.total,driver_version --format=csv,noheader)
    $queryCode = $LASTEXITCODE
    $header = @(& $nvsmi)
    $headerCode = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($queryCode -ne 0 -or $headerCode -ne 0 -or $query.Count -eq 0) {
        throw 'nvidia-smi failed. The driver is missing or the GPU is not responding. Fix that, then run this installer again.'
    }
    $cudaText = ($header -join "`n")
    $cudaMajor = -1
    $cudaMinor = -1
    if ($cudaText -match 'CUDA Version:\s+([0-9]+)\.([0-9]+)') {
        $cudaMajor = [int]$Matches[1]
        $cudaMinor = [int]$Matches[2]
    }
    $gpus = @()
    foreach ($line in $query) {
        $parts = @($line -split ',')
        if ($parts.Count -lt 3) { continue }
        $mib = 0
        if ($parts[1] -match '(\d+)') { $mib = [int]$Matches[1] }
        $gpus += [pscustomobject]@{
            Name = $parts[0].Trim()
            Mib = $mib
            Driver = $parts[2].Trim()
        }
    }
    return [pscustomobject]@{
        NvidiaSmi = $nvsmi
        Gpus = $gpus
        CudaMajor = $cudaMajor
        CudaMinor = $cudaMinor
    }
}

function Disable-UnmanagedQwenProvider {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory = $true)][string]$Begin,
        [Parameter(Mandatory = $true)][string]$End
    )
    $lines = [regex]::Split($Text, '\r\n|\n|\r')
    $out = New-Object System.Collections.Generic.List[string]
    $inManaged = $false
    $commenting = $false
    foreach ($line in $lines) {
        if ($line -eq $Begin) {
            $inManaged = $true
            $commenting = $false
            $out.Add($line)
            continue
        }
        if ($line -eq $End) {
            $inManaged = $false
            $commenting = $false
            $out.Add($line)
            continue
        }
        if (-not $inManaged) {
            $startsQwen = $line -match '^\s*\[model_providers\.qwen-local(\]|\.)'
            $startsOther = ($line -match '^\s*\[' -and -not $startsQwen)
            if ($commenting -and $startsOther) {
                $commenting = $false
            }
            if ($startsQwen) {
                if (-not $commenting) {
                    $out.Add('# Commented by qwen4-local-codex install.ps1. Codex rejects env_key together with an auth command.')
                }
                $commenting = $true
            }
        }
        if ($commenting) {
            if ($line.StartsWith('#')) { $out.Add($line) } else { $out.Add('#' + $line) }
        } else {
            $out.Add($line)
        }
    }
    return ($out -join "`r`n")
}

function Set-ManagedBlock {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory = $true)][string]$Begin,
        [Parameter(Mandatory = $true)][string]$End,
        [Parameter(Mandatory = $true)][string]$Block
    )
    $hasBegin = $Text.Contains($Begin)
    $hasEnd = $Text.Contains($End)
    if ($hasBegin -ne $hasEnd) {
        throw "A managed-block marker is missing its pair. Restore the .bak file or delete the stray marker, then run the installer again. Marker: $Begin"
    }
    $trimmed = $Block.TrimEnd()
    $replacement = $trimmed.Replace('$', '$$')
    if ($hasBegin) {
        $pattern = [regex]::Escape($Begin) + '[\s\S]*?' + [regex]::Escape($End)
        return [regex]::Replace($Text, $pattern, $replacement, 1)
    }
    $prefix = $Text
    if ($prefix.Length -gt 0 -and -not $prefix.EndsWith("`n")) {
        $prefix += "`r`n"
    }
    if ($prefix.Length -gt 0) {
        $prefix += "`r`n"
    }
    return $prefix + $trimmed + "`r`n"
}

function Update-MarkedFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Block,
        [switch]$CommentOldProvider
    )
    $original = Read-Utf8File -Path $Path
    $updated = $original
    if ($CommentOldProvider) {
        $updated = Disable-UnmanagedQwenProvider -Text $updated -Begin $script:ManagedBegin -End $script:ManagedEnd
    }
    $updated = Set-ManagedBlock -Text $updated -Begin $script:ManagedBegin -End $script:ManagedEnd -Block $Block
    if ($updated -eq $original) {
        Write-Host "Already up to date: $Path"
        return
    }
    if ($original.Length -gt 0) {
        Backup-UserFile -Path $Path
    }
    Write-Utf8File -Path $Path -Text $updated
    Write-Host "Updated $Path"
}

function Register-QwenLogonTask {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Execute,
        [Parameter(Mandatory = $true)][string]$Arguments,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )
    $action = New-ScheduledTaskAction -Execute $Execute -Argument $Arguments -WorkingDirectory $WorkingDirectory
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    try {
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
    } catch {
        Write-Host 'Task Scheduler did not accept an unlimited run time. The task may stop after the default 72 hours.'
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew
    }
    Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Write-Host "Scheduled task ready: $Name"
}

function Add-UserPathEntry {
    param([Parameter(Mandatory = $true)][string]$Entry)
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($null -eq $userPath) { $userPath = '' }
    $parts = @($userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $norm = $Entry.TrimEnd('\')
    foreach ($part in $parts) {
        if ($part.TrimEnd('\') -eq $norm) { return $false }
    }
    $updated = ((@($parts) + $Entry) -join ';')
    [Environment]::SetEnvironmentVariable('Path', $updated, 'User')
    return $true
}

function Set-QwenTailscaleFirewall {
    param([Parameter(Mandatory = $true)][int]$ListenPort)
    $display = 'Qwen llama-server (Tailscale only)'
    $existing = @(Get-NetFirewallRule -DisplayName $display -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        Remove-NetFirewallRule -DisplayName $display
    }
    New-NetFirewallRule -DisplayName $display -Direction Inbound -Action Allow -Protocol TCP -LocalPort $ListenPort -RemoteAddress '100.64.0.0/10' -Profile Any | Out-Null
    Write-Host "Firewall rule '$display' allows TCP $ListenPort from 100.64.0.0/10 only."
}

function Get-SshListenPort {
    $config = 'C:\ProgramData\ssh\sshd_config'
    $found = 22
    if (-not (Test-Path -LiteralPath $config)) { return $found }
    $configText = Read-Utf8File -Path $config
    foreach ($line in @($configText -split "`n")) {
        $trim = $line.Trim()
        if ($trim -match '^Port\s+(\d+)\s*$') {
            $found = [int]$Matches[1]
        }
    }
    return $found
}

function Install-OpenSshForTailscale {
    param([Parameter(Mandatory = $true)][string]$PublicKeyPath)
    $cap = Get-WindowsCapability -Online | Where-Object { $_.Name -like 'OpenSSH.Server*' } | Select-Object -First 1
    if ($null -eq $cap) {
        throw 'Windows did not list an OpenSSH Server capability.'
    }
    if ("$($cap.State)" -ne 'Installed') {
        Write-Host 'Installing OpenSSH Server. This can take a few minutes and may download a Windows feature.'
        $result = Add-WindowsCapability -Online -Name $cap.Name
        $script:State.openSshInstalledByUs = $true
        Write-Host "OpenSSH installation finished. Restart needed: $($result.RestartNeeded)"
        if ("$($result.RestartNeeded)" -eq 'True') {
            Write-Host 'Restart Windows, then run install.ps1 again to finish SSH setup.'
        }
    } else {
        Write-Host 'OpenSSH Server is already installed.'
    }
    Set-Service -Name sshd -StartupType Automatic
    Start-Service sshd

    $inbound = @(Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object {
        $_.Direction -eq 'Inbound' -and ($_.Name -like '*OpenSSH*' -or $_.DisplayName -like '*OpenSSH*')
    })
    $saved = @()
    if ($inbound.Count -eq 0) {
        $listen = Get-SshListenPort
        New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH SSH Server (sshd)' -Direction Inbound -Action Allow -Protocol TCP -LocalPort $listen -RemoteAddress '100.64.0.0/10' -Profile Any | Out-Null
        $saved += [pscustomobject]@{ Name = 'OpenSSH-Server-In-TCP'; Created = $true; RemoteAddress = @('100.64.0.0/10') }
        Write-Host "Created an OpenSSH firewall rule for port $listen, limited to Tailscale (100.64.0.0/10)."
    } else {
        foreach ($rule in $inbound) {
            $filter = Get-NetFirewallAddressFilter -AssociatedNetFirewallRule $rule
            $previous = @($filter.RemoteAddress)
            Set-NetFirewallRule -Name $rule.Name -RemoteAddress '100.64.0.0/10'
            $saved += [pscustomobject]@{ Name = [string]$rule.Name; Created = $false; RemoteAddress = @($previous) }
            Write-Host "Limited firewall rule '$($rule.Name)' to 100.64.0.0/10. Previous remote address saved for uninstall."
        }
    }
    $script:State.openSshRules = $saved

    $reg = 'HKLM:\SOFTWARE\OpenSSH'
    if (-not (Test-Path -LiteralPath $reg)) {
        New-Item -Path $reg -Force | Out-Null
    }
    $currentShell = $null
    try {
        $currentShell = [string](Get-ItemProperty -Path $reg -Name DefaultShell -ErrorAction Stop).DefaultShell
    } catch {
        $currentShell = $null
    }
    $desiredShell = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
    if ($currentShell -ne $desiredShell) {
        $script:State.previousDefaultShell = $currentShell
        $script:State.setDefaultShell = $true
        New-ItemProperty -Path $reg -Name DefaultShell -Value $desiredShell -PropertyType String -Force | Out-Null
        Write-Host 'SSH sessions now start in Windows PowerShell.'
    } else {
        Write-Host 'SSH DefaultShell is already Windows PowerShell.'
    }

    $sshConfig = 'C:\ProgramData\ssh\sshd_config'
    if (Test-Path -LiteralPath $sshConfig) {
        $configText = Read-Utf8File -Path $sshConfig
        if ($configText -notmatch 'administrators_authorized_keys') {
            Backup-UserFile -Path $sshConfig
            $addition = "`r`nMatch Group administrators`r`n       AuthorizedKeysFile __PROGRAMDATA__/ssh/administrators_authorized_keys`r`n"
            Write-Utf8File -Path $sshConfig -Text ($configText.TrimEnd() + $addition)
            Restart-Service sshd
            $script:State.appendedSshMatch = $true
            Write-Host 'Added the administrators authorized-keys match to sshd_config and restarted sshd.'
        }
    }

    $keyFile = 'C:\ProgramData\ssh\administrators_authorized_keys'
    if (-not (Test-Path -LiteralPath $keyFile)) {
        New-Item -ItemType File -Path $keyFile -Force | Out-Null
        $script:State.createdAuthorizedKeys = $true
    }
    if (-not [string]::IsNullOrWhiteSpace($PublicKeyPath)) {
        if (-not (Test-Path -LiteralPath $PublicKeyPath)) {
            throw "SSH public key file not found: $PublicKeyPath"
        }
        $line = ''
        foreach ($raw in @((Read-Utf8File -Path $PublicKeyPath) -split "`n")) {
            $trim = $raw.Trim()
            if ($trim.Length -eq 0 -or $trim.StartsWith('#')) { continue }
            $line = $trim
            break
        }
        if ($line -notmatch '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com)\s+\S+') {
            throw 'That file does not look like an OpenSSH public key. Expected one line starting with ssh-ed25519.'
        }
        $existing = Read-Utf8File -Path $keyFile
        if ($existing.Contains($line)) {
            Write-Host 'That public key is already in administrators_authorized_keys.'
        } else {
            $prefix = ''
            if ($existing.Length -gt 0 -and -not $existing.EndsWith("`n")) { $prefix = "`r`n" }
            Write-Utf8File -Path $keyFile -Text ($existing + $prefix + $line + "`r`n")
            Write-Host 'Added the public key to administrators_authorized_keys.'
        }
    }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & icacls.exe $keyFile /inheritance:r /grant '*S-1-5-32-544:F' /grant '*S-1-5-18:F' | Out-Null
    $aclCode = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($aclCode -ne 0) {
        throw 'icacls could not restrict administrators_authorized_keys to Administrators and SYSTEM. SSH will refuse the file until that ACL is set.'
    }
    Write-Host 'administrators_authorized_keys allows Administrators and SYSTEM only.'
}

function Set-GpuPowerCap {
    param(
        [Parameter(Mandatory = $true)][int]$Watts,
        [Parameter(Mandatory = $true)][string]$NvidiaSmi
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $NvidiaSmi -pl $Watts
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0) {
        throw "nvidia-smi -pl $Watts failed (exit $code). The tested 3090 accepts 100 through 350. Other cards differ. No startup task was created."
    }
    $task = 'Qwen GPU power limit'
    $tr = "`"$NvidiaSmi`" -pl $Watts"
    $ErrorActionPreference = 'Continue'
    & schtasks.exe /Create /TN $task /TR $tr /SC ONSTART /RU SYSTEM /RL HIGHEST /F | Out-Null
    $taskCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($taskCode -ne 0) {
        throw "The $Watts W cap is active now, but the startup task was not created. It will reset after a reboot."
    }
    $script:State.gpuPowerTask = $true
    $script:State.gpuPowerWatts = $Watts
    Write-Host "Power cap is $Watts W now, and at startup (task: $task)."
}

function Stop-OurCatalog {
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

function Get-GpuPowerRange {
    param([Parameter(Mandatory = $true)][string]$NvidiaSmi)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $text = @(& $NvidiaSmi -q -d POWER) -join "`n"
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -ne 0 -or [string]::IsNullOrWhiteSpace($text)) {
        return $null
    }
    $minW = $null
    $maxW = $null
    if ($text -match 'Min Power Limit\s*:\s*([0-9.]+)\s*W') { $minW = [double]$Matches[1] }
    if ($text -match 'Max Power Limit\s*:\s*([0-9.]+)\s*W') { $maxW = [double]$Matches[1] }
    if ($null -eq $minW -or $null -eq $maxW) { return $null }
    return [pscustomobject]@{ Min = $minW; Max = $maxW }
}

function Get-SuggestedRamCapGb {
    param([Parameter(Mandatory = $true)][double]$RamGb)
    # 8 GB was measured on the 32 GB test PC (about a quarter of that RAM, and also the cap we keep).
    # Below 16 GB the suggestion is off. That case was not measured.
    if ($RamGb -lt 16) { return 0 }
    $quarter = [int][math]::Floor($RamGb / 4)
    if ($quarter -gt 8) { return 8 }
    if ($quarter -lt 1) { return 0 }
    return $quarter
}

function Get-VramSuggestion {
    param([Parameter(Mandatory = $true)][int]$Mib)
    $gb = $Mib / 1024.0
    if ($gb -ge 20) {
        return [pscustomobject]@{
            Context = 131072
            CpuMoe = 0
            Tested = $true
            Note = '24 GB class: context 131072 and no CPU offload. This is the setup measured on the RTX 3090 (121.8 tok/s).'
        }
    }
    if ($gb -ge 15) {
        return [pscustomobject]@{
            Context = 65536
            CpuMoe = 24
            Tested = $false
            Note = 'UNTESTED suggestion for about 16 GB. On the 3090, --n-cpu-moe 24 freed about 9.9 GB at 131k, and 64k context freed about 1.4 GB in a separate all-on-GPU run. Those two changes were not measured together.'
        }
    }
    if ($gb -ge 11) {
        return [pscustomobject]@{
            Context = 65536
            CpuMoe = 41
            Tested = $false
            Note = 'UNTESTED suggestion for about 12 GB. On the 3090, putting all 41 MoE layers on the CPU freed about 17.1 GB at 131k (24.7 tok/s).'
        }
    }
    return [pscustomobject]@{
        Context = 32768
        CpuMoe = 41
        Tested = $false
        Note = 'UNTESTED suggestion for about 8 GB. The largest measured offload was all 41 MoE layers, and that run was at 131k on a 24 GB card. A 32768 context was not measured. This may still not fit.'
    }
}

function Invoke-Main {
    if ($env:OS -ne 'Windows_NT') {
        throw 'install.ps1 runs on Windows. On a Mac, run mac/install.sh from this repo.'
    }
    Write-Host 'Qwen4 local Codex installer' -ForegroundColor Green
    Write-Host 'Tested setup behind this repo: Windows 11, RTX 3090 24 GB, 32 GB RAM,'
    Write-Host 'llama.cpp b13145 CUDA 12.4, Unsloth UD-IQ4_XS, Codex CLI 0.175.'
    Write-Host 'The installer asks where to put the files (default C:\Qwen), downloads the'
    Write-Host 'server and the model (about 32 GB), and wires Codex on this PC.'
    Write-Host 'It does not use WSL. It does not change your default Codex model.'
    if (-not (Test-IsAdministrator)) {
        throw @"
This installer needs Administrator.
Close this window. Open the Start menu, type PowerShell, choose Run as administrator, then run:

  Set-Location '$PSScriptRoot'
  powershell -ExecutionPolicy Bypass -File .\install.ps1
"@
    }
    foreach ($rel in @(
        'scripts\start-qwen.ps1',
        'scripts\stop-qwen.ps1',
        'scripts\qwen-codex.ps1',
        'scripts\start-catalog.ps1',
        'scripts\Qwen.Common.ps1',
        'scripts\catalog-server.py',
        'templates\models.json',
        'templates\tool-config.json',
        'templates\qwen-local.config.toml',
        'templates\config.toml.fragment',
        'templates\psmux.conf',
        'tools\compact-thread.py'
    )) {
        $full = Join-Path $PSScriptRoot $rel
        if (-not (Test-Path -LiteralPath $full)) {
            throw "Missing $rel. Run install.ps1 from a full copy of this repo."
        }
    }
    if (-not (Read-UserYesNo -Prompt 'Continue' -DefaultYes $true)) {
        Write-Host 'Stopped before any changes.'
        return
    }
    if ($Port -eq $CatalogPort) {
        throw 'The server port and the catalog port must be different.'
    }

    Write-Step 'Checking the GPU and the driver'
    $gpu = Get-NvidiaReport
    $maxMib = 0
    foreach ($card in @($gpu.Gpus)) {
        Write-Host ("GPU: {0}; {1} MiB; driver {2}" -f $card.Name, $card.Mib, $card.Driver)
        if ($card.Mib -gt $maxMib) { $maxMib = $card.Mib }
    }
    if (@($gpu.Gpus).Count -ne 1) {
        Write-Host 'More than one GPU is present. A power cap, if you set one, applies to every GPU. The tested PC had one RTX 3090.'
    }
    if ($gpu.CudaMajor -lt 0) {
        Write-Host 'Could not read the CUDA version line from nvidia-smi. The pinned build needs a driver that supports CUDA 12.4 or newer.'
    } else {
        Write-Host "Driver CUDA support reported by nvidia-smi: $($gpu.CudaMajor).$($gpu.CudaMinor)"
        $want = @($CudaVersion -split '\.')
        $wantMajor = [int]$want[0]
        $wantMinor = 0
        if ($want.Count -gt 1) { $wantMinor = [int]$want[1] }
        $cudaOk = ($gpu.CudaMajor -gt $wantMajor) -or ($gpu.CudaMajor -eq $wantMajor -and $gpu.CudaMinor -ge $wantMinor)
        if (-not $cudaOk) {
            throw "nvidia-smi reports CUDA $($gpu.CudaMajor).$($gpu.CudaMinor). The pinned llama.cpp package is CUDA $CudaVersion and needs a driver at least that new. Update the NVIDIA driver, then run this installer again."
        }
    }
    if ($CudaVersion -ne '12.4') {
        Write-Host "CUDA $CudaVersion was not the tested package. The tested server was the CUDA 12.4 build on an RTX 3090."
        if (-not (Read-UserYesNo -Prompt 'Download this CUDA package anyway' -DefaultYes $false)) {
            throw 'Stopped. Re-run without changing -CudaVersion to use the tested 12.4 package.'
        }
    }
    if ($maxMib -lt 20000) {
        Write-Host "The largest GPU has $maxMib MiB. The only measured card was an RTX 3090 with 24 GB."
        Write-Host 'The installer will suggest a context length and a CPU offload for this size. That suggestion was not measured.'
        if (-not $AllowSmallGpu -and -not (Read-UserYesNo -Prompt 'Continue with the suggestion for this GPU' -DefaultYes $true)) {
            throw 'Stopped. The tested quant and context were measured on a 24 GB card only.'
        }
    } elseif ($maxMib -lt 23000) {
        Write-Host 'This GPU has less memory than the tested RTX 3090 24 GB. The suggestion below was not measured on this size.'
    }

    $os = Get-CimInstance Win32_OperatingSystem
    # TotalVisibleMemorySize is kilobytes.
    $ramGb = [math]::Round(($os.TotalVisibleMemorySize * 1KB) / 1GB, 1)
    Write-Host "System RAM: $ramGb GB. The tested PC had 32 GB."
    if ($ramGb -lt 24) {
        Write-Host 'Under 24 GB of RAM was not tested. CPU offload and the memory-mapped engram file need system RAM.'
    }

    Write-Step 'Choosing folders and settings'
    $chosenDir = $InstallDir
    if ([string]::IsNullOrWhiteSpace($chosenDir)) {
        $chosenDir = Read-UserLine -Prompt 'Install folder' -Default 'C:\Qwen'
    }
    if ($chosenDir -notmatch '^[A-Za-z]:\\') {
        throw 'Choose a local path such as C:\Qwen. Network paths are not part of this installer.'
    }
    if ($chosenDir -match '[''"`$%&|<>^]') {
        throw 'Choose a folder path without quotes or the characters % & | < > ^ $.'
    }
    $chosenDir = [System.IO.Path]::GetFullPath($chosenDir)
    $repoRoot = [System.IO.Path]::GetFullPath($PSScriptRoot)
    if ($chosenDir -eq [System.IO.Path]::GetPathRoot($chosenDir)) {
        throw 'Choose a dedicated install folder such as C:\Qwen.'
    }
    if ($chosenDir.TrimEnd('\') -eq $repoRoot.TrimEnd('\')) {
        throw 'Choose a folder that is not the repo folder. C:\Qwen is the default.'
    }
    New-Item -ItemType Directory -Path $chosenDir -Force | Out-Null

    $plan = Get-VramSuggestion -Mib $maxMib
    $suggestRam = Get-SuggestedRamCapGb -RamGb $ramGb
    $suggestContext = $plan.Context
    $suggestMoe = $plan.CpuMoe
    if ($ContextSize -gt 0) { $suggestContext = $ContextSize }
    if ($CpuMoe -ge 0) { $suggestMoe = $CpuMoe }
    $suggestRamUse = $suggestRam
    if ($MaxRamGB -ge 0) { $suggestRamUse = $MaxRamGB }
    $suggestKv = 'q8_0'
    if (-not [string]::IsNullOrWhiteSpace($KvCacheType)) { $suggestKv = $KvCacheType }
    $suggestLayers = 99
    if ($GpuLayers -ge 0) { $suggestLayers = $GpuLayers }
    $suggestTool = 'search'
    if (-not [string]::IsNullOrWhiteSpace($ToolMode)) { $suggestTool = $ToolMode.ToLowerInvariant() }
    $suggestThink = -not $NoThink
    $suggestMtp = -not $NoMtp
    $suggestApps = -not $NoCodexApps
    $suggestLogon = -not $NoLogonServer
    $suggestAppProvider = -not $SkipCodexAppProvider

    Write-Host ''
    Write-Host 'Suggested settings for this PC' -ForegroundColor Green
    Write-Host $plan.Note
    Write-Host ("  context length     {0}" -f $suggestContext)
    Write-Host ("  MoE layers on CPU  {0}   (--n-cpu-moe)" -f $suggestMoe)
    Write-Host ("  GPU layers (-ngl)  {0}" -f $suggestLayers)
    Write-Host ("  KV cache           {0}" -f $suggestKv)
    Write-Host ("  RAM cap            {0} GB   (0 = off)" -f $suggestRamUse)
    Write-Host '  GPU power limit    off unless you set one'
    Write-Host ("  model              {0}  {1}" -f $ModelRepo, $Quant)
    Write-Host ("  thinking           {0}" -f $(if ($suggestThink) { 'on' } else { 'off' }))
    Write-Host ("  MTP drafts         {0}" -f $(if ($suggestMtp) { 'on' } else { 'off' }))
    Write-Host ("  tool mode          {0}" -f $suggestTool)
    Write-Host ("  Codex apps/plugins {0}" -f $(if ($suggestApps) { 'on' } else { 'off' }))
    Write-Host 'Only the RTX 3090 at 24 GB was measured. Other rows in docs/tuning.md are suggestions. Edit qwen.config.json later to change any of this.'

    $accept = $true
    if (-not $NonInteractive) {
        $accept = Read-UserYesNo -Prompt 'Use these settings' -DefaultYes $true
    }
    if (-not $accept) {
        $suggestContext = Read-UserInt -Prompt 'Context length' -Default $suggestContext -Min 4096 -Max 1048576
        $suggestMoe = Read-UserInt -Prompt 'MoE layers on the CPU (--n-cpu-moe)' -Default $suggestMoe -Min 0 -Max 256
        $suggestLayers = Read-UserInt -Prompt 'GPU layers (-ngl)' -Default $suggestLayers -Min 0 -Max 999
        $kvAnswer = Read-UserLine -Prompt 'KV cache type (q8_0 was tested)' -Default $suggestKv
        if (-not [string]::IsNullOrWhiteSpace($kvAnswer)) { $suggestKv = $kvAnswer.Trim() }
        $suggestRamUse = Read-UserInt -Prompt 'RAM cap in GB (0 = off)' -Default ([int]$suggestRamUse) -Min 0 -Max 256
        $repoAnswer = Read-UserLine -Prompt 'Hugging Face model repo' -Default $ModelRepo
        if (-not [string]::IsNullOrWhiteSpace($repoAnswer)) { $ModelRepo = $repoAnswer.Trim() }
        $quantAnswer = Read-UserLine -Prompt 'Quant folder' -Default $Quant
        if (-not [string]::IsNullOrWhiteSpace($quantAnswer)) { $Quant = $quantAnswer.Trim() }
        $suggestThink = Read-UserYesNo -Prompt 'Thinking mode on' -DefaultYes $suggestThink
        $suggestMtp = Read-UserYesNo -Prompt 'MTP speculative decoding on' -DefaultYes $suggestMtp
        $toolAnswer = Read-UserLine -Prompt 'Tool mode: search or triggers' -Default $suggestTool
        if ($toolAnswer -eq 'search' -or $toolAnswer -eq 'triggers') { $suggestTool = $toolAnswer }
        $suggestApps = Read-UserYesNo -Prompt 'Enable Codex apps and plugins in the qwen profile' -DefaultYes $suggestApps
        $suggestLogon = Read-UserYesNo -Prompt 'Start the server and the proxy when you sign in' -DefaultYes $suggestLogon
        $suggestAppProvider = Read-UserYesNo -Prompt 'Add the provider to the Codex desktop app config' -DefaultYes $suggestAppProvider
    }

    $context = [int]$suggestContext
    $moe = [int]$suggestMoe
    $gpuLayerCount = [int]$suggestLayers
    $kvType = [string]$suggestKv
    $ramCap = [double]$suggestRamUse
    $thinkingOn = [bool]$suggestThink
    $mtpOn = [bool]$suggestMtp
    $toolModeName = [string]$suggestTool
    $appsOn = [bool]$suggestApps
    $logonOn = [bool]$suggestLogon
    $appProviderOn = [bool]$suggestAppProvider
    if ($context -ne 131072 -and $context -ne 65536) {
        Write-Host "$context was not a measured context length. Only 131072 and 65536 were benchmarked."
    }
    $compact = Get-AutoCompactLimit -Context $context
    if ($context -ne 131072) {
        Write-Host "Auto-compact token limit will be $compact. This leaves roughly one quarter of the window free."
    }
    if (@(0, 8, 16, 24, 41) -notcontains $moe) {
        Write-Host "$moe was not one of the measured --n-cpu-moe values (0, 8, 16, 24, or all 41 layers)."
    }

    $doRemote = $false
    if ($RemoteAccess) {
        $doRemote = $true
    } elseif ($SkipRemoteAccess -or $NonInteractive) {
        $doRemote = $false
    } else {
        Write-Host 'Remote access installs OpenSSH, limits the Qwen port and SSH to Tailscale (100.64.0.0/10),'
        Write-Host 'and sets the SSH shell to PowerShell. You still install Tailscale yourself and add keys.'
        $doRemote = Read-UserYesNo -Prompt 'Set up remote access now' -DefaultYes $false
    }
    $bind = $BindHost
    if ([string]::IsNullOrWhiteSpace($bind)) {
        if ($doRemote) { $bind = '0.0.0.0' } else { $bind = '127.0.0.1' }
    }
    if ($bind -eq '0.0.0.0' -and -not $doRemote) {
        Write-Host 'Binding to 0.0.0.0 without the Tailscale firewall rule exposes the port on your networks. The API key is still required.'
        if (-not (Read-UserYesNo -Prompt 'Bind to 0.0.0.0 anyway' -DefaultYes $false)) {
            $bind = '127.0.0.1'
        }
    }

    $keyToInstall = $SshPublicKey
    if ($doRemote -and [string]::IsNullOrWhiteSpace($keyToInstall) -and -not $NonInteractive) {
        $keyToInstall = Read-UserLine -Prompt 'Path to an SSH public key to install now, or press Enter to skip' -Default ''
    }

    $sessionDir = $SessionStartDir
    if ([string]::IsNullOrWhiteSpace($sessionDir)) {
        $sessionDir = Read-UserLine -Prompt 'Folder new psmux sessions should start in' -Default $env:USERPROFILE
    }
    if ($sessionDir -match '[''"]') {
        throw 'The psmux start folder cannot contain quotes.'
    }
    if (-not (Test-Path -LiteralPath $sessionDir)) {
        throw "psmux start folder not found: $sessionDir"
    }
    $sessionDir = [System.IO.Path]::GetFullPath($sessionDir)

    $powerRange = Get-GpuPowerRange -NvidiaSmi $gpu.NvidiaSmi
    if ($null -ne $powerRange) {
        Write-Host ("This GPU accepts a power limit from {0} W to {1} W. The installer will not change it unless you set one." -f $powerRange.Min, $powerRange.Max)
    } else {
        Write-Host 'Could not read the GPU power range from nvidia-smi -q -d POWER. The power limit stays off unless you set one and the card accepts it.'
    }
    $watts = $GpuPowerLimitWatts
    if ($watts -lt 0) {
        if ($NonInteractive -or $accept) {
            $watts = 0
        } else {
            Write-Host 'Press Enter to leave the power limit alone. The tested 3090 task is 250 W now. Only 200 W was timed (about 121 tok/s down to about 99).'
            while ($true) {
                $text = Read-UserLine -Prompt 'Power cap in watts, or Enter to skip' -Default ''
                if ([string]::IsNullOrWhiteSpace($text)) { $watts = 0; break }
                $parsed = 0
                if (-not [int]::TryParse($text, [ref]$parsed)) {
                    Write-Host 'Enter a whole number, or press Enter to skip.'
                    continue
                }
                $watts = $parsed
                break
            }
        }
    }
    if ($watts -gt 0 -and $null -ne $powerRange) {
        if ($watts -lt $powerRange.Min -or $watts -gt $powerRange.Max) {
            throw ("{0} W is outside this GPU's power range ({1} W to {2} W). Pick a value inside that range, or 0 to leave the limit alone." -f $watts, $powerRange.Min, $powerRange.Max)
        }
    }

    $python = Find-PythonExecutable
    if ([string]::IsNullOrWhiteSpace($python)) {
        Write-Host 'Python 3 was not found on PATH.' -ForegroundColor Yellow
        Write-Host 'The model server can still be installed. The Codex desktop catalog needs Python.'
        Write-Host 'Install it from https://www.python.org/downloads/windows/ and check Add python.exe to PATH.'
        Write-Host 'If typing python opens the Microsoft Store, turn off the python app execution aliases, then run this installer again.'
    } else {
        Write-Host "Python: $python"
    }

    $codexCmd = Get-Command codex -ErrorAction SilentlyContinue
    if (-not $codexCmd) {
        Write-Host 'The Codex CLI was not found on PATH. Tested version: 0.175.' -ForegroundColor Yellow
        Write-Host 'Official Windows install (it downloads a script from OpenAI):'
        Write-Host '  powershell -ExecutionPolicy ByPass -c "irm https://chatgpt.com/codex/install.ps1 | iex"'
        $runCodex = $InstallCodexCli
        if (-not $runCodex -and -not $NonInteractive) {
            $runCodex = Read-UserYesNo -Prompt 'Run that Codex install command now' -DefaultYes $false
        }
        if ($runCodex) {
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "irm https://chatgpt.com/codex/install.ps1 | iex"
        }
    } else {
        Write-Host "Codex CLI: $($codexCmd.Source)"
    }
    Write-Host 'The Codex desktop app is a separate Microsoft Store install. The tested build was OpenAI.Codex 26.1201.x.'
    Write-Host 'The app ignores CLI profiles. The provider block in the main config.toml is what the app uses.'

    $modelRootName = ($ModelRepo -split '/')[-1]
    if (-not [string]::IsNullOrWhiteSpace($ModelDir)) {
        if ($ModelDir -notmatch '^[A-Za-z]:\\') {
            throw 'ModelDir must be a local path such as C:\Qwen\models.'
        }
        $modelRoot = [System.IO.Path]::GetFullPath($ModelDir)
    } else {
        $modelRoot = Join-Path $chosenDir (Join-Path 'models' $modelRootName)
    }
    $quantDir = Join-Path $modelRoot $Quant
    $installDrive = [System.IO.Path]::GetPathRoot($chosenDir)
    $spaceNeeded = @{ $installDrive = 2GB }
    if ($SkipModelDownload) {
        $ggufs = @(Get-ChildItem -LiteralPath $quantDir -Filter '*.gguf' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notlike '*mmproj*' -and ($_.Name -notmatch '-\d+-of-\d+\.gguf$' -or $_.Name -like '*-00001-of-*') })
        if ($ggufs.Count -ne 1) {
            throw "Expected one model (a single GGUF or a first shard) in $quantDir. Found $($ggufs.Count)."
        }
        $firstModel = $ggufs[0].FullName
        if ($ggufs[0].Name -match '^(.*)-00001-of-(\d{5})\.gguf$') {
            $prefix = $Matches[1]
            $count = $Matches[2]
            for ($i = 1; $i -le [int]$count; $i++) {
                $part = Join-Path $quantDir ('{0}-{1:D5}-of-{2}.gguf' -f $prefix, $i, $count)
                if (-not (Test-Path -LiteralPath $part -PathType Leaf)) { throw "Missing model shard: $part" }
            }
        }
    } else {
        $files = @(Get-ModelFileListing -Repo $ModelRepo -QuantName $Quant)
        if (-not $files -and $ModelRepo -eq 'unsloth/Qwen4-35B-A3B-GGUF') {
            $files = @(Get-RecordedModelFile -QuantName $Quant)
            if ($files) { Write-Host 'Using the recorded file list for the default model.' }
        }
        if (-not $files) {
            throw "No GGUF files found for $ModelRepo/$Quant. Check the repository, quant folder and connection."
        }
        $firstModel = Join-Path $modelRoot $files[0].RelativePath
        $modelDrive = [System.IO.Path]::GetPathRoot($modelRoot)
        foreach ($file in $files) {
            $existingPath = Join-Path $modelRoot $file.RelativePath
            $existingBytes = 0
            if (Test-Path -LiteralPath $existingPath) {
                $existingBytes = (Get-Item -LiteralPath $existingPath).Length
            }
            $spaceNeeded[$modelDrive] += [Math]::Max([int64]0, [int64]$file.Size - $existingBytes)
        }
    }
    foreach ($drive in $spaceNeeded.Keys) {
        $free = [System.IO.DriveInfo]::new($drive).AvailableFreeSpace
        if ($free -lt $spaceNeeded[$drive]) {
            throw ("Drive {0} has {1:N1} GB free. This install needs {2:N1} GB there." -f $drive, ($free / 1GB), ($spaceNeeded[$drive] / 1GB))
        }
    }

    $script:State = [ordered]@{
        version = 1
        installDir = $chosenDir
        openSshInstalledByUs = $false
        openSshRules = @()
        setDefaultShell = $false
        previousDefaultShell = $null
        appendedSshMatch = $false
        createdAuthorizedKeys = $false
        gpuPowerTask = $false
        gpuPowerWatts = 0
        pathAdded = $false
        psmuxConfCreated = $false
        profiles = @()
        shortcuts = @()
        executionPolicyChanged = $false
        previousExecutionPolicy = $null
    }

    Write-Step 'Downloading llama.cpp'
    $llamaDir = Join-Path $chosenDir 'llama.cpp'
    $serverExe = Join-Path $llamaDir 'llama-server.exe'
    $versionPath = Join-Path $llamaDir 'QWEN_LLAMA_VERSION.txt'
    $stamp = "$LlamaCppVersion cuda $CudaVersion"
    $haveLlama = (Test-Path -LiteralPath $serverExe) -and (Test-Path -LiteralPath $versionPath) -and ((Read-Utf8File -Path $versionPath).Trim() -eq $stamp)
    $dlls = @()
    if (Test-Path -LiteralPath $llamaDir) {
        $dlls = @(Get-ChildItem -LiteralPath $llamaDir -Filter 'cudart64_*.dll' -ErrorAction SilentlyContinue)
    }
    if ($haveLlama -and $dlls.Count -gt 0 -and -not $UpdateLlama) {
        Write-Host "llama.cpp $stamp is already installed."
    } elseif ($SkipLlamaDownload) {
        if (-not (Test-Path -LiteralPath $serverExe)) {
            throw "SkipLlamaDownload was set, and $serverExe does not exist."
        }
    } else {
        . (Join-Path $PSScriptRoot 'scripts\Qwen.Common.ps1')
        if (Test-Path -LiteralPath $serverExe) {
            $live = @(Get-QwenLlamaProcess -ServerPath $serverExe)
            if ($live.Count -gt 0) {
                Write-Host "llama-server is running (PID $($live[0].Id)). The files cannot be replaced while it is running."
                if (Read-UserYesNo -Prompt 'Stop it now' -DefaultYes $true) {
                    foreach ($proc in $live) { Stop-Process -Id $proc.Id -Force }
                    Start-Sleep -Seconds 2
                } else {
                    throw 'Stop llama-server (qwen-stop) and run the installer again.'
                }
            }
        }
        $binName = "llama-$LlamaCppVersion-bin-win-cuda-$CudaVersion-x64.zip"
        $rtName = "cudart-llama-bin-win-cuda-$CudaVersion-x64.zip"
        $sizes = Get-GitHubAssetSizeMap -Repo $LlamaCppRepo -Tag $LlamaCppVersion
        $base = "https://github.com/$LlamaCppRepo/releases/download/$LlamaCppVersion"
        $downloadDir = Join-Path $chosenDir 'downloads'
        foreach ($assetName in @($binName, $rtName)) {
            $expected = [int64]0
            if ($null -ne $sizes -and $sizes.ContainsKey($assetName)) { $expected = [int64]$sizes[$assetName] }
            if ($null -ne $sizes -and -not $sizes.ContainsKey($assetName)) {
                throw "Release $LlamaCppVersion has no asset named $assetName. Check -LlamaCppVersion and -CudaVersion."
            }
            Invoke-ResumeDownload -Url "$base/$assetName" -Destination (Join-Path $downloadDir $assetName) -ExpectedSize $expected
        }
        if (Test-Path -LiteralPath $llamaDir) {
            Remove-Item -LiteralPath $llamaDir -Recurse -Force
        }
        Expand-ZipInto -ZipPath (Join-Path $downloadDir $binName) -Destination $llamaDir
        Expand-ZipInto -ZipPath (Join-Path $downloadDir $rtName) -Destination $llamaDir
        if (-not (Test-Path -LiteralPath $serverExe)) {
            $nested = @(Get-ChildItem -LiteralPath $llamaDir -Filter 'llama-server.exe' -Recurse -ErrorAction SilentlyContinue)
            if ($nested.Count -eq 1) {
                $from = Split-Path -Parent $nested[0].FullName
                Copy-Item -Path (Join-Path $from '*') -Destination $llamaDir -Recurse -Force
            }
        }
        if (-not (Test-Path -LiteralPath $serverExe)) {
            throw "llama-server.exe was not in $binName. The zip layout may have changed."
        }
        $dlls = @(Get-ChildItem -LiteralPath $llamaDir -Filter 'cudart64_*.dll' -ErrorAction SilentlyContinue)
        if ($dlls.Count -eq 0) {
            throw "cudart64 DLL was not found next to llama-server.exe. The CUDA runtime zip ($rtName) has to be extracted into the same folder. The tested notes named the CUDA 12.4 build and did not name this second zip; current llama.cpp releases ship the CUDA DLLs there."
        }
        Write-Utf8File -Path $versionPath -Text ($stamp + "`r`n")
        Remove-Item -LiteralPath (Join-Path $downloadDir $binName) -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $downloadDir $rtName) -Force -ErrorAction SilentlyContinue
        $prev = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $serverExe --version
        $verCode = $LASTEXITCODE
        $ErrorActionPreference = $prev
        if ($verCode -ne 0) {
            throw 'llama-server --version failed. A missing CUDA DLL or a driver that is too old are the usual causes. See docs\troubleshooting.md.'
        }
    }

    Write-Step 'Downloading the model'
    if ($SkipModelDownload) {
        Write-Host "Using existing model: $firstModel"
    } else {
        $verifyHash = $VerifyChecksum
        if (-not $verifyHash -and -not $SkipChecksum -and -not $NonInteractive) {
            $verifyHash = Read-UserYesNo -Prompt 'Also check SHA-256? This reads about 32 GB and can take several minutes' -DefaultYes $false
        }
        foreach ($file in @($files)) {
            $relativeWin = ($file.RelativePath -replace '/', '\')
            $dest = Join-Path $modelRoot $relativeWin
            Invoke-ResumeDownload -Url ("https://huggingface.co/$ModelRepo/resolve/main/" + $file.RelativePath + '?download=true') -Destination $dest -ExpectedSize ([int64]$file.Size)
            if (-not (Test-GgufMagic -Path $dest)) {
                Remove-Item -LiteralPath $dest -Force
                throw "The download for $($file.RelativePath) is not a GGUF file. It was deleted. Run the installer again."
            }
            if ($verifyHash) {
                $expectedSha = [string]$file.Sha256
                if ([string]::IsNullOrWhiteSpace($expectedSha)) {
                    Write-Host "No SHA-256 was published for $($file.RelativePath). Size and the GGUF header were checked."
                } else {
                    Write-Host "Checking SHA-256 for $dest"
                    $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $dest).Hash.ToLowerInvariant()
                    if ($actual -ne $expectedSha.ToLowerInvariant()) {
                        throw "SHA-256 mismatch for $dest. Expected $expectedSha, got $actual. Delete the file and run the installer again."
                    }
                    Write-Host 'SHA-256 matches.'
                }
            }
        }
    }
    $installPrefix = $chosenDir.TrimEnd('\') + '\'
    $firstRelative = $firstModel
    if ($firstModel.StartsWith($installPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        $firstRelative = $firstModel.Substring($installPrefix.Length)
    }

    Write-Step 'API key'
    $keyPath = Join-Path $chosenDir 'api-key.txt'
    $generated = $false
    $key = ''
    if (Test-Path -LiteralPath $keyPath) {
        $key = (Read-Utf8File -Path $keyPath).Trim()
        Write-Host "Kept the existing API key at $keyPath"
    } else {
        $fromEnv = [Environment]::GetEnvironmentVariable('QWEN_API_KEY', 'User')
        if (-not [string]::IsNullOrWhiteSpace($fromEnv)) {
            $key = $fromEnv.Trim()
            Write-Host 'Reused the QWEN_API_KEY user environment variable. It was written to api-key.txt.'
        } else {
            $key = New-QwenApiKey
            $generated = $true
            Write-Host 'Generated a new random API key.'
        }
    }
    if ($key.Length -lt 16) {
        throw 'The API key is missing or too short. Delete api-key.txt and run the installer again to generate one.'
    }
    Write-Utf8File -Path $keyPath -Text ($key + "`n")
    Protect-SecretFile -Path $keyPath
    [Environment]::SetEnvironmentVariable('QWEN_API_KEY', $key, 'User')
    $env:QWEN_API_KEY = $key

    Write-Step 'Scripts, catalog, and Codex config'
    Stop-OurCatalog -Root $chosenDir
    foreach ($name in @('Qwen.Common.ps1', 'start-qwen.ps1', 'stop-qwen.ps1', 'qwen-codex.ps1', 'start-catalog.ps1')) {
        $dest = Join-Path $chosenDir $name
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "scripts\$name") -Destination $dest -Force
        Unblock-File -LiteralPath $dest
    }
    $codexRuntime = Join-Path $chosenDir 'codex'
    $catalogRuntime = Join-Path $chosenDir 'catalog'
    New-Item -ItemType Directory -Path $codexRuntime -Force | Out-Null
    New-Item -ItemType Directory -Path $catalogRuntime -Force | Out-Null
    $catalogCopy = Join-Path $catalogRuntime 'catalog-server.py'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'scripts\catalog-server.py') -Destination $catalogCopy -Force
    Unblock-File -LiteralPath $catalogCopy
    $toolConfig = Read-Utf8File -Path (Join-Path $PSScriptRoot 'templates\tool-config.json')
    $toolConfig = [regex]::Replace($toolConfig, '("mode"\s*:\s*)"[^"]*"', ('${1}"' + $toolModeName + '"'))
    Write-Utf8File -Path (Join-Path $catalogRuntime 'tool-config.json') -Text $toolConfig
    $toolDir = Join-Path $chosenDir 'tools'
    New-Item -ItemType Directory -Path $toolDir -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'tools\compact-thread.py') -Destination (Join-Path $toolDir 'compact-thread.py') -Force
    $docsDest = Join-Path $chosenDir 'docs'
    New-Item -ItemType Directory -Path $docsDest -Force | Out-Null
    $docsSource = Join-Path $PSScriptRoot 'docs'
    if (Test-Path -LiteralPath $docsSource) {
        Get-ChildItem -LiteralPath $docsSource -File | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $docsDest $_.Name) -Force
        }
    }
    if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'README.md')) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'README.md') -Destination (Join-Path $chosenDir 'README.md') -Force
    }

    # Tuned runtime profile measured on one RTX 3090 24 GB (Dec 10, 2026): bundled Engram (second model
    # shard), resident loading (--load-mode none --lazy-mode off), embedded MTP at depth 1, -ub 256.
    # Only the 24 GB class (20 to under 32 GB of GPU memory) gets it by default. Every other size keeps
    # the earlier memory-mapped settings; the tuned profile is UNTESTED there.
    $vramGb = $maxMib / 1024.0
    $tuned24 = ($vramGb -ge 20 -and $vramGb -lt 32)
    if ($tuned24) {
        Write-Host 'Tuned 24 GB profile: bundled Engram, loadMode none, lazyMode off, embedded MTP depth 1, ubatch 256.'
    } else {
        Write-Host 'The tuned resident-loading profile was measured only on a 24 GB GPU. This GPU keeps the earlier settings (loadMode mmap, lazyMode on, MTP depth 2, ubatch 512). The tuned profile is UNTESTED here.'
    }

    $settings = [ordered]@{
        version = 2
        installDir = $chosenDir
        modelDir = $modelRoot
        port = $Port
        catalogPort = $CatalogPort
        contextSize = $context
        autoCompactTokenLimit = $compact
        bindHost = $bind
        cpuMoe = $moe
        gpuLayers = $gpuLayerCount
        kvCacheType = $kvType
        maxRamGB = $ramCap
        loadMode = $(if ($tuned24) { 'none' } else { 'mmap' })
        lazyMode = $(if ($tuned24) { 'off' } else { 'on' })
        fit = 'off'
        gpuPowerLimitWatts = $watts
        thinking = $thinkingOn
        mtp = $mtpOn
        mtpDraftMax = $(if ($tuned24) { 1 } else { 2 })
        specType = 'draft-mtp'
        engramRelativePath = ''
        dflashRelativePath = ''
        vision = $false
        mmprojRelativePath = Join-Path $modelRoot 'mmproj-BF16.gguf'
        loraRelativePath = ''
        parallelSlots = $(if ($tuned24) { 2 } else { 1 })
        cacheRamMiB = $(if ($ramGb -ge 63) { 8192 } else { 4096 })
        ctxCheckpoints = 16
        checkpointMinStep = 2048
        slotPromptSimilarity = 0.5
        batchSize = 2048
        ubatchSize = $(if ($tuned24) { 256 } else { 512 })
        toolMode = $toolModeName
        codexApps = $appsOn
        codexPlugins = $appsOn
        logonTasks = $logonOn
        codexAppProvider = $appProviderOn
        sampling = [ordered]@{
            thinking = [ordered]@{ temp = 1.0; topP = 0.95; topK = 20; minP = 0; presencePenalty = 0 }
            noThink = [ordered]@{ temp = 0.7; topP = 0.8; topK = 20; minP = 0; presencePenalty = 1.5 }
        }
        modelAlias = 'qwen4-35b-a3b'
        modelRelativePath = $firstRelative
        llamaCppVersion = $LlamaCppVersion
        cudaVersion = $CudaVersion
        modelRepo = $ModelRepo
        quant = $Quant
        remoteAccess = [bool]$doRemote
        sessionStartDir = $sessionDir
        pythonExe = $python
        psmuxVersion = $PsmuxVersion
    }
    $settingsPath = Join-Path $chosenDir 'qwen.config.json'
    if (Test-Path -LiteralPath $settingsPath) {
        $previous = Read-Utf8File $settingsPath | ConvertFrom-Json
        foreach ($key in @('specType','mtpDraftMax','engramRelativePath','dflashRelativePath','loadMode','lazyMode','fit',
                           'vision','mmprojRelativePath','loraRelativePath','parallelSlots','cacheRamMiB',
                           'ctxCheckpoints','checkpointMinStep','slotPromptSimilarity','batchSize','ubatchSize')) {
            if (!$previous.PSObject.Properties[$key]) { continue }
            if ($key -in @('engramRelativePath','dflashRelativePath','vision','mmprojRelativePath','loraRelativePath')) {
                if (!$previous.PSObject.Properties['modelRelativePath'] -or $previous.modelRelativePath -ne $firstRelative) { continue }
                if ($key -eq 'engramRelativePath' -and !$previous.$key -and
                    $firstModel -like '*-00001-of-00002.gguf' -and
                    !(Test-Path -LiteralPath ($firstModel -replace '-00001-of-00002.gguf$', '-00002-of-00002.gguf'))) { continue }
            }
            $settings[$key] = $previous.$key
        }
        Backup-UserFile $settingsPath
    }
    Write-Utf8File -Path $settingsPath -Text (($settings | ConvertTo-Json -Depth 8) + "`r`n")
    Write-Host "Wrote $(Join-Path $chosenDir 'qwen.config.json'). Edit that file and restart the server to change settings."

    $modelJson = Read-Utf8File -Path (Join-Path $PSScriptRoot 'templates\models.json')
    $modelJson = [regex]::Replace($modelJson, '("context_window"\s*:\s*)\d+', ('${1}' + $context))
    $modelJson = [regex]::Replace($modelJson, '("max_context_window"\s*:\s*)\d+', ('${1}' + $context))
    $modelJson = [regex]::Replace($modelJson, '("auto_compact_token_limit"\s*:\s*)\d+', ('${1}' + $compact))
    $searchFlag = 'false'
    if ($toolModeName -eq 'search') { $searchFlag = 'true' }
    $modelJson = [regex]::Replace($modelJson, '("supports_search_tool"\s*:\s*)(true|false)', ('${1}' + $searchFlag))
    Write-Utf8File -Path (Join-Path $catalogRuntime 'models.json') -Text $modelJson
    Write-Utf8File -Path (Join-Path $codexRuntime 'qwen4-model.json') -Text $modelJson

    $tomlDir = ($chosenDir -replace '\\', '/')
    $appsFlag = 'false'
    if ($appsOn) { $appsFlag = 'true' }
    $proxyBase = "http://127.0.0.1:$CatalogPort/v1"
    $profileToml = Expand-TemplateFile -Path (Join-Path $PSScriptRoot 'templates\qwen-local.config.toml') -Map @{
        '__CATALOG_JSON__' = "$tomlDir/codex/qwen4-model.json"
        '__BASE_URL__' = $proxyBase
        '__CONTEXT__' = "$context"
        '__COMPACT__' = "$compact"
        '__APPS__' = $appsFlag
        '__PLUGINS__' = $appsFlag
        '__EFFORT__' = 'high'
    }
    $codexHome = Join-Path $env:USERPROFILE '.codex'
    if (-not [string]::IsNullOrWhiteSpace($env:CODEX_HOME)) {
        $codexHome = $env:CODEX_HOME
        Write-Host "CODEX_HOME is set. Codex files will be written to $codexHome"
    }
    New-Item -ItemType Directory -Path $codexHome -Force | Out-Null
    $profilePath = Join-Path $codexHome 'qwen-local.config.toml'
    if ((Test-Path -LiteralPath $profilePath) -and ((Read-Utf8File -Path $profilePath) -ne $profileToml)) {
        Backup-UserFile -Path $profilePath
    }
    # Install the coding workflow without replacing roles or skills customized by the user.
    foreach ($relative in @('agents\architect.toml', 'agents\implementer.toml', 'agents\test_oracle.toml',
                           'agents\critic.toml', 'skills\flagship-code\SKILL.md', 'skills\flagship-code\scripts\read_only.py')) {
        $target = Join-Path $codexHome $relative
        if (!(Test-Path -LiteralPath $target)) {
            Write-Utf8File -Path $target -Text (Read-Utf8File (Join-Path $PSScriptRoot "templates\$relative"))
        }
    }
    $agentsFile = Join-Path $codexHome 'AGENTS.md'
    $agentsText = Read-Utf8File $agentsFile
    if (!$agentsText.Contains('<!-- qwen-local-coding:begin -->')) {
        Backup-UserFile $agentsFile
        $rules = Read-Utf8File (Join-Path $PSScriptRoot 'templates\AGENTS.qwen.md')
        Write-Utf8File $agentsFile ($agentsText.TrimEnd() + "`r`n`r`n" + $rules)
    }
    Write-Utf8File -Path $profilePath -Text $profileToml
    Write-Host "Wrote $profilePath"

    $fragment = Expand-TemplateFile -Path (Join-Path $PSScriptRoot 'templates\config.toml.fragment') -Map @{
        '__CATALOG_URL__' = "http://127.0.0.1:$CatalogPort/codex/models"
        '__BASE_URL__' = $proxyBase
    }
    $mainConfig = Join-Path $codexHome 'config.toml'
    if ($appProviderOn) {
        Update-MarkedFile -Path $mainConfig -Block $fragment -CommentOldProvider
    } elseif ((Test-Path -LiteralPath $mainConfig) -and (Read-Utf8File -Path $mainConfig).Contains($script:ManagedBegin)) {
        Backup-UserFile -Path $mainConfig
        $pattern = [regex]::Escape($script:ManagedBegin) + '[\s\S]*?' + [regex]::Escape($script:ManagedEnd) + '\r?\n?'
        $cleared = [regex]::Replace((Read-Utf8File -Path $mainConfig), $pattern, '')
        Write-Utf8File -Path $mainConfig -Text $cleared
        Write-Host 'Removed the qwen-local provider from the Codex app config.'
    }
    $mainText = Read-Utf8File -Path $mainConfig
    if ($mainText -match '(?m)^[ \t]*env_key\b') {
        Write-Host 'WARNING: config.toml still has an uncommented env_key line.' -ForegroundColor Yellow
        Write-Host 'Codex rejects a provider that has env_key and an auth command. Comment that line out.'
    }
    if ($mainText -match '(?m)^[ \t]*model[ \t]*=') {
        Write-Host 'Your default model line in config.toml was left as it is.'
    }

    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if ($logonOn) {
        $startArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$chosenDir\start-qwen.ps1`""
        Register-QwenLogonTask -Name 'Qwen server' -Execute $psExe -Arguments $startArgs -WorkingDirectory $chosenDir
        if (-not [string]::IsNullOrWhiteSpace($python)) {
            $catArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$chosenDir\start-catalog.ps1`""
            Register-QwenLogonTask -Name 'Qwen catalog' -Execute $psExe -Arguments $catArgs -WorkingDirectory $chosenDir
        } else {
            Write-Host 'The catalog logon task was not created because Python is missing. Install Python and run this installer again.'
        }
    } else {
        foreach ($taskName in @('Qwen server', 'Qwen catalog')) {
            $existingTask = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            if ($existingTask) {
                Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
                Write-Host "Removed logon task: $taskName"
            }
        }
    }

    Write-Step 'PowerShell profile'
    $policy = 'Undefined'
    foreach ($item in @(Get-ExecutionPolicy -List)) {
        if ("$($item.Scope)" -eq 'CurrentUser') { $policy = "$($item.ExecutionPolicy)" }
    }
    if (@('RemoteSigned', 'Unrestricted', 'Bypass') -notcontains $policy) {
        Write-Host "Current-user execution policy is $policy. The qwen function lives in your PowerShell profile, which will not load while scripts are blocked."
        $changePolicy = Read-UserYesNo -Prompt 'Set the current-user execution policy to RemoteSigned' -DefaultYes $true
        if ($changePolicy) {
            Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
            $script:State.executionPolicyChanged = $true
            $script:State.previousExecutionPolicy = $policy
            Write-Host 'Current-user execution policy is now RemoteSigned.'
        }
    }

    $psmuxExe = Join-Path $chosenDir 'tools\psmux\psmux.exe'
    $installPsmux = -not $SkipPsmux
    if ($installPsmux) {
        Write-Step 'Installing psmux'
        $psmuxVersionFile = Join-Path (Split-Path -Parent $psmuxExe) 'VERSION.txt'
        $havePsmux = (Test-Path -LiteralPath $psmuxExe) -and (Test-Path -LiteralPath $psmuxVersionFile) -and ((Read-Utf8File -Path $psmuxVersionFile).Trim() -eq $PsmuxVersion)
        if ($havePsmux) {
            Write-Host "psmux $PsmuxVersion is already installed."
        } else {
            $zipName = "psmux-$PsmuxVersion-windows-x64.zip"
            $zipUrl = "https://github.com/psmux/psmux/releases/download/$PsmuxVersion/$zipName"
            $zipPath = Join-Path (Join-Path $chosenDir 'downloads') $zipName
            Invoke-ResumeDownload -Url $zipUrl -Destination $zipPath -ExpectedSize 0
            $expectedHash = $PsmuxSha256
            if (-not $expectedHash -and $PsmuxVersion -eq $script:PsmuxDefaultVersion) {
                $expectedHash = $script:PsmuxDefaultSha
            }
            if ($expectedHash) {
                $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zipPath).Hash.ToLowerInvariant()
                if ($actualHash -ne $expectedHash.ToLowerInvariant()) {
                    throw "psmux zip SHA-256 mismatch. Expected $expectedHash, got $actualHash."
                }
            } else {
                Write-Host "No SHA-256 was checked for psmux $PsmuxVersion. Pass -PsmuxSha256 to check a custom build."
            }
            $psmuxDir = Join-Path $chosenDir 'tools\psmux'
            if (Test-Path -LiteralPath $psmuxDir) {
                Remove-Item -LiteralPath $psmuxDir -Recurse -Force
            }
            Expand-ZipInto -ZipPath $zipPath -Destination $psmuxDir
            if (-not (Test-Path -LiteralPath $psmuxExe)) {
                $nestedPsmux = @(Get-ChildItem -LiteralPath $psmuxDir -Filter 'psmux.exe' -Recurse -ErrorAction SilentlyContinue)
                if ($nestedPsmux.Count -ge 1) {
                    $psmuxExe = $nestedPsmux[0].FullName
                }
            }
            if (-not (Test-Path -LiteralPath $psmuxExe)) {
                throw 'psmux.exe was not in the zip.'
            }
            Write-Utf8File -Path (Join-Path (Split-Path -Parent $psmuxExe) 'VERSION.txt') -Text ($PsmuxVersion + "`r`n")
            Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
        }
        if (Add-UserPathEntry -Entry (Split-Path -Parent $psmuxExe)) {
            $script:State.pathAdded = $true
            Write-Host 'Added the psmux folder to your user PATH. Open a new terminal to see it.'
        }
        $confPath = Join-Path $env:USERPROFILE '.psmux.conf'
        $confLine = (Read-Utf8File -Path (Join-Path $PSScriptRoot 'templates\psmux.conf')).Trim()
        if (-not (Test-Path -LiteralPath $confPath)) {
            Write-Utf8File -Path $confPath -Text ($confLine + "`r`n")
            $script:State.psmuxConfCreated = $true
            Write-Host "Wrote $confPath so panes use Windows PowerShell 5.1, which is what the tested setup used."
        } elseif ((Read-Utf8File -Path $confPath) -match 'default-shell') {
            Write-Host "Left your existing $confPath in place because it already sets default-shell."
        } else {
            Write-Host "Left your existing $confPath in place. Add this line if panes should use Windows PowerShell:"
            Write-Host "  $confLine"
        }
    }

    $profileLines = @(
        $script:ManagedBegin,
        'chcp 65001 > $null',
        '$Env:PYTHONIOENCODING = "utf-8"',
        "function qwen { & '$chosenDir\qwen-codex.ps1' -Path (Get-Location).Path @args }",
        "function qwen-start { & powershell -NoProfile -ExecutionPolicy Bypass -File '$chosenDir\start-qwen.ps1' }",
        "function qwen-stop { & powershell -NoProfile -ExecutionPolicy Bypass -File '$chosenDir\stop-qwen.ps1' }"
    )
    if ($installPsmux -and (Test-Path -LiteralPath $psmuxExe)) {
        $profileLines += @(
            'function tm {',
            "  param([string]`$Name = 'main')",
            "  `$exe = '$psmuxExe'",
            '  if ($env:TMUX -or $env:PSMUX_SESSION) { Write-Host "Already inside a psmux session. Detach first (Ctrl+b, then d) or switch with: psmux switch-client -t $Name"; return }',
            "  & `$exe new-session -A -s `$Name -c '$sessionDir'",
            '}',
            "function tml { & '$psmuxExe' ls }",
            "function tmk { param([Parameter(Mandatory=`$true)][string]`$Name) & '$psmuxExe' kill-session -t `$Name }"
        )
    }
    $profileLines += $script:ManagedEnd
    $profileBlock = ($profileLines -join "`r`n") + "`r`n"
    $profileTargets = @(
        (Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
        (Join-Path $env:USERPROFILE 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1')
    )
    $writtenProfiles = @()
    foreach ($profileTarget in $profileTargets) {
        Update-MarkedFile -Path $profileTarget -Block $profileBlock
        $writtenProfiles += $profileTarget
    }
    $script:State.profiles = @($writtenProfiles)

    if (-not $NoShortcuts) {
        $desktop = [Environment]::GetFolderPath('Desktop')
        $shell = New-Object -ComObject WScript.Shell
        $shortcutSpecs = @(
            @{ Name = 'Start Qwen.lnk'; Arguments = "-NoExit -ExecutionPolicy Bypass -File `"$chosenDir\start-qwen.ps1`"" },
            @{ Name = 'Stop Qwen.lnk'; Arguments = "-NoExit -ExecutionPolicy Bypass -File `"$chosenDir\stop-qwen.ps1`"" },
            @{ Name = 'Qwen Codex.lnk'; Arguments = "-NoExit -ExecutionPolicy Bypass -File `"$chosenDir\qwen-codex.ps1`"" }
        )
        $made = @()
        foreach ($spec in $shortcutSpecs) {
            $linkPath = Join-Path $desktop $spec.Name
            $link = $shell.CreateShortcut($linkPath)
            $link.TargetPath = $psExe
            $link.Arguments = $spec.Arguments
            $link.WorkingDirectory = $env:USERPROFILE
            $link.Save()
            $made += $linkPath
        }
        $urlPath = Join-Path $desktop 'Qwen Chat.url'
        Write-Utf8File -Path $urlPath -Text ("[InternetShortcut]`r`nURL=http://127.0.0.1:$Port/`r`n")
        $made += $urlPath
        $script:State.shortcuts = @($made)
        Write-Host 'Desktop shortcuts: Start Qwen, Stop Qwen, Qwen Codex, Qwen Chat.'
    }

    if ($watts -gt 0) {
        Write-Step 'GPU power cap'
        Set-GpuPowerCap -Watts $watts -NvidiaSmi $gpu.NvidiaSmi
    }
    if ($doRemote) {
        Write-Step 'Remote access'
        Install-OpenSshForTailscale -PublicKeyPath $keyToInstall
        Set-QwenTailscaleFirewall -ListenPort $Port
        Write-Host 'Tailscale itself is not installed by this script. Log in on the PC, the Mac, and the phone, then follow docs\tailscale.md.'
    }

    Save-InstallState -Path (Join-Path $chosenDir 'qwen.install-state.json')

    $shouldStart = $StartServer
    if (-not $shouldStart -and -not $NonInteractive) {
        $shouldStart = Read-UserYesNo -Prompt 'Load the model now to check that the server starts? The tested PC took about 40 seconds' -DefaultYes $true
    }
    if ($shouldStart) {
        Write-Step 'Starting the server once to check it'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $chosenDir 'start-qwen.ps1')
        if ($LASTEXITCODE -ne 0) { throw 'The model launcher failed. See the error above.' }
        $up = $false
        for ($i = 0; $i -lt 60 -and -not $up; $i++) {
            Start-Sleep -Seconds 3
            try {
                $health = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 2
                if ($null -ne $health -and "$($health.status)" -eq 'ok') { $up = $true }
            } catch {
                $up = $false
            }
            if (-not $up -and (($i % 5) -eq 4)) {
                Write-Host ("Still loading... {0}s" -f (($i + 1) * 3))
            }
        }
        if (-not $up) {
            $log = Join-Path $chosenDir 'logs\llama-server.log'
            Write-Host "The server did not become healthy. See $log" -ForegroundColor Red
            if (Test-Path -LiteralPath $log) {
                Get-Content -LiteralPath $log -Tail 40 | ForEach-Object { Write-Host $_ }
            }
            throw 'The install files are in place, but the server did not pass its health check.'
        }
        Write-Host "Server is up: http://127.0.0.1:$Port/v1" -ForegroundColor Green
        if (-not [string]::IsNullOrWhiteSpace($python)) {
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $chosenDir 'start-catalog.ps1')
            if ($LASTEXITCODE -ne 0) { throw 'The catalog launcher failed. See the error above.' }
        }
    }

    Write-Step 'Done'
    Write-Host "Files: $chosenDir"
    Write-Host "API key file: $keyPath"
    Write-Host 'The key is also in the user environment variable QWEN_API_KEY.'
    Write-Host 'Codex reads it with an auth command. There is no env_key on Windows, so the CLI and the desktop app do not conflict.'
    if ($generated -or $ShowKey) {
        Write-Host ''
        Write-Host 'API key (shown so you can copy it to the Mac and the iPhone):' -ForegroundColor Yellow
        Write-Host $key
        Write-Host 'Treat it like a password. The server requires it on every request.'
    } else {
        Write-Host 'The existing key was not printed. Run install.ps1 -ShowKey to print it.'
    }
    Write-Host ''
    Write-Host 'Open a new PowerShell window and type:  qwen'
    Write-Host 'Stop the server with:  qwen-stop'
    if ($logonOn) {
        Write-Host 'The server and the catalog proxy are scheduled to start when you sign in to Windows.'
    }
    Write-Host "Codex on this PC uses http://127.0.0.1:$CatalogPort/v1 (the proxy). A Mac or phone that opens port $Port talks to llama-server directly and skips the proxy."
    Write-Host 'Quit the Codex desktop app and open it again after this install so it reads the new provider.'
    Write-Host 'Next, if you want the Mac or the iPhone: docs\tailscale.md in this repo (a copy is also under the install folder).'
    Write-Host 'The Mac setup script is mac\install.sh. It stores the key in the macOS Keychain.'
}

try {
    Invoke-Main
    exit 0
} catch {
    Write-Host ''
    Write-Host 'The installer stopped.' -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    if ($_.ScriptStackTrace) {
        Write-Host $_.ScriptStackTrace
    }
    exit 1
}
