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

## Context: 131072 or 65536

131072 is the default. It is what the Codex profile used. 65536 is a bit faster and freed about 1.4 GB on that GPU.

`install.ps1` asks for the length and writes it to:

- `qwen.settings.json` (`contextSize`), which `start-qwen.ps1` passes as `-c`
- the CLI profile `model_context_window` and `model_auto_compact_token_limit`
- `codex\models.json` (`context_window`, `max_context_window`, `auto_compact_token_limit`)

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

Stop the server first if it is already up. To make the logon task use the new value, run `install.ps1` again or edit `cpuMoe` in `qwen.settings.json` and restart.

The "all 41 layers" row is the tested result for putting every MoE layer on the CPU. The notes name 41 layers and the script's flag is `--n-cpu-moe`. They do not spell the integer on that one row. Passing `41` is the reading that matches the sentence. It was not re-checked while writing this repo.

CPU offload needs system RAM. The tested PC had 32 GB. The engram file is memory-mapped on top of that.

## Power cap

On the tested 3090:

- stock limit 350 W
- minimum 100 W
- `nvidia-smi -pl 200` dropped live generation from about 121 tok/s to about 99 tok/s

The cap needs Administrator. It resets at reboot unless a SYSTEM task runs it at startup. The installer creates `Qwen GPU power limit` when you enter a watt number. The tested notes named that task `GPU power limit`.

GDDR6X on that card still heats up at a low core power, and the fans still spin. A quiet core temperature does not mean the memory is cool.

Other cards have other minimums and maximums. If `nvidia-smi -pl` rejects the number, no startup task is created.

## Sampling

Thinking mode (the default) uses temperature 1.0, top-p 0.95, top-k 20, min-p 0. Non-thinking mode is `start-qwen.ps1 -NoThink`: `--reasoning off`, temperature 0.7, top-p 0.8, top-k 20, min-p 0, presence penalty 1.5. Those are the tested flags. The Codex profile does not switch them. They are server-side.

## One-shot server, for a test

```powershell
powershell -ExecutionPolicy Bypass -File C:\Qwen\start-qwen.ps1 -Foreground -Ctx 65536 -CpuMoe 0
```

`-Foreground` keeps the log in the window. Ctrl+C stops it.
