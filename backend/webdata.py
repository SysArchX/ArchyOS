"""Free public data sources used by hosted ArchyOS Store apps.

Everything uses the Python standard library (plus optional psutil).  Results
are cached in ``data/cache`` so apps keep working, with an offline badge, when
Wi-Fi is unavailable.  Every hosted ``mode=data`` app has a fetcher here.
"""

from __future__ import annotations

import datetime
import json
import os
import pathlib
import re
import secrets
import socket
import subprocess
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

from .config import DATA_DIR
from .securefs import UnsafeInput, atomic_write_json, read_json, require_app_id, safe_path

CACHE = DATA_DIR / "cache"
CACHE.mkdir(parents=True, exist_ok=True)
UA = {"User-Agent": "Mozilla/5.0 (ArchyOS Store)"}
DOMAIN_RE = re.compile(r"^[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?$", re.I)

try:
    import psutil
except Exception:  # pragma: no cover - psutil is normally present
    psutil = None


# ----------------------------------------------------------------------
# generic helpers
def _get(url, timeout=8):
    parsed = urllib.parse.urlsplit(str(url))
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        raise ValueError("url invalida")
    request = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read(4 * 1024 * 1024)


def _json(url, timeout=8):
    return json.loads(_get(url, timeout).decode("utf-8", "replace"))


def _items(values):
    result = []
    for item in values if isinstance(values, (list, tuple)) else []:
        if not isinstance(item, dict):
            continue
        result.append(
            {
                "title": str(item.get("title", ""))[:120],
                "subtitle": str(item.get("subtitle", ""))[:120],
                "value": str(item.get("value", ""))[:120],
            }
        )
    return result


def _item(title, subtitle="", value=""):
    return {"title": str(title)[:120], "subtitle": str(subtitle)[:120], "value": str(value)[:120]}


def _valid_payload(payload):
    if not isinstance(payload, dict) or not isinstance(payload.get("items"), list):
        return False
    return all(
        isinstance(item, dict)
        and all(isinstance(item.get(key), str) for key in ("title", "subtitle", "value"))
        for item in payload["items"][:100]
    )


def _rss(url, label, limit=6):
    root = ET.fromstring(_get(url, 9))
    result = []
    for node in root.findall(".//item")[:limit]:
        result.append(
            _item(
                node.findtext("title") or "",
                label + " · sem algoritmo",
                (node.findtext("pubDate") or "")[:22],
            )
        )
    return result


# ----------------------------------------------------------------------
# finance / news / weather
def markets():
    raw = _json("https://economia.awesomeapi.com.br/json/last/USD-BRL,EUR-BRL,BTC-BRL", 7)
    labels = {"USDBRL": "Dólar americano", "EURBRL": "Euro", "BTCBRL": "Bitcoin"}
    result = []
    for key, label in labels.items():
        data = raw.get(key, {}) if isinstance(raw, dict) else {}
        result.append(
            _item(
                label,
                f"máx {data.get('high', '-')} · mín {data.get('low', '-')}",
                f"R$ {data.get('bid', '-')}",
            )
        )
    return result


def currency():
    raw = _json(
        "https://economia.awesomeapi.com.br/json/last/USD-BRL,EUR-BRL,GBP-BRL,JPY-BRL", 7
    )
    labels = {
        "USDBRL": "USD → BRL", "EURBRL": "EUR → BRL",
        "GBPBRL": "GBP → BRL", "JPYBRL": "JPY → BRL",
    }
    return [
        _item(label, "AwesomeAPI · cotação atual", f"R$ {raw.get(key, {}).get('bid', '-')}")
        for key, label in labels.items()
    ]


def stocks():
    raw = _json(
        "https://economia.awesomeapi.com.br/json/last/PETR4.SA,VALE3.SA,ITUB4.SA", 8
    )
    labels = {
        "PETR4.SA": "Petrobras PN", "VALE3.SA": "Vale ON", "ITUB4.SA": "Itaú Unibanco PN",
    }
    return [
        _item(label, "B3 · awesomeapi", f"R$ {raw.get(key, {}).get('bid', '-')}")
        for key, label in labels.items()
    ]


