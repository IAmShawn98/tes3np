"""Synthetic fixed-worker package gate tests; no executable is run."""
import hashlib
import importlib.util
import struct
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("package_check", Path(__file__).with_name("check-windows-package.py"))
package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package)


def fake_pe():
    data = bytearray(128)
    data[:2] = b"MZ"
    struct.pack_into("<I", data, 0x3C, 64)
    data[64:68] = b"PE\0\0"
    return bytes(data)


class TrainerPackageTests(unittest.TestCase):
    def test_matching_worker_hash(self):
        worker = fake_pe()
        package.check_trainer_worker(worker, b"launcher", hashlib.sha256(worker).hexdigest())

    def test_wrong_hash(self):
        with self.assertRaises(ValueError):
            package.check_trainer_worker(fake_pe(), b"launcher", "0" * 64)

    def test_missing_or_invalid_hash(self):
        with self.assertRaises(ValueError):
            package.check_trainer_worker(fake_pe(), b"launcher", "")

    def test_launcher_substitution(self):
        with self.assertRaises(ValueError):
            package.check_trainer_worker(fake_pe(), fake_pe(), None)

    def test_retired_extension_workers(self):
        root = Path(__file__).resolve().parents[1]
        generator = (root / "scripts/generate-bundled-resources.py").read_text()
        bootstrap = (root / "src/app/bootstrap.ahk").read_text(encoding="utf-8-sig")
        cache = (root / "src/app/bundled-resource-cache.ahk").read_text(encoding="utf-8-sig")
        for name in ("import-macro.ps1", "extension-catalog.ps1"):
            self.assertNotIn(f'"scripts/{name}"', generator)
            self.assertIn(f'name = "{name}"', cache)
        self.assertNotIn("SetTimer(StartOfficialCatalogMonitoring", bootstrap)
        self.assertIn("RecoverOfficialExtensionUpdates()", bootstrap)
        macros = (root / "src/ui/macros.ahk").read_text(encoding="utf-8-sig")
        catalog = (root / "src/ui/extension-catalog.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("LegacyExtensionsRetired()\n{\n    return true", macros)
        for signature in ("ImportMacroPackage(*)", "RunSelectedMacro(*)",
                          "RemoveInstalledMacroItem(macro, officialId := \"\")"):
            self.assertIn(signature + "\n{\n    if LegacyExtensionsRetired()", macros)
        for signature in ("StartOfficialCatalogWorker(mode, entry := 0, item := 0)",
                          "StartOfficialPackageImport(entry, target := 0)"):
            self.assertIn(signature + "\n{\n    if LegacyExtensionsRetired()", catalog)

    def test_invalid_executable(self):
        for data in (b"", b"MZ" + bytes(100), bytes(100)):
            with self.subTest(data=data), self.assertRaises(ValueError):
                package.check_trainer_worker(data, b"launcher", None)


if __name__ == "__main__":
    unittest.main()
