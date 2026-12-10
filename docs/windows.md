# Windows install

The tested PC was Windows 11 with an RTX 3090 24 GB and 32 GB of RAM. The installer is `install.ps1` in the repo. It does not use WSL.

## Before you start

1. Install a current NVIDIA driver. `nvidia-smi` should open and its top line should show CUDA Version 12.4 or newer. That is the CUDA level of the pinned llama.cpp build. The tested notes did not record the driver version.
2. Install Python 3 from [python.org](https://www.python.org/downloads/windows/). On the first installer page, check **Add python.exe to PATH**.
3. If typing `python` opens the Microsoft Store, turn off the app execution aliases for python. Settings, Apps, Advanced app settings, App execution aliases. Then install Python from python.org again.
4. Install the Codex CLI. The tested version was 0.175. From PowerShell:

```powershell
powershell -ExecutionPolicy ByPass -c "irm https://chatgpt.com/codex/install.ps1 | iex"
```

That command downloads a script from OpenAI and runs it.

5. Install the Codex app from the Microsoft Store. The tested build was OpenAI.Codex 26.1201.x. The app and the CLI are both required. The app ignores CLI profiles.

## Run the installer

1. Copy this repo onto the PC. If you downloaded a ZIP, right-click it, choose Properties, and unblock it if Windows offers that. Or in PowerShell, from the repo folder:

```powershell
Get-ChildItem -Recurse -File | Unblock-File
```

2. Open the Start menu, type PowerShell, and choose **Run as administrator**.
3. Go to the repo folder. Example:

```powershell
Set-Location C:\path\to\qwen4-local-codex
```

4. Run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

5. Answer the questions.
   - Install folder. Press Enter for `C:\Qwen`. Choose a dedicated local folder. Uninstall with `-RemoveFiles` deletes that entire folder.
   - Review the suggested context length and CPU offload. The 24 GB preset uses `131072` tokens and `0` MoE layers on CPU. Choose **No** at **Use these settings** to adjust them.
   - Remote access. Choose yes only when you want the Mac or the iPhone. You still install Tailscale yourself.
   - Power cap. Press Enter to skip. `200` was the value measured on the 3090.
6. The model download is about 32 GB. If it stops, run the same command again. `curl.exe` resumes.
7. At the end, the installer prints a new API key once. Copy it somewhere safe. It is also in `C:\Qwen\api-key.txt` and in the user variable `QWEN_API_KEY`.
8. Close that window. Open a normal PowerShell window (it does not have to be Administrator) and type:

```powershell
qwen
```

The first start loads the model. On the tested PC that took about 40 seconds. Later starts are immediate if the server is already running.

## Use a separate model drive

Pass the parent of the quant folder to `-ModelDir`. For example, this command downloads the model into `E:\Models\Qwen4\UD-IQ4_XS` and installs the runtime in `C:\Qwen`.

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -InstallDir C:\Qwen -ModelDir E:\Models\Qwen4
```

If the GGUF files are already there, add `-SkipModelDownload`. Keep every shard of the same model together in the quant folder. Uninstall with `-RemoveFiles` only deletes files under the install folder.

## What the key design is

Windows uses one method for both the Codex CLI and the Codex desktop app: an auth command. The command runs PowerShell and prints `QWEN_API_KEY` from your user environment variables. The Store app can read that. A process environment variable alone is not enough for the app.

The config does **not** set `env_key`. Codex refuses a provider that has both an auth command and `env_key`. That conflict showed up on the tested PC. Do not add `env_key` on Windows. The Mac profile is different on purpose, and it stays on the Mac.

## What the installer changes

- Downloads llama.cpp `b13098` CUDA 12.4, plus the separate CUDA runtime zip current releases ship beside it. The tested notes named the CUDA 12.4 build and did not name the runtime zip. A clean PC needs both, or `llama-server.exe` cannot find `cudart64_12.dll`.
- Downloads `unsloth/Qwen4-35B-A3B-GGUF`, quant `UD-IQ4_XS`, both shards.
- Writes `api-key.txt` and the user variable `QWEN_API_KEY`.
- Copies the start, stop, and catalog scripts into the install folder.
- Writes `qwen.config.json` in the install folder. Every script reads that file. You can edit it later.
- Writes `%USERPROFILE%\.codex\qwen-local.config.toml`. Its `base_url` is the proxy at `http://127.0.0.1:8091/v1`.
- Adds a marked block to `%USERPROFILE%\.codex\config.toml` unless you turn that off. The app block uses the same proxy. Your default `model` line is not changed. A `.bak-` copy is made first. Quit the Codex app and open it again so it loads the new block.
- Copies the proxy to `catalog\catalog-server.py`, with `tool-config.json`. It listens on 127.0.0.1 only. Mac and iPhone clients that use port 8090 skip it.
- Adds `qwen`, `qwen-start`, `qwen-stop`, and (unless you skipped psmux) `tm`, `tml`, `tmk` to the Windows PowerShell profile and the PowerShell 7 profile.
- Creates logon tasks named `Qwen server` and `Qwen catalog`. They run with no time limit when Task Scheduler accepts that, so the default 72-hour cutoff does not stop the server.
- Installs psmux `v3.4.0` from [psmux/psmux](https://github.com/psmux/psmux). The tested notes used psmux and did not record the version. `v3.4.0` is the release this repo pins. Upstream used to publish under `marlocarlo/psmux`.
- Creates desktop shortcuts: Start Qwen, Stop Qwen, Qwen Codex, and Qwen Chat.
- If you set a power cap, creates a startup task named `Qwen GPU power limit`. The tested notes used the name `GPU power limit`. This name is different so uninstall can tell its task from one you made.

If you said yes to remote access, it also:

- Installs OpenSSH Server if it is missing, and starts it.
- Limits inbound SSH and port 8090 to `100.64.0.0/10` (Tailscale's address range).
- Sets `HKLM\SOFTWARE\OpenSSH\DefaultShell` to Windows PowerShell, so SSH lands in the shell that has `qwen` and `tm`.
- Creates `C:\ProgramData\ssh\administrators_authorized_keys` if needed, and sets the ACL so only Administrators and SYSTEM can read it. The tested command used the English group names. The installer uses the same permissions by SID so a non-English Windows still works.

## Day to day

```powershell
qwen
qwen-start
qwen-stop
```

`qwen` starts the server if it is down, then runs `codex --profile qwen-local` in the current folder.

To watch the server in the open window:

```powershell
powershell -ExecutionPolicy Bypass -File C:\Qwen\start-qwen.ps1 -Foreground
```

Logs:

- `C:\Qwen\logs\llama-server.log`
- `C:\Qwen\logs\catalog-server.log`

The catalog listens on `http://127.0.0.1:8091/codex/models` and nowhere else. The tested notes ran it with `pythonw` and no log. This installer uses a hidden `python.exe` so failures land in the log file.

## Run it again

Run `install.ps1` again after you change context, the port, or remote access. It keeps the existing API key, resumes downloads, and replaces only its marked block in `config.toml`.

## Uninstall

From an Administrator PowerShell, in the repo folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

Add `-RemoveFiles` to delete the install folder and the model. It asks you to type `DELETE` unless you also pass `-Yes`.

OpenSSH, Tailscale, Codex, Python, and the NVIDIA driver stay installed.
