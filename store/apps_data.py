"""Catalog source for the ArchyOS Store.

Every entry becomes one hosted package under packages/<id>.tar.gz.  Packages are
built with build_packages.py and served by server.py on the Oracle VPS.
v1 fields: id, name, category, description, glyph, tint, ram, mode, pacman.
v2 fields: manifestVersion, version, permissions, dependencies, changelog,
minOsVersion, capabilities.
"""

# (id, name, category, description, glyph, tint, mode, pacman)
APPS = [
    ("calculator", "Calculadora Científica", "Produtividade", "Expressões, funções e histórico em um teclado compacto.", "grid", "#8B8F98", "calculator", []),
    ("vault", "Cofre de Senhas", "Produtividade", "Senhas fortes, cofre local e autenticador TOTP de 6 dígitos.", "lock", "#A9652F", "vault", []),
    ("authenticator", "Autenticador 2FA", "Produtividade", "Códigos TOTP de 6 dígitos com relógio sincronizado.", "lock", "#6E8391", "data", []),
    ("draw", "Caderno de Desenho", "Produtividade", "Canvas sensível ao toque com caneta e salvamento local.", "image", "#C98241", "draw", []),
    ("pdf", "Leitor PDF", "Produtividade", "Leitura de documentos com zoom e navegação por páginas.", "files", "#D96A5A", "static", []),
    ("textedit", "Editor de Texto", "Produtividade", "Bloco de notas rápido com salvamento automático.", "notes", "#E4B45C", "static", []),
    ("mail", "E-mail Leve", "Produtividade", "IMAP/SMTP com cache offline para leitura e envio sem conexão.", "notes", "#A9652F", "data", []),
    ("calendar", "Agenda", "Produtividade", "Compromissos e calendário mensal em formato compacto.", "grid", "#A9652F", "static", []),
    ("tasks", "Tarefas", "Produtividade", "Listas com prioridade e conclusão por toque.", "notes", "#8FBF87", "static", []),
    ("translator", "Tradutor", "Produtividade", "Tradução offline de frases comuns e histórico.", "grid", "#7FB3B3", "static", []),
    ("worldclock", "Relógio Mundial", "Produtividade", "Fusos horários de São Paulo, Lisboa e Tóquio.", "monitor", "#8B8F98", "data", []),
    ("markets", "Mercados", "Financeiro", "Câmbio e commodities via AwesomeAPI, com cache offline.", "monitor", "#8FBF87", "data", []),
    ("crypto", "Cripto", "Financeiro", "Preços de BTC, ETH e SOL em BRL via CoinGecko.", "monitor", "#C98241", "data", []),
    ("wallet", "Carteira", "Financeiro", "Controle de saldo e categorias de gastos.", "files", "#8FBF87", "static", []),
    ("budget", "Orçamento", "Financeiro", "Planejamento mensal com limites por categoria.", "grid", "#8FBF87", "static", []),
    ("currency", "Conversor de Moedas", "Financeiro", "Conversão de moedas com taxas atualizadas.", "monitor", "#7FB3B3", "data", []),
    ("taxcalc", "Calculadora de Impostos", "Financeiro", "Simulação de IRPF 2026 com faixas e deduções.", "grid", "#E4B45C", "data", []),
    ("stocks", "Bolsa", "Financeiro", "Acompanhamento de índices e ativos listados.", "monitor", "#A9652F", "data", []),
    ("rss", "FreeRSS", "Notícias", "Feeds reais de G1 e BBC, sem algoritmo e sem rastreamento.", "notes", "#D96A5A", "data", []),
    ("podcasts", "Podcasts", "Notícias", "Catálogo de episódios com reprodução em segundo plano.", "signal", "#8A789C", "data", []),
    ("news", "Jornal", "Notícias", "Manchetes rápidas com modo leitura noturna.", "notes", "#8B8F98", "data", []),
    ("weather", "Previsão do Tempo", "Notícias", "Clima atual via Open-Meteo, sem chave de API.", "image", "#7FB3B3", "data", []),
    ("lan", "LAN Scanner", "Rede", "Descobre hosts na rede local pelo cache ARP.", "wifi", "#A9652F", "data", []),
    ("browser", "Navegador", "Rede", "Navegação leve com favoritos e busca offline.", "search", "#6E8391", "data", []),
    ("torrent", "Cliente Torrent", "Rede", "Fila torrent via aria2 com fallback local.", "signal", "#8A789C", "data", []),
    ("docker", "Docker Manager", "Rede", "Lista contêineres ativos e seus estados.", "grid", "#7FB3B3", "data", []),
    ("systemd", "Systemd Services", "Rede", "Serviços em execução com estado e uptime.", "settings", "#8B8F98", "data", []),
    ("speedtest", "Speedtest", "Rede", "Medição de download e latência via Cloudflare.", "wifi", "#6E8391", "data", []),
    ("whois", "Whois / DNS", "Rede", "Resolução DNS via UDP e consulta WHOIS.", "search", "#7FB3B3", "data", []),
    ("ping", "Ping", "Rede", "Testes de latência para hosts informados.", "wifi", "#A9652F", "data", []),
    ("portscan", "Port Scanner", "Rede", "Varredura de portas abertas em hosts da LAN.", "search", "#C98241", "data", []),
    ("vpn", "Cliente VPN", "Rede", "Perfis WireGuard/OpenVPN com status de conexão.", "lock", "#6E8391", "data", []),
    ("share", "Compartilhamentos", "Rede", "Gerencia pastas compartilhadas pelo servidor HTTP.", "files", "#8FBF87", "data", []),
    ("logs", "Visualizador de Logs", "Rede", "Leitura do journal do systemd com filtro por unidade.", "terminal", "#8B8F98", "data", []),
    ("music", "Music Player", "Mídia", "Player de áudio com fila e controle por gestos.", "signal", "#FA57BE", "static", [],),
    ("video", "Video Player", "Mídia", "Reprodução local com controles de tela cheia.", "image", "#D96A5A", "static", []),
    ("retro", "Emulador Retro", "Mídia", "Núcleos retro com mapeamento de controles touch.", "grid", "#8A789C", "static", ["retroarch"]),
    ("gallery", "Galeria", "Mídia", "Álbuns e visualização de imagens locais.", "image", "#C98241", "static", []),
    ("camera", "Câmera", "Mídia", "Captura com filtros e salvamento na galeria.", "image", "#8B8F98", "static", []),
    ("radio", "Rádio", "Mídia", "Estações online com playlist de favoritos.", "signal", "#C98241", "data", []),
    ("downloader", "Downloader", "Mídia", "Gerenciador de downloads com fila e progresso.", "files", "#7FB3B3", "static", []),
    ("recorder", "Gravador de Áudio", "Mídia", "Gravação de áudio com níveis e exportação.", "signal", "#D96A5A", "static", []),
    ("periodic", "Tabela Periódica", "Educação", "Elementos com massa atômica e classificação.", "grid", "#6E8391", "data", []),
    ("formulas", "Fórmulas", "Educação", "Fórmulas de física, química e matemática.", "notes", "#A9652F", "data", []),
    ("chemistry", "Química", "Educação", "Tabelas de solubilidade e reações comuns.", "grid", "#8FBF87", "static", []),
    ("physics", "Física", "Educação", "Constantes e conversões de unidades.", "grid", "#A9652F", "static", []),
    ("math", "Matemática", "Educação", "Álgebra e geometria com resolver de expressões.", "grid", "#C98241", "data", []),
    ("astronomy", "Astronomia", "Educação", "Constelações e efemérides locais.", "image", "#6E8391", "static", []),
    ("biology", "Biologia", "Educação", "Guia rápido de células e sistemas do corpo.", "image", "#8FBF87", "static", []),
    ("geography", "Geografia", "Educação", "Capitais, fusos e coordenadas.", "image", "#7FB3B3", "static", []),
    ("history", "História", "Educação", "Linha do tempo de eventos relevantes.", "notes", "#C98241", "static", []),
    ("dictionary", "Dicionário", "Educação", "Termos técnicos em português e inglês.", "notes", "#8B8F98", "static", []),
    ("terminal-plus", "Terminal+", "Utilidades", "Terminal com abas e comandos salvos.", "terminal", "#2B2B33", "static", []),
    ("files-plus", "Arquivos+", "Utilidades", "Gerenciador com busca, favoritos e compressão.", "files", "#7FB3B3", "static", []),
    ("backup-local", "Backup Local", "Utilidades", "Cópias locais com verificação de integridade.", "files", "#8B8F98", "static", []),
    ("zip", "Zip Manager", "Utilidades", "Cria e extrai archives ZIP/TAR.GZ.", "files", "#C98241", "static", []),
    ("hashgen", "Gerador de Hash", "Utilidades", "MD5/SHA-1/SHA-256 de texto e arquivos.", "key", "#8B8F98", "static", []),
    ("stopwatch", "Cronômetro", "Utilidades", "Cronômetro com voltas e pausa instantânea.", "clock", "#8FBF87", "static", []),
    ("screenrec", "Gravação de Tela", "Utilidades", "Captura de tela com intervalo configurável.", "image", "#D96A5A", "static", []),
    ("screenshot", "Captura de Tela", "Utilidades", "Captura instantânea com salvamento automático.", "image", "#A9652F", "static", []),
    ("theme", "Editor de Tema", "Utilidades", "Ajusta cores, papéis de parede e densidade.", "settings", "#8A789C", "static", []),
    ("launcher", "Ajustes do Launcher", "Utilidades", "Organiza ícones da home e do dock.", "settings", "#8B8F98", "static", []),
    ("battery", "Monitor de Bateria", "Utilidades", "Histórico de carga e estimativa de uso.", "power", "#8FBF87", "data", []),
    ("temperature", "Temperatura", "Utilidades", "Leitura térmica da CPU e alertas.", "monitor", "#D96A5A", "data", []),
    ("processes", "Gerenciador de Processos", "Utilidades", "Processos ativos com CPU e memória.", "grid", "#8B8F98", "data", []),
    ("cron", "Agendador", "Utilidades", "Tarefas periódicas com crontab simplificado.", "terminal", "#6E8391", "data", []),
    ("ssh", "Cliente SSH", "Utilidades", "Conexões salvas e chaves gerenciadas.", "terminal", "#7FB3B3", "static", []),
    ("pacman", "Gerenciador de Pacotes", "Utilidades", "Instala e remove pacotes via backend da Store.", "store", "#7FB3B3", "data", []),
    ("qrcode", "QR Code", "Utilidades", "Gera e lê códigos QR localmente.", "grid", "#A9652F", "static", []),
    ("barcode", "Código de Barras", "Utilidades", "Gera códigos EAN-13 e CODE128.", "grid", "#8B8F98", "static", []),
]

