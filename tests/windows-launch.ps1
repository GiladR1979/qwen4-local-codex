# Run with Windows PowerShell 5.1. Exercise the hidden launcher with a tiny
# argument recorder in place of llama-server; no driver or weights required.
$ErrorActionPreference = 'Stop'
$install = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('Qwen launch test ' + [guid]::NewGuid())
try {
    $llama = New-Item -ItemType Directory -Path (Join-Path $install 'llama.cpp') -Force
    $exe = Join-Path $llama.FullName 'llama-server.exe'
    Add-Type -OutputAssembly $exe -OutputType ConsoleApplication -TypeDefinition @'
using System;
class Program {
    static void Main(string[] args) { foreach (string arg in args) Console.WriteLine(arg); }
}
'@
    $model = Join-Path $install 'local model-00001-of-00002.gguf'
    $engram = Join-Path $install 'separate engram.gguf_file'
    $draft = Join-Path $install 'draft.gguf'
    $projector = Join-Path $install 'vision.gguf'
    $adapter = Join-Path $install 'adapter.gguf'
    foreach ($asset in $engram, $draft, $projector, $adapter) {
        Set-Content -LiteralPath $asset -Value 'GGUF'
    }
    $keyFile = Join-Path $install 'api-key.txt'
    Set-Content -LiteralPath $model -Value 'GGUF'
    Set-Content -LiteralPath $keyFile -Value 'test-only'
    @{
        modelRelativePath = $model
        engramRelativePath = (Split-Path -Leaf $engram)
        specType = 'draft-dflash2'
        dflashRelativePath = $draft
        vision = $true
        mmprojRelativePath = $projector
        loraRelativePath = $adapter
        cacheRamMiB = 0
        maxRamGB = 0
        loadMode = 'none'
        lazyMode = 'off'
        fit = 'off'
        parallelSlots = 2
        cpuMoe = 8
        sampling = @{ thinking = @{ presencePenalty = 1 } }
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $install 'qwen.config.json')
    foreach ($script in 'start-qwen.ps1', 'Qwen.Common.ps1') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "..\scripts\$script") -Destination $install
    }
    & (Join-Path $install 'start-qwen.ps1')
    $log = Join-Path $install 'logs\llama-server.out.log'
    $deadline = (Get-Date).AddSeconds(10)
    do {
        Start-Sleep -Milliseconds 100
        [string[]]$received = @(Get-Content -LiteralPath $log)
    } until ($received -contains '--presence-penalty' -or (Get-Date) -ge $deadline)
    foreach ($entry in @{
        '-m' = $model
        '--api-key-file' = $keyFile
        '--ple' = $engram
        '-md' = $draft
        '--spec-type' = 'draft-dflash2'
        '--load-mode' = 'none'
        '--lazy-mode' = 'off'
        '--fit' = 'off'
        '--mmproj' = $projector
        '--lora' = $adapter
        '-np' = '2'
        '--cache-ram' = '0'
        '--n-cpu-moe' = '8'
        '--presence-penalty' = '1'
    }.GetEnumerator()) {
        $index = [array]::IndexOf($received, $entry.Key)
        $actual = if ($index -ge 0 -and $index + 1 -lt $received.Count) { $received[$index + 1] } else { '' }
        $same = $actual -eq $entry.Value
        if (-not $same -and (Test-Path -LiteralPath $actual) -and (Test-Path -LiteralPath $entry.Value)) {
            $same = (Get-Item -LiteralPath $actual).FullName -eq (Get-Item -LiteralPath $entry.Value).FullName
        }
        if ($index -lt 0 -or -not $same) {
            throw "Unexpected launcher argument for $($entry.Key): $($received -join ', ')"
        }
    }
} finally {
    if (Test-Path -LiteralPath $install) { Remove-Item -LiteralPath $install -Recurse -Force }
}
