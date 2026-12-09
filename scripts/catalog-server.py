#!/usr/bin/env python3
"""Serve the Codex model catalog on localhost.

The tested setup used port 8091 and the paths /codex/models and /models.
This process binds to 127.0.0.1 only. Do not point it at a public address.
The Codex desktop app reads model_catalog_url from the main config.toml.
"""

from __future__ import annotations

import argparse
import http.server
import os
import socketserver
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))


class CatalogHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self) -> None:  # noqa: N802 - stdlib handler name
        path = self.path.split("?", 1)[0].rstrip("/")
        if path not in ("/codex/models", "/models"):
            self.send_response(404)
            self.end_headers()
            return
        catalog = os.path.join(ROOT, "models.json")
        try:
            with open(catalog, "rb") as handle:
                body = handle.read()
        except OSError as exc:
            data = str(exc).encode("utf-8")
            self.send_response(500)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt: str, *args: object) -> None:
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))


class CatalogServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def main() -> int:
    parser = argparse.ArgumentParser(description="Serve the Codex model catalog on localhost.")
    parser.add_argument("--port", type=int, default=8091)
    parser.add_argument("--host", default="127.0.0.1")
    args = parser.parse_args()
    if args.host not in ("127.0.0.1", "localhost", "::1"):
        parser.error("This catalog server only binds to localhost.")
    if args.port < 1 or args.port > 65535:
        parser.error("Port must be from 1 to 65535.")
    try:
        httpd = CatalogServer((args.host, args.port), CatalogHandler)
    except OSError as exc:
        sys.stderr.write(
            "catalog server could not listen on %s:%s: %s\n" % (args.host, args.port, exc)
        )
        return 1
    sys.stderr.write(
        "catalog server listening on http://%s:%s/codex/models\n" % (args.host, args.port)
    )
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        return 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
