# Adjust the server settings

The recorded tests used Windows 11, an RTX 3090 with 24 GB of GPU memory, and 32 GB of system RAM. The model was `UD-IQ4_XS` with llama.cpp `b13098` and CUDA 12.4.

## Tuned 24 GB profile (December 10, 2026)

A benchmark on one RTX 3090 24 GB with llama.cpp `b13145` compared several loading and speculative-decoding settings.
The winner keeps the Engram that is bundled in the second model shard (IQ4_NL), loads it into RAM instead of
memory-mapping it, and uses the embedded MTP head with one draft token and a 256-token microbatch:

```text
--load-mode none --lazy-mode off --fit off --spec-type draft-mtp --spec-draft-n-max 1 -ub 256
```

| Measured on the RTX 3090 24 GB | Before (external Q8 Engram, DFlash2 draft) | Tuned |
| --- | ---: | ---: |
| Single-stream decode, median of 6 | 91.32 tok/s | 110.83 tok/s (+21.4%) |
| Two-stream aggregate, median of 6 pairs | 123.66 tok/s | 146.34 tok/s (+18.3%) |
| Warm second-turn time to first token | 359 ms | 236 ms (-34.2%) |
| Cold time to first token, 130,585-token prompt | 72.8 s | 97.0 s |
| Retrieval codes found in that prompt | 3/3 | 3/3 |
| Peak GPU memory, including the desktop | 23,462 MiB | 23,387 MiB |

The tradeoff is a slower first read of a very large cold prompt. Interactive coding and warm turns are faster.
Retrieval still found all three codes. Broader coding-quality differences between Engram quantizations were not measured.

### Settings in qwen.config.json

| Key | Tuned 24 GB value | llama-server flag | Meaning |
| --- | --- | --- | --- |
| `engramRelativePath` | `""` (empty) | none | Empty uses the Engram bundled in the second model shard (IQ4_NL for `UD-IQ4_XS`). A path to a separate Engram file (for example a Q8_0 or Q5_1 `engram/*.gguf_file`) loads that file with `--ple` instead. The separate Q8_0 Engram is 20.27 GiB and did not fit in RAM at preflight on the 32 GB test PC. |
| `loadMode` | `"none"` | `--load-mode none` | `none` reads the model into memory instead of memory-mapping it. `mmap` (the earlier setting) maps the file and lets Windows page it. |
| `lazyMode` | `"off"` | `--lazy-mode off` | `off` loads lazily-read tensors such as the Engram up front. `on` reads them on demand. |
| `fit` | `"off"` | `--fit off` | Keeps llama.cpp from changing unset arguments to fit device memory. |
| `specType` | `"draft-mtp"` | `--spec-type draft-mtp` | Uses the embedded MTP head. `draft-dflash2` uses a separate DFlash2 draft file from `dflashRelativePath`. |
| `mtpDraftMax` | `1` | `--spec-draft-n-max 1` | Maximum draft tokens for embedded MTP. |
| `ubatchSize` | `256` | `-ub 256` | Physical microbatch size. 512 was the earlier setting. |
| `maxRamGB` | unchanged (repo default 8) | Windows working-set limit | Not part of the tuned profile. See the RAM tradeoff below. |

Other keys added for the coding profile: `parallelSlots` (the tuned run used 2 slots with one shared
131,072-token KV pool), `cacheRamMiB`, `ctxCheckpoints`, `checkpointMinStep`, `slotPromptSimilarity`,
`batchSize`, `vision`, `mmprojRelativePath`, `loraRelativePath` and `dflashRelativePath`.

### Which GPUs get the tuned profile

| GPU memory | Default loading and draft settings | Test status |
| --- | --- | --- |
| 24 GB class (20 GB to under 32 GB) | `loadMode` none, `lazyMode` off, `fit` off, `specType` draft-mtp, `mtpDraftMax` 1, `ubatchSize` 256, bundled Engram | Measured on one RTX 3090 24 GB |
| 16 GB | `loadMode` mmap, `lazyMode` on, `specType` draft-mtp, `mtpDraftMax` 2, `ubatchSize` 512 | Tuned profile UNTESTED |
| 12 GB | same as 16 GB | Tuned profile UNTESTED |
| 8 GB | same as 16 GB | Tuned profile UNTESTED |
| 32 GB or more | same as 16 GB | Tuned profile UNTESTED |

The installer picks these defaults from the detected GPU memory. If `qwen.config.json` already has these keys,
the installer keeps your values.

### RAM tradeoff

Resident loading (`loadMode` none, `lazyMode` off) keeps the bundled Engram in system RAM. In the benchmark the
server's peak working set was about 16.5 GiB without a RAM cap. The Windows working-set cap (`maxRamGB`) limits how
much physical RAM the server may hold. The repo default stays 8 GB. With an 8 GB cap, Windows can move mapped
model pages out of RAM, so part of the resident-loading speed gain can be lost. This combination (tuned profile plus
an 8 GB cap) was not benchmarked. If you want the full tuned speed and have spare RAM, set `maxRamGB` to 0. If you
need RAM for other programs, keep 8.

