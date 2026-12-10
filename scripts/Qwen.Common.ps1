# Shared helpers for the Qwen runtime scripts.
# Dot-source this file. It does not set strict mode; the caller does.

function Get-QwenConfig {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InstallDir
    )
    $path = Join-Path $InstallDir 'qwen.config.json'
    if (-not (Test-Path -LiteralPath $path)) {
        $legacy = Join-Path $InstallDir 'qwen.settings.json'
        if (Test-Path -LiteralPath $legacy) { $path = $legacy } else { return $null }
    }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $raw = [System.IO.File]::ReadAllText($path, $utf8)
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $null
    }
    return ($raw | ConvertFrom-Json)
}

function Get-QwenCodingProfile {
    param(
        [System.Collections.IDictionary]$Settings,
        $Previous,
        [int]$GpuMiB,
        [double]$AvailableRamGB,
        [double]$SystemRamGB
    )
    # The measured bundled IQ4 Engram run peaked at 16.53 GiB of process RAM.
    # Round up to 18 GiB for the estimate and leave room for desktop GPU use.
    $resident = $null -eq $Previous -and
        $Settings.modelRepo -eq 'unsloth/Qwen4-35B-A3B-GGUF' -and $Settings.quant -eq 'UD-IQ4_XS' -and
        $GpuMiB -ge (23.2 * 1024) -and $GpuMiB -lt 32768 -and $AvailableRamGB -ge 18 -and
        ($Settings.maxRamGB -eq 0 -or $Settings.maxRamGB -ge 18)

    $profileSettings = [ordered]@{
        loadMode = $(if ($resident) { 'none' } else { 'mmap' })
        lazyMode = $(if ($resident) { 'off' } else { 'on' })
        fit = 'off'
        mtpDraftMax = $(if ($resident) { 1 } else { 2 })
        specType = 'draft-mtp'
        engramRelativePath = ''
        dflashRelativePath = ''
        vision = $false
        mmprojRelativePath = Join-Path $Settings.modelDir 'mmproj-BF16.gguf'
        loraRelativePath = ''
        parallelSlots = $(if ($resident) { 2 } else { 1 })
        cacheRamMiB = $(if ($SystemRamGB -ge 63) { 8192 } else { 4096 })
        ctxCheckpoints = 16
        checkpointMinStep = 2048
        slotPromptSimilarity = 0.5
        batchSize = 2048
        ubatchSize = $(if ($resident) { 256 } else { 512 })
    }
    if ($null -ne $Previous) {
        $sameModel = $Previous.PSObject.Properties['modelRelativePath'] -and
            $Previous.modelRelativePath -eq $Settings.modelRelativePath
        foreach ($key in @($profileSettings.Keys)) {
            if (!$Previous.PSObject.Properties[$key] -or $null -eq $Previous.$key) { continue }
            if (!$sameModel -and $key -in @('specType','engramRelativePath','dflashRelativePath','vision','mmprojRelativePath','loraRelativePath')) { continue }
            $profileSettings[$key] = $Previous.$key
        }
    }
    return $profileSettings
}

function Get-QwenSetting {
    param(
        $Settings,
        [Parameter(Mandatory = $true)]
        [string]$Name,
        $Default
    )
    if ($null -eq $Settings) {
        return $Default
    }
    $prop = $Settings.PSObject.Properties[$Name]
    if ($null -eq $prop -or $null -eq $prop.Value -or "$($prop.Value)" -eq '') {
        return $Default
    }
    return $prop.Value
}

function Get-QwenSettingPath {
    param(
        $Settings,
        [Parameter(Mandatory = $true)]
        [string]$Path,
        $Default
    )
    $current = $Settings
    foreach ($part in $Path.Split('.')) {
        if ($null -eq $current) { return $Default }
        $prop = $current.PSObject.Properties[$part]
        if ($null -eq $prop -or $null -eq $prop.Value) { return $Default }
        $current = $prop.Value
    }
    if ("$current" -eq '') { return $Default }
    return $current
}

function Get-QwenLlamaProcess {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ServerPath
    )
    $found = @()
    $procs = @(Get-Process -Name 'llama-server' -ErrorAction SilentlyContinue)
    foreach ($proc in $procs) {
        $path = $null
        try {
            $path = $proc.Path
        } catch {
            $path = $null
        }
        if ($path -and ($path -eq $ServerPath)) {
            $found += $proc
        }
    }
    return $found
}