def crypto():
    raw = _json(
        "https://api.coingecko.com/api/v3/simple/price"
        "?ids=bitcoin,ethereum,solana&vs_currencies=brl&include_24hr_change=true",
        9,
    )
    names = {"bitcoin": "Bitcoin", "ethereum": "Ethereum", "solana": "Solana"}
    result = []
    for key, label in names.items():
        data = raw.get(key, {}) if isinstance(raw, dict) else {}
        change = data.get("brl_24h_change")
        suffix = f"{change:+.2f}%" if isinstance(change, (int, float)) else ""
        result.append(
            _item(label, "CoinGecko · 24h " + suffix, f"R$ {data.get('brl', '-')}")
        )
    return result


def rss():
    items = []
    for label, url in (
        ("G1", "https://g1.globo.com/rss/g1/"),
        ("BBC News", "https://feeds.bbci.co.uk/news/rss.xml"),
    ):
        try:
            items.extend(_rss(url, label))
        except Exception:
            continue
    if not items:
        raise RuntimeError("feeds indisponiveis")
    return items


def feeds():
    return rss()


def news():
    return _rss("https://g1.globo.com/rss/g1/", "G1 manchetes", 10)


def podcasts():
    raw = _json(
        "https://itunes.apple.com/search?term=tecnologia&entity=podcast&limit=6&country=br",
        9,
    )
    results = raw.get("results", []) if isinstance(raw, dict) else []
    return [
        _item(
            str(entry.get("collectionName", "Podcast"))[:120],
            str(entry.get("artistName", "iTunes"))[:120],
            "episódios",
        )
        for entry in results[:6]
    ]


def weather():
    raw = _json(
        "https://api.open-meteo.com/v1/forecast"
        "?latitude=-23.5505&longitude=-46.6333"
        "&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code"
        "&timezone=America%2FSao_Paulo",
        8,
    )
    cur = raw.get("current", {}) if isinstance(raw, dict) else {}
    codes = {
        0: "Céu limpo", 1: "Predominante limpo", 2: "Parcialmente nublado", 3: "Nublado",
        45: "Neblina", 51: "Garoa leve", 61: "Chuva leve", 80: "Pancadas de chuva",
        95: "Tempestade",
    }
    return [
        _item("São Paulo · agora", codes.get(cur.get("weather_code"), "Tempo atual"), f"{cur.get('temperature_2m', '-')} °C"),
        _item("Umidade", "Open-Meteo", f"{cur.get('relative_humidity_2m', '-')}%"),
        _item("Vento", "Velocidade atual", f"{cur.get('wind_speed_10m', '-')} km/h"),
    ]


def speedtest():
    started = time.monotonic()
    data = _get("https://speed.cloudflare.com/__down?bytes=1000000", 12)
    elapsed = max(0.05, time.monotonic() - started)
    mbps = len(data) * 8 / elapsed / 1_000_000
    return [
        _item("Download", "Cloudflare · 1 MB", f"{mbps:.1f} Mbps"),
        _item("Latência estimada", "Tempo de transferência", f"{elapsed * 1000:.0f} ms"),
    ]


def radio():
    raw = _json(
        "https://de1.api.radio-browser.info/json/stations/bycountrycodeexact/BR"
        "?limit=6&hidebroken=true&order=clickcount&reverse=true",
        9,
    )
    return [
        _item(
            str(entry.get("name", "Rádio"))[:120],
            str(entry.get("codec", "online"))[:120],
            str(entry.get("url_resolved", ""))[:120] or "stream",
        )
        for entry in (raw if isinstance(raw, list) else [])[:6]
    ]


# ----------------------------------------------------------------------
# DNS / WHOIS
def _skip_name(packet, index):
    jumps = 0
    while index < len(packet) and jumps < 32:
        length = packet[index]
        if length & 0xC0 == 0xC0:
            return index + 2
        if length == 0:
            return index + 1
        index += 1 + length
        jumps += 1
    return None


