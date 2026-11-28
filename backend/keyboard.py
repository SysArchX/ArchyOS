"""Offline keyboard modes and word suggestions."""

from __future__ import annotations

from .config import Config

MODES = ("text", "numeric", "email", "url")

TEXT_WORDS = (
    "de", "para", "com", "não", "sim", "Arquivos", "Notas", "Ajustes",
    "Wi-Fi", "Bluetooth", "ArchyOS", "configuração", "backup", "lixeira",
)
COMMANDS = (
    "ls -la", "cd ..", "df -h", "uname -a", "python3 main.py", "clear",
)


class KeyboardService:
    """Small deterministic predictor; no network and no personal dictionary."""

    def __init__(self, config: Config | None = None):
        self.cfg = config or Config()
        raw = str(self.cfg.get("keyboard_mode", "text") or "text").lower()
        self.mode = raw if raw in MODES else "text"
        self.message = ""

    def set_mode(self, mode):
        value = str(mode or "").strip().lower()
        if value not in MODES:
            self.message = f"Modo invalido: {value[:30]}"
            return False
        self.mode = value
        self.cfg.set("keyboard_mode", value)
        self.message = f"Teclado {value}"
        return True

    def suggestions(self, word, app_id=""):
        prefix = str(word or "").strip().lower()
        app = str(app_id or "")
        if self.mode == "numeric":
            pool = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ".", ","]
        elif self.mode == "email":
            pool = ["@gmail.com", "@hotmail.com", "@outlook.com", "@icloud.com", ".local"]
        elif self.mode == "url":
            pool = ["https://", "http://", ".com", ".org", ".br", "www."]
        elif app == "terminal":
            pool = list(COMMANDS) + ["/", "-", "@"]
        elif app == "wifi":
            pool = ["@gmail.com", "@hotmail.com", ".local", "-2.4G"]
        elif app == "files":
            pool = ["Notas", ".txt", ".json", ".png"]
        else:
            pool = list(TEXT_WORDS) + ["@", ".", "/"]

        matches = [item for item in pool if prefix and item.lower().startswith(prefix) and item.lower() != prefix]
        if not matches and prefix:
            matches = [item for item in pool if prefix in item.lower() and item.lower() != prefix]
        return [str(item) for item in matches[:5]]

    def next_field(self, current=""):
        order = {
            "email": ["usuario", "dominio", "senha"],
            "url": ["endereco", "caminho"],
            "numeric": ["numero", "confirmacao"],
            "text": ["campo", "segundo campo"],
        }
        fields = order[self.mode]
        try:
            index = fields.index(str(current or ""))
        except ValueError:
            return fields[0]
        return fields[min(index + 1, len(fields) - 1)]

    def status(self):
        return {"mode": self.mode, "modes": list(MODES), "message": self.message}
