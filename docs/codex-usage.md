# Codex usage

`qwen` is `codex --profile qwen-local` after the server is up. Anything you would pass to `codex` can go after `qwen`.

The profile sets the model to `qwen4-35b-a3b`, reasoning effort to `high`, the context window to the length you installed (131072 unless you changed it), and web search off. Apps and plugins are off in this profile only. Your main Codex config is unchanged except for the `qwen-local` provider.

## Effort

In the CLI, `/model` changes reasoning effort. The catalog offers:

| Effort | Meaning in the catalog |
| --- | --- |
| `low` | Fast, minimal thinking |
| `high` | Default thinking. This is the profile default. |
| `xhigh` | Deep thinking |

To start a session at the highest level:

```powershell
qwen -c model_reasoning_effort=xhigh
```

On the Mac the same flag works:

```bash
qwen -c model_reasoning_effort=xhigh
```

## Approvals

`/approvals` changes what the agent is allowed to do without asking. The tested launches also used Codex's own switches, passed straight through:

```powershell
qwen --full-auto
qwen --sandbox danger-full-access
```

`--sandbox danger-full-access` is Codex's switch for a session that is not sandboxed. Use it only in a folder you trust.

## Resume

```powershell
qwen resume --last
```

That reopens the last thread in this folder. If the desktop app still has the thread open, exit it first. See [continuing chats](continuing-chats.md).

## When changing effort fails

The tested failure was `config_write_error_code` while changing effort. The cause was an `[mcp_servers.some-name]` entry with no `command` and no `url`. Every MCP server block needs a transport. This installer does not add MCP servers. If you see that error, open `%USERPROFILE%\.codex\config.toml` and `%USERPROFILE%\.codex\qwen-local.config.toml` and fix or remove the empty MCP block.

## Long thinking

The provider sets `stream_idle_timeout_ms` to `900000` (15 minutes) so a long thinking turn is not dropped for being quiet. That value is from the tested config.
