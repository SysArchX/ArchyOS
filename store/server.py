#!/usr/bin/env python3
"""Small hardened HTTP server for the ArchyOS Store.

Serves exactly these URL shapes from ARCHY_STORE_ROOT:

    /catalog.json
    /catalog.json.sha256
    /packages/<safe-app-id>.tar.gz
    /updates/ui/ui-update.json
    /updates/ui/ui-update-<version>.tar.gz

Everything else returns 404, directory listings are disabled and CORS is never
wildcard: it is enabled only for exact origins listed in
ARCHY_STORE_CORS_ORIGIN (comma separated).

Environment:
    ARCHY_STORE_ROOT           web root (default: ./www beside this file)
    ARCHY_STORE_BIND           bind address (default: 0.0.0.0)
    ARCHY_STORE_PORT           port (default: 8090)
    ARCHY_STORE_CORS_ORIGIN    comma separated exact origins, no "*"
    ARCHY_STORE_LOG            rotating log file (default: ./server.log)
"""

import http.server
import logging
import logging.handlers
import os
import pathlib
import re
import socketserver
from urllib.parse import unquote, urlsplit

BASE = pathlib.Path(__file__).resolve().parent
ROOT = pathlib.Path(os.environ.get("ARCHY_STORE_ROOT", BASE / "www")).resolve()
BIND = os.environ.get("ARCHY_STORE_BIND", "0.0.0.0")
LOG_FILE = pathlib.Path(os.environ.get("ARCHY_STORE_LOG", BASE / "server.log"))

try:
    PORT = int(os.environ.get("ARCHY_STORE_PORT", "8090"))
    if not 1 <= PORT <= 65535:
        raise ValueError("fora da faixa")
except ValueError as exc:
    raise SystemExit("ARCHY_STORE_PORT invalido: %s" % exc) from exc

_CORS_RAW = [item.strip() for item in os.environ.get("ARCHY_STORE_CORS_ORIGIN", "").split(",")]
if any(item == "*" for item in _CORS_RAW):
    raise SystemExit("ARCHY_STORE_CORS_ORIGIN nao pode ser '*'; use origens exatas")
CORS_ORIGINS = tuple(item.rstrip("/") for item in _CORS_RAW if item)

CATALOG_RE = re.compile(r"^/catalog\.json$")
CATALOG_SHA_RE = re.compile(r"^/catalog\.json\.sha256$")
PACKAGE_RE = re.compile(r"^/packages/([A-Za-z0-9][A-Za-z0-9._-]*)\.tar\.gz$")
UI_UPDATE_RE = re.compile(
    r"^/updates/ui/(ui-update\.json|ui-update-[A-Za-z0-9][A-Za-z0-9._-]*\.tar\.gz)$"
)


def setup_logging():
    logger = logging.getLogger("archy-store")
    logger.setLevel(logging.INFO)
    logger.handlers.clear()
    logger.propagate = False
    try:
        LOG_FILE.parent.mkdir(parents=True, exist_ok=True)
        handler = logging.handlers.RotatingFileHandler(
            LOG_FILE, maxBytes=1024 * 1024, backupCount=3, encoding="utf-8"
        )
    except OSError as exc:
        print("[archy-store] log indisponivel (%s); usando stderr" % exc, flush=True)
        handler = logging.StreamHandler()
    handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
    logger.addHandler(handler)
    return logger


LOGGER = setup_logging()


class Handler(http.server.SimpleHTTPRequestHandler):
    server_version = "ArchyStore/1.0"

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def allowed_target(self):
        """Map a request to a whitelisted file, or return None."""
        path = unquote(urlsplit(self.path).path)
        if CATALOG_RE.fullmatch(path):
            return ROOT / "catalog.json"
        if CATALOG_SHA_RE.fullmatch(path):
            return ROOT / "catalog.json.sha256"
        match = PACKAGE_RE.fullmatch(path)
        if match:
            return ROOT / "packages" / (match.group(1) + ".tar.gz")
        match = UI_UPDATE_RE.fullmatch(path)
        if match:
            return ROOT / "updates" / "ui" / match.group(1)
        return None

    def translate_path(self, path):
        # SimpleHTTPRequestHandler calls this again in send_head(); returning
        # the validated target prevents symlink/URL tricks from escaping ROOT.
        target = self.allowed_target()
        return str(target) if target is not None else ""

    def guard(self):
        target = self.allowed_target()
        if target is None or not target.is_file():
            self.send_error(http.server.HTTPStatus.NOT_FOUND, "Not Found")
            return None
        return target

    def do_GET(self):
        if self.guard() is not None:
            super().do_GET()

    def do_HEAD(self):
        if self.guard() is not None:
            super().do_HEAD()

    def do_OPTIONS(self):
        if self.allowed_target() is None:
            self.send_error(http.server.HTTPStatus.NOT_FOUND, "Not Found")
            return
        self.send_response(http.server.HTTPStatus.NO_CONTENT)
        self.send_header("Access-Control-Max-Age", "600")
        self.end_headers()

    def list_directory(self, path):
        self.send_error(http.server.HTTPStatus.FORBIDDEN, "Directory listing disabled")
        return None

    def end_headers(self):
        origin = self.headers.get("Origin", "")
        if origin and origin.rstrip("/") in CORS_ORIGINS:
            self.send_header("Access-Control-Allow-Origin", origin.rstrip("/"))
            self.send_header("Vary", "Origin")
            self.send_header("Access-Control-Allow-Methods", "GET, HEAD, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()

    def address_string(self):
        return self.client_address[0]

    def log_message(self, fmt, *args):
        LOGGER.info("%s - %s", self.address_string(), fmt % args)


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    LOGGER.info("root=%s bind=%s port=%s cors=%s", ROOT, BIND, PORT, CORS_ORIGINS or "disabled")
    with Server((BIND, PORT), Handler) as httpd:
        httpd.serve_forever()


if __name__ == "__main__":
    main()
