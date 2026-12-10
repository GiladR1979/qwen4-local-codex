# Run Qwen locally in Codex

Use a Windows 11 PC to run Qwen4-35B-A3B with llama.cpp. Use the `qwen` command to open Codex with this model. The PC stores the model files. You can also use a Mac or an iPhone to connect to the PC.

## Before you start

| Item | Requirement for the tested setup |
| --- | --- |
| PC | Windows 11, NVIDIA RTX 3090 with 24 GB of GPU memory, 32 GB of system RAM |
| NVIDIA driver | `nvidia-smi` shows CUDA 12.4 or later |
| Disk space | Approximately 40 GB free for the installer, server, and model |
| Model download | Approximately 32 GB in two GGUF files |
| Windows account | Administrator access for installation |

The measurements apply to one RTX 3090. For other GPUs, see the [memory settings and test results](docs/tuning.md).

## Install on the PC

1. Get the source files. While [pull request 1](https://github.com/GiladR1979/qwen4-local-codex/pull/1) is open, download the [installer branch ZIP file](https://github.com/GiladR1979/qwen4-local-codex/archive/refs/heads/cursor/qwen-local-codex-baf4.zip).
2. In File Explorer, select **Extract All** for the ZIP file.
3. Open the extracted folder that contains `install.ps1`.
4. Complete the [Windows installation procedure](docs/windows.md). The procedure includes a server check and a test message in Codex.

## Select a task

| To do this | Use this procedure |
| --- | --- |
| Start, stop, or resume a local Codex session | [Use Codex on the PC](docs/codex-usage.md) |
| Connect another device to the PC | [Set up Tailscale](docs/tailscale.md) |
| Run Codex on the Mac or use SSH from the Mac | [Set up the Mac](docs/ssh-from-mac.md) |
| Use the PC terminal from an iPhone | [Set up Termius](docs/iphone-termius.md) |
| Send a message to the model from Safari | [Use the iPhone web chat](docs/iphone-web-chat.md) |
| Open a PC thread in the Codex desktop or iPhone app | [Continue a Codex thread](docs/continuing-chats.md) |
| Change GPU or memory settings | [Adjust the server settings](docs/tuning.md) |
| Correct a fault | [Troubleshooting](docs/troubleshooting.md) |
| Remove the installation | [Remove the Windows installation](docs/windows.md#remove-the-windows-installation) |

## Components

| Component | Version or function |
| --- | --- |
| Windows model server | llama.cpp release `b13098`, CUDA 12.4, Responses API, default port `8090` |
| Model | Unsloth `Qwen4-35B-A3B-GGUF`, quantization `UD-IQ4_XS`, model name `qwen4-35b-a3b` |
| Windows proxy | Supplies the model catalog and converts Codex tool requests. Uses local port `8091` by default. |
| Tested Codex clients | CLI 0.175 and Windows Store app 26.1201.x |
| Remote terminal | OpenSSH over Tailscale. The installer supplies psmux v3.4.0 for persistent sessions. |

The installer downloads the weights and server binaries separately. It creates the API key on the PC. For the remaining procedures, see the [guide index](docs/README.md).
