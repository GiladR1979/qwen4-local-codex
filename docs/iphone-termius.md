# iPhone with Termius

Termius is the SSH app used on the tested iPhone. Tailscale is already connected on the phone and on the PC. OpenSSH on the PC already allows Tailscale addresses only.

## 1. Install Termius

Install Termius from the App Store. Open it and skip any account features you do not want. A local key in the Keychain is enough.

## 2. Make a key

1. Open **Keychain** in Termius (the name in the app is Keychain or Keys, depending on the version).
2. Add a key. Choose **ED25519**.
3. Open the key and copy the **public** key. It is one line that starts with `ssh-ed25519`.

Leave the private key in Termius. You never copy the private key to the PC.

## 3. Add that line on the PC

On the PC, open **Administrator** PowerShell. Paste the one line from Termius. Replace the example with your real line.

```powershell
Add-Content -LiteralPath C:\ProgramData\ssh\administrators_authorized_keys -Value 'ssh-ed25519 AAAA... termius'
icacls C:\ProgramData\ssh\administrators_authorized_keys /inheritance:r /grant "*S-1-5-32-544:F" /grant "*S-1-5-18:F"
```

Why this file, and not the `.ssh` folder in your user profile: for an administrator account, Windows OpenSSH reads `C:\ProgramData\ssh\administrators_authorized_keys` only. The tested setup hit this. The ACL has to list Administrators and SYSTEM and nobody else. Details and the English-language `icacls` form are on the [Mac SSH](ssh-from-mac.md) page. The same file holds the Mac key and the phone key. One line each.

The Windows user name is the same one `whoami` prints after the backslash.

## 4. Add the host in Termius

1. Hosts, new host.
2. Hostname: the PC's MagicDNS name, or its `100.` Tailscale address.
3. Port: `22`.
4. Username: the Windows account name.
5. Key: the ED25519 key you just made.
6. Save, then connect.

You should land in Windows PowerShell. If SSH says the key was refused, run the `icacls` command again on the PC, and confirm the public key line is intact and is a single line.

## 5. Keep the chat alive

iOS suspends Termius when you leave the app or lock the phone. The SSH connection drops. That is why the next command is:

```powershell
tm
qwen
```

`tm` attaches to a psmux session that keeps running on the PC. When the phone disconnects, the Codex process is still there. Connect again later, type `tm`, and you are back. Read [psmux](psmux.md) before you rely on this.

Detach without killing the session: hold Ctrl, press `b`, let go, then press `d`. Termius has a Ctrl key in its toolbar. Use that if the phone keyboard does not send Ctrl.

## 6. Password login

Do not plan on a password. The tested PC used a Microsoft account with passwordless sign-in, and password SSH failed. The key is the method that worked.
