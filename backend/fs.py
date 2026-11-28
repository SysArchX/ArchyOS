"""File browsing helpers and the token-protected Wi-Fi share server."""

from __future__ import annotations

import os
import pathlib
import re
import secrets
import shutil
import threading
import urllib.parse
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

from .config import APP_DIR, DATA_DIR
from .securefs import UnsafeInput, safe_subpath, valid_filename

NAME_RE = re.compile(r"^[^/\\\x00]{1,120}$")


def human_size(size):
    if size < 1024:
        return f"{size} B"
    if size < 1024 ** 2:
        return f"{size / 1024:.0f} KB"
    return f"{size / (1024 ** 2):.1f} MB"


def _fs_root(path):
    return path.parent == path


def forbidden_path(path):
    """Never expose the filesystem root, /root, or a drive root."""
    resolved = pathlib.Path(path).resolve()
    if _fs_root(resolved):
        return True
    if os.name != "nt":
        root_home = pathlib.Path("/root")
        if resolved == root_home or root_home in resolved.parents:
            return True
    return False


def allowed_roots():
    roots = [APP_DIR, DATA_DIR]
    home = pathlib.Path.home()
    if not forbidden_path(home):
        roots.append(home)
    if os.name != "nt":
        for candidate in ("/home", "/media", "/run/media", "/mnt"):
            path = pathlib.Path(candidate)
            if path.exists() and not forbidden_path(path):
                roots.append(path)
    elif pathlib.Path("C:\\Users").exists():
        roots.append(pathlib.Path("C:\\Users"))
    return roots


def ensure_allowed(path):
    """Resolve *path* and require it to live below an allowlisted root."""
    candidate = pathlib.Path(path)
    if not candidate.is_absolute():
        raise UnsafeInput("caminho relativo nao permitido")
    resolved = candidate.resolve()
    if forbidden_path(resolved):
        raise UnsafeInput("pasta do sistema nao permitida")
    for root in allowed_roots():
        root = root.resolve()
        if resolved == root or root in resolved.parents:
            return resolved
    raise UnsafeInput("caminho fora das pastas permitidas")


def _share_handler(root, token):
    base = root.resolve()

    class Handler(SimpleHTTPRequestHandler):
        server_version = "ArchyShare/1.0"

        def __init__(self, *args, **kwargs):
            kwargs.pop("directory", None)
            super().__init__(*args, directory=str(base), **kwargs)

        def log_message(self, *args):
            pass

        def end_headers(self):
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            super().end_headers()

        def _authorized(self):
            query = urllib.parse.parse_qs(
                urllib.parse.urlsplit(self.path).query, keep_blank_values=False
            )
            supplied = query.get("t", [""])[0] or self.headers.get("X-Archy-Token", "")
            return bool(token) and secrets.compare_digest(supplied, token)

        def _deny(self):
            self.send_error(403, "token invalido")

        def do_GET(self):
            if not self._authorized():
                self._deny()
                return
            super().do_GET()

        def do_HEAD(self):
            if not self._authorized():
                self._deny()
                return
            super().do_HEAD()

        def translate_path(self, path):
            relative = urllib.parse.unquote(urllib.parse.urlsplit(path).path).lstrip("/")
            if relative in ("", "."):
                return str(base)
            try:
                candidate = safe_subpath(base, relative)
                ensure_allowed(candidate)
            except UnsafeInput:
                raise PermissionError("fora da raiz compartilhada")
            return str(candidate)

    return Handler


class ShareServer:
    """Serves an allowlisted folder over HTTP behind a random URL token."""

    def __init__(self):
        self.httpd = None
        self.thread = None
        self.path = None
        self.port = 8080
        self.token = ""

    def start(self, path, port=8080):
        self.stop()
        try:
            root = ensure_allowed(path)
        except UnsafeInput as exc:
            return False, str(exc)
        token = secrets.token_urlsafe(15)
        handler = _share_handler(root, token)
        last_error = None
        for candidate in (int(port), int(port) + 1, int(port) + 2, 8899):
            try:
                httpd = ThreadingHTTPServer(("0.0.0.0", candidate), handler)
            except OSError as exc:
                last_error = exc
                continue
            httpd.daemon_threads = True
            httpd.archy_token = token
            httpd.allow_reuse_address = True
            self.httpd = httpd
            self.port = candidate
            self.path = str(root)
            self.token = token
            self.thread = threading.Thread(target=httpd.serve_forever, daemon=True)
            self.thread.start()
            return True, candidate
        return False, str(last_error or "porta ocupada")

    def stop(self):
        if self.httpd is not None:
            try:
                self.httpd.shutdown()
                self.httpd.server_close()
            except Exception:
                pass
        self.httpd = None
        self.thread = None
        self.path = None
        self.token = ""

    @property
    def running(self):
        return self.httpd is not None


def list_dir(path):
    items = []
    try:
        root = ensure_allowed(path)
        with os.scandir(root) as entries:
            ordered = sorted(
                entries, key=lambda e: (not e.is_dir(follow_symlinks=False), e.name.lower())
            )
            for entry in ordered:
                try:
                    is_dir = entry.is_dir(follow_symlinks=False)
                    size = 0 if is_dir else entry.stat(follow_symlinks=False).st_size
                except OSError:
                    is_dir, size = False, 0
                name = entry.name
                ext = "" if is_dir else os.path.splitext(name)[1].lstrip(".").lower()
                items.append(
                    {
                        "name": name,
                        "isDir": is_dir,
                        "size": "PASTA" if is_dir else human_size(size),
                        "bytes": size,
                        "ext": ext,
                        "path": entry.path,
                    }
                )
    except Exception as exc:
        items.append(
            {
                "name": f"Erro: {exc}",
                "isDir": False,
                "size": "ERR",
                "bytes": 0,
                "ext": "",
                "path": str(path),
            }
        )
    return items


def read_text(path, limit=200_000):
    try:
        source = ensure_allowed(path)
        if not source.is_file() or source.is_symlink():
            return "[Não foi possível abrir: arquivo indisponível]"
        size = source.stat().st_size
        with source.open("rb") as handle:
            chunk = handle.read(min(size, limit))
        if b"\x00" in chunk:
            return f"[Arquivo binário · {human_size(size)}]"
        text = chunk.decode("utf-8", errors="replace")
        if size > limit:
            text += f"\n\n… arquivo truncado ({human_size(size)})"
        return text
    except Exception as exc:
        return f"[Não foi possível abrir: {exc}]"


def make_dir(path, name):
    name = str(name or "").strip()
    if not NAME_RE.fullmatch(name) or name in (".", ".."):
        raise ValueError("Nome invalido")
    parent = ensure_allowed(path)
    target = safe_subpath(parent, name)
    if target.exists():
        raise FileExistsError(name)
    target.mkdir(parents=False)
    return str(target)


def rename(path, new_name):
    new_name = str(new_name or "").strip()
    if not NAME_RE.fullmatch(new_name) or new_name in (".", ".."):
        raise ValueError("Nome invalido")
    source = ensure_allowed(path)
    target = safe_subpath(source.parent, new_name)
    if target.exists():
        raise FileExistsError(new_name)
    source.rename(target)
    return str(target)


def remove(path):
    target = ensure_allowed(path)
    if forbidden_path(target) or target in [root.resolve() for root in allowed_roots()]:
        raise UnsafeInput("remocao nao permitida")
    if target.is_dir() and not target.is_symlink():
        shutil.rmtree(target)
    else:
        target.unlink()


def valid_name(name):
    return bool(NAME_RE.fullmatch(str(name or ""))) and str(name) not in (".", "..")
