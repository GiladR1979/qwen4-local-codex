# Use Codex on the PC

Complete the [Windows installation](windows.md) first. The Windows CLI connects to the local proxy. The proxy gives Codex the model catalog and converts tool requests for the model server.

## Start a session

1. Open Windows PowerShell.
2. Go to your project folder.
3. Run `qwen`.
4. Wait for the Codex prompt.
5. Enter your request.
6. When the response is complete, enter `/exit` to close the session.

To stop the model server after the session, run `qwen-stop`. The next `qwen` command starts the server again.

## Continue the last session

1. Close the thread in the desktop app if it is open there.
2. In PowerShell, go to the same project folder.
3. Run `qwen resume --last`.
4. Check that Codex shows the previous messages.

## Set the reasoning effort

1. In a Codex session, enter `/model`.
2. Select the required effort.

   | Value | Function |
   | --- | --- |
   | `low` | Use less reasoning. |
   | `high` | Use the default Mac profile setting. |
   | `xhigh` | Use the highest reasoning effort. The Windows profile uses this setting by default. |

To set the effort at startup, run `qwen -c model_reasoning_effort=high` in the project folder.

## Set approvals

1. In a Codex session, enter `/approvals`.
2. Read the permissions for each option.
3. Select the permissions for this project.

The launcher passes CLI options to Codex. For available options, run `codex --help`. The option `--sandbox danger-full-access` gives the session access outside the project folder.

## Provider settings

The Windows profile uses `qwen4-35b-a3b`. The default proxy address is `http://127.0.0.1:8091/v1`. Web search is off. The provider allows 15 minutes between stream events during long responses.

In `search` mode, the proxy converts tool search requests. In `triggers` mode, it selects tools by keyword. A Mac CLI session that connects directly to port 8090 uses the model server. For proxy features from the Mac, [connect to the PC with SSH](ssh-from-mac.md).
