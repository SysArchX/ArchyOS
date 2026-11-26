import functools
import os
import shutil
import threading
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


def human_size(size):
    if size < 1024:
        return f"{size} B"
    if size < 1024 ** 2:
        return f"{size / 1024:.0f} KB"
    return f"{size / (1024 ** 2):.1f} MB"


class _QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


class ShareServer:
    """Serves a folder over HTTP for the 'Compartilhar via Wi-Fi' feature."""

    def __init__(self):
        self.httpd = None
        self.thread = None
        self.path = None
        self.port = 8080

    def start(self, path, port=8080):
        self.stop()
        handler = functools.partial(_QuietHandler, directory=path)
        last_error = None
        for candidate in (port, port + 1, port + 2, 8899):
            try:
                httpd = ThreadingHTTPServer(("0.0.0.0", candidate), handler)
            except OSError as exc:
                last_error = exc
                continue
            httpd.daemon_threads = True
            self.httpd = httpd
            self.port = candidate
            self.path = path
            self.thread = threading.Thread(target=httpd.serve_forever, daemon=True)
            self.thread.start()
            return True, candidate
        self.httpd = None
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

    @property
    def running(self):
        return self.httpd is not None


def list_dir(path):
    items = []
    try:
        with os.scandir(path) as entries:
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
                "path": path,
            }
        )
    return items


def read_text(path, limit=200_000):
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as handle:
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
    target = os.path.join(path, name.strip())
    if not name.strip():
        raise ValueError("Informe um nome")
    os.makedirs(target, exist_ok=False)
    return target


def rename(path, new_name):
    new_name = new_name.strip()
    if not new_name:
        raise ValueError("Informe um nome")
    target = os.path.join(os.path.dirname(path), new_name)
    os.rename(path, target)
    return target


def remove(path):
    if os.path.isdir(path) and not os.path.islink(path):
        shutil.rmtree(path)
    else:
        os.remove(path)
