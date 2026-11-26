import os
import random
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


def _run(cmd, timeout=6):
    try:
        return subprocess.run(
            cmd,
            shell=True,
            capture_output=True,
            text=True,
            timeout=timeout,
            errors="replace",
        ).stdout.strip()
    except Exception:
        return ""


class NetworkService:
    """Wi-Fi / hotspot / SSH / Bluetooth / audio routing.

    Simulates on desktop, drives nmcli, rfkill, bluetoothctl and pactl on Linux.
    """

    def __init__(self):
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

    # ------------------------------------------------------------------
    def _active_ssid(self):
        out = _run("nmcli -t -f ACTIVE,SSID dev wifi")
        for line in out.splitlines():
            if line.startswith("yes:"):
                return line.split(":", 1)[1]
        return ""

    def scan(self):
        nets = []
        if self.simulated:
            for net in self._sim_nets:
                net["signal"] = max(12, min(99, int(net["signal"] + random.uniform(-4, 4))))
                net["active"] = net["ssid"] == self.ssid
                nets.append(dict(net))
            nets.sort(key=lambda n: (not n["active"], -n["signal"]))
            return nets

        out = _run("nmcli -t -f SSID,SIGNAL,SECURITY dev wifi list --rescan yes", timeout=12)
        seen = set()
        for line in out.splitlines():
            parts = line.rsplit(":", 2)
            if len(parts) < 3:
                continue
            ssid, signal, security = parts[0].strip(), parts[1].strip(), parts[2].strip()
            if not ssid or ssid in seen:
                continue
            seen.add(ssid)
            try:
                strength = int(signal)
            except Exception:
                strength = 0
            nets.append(
                {
                    "ssid": ssid,
                    "signal": strength,
                    "secured": bool(security) and security != "--",
                    "active": ssid == self.ssid,
                }
            )
        nets.sort(key=lambda n: (not n["active"], -n["signal"]))
        return nets

    # ------------------------------------------------------------------
    def connect(self, ssid, password):
        self.ssid = ssid
        if self.simulated:
            for net in self._sim_nets:
                net["active"] = net["ssid"] == ssid
            if ssid not in [n["ssid"] for n in self._sim_nets]:
                self._sim_nets.append(
                    {"ssid": ssid, "signal": 88, "secured": True, "active": True}
                )
            return True, f"Conectado a {ssid} (simulado)"
        out = _run(f'nmcli dev wifi connect "{ssid}" password "{password}"', timeout=30)
        ok = "successfully activated" in out.lower() or not out
        return ok, out or f"Conectado a {ssid}"

    def set_wifi(self, enabled):
        if not self.simulated:
            _run(f"nmcli radio wifi {'on' if enabled else 'off'}")
        if not enabled:
            self.ssid = "Desconectado"
        else:
            self.ssid = self._active_ssid() or (
                self.ssid if self.ssid != "Desconectado" else "ArchyOS-Lab"
            )

    def set_bluetooth(self, enabled):
        if not self.simulated:
            _run(f"rfkill {'unblock' if enabled else 'block'} bluetooth")
            _run(f"bluetoothctl power {'on' if enabled else 'off'}")

    def set_ssh(self, enabled):
        if not self.simulated:
            action = "start" if enabled else "stop"
            _run(f"systemctl {action} sshd || systemctl {action} ssh")

    def set_hotspot(self, enabled):
        if not self.simulated:
            if enabled:
                _run(
                    "nmcli dev wifi hotspot ifname wlan0 "
                    'ssid "ArchyOS" password "archyos123"'
                )
            else:
                _run('nmcli connection down "Hotspot"')
        if enabled:
            self.ssid = "ArchyOS"

    # ------------------------------------------------------------------
    def bluetooth_devices(self):
        if self.simulated:
            return [dict(d) for d in self._bt_devices]

        devices = []
        out = _run("bluetoothctl devices")
        for line in out.splitlines():
            parts = line.split(" ", 2)
            if len(parts) < 3 or not parts[1].count(":"):
                continue
            mac, name = parts[1], parts[2].strip()
            info = _run(f"bluetoothctl info {mac}")
            paired = "Paired: yes" in info
            connected = "Connected: yes" in info
            kind = "Caixa de som" if "audio" in info.lower() else "Dispositivo"
            devices.append(
                {
                    "name": name,
                    "mac": mac,
                    "kind": kind,
                    "paired": paired,
                    "connected": connected,
                }
            )
        return devices

    def pair_bluetooth(self, name):
        if self.simulated:
            for device in self._bt_devices:
                if device["name"] == name:
                    device["paired"] = True
                    for other in self._bt_devices:
                        other["connected"] = other is device
                    return True, f"{name} pareado"
            return False, "Dispositivo não encontrado"

        target = next((d for d in self.bluetooth_devices() if d["name"] == name), None)
        if target is None:
            return False, "Dispositivo não encontrado"
        _run(f"bluetoothctl pair {target['mac']}", timeout=25)
        out = _run(f"bluetoothctl connect {target['mac']}", timeout=25)
        ok = "successful" in out.lower() or "connected" in out.lower()
        return ok, out or f"{name} pareado"

    def connected_bluetooth(self):
        for device in self.bluetooth_devices():
            if device["connected"]:
                return device["name"]
        return ""

    # ------------------------------------------------------------------
    @staticmethod
    def audio_outputs():
        return list(AUDIO_OUTPUTS)

    def current_audio_output(self):
        if self.simulated:
            return ""

        sinks = _run("pactl list short sinks")
        if not sinks:
            return ""
        labels = []
        for line in sinks.splitlines():
            fields = line.split("\t")
            if len(fields) < 2:
                continue
            name = fields[1].lower()
            if "bluez" in name:
                labels.append("Bluetooth")
            elif "head" in name or "analog" in name:
                labels.append("Fone P2")
            else:
                labels.append("Alto-falante")
        return labels[0] if labels else ""

    def set_audio_output(self, label):
        if self.simulated:
            return True, label

        sinks = _run("pactl list short sinks")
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
        _run(f'pactl set-default-sink "{wanted}"')
        return True, label
