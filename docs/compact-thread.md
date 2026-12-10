# Compact a thread that exceeds the context limit

Use this procedure on the PC that stores the thread. The helper asks Codex to replace older thread content with a summary.

1. Record the thread ID from the overflow message. You can also use `qwen resume` in the project folder to find the thread.
2. Exit any CLI session that has the thread open.
3. Close the Codex desktop app on the PC.
4. Open PowerShell on the PC.
5. Run the helper. Replace `THREAD_ID` with the ID from step 1.

   ```powershell
   py -3 C:\Qwen\tools\compact-thread.py THREAD_ID
   ```

   If the Python launcher is unavailable, use `python` in place of `py -3`. For a different Codex data folder, add `--codex-home "PATH"`.

6. Wait for **Compact finished**. The default timeout is 10 minutes.
7. Open Codex.
8. Resume the thread.

The recorded test reduced a thread from approximately 131,000 tokens to 9,000 tokens in 27 seconds. The time and final size depend on the thread.
