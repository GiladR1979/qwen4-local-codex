# Adjust the server settings

The recorded tests used Windows 11, an RTX 3090 with 24 GB of GPU memory, and 32 GB of system RAM. The model was `UD-IQ4_XS` with llama.cpp `b13098` and CUDA 12.4.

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

The installer updates the server settings, the CLI profile, and both copies of the model catalog. The measured auto-compact limit was 110,000 tokens with a context length of 131,072. Other limits are estimates.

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
| `mtp` | Enables MTP speculative decoding when true. |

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

The tested server uses flash attention, a `q8_0` KV cache, memory mapping, and lazy loading. MTP uses two draft tokens. The recorded draft acceptance was approximately 0.65.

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