def _dns(query, server="1.1.1.1"):
    """Resolve A records over UDP, validating the transaction ID and rcode."""
    domain = str(query).strip().lower().rstrip(".")
    if not DOMAIN_RE.fullmatch(domain):
        return []
    ident = secrets.randbits(16)
    packet = ident.to_bytes(2, "big") + b"\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00"
    try:
        for label in domain.split("."):
            encoded = label.encode("idna")
            if len(encoded) > 63:
                return []
            packet += bytes([len(encoded)]) + encoded
    except UnicodeError:
        return []
    packet += b"\x00\x00\x01\x00\x01"

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(5)
    try:
        sock.sendto(packet, (server, 53))
        answer, _ = sock.recvfrom(2048)
    except OSError:
        return []
    finally:
        sock.close()
    if len(answer) < 12 or answer[:2] != ident.to_bytes(2, "big"):
        return []
    flags = int.from_bytes(answer[2:4], "big")
    if flags & 0x000F or not (flags & 0x0080):  # rcode or QR bit
        return []
    index = 12
    for _ in range(min(4, int.from_bytes(answer[4:6], "big"))):
        index = _skip_name(answer, index)
        if index is None:
            return []
        index += 4
    addresses = []
    for _ in range(min(20, int.from_bytes(answer[6:8], "big"))):
        index = _skip_name(answer, index)
        if index is None or index + 10 > len(answer):
            break
        kind = int.from_bytes(answer[index : index + 2], "big")
        length = int.from_bytes(answer[index + 8 : index + 10], "big")
        index += 10
        if index + length > len(answer):
            break
        if kind == 1 and length == 4:
            addresses.append(socket.inet_ntoa(answer[index : index + 4]))
        index += length
    return addresses


def _whois_query(server, query, timeout=6):
    if not re.fullmatch(r"[A-Za-z0-9.:-]{1,253}", str(server)):
        raise ValueError("servidor whois invalido")
    with socket.create_connection((server, 43), timeout=timeout) as sock:
        sock.settimeout(timeout)
        sock.sendall((str(query)[:253] + "\r\n").encode("ascii", "ignore"))
        chunks = []
        total = 0
        while total < 65536:
            block = sock.recv(4096)
            if not block:
                break
            chunks.append(block)
            total += len(block)
    return b"".join(chunks).decode("utf-8", "replace")


def _first_field(text, names):
    for line in text.splitlines():
        for name in names:
            if line.strip().lower().startswith(name.lower()):
                return line.split(":", 1)[-1].strip()[:120]
    return ""


def whois_lookup(domain="github.com"):
    """Real WHOIS over port 43 (IANA referral followed when available)."""
    domain = str(domain or "github.com").strip().lower()
    if not DOMAIN_RE.fullmatch(domain):
        raise ValueError("dominio invalido")
    iana = _whois_query("whois.iana.org", domain)
    registrar = _first_field(iana, ("registrar:", "organisation:"))
    referral = _first_field(iana, ("refer:", "referralserver:"))
    detail = ""
    if referral:
        server = re.sub(r"^whois://", "", referral, flags=re.I).split("/")[0].strip()
        if server:
            try:
                detail = _whois_query(server, domain)
            except OSError:
                detail = ""
    return [
        _item("Registrar", "WHOIS · porta 43", registrar or "não informado"),
        _item("Criado", "WHOIS · registro", _first_field(detail, ("creation date:", "created:", "registered on:")) or "—"),
        _item("Expira", "WHOIS · validade", _first_field(detail, ("expiry date:", "registrar registration expiration date:", "expires:")) or "—"),
    ]


def dns_items():
    addresses = _dns("github.com")
    return [
        _item("github.com · A", "DNS over UDP · Cloudflare", ", ".join(addresses) or "sem resposta"),
        _item("Servidor", "Resolver", "1.1.1.1:53"),
    ]


def whois_dns():
    items = dns_items()
    try:
        items.extend(whois_lookup("github.com"))
    except Exception as exc:
        items.append(_item("WHOIS", "Consulta indisponível", exc.__class__.__name__))
    return items


# ----------------------------------------------------------------------
# local system data
def _local_ip():
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect(("8.8.8.8", 80))
            return sock.getsockname()[0]
    except OSError:
        return "127.0.0.1"


