# SSH from the Mac

This is how the tested Mac opened a PowerShell on the PC. Do the Tailscale page first. Remote access in the Windows installer must already have been set to yes, so OpenSSH is running and the firewall allows it only from Tailscale.

## 1. Find the Windows account name

On the PC, in PowerShell:

```powershell
whoami
```

You get something like `COMPUTERNAME\YourName`. The SSH user is the part after the backslash. A Microsoft account email is not always that name. Use the `whoami` result.

## 2. Run the Mac installer

On the Mac, from this repo:

```bash
chmod +x mac/install.sh
./mac/install.sh
```

It asks for:

- the PC's Tailscale name
- the Windows account name from step 1
- the API key (paste it, or pass `--key-file` with a copy of `api-key.txt`)

It stores the key in the macOS Keychain under the service name `qwen-local`. It writes `~/.codex/qwen-local.config.toml` and a `qwen` function in `~/.zshrc`. It adds a `Host pc` block to `~/.ssh/config`.

If you do not have `~/.ssh/id_ed25519` yet, say yes when it offers to create one. Then it prints the public key.

To run it without prompts:

```bash
./mac/install.sh \
  --host YOUR-PC-NAME \
  --windows-user YOUR-WINDOWS-USER \
  --key-file /path/to/api-key.txt
```

## 3. Put the Mac public key on the PC

Windows ignores `C:\Users\...\.ssh\authorized_keys` for administrator accounts. The key has to go in:

```text
C:\ProgramData\ssh\administrators_authorized_keys
```

On the PC, open **Administrator** PowerShell. One public key is one line. Append it, then set the ACL again. Editing this file needs the elevated window. If you save it from a normal Notepad window, Windows either refuses or writes a copy with the wrong permissions, and SSH ignores the file.

```powershell
Add-Content -LiteralPath C:\ProgramData\ssh\administrators_authorized_keys -Value 'ssh-ed25519 AAAA... comment'
icacls C:\ProgramData\ssh\administrators_authorized_keys /inheritance:r /grant "*S-1-5-32-544:F" /grant "*S-1-5-18:F"
```

The tested command on an English Windows was:

```text
icacls administrators_authorized_keys /inheritance:r /grant "Administrators:F" /grant "SYSTEM:F"
```

The SID form above is the same permission, and it works when Windows is not in English. Only Administrators and SYSTEM may have entries. If your user is listed by name as well, SSH still rejects the file. Run the `icacls` command again so inheritance is removed and only those two remain.

You do not need to restart the PC. Try the connection again.

## 4. Connect

On the Mac, open a new terminal:

```bash
ssh pc
```

You should get Windows PowerShell, because the installer set OpenSSH's DefaultShell.

`qwen` on the Mac calls llama-server on port 8090. It does not use the Windows proxy on port 8091. Goal mode can still fail with "Cannot determine type of 'item'", and app tools are not rewritten. SSH to the PC and run `qwen` there if you need the proxy. The proxy is bound to 127.0.0.1 on purpose.

Then:

```powershell
tm
qwen
```

`tm` is the persistent session from the [psmux](psmux.md) page. `qwen` starts Codex against the local server.

Password login was not how the tested PC worked. If the Windows account is a Microsoft account with passwordless sign-in, SSH will not accept a password. Use the key.

An administrator SSH session is elevated. That is how Windows OpenSSH treats admin accounts. Use it for this Codex workflow, not as a general admin shell for unrelated work.

## 5. Remove the Mac setup later

```bash
./mac/uninstall.sh
```

That removes the managed `qwen` function and `Host pc` block, and can delete the Keychain item. It does not remove the Codex CLI.