To change these settings: stop the server with `qwen-stop`, edit `qwen.config.json`, then start it with `qwen-start`.

## Select initial values

| GPU memory | Context length in tokens | MoE layers on the CPU | Test status |
| --- | ---: | ---: | --- |
| 24 GB | 131072 | 0 | Measured on one RTX 3090 |
| 16 GB | 65536 | 24 | Estimate |
| 12 GB | 65536 | 41 | Estimate |
| 8 GB | 32768 | 41 | Estimate |

The smaller configurations can still exceed the available memory. CPU offload also requires system RAM. The installer detects the hardware and shows suggested settings before it downloads the model.

## Change the context length

1. Close active Qwen sessions.
2. In PowerShell, run `qwen-stop`.
3. Open Windows PowerShell as an administrator.
4. Go to the source folder that contains `install.ps1`.
5. Run the installer with the required context length. This example uses 65,536 tokens.

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1 -ContextSize 65536
   ```

6. Select the same installation and model folders as before.
7. Check the suggested settings before you accept them.
8. Complete the [installation check](windows.md#check-the-installation).
9. If you use the Mac CLI, run the Mac installer again with the same `--context` value.

The installer updates the server settings, the CLI profile, and both copies of the model catalog. The coding profile compacts at 96,000 tokens for a 131,072-token window and at 49,000 for a 65,536-token window.

## Change CPU offload or the RAM limit

1. Close active Qwen sessions.
2. Run `qwen-stop`.
3. Open `C:\Qwen\qwen.config.json` in a text editor. Use your installation folder if it differs.
4. Set the required value in the table below.
5. Save the file.
6. Run `qwen-start`.
7. Check the [server status](windows.md#check-the-installation).

| Setting | Function |
| --- | --- |
| `cpuMoe` | Number of MoE layers to place on the CPU. Measured settings include 0, 8, 16, and 24. |
| `gpuLayers` | Number of layers for the GPU. The tested setting is 99. |
| `maxRamGB` | Maximum physical working set for the hidden server process, in GB. Use 0 to disable this limit. |
| `thinking` | Selects the thinking sampler when true. |
| `mtp` | Enables the configured speculative decoding mode when true. |

On the test PC, an 8 GB working-set limit reduced the working set from approximately 20 GB. Generation speed decreased from approximately 122 to 110 tokens per second. This setting limits resident RAM.

## Model placement and performance

Keep `-ot per_layer_token_embd=CPU` for the tested model. The second shard contains the engram tensor (approximately 11.5 GB). Even with zero MoE layers on the CPU, this tensor uses system memory.

| Setup | Output tokens/s | Prompt tokens/s | GPU memory released |
| --- | ---: | ---: | ---: |
| Zero MoE layers on CPU | 121.8 | ~3,400 | Baseline |
| 8 MoE layers on CPU | 70.9 | ~710 | 3.3 GB |
| 16 MoE layers on CPU | 50.3 | ~410 | 6.6 GB |
| 24 MoE layers on CPU | 38.3 | ~270 | 9.9 GB |
| All 41 layers on CPU | 24.7 | ~143 | 17.1 GB |
| 65536 context, zero MoE layers on CPU | 125.5 | ~3,400 | 1.4 GB |

The first five rows use a context length of 131072. The last CPU measurement records all 41 layers. The test record does not give the exact command for that row.

These earlier measurements used flash attention, a `q8_0` KV cache, memory mapping, and lazy loading, with two MTP draft tokens. The tuned 24 GB profile above replaces memory mapping and lazy loading with resident loading and uses one MTP draft token. The recorded draft acceptance was approximately 0.65.

## Set a GPU power limit

1. Check the supported power range with `nvidia-smi -q -d POWER`.
2. Run the Windows installer with `-GpuPowerLimitWatts` and a value in that range.
3. After installation, check the power limit with the same NVIDIA command.

The installer can create a startup task named `Qwen GPU power limit`. On the test RTX 3090, 200 W gave approximately 99 output tokens per second. The supported range on that card was 100 to 350 W.

## Test a setting for one run

1. Stop the server with `qwen-stop`.
2. Start the server in the foreground with the test settings.

   ```powershell
   powershell -ExecutionPolicy Bypass -File C:\Qwen\start-qwen.ps1 -Foreground -Ctx 65536 -CpuMoe 0
   ```

3. Read the server output in the PowerShell window.
4. Press **Ctrl+C** to stop the test server.

Foreground mode does not apply the working-set limit. The default thinking sampler uses temperature 1.0, top-p 0.95, top-k 20, and min-p 0. Add `-NoThink` for temperature 0.7, top-p 0.8, top-k 20, min-p 0, and presence penalty 1.5.