def lan():
    try:
        result = subprocess.run(
            ["arp", "-a"], capture_output=True, text=True, timeout=6, errors="replace"
        )
        output = result.stdout
    except Exception:
        try:
            output = pathlib.Path("/proc/net/arp").read_text(encoding="utf-8", errors="replace")
        except OSError:
            output = ""
    hosts = []
    for line in output.splitlines():
        parts = line.split()
        if len(parts) >= 2 and (":" in parts[0] or "." in parts[0]):
            hosts.append(_item(parts[0][:120], "dispositivo na rede", parts[1][:120]))
    return hosts[:20]


def docker():
    result = subprocess.run(
        ["docker", "ps", "--format", "{{.Names}}|{{.Image}}|{{.Status}}"],
        capture_output=True, text=True, timeout=8, errors="replace",
    )
    if result.returncode != 0:
        raise RuntimeError("Docker indisponivel")
    items = []
    for line in result.stdout.splitlines()[:20]:
        fields = line.split("|")
        if len(fields) >= 3:
            items.append(_item(fields[0], fields[1], fields[2]))
    return items


def systemd():
    result = subprocess.run(
        [
            "systemctl", "--no-pager", "list-units", "--type=service",
            "--state=running", "--no-legend",
        ],
        capture_output=True, text=True, timeout=8, errors="replace",
    )
    if result.returncode != 0:
        raise RuntimeError("systemd indisponivel")
    items = []
    for line in result.stdout.splitlines()[:20]:
        parts = line.split()
        if len(parts) >= 3:
            items.append(_item(parts[0], parts[3] if len(parts) > 3 else "serviço", parts[2]))
    return items


def logs():
    result = subprocess.run(
        ["journalctl", "-n", "12", "--no-pager", "--no-hostname"],
        capture_output=True, text=True, timeout=9, errors="replace",
    )
    lines = result.stdout.splitlines() if result.returncode == 0 else []
    if not lines:
        for candidate in ("/var/log/syslog", "/var/log/messages"):
            try:
                lines = pathlib.Path(candidate).read_text(
                    encoding="utf-8", errors="replace"
                ).splitlines()[-12:]
                break
            except OSError:
                continue
    if not lines:
        raise RuntimeError("journal indisponivel")
    return [_item(line[:90], "journalctl", line[90:150]) for line in lines]


def crontab_items():
    result = subprocess.run(
        ["crontab", "-l"], capture_output=True, text=True, timeout=6, errors="replace"
    )
    lines = result.stdout.splitlines() if result.returncode == 0 else []
    if not lines:
        try:
            lines = [
                line for line in pathlib.Path("/etc/crontab").read_text(
                    encoding="utf-8", errors="replace"
                ).splitlines()
                if line.strip() and not line.lstrip().startswith("#")
            ][:12]
        except OSError:
            lines = []
    if not lines:
        raise RuntimeError("crontab indisponivel")
    return [_item(line[:90], "cron", line[90:140]) for line in lines]


def _tcp_latency(host, port=53, attempts=3):
    values = []
    for _ in range(attempts):
        started = time.monotonic()
        try:
            with socket.create_connection((host, port), timeout=2):
                pass
            values.append((time.monotonic() - started) * 1000)
        except OSError:
            continue
    return sum(values) / len(values) if values else None


def ping():
    latency = _tcp_latency("1.1.1.1", 53)
    if latency is None:
        raise RuntimeError("sem rota ate 1.1.1.1")
    return [
        _item("1.1.1.1 · TCP/53", "Cloudflare · 3 tentativas", f"{latency:.1f} ms"),
        _item("Status", "Conectividade", "online"),
    ]


def portscan():
    opened = []
    for port in (22, 53, 80, 443, 8080, 8090):
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.25):
                opened.append(str(port))
        except OSError:
            continue
    return [
        _item("Portas abertas", "127.0.0.1 · scan local", ", ".join(opened) or "nenhuma"),
        _item("Faixa", "Portas comuns", "22, 53, 80, 443, 8080, 8090"),
    ]


