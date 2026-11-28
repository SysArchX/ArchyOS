import hashlib
import json
import os
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
CATALOG = ROOT / "store" / "catalog.json"
PACKAGES = ROOT / "store" / "packages"


class CatalogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = json.loads(CATALOG.read_text(encoding="utf-8"))
        cls.entries = cls.data.get("apps", []) if isinstance(cls.data, dict) else cls.data
        icon_qml = (ROOT / "ui" / "Icon.qml").read_text(encoding="utf-8")
        cls.icons = set(re.findall(r'n\s*===\s*"([^"]+)"', icon_qml))

    def test_count_and_ids(self):
        expected = int(os.environ.get("ARCHYOS_EXPECTED_PACKAGES", "70"))
        self.assertEqual(len(self.entries), expected)
        ids = [entry["id"] for entry in self.entries]
        self.assertEqual(len(ids), len(set(ids)))
        for app_id in ids:
            self.assertRegex(app_id, r"^[a-z0-9][a-z0-9-]{1,40}$")

    def test_selected_batch_is_present_and_deduplicated(self):
        ids = {entry["id"] for entry in self.entries}
        required = {
            "mail", "browser", "stopwatch", "hashgen", "taxcalc", "pacman",
            "torrent", "music", "gallery", "downloader", "processes",
            "weather", "currency", "tasks", "qrcode", "textedit", "rss",
            "astronomy", "zip", "vault", "logs", "ssh", "ping", "periodic",
            "temperature",
        }
        self.assertTrue(required.issubset(ids), f"faltando: {sorted(required - ids)}")
        self.assertNotIn("feeds", ids)
        self.assertNotIn("podcast-player", ids)

    def test_no_duplicate_names_or_orphan_packages(self):
        names = [str(entry.get("name", "")).strip().lower() for entry in self.entries]
        self.assertEqual(len(names), len(set(names)), "nomes de apps duplicados")
        expected = {f"{entry['id']}.tar.gz" for entry in self.entries}
        actual = {path.name for path in PACKAGES.glob("*.tar.gz")}
        self.assertEqual(actual, expected, f"pacotes órfãos: {sorted(actual - expected)}")

    def test_required_fields(self):
        for entry in self.entries:
            with self.subTest(app=entry.get("id")):
                self.assertTrue(str(entry.get("name", "")).strip())
                self.assertTrue(str(entry.get("description", "")).strip())
                self.assertTrue(str(entry.get("category", "")).strip())
                self.assertIn(entry.get("icon"), self.icons)
                self.assertTrue(str(entry.get("tint", "")).startswith("#"))
                self.assertIsInstance(entry.get("ram"), int)
                self.assertIsInstance(entry.get("pacman"), list)

    def test_packages_exist_and_match_hashes(self):
        for entry in self.entries:
            package = PACKAGES / f"{entry['id']}.tar.gz"
            self.assertTrue(package.exists(), f"missing {package}")
            digest = hashlib.sha256(package.read_bytes()).hexdigest()
            if entry.get("sha256"):
                self.assertEqual(entry["sha256"], digest, entry["id"])
            if entry.get("bytes"):
                self.assertEqual(entry["bytes"], package.stat().st_size, entry["id"])


if __name__ == "__main__":
    unittest.main()
