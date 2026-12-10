# Install Qwen on Windows

Use this procedure on the PC that will store the model. The examples use the default installation folder, `C:\Qwen`. If you select a different folder or port, use your value in the commands.

## Prepare the PC

1. Check the [hardware and disk requirements](../README.md#before-you-start).
2. Open Windows PowerShell.
3. Run `nvidia-smi`.
4. Find **CUDA Version** in the output. The pinned server requires 12.4 or later.
5. If the command fails or the driver is too old, install a current [NVIDIA driver](https://www.nvidia.com/Download/index.aspx).
6. Install [Python 3.11 or later for Windows](https://www.python.org/downloads/windows/) for the coding roles and the `flagship-code` skill. Select **Add python.exe to PATH** in the installer.
7. Open a new PowerShell window.
8. Run `python --version` and check that it reports 3.11 or later. If the Microsoft Store opens, check the Python entries in **Manage app execution aliases**. With an older Python 3, setup installs the base configuration and skips the coding workflow. After upgrading Python, rerun setup to add the workflow.
9. Install the Codex CLI with the official installer.

   ```powershell
   powershell -ExecutionPolicy Bypass -c "irm https://chatgpt.com/codex/install.ps1 | iex"
   ```

10. Open a new PowerShell window.
11. Run `codex --version`. Check that the command shows a version number.
12. If you want the desktop app, install **Codex** from the Microsoft Store.

## Run the installer

**Caution:** Select a dedicated installation folder. The uninstall option `-RemoveFiles` deletes all files in that folder.

1. In File Explorer, open the source folder that contains `install.ps1`.
2. Copy the folder path from the address bar.
3. From **Start**, open **Windows PowerShell** with **Run as administrator**.
4. Go to the source folder. Replace `SOURCE_FOLDER` with the path from step 2.

   ```powershell
   Set-Location -LiteralPath 'SOURCE_FOLDER'
   ```

5. Check the source folder.

   ```powershell
   Test-Path -LiteralPath .\install.ps1
   ```

   The result must be `True`. If the result is `False`, get the [installer source files](../README.md#install-on-the-pc).

6. Run **one** of the commands in the table.

   | Model location | PowerShell command |
   | --- | --- |
   | Download to the default folder | `powershell -ExecutionPolicy Bypass -File .\install.ps1` |
   | Download to a separate drive | `powershell -ExecutionPolicy Bypass -File .\install.ps1 -ModelDir E:\Models\Qwen4` |
   | Use existing files on that drive | `powershell -ExecutionPolicy Bypass -File .\install.ps1 -ModelDir E:\Models\Qwen4 -SkipModelDownload` |

   Replace `E:\Models\Qwen4` with your model folder. For the default model, put both GGUF files in its `UD-IQ4_XS` subfolder.

7. At **Install folder**, press Enter for `C:\Qwen`.
8. Review the suggested context length, GPU memory settings, and RAM limit.
9. At **Use these settings**, select **Yes** to accept the values. To change a value, select **No**.
10. At **Set up remote access now**, select **Yes** if you will use SSH or Safari from another device. For local use, select **No**.
11. If the installer asks for a public key, enter its file path. To add the key later, press Enter.
12. Keep the default power limit unless you need a specific limit for your GPU.
13. Wait for the download to finish. If the connection fails, run the same install command again.
14. If the installer asks to load the model, select **Yes**.
15. Wait for the installer to show **Done**. The first model load took approximately 40 seconds on the test PC.

The installer saves the API key in `C:\Qwen\api-key.txt`. Treat this file as a password. Windows Codex reads the key from the `QWEN_API_KEY` user variable.

## Check the installation

1. Open a new Windows PowerShell window with your usual account.
2. Run `qwen-start`.
3. Check the model server.

   ```powershell
   (Invoke-RestMethod 'http://127.0.0.1:8090/health').status
   ```

   Wait for `ok`. If the model is loading, repeat the check. If the check continues to fail, see [Troubleshooting](troubleshooting.md).

4. Go to the project folder that you want Codex to use.
5. Run `qwen`. The launcher starts the proxy and opens Codex with the `qwen-local` profile.
6. Enter `Reply with the word ready.` Check that a response appears.
7. Enter `/exit` to close the session.

## Files and services

| Location or name | Function |
| --- | --- |
| `C:\Qwen\qwen.config.json` | Server settings, model path, ports, and memory limits |
| `C:\Qwen\logs\llama-server.log` | Model server errors |
| `C:\Qwen\logs\catalog-server.log` and `proxy.log` | Proxy startup errors and request information |
| `%USERPROFILE%\.codex\qwen-local.config.toml` | Local CLI profile |
| `%USERPROFILE%\.codex\config.toml` | Desktop provider in a marked block |
| `Qwen server` and `Qwen catalog` | Optional tasks that start at Windows sign-in |
| `Qwen GPU power limit` | Startup task for a selected power limit |
| `qwen`, `qwen-start`, `qwen-stop` | Commands in the Windows PowerShell and PowerShell 7 profiles |

If you set `CODEX_HOME`, the installer puts the Codex configuration files in that folder. The Windows CLI and desktop app use the same authentication command. The installer keeps your default Codex model.

Remote access uses Windows OpenSSH and a Tailscale firewall rule. For the next steps, see [Set up Tailscale](tailscale.md).

## Change the installation

1. Close active Qwen sessions.
2. Run `qwen-stop`.
3. Run the installer again with your required options. Use the same installation folder and model folder.
4. Check the suggested values before you accept them. The installer generates the settings again.
5. Repeat the installation check.
6. If you use the desktop app, restart it to load the provider configuration.

## Remove the Windows installation

**Caution:** The `-RemoveFiles` option deletes the installation folder and its contents. Before you use it, copy files you need to another folder.

1. Open Windows PowerShell as an administrator.
2. Go to the source folder that contains `uninstall.ps1`.
3. To keep the model files, run the following command.

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
   ```

   To delete the installation folder, add `-RemoveFiles` to the same command. A model folder on a separate drive stays on that drive.

4. Check the installation path in the confirmation message.
5. If the path is correct, confirm removal.
6. If you selected `-RemoveFiles`, enter `DELETE` at the deletion prompt.
7. Open a new PowerShell window after the uninstaller finishes.

The uninstaller removes the Qwen commands, scheduled tasks, and managed Codex settings. Windows keeps Python, Codex, OpenSSH, Tailscale, and the NVIDIA driver.