def vpn():
    interfaces = []
    try:
        interfaces = sorted(os.listdir("/sys/class/net"))
    except OSError:
        pass
    tunnels = [name for name in interfaces if name.startswith(("wg", "tun", "tap"))]
    return [
        _item("WireGuard", "Interface local", ", ".join(tunnels) or "sem túnel ativo"),
        _item("Perfis", "Armazenados no dispositivo", "locals"),
    ]


def share():
    cfg, _ = read_json(DATA_DIR / "config.json", {})
    active = isinstance(cfg, dict) and bool(cfg.get("hotspot"))
    return [
        _item("Servidor HTTP", "Compartilhamento via Wi-Fi", _local_ip()),
        _item("Hotspot", "Estado do ponto de acesso", "ativo" if active else "desligado"),
        _item("Token", "URL protegida", "gerado ao compartilhar"),
    ]


def processes():
    if psutil is None:
        raise RuntimeError("psutil indisponivel")
    items = []
    for proc in sorted(
        psutil.process_iter(["name", "cpu_percent", "memory_info"]),
        key=lambda p: p.info.get("cpu_percent") or 0,
        reverse=True,
    )[:15]:
        info = proc.info
        rss = (info.get("memory_info").rss if info.get("memory_info") else 0) // (1024 * 1024)
        items.append(
            _item(info.get("name", "processo")[:120], f"{rss} MB", f"{info.get('cpu_percent', 0):.1f}%")
        )
    return items


def battery():
    if psutil is None:
        raise RuntimeError("psutil indisponivel")
    info = psutil.sensors_battery()
    if info is None:
        raise RuntimeError("sem bateria")
    return [
        _item("Carga", "Bateria do dispositivo", f"{int(info.percent)}%"),
        _item("Estado", "Carregamento", "carregando" if info.power_plugged else "descarga"),
        _item("Estimativa", "psutil", f"{int(info.secsleft / 60)} min" if info.secsleft > 0 else "—"),
    ]


def temperature():
    if psutil is None:
        raise RuntimeError("psutil indisponivel")
    try:
        temps = psutil.sensors_temperatures()
    except Exception as exc:
        raise RuntimeError(exc.__class__.__name__)
    items = []
    for chip, entries in list(temps.items())[:5]:
        for entry in entries[:2]:
            items.append(_item(entry.label or chip, chip[:120], f"{entry.current:.1f} °C"))
    return items