# Optional native command launched by the hosted app's "Abrir" action.
COMMANDS = {
    "pdf": "evince",
    "textedit": "micro",
    "lan": "nmap -sn 192.168.1.0/24",
    "docker": "docker ps",
    "systemd": "systemctl list-units --type=service --no-pager",
    "logs": "journalctl -n 50 --no-pager",
    "music": "cmus",
    "video": "mpv",
    "retro": "retroarch",
    "gallery": "feh",
    "camera": "ffplay /dev/video0",
    "terminal-plus": "bash",
    "files-plus": "pcmanfm",
    "ssh": "ssh",
    "zip": "tar --help",
}

# Extra Arch packages installed by pacman -S --noconfirm on first install.
PACMAN_EXTRA = {
    "pdf": ["evince"],
    "textedit": ["micro"],
    "lan": ["nmap"],
    "docker": ["docker"],
    "music": ["cmus"],
    "video": ["mpv"],
    "gallery": ["feh"],
    "camera": ["ffmpeg"],
}

assert len(APPS) == 70, f"catalogo deve ter 70 apps, tem {len(APPS)}"

# Manifest v2 metadata. Extra fields are additive: v1 clients keep reading the
# original catalog fields and ignore manifestVersion/permissions/capabilities.
MANIFEST_VERSION = 2
MIN_OS_VERSION = "1.0.0"

