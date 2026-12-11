#!/usr/bin/env python3
"""Static preview server for the repository.

Behaves like `python -m http.server`, except the root path `/` serves the
game menu (games.html) instead of the platformer, so both games are one
click away. Every other path is served unchanged.

Usage:
    python3 tools/preview_server.py [port]   # default 8000
"""

from __future__ import annotations

import sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


class MenuHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def do_GET(self) -> None:
        if self.path.split("?")[0] in ("/", "/index.htm"):
            self.path = "/games.html"
        super().do_GET()


def main() -> int:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8000
    server = ThreadingHTTPServer(("0.0.0.0", port), MenuHandler)
    print(f"serving {ROOT} on http://0.0.0.0:{port}  (root opens the game menu)")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
