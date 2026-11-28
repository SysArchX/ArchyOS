"""Single-channel discovery of a newer ArchyOS System image."""

import io
import json
import unittest
from unittest.mock import patch

from backend.updater import UpdateManager


class FakeConfig:
    def __init__(self, version="1.1.0"):
        self.values = {
            "systemVersion": version,
            "systemUpdateManifestUrl": "https://example.com/archyos.update.json",
        }

    def get(self, key, default=None):
        return self.values.get(key, default)


def manifest(version):
    return json.dumps(
        {
            "version": version,
            "released": "2026-11-28T04:38:14Z",
            "sha256": "a" * 64,
            "size": 1024,
            "url": "https://example.com/image.img.xz",
            "changelog": "Teste",
        }
    ).encode("utf-8")


class SystemUpdateCheckTests(unittest.TestCase):
    def test_newer_release_is_offered(self):
        updater = UpdateManager(FakeConfig())
        with patch("backend.updater.urllib.request.urlopen", return_value=io.BytesIO(manifest("1.2.0"))):
            self.assertTrue(updater.check())
        self.assertTrue(updater.available)
        self.assertEqual(updater.info["version"], "1.2.0")
        self.assertEqual(updater.info["sha256"], "a" * 64)

    def test_same_version_is_not_offered(self):
        updater = UpdateManager(FakeConfig())
        with patch("backend.updater.urllib.request.urlopen", return_value=io.BytesIO(manifest("1.1.0"))):
            self.assertFalse(updater.check())
        self.assertFalse(updater.available)
        self.assertEqual(updater.info["version"], "")

    def test_invalid_manifest_is_reported(self):
        updater = UpdateManager(FakeConfig())
        with patch("backend.updater.urllib.request.urlopen", return_value=io.BytesIO(b"{}")):
            self.assertFalse(updater.check())
        self.assertTrue(updater.error)
        self.assertFalse(updater.available)

    def test_prepare_available_reuses_discovered_release(self):
        updater = UpdateManager(FakeConfig())
        with patch("backend.updater.urllib.request.urlopen", return_value=io.BytesIO(manifest("1.2.0"))):
            self.assertTrue(updater.check())
        with patch.object(updater, "prepare", return_value=True) as prepare:
            self.assertTrue(updater.prepare_available())
        prepare.assert_called_once()
        self.assertEqual(prepare.call_args.args[0]["version"], "1.2.0")

    def test_prepare_available_without_check_is_refused(self):
        updater = UpdateManager(FakeConfig())
        self.assertFalse(updater.prepare_available())
        self.assertTrue(updater.error)


if __name__ == "__main__":
    unittest.main()
