# Continue a Codex thread

The device that runs the Codex CLI stores the thread. A CLI session over SSH runs on the PC. A local Mac CLI session stores its thread on the Mac.

## Open a PC thread in the Windows desktop app

1. In the CLI, wait for the current turn to finish.
2. Enter `/exit` to release the thread.
3. Open the Codex desktop app on the PC.
4. Select the thread in the thread list.
5. Enter your next request.

The desktop app reads the `qwen-local` provider from the main `config.toml` file. It gets the model list from the local proxy. For **Model provider unavailable (qwen-local)**, see [Troubleshooting](troubleshooting.md).

## Open a PC thread on the iPhone

1. Keep the PC awake.
2. Open the thread in the Windows desktop app.
3. Enable remote control for the PC in Codex if your account requires it.
4. Open the Codex app on the iPhone.
5. Sign in with the same Codex account as the PC.
6. Select the PC and its thread.
7. Send a request. Check that the thread shows the response.

This procedure uses Codex remote control. Tailscale supplies the separate SSH and Safari connections.

## Return to the Windows CLI

1. Close the thread in the desktop app.
2. In PowerShell on the PC, go to the project folder.
3. Run `qwen resume`.
4. Select the thread. Only one client can write to a thread at a time.

To identify the local model, check the profile values. The provider is `qwen-local`. The model name is `qwen4-35b-a3b`.
