"""Review a scoped evidence packet with the installed read-only Qwen role."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

if sys.version_info < (3, 11):
    raise SystemExit("The read-only Qwen roles require Python 3.11 or later. Run this script with the Python executable shown by install.ps1.")

import tomllib


def codex_command():
    command = shutil.which("codex")
    if command is None:
        raise SystemExit("Codex CLI is required.")
    if os.name == "nt" and Path(command).suffix.lower() in {".cmd", ".bat"}:
        # Invoke the npm entry point directly so TOML arguments never pass through cmd.exe.
        entry = Path(command).parent / "node_modules/@openai/codex/bin/codex.js"
        node = shutil.which("node")
        if entry.is_file() and node:
            return [node, str(entry)]
        raise SystemExit("Use the Codex npm CLI or put its native codex.exe on PATH.")
    return [command]


def toml_value(value):
    if isinstance(value, dict):
        return "{" + ", ".join(f"{json.dumps(k)}={toml_value(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "[" + ", ".join(toml_value(v) for v in value) + "]"
    return json.dumps(value, ensure_ascii=False)


def read_config(path):
    return tomllib.loads(path.read_text(encoding="utf-8-sig")) if path.exists() else {}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("role", choices=("architect", "critic"))
    role_name = parser.parse_args().role
    task = sys.stdin.read().strip()
    if not task:
        parser.error("Pass the task and verification evidence on stdin.")
    home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    with (home / "agents" / f"{role_name}.toml").open("rb") as file:
        role = tomllib.load(file)
    env = os.environ.copy()
    # A standalone CLI has no Desktop package identity.
    env.pop("CODEX_WINDOWS_REGISTERED_CORE", None)
    env.pop("CODEX_WINDOWS_SANDBOX_PACKAGE_FAMILY", None)
    base = read_config(home / "config.toml")
    profile = read_config(home / "qwen-local.config.toml")
    provider = {**base.get("model_providers", {}).get("qwen-local", {}),
                **profile.get("model_providers", {}).get("qwen-local", {})}
    if not provider or profile.get("model_provider") != "qwen-local":
        raise SystemExit("Install the qwen-local profile before running a read-only role.")
    # The writable parent cannot create a new session in the user's Codex home.
    # Carry only local provider settings into an ephemeral home, with no app or MCP config.
    with tempfile.TemporaryDirectory(prefix="qwen-read-only-") as state:
        env["CODEX_HOME"] = state
        effective = {**base, **profile}
        settings = {"model_providers.qwen-local": provider, "model_provider": "qwen-local",
                    "agents.enabled": False, "web_search": "disabled",
                    **{k: effective[k] for k in ("model_catalog_json", "model_context_window",
                                                  "model_auto_compact_token_limit", "windows") if k in effective},
                    **{k: role[k] for k in ("model", "model_reasoning_effort", "developer_instructions")}}
        (Path(state) / "qwen-local.config.toml").write_text(
            "\n".join(f"{k}={toml_value(v)}" for k, v in settings.items()) + "\n", encoding="utf-8")
        command = [*codex_command(), "--no-daemon", "--profile", "qwen-local", "--disable", "apps",
                   "--disable", "plugins", "--disable", "shell_tool"]
        servers = subprocess.check_output([*command, "mcp", "list", "--json"], env=env, text=True, encoding="utf-8")
        for server in json.loads(servers):
            command.extend(["-c", f'mcp_servers.{json.dumps(server["name"])}.enabled=false'])
        command.extend(["-a", "never", "exec", "--sandbox", "read-only", "--ephemeral", "--json", "-"])
        packet = ("Review the following evidence with your assigned role. The parent collected it from the "
                  "workspace. If essential evidence is missing, return NEED_EVIDENCE and the exact "
                  "read-only query or verification output needed.\n\n" + task)
        run = subprocess.run(command, input=packet, capture_output=True, text=True, encoding="utf-8",
                             errors="replace", env=env)
    answer, completed = "", False
    for line in run.stdout.splitlines():
        event = json.loads(line)
        item = event.get("item", {})
        if event.get("type") == "item.completed" and item.get("type") == "agent_message":
            answer = item["text"]
        if event.get("type") == "turn.completed":
            completed = True
    if run.returncode or not completed or not answer:
        raise SystemExit(f"Read-only {role_name} session failed (Codex exit {run.returncode}).")
    print(answer)


if __name__ == "__main__":
    main()
