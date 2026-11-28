"""Wi-Fi / hotspot / SSH / Bluetooth / audio routing.

Simulates on desktop, drives nmcli, rfkill, bluetoothctl and pactl on Linux.
Every external command is built as an argv list: no shell interpolation.
"""

from __future__ import annotations

import re
import secrets
import shutil
import socket
import subprocess

import psutil

SIM_NETWORKS = [
    {"ssid": "ArchyOS-Lab", "signal": 92, "secured": True, "active": True},
    {"ssid": "Casa_Fibra_5G", "signal": 78, "secured": True, "active": False},
    {"ssid": "Pixel_Hotspot", "signal": 61, "secured": True, "active": False},
    {"ssid": "Escola_WiFi", "signal": 45, "secured": False, "active": False},
    {"ssid": "Vizinho_2.4G", "signal": 28, "secured": True, "active": False},
]

SIM_BLUETOOTH = [
    {
        "name": "Sony WH-CH510",
        "mac": "AC:80:0A:3E:1F:2C",
        "kind": "Fone de ouvido",
        "paired": True,
        "connected": True,
    },
    {
        "name": "JBL Flip 5",
        "mac": "B8:69:C2:11:4D:70",
        "kind": "Caixa de som",
        "paired": False,
        "connected": False,
    },
    {
        "name": "Edifier R1280DB",
        "mac": "F4:4E:FD:9A:22:08",
        "kind": "Caixa de som",
        "paired": False,
        "connected": False,
    },
]

AUDIO_OUTPUTS = ["Alto-falante", "Fone P2", "Bluetooth"]

SSID_RE = re.compile(r"^[\w .@#-]{1,32}$", re.UNICODE)
PASSWORD_RE = re.compile(r"^[^\x00-\x1f\x7f\"'\\;$|`]{8,63}$")
MAC_RE = re.compile(r"^(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$")


def valid_ssid(value):
    return isinstance(value, str) and bool(SSID_RE.fullmatch(value))


def valid_password(value):
    return isinstance(value, str) and bool(PASSWORD_RE.fullmatch(value))


def _run(argv, timeout=6):
    """Return (stdout, ok) for an argv command, never using a shell."""
    try:
        result = subprocess.run(
            list(argv),
            capture_output=True,
            text=True,
            timeout=timeout,
            errors="replace",
        )
        return result.stdout.strip(), result.returncode == 0
    except Exception:
        return "", False