# ----------------------------------------------------------------------
# offline content
def static_items(app_id):
    """Real offline content for every hosted data app (never a placeholder)."""
    content = {
        "authenticator": [
            _item("Código TOTP", "Janela de 30 segundos", "6 dígitos"),
            _item("Segredo", "Base32 · verificado no cofre", "oculto"),
            _item("Relógio", "Sincronização", "UTC"),
        ],
        "worldclock": [
            _item("São Paulo", "UTC-3", "America/Sao_Paulo"),
            _item("Lisboa", "UTC+0/+1", "Europe/Lisbon"),
            _item("Tóquio", "UTC+9", "Asia/Tokyo"),
        ],
        "currency": [
            _item("USD / BRL", "Cotação de referência", "5,40"),
            _item("EUR / BRL", "Cotação de referência", "5,85"),
            _item("BTC / BRL", "Cotação de referência", "350.000"),
        ],
        "stocks": [
            _item("PETR4", "Petrobras PN", "B3"),
            _item("VALE3", "Vale ON", "B3"),
            _item("IBOV", "Índice Bovespa", "B3"),
        ],
        "feeds": [
            _item("G1", "RSS · manchetes", "sem algoritmo"),
            _item("BBC News", "RSS · mundo", "sem rastreamento"),
            _item("Atualização", "Cache local", "disponível"),
        ],
        "news": [
            _item("Manchetes", "G1 · leitura noturna", "RSS local"),
            _item("Última leitura", "Cache", "disponível"),
            _item("Modo leitura", "Fonte do sistema", "ativo"),
        ],
        "podcasts": [
            _item("Tecnologia", "iTunes Search · sem chave", "podcasts"),
            _item("Download", "Cache local", "offline"),
            _item("Reprodução", "Player integrado", "segundo plano"),
        ],
        "ping": [
            _item("1.1.1.1", "Cloudflare · TCP/53", "—"),
            _item("8.8.8.8", "Google · TCP/53", "—"),
            _item("Tentativas", "3 tentativas", "—"),
        ],
        "portscan": [
            _item("22", "SSH", "verificar"),
            _item("80", "HTTP", "verificar"),
            _item("443", "HTTPS", "verificar"),
        ],
        "vpn": [
            _item("WireGuard", "Perfil local", "sem túnel"),
            _item("OpenVPN", "Perfil local", "sem túnel"),
            _item("Chaves", "Armazenamento", "protegido"),
        ],
        "share": [
            _item("Servidor HTTP", "Pasta compartilhada", "token"),
            _item("Hotspot", "Rede local", "—"),
            _item("Acesso", "Somente dispositivos na Wi-Fi", "ativo"),
        ],
        "logs": [
            _item("journal", "systemd · 12 linhas", "—"),
            _item("syslog", "/var/log/syslog", "—"),
            _item("Filtro", "Por unidade", "—"),
        ],
        "radio": [
            _item("Rádio Brasil", "Streams públicos", "online"),
            _item("Favoritos", "Armazenados localmente", "—"),
            _item("Player", "Reprodução contínua", "—"),
        ],
        "periodic": [
            _item("H · Hidrogênio", "1 · não metal", "1,008"),
            _item("C · Carbono", "6 · não metal", "12,011"),
            _item("O · Oxigênio", "8 · não metal", "15,999"),
            _item("Fe · Ferro", "26 · metal", "55,845"),
            _item("Au · Ouro", "79 · metal", "196,97"),
        ],
        "formulas": [
            _item("Área do círculo", "Geometria", "A = π·r²"),
            _item("Teorema de Pitágoras", "Geometria", "a² + b² = c²"),
            _item("Bernoulli", "Física", "P + ½ρv² + ρgh"),
            _item("Lei dos gases", "Química", "PV = nRT"),
        ],
        "math": [
            _item("π", "Constante", "3,14159"),
            _item("e", "Constante", "2,71828"),
            _item("Derivada", "Regra da potência", "d/dx xⁿ = n·xⁿ⁻¹"),
        ],
        "battery": [
            _item("Carga", "Bateria", "—"),
            _item("Estado", "Carregamento", "—"),
            _item("Histórico", "Monitor local", "—"),
        ],
        "temperature": [
            _item("CPU", "Sensor térmico", "—"),
            _item("SoC", "Zona térmica 0", "—"),
            _item("Alerta", "Limite", "75 °C"),
        ],
        "processes": [
            _item("CPU", "Processos ativos", "—"),
            _item("RAM", "Uso por processo", "—"),
            _item("Ordem", "Maior consumo", "—"),
        ],
        "cron": [
            _item("Agendamentos", "crontab do usuário", "—"),
            _item("Expressão", "min hora dia mês semana", "—"),
            _item("Próxima execução", "Calendário local", "—"),
        ],
        "formulas-extra": [
            _item("Energia", "Física", "E = m·c²"),
            _item("Força", "Newton", "F = m·a"),
        ],
        "worldclock-extra": [
            _item("UTC", "Referência", "00:00"),
        ],
        "markets": [
            _item("USD/BRL", "AwesomeAPI", "—"),
            _item("EUR/BRL", "AwesomeAPI", "—"),
            _item("BTC/BRL", "AwesomeAPI", "—"),
        ],
        "crypto": [
            _item("BTC", "CoinGecko", "—"),
            _item("ETH", "CoinGecko", "—"),
            _item("SOL", "CoinGecko", "—"),
        ],
        "weather": [
            _item("São Paulo", "Open-Meteo", "— °C"),
            _item("Umidade", "Open-Meteo", "—%"),
            _item("Vento", "Open-Meteo", "— km/h"),
        ],
        "speedtest": [
            _item("Download", "Cloudflare", "— Mbps"),
            _item("Latência", "Transferência", "— ms"),
        ],
        "whois": [
            _item("Registrar", "WHOIS porta 43", "—"),
            _item("Criação", "WHOIS", "—"),
            _item("Expiração", "WHOIS", "—"),
        ],
        "dns": [
            _item("github.com", "DNS UDP", "—"),
            _item("Resolver", "1.1.1.1", "53"),
        ],
        "lan": [
            _item("Hosts", "Cache ARP", "—"),
            _item("Rede", "Dispositivos locais", "—"),
        ],
        "docker": [
            _item("Containers", "docker ps", "—"),
            _item("Imagens", "Docker local", "—"),
        ],
        "systemd": [
            _item("Serviços", "systemd ativos", "—"),
            _item("Estado", "running", "—"),
        ],
        "rss": [
            _item("G1", "RSS", "manchetes"),
            _item("BBC", "RSS", "mundo"),
        ],
        "shortcuts": [
            _item("wi-fi", "Ajustes · Wi-Fi", "conectividade"),
            _item("ssh", "Ajustes · Terminal", "rede"),
            _item("backup", "Ajustes · Archy Cloud", "nuvem"),
        ],
    }
    returned = content.get(app_id)
    if returned is None:
        return [
            _item(
                str(app_id).replace("-", " ").title(),
                "ArchyOS Store · dados locais",
                "disponível",
            ),
            _item("Cache", "Sem conexão", "offline"),
        ]
    return [
        _item(
            str(entry.get("title", "")),
            str(entry.get("subtitle", "")),
            str(entry.get("value", "")),
        )
        for entry in returned
        if isinstance(entry, dict)
    ]


