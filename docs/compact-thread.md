# Compact a thread that overflowed

`tools/compact-thread.py` asks Codex to compact one thread. The tested run took a thread from about 131k tokens down to about 9k tokens in 27 seconds.

Close the Codex desktop app first. A thread has one writer. If the app or a CLI still has it open, compact fails.

## Find the thread id

Use the id in the error that said the thread was too long. `codex resume` in that project also lists threads. The tested notes said to pass the thread id and did not spell out a menu path, so if the app's screen looks different, take the id from the overflow error.

## Run it on the PC

The threads from `qwen` on the PC live on the PC. Run the script there, with the app closed.

```powershell
py -3 C:\Qwen\tools\compact-thread.py THREAD_ID
```

From a clone of this repo, the same file is `tools\compact-thread.py`. The installer copies it into the install folder.

If Codex's files are not in the default `%USERPROFILE%\.codex`:

```powershell
py -3 C:\Qwen\tools\compact-thread.py THREAD_ID --codex-home C:\path\to\codex-home
```

The script waits up to 10 minutes, which is the deadline in the tested helper. You should see JSON lines, then `thread/compacted` or `turn/completed`. Then open Codex and continue the thread.

The script talks to `codex app-server`. The thread id is sent as JSON. It is not placed on a shell command line. On Windows the process is started as `cmd.exe /c codex app-server` so a `codex.cmd` shim can be found. That command text is fixed.

This was tested on the PC. Running it on the Mac against Mac-local threads was not part of the tested notes.
