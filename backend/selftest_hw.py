"""Non-destructive hardware and service self-test with a Markdown report."""

from __future__ import annotations

import os
import pathlib
import shutil
import time

from .config import APP_DIR, DATA_DIR
from .securefs import atomic_write_text

CHECKS = (
    "display",
    "touch",
    "audio",
    "wifi",
    "bt",
    "camera",
    "ssh",
    "store",
    "cloud",
)

REPORT_PATH = DATA_DIR / "selftest-report.md"


class HardwareSelfTest:
    """Run one or all checks from a snapshot supplied by the Bridge."""

    def __init__(self):
        self.results = []
        self.message = ""

    @staticmethod
    def _result(name, ok, detail):
        return {
            "name": name,
            "ok": bool(ok),
            "detail": str(detail)[:180],
            "time": time.strftime("%H:%M:%S"),
        }

    def _check(self, name, context):
        if name == "display":
            display = context.get("display") or {}
            ok = bool(display) and int(display.get("value", -1)) >= 0
            detail = display.get("device") or display.get("message") or "painel simulado"
            return self._result(name, ok, detail)
        if name == "touch":
            calibration = context.get("calibration") or {}
            ok = bool(calibration.get("applied")) or len(calibration.get("points", [])) > 0
            if os.name == "nt":
                ok = True
            detail = f"{len(calibration.get('points', []))} pontos · matriz {'pronta' if calibration.get('matrix') else 'pendente'}"
            return self._result(name, ok, detail)
        if name == "audio":
            tools = [tool for tool in ("pactl", "amixer", "aplay") if shutil.which(tool)]
            ok = bool(tools) or os.name == "nt"
            return self._result(name, ok, ", ".join(tools) if tools else "sem ferramentas de áudio")
        if name == "wifi":
            wifi = context.get("network") or {}
            if os.name == "nt":
                return self._result(name, True, "modo simulador")
            ok = bool(wifi.get("ssid") or wifi.get("ip"))
            return self._result(name, ok, wifi.get("ssid") or wifi.get("ip") or "sem rede")
        if name == "bt":
            devices = context.get("bluetooth") or []
            ok = os.name == "nt" or bool(devices) or shutil.which("bluetoothctl") is not None
            return self._result(name, ok, f"{len(devices)} dispositivo(s) pareado(s)")
        if name == "camera":
            candidates = list(pathlib.Path("/dev").glob("video*")) if os.name != "nt" else []
            ok = bool(candidates) or os.name == "nt"
            return self._result(name, ok, ", ".join(str(item) for item in candidates[:3]) or "sem /dev/video*")
        if name == "ssh":
            ssh = context.get("ssh")
            if ssh is None:
                ssh = bool(context.get("sshOn"))
            if os.name == "nt":
                return self._result(name, True, "serviço simulado")
            ok = bool(ssh) or shutil.which("sshd") is not None
            return self._result(name, ok, "sshd ativo" if ssh else "sshd disponível, serviço parado")
        if name == "store":
            store = context.get("store") or {}
            ok = bool(store.get("online")) or int(store.get("count", 0)) > 0
            return self._result(name, ok, f"{store.get('count', 0)} apps no catálogo local")
        if name == "cloud":
            cloud = context.get("cloud") or {}
            ok = bool(cloud.get("configured")) or bool(cloud.get("last"))
            detail = cloud.get("last") or "host não configurado"
            return self._result(name, ok, str(detail)[:180])
        return self._result(name, False, "teste desconhecido")

    def run(self, name="", context=None):
        """Run a single check or all checks; return the updated result list."""
        context = context or {}
        names = [name] if name in CHECKS else list(CHECKS)
        results = {item["name"]: item for item in self.results}
        for check in names:
            results[check] = self._check(check, context)
        self.results = [results[key] for key in CHECKS if key in results]
        return list(self.results)

    def report(self):
        lines = [
            "# Relatório de auto-teste · ArchyOS",
            "",
            f"Gerado em {time.strftime('%d/%m/%Y %H:%M:%S')}",
            "",
            "| Verificação | Resultado | Detalhe |",
            "|---|---|---|",
        ]
        for item in self.results:
            status = "OK" if item["ok"] else "FALHA"
            detail = str(item["detail"]).replace("|", "\\|")
            lines.append(f"| {item['name']} | {status} | {detail} |")
        passed = sum(1 for item in self.results if item["ok"])
        lines += [
            "",
            f"**Resumo:** {passed}/{len(self.results)} verificações concluídas.",
            "",
            f"Projeto: {APP_DIR.name}",
        ]
        text = "\n".join(lines) + "\n"
        try:
            atomic_write_text(REPORT_PATH, text, 0o600)
        except OSError:
            pass
        self.message = f"{passed}/{len(self.results)} ok"
        return text
