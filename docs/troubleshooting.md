# Troubleshooting

These are the failures from the tested setup, plus the checks the installer adds so a clean PC can reach that setup. Speeds and "this worked" claims are only the ones in the tested notes.

## Cannot determine type of 'item'

Codex goal mode adds a `function_call_output` that has no `call_id`. llama.cpp b13098 rejects that on `/v1/responses`. Later messages in the same chat fail too, because the item is sent again.

On the PC, Codex must use the proxy at `http://127.0.0.1:8091/v1`, not port 8090. The proxy rewrites that item into a normal user message. `qwen` starts the proxy if it is down. Quit the Codex desktop app and open it again after the provider `base_url` changes. Until you do, the app can keep using the old address.

A Mac `qwen` command and an iPhone SSH session open port 8090 on the PC. They skip the proxy, so this error can still happen there. The proxy listens on 127.0.0.1 only.

## The server never becomes healthy

`qwen` waits about three minutes and then points at `logs\llama-server.log`.

1. Read the end of that log.
2. `llama-server --version` fails, or the log says a DLL is missing: the CUDA runtime zip was not extracted next to `llama-server.exe`. Current llama.cpp releases put `cudart64_12.dll`, `cublas64_12.dll`, and `cublasLt64_12.dll` in `cudart-llama-bin-win-cuda-12.4-x64.zip`. The installer extracts both zips into the same folder. The tested notes named the CUDA 12.4 build and did not name the second zip.
3. `nvidia-smi` fails: install or repair the NVIDIA driver. The pinned build needs a driver whose `nvidia-smi` header shows CUDA 12.4 or newer.
4. The log says the GPU is out of memory: the tested all-on-GPU setup still keeps the engram on the CPU (`-ot per_layer_token_embd=CPU`). Do not delete that flag. Try context `65536`, or `--n-cpu-moe` with one of the measured values (8, 16, 24). See [tuning](tuning.md).
5. Port 8090 is already taken: stop the other program, or re-run the installer with a different `-Port` and let it rewrite the Codex files.

The first load was about 40 seconds on the tested PC. A download that is still incomplete looks like a missing model file. Run `install.ps1` again. It resumes.

## Codex says the provider has both an api key env var and an auth command

Windows must use the auth command only. Delete any `env_key` line under `[model_providers.qwen-local]` in `config.toml` and in `qwen-local.config.toml`. The installer comments out an old `qwen-local` provider it finds outside its marked block, and it never writes `env_key` on Windows.

The Mac profile does use `env_key`. That file stays on the Mac. Copying it onto the PC brings the conflict back.

The auth command is:

```toml
[model_providers.qwen-local.auth]
command = "powershell.exe"
args = ["-NoProfile", "-NonInteractive", "-Command", "[Console]::Out.Write([Environment]::GetEnvironmentVariable('QWEN_API_KEY','User'))"]
```

It prints the user variable with no extra newline. The key in `api-key.txt` is the same string. llama-server reads the file line by line.

## The Codex app still uses the old settings

The desktop app reads `config.toml` and the provider when it starts. After `install.ps1`, or after you edit `qwen.config.json` tool mode, quit the app completely and open it again. A new `qwen` session in a terminal picks up the profile on the next launch.

## Model provider unavailable (qwen-local)

The desktop app ignores profiles. The provider has to be in `%USERPROFILE%\.codex\config.toml` (or in `CODEX_HOME` if that variable is set). Re-run `install.ps1`. It will put the marked block back and will not change your default model.

Also start the catalog. The app loads models from `http://127.0.0.1:8091/codex/models`.

```powershell
powershell -ExecutionPolicy Bypass -File C:\Qwen\start-catalog.ps1
```

If that fails, read `logs\catalog-server.log`. Python missing, or the Store alias opening instead of real Python, is the usual cause.

## This is open in another app