class NetworkService:
    """Wi-Fi / hotspot / SSH / Bluetooth / audio routing."""

    def __init__(self, config=None):
        self.cfg = config
        self.scanning = False
        self.simulated = shutil.which("nmcli") is None
        self.ssid = "ArchyOS-Lab" if self.simulated else (self._active_ssid() or "Desconectado")
        self._sim_nets = [dict(n) for n in SIM_NETWORKS]
        self._bt_devices = [dict(d) for d in SIM_BLUETOOTH]
        if self.simulated:
            for net in self._sim_nets:
                net["active"] = net["ssid"] == self.ssid
            for device in self._bt_devices:
                device["connected"] = device["paired"] and device["connected"]

    # ------------------------------------------------------------------
    @staticmethod
    def local_ip():
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                sock.connect(("8.8.8.8", 80))
                return sock.getsockname()[0]
        except Exception:
            return "127.0.0.1"

    @staticmethod
    def mac_address():
        try:
            for iface, addrs in psutil.net_if_addrs().items():
                if iface.lower().startswith(("lo", "loopback")):
                    continue
                for addr in addrs:
                    if getattr(addr, "family", None) == socket.AF_LINK:
                        mac = (addr.address or "").upper().replace("-", ":")
                        if len(mac) >= 17:
                            return mac[:17]
        except Exception:
            pass
        return "B8:27:EB:4A:2F:19"

    def hotspot_password(self):
        """Random WPA2 password persisted in the config, never a fixed one."""
        stored = str(self.cfg.get("hotspot_password", "") or "") if self.cfg else ""
        if valid_password(stored):
            return stored
        alphabet = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@-_"
        password = "".join(secrets.choice(alphabet) for _ in range(16))
        if self.cfg is not None:
            self.cfg.set("hotspot_password", password)
        return password

    # ------------------------------------------------------------------
    def _active_ssid(self):
        out, _ = _run(["nmcli", "-t", "-f", "ACTIVE,SSID", "dev", "wifi"])
        for line in out.splitlines():
            fields = line.split(":", 1)
            if len(fields) == 2 and fields[0].strip() == "yes":
                return fields[1].strip()[:32]
        return ""

    def scan(self):
        self.scanning = True
        nets = []
        try:
            if self.simulated:
                for net in self._sim_nets:
                    net["signal"] = max(12, min(99, int(net["signal"] + secrets.randbelow(9) - 4)))
                    net["active"] = net["ssid"] == self.ssid
                    nets.append(dict(net))
            else:
                out, _ = _run(
                    [
                        "nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "dev", "wifi",
                        "list", "--rescan", "yes",
                    ],
                    timeout=12,
                )
                seen = set()
                for line in out.splitlines():
                    parts = line.rsplit(":", 2)
                    if len(parts) < 3:
                        continue
                    ssid, signal, security = (
                        parts[0].strip()[:32], parts[1].strip(), parts[2].strip()
                    )
                    if not ssid or ssid in seen:
                        continue
                    seen.add(ssid)
                    try:
                        strength = max(0, min(100, int(signal)))
                    except ValueError:
                        strength = 0
                    nets.append(
                        {
                            "ssid": ssid,
                            "signal": strength,
                            "secured": bool(security) and security != "--",
                            "active": ssid == self.ssid,
                        }
                    )
        finally:
            self.scanning = False
        nets.sort(key=lambda n: (not n["active"], -n["signal"]))
        return nets

    # ------------------------------------------------------------------
    def connect(self, ssid, password):
        ssid = str(ssid or "").strip()
        if not valid_ssid(ssid):
            return False, "SSID invalido"
        password = str(password or "")
        if password and not valid_password(password):
            return False, "Senha invalida (8 a 63 caracteres)"
        if self.simulated:
            self.ssid = ssid
            for net in self._sim_nets:
                net["active"] = net["ssid"] == ssid
            if ssid not in [n["ssid"] for n in self._sim_nets]:
                self._sim_nets.append(
                    {"ssid": ssid, "signal": 88, "secured": bool(password), "active": True}
                )
            return True, f"Conectado a {ssid} (simulado)"
        argv = ["nmcli", "dev", "wifi", "connect", ssid]
        if password:
            argv += ["password", password]
        out, ok = _run(argv, timeout=30)
        if ok:
            self.ssid = ssid
        return ok, out or ("Conectado a " + ssid if ok else "Falha ao conectar")

    def set_wifi(self, enabled):
        if not self.simulated:
            _run(["nmcli", "radio", "wifi", "on" if enabled else "off"])
        if not enabled:
            self.ssid = "Desconectado"
        else:
            self.ssid = self._active_ssid() or (
                self.ssid if self.ssid != "Desconectado" else "ArchyOS-Lab"
            )

    def set_bluetooth(self, enabled):
        if not self.simulated:
            _run(["rfkill", "unblock" if enabled else "block", "bluetooth"])
            _run(["bluetoothctl", "power", "on" if enabled else "off"])

    def set_ssh(self, enabled):
        if not self.simulated:
            action = "start" if enabled else "stop"
            for unit in ("sshd", "ssh"):
                _, ok = _run(["systemctl", action, unit])
                if ok:
                    break

    def set_hotspot(self, enabled):
        if not self.simulated:
            if enabled:
                _run(
                    [
                        "nmcli", "dev", "wifi", "hotspot", "ifname", "wlan0",
                        "ssid", "ArchyOS", "password", self.hotspot_password(),
                    ],
                    timeout=30,
                )
            else:
                _run(["nmcli", "connection", "down", "Hotspot"])
        if enabled:
            self.ssid = "ArchyOS"

    # ------------------------------------------------------------------
    def bluetooth_devices(self):
        if self.simulated:
            return [dict(d) for d in self._bt_devices]

        devices = []
        out, _ = _run(["bluetoothctl", "devices"])
        for line in out.splitlines():
            parts = line.split(" ", 2)
            if len(parts) < 3 or not MAC_RE.fullmatch(parts[1]):
                continue
            mac, name = parts[1], parts[2].strip()[:60]
            info, _ = _run(["bluetoothctl", "info", mac])
            devices.append(
                {
                    "name": name,
                    "mac": mac,
                    "kind": "Caixa de som" if "audio" in info.lower() else "Dispositivo",
                    "paired": "Paired: yes" in info,
                    "connected": "Connected: yes" in info,
                }
            )
        return devices

    def pair_bluetooth(self, name):
        name = str(name or "")
        if self.simulated:
            for device in self._bt_devices:
                if device["name"] == name:
                    device["paired"] = True
                    for other in self._bt_devices:
                        other["connected"] = other is device
                    return True, f"{name} pareado"
            return False, "Dispositivo não encontrado"

        target = next((d for d in self.bluetooth_devices() if d["name"] == name), None)
        if target is None or not MAC_RE.fullmatch(str(target.get("mac", ""))):
            return False, "Dispositivo não encontrado"
        _run(["bluetoothctl", "pair", target["mac"]], timeout=25)
        out, _ = _run(["bluetoothctl", "connect", target["mac"]], timeout=25)
        ok = "successful" in out.lower() or "connected" in out.lower()
        return ok, out or (f"{name} pareado" if ok else "Falha ao parear")

    def connected_bluetooth(self):
        for device in self.bluetooth_devices():
            if device.get("connected"):
                return str(device.get("name", ""))
        return ""

    # ------------------------------------------------------------------
    @staticmethod
    def audio_outputs():
        return list(AUDIO_OUTPUTS)

    def current_audio_output(self):
        if self.simulated:
            return ""
        sinks, _ = _run(["pactl", "list", "short", "sinks"])
        for line in sinks.splitlines():
            fields = line.split("\t")
            if len(fields) < 2:
                continue
            name = fields[1].lower()
            if "bluez" in name:
                return "Bluetooth"
            if "head" in name or "analog" in name:
                return "Fone P2"
            return "Alto-falante"
        return ""

    def set_audio_output(self, label):
        if label not in AUDIO_OUTPUTS:
            return False, "Saída invalida"
        if self.simulated:
            return True, label
        sinks, _ = _run(["pactl", "list", "short", "sinks"])
        wanted = None
        for line in sinks.splitlines():
            fields = line.split("\t")
            if len(fields) < 2:
                continue
            name = fields[1]
            low = name.lower()
            if label == "Bluetooth" and "bluez" in low:
                wanted = name
            elif label == "Fone P2" and ("head" in low or "analog" in low):
                wanted = name
            elif label == "Alto-falante" and not ("bluez" in low or "head" in low):
                wanted = name
            if wanted:
                break
        if wanted is None:
            return False, "Saída não encontrada"
        _, ok = _run(["pactl", "set-default-sink", wanted])
        return ok, label if ok else "Falha ao trocar a saída"
