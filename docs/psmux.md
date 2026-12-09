# psmux

psmux is a native Windows terminal multiplexer. It is the stand-in for tmux. The tested setup used it so an iPhone could drop SSH and come back to the same Codex session. Nothing here uses WSL. Do not install WSL for this.

The project is [psmux/psmux](https://github.com/psmux/psmux). It was previously published as `marlocarlo/psmux`. This repo's installer downloads **v3.4.0** for 64-bit Windows and checks the SHA-256 published on that GitHub release. The tested notes did not record which psmux build was installed. v3.4.0 is a pin chosen for this repo, not a claim that the tested PC ran that exact build.

Upstream's default shell is PowerShell 7. The tested config forced Windows PowerShell 5.1:

```text
set -g default-shell "C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
```

The installer writes that to `%USERPROFILE%\.psmux.conf` when you do not already have one. It does that so `qwen` and `tm` from the Windows PowerShell profile exist inside the session. If you already have a `.psmux.conf`, the installer leaves it alone and prints the line.

psmux also ships a `tmux.exe` next to `psmux.exe`. The installer adds that folder to your user PATH. In a new terminal, `tmux` means psmux.

## Commands the installer adds

Open a new PowerShell window after install.

| Type | What it does |
| --- | --- |
| `tm` | Attach to the session named `main`, or create it. New sessions start in the folder you chose during install (your user profile, unless you picked another). |
| `tm work` | Same, for a session named `work`. |
| `tml` | List sessions. |
| `tmk work` | Kill the session named `work`. That also kills Codex if it is running in there. |

If you are already inside psmux, `tm` refuses to nest. Detach first, or run `psmux switch-client -t work`.

## Detach

1. Hold Ctrl and press `b`.
2. Let go of both keys.
3. Press `d`.

The session keeps running. Close SSH, lock the phone, or shut the laptop lid. The PC session stays up as long as the PC stays on and you do not run `tmk`.

## Why the phone needs this

iOS suspends background apps. Termius loses the TCP connection. Codex on the PC does not notice if it is running inside psmux, because psmux holds the console, not the phone. Reconnect with Termius and type `tm`.

A plain SSH session, with no psmux, dies with the connection. The chat is gone.

## On the PC itself

`tm` works in a local PowerShell window too. It is the same session the phone attaches to. If the phone is attached, a second `tm` from the PC attaches to that same session (psmux shares it). If that is confusing, use `tm pc` on the desktop and `tm phone` on the phone so they do not share one screen.
