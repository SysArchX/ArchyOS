"""Local feature services behind the generic hosted-app contract.

The shell exposes one QML template for every hosted app.  This module supplies
the data and the small, validated action set used by that template.  Everything
works offscreen: external services (IMAP/SMTP, aria2, pacman) are opt-in and
fall back to cached simulation instead of blocking the UI thread.
"""

from __future__ import annotations

import datetime
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import time
import urllib.parse
import urllib.request

from .config import APP_DIR, DATA_DIR
from .fs import allowed_roots, ensure_allowed
from .securefs import (
    UnsafeInput,
    atomic_write_json,
    read_json,
    safe_subpath,
    valid_package,
)

STORE = DATA_DIR / "apps"

_EMAIL_RE = re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]{2,}$")
_HOST_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9.-]{0,253}$")
_URL_RE = re.compile(r"^https?://[^\s]+$", re.I)
_MAGNET_RE = re.compile(r"^magnet:\?xt=urn:btih:[A-Za-z0-9]{32,40}", re.I)
_ALGO_RE = re.compile(r"^[a-z0-9_]{3,16}$")
_IMAGE_EXT = frozenset({".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".heic"})
_AUDIO_EXT = frozenset({".mp3", ".ogg", ".oga", ".wav", ".flac", ".m4a", ".opus"})
_COLOR_WORDS = (
    (60, 55, 50, "quente"),
    (70, 80, 150, "frio"),
    (80, 130, 80, "verde"),
    (170, 170, 170, "claro"),
    (40, 40, 45, "escuro"),
)


def text(value, limit=160):
    """Compact, printable text for values that cross into QML."""
    return str(value or "").strip()[:limit]


def payload(value):
    """Accept a JSON string from QML or a plain dict from Python callers."""
    if isinstance(value, dict):
        return value
    try:
        parsed = json.loads(str(value or "{}"))
    except (TypeError, ValueError):
        return {}
    return parsed if isinstance(parsed, dict) else {}


def rows(items):
    """Normalise webdata-style items into generic contract rows."""
    result = []
    for item in items if isinstance(items, (list, tuple)) else []:
        if not isinstance(item, dict):
            continue
        result.append(
            {
                "id": text(item.get("id") or item.get("title") or len(result))[:80],
                "label": text(item.get("label") or item.get("title")),
                "value": text(item.get("value")),
                "icon": text(item.get("icon") or "chevron", 40),
                "action": text(item.get("action") or "none", 40),
            }
        )
    return result


def section(title, items):
    return {"title": text(title, 80), "rows": rows(items)}


def shell_data(app_id, title, subtitle, sections, actions, empty=""):
    return {
        "title": text(title, 80),
        "subtitle": text(subtitle, 160),
        "empty": text(empty, 160),
        "sections": list(sections or []),
        "actions": list(actions or []),
    }


def _action(identifier, label, style="normal"):
    return {
        "id": str(identifier),
        "label": text(label, 80),
        "style": style if style in ("primary", "destructive", "normal") else "normal",
    }


def _read(name, default):
    try:
        path = safe_subpath(STORE, f"{name}.json")
    except UnsafeInput:
        return dict(default) if isinstance(default, dict) else default
    value, ok = read_json(path, None)
    if not ok or not isinstance(value, dict):
        return dict(default) if isinstance(default, dict) else default
    return value


def _write(name, value):
    try:
        atomic_write_json(safe_subpath(STORE, f"{name}.json"), value)
        return True
    except (OSError, UnsafeInput, TypeError, ValueError):
        return False


def _new_id(prefix):
    return f"{prefix}-{int(time.time() * 1000)}-{hashlib.sha256(os.urandom(6)).hexdigest()[:6]}"


def _media_files(extensions, folders, limit=120, max_bytes=24 * 1024 * 1024):
    """Enumerate a small, bounded set of local media files."""
    seen = set()
    found = []
    roots = []
    home = pathlib.Path.home()
    for folder in folders:
        roots.append(home / folder)
    roots.append(DATA_DIR / "media")
    for root in roots:
        try:
            root = root.resolve()
            if not any(root == allowed or allowed in root.parents for allowed in allowed_roots()):
                continue
            for entry in sorted(root.rglob("*")):
                if len(found) >= limit:
                    break
                if not entry.is_file() or entry.suffix.lower() not in extensions:
                    continue
                try:
                    if entry.stat().st_size > max_bytes:
                        continue
                except OSError:
                    continue
                key = str(entry).lower()
                if key in seen:
                    continue
                seen.add(key)
                found.append(entry)
        except (OSError, ValueError):
            continue
    return found


def _rpc(endpoint, method, params, timeout=1.5):
    """Tiny aria2 JSON-RPC client.  Only explicit, validated endpoints."""
    parsed = urllib.parse.urlsplit(str(endpoint or ""))
    if parsed.scheme not in ("http", "https") or parsed.hostname not in (
        "127.0.0.1",
        "localhost",
        "::1",
    ):
        raise ValueError("endpoint aria2 invalido")
    body = json.dumps(
        {"jsonrpc": "2.0", "id": "archyos", "method": method, "params": params}
    ).encode("utf-8")
    request = urllib.request.Request(
        urllib.parse.urlunsplit((parsed.scheme, parsed.netloc, parsed.path or "/jsonrpc", "", "")),
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.loads(response.read(256 * 1024).decode("utf-8", "replace"))


def _can_run(executable):
    return bool(executable and shutil.which(executable))


# ----------------------------------------------------------------------
# mail
class MailService:
    """IMAP/SMTP account config with an always-available offline cache."""

    DEFAULT = {"accounts": [], "messages": [], "outbox": []}

    def __init__(self):
        self.data = _read("mail", self.DEFAULT)
        for key, value in self.DEFAULT.items():
            if not isinstance(self.data.get(key), list):
                self.data[key] = list(value)

    def accounts(self):
        result = []
        for item in self.data["accounts"]:
            if not isinstance(item, dict):
                continue
            result.append(
                {
                    "id": text(item.get("id"), 60),
                    "label": text(item.get("label") or item.get("email"), 80),
                    "email": text(item.get("email"), 120),
                    "host": text(item.get("host"), 120),
                    "port": int(item.get("port") or 993),
                    "user": text(item.get("user"), 120),
                    "live": bool(item.get("live", False)),
                    "lastSync": text(item.get("lastSync") or "nunca", 40),
                }
            )
        return result[:12]

    def messages(self):
        result = []
        for item in self.data["messages"] + self.data["outbox"]:
            if not isinstance(item, dict):
                continue
            result.append(
                {
                    "id": text(item.get("id"), 60),
                    "account": text(item.get("account"), 80),
                    "from": text(item.get("from"), 120),
                    "subject": text(item.get("subject"), 140),
                    "preview": text(item.get("preview"), 180),
                    "date": text(item.get("date") or "offline", 40),
                    "read": bool(item.get("read", False)),
                    "queued": bool(item.get("queued", False)),
                }
            )
        return result[-60:]

    def add_account(self, raw):
        info = payload(raw)
        email = text(info.get("email") or info.get("user"))
        host = text(info.get("host") or info.get("imap"))
        user = text(info.get("user") or email)
        password = str(info.get("password") or "")
        if not _EMAIL_RE.fullmatch(email) or not _HOST_RE.fullmatch(host) or not user:
            return False
        try:
            port = int(info.get("port") or 993)
        except (TypeError, ValueError):
            return False
        if not 1 <= port <= 65535:
            return False
        account = {
            "id": _new_id("mail"),
            "label": text(info.get("label") or email, 80),
            "email": email,
            "host": host,
            "smtp": text(info.get("smtp") or host, 120),
            "port": port,
            "smtpPort": int(info.get("smtpPort") or 587),
            "user": user,
            # Passwords stay on disk with 0600 permissions; never exported to QML.
            "password": password[:256],
            "live": bool(info.get("live", False)),
            "lastSync": "nunca",
        }
        self.data["accounts"] = [a for a in self.data["accounts"] if isinstance(a, dict)][:11]
        self.data["accounts"].append(account)
        return _write("mail", self.data)

    def _offline_seed(self):
        if self.data["messages"]:
            return
        self.data["messages"] = [
            {
                "id": "offline-1",
                "account": "cache local",
                "from": "ArchyOS Mail",
                "subject": "Caixa de entrada offline",
                "preview": "Conecte uma conta para sincronizar mensagens reais.",
                "date": time.strftime("%d/%m"),
                "read": True,
                "queued": False,
            }
        ]
        _write("mail", self.data)

    def sync(self):
        self._offline_seed()
        for account in self.data["accounts"]:
            if not isinstance(account, dict) or not account.get("live"):
                continue
            try:
                import email.policy
                import imaplib
                from email.parser import BytesParser

                client = imaplib.IMAP4_SSL(
                    str(account["host"]), int(account.get("port") or 993), timeout=3
                )
                try:
                    client.login(str(account["user"]), str(account.get("password") or ""))
                    client.select("INBOX", readonly=True)
                    _, items = client.search(None, "ALL")
                    for number in (items or [b""])[0].split()[-10:]:
                        _, raw = client.fetch(number, "(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])")
                        block = raw[0][1] if raw and isinstance(raw[0], (tuple, list)) else b""
                        header = BytesParser(policy=email.policy.default).parsebytes(block or b"")
                        self.data["messages"].append(
                            {
                                "id": _new_id("msg"),
                                "account": text(account.get("email"), 80),
                                "from": text(header.get("From"), 120),
                                "subject": text(header.get("Subject"), 140),
                                "preview": "",
                                "date": text(header.get("Date"), 40),
                                "read": True,
                                "queued": False,
                            }
                        )
                    account["lastSync"] = time.strftime("%H:%M")
                finally:
                    try:
                        client.logout()
                    except Exception:
                        pass
            except Exception:
                account["lastSync"] = "offline"
        self.data["messages"] = self.data["messages"][-60:]
        return _write("mail", self.data)

    def send(self, raw):
        info = payload(raw)
        account = None
        account_id = text(info.get("account"))
        for candidate in self.data["accounts"]:
            if isinstance(candidate, dict) and candidate.get("id") == account_id:
                account = candidate
                break
        if account is None and self.data["accounts"]:
            account = self.data["accounts"][0]
        to = info.get("to")
        to_list = [to] if isinstance(to, str) else (to if isinstance(to, list) else [])
        recipients = [text(item) for item in to_list[:10]]
        subject = text(info.get("subject"), 140)
        body = text(info.get("body") or info.get("message"), 8000)
        if not recipients or not all(_EMAIL_RE.fullmatch(item) for item in recipients):
            return False
        if not subject:
            return False
        if account and account.get("live") and info.get("online", True):
            try:
                import smtplib
                from email.message import EmailMessage

                message = EmailMessage()
                message["From"] = str(account.get("email") or account.get("user"))
                message["To"] = ", ".join(recipients)
                message["Subject"] = subject
                message.set_content(body)
                port = int(account.get("smtpPort") or 587)
                client = (
                    smtplib.SMTP_SSL(str(account.get("smtp")), port, timeout=3)
                    if port == 465
                    else smtplib.SMTP(str(account.get("smtp")), port, timeout=3)
                )
                try:
                    if port != 465:
                        client.starttls()
                    client.login(str(account.get("user")), str(account.get("password") or ""))
                    client.send_message(message)
                finally:
                    try:
                        client.quit()
                    except Exception:
                        pass
                return True
            except Exception:
                pass  # fall through to the offline outbox
        self.data["outbox"].append(
            {
                "id": _new_id("out"),
                "account": text(account.get("email") if account else "sem conta", 80),
                "from": text(account.get("email") if account else "local", 120),
                "subject": subject,
                "preview": body[:160],
                "date": time.strftime("%H:%M"),
                "read": True,
                "queued": True,
            }
        )
        self.data["outbox"] = self.data["outbox"][-30:]
        return _write("mail", self.data)

    def view(self):
        return shell_data(
            "mail",
            "E-mail",
            f"{len(self.accounts())} conta(s) · {len(self.messages())} mensagem(ns) em cache",
            [
                section(
                    "Contas",
                    [
                        {
                            "title": a["label"],
                            "subtitle": a["email"] + (" · online" if a["live"] else " · offline"),
                            "value": a["lastSync"],
                        }
                        for a in self.accounts()
                    ],
                ),
                section(
                    "Caixa de entrada",
                    [
                        {
                            "title": m["subject"],
                            "subtitle": m["from"] + (" · na fila" if m["queued"] else ""),
                            "value": m["date"],
                        }
                        for m in self.messages()[:20]
                    ],
                ),
            ],
            [
                _action("add-account", "Adicionar conta", "primary"),
                _action("sync", "Sincronizar"),
                _action("send", "Enviar", "primary"),
            ],
            "Nenhuma mensagem em cache. Sincronize para baixar os cabeçalhos.",
        )


# ----------------------------------------------------------------------
# browser
class BrowserService:
    DEFAULT = {
        "home": "https://www.archyos.local/start",
        "bookmarks": [
            {"id": "bm-1", "label": "ArchyOS", "url": "https://www.archyos.local/start"},
            {"id": "bm-2", "label": "Documentação", "url": "https://docs.archyos.local"},
        ],
        "history": [],
    }

    def __init__(self):
        self.data = _read("browser", self.DEFAULT)
        for key, value in self.DEFAULT.items():
            if key == "home":
                if not isinstance(self.data.get(key), str) or not _URL_RE.fullmatch(self.data[key]):
                    self.data[key] = value
            elif not isinstance(self.data.get(key), list):
                self.data[key] = list(value)

    @property
    def home(self):
        return str(self.data.get("home") or self.DEFAULT["home"])

    def bookmarks(self):
        result = []
        for item in self.data["bookmarks"][:60]:
            if not isinstance(item, dict) or not _URL_RE.fullmatch(str(item.get("url") or "")):
                continue
            result.append(
                {
                    "id": text(item.get("id"), 60),
                    "label": text(item.get("label") or item.get("url"), 80),
                    "url": text(item.get("url"), 240),
                }
            )
        return result

    def add_bookmark(self, url, label=""):
        url = text(url, 240)
        if not _URL_RE.fullmatch(url):
            return False
        self.data["bookmarks"] = [b for b in self.data["bookmarks"] if isinstance(b, dict)][:59]
        self.data["bookmarks"].append(
            {"id": _new_id("bm"), "label": text(label) or urllib.parse.urlsplit(url).netloc, "url": url}
        )
        return _write("browser", self.data)

    def remove_bookmark(self, identifier):
        identifier = text(identifier, 60)
        kept = [b for b in self.data["bookmarks"] if not (isinstance(b, dict) and b.get("id") == identifier)]
        if len(kept) == len(self.data["bookmarks"]):
            return False
        self.data["bookmarks"] = kept
        return _write("browser", self.data)

    def set_home(self, url):
        url = text(url, 240)
        if not _URL_RE.fullmatch(url):
            return False
        self.data["home"] = url
        return _write("browser", self.data)

    def search(self, query):
        query = text(query, 120)
        if not query:
            return []
        encoded = urllib.parse.quote_plus(query)
        results = [
            {
                "id": "search-1",
                "label": query,
                "value": f"https://duckduckgo.com/?q={encoded}",
                "action": "open",
            },
            {
                "id": "search-2",
                "label": f"Pesquisar {query} no ArchyOS",
                "value": self.home,
                "action": "open",
            },
        ]
        for entry in self.data["history"][-30:]:
            if isinstance(entry, dict) and query.lower() in str(entry.get("query") or "").lower():
                results.append(
                    {
                        "id": text(entry.get("id"), 60),
                        "label": text(entry.get("query"), 120),
                        "value": text(entry.get("url"), 240),
                        "action": "open",
                    }
                )
        self.data["history"] = (self.data["history"] + [{"id": _new_id("h"), "query": query, "url": results[0]["value"]}])[-30:]
        _write("browser", self.data)
        return results[:8]

    def view(self):
        return shell_data(
            "browser",
            "Navegador",
            f"Início: {self.home}",
            [
                section("Favoritos", [{"title": b["label"], "subtitle": b["url"], "value": "★"} for b in self.bookmarks()]),
                section("Início", [{"title": "Página inicial", "subtitle": self.home, "value": "abrir"}]),
            ],
            [
                _action("bookmark", "Adicionar favorito", "primary"),
                _action("remove-bookmark", "Remover favorito", "destructive"),
                _action("search", "Pesquisar", "primary"),
                _action("set-home", "Definir início"),
            ],
            "Nenhum favorito. Adicione um endereço http(s).",
        )


# ----------------------------------------------------------------------
# stopwatch / hash / tax
class StopwatchService:
    def __init__(self):
        saved = _read("stopwatch", {"elapsed": 0.0, "laps": [], "running": False})
        self._elapsed = float(saved.get("elapsed") or 0.0)
        self._laps = [text(item, 80) for item in saved.get("laps", []) if isinstance(item, str)][:40]
        self._running = False
        self._started = time.monotonic()

    def state(self):
        elapsed = self._elapsed + (time.monotonic() - self._started if self._running else 0.0)
        minutes, seconds = divmod(int(elapsed), 60)
        return {
            "running": self._running,
            "elapsedMs": int(elapsed * 1000),
            "text": f"{minutes:02d}:{seconds:02d}.{int((elapsed % 1) * 100):02d}",
            "laps": list(self._laps),
        }

    def _persist(self):
        return _write("stopwatch", {"elapsed": self._elapsed, "laps": self._laps, "running": False})

    def start(self):
        if self._running:
            return False
        self._running = True
        self._started = time.monotonic()
        return True

    def pause(self):
        if not self._running:
            return False
        self._elapsed += time.monotonic() - self._started
        self._running = False
        return self._persist()

    def reset(self):
        self._running = False
        self._elapsed = 0.0
        self._laps = []
        return self._persist()

    def lap(self):
        if not self._running:
            return False
        elapsed = self._elapsed + time.monotonic() - self._started
        self._laps = (self._laps + [f"Volta {len(self._laps) + 1}: {elapsed:.2f}s"])[-40:]
        return self._persist()

    def view(self):
        state = self.state()
        return shell_data(
            "Cronômetro",
            state["text"],
            "Cronômetro local com voltas persistidas",
            [
                section(
                    "Estado",
                    [
                        {"title": "Tempo", "subtitle": "cronômetro", "value": state["text"]},
                        {"title": "Estado", "subtitle": "execução", "value": "rodando" if state["running"] else "pausado"},
                    ],
                ),
                section("Voltas", [{"title": lap, "subtitle": "volta", "value": ""} for lap in state["laps"][-20:]]),
            ],
            [
                _action("start", "Iniciar", "primary"),
                _action("pause", "Pausar"),
                _action("lap", "Volta"),
                _action("reset", "Zerar", "destructive"),
            ],
        )


class HashService:
    ALGOS = ("md5", "sha1", "sha224", "sha256", "sha384", "sha512", "sha3_256", "blake2b", "blake2s")

    @staticmethod
    def _digest(algo, data):
        algo = text(algo, 16).lower()
        if not _ALGO_RE.fullmatch(algo) or algo not in HashService.ALGOS:
            return ""
        try:
            return hashlib.new(algo, data).hexdigest()
        except (ValueError, TypeError):
            return ""

    def hash_text(self, value, algo):
        return self._digest(algo, str(value or "").encode("utf-8", "replace"))

    def hash_file(self, path, algo):
        try:
            resolved = ensure_allowed(str(path or ""))
            digest = hashlib.new(text(algo, 16).lower())
        except (UnsafeInput, ValueError, TypeError):
            return ""
        if text(algo, 16).lower() not in self.ALGOS:
            return ""
        try:
            with resolved.open("rb") as stream:
                while True:
                    block = stream.read(1024 * 1024)
                    if not block:
                        break
                    digest.update(block)
        except OSError:
            return ""
        return digest.hexdigest()

    def view(self, last=None):
        return shell_data(
            "Gerador de Hash",
            "Resumos criptográficos locais",
            "Nove algoritmos · arquivos e texto",
            [
                section("Algoritmos", [{"title": algo, "subtitle": "hashlib", "value": "disponível"} for algo in self.ALGOS]),
                section("Último resultado", [{"title": last or "—", "subtitle": "resultado", "value": ""}]),
            ],
            [_action("hash-text", "Gerar do texto", "primary"), _action("hash-file", "Gerar do arquivo")],
        )


class TaxService:
    """Progressive monthly IRPF-style table used as a local simulation."""

    BRACKETS = (
        {"upTo": 2259.20, "rate": 0.0, "deduct": 0.0},
        {"upTo": 2826.65, "rate": 0.075, "deduct": 169.44},
        {"upTo": 3751.05, "rate": 0.15, "deduct": 381.44},
        {"upTo": 4664.68, "rate": 0.225, "deduct": 662.77},
        {"upTo": None, "rate": 0.275, "deduct": 896.00},
    )

    def brackets(self):
        return [
            {
                "id": f"faixa-{index + 1}",
                "upTo": item["upTo"],
                "rate": item["rate"],
                "deduct": item["deduct"],
                "label": (
                    f"até R$ {item['upTo']:.2f}"
                    if item["upTo"] is not None
                    else "acima de R$ 4.664,68"
                ),
            }
            for index, item in enumerate(self.BRACKETS)
        ]

    @staticmethod
    def _number(value, default=0.0, limit=1e9):
        try:
            return max(-limit, min(limit, float(value or 0)))
        except (TypeError, ValueError):
            return default

    def calculate(self, raw):
        info = payload(raw)
        gross = max(0.0, self._number(info.get("gross") or info.get("salary") or info.get("base")))
        deductions = max(0.0, self._number(info.get("deductions") or info.get("deduction")))
        dependents = max(0, min(20, int(self._number(info.get("dependents"), 0, 20))))
        base = max(0.0, gross - deductions - dependents * 189.59)
        rate, deduct = 0.0, 0.0
        for bracket in self.BRACKETS:
            if bracket["upTo"] is None or base <= bracket["upTo"]:
                rate, deduct = bracket["rate"], bracket["deduct"]
                break
        tax = max(0.0, base * rate - deduct)
        return {
            "gross": round(gross, 2),
            "deductions": round(deductions + dependents * 189.59, 2),
            "base": round(base, 2),
            "tax": round(tax, 2),
            "net": round(max(0.0, gross - deductions - tax), 2),
            "rate": round(rate * 100, 1),
            "effective": round((tax / gross * 100) if gross else 0.0, 1),
            "note": "simulação local · tabela progressiva mensal de referência",
        }

    def view(self, last=None):
        return shell_data(
            "Calculadora de Imposto",
            "IRPF · simulação local",
            "Tabela progressiva mensal de referência",
            [
                section("Faixas", [{"title": b["label"], "subtitle": f"{b['rate'] * 100:.1f}%", "value": f"-{b['deduct']:.2f}"} for b in self.brackets()]),
                section(
                    "Último cálculo",
                    [
                        {"title": "Bruto", "subtitle": "salário", "value": f"R$ {last.get('gross', 0):.2f}"} if last else {"title": "Bruto", "subtitle": "salário", "value": "—"},
                        {"title": "Imposto", "subtitle": f"{last.get('rate', 0):.1f}%", "value": f"R$ {last.get('tax', 0):.2f}"} if last else {"title": "Imposto", "subtitle": "—", "value": "—"},
                        {"title": "Líquido", "subtitle": "estimativa", "value": f"R$ {last.get('net', 0):.2f}"} if last else {"title": "Líquido", "subtitle": "—", "value": "—"},
                    ],
                ),
            ],
            [_action("calc", "Calcular", "primary")],
        )


# ----------------------------------------------------------------------
# pacman / torrent / downloader
PACKAGE_ALLOWLIST = frozenset(
    {
        "bash", "chromium", "curl", "docker", "ffmpeg", "firefox", "git",
        "gimp", "htop", "imagemagick", "libreoffice", "micro", "mpv",
        "nano", "networkmanager", "openssh", "python", "python-pip",
        "rsync", "thunderbird", "vlc", "wget", "wireguard-tools",
    }
)


class PackageService:
    DEFAULT = {"installed": [], "updates": [], "history": [], "live": False}

    def __init__(self):
        self.data = _read("pacman", self.DEFAULT)
        for key, value in self.DEFAULT.items():
            if key == "live":
                self.data[key] = bool(self.data.get(key, False))
            elif not isinstance(self.data.get(key), list):
                self.data[key] = list(value)
        if not self.data["installed"]:
            self.data["installed"] = sorted(PACKAGE_ALLOWLIST)[:12]
        if not self.data["updates"]:
            self.data["updates"] = ["firefox", "vlc", "python"]

    def packages(self):
        installed = [text(item, 60) for item in self.data["installed"] if isinstance(item, str)]
        updates = [text(item, 60) for item in self.data["updates"] if isinstance(item, str)]
        return [
            {
                "id": name,
                "name": name,
                "version": "instalado",
                "update": name in updates,
                "allowed": name in PACKAGE_ALLOWLIST,
            }
            for name in sorted(set(installed) | set(updates))[:80]
        ]

    def action(self, action, name=""):
        action = text(action, 20).lower()
        name = text(name, 60)
        if action == "refresh":
            if self.data["live"] and _can_run("pacman"):
                try:
                    subprocess.run(
                        ["pacman", "-Syy"], capture_output=True, text=True, timeout=20, check=False
                    )
                except (OSError, subprocess.SubprocessError):
                    return False
            self.data["updates"] = sorted(PACKAGE_ALLOWLIST)[:6]
            return _write("pacman", self.data)
        if action not in ("install", "remove", "simulate"):
            return False
        if not valid_package(name) or name not in PACKAGE_ALLOWLIST:
            return False
        if action == "install":
            if self.data["live"] and _can_run("pacman"):
                try:
                    result = subprocess.run(
                        ["pacman", "-S", "--noconfirm", name],
                        capture_output=True, text=True, timeout=60, check=False,
                    )
                    if result.returncode != 0:
                        return False
                except (OSError, subprocess.SubprocessError):
                    return False
            if name not in self.data["installed"]:
                self.data["installed"].append(name)
            self.data["updates"] = [item for item in self.data["updates"] if item != name]
        elif action == "remove":
            if self.data["live"] and _can_run("pacman"):
                try:
                    result = subprocess.run(
                        ["pacman", "-R", "--noconfirm", name],
                        capture_output=True, text=True, timeout=60, check=False,
                    )
                    if result.returncode != 0:
                        return False
                except (OSError, subprocess.SubprocessError):
                    return False
            self.data["installed"] = [item for item in self.data["installed"] if item != name]
        self.data["history"] = (self.data["history"] + [{"action": action, "name": name, "at": time.strftime("%H:%M")}])[-30:]
        return _write("pacman", self.data)

    def view(self):
        packages = self.packages()
        return shell_data(
            "Gerenciador pacman",
            f"{len(packages)} pacotes · {sum(1 for p in packages if p['update'])} atualizações",
            "allowlist local · operações simuladas por padrão",
            [
                section("Instalados", [{"title": p["name"], "subtitle": "instalado", "value": p["version"]} for p in packages if p["name"] in self.data["installed"]][:25]),
                section("Atualizáveis", [{"title": p["name"], "subtitle": "atualização disponível", "value": "↑"} for p in packages if p["update"]][:15]),
            ],
            [
                _action("refresh", "Atualizar lista", "primary"),
                _action("install", "Instalar", "primary"),
                _action("remove", "Remover", "destructive"),
            ],
            "Nenhum pacote na allowlist instalado.",
        )


class TransferService:
    """Shared aria2-backed queue with a simulated fallback."""

    def __init__(self, name, endpoint="http://127.0.0.1:6800/jsonrpc"):
        self.name = name
        self.data = _read(name, {"items": [], "endpoint": endpoint, "live": False})
        if not isinstance(self.data.get("items"), list):
            self.data["items"] = []
        self.data.setdefault("endpoint", endpoint)
        self.data["live"] = bool(self.data.get("live", False))

    def items(self):
        result = []
        for item in self.data["items"]:
            if not isinstance(item, dict):
                continue
            result.append(
                {
                    "id": text(item.get("id"), 60),
                    "name": text(item.get("name"), 160),
                    "uri": text(item.get("uri"), 240),
                    "progress": max(0, min(100, int(item.get("progress") or 0))),
                    "status": text(item.get("status") or "simulado", 30),
                    "paused": bool(item.get("paused", False)),
                }
            )
        return result[:60]

    def _find(self, identifier):
        return next(
            (item for item in self.data["items"] if isinstance(item, dict) and item.get("id") == identifier),
            None,
        )

    def _rpc_call(self, method, params):
        if not self.data["live"]:
            return None
        try:
            return _rpc(self.data["endpoint"], method, params)
        except Exception:
            self.data["live"] = False
            _write(self.name, self.data)
            return None

    def add(self, uri):
        uri = text(uri, 512)
        valid = (
            bool(_URL_RE.fullmatch(uri) and uri.lower().endswith(".torrent"))
            or bool(_MAGNET_RE.match(uri))
            if self.name == "torrent"
            else bool(_URL_RE.fullmatch(uri))
        )
        if not valid:
            return False
        item = {
            "id": _new_id("dl" if self.name == "downloader" else "tr"),
            "name": urllib.parse.unquote(urllib.parse.urlsplit(uri).path.rsplit("/", 1)[-1])[:120]
            or ("magnet" if uri.startswith("magnet:") else "download"),
            "uri": uri,
            "progress": 0,
            "status": "ativo",
            "paused": False,
        }
        response = self._rpc_call(
            "aria2.addUri" if self.name == "downloader" else "aria2.addUri", [[uri], {}]
        )
        try:
            item["gid"] = text((response or {}).get("result"), 60)
        except AttributeError:
            pass
        self.data["items"] = (self.data["items"] + [item])[-60:]
        return _write(self.name, self.data)

    def action(self, identifier, action):
        item = self._find(text(identifier, 60))
        if item is None:
            return False
        action = text(action, 20).lower()
        gid = item.get("gid")
        if action in ("pause", "resume", "remove"):
            if gid:
                method = {"pause": "aria2.pause", "resume": "aria2.resume", "remove": "aria2.remove"}[action]
                self._rpc_call(method, [gid])
            if action == "pause":
                item["paused"] = True
                item["status"] = "pausado"
            elif action == "resume":
                item["paused"] = False
                item["status"] = "ativo"
            else:
                item["status"] = "removido"
            return _write(self.name, self.data)
        if action == "retry" and item.get("status") == "removido":
            item["status"] = "ativo"
            item["progress"] = 0
            return _write(self.name, self.data)
        return False

    def advance(self):
        """Small deterministic progress step, called from the main timer."""
        changed = False
        for item in self.data["items"]:
            if not isinstance(item, dict) or item.get("paused") or item.get("status") != "ativo":
                continue
            progress = min(100, int(item.get("progress") or 0) + 1)
            if progress != item.get("progress"):
                item["progress"] = progress
                changed = True
            if progress >= 100:
                item["status"] = "concluído"
        if changed:
            _write(self.name, self.data)
        return changed

    def view(self, title, subtitle):
        return shell_data(
            title,
            subtitle,
            "Fila local · aria2 opcional via JSON-RPC",
            [
                section(
                    "Fila",
                    [
                        {
                            "title": i["name"],
                            "subtitle": i["status"] + (" · pausado" if i["paused"] else ""),
                            "value": f"{i['progress']}%",
                        }
                        for i in self.items()
                    ],
                )
            ],
            [
                _action("add", "Adicionar", "primary"),
                _action("pause", "Pausar"),
                _action("resume", "Retomar"),
                _action("remove", "Remover", "destructive"),
            ],
            "Fila vazia. Adicione uma URL para começar.",
        )


# ----------------------------------------------------------------------
# music / gallery / diagnostics
class MusicService:
    DEFAULT = {"queue": [], "current": "", "shuffle": False, "repeat": "off"}

    def __init__(self):
        self.data = _read("music", self.DEFAULT)
        if not isinstance(self.data.get("queue"), list):
            self.data["queue"] = []
        if not self.data["queue"]:
            self.data["queue"] = [
                {"id": "demo-1", "title": "Ambiente local", "artist": "ArchyOS", "duration": "3:12"},
                {"id": "demo-2", "title": "Lo-fi offscreen", "artist": "ArchyOS", "duration": "2:48"},
                {"id": "demo-3", "title": "Síntese Leve", "artist": "Web Audio", "duration": "4:05"},
            ]
        self.data["current"] = text(self.data.get("current"), 80)
        self.data["shuffle"] = bool(self.data.get("shuffle", False))
        if self.data.get("repeat") not in ("off", "all", "one"):
            self.data["repeat"] = "off"

    def queue(self):
        return [
            {
                "id": text(item.get("id"), 60),
                "title": text(item.get("title") or item.get("name"), 120),
                "artist": text(item.get("artist"), 120),
                "duration": text(item.get("duration"), 20),
                "current": item.get("id") == self.data["current"],
            }
            for item in self.data["queue"]
            if isinstance(item, dict)
        ][:80]

    def _persist(self):
        return _write("music", self.data)

    def scan(self):
        found = _media_files(_AUDIO_EXT, ("Music", "Músicas", "Downloads"), limit=60)
        known = {str(item.get("path") or "") for item in self.data["queue"] if isinstance(item, dict)}
        for path in found:
            key = str(path)
            if key in known:
                continue
            self.data["queue"].append(
                {
                    "id": _new_id("track"),
                    "title": path.stem[:120],
                    "artist": path.parent.name[:120],
                    "duration": "—",
                    "path": key,
                }
            )
        return self._persist()

    def play(self, identifier):
        identifier = text(identifier, 60)
        if not any(item.get("id") == identifier for item in self.queue()):
            return False
        self.data["current"] = identifier
        return self._persist()

    def _move(self, step):
        queue = self.queue()
        if not queue:
            return False
        index = next((i for i, item in enumerate(queue) if item["current"]), -1)
        if self.data["shuffle"] and len(queue) > 1:
            index = (index + step + len(queue)) % len(queue)
            if index == next((i for i, item in enumerate(queue) if item["current"]), -1):
                index = (index + (1 if step >= 0 else -1)) % len(queue)
        else:
            index = (index + step + len(queue)) % len(queue)
        self.data["current"] = queue[index]["id"]
        return self._persist()

    def next(self):
        return self._move(1)

    def prev(self):
        return self._move(-1)

    def shuffle(self, enabled):
        self.data["shuffle"] = bool(enabled)
        return self._persist()

    def repeat(self, mode):
        mode = text(mode, 10).lower()
        if mode not in ("off", "all", "one"):
            return False
        self.data["repeat"] = mode
        return self._persist()

    def view(self):
        queue = self.queue()
        return shell_data(
            "Música",
            f"{len(queue)} faixas · repetir {self.data['repeat']} · shuffle {'on' if self.data['shuffle'] else 'off'}",
            "Fila persistida localmente",
            [section("Fila", [{"title": item["title"], "subtitle": item["artist"], "value": "▶" if item["current"] else item["duration"]} for item in queue])],
            [
                _action("scan", "Buscar arquivos"),
                _action("next", "Próxima", "primary"),
                _action("prev", "Anterior"),
                _action("shuffle", "Embaralhar"),
                _action("repeat", "Repetir"),
            ],
            "Fila vazia.",
        )


class GalleryService:
    DEFAULT = {"clusters": [], "albums": [], "favorites": [], "lastScan": ""}

    def __init__(self):
        self.data = _read("gallery", self.DEFAULT)
        for key, value in self.DEFAULT.items():
            if not isinstance(self.data.get(key), list if key != "lastScan" else str):
                self.data[key] = value

    def clusters(self):
        return [
            {
                "id": text(item.get("id"), 60),
                "title": text(item.get("title"), 120),
                "subtitle": text(item.get("subtitle"), 160),
                "count": int(item.get("count") or 0),
                "kind": text(item.get("kind"), 30),
                "favorite": bool(item.get("favorite", False)),
                "path": text(item.get("path"), 240),
            }
            for item in self.data["clusters"]
            if isinstance(item, dict)
        ][:120]

    @staticmethod
    def _color_label(path):
        """Approximate colour bucket; this is not face recognition."""
        try:
            from PySide6.QtGui import QImage

            image = QImage.fromData(pathlib.Path(path).read_bytes()[:8 * 1024 * 1024])
            if image.isNull():
                return "neutro"
            small = image.scaled(1, 1)
            color = small.pixelColor(0, 0)
            r, g, b = color.red(), color.green(), color.blue()
        except Exception:
            digest = hashlib.sha256(str(path).encode("utf-8")).digest()
            r, g, b = digest[0], digest[1], digest[2]
        best, distance = "neutro", 1 << 30
        for cr, cg, cb, name in _COLOR_WORDS:
            value = abs(r - cr) + abs(g - cg) + abs(b - cb)
            if value < distance:
                best, distance = name, value
        return best

    @staticmethod
    def _jpeg_date(path):
        try:
            with pathlib.Path(path).open("rb") as stream:
                head = stream.read(65536)
        except OSError:
            return ""
        match = re.search(rb"(20\d\d):(\d\d):(\d\d) (\d\d):(\d\d):(\d\d)", head)
        return match.group(0).decode("ascii", "replace") if match else ""

    def scan(self):
        files = _media_files(_IMAGE_EXT, ("Pictures", "Imagens", "Fotos", "Downloads"), limit=120)
        favorites = {text(item, 240) for item in self.data["favorites"] if isinstance(item, str)}
        clusters, albums = [], {}
        for path in files:
            key = str(path)
            exif = self._jpeg_date(path) if path.suffix.lower() in (".jpg", ".jpeg") else ""
            stamp = datetime.datetime.fromtimestamp(path.stat().st_mtime)
            month = exif[:7].replace(":", "-") if exif else stamp.strftime("%Y-%m")
            color = self._color_label(path)
            album = path.parent.name[:80] or "álbum"
            albums.setdefault(album, 0)
            albums[album] += 1
            clusters.append(
                {
                    "id": hashlib.sha1(key.encode("utf-8", "replace")).hexdigest()[:12],
                    "title": path.stem[:120],
                    "subtitle": f"{album} · {color}" + (" · EXIF" if exif else ""),
                    "kind": color,
                    "month": month,
                    "count": 1,
                    "favorite": key in favorites,
                    "path": key,
                }
            )
        ordered = sorted(clusters, key=lambda item: (item["month"], item["title"]), reverse=True)
        self.data["clusters"] = ordered[:120]
        self.data["albums"] = [
            {"id": name, "title": name, "count": count} for name, count in sorted(albums.items())
        ][:40]
        self.data["lastScan"] = time.strftime("%H:%M")
        return _write("gallery", self.data)

    def toggle_favorite(self, identifier):
        target = next((item for item in self.clusters() if item["id"] == identifier), None)
        if target is None:
            return False
        for item in self.data["clusters"]:
            if isinstance(item, dict) and item.get("id") == identifier:
                item["favorite"] = not item.get("favorite", False)
                path = str(item.get("path") or "")
                if item["favorite"] and path not in self.data["favorites"]:
                    self.data["favorites"].append(path)
                elif not item["favorite"] and path in self.data["favorites"]:
                    self.data["favorites"].remove(path)
                return _write("gallery", self.data)
        return False

    def view(self):
        clusters = self.clusters()
        albums = [item for item in self.data["albums"] if isinstance(item, dict)]
        return shell_data(
            "Galeria",
            f"{len(clusters)} foto(s) · {sum(1 for c in clusters if c['favorite'])} favorito(s)",
            "Agrupamento local por data/EXIF/cor · sem reconhecimento facial",
            [
                section("Álbuns", [{"title": a.get("title"), "subtitle": "álbum local", "value": a.get("count")} for a in albums[:20]]),
                section("Fotos", [{"title": c["title"], "subtitle": c["subtitle"], "value": c["month"]} for c in clusters[:30]]),
            ],
            [
                _action("scan", "Verificar fotos", "primary"),
                _action("favorite", "Favoritar"),
            ],
            "Nenhuma foto indexada. Execute a verificação local.",
        )


class DiagnosticsService:
    """Process/connection snapshots with psutil when available."""

    def __init__(self):
        self.processes = []
        self.connections = []
        self.updated = "—"

    def refresh(self):
        processes, connections = [], []
        try:
            import psutil

            for proc in psutil.process_iter(["pid", "name", "cpu_percent", "memory_info"]):
                try:
                    info = proc.info
                    rss = (info.get("memory_info").rss if info.get("memory_info") else 0) // (1024 ** 2)
                    processes.append(
                        {
                            "id": f"pid-{info.get('pid')}",
                            "name": text(info.get("name"), 80),
                            "cpu": round(float(info.get("cpu_percent") or 0.0), 1),
                            "mem": f"{rss} MB",
                        }
                    )
                except Exception:
                    continue
            processes.sort(key=lambda item: item["cpu"], reverse=True)
            for conn in psutil.net_connections(kind="inet")[:40]:
                address = conn.laddr
                processes_seen = text(conn.pid if conn.pid else "sistema", 40)
                connections.append(
                    {
                        "id": f"conn-{len(connections)}",
                        "name": f"{text(address.ip if address else '', 60)}:{address.port if address else 0}",
                        "cpu": conn.status or "—",
                        "mem": processes_seen,
                    }
                )
        except Exception:
            processes = [
                {"id": "pid-1", "name": "archyos", "cpu": 1.2, "mem": "18 MB"},
                {"id": "pid-2", "name": "python", "cpu": 0.7, "mem": "24 MB"},
            ]
            connections = [
                {"id": "conn-1", "name": "127.0.0.1:6800", "cpu": "LISTEN", "mem": "aria2"},
                {"id": "conn-2", "name": "0.0.0.0:22", "cpu": "LISTEN", "mem": "ssh"},
            ]
        self.processes = processes[:30]
        self.connections = connections[:30]
        self.updated = time.strftime("%H:%M:%S")
        return True

    def view(self):
        return shell_data(
            "Diagnóstico",
            f"{len(self.processes)} processos · {len(self.connections)} conexões",
            f"Atualizado às {self.updated}",
            [
                section("Processos", [{"title": p["name"], "subtitle": p["mem"], "value": f"{p['cpu']}%"} for p in self.processes[:20]]),
                section("Rede", [{"title": c["name"], "subtitle": c["cpu"], "value": c["mem"]} for c in self.connections[:20]]),
            ],
            [_action("refresh", "Atualizar", "primary")],
            "Sem processos visíveis.",
        )


# ----------------------------------------------------------------------
# generic dispatcher
SIMPLE_APP_TITLES = {
    "weather": "Previsão do Tempo",
    "currency": "Conversor de Moedas",
    "tasks": "Tarefas",
    "qrcode": "QR Code",
    "textedit": "Editor de Texto",
    "rss": "Leitor RSS",
    "astronomy": "Astronomia",
    "zip": "Gerenciador ZIP",
    "vault": "Cofre de Senhas",
    "logs": "Visualizador de Logs",
    "ssh": "Cliente SSH",
    "ping": "Ping",
    "periodic": "Tabela Periódica",
    "temperature": "Temperatura",
}


class AppFeatureHub:
    """Owns every new service and maps generic actions to validated methods."""

    ALLOWED = {
        "mail": frozenset({"add-account", "sync", "send", "addAccount", "syncMail", "sendMail"}),
        "browser": frozenset({"bookmark", "add-bookmark", "remove-bookmark", "search", "set-home", "home"}),
        "stopwatch": frozenset({"start", "pause", "reset", "lap"}),
        "hashgen": frozenset({"hash-text", "hash-file"}),
        "taxcalc": frozenset({"calc", "calculate"}),
        "pacman": frozenset({"refresh", "install", "remove", "simulate"}),
        "torrent": frozenset({"add", "pause", "resume", "remove", "retry"}),
        "downloader": frozenset({"add", "pause", "resume", "remove", "retry"}),
        "processes": frozenset({"refresh"}),
        "music": frozenset({"scan", "play", "next", "prev", "shuffle", "repeat"}),
        "gallery": frozenset({"scan", "favorite"}),
    }
    ALLOWED.update({app_id: frozenset({"refresh"}) for app_id in SIMPLE_APP_TITLES})

    # Capability needed by each generic action.  None means a purely local,
    # non-privileged feature; the bridge still checks that the active app owns
    # the action.
    CAPABILITIES = {
        "mail": {"add-account": "network", "sync": "network", "send": "network",
                 "addAccount": "network", "syncMail": "network", "sendMail": "network"},
        "browser": {"bookmark": "files", "add-bookmark": "files", "remove-bookmark": "files",
                    "search": "network", "set-home": "files", "home": "files"},
        "stopwatch": {},
        "hashgen": {"hash-file": "files"},
        "taxcalc": {},
        "pacman": {"refresh": "system", "install": "system", "remove": "system", "simulate": "system"},
        "torrent": {key: "network" for key in ("add", "pause", "resume", "remove", "retry")},
        "downloader": {key: "network" for key in ("add", "pause", "resume", "remove", "retry")},
        "processes": {"refresh": "network"},
        "music": {},
        "gallery": {"scan": "files", "favorite": "files"},
        "weather": {"refresh": "network"},
        "currency": {"refresh": "network"},
        "tasks": {"refresh": "files"},
        "qrcode": {"refresh": "files"},
        "textedit": {"refresh": "files"},
        "rss": {"refresh": "network"},
        "astronomy": {"refresh": None},
        "zip": {"refresh": "files"},
        "vault": {"refresh": "vault"},
        "logs": {"refresh": "network"},
        "ssh": {"refresh": "terminal"},
        "ping": {"refresh": "network"},
        "periodic": {"refresh": None},
        "temperature": {"refresh": "network"},
    }

    def __init__(self):
        self.mail = MailService()
        self.browser = BrowserService()
        self.stopwatch = StopwatchService()
        self.hasher = HashService()
        self.tax = TaxService()
        self.packages = PackageService()
        self.torrent = TransferService("torrent")
        self.downloader = TransferService("downloader")
        self.music = MusicService()
        self.gallery = GalleryService()
        self.diagnostics = DiagnosticsService()
        self._hash_result = ""
        self._tax_result = None

    def capabilities(self, app_id, action):
        return self.CAPABILITIES.get(str(app_id), {}).get(str(action))

    def allowed(self, app_id, action):
        return str(action) in self.ALLOWED.get(str(app_id), frozenset())

    def advance(self):
        return self.torrent.advance() or self.downloader.advance()

    def data(self, app_id):
        app_id = text(app_id, 60)
        if app_id == "mail":
            return self.mail.view()
        if app_id == "browser":
            return self.browser.view()
        if app_id == "stopwatch":
            return self.stopwatch.view()
        if app_id == "hashgen":
            return self.hasher.view(self._hash_result)
        if app_id == "taxcalc":
            return self.tax.view(self._tax_result)
        if app_id == "pacman":
            return self.packages.view()
        if app_id == "torrent":
            return self.torrent.view("Cliente torrent", f"{len(self.torrent.items())} transferência(s)")
        if app_id == "downloader":
            return self.downloader.view("Downloader", f"{len(self.downloader.items())} download(s)")
        if app_id == "music":
            return self.music.view()
        if app_id == "gallery":
            return self.gallery.view()
        if app_id == "processes":
            return self.diagnostics.view()
        if app_id in SIMPLE_APP_TITLES:
            try:
                from . import webdata

                items = rows(webdata.static_items(app_id))
            except Exception:
                items = []
            return shell_data(
                SIMPLE_APP_TITLES[app_id],
                f"Dados locais de {SIMPLE_APP_TITLES[app_id]}",
                "Cache offline disponível",
                [section("Informações", items)],
                [_action("refresh", "Atualizar")],
                "Sem dados em cache.",
            )
        return shell_data(app_id or "App", "", "Nenhum dado disponível para este app.", [], [], "Nada para mostrar.")

    def handle(self, app_id, action, raw=""):
        """Run a pre-validated generic action.  Returns True on success."""
        app_id, action = text(app_id, 60), text(action, 40)
        info = payload(raw)
        if app_id == "mail":
            if action in ("add-account", "addAccount"):
                return self.mail.add_account(info)
            if action in ("sync", "syncMail"):
                return self.mail.sync()
            if action in ("send", "sendMail"):
                return self.mail.send(info)
        elif app_id == "browser":
            if action in ("bookmark", "add-bookmark"):
                return self.browser.add_bookmark(info.get("url") or info.get("value"), info.get("label") or info.get("title"))
            if action == "remove-bookmark":
                return self.browser.remove_bookmark(info.get("id") or info.get("value"))
            if action == "search":
                return bool(self.browser.search(info.get("q") or info.get("query") or info.get("text")))
            if action in ("set-home", "home"):
                return self.browser.set_home(info.get("url") or info.get("value"))
        elif app_id == "stopwatch":
            if action == "start":
                return self.stopwatch.start()
            if action == "pause":
                return self.stopwatch.pause()
            if action == "reset":
                return self.stopwatch.reset()
            if action == "lap":
                return self.stopwatch.lap()
        elif app_id == "hashgen":
            if action == "hash-text":
                self._hash_result = self.hasher.hash_text(
                    info.get("text") or info.get("value"), info.get("algo") or "sha256"
                )
                return bool(self._hash_result)
            if action == "hash-file":
                self._hash_result = self.hasher.hash_file(
                    info.get("path") or info.get("value"), info.get("algo") or "sha256"
                )
                return bool(self._hash_result)
        elif app_id == "taxcalc":
            if action in ("calc", "calculate"):
                self._tax_result = self.tax.calculate(info)
                return True
        elif app_id == "pacman":
            if action == "refresh":
                return self.packages.action("refresh")
            if action in ("install", "remove", "simulate"):
                return self.packages.action(action, info.get("name") or info.get("value"))
        elif app_id == "torrent":
            if action == "add":
                return self.torrent.add(info.get("uri") or info.get("url") or info.get("value"))
            return self.torrent.action(info.get("id") or info.get("torrent"), action)
        elif app_id == "downloader":
            if action == "add":
                return self.downloader.add(info.get("uri") or info.get("url") or info.get("value"))
            return self.downloader.action(info.get("id") or info.get("download"), action)
        elif app_id == "processes":
            if action == "refresh":
                return self.diagnostics.refresh()
        elif app_id == "music":
            if action == "scan":
                return self.music.scan()
            if action == "play":
                return self.music.play(info.get("id") or info.get("value"))
            if action == "next":
                return self.music.next()
            if action == "prev":
                return self.music.prev()
            if action == "shuffle":
                return self.music.shuffle(info.get("enabled", True))
            if action == "repeat":
                return self.music.repeat(info.get("mode") or info.get("value"))
        elif app_id == "gallery":
            if action == "scan":
                return self.gallery.scan()
            if action == "favorite":
                return self.gallery.toggle_favorite(info.get("id") or info.get("value"))
        elif app_id in SIMPLE_APP_TITLES and action == "refresh":
            return True
        return False