One writer per thread. In the CLI, `/exit` before you continue in the desktop app or the iPhone Codex app. Close the app before `qwen resume` on the same thread.

## config_write_error_code when changing effort

An `[mcp_servers....]` table is missing `command` or `url`. Every MCP server entry needs a transport. Remove or complete the empty one. See [Codex usage](codex-usage.md).

## The model says it is a different model

It can read `config.toml` and repeat the default model, which this installer leaves alone. The local thread is `qwen-local` / `qwen4-35b-a3b`. See [continuing chats](continuing-chats.md).

## qwen is not recognized

1. Open a new terminal. The profile was changed after the old window started.
2. You are in Windows PowerShell or PowerShell 7. The installer writes both profiles. `cmd.exe` does not load them. SSH is set to PowerShell for this reason.
3. Execution policy is still Restricted. In your user PowerShell:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

4. Inside psmux, the shell is Windows PowerShell 5.1 when `.psmux.conf` has the tested `default-shell` line. PowerShell 7's profile is a different file. The installer fills both.

## SSH asks for a password and then fails

A Microsoft account with passwordless sign-in does not have a password SSH can use. Use a key.

## SSH says the key is refused

1. The key is in `C:\ProgramData\ssh\administrators_authorized_keys`, not in `C:\Users\You\.ssh\authorized_keys`. Admin accounts use the ProgramData file. The tested setup hit this.
2. The ACL is wrong. From an Administrator PowerShell:

```powershell
icacls C:\ProgramData\ssh\administrators_authorized_keys /inheritance:r /grant "*S-1-5-32-544:F" /grant "*S-1-5-18:F"
```

On an English Windows the tested form was `Administrators:F` and `SYSTEM:F`. No other entries. Inheritance off.

3. You edited the file without elevation, so the real file never changed.
4. `sshd_config` is missing the `Match Group administrators` block that points `AuthorizedKeysFile` at that path. The Windows OpenSSH default includes it. The installer adds it if it is absent, then restarts `sshd`.
5. The username is the `whoami` name, not the email address.

An admin SSH session runs elevated. That is normal for this Windows feature.

## The Mac or phone cannot open port 8090

1. Tailscale is connected on both devices, and the PC is awake.
2. The server is running. On the PC, `http://127.0.0.1:8090/health` returns status `ok`.
3. The firewall rule **Qwen llama-server (Tailscale only)** exists and the remote address is `100.64.0.0/10`. A LAN address such as a `192.168` address is blocked on purpose.
4. The bind address is `0.0.0.0`. If you skipped remote access, the installer binds `127.0.0.1` and only this PC can connect. Re-run `install.ps1` and say yes to remote access.
5. `401` means the key is wrong. `000` or a timeout means the path or the firewall.

## The Home Screen chat asks for the key again

The icon is a separate app from Safari. Enter the key in the icon. See [iPhone web chat](iphone-web-chat.md).

## The phone SSH session is empty after a lock

iOS suspended Termius. The connection is gone. If you had typed `tm` first, connect again and type `tm`. The Codex process is still in that session. If you had not started psmux, the session died with the connection. See [psmux](psmux.md).

## Already inside a psmux session

You ran `tm` from inside `tm`. Detach (Ctrl+b, then d) or switch with `psmux switch-client -t name`.

## The power cap disappeared after a reboot

`nvidia-smi -pl` is not persistent by itself. The startup task `Qwen GPU power limit` has to exist and has to run as SYSTEM. Create it again with `install.ps1` and a watt number. The tested 3090 allows 100 through 350. Fans can still be loud because GDDR6X memory runs hot.

## A chat overflowed the context

Close the Codex app and run `tools\compact-thread.py`. See [compact a thread](compact-thread.md). The tested rescue went from about 131k tokens to about 9k in 27 seconds.

## WSL

Do not install WSL for this stack. llama.cpp here is the Windows CUDA build. psmux is a Windows program. The tested machine did not use WSL, and this repo does not support it.
