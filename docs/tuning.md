# Tuning

All numbers below were measured on one Windows 11 PC with an RTX 3090 24 GB and 32 GB of RAM, llama.cpp `b13098`, the CUDA 12.4 build, and Unsloth `UD-IQ4_XS`. They are not a promise for another card.

The server flags live in `scripts/start-qwen.ps1`. The installer copies that file into the install folder. Re-running `install.ps1` is the way to change context and CPU offload without the Codex profile, the catalog, and the server drifting apart.

## What "all on the GPU" includes

The tested command still keeps `per_layer_token_embd` on the CPU:

```text
-ot per_layer_token_embd=CPU
```

On the current Hugging Face copy of this quant, that tensor is the second shard, about 11.5 GB. It is the engram table. The first shard is the one `-m` points at. llama.cpp loads the rest from the same folder. KV cache is `q8_0`. Flash attention is on. The loader is `mmap` plus lazy mode. MTP speculative decoding is on (`--spec-type draft-mtp`, `--spec-draft-n-max 2`). The tested notes recorded MTP draft acceptance of about 0.65. They did not publish a with-versus-without speed for MTP, so this page does not invent one.

Leave the engram line in place. Removing it was not tested. The 24 GB card fit the model with that line.

## Benchmarks at 131k context

| Setup | Output tok/s | Prompt tok/s | VRAM freed |
| --- | --- | --- | --- |
| All on GPU | 121.8 | ~3,400 | - |
| `--n-cpu-moe 8` | 70.9 | ~710 | 3.3 GB |
| `--n-cpu-moe 16` | 50.3 | ~410 | 6.6 GB |
| `--n-cpu-moe 24` | 38.3 | ~270 | 9.9 GB |
| all 41 layers on CPU | 24.7 | ~143 | 17.1 GB |
| 64k context, all on GPU | 125.5 | ~3,400 | 1.4 GB |

Prompt speeds were written as approximate in the tested notes.

## One settings file

The installer writes `qwen.config.json` in the install folder. `start-qwen.ps1`, `qwen-codex.ps1`, `start-catalog.ps1`, and the proxy read it. For server settings such as CPU offload, sampling, and the RAM cap, edit the JSON and run `qwen-stop` followed by `qwen-start`. For context or port changes, stop the server and rerun the installer with the desired values so it regenerates the Codex profile and catalogs as well. The proxy re-reads `toolMode` when the file changes. A new listen port needs the proxy process restarted. Quit the Codex desktop app and open it again after a provider or tool-mode change. The app reads its config at startup.

Command-line parameters on `start-qwen.ps1` override the file for that run. Installer parameters override the suggestion when you pass them.

`0` for `maxRamGB` or `gpuPowerLimitWatts` means off. The power limit is off unless you set one. The installer checks the number against `nvidia-smi -q -d POWER` before it creates the task.

## Example configs by VRAM

Only the 24 GB row was measured, on one RTX 3090. The other rows use the VRAM that row freed on that 3090. They were not run on a 16 GB, 12 GB, or 8 GB card. They can still fail to load.

| VRAM | Context | `--n-cpu-moe` | What this is based on |
| --- | --- | --- | --- |
| 24 GB | 131072 | 0 | Measured. About 121.8 tok/s, engram on CPU, q8 KV cache. |
| 16 GB | 65536 | 24 | UNTESTED. 24 MoE layers freed about 9.9 GB at 131k. 64k context freed about 1.4 GB in a separate test. |
| 12 GB | 65536 | 41 | UNTESTED. All 41 MoE layers on the CPU freed about 17.1 GB at 131k (about 24.7 tok/s on the 3090). |
| 8 GB | 32768 | 41 | UNTESTED. Same offload as the 12 GB row, with a shorter context that was not measured. It may still not fit. |

`-ngl` stays 99 in these rows. Moving whole layers with `-ngl` was not given its own benchmark. `--n-cpu-moe` is the offload that was measured. KV cache `q8_0` is the tested type. `q4_0` or `f16` are accepted by the config and were not measured.

On a 32 GB PC the measured RAM cap is 8 GB (working set about 20 GB down to 8 GB, generation about 122 tok/s down to about 110). The installer suggests a quarter of system RAM, at most 8 GB, and 0 when RAM is under 16 GB. Anything other than 8 GB on that 32 GB PC is untested. The cap is physical RAM only. It does not limit commit. There is no commit cap, because refusing CUDA allocations or the mapped model file can stop the server.

## Context: 131072 or 65536

131072 is the default. It is what the Codex profile used. 65536 is a bit faster and freed about 1.4 GB on that GPU.

`install.ps1` asks for the length and writes it to:

- `qwen.config.json` (`contextSize`), which `start-qwen.ps1` passes as `-c`
- the CLI profile `model_context_window` and `model_auto_compact_token_limit`
- `codex\qwen4-model.json` and `catalog\models.json` (`context_window`, `max_context_window`, `auto_compact_token_limit`)

At 131072 the compact limit is 110000. That pair was tested. For any other length the installer uses the same gap (21072 tokens). That formula was not measured on its own. A mismatch here is how a chat overflows the server while Codex still thinks there is room.

64k means `-c 65536`.

After a change, stop and start the server. A server that is already running keeps the old length until you do.

```powershell
qwen-stop
qwen-start
```

## CPU offload

`--n-cpu-moe N` moves N MoE layers to system RAM. `0` was the fast setup. One run, without editing settings:

```powershell
powershell -ExecutionPolicy Bypass -File C:\Qwen\start-qwen.ps1 -CpuMoe 8
```

Stop the server first if it is already up. To make the logon task use the new value, edit `cpuMoe` in `qwen.config.json` and restart.

The "all 41 layers" row is the tested result for putting every MoE layer on the CPU. The notes name 41 layers and the script's flag is `--n-cpu-moe`. They do not spell the integer on that one row. Passing `41` is the reading that matches the sentence. It was not re-checked while writing this repo.

CPU offload needs system RAM. The tested PC had 32 GB. The engram file is memory-mapped on top of that.

## Power cap

The installer does not change the power limit unless you set one. It reads the card's minimum and maximum from `nvidia-smi -q -d POWER` and refuses a number outside that range.

On the tested 3090 the stock limit is 350 W and the minimum is 100 W. `nvidia-smi -pl 200` dropped live generation from about 121 tok/s to about 99. The scheduled task on that PC was later 150 W and is now 250 W. 150 W and 250 W were not given their own tok/s numbers.

The installer creates `Qwen GPU power limit` when you set a wattage. A reference export of the tested task, named `GPU power limit` at 250 W, is in `templates/scheduled-tasks/GPU-power-limit.xml`.

GDDR6X on that card still heats up at a low core power, and the fans still spin. A quiet core temperature does not mean the memory is cool.

Other cards have other minimums and maximums. If `nvidia-smi -pl` rejects the number, no startup task is created.

## Sampling

Thinking mode (the default) uses temperature 1.0, top-p 0.95, top-k 20, min-p 0. Non-thinking mode is `start-qwen.ps1 -NoThink`: `--reasoning off`, temperature 0.7, top-p 0.8, top-k 20, min-p 0, presence penalty 1.5. Those are the tested flags. The Codex profile does not switch them. They are server-side.

## One-shot server, for a test

```powershell
powershell -ExecutionPolicy Bypass -File C:\Qwen\start-qwen.ps1 -Foreground -Ctx 65536 -CpuMoe 0
```

`-Foreground` keeps the log in the window. Ctrl+C stops it.
