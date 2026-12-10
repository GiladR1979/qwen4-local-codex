# Set up the Mac

Complete the [Tailscale connection check](tailscale.md) first. Select the connection that you need.

| Connection | Location of Codex and the project files | Command on the Mac |
| --- | --- | --- |
| Mac CLI | Mac. The CLI sends model requests to the PC. | `qwen` |
| SSH | PC. The PC runs Codex through the local proxy. | `ssh pc` |

## Prepare the Mac client

1. On the PC, run `whoami` in PowerShell.
2. Record the account name after the backslash.
3. On the Mac, open Terminal.
4. Go to the extracted source folder that contains `mac/install.sh`.
5. Run `bash mac/install.sh` as your usual Mac user. For the Mac CLI alone, run `bash mac/install.sh --skip-ssh`.
6. Enter the PC Tailscale name or IPv4 address at the host prompt.
7. If the installer requests the Windows account name, enter the name from step 2.
8. Enter the API key from the PC installation folder. The Mac stores the key in Keychain.
9. If you need SSH and have no SSH key, follow the prompt to create a key.
10. Open a new Terminal window.

If the PC uses a different port or context length, supply matching values with `--port` and `--context`. For all options, run `bash mac/install.sh --help`.

## Test the Mac CLI

1. In Terminal, go to a project folder on the Mac.
2. Run `qwen`.
3. Enter a short request.
4. Check that Codex gives a response.
5. Enter `/exit`.

## Add the Mac public key for SSH

This procedure uses a Windows administrator account. The private key stays on the Mac.

1. In Terminal on the Mac, run `cat ~/.ssh/id_ed25519.pub`.
2. Copy the complete public key line, including `ssh-ed25519`.
3. On the PC, open Windows PowerShell as an administrator.
4. Set the key file path.

   ```powershell
   $keyFile = 'C:\ProgramData\ssh\administrators_authorized_keys'
   ```

5. Run the following command. At the prompt, paste the public key as one line.

   ```powershell
   Add-Content -LiteralPath $keyFile -Value (Read-Host 'Public key')
   ```

6. Set the key file permissions.

   ```powershell
   icacls $keyFile /inheritance:r /grant "*S-1-5-32-544:F" /grant "*S-1-5-18:F"
   ```

7. Run `icacls $keyFile`. Check that only Administrators and SYSTEM have access.

## Test SSH

1. On the PC, get the fingerprint of the server key.

   ```powershell
   ssh-keygen -lf C:\ProgramData\ssh\ssh_host_ed25519_key.pub
   ```

2. On the Mac, run `ssh pc`.
3. At the first connection, check the displayed server fingerprint against the PC fingerprint for the same key type.
4. If the fingerprints agree, accept the server key.
5. At the remote prompt, run `whoami`. Check that it shows your Windows account.
6. To keep the session when SSH disconnects, run `tm`.
7. At the PowerShell prompt inside that session, run `qwen`.

An SSH session for a Windows administrator has administrator privileges. For detach and reconnect instructions, see [Use psmux](psmux.md).

## Remove the Mac client

1. In Terminal, go to the source folder.
2. Run `bash mac/uninstall.sh`.
3. Read the list of files to remove.
4. Confirm the removal.
5. Select whether to remove the Keychain item.
6. Open a new Terminal window.
