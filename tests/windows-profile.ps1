# Exercise the same profile selection and settings merge used by the Windows installer.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '..\scripts\Qwen.Common.ps1')

$settings = @{
    modelRepo = 'unsloth/Qwen4-35B-A3B-GGUF'
    quant = 'UD-IQ4_XS'
    modelDir = $PSScriptRoot
    modelRelativePath = 'models\current.gguf'
    maxRamGB = 0
}

function Assert-Profile {
    param($ActualSettings, $Load, $Lazy, $Depth, $Slots, $Microbatch)
    $actual = "$($ActualSettings.loadMode),$($ActualSettings.lazyMode),$($ActualSettings.mtpDraftMax),$($ActualSettings.parallelSlots),$($ActualSettings.ubatchSize)"
    $expected = "$Load,$Lazy,$Depth,$Slots,$Microbatch"
    if ($actual -ne $expected) { throw "Expected $expected, got $actual" }
}

$hardware = @{ GpuMiB = 24576; AvailableRamGB = 18; SystemRamGB = 32 }
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'none' 'off' 1 2 256
$settings.maxRamGB = 18
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'none' 'off' 1 2 256
$settings.maxRamGB = 8
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'mmap' 'on' 2 1 512
$settings.maxRamGB = 0
$hardware.AvailableRamGB = 12
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'mmap' 'on' 2 1 512
$hardware.AvailableRamGB = 20
$hardware.GpuMiB = 20480
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'mmap' 'on' 2 1 512
$hardware.GpuMiB = 32768
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'mmap' 'on' 2 1 512
$hardware.GpuMiB = 24576
$settings.quant = 'Q8_0'
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'mmap' 'on' 2 1 512
$settings.quant = 'UD-IQ4_XS'
$settings.modelRepo = 'other/model'
Assert-Profile (Get-QwenCodingProfile -Settings $settings @hardware) 'mmap' 'on' 2 1 512
$settings.modelRepo = 'unsloth/Qwen4-35B-A3B-GGUF'

$legacy = [pscustomobject]@{ modelRelativePath = $settings.modelRelativePath; mtpDraftMax = 2 }
Assert-Profile (Get-QwenCodingProfile -Settings $settings -Previous $legacy @hardware) 'mmap' 'on' 2 1 512
$custom = [pscustomobject]@{ modelRelativePath = $settings.modelRelativePath; loadMode = 'none'; lazyMode = 'off'; mtpDraftMax = 3; loraRelativePath = 'adapter.gguf'; cacheRamMiB = 0 }
$profileSettings = Get-QwenCodingProfile -Settings $settings -Previous $custom @hardware
Assert-Profile $profileSettings 'none' 'off' 3 1 512
if ($profileSettings.loraRelativePath -ne 'adapter.gguf' -or $profileSettings.cacheRamMiB -ne 0) { throw 'Saved overrides lost.' }
$custom.modelRelativePath = 'models\old.gguf'
if ((Get-QwenCodingProfile -Settings $settings -Previous $custom @hardware).loraRelativePath) { throw 'Adapter from another model was carried over.' }
Write-Output 'Windows profile selection and reinstall checks passed.'