FILE_PERMISSION_IDS = {
    "calculator", "textedit", "draw", "pdf", "files-plus", "backup-local",
    "zip", "screenshot", "screenrec", "recorder", "gallery", "theme", "launcher",
}
VAULT_PERMISSION_IDS = {"vault", "authenticator"}
TERMINAL_PERMISSION_IDS = {"terminal-plus", "ssh"}
MEDIA_PERMISSION_IDS = {"music", "video", "retro", "radio"}
CAMERA_PERMISSION_IDS = {"camera"}
NETWORK_PERMISSION_IDS = {"downloader"}

# Apps with an explicit v2 contract: the declared permissions win over the
# mode-based defaults (for example offline-only data apps and package managers).
EXPLICIT_PERMISSIONS = {
    "mail": ["network"],
    "browser": ["network"],
    "stopwatch": [],
    "hashgen": [],
    "taxcalc": [],
    "pacman": ["system", "store"],
    "torrent": ["network"],
}

CAPABILITY_BY_PERMISSION = {
    "files": ("files.read", "files.write"),
    "network": ("network.http",),
    "vault": ("vault.secrets", "vault.totp"),
    "terminal": ("terminal.spawn",),
    "media": ("media.playback",),
    "camera": ("camera.capture",),
    "system": ("system.packages",),
    "store": ("store.catalog",),
}


