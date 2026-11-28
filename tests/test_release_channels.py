"""Contract for the two ArchyOS update channels."""

import json
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
CONFIG = ROOT / "packaging" / "release-config.json"
UI_MANIFEST = ROOT / "store" / "updates" / "ui" / "ui-update.json"


def version_tuple(value):
    return tuple(int(part) for part in re.findall(r"\d+", str(value)))


class ReleaseChannelTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.config = json.loads(CONFIG.read_text(encoding="utf-8"))
        cls.manifest = json.loads(UI_MANIFEST.read_text(encoding="utf-8"))

    def test_factory_and_release_versions_are_separate(self):
        installed = str(self.config.get("uiUpdateVersion", ""))
        released = str(self.config.get("uiUpdateReleaseVersion", ""))
        self.assertTrue(installed, "uiUpdateVersion ausente")
        self.assertTrue(released, "uiUpdateReleaseVersion ausente")
        self.assertGreater(version_tuple(released), version_tuple(installed))
        self.assertTrue(self.config.get("enableUiUpdates", False))

    def test_manifest_is_complete_and_newer_than_factory(self):
        required = (
            "version", "released", "sha256", "size", "url",
            "changelog", "baseVersion", "minOsVersion",
        )
        missing = [key for key in required if key not in self.manifest]
        self.assertEqual(missing, [], f"campos ausentes: {missing}")
        self.assertEqual(self.manifest["version"], self.config["uiUpdateReleaseVersion"])
        self.assertRegex(self.manifest["sha256"], r"^[0-9a-f]{64}$")
        self.assertIsInstance(self.manifest["size"], int)
        self.assertGreater(self.manifest["size"], 0)
        self.assertTrue(
            self.manifest["url"].startswith(("http://", "https://")),
            "url precisa ser http(s)",
        )
        self.assertNotIn("@", self.manifest["url"], "url nao pode ter credenciais")
        self.assertGreater(
            version_tuple(self.manifest["version"]),
            version_tuple(self.config["uiUpdateVersion"]),
        )

    def test_manifest_url_matches_release_config(self):
        base = str(self.config["uiUpdateManifestUrl"]).rsplit("/", 1)[0]
        self.assertEqual(self.manifest["url"], f"{base}/ui-update-{self.manifest['version']}.tar.gz")


if __name__ == "__main__":
    unittest.main()
