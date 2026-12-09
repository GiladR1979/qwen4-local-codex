#!/usr/bin/env python3
"""Ask the Codex app-server to compact one thread that overflowed the context.

The tested rescue took a thread from about 131k tokens to about 9k tokens in
27 seconds. Close the Codex desktop app first. A thread has one writer. If the
app or another CLI still has it open, compact will fail.

The thread id is sent as JSON to ``codex app-server``. It is not passed to a
shell. On Windows the process is started through ``cmd.exe /c`` so ``codex.cmd``
can be found. That command string is fixed.

Usage:
    python tools/compact-thread.py THREAD_ID
    python tools/compact-thread.py THREAD_ID --codex-home C:\\Users\\You\\.codex
"""

from __future__ import annotations

import argparse
import json
import os
import queue
import shutil
import subprocess
import sys
import threading
import time


def find_codex() -> str:
    exe = shutil.which("codex")
    if not exe:
        sys.exit(
            "codex was not found on PATH. Install the Codex CLI, open a new terminal, and run this again."
        )
    return exe


def start_server(codex_home: str | None) -> subprocess.Popen[str]:
    env = os.environ.copy()
    if codex_home:
        env["CODEX_HOME"] = codex_home
    # cmd.exe is required on Windows when the Codex install is a .cmd shim.
    # The command text is constant. The thread id never goes into this string.
    if os.name == "nt":
        command = ["cmd.exe", "/d", "/s", "/c", "codex app-server"]
    else:
        command = [find_codex(), "app-server"]
    return subprocess.Popen(
        command,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        errors="replace",
        env=env,
    )


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Compact one Codex thread that overflowed the local context window."
    )
    parser.add_argument("thread_id", help="Codex thread id to compact")
    parser.add_argument(
        "--codex-home",
        default="",
        help="Optional CODEX_HOME. The tested helper accepted this as a second argument.",
    )
    parser.add_argument(
        "--path",
        default="",
        help="Optional project path passed to thread/resume. The tested helper took this as a third argument.",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=600,
        help="Seconds to wait. The tested helper used 600.",
    )
    args = parser.parse_args()
    thread_id = args.thread_id.strip()
    if not thread_id or "\n" in args.thread_id or "\r" in args.thread_id:
        parser.error("Thread id is empty or contains a newline.")

    print("Close the Codex desktop app before continuing. Only one writer can hold the thread.")
    print("Compacting thread", thread_id)

    proc = start_server(args.codex_home or None)
    if proc.stdin is None or proc.stdout is None or proc.stderr is None:
        sys.exit("Could not open pipes to codex app-server.")

    lines: queue.Queue[tuple[str, str]] = queue.Queue()

    def reader(stream, tag: str) -> None:
        for line in stream:
            lines.put((tag, line.rstrip("\r\n")))

    threading.Thread(target=reader, args=(proc.stdout, "out"), daemon=True).start()
    threading.Thread(target=reader, args=(proc.stderr, "err"), daemon=True).start()

    def send(payload: dict) -> None:
        proc.stdin.write(json.dumps(payload) + "\n")
        proc.stdin.flush()

    send(
        {
            "id": 1,
            "method": "initialize",
            "params": {"clientInfo": {"name": "compact-helper", "title": None, "version": "1"}},
        }
    )

    deadline = time.time() + max(30, args.timeout)
    compacted = False
    try:
        while time.time() < deadline:
            try:
                tag, line = lines.get(timeout=5)
            except queue.Empty:
                if proc.poll() is not None:
                    print("codex app-server exited early.", file=sys.stderr)
                    return 1
                continue
            print(tag, line[:700], flush=True)
            try:
                message = json.loads(line)
            except json.JSONDecodeError:
                continue
            if message.get("id") == 1 and "result" in message:
                send({"method": "initialized"})
                resume = {"threadId": thread_id}
                if args.path:
                    resume["path"] = args.path
                send({"id": 2, "method": "thread/resume", "params": resume})
            elif message.get("id") == 2:
                if "error" in message:
                    print("thread/resume failed. Is the Codex app still open on this thread?", file=sys.stderr)
                    return 1
                send({"id": 3, "method": "thread/compact/start", "params": {"threadId": thread_id}})
            elif message.get("id") == 3 and "error" in message:
                print("thread/compact/start failed.", file=sys.stderr)
                return 1
            elif message.get("method") in ("turn/completed", "thread/compacted"):
                time.sleep(2)
                compacted = True
                break
        if not compacted:
            print("Timed out waiting for thread/compacted.", file=sys.stderr)
            return 1
    finally:
        try:
            proc.stdin.close()
        except Exception:
            pass
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()

    print("Compact finished. The tested rescue went from about 131k tokens to about 9k in 27 seconds.")
    print("Open Codex again and continue the thread.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
