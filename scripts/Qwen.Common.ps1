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
