# Troubleshooting

Use the procedure for the symptom you see. The examples use `C:\Qwen` and the default ports. Use your installation values if they differ.

## PowerShell cannot find the qwen command

1. Open a new Windows PowerShell window.
2. Run `Get-Command qwen`. The command type must be `Function`.
3. If PowerShell reports a profile error, run `Get-ExecutionPolicy -List`.
4. If the current user policy prevents the profile from loading, check the policy for your PC.
5. If permitted, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
6. Open a new Windows PowerShell window.
7. Repeat step 2.

The installer writes profiles for Windows PowerShell and PowerShell 7. The Windows Command Prompt does not load PowerShell profiles.

## The model server does not start

1. Run the following command in PowerShell.

   ```powershell
   Get-Content -LiteralPath 'C:\Qwen\logs\llama-server.log' -Tail 40
   ```

2. Find the symptom in the table.
3. Do the action for that symptom.
4. Repeat the [installation check](windows.md#check-the-installation).

| Symptom | Action |
| --- | --- |
| Missing GGUF file | Run the installer again with the same model folder. For existing weights, check that every shard is in the quant folder. |
| CUDA DLL missing | Run the installer with `-UpdateLlama` to extract the server and CUDA runtime ZIP files again. |
| `nvidia-smi` fails | Repair the NVIDIA driver. The pinned server needs CUDA 12.4 driver support or later. |
| GPU memory error | Use a shorter context or increase CPU offload. Keep the engram tensor on the CPU. See [Adjust the server settings](tuning.md). |
| Server port in use | Select an available port with the installer option `-Port`. Use a different number for `-CatalogPort`. |

## Model provider unavailable (qwen-local)

1. In PowerShell, start the local proxy.

   ```powershell
   powershell -ExecutionPolicy Bypass -File C:\Qwen\start-catalog.ps1
   ```

2. Open `http://127.0.0.1:8091/codex/models` on the PC. Check that the catalog contains `qwen4-35b-a3b`.
3. If the proxy fails, read `C:\Qwen\logs\catalog-server.log`.
4. Run `python --version`. If it fails, install Python 3 before you run the installer again.
5. Check for `[model_providers.qwen-local]` in the main Codex `config.toml`. The default folder is `%USERPROFILE%\.codex`.
6. If the provider is missing, run the installer with the desktop provider option enabled.
7. Restart the Codex desktop app.

## Codex reports two authentication methods

1. On Windows, open the main Codex `config.toml` and the `qwen-local.config.toml` profile.
2. Find the `[model_providers.qwen-local]` section in each file.
3. Remove `env_key` from that provider if present. Keep its authentication command.
4. Restart Codex.

Windows uses an authentication command to read the `QWEN_API_KEY` user variable. The Mac profile uses `env_key` and Keychain. Keep the Mac profile on the Mac.

## Cannot determine type of 'item'

The pinned llama.cpp build can reject a goal-mode item without a call ID. The Windows proxy converts this item.

1. Check the provider `base_url` on the PC. The default value is `http://127.0.0.1:8091/v1`.
2. If the value points directly to port 8090, run the installer with the correct proxy port.
3. Restart the desktop app or start a new CLI session.
4. If you use the Mac CLI directly, use SSH to run `qwen` on the PC for this task.

## The remote device cannot reach the server

1. Check that the PC is awake.
2. On the PC, open `http://127.0.0.1:8090/health`. Check for status `ok`.
3. Check the Tailscale connection on both devices.
4. Check `bindHost` in `qwen.config.json`. The default for remote access is `0.0.0.0`.
5. Check the **Qwen llama-server (Tailscale only)** firewall rule. Its remote address range is `100.64.0.0/10`.
6. If the PC has only a local installation, repeat the installer with remote access enabled.
7. Repeat the [Tailscale connection check](tailscale.md#check-the-connection).

HTTP status `401` indicates that the server rejected the key. Use the key in the PC installation folder. For a timeout, check the address, port, and firewall rule.

## SSH refuses the key or asks for a password

1. On the PC, run `whoami`.
2. Check the username in the client. Use the account name after the backslash.
3. For a Windows administrator, check `C:\ProgramData\ssh\administrators_authorized_keys`. The file must contain the client public key on one line.
4. In administrator PowerShell, run `icacls C:\ProgramData\ssh\administrators_authorized_keys`. Check that only Administrators and SYSTEM have access.
5. If necessary, correct the key and permissions with the [SSH key procedure](ssh-from-mac.md#add-the-mac-public-key-for-ssh).
6. Check that the administrator section of `C:\ProgramData\ssh\sshd_config` specifies that key file.
7. Connect again with the client key.

A passwordless Microsoft account requires key authentication for this setup.

## Other symptoms

| Symptom | Action |
| --- | --- |
| **This is open in another app** | Release the thread in the active client. In the CLI, enter `/exit`. Open the thread in the other client. |
| **config_write_error_code** when you change effort | Check the `[mcp_servers.…]` entries in both Codex configuration files. Supply a valid `command` or `url` for each entry you use. |
| Desktop app uses previous settings | Exit the app completely. Open it again to load the provider configuration. |
| Model gives an unexpected name | Check the local profile for provider `qwen-local` and model `qwen4-35b-a3b`. |
| Home Screen web chat requests the key | Enter the key in the Home Screen app. Safari stores its key separately. |
| Termius lost the session | Reconnect with SSH. If you used psmux, run `tm` to attach again. |
| **Already inside a psmux session** | Detach with **Ctrl+B**, then **D**. See [Use psmux](psmux.md). |
| Power limit resets at startup | Check the scheduled task `Qwen GPU power limit`. It must run as SYSTEM. See [Set a GPU power limit](tuning.md#set-a-gpu-power-limit). |
| Thread exceeds the context length | Follow [Compact a thread](compact-thread.md). |