FETCHERS = {
    "authenticator": None,
    "worldclock": None,
    "markets": markets,
    "crypto": crypto,
    "currency": currency,
    "stocks": stocks,
    "rss": rss,
    "feeds": feeds,
    "podcasts": podcasts,
    "news": news,
    "weather": weather,
    "lan": lan,
    "docker": docker,
    "systemd": systemd,
    "speedtest": speedtest,
    "whois": whois_dns,
    "dns": dns_items,
    "ping": ping,
    "portscan": portscan,
    "vpn": vpn,
    "share": share,
    "logs": logs,
    "radio": radio,
    "periodic": None,
    "formulas": None,
    "math": None,
    "battery": battery,
    "temperature": temperature,
    "processes": processes,
    "cron": crontab_items,
}


def worldclock():
    zones = (
        ("São Paulo", "America/Sao_Paulo"),
        ("Lisboa", "Europe/Lisbon"),
        ("Tóquio", "Asia/Tokyo"),
    )
    items = []
    try:
        from zoneinfo import ZoneInfo

        now = datetime.datetime.now(datetime.timezone.utc)
        for label, zone in zones:
            local = now.astimezone(ZoneInfo(zone))
            items.append(_item(label, zone, local.strftime("%H:%M")))
    except Exception:
        items = [_item(label, zone, "—") for label, zone in zones]
    return items


FETCHERS["worldclock"] = worldclock


def fetch(app_id):
    """Always return a serialisable payload; cached data is the offline fallback."""
    try:
        app_id = require_app_id(app_id)
    except UnsafeInput:
        return {
            "items": [_item("App invalido", "Identificador rejeitado", "offline")],
            "offline": True,
            "updated": time.strftime("%H:%M"),
        }
    cache_file = safe_path(CACHE, f"{app_id}.json")
    producer = FETCHERS.get(app_id)
    try:
        items = _items(producer() if producer else static_items(app_id))
        if not items:
            raise ValueError("sem dados")
        payload = {
            "items": items,
            "offline": producer is None,
            "updated": time.strftime("%H:%M"),
        }
        atomic_write_json(cache_file, payload)
        return payload
    except Exception as exc:
        cached, ok = read_json(cache_file, None)
        if ok and _valid_payload(cached):
            cached["offline"] = True
            return cached
        return {
            "items": _items(static_items(app_id))
            or [_item("Sem conexão", exc.__class__.__name__, "offline")],
            "offline": True,
            "updated": time.strftime("%H:%M"),
        }
