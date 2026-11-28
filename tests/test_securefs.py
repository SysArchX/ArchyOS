import io
import os
import pathlib
import tarfile
import tempfile
import unittest

from backend.securefs import (
    UnsafeInput,
    atomic_write_json,
    safe_extract_tar,
    safe_path,
    safe_subpath,
    valid_app_id,
    valid_package,
)


class SecureFsTests(unittest.TestCase):
    def test_identifiers(self):
        self.assertTrue(valid_app_id("calculator"))
        self.assertTrue(valid_app_id("terminal-plus"))
        self.assertFalse(valid_app_id("../config"))
        self.assertFalse(valid_app_id("/etc/passwd"))
        self.assertTrue(valid_package("curl"))
        self.assertFalse(valid_package("-rf"))
        self.assertFalse(valid_package("curl;rm"))

    def test_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            self.assertEqual(safe_path(root, "apps", "vault"), root / "apps" / "vault")
            for bad in ("..", "/etc", "", ".", "a/b"):
                with self.assertRaises(UnsafeInput):
                    safe_path(root, bad)
            with self.assertRaises(UnsafeInput):
                safe_subpath(root, "../outside")

    def test_atomic_json(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = pathlib.Path(tmp) / "state.json"
            atomic_write_json(target, {"ok": True})
            self.assertEqual(target.read_text(encoding="utf-8").strip(), '{\n  "ok": true\n}')
            if hasattr(os, "chmod") and os.name != "nt":
                self.assertEqual(target.stat().st_mode & 0o777, 0o600)

    def test_tar_rejects_traversal_and_links(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            archive = root / "bad.tar.gz"
            with tarfile.open(archive, "w:gz") as tar:
                data = b"x"
                info = tarfile.TarInfo("../escaped.txt")
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
            with self.assertRaises(UnsafeInput):
                safe_extract_tar(archive, root / "out")

    def test_tar_accepts_regular_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            archive = root / "good.tar.gz"
            with tarfile.open(archive, "w:gz") as tar:
                data = b"hello"
                info = tarfile.TarInfo("app/manifest.json")
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
            out = root / "out"
            safe_extract_tar(archive, out)
            self.assertEqual((out / "app" / "manifest.json").read_bytes(), b"hello")


if __name__ == "__main__":
    unittest.main()
