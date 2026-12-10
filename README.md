# Local Qwen4 for Codex

Run [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) on one Windows PC with a 24 GB NVIDIA GPU, and use it as the model inside [Codex](https://developers.openai.com/codex) (the CLI and the desktop app). A Mac and an iPhone on the same Tailscale network can reach that PC.

This is native Windows. No WSL.

The scripts and the numbers come from one working PC. That machine was Windows 11, an RTX 3090 24 GB, and 32 GB of RAM. Clients were that PC, a Mac, and an iPhone. Where this repo generalizes a path, a port, or a version pin, the docs say so.

## What you need

- Windows 11, an NVIDIA GPU, and a driver new enough that `nvidia-smi` reports CUDA 12.4 or newer.
- The tested GPU was an RTX 3090 24 GB. Other 24 GB cards were not measured. RTX 50-series cards were not part of the test. The pinned build is CUDA 12.4. A CUDA 13.5 package exists upstream and was not tested here.
- 32 GB of system RAM on the tested PC. Less was not tested. CPU offload needs that RAM.
- About 40 GB free on the drive you choose. The quant is two files, about 20.5 GB and 11.5 GB (about 32 GB). The tested notes rounded this to about 31.9 GB.
- Python 3, the Codex CLI, and the Codex app from the Microsoft Store.
- For a Mac or an iPhone: Tailscale on each device, plus OpenSSH on the PC. The installer can set up the Windows side. You sign in to Tailscale yourself.

## Install on the PC

1. Install the [NVIDIA driver](https://www.nvidia.com/Download/index.aspx) if `nvidia-smi` does not run.
2. Install Python 3 from [python.org](https://www.python.org/downloads/windows/) and check **Add python.exe to PATH**.
3. Install the Codex CLI (tested version 0.175):

```powershell
powershell -ExecutionPolicy ByPass -c "irm https://chatgpt.com/codex/install.ps1 | iex"
```

4. Install **Codex** from the Microsoft Store (tested build OpenAI.Codex 26.1201.x).
5. Download and extract the [installer branch ZIP](https://github.com/GiladR1979/qwen4-local-codex/archive/refs/heads/cursor/qwen-local-codex-baf4.zip) while PR #1 is open, or use Git:

```powershell
git clone https://github.com/GiladR1979/qwen4-local-codex.git
Set-Location qwen4-local-codex
if (!(Test-Path .\install.ps1)) {
    git fetch origin pull/1/head
    git switch --detach FETCH_HEAD
}
```

6. Open **PowerShell as Administrator** in the folder containing `install.ps1`, and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

7. Choose a dedicated install folder (default `C:\Qwen`) and review the settings suggested for your GPU. Say yes to remote access only if a Mac or phone will connect. The download is about 32 GB. If it stops, run the same command again.
8. Copy the API key the installer prints. It is also in `C:\Qwen\api-key.txt`.
9. Open a new PowerShell window and type:

```powershell
qwen
```

The first load took about 40 seconds on the tested PC. `qwen` starts the server if it is down, then opens Codex in the current folder with the `qwen-local` profile. On the PC, Codex talks to a local proxy on port 8091, which forwards to llama-server on port 8090. The proxy is what makes goal mode and app tools work with this llama.cpp build.

Settings for your GPU, RAM, ports, model, and Codex options are in `qwen.config.json` in the install folder. The installer detects the GPU, VRAM, system RAM, and driver, prints a suggestion, and lets you accept or change it. Only the RTX 3090 24 GB numbers were measured. Suggestions for 16 GB, 12 GB, and 8 GB are in [docs/tuning.md](docs/tuning.md) and are not tested. The power limit stays off unless you set one.

More detail, including every file the installer writes: [docs/windows.md](docs/windows.md).

## Use it

```powershell
qwen
qwen resume --last
qwen -c model_reasoning_effort=xhigh
qwen-stop
```

Desktop shortcuts (Start Qwen, Stop Qwen, Qwen Codex, Qwen Chat) are optional and created by the installer. The server and the model catalog also start when you sign in to Windows.

The Windows CLI and the desktop app share one provider, `qwen-local`, and one way to read the key: an auth command that prints the `QWEN_API_KEY` user variable. There is no `env_key` on Windows. Codex rejects a provider that sets both. That was a real failure on the tested PC. The Mac CLI profile uses `env_key` only, which is how the tested Mac worked, and that file stays on the Mac.

Your default Codex model is not changed. Ordinary OpenAI chats stay on whatever model you already had.

## Mac

On the Mac, from this repo, after Tailscale is up and you have the API key:

```bash
chmod +x mac/install.sh
./mac/install.sh
```

Then open a new terminal and type `qwen`. SSH to the PC is `ssh pc` once the public key is in `administrators_authorized_keys`. Steps: [Tailscale](docs/tailscale.md), then [SSH from the Mac](docs/ssh-from-mac.md).

## iPhone

Two different things, both used on the tested phone:

- **Termius** over Tailscale, then `tm`, then `qwen`. iOS drops SSH in the background. psmux is what keeps the session. [Termius](docs/iphone-termius.md), [psmux](docs/psmux.md).
- **Safari**, the llama-server page at `http://YOUR-PC-NAME:8090`, added to the Home Screen. The icon stores the API key separately from Safari. [Web chat](docs/iphone-web-chat.md).

The Codex iPhone app continues threads by controlling the PC's Codex app. It needs the provider block in the PC's `config.toml`. [Continuing chats](docs/continuing-chats.md).

## Benchmarks

Measured on the RTX 3090 above, at 131072 context unless the row says otherwise. Output and prompt speeds are tokens per second. "VRAM freed" is how much GPU memory that row released compared with everything on the GPU.

| Setup | Output tok/s | Prompt tok/s | VRAM freed |
| --- | --- | --- | --- |
| All on GPU | 121.8 | ~3,400 | - |
| `--n-cpu-moe 8` | 70.9 | ~710 | 3.3 GB |
| `--n-cpu-moe 16` | 50.3 | ~410 | 6.6 GB |
| `--n-cpu-moe 24` | 38.3 | ~270 | 9.9 GB |
| all 41 layers on CPU | 24.7 | ~143 | 17.1 GB |
| 64k context, all on GPU | 125.5 | ~3,400 | 1.4 GB |

With a 200 W power cap on that 3090, live generation was about 99 tok/s. MTP draft acceptance was about 0.65. The 3090's stock limit is 350 W and its minimum is 100 W. How to change context, offload, and the cap: [docs/tuning.md](docs/tuning.md).

"All on the GPU" still keeps the engram tensor (`per_layer_token_embd`) on the CPU. On this quant that tensor is the second file. That flag is why the tested 24 GB card could load it.

## When something breaks

[docs/troubleshooting.md](docs/troubleshooting.md) lists the failures from the tested setup: the `env_key` conflict, admin SSH keys, the Home Screen key, iOS dropping SSH, "model provider unavailable", a thread open in two apps, and the rest.

A thread that overflowed the context can be compacted with [tools/compact-thread.py](tools/compact-thread.py). The tested rescue went from about 131k tokens to about 9k in 27 seconds. Close the Codex app first. [docs/compact-thread.md](docs/compact-thread.md).

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

The model stays until you pass `-RemoveFiles`. On the Mac, `mac/uninstall.sh` removes the `qwen` function and the Keychain item.

## Repo layout

```text
install.ps1                 Windows installer
uninstall.ps1               Removes tasks, firewall rules, and Codex edits
scripts/                    Server, catalog, and the qwen launcher
templates/                  Codex profile, catalog JSON, psmux one-liner
mac/install.sh              Mac Keychain, profile, zsh function, SSH host
mac/uninstall.sh
tools/compact-thread.py     Compact one overflowed Codex thread
docs/                       Step-by-step remote access, tuning, troubleshooting
```

After install, the same scripts live in the folder you chose (default `C:\Qwen`), next to `llama.cpp\`, `models\`, `codex\`, and `api-key.txt`.

## What was tested, and what was not

Tested, and copied here with personal paths and the API key removed:

- llama.cpp release **b13098**, Windows CUDA 12.4 build, `llama-server`, OpenAI-compatible, including the `/v1/responses` endpoint Codex uses.
- Unsloth `Qwen4-35B-A3B-GGUF`, quant `UD-IQ4_XS`, two shards, alias `qwen4-35b-a3b`.
- The server flags in `scripts/start-qwen.ps1` (context, q8 KV cache, engram on CPU, MTP, the thinking and non-thinking samplers).
- Codex CLI 0.175 with `--profile qwen-local`, and the Store app OpenAI.Codex 26.1201.x reading the provider from the main `config.toml` plus a localhost catalog on port 8091.
- Tailscale on the PC (unattended), the Mac, and the iPhone. Firewall limited to `100.64.0.0/10`. OpenSSH keys for admin accounts. psmux so the phone can reconnect.

Not tested, and not claimed:

- Any GPU other than that 3090, including other 24 GB cards and RTX 50-series.
- WSL, AMD, Intel, and CPU-only.
- Codex versions other than CLI 0.175 and Store app 26.1201.x. Newer builds may differ.
- The exact psmux build on the tested PC. This installer pins **v3.4.0** from the current upstream.
- Whether the tested PC extracted the separate `cudart` zip or already had the CUDA DLLs. This installer extracts both, because a clean machine needs the DLLs next to `llama-server.exe`.
- Auto-compact limits other than 110000 at context 131072. Other context sizes keep the same 21072-token gap.
- The Mac Codex desktop app as a client. The Mac script sets up the CLI.

The model weights and llama.cpp binaries are not in this repo. The installer downloads them. The API key is generated on your PC and is never written into the repo.
