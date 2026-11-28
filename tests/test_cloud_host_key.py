"""Cloud backup pins the VPS host key without manual cloud_known_hosts."""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from backend.cloud import CloudService


class FakeConfig:
    def __init__(self):
        self.values = {"cloud_auto": False}

    def get(self, key, default=None):
        return self.values.get(key, default)

    def set(self, key, value, persist=True):
        self.values[key] = value


class CloudHostKeyTests(unittest.TestCase):
    def test_first_backup_pins_key_once(self):
        calls = []
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "known_hosts"

            def fake_pin(service):
                calls.append(1)
                path.write_text("vps ssh-ed25519 AAAA\n", encoding="utf-8")
                service.cfg.set("cloud_known_hosts", "vps ssh-ed25519 AAAA")
                return True, "Host key do VPS fixada"

            with patch("backend.cloud.KNOWN_HOSTS_PATH", path), patch.object(
                CloudService, "pin_host_key", fake_pin
            ):
                service = CloudService(FakeConfig())
                self.assertEqual(service._known_hosts(), str(path))
                self.assertEqual(service._known_hosts(), str(path))
        self.assertEqual(len(calls), 1)

    def test_failed_pin_reports_clear_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "known_hosts"
            with patch("backend.cloud.KNOWN_HOSTS_PATH", path), patch.object(
                CloudService, "pin_host_key", lambda service: (False, "ssh-keyscan falhou")
            ):
                with self.assertRaises(RuntimeError) as raised:
                    CloudService(FakeConfig())._known_hosts()
        self.assertIn("ssh-keyscan", str(raised.exception))


if __name__ == "__main__":
    unittest.main()