def permissions_for(app_id, mode):
    """Least-privilege permission set for one hosted app."""
    if app_id in EXPLICIT_PERMISSIONS:
        return sorted(set(EXPLICIT_PERMISSIONS[app_id]))
    result = []
    if app_id in FILE_PERMISSION_IDS:
        result.append("files")
    if app_id in VAULT_PERMISSION_IDS:
        result.append("vault")
    if app_id in TERMINAL_PERMISSION_IDS:
        result.append("terminal")
    if app_id in MEDIA_PERMISSION_IDS:
        result.append("media")
    if app_id in CAMERA_PERMISSION_IDS:
        result.append("camera")
    if mode == "data" or app_id in NETWORK_PERMISSION_IDS:
        result.append("network")
    return sorted(set(result))


def capabilities_for(permissions):
    result = []
    for permission in permissions:
        result.extend(CAPABILITY_BY_PERMISSION.get(permission, ()))
    return sorted(set(result))


def catalog_entries():
    result = []
    for app_id, name, category, description, glyph, tint, mode, pacman in APPS:
        version = "1.0.0"
        permissions = permissions_for(app_id, mode)
        dependencies = sorted(set(list(pacman) + PACMAN_EXTRA.get(app_id, [])))
        result.append({
            # v1 fields (kept for compatibility)
            "id": app_id,
            "name": name,
            "category": category,
            "description": description,
            "icon": glyph,
            "tint": tint,
            "ram": 12 if mode == "static" else 15,
            "version": version,
            "mode": mode,
            "size": 12,
            "pacman": dependencies,
            "command": COMMANDS.get(app_id, ""),
            # v2 fields
            "manifestVersion": MANIFEST_VERSION,
            "permissions": permissions,
            "dependencies": dependencies,
            "changelog": f"{version}: versão inicial publicada na Store.",
            "minOsVersion": MIN_OS_VERSION,
            "capabilities": capabilities_for(permissions),
        })
    return result
