# Keep a terminal session with psmux

psmux keeps the terminal on the PC when an SSH connection closes. The PC must stay on. The installer supplies psmux v3.4.0 for 64-bit Windows. The original test record did not identify the installed psmux version.

## Start a session

1. Open a new Windows PowerShell window, or connect to the PC with SSH.
2. Run `tm`. This opens the session named `main`. If it does not exist, psmux creates it.
3. Go to your project folder.
4. Run `qwen`.

## Detach from the session

1. Press **Ctrl+B**. In Termius, use the **Ctrl** key on the toolbar.
2. Release both keys.
3. Press **D**.

The outer PowerShell prompt appears. The Codex process continues in the session.

## Return to the session

1. If necessary, connect to the PC again.
2. Run `tml` to list the sessions.
3. Run `tm` to open `main`. For a named session, supply its name, for example `tm work`.
4. Check that the terminal shows the previous session.

To switch from one open session to another, run `psmux switch-client -t work`. Two devices can attach to the same session.

## Remove a session

**Caution:** Removal stops programs in the session, including Codex. Save your work before removal.

1. Detach from the session.
2. Run `tml`.
3. Check the name of the session to remove.
4. Run `tmk work`. Replace `work` with the session name.

## Windows shell setting

The installer adds the psmux folder to the user PATH. It creates `%USERPROFILE%\.psmux.conf` if that file is absent. The following setting selects Windows PowerShell 5.1.

```text
set -g default-shell "C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe"
```
