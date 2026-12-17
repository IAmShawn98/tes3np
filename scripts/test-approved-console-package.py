"""Inert approved-console inventory/package tests; never execute fixture bytes."""
import copy
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile

spec = importlib.util.spec_from_file_location("package_check", Path(__file__).with_name("check-windows-package.py"))
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)


class ApprovedConsoleTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        research = self.root / "research/markerless"
        research.mkdir(parents=True)
        self.research = research
        # Fake PE header satisfies structural checks only; never executed.
        exe = bytearray(256)
        exe[:2] = b"MZ"
        struct.pack_into("<I", exe, 0x3C, 64)
        exe[64:68] = b"PE\0\0"
        struct.pack_into("<H", exe, 68, 0x8664)
        struct.pack_into("<H", exe, 88, 0x20B)
        struct.pack_into("<H", exe, 156, 3)
        self.payload = {"tes3mp.exe": bytes(exe)}
        self.payload.update({f"plugins/test-{i}.dll": f"inert-{i}".encode() for i in range(45)})
        self.entries = [{"path": name, "sha256": hashlib.sha256(data).hexdigest()} for name, data in self.payload.items()]
        self.candidate = {"files": self.entries, "executableSha256": self.entries[0]["sha256"], "dllCount": 45,
                          "requiredDlls": ["plugins/test-0.dll"]}
        (research / "console-candidate.json").write_text(json.dumps(self.candidate), encoding="utf-8")
        self.notices = ("README.md", "build-markerless.ps1", "Restore-Markerless-Console.ps1",
                        "tes3mp-0.8.1-markerless-experimental.patch", "tes3mp-release-console.patch",
                        "CrabNet-LICENSE.txt")
        for name in self.notices:
            (research / name).write_bytes(b"inert notice")

    def verify(self, payload=None, manifest=None, omit_notice=False):
        payload = self.payload if payload is None else payload
        manifest = self.entries if manifest is None else manifest
        buf = io.BytesIO()
        directory = "licenses/TES3MP/markerless-source/"
        with zipfile.ZipFile(buf, "w") as archive:
            for name, data in payload.items():
                archive.writestr("client/" + name, data)
            archive.writestr("client/upstream-only.dll", b"unrelated upstream fixture")
            for name in self.notices:
                if omit_notice and name == "README.md":
                    continue
                archive.writestr(directory + name, (self.research / name).read_bytes())
            archive.writestr(directory + "client-files.json", json.dumps({"files": manifest}))
        with zipfile.ZipFile(buf) as archive:
            members = {entry.filename.casefold(): entry for entry in archive.infolist()}
            checker.check_console_client(archive, self.root, payload["tes3mp.exe"], members)

    def test_approved_payload_and_unrelated_upstream_file(self):
        self.verify()

    def test_changed_dll_with_edited_manifest(self):
        payload = dict(self.payload)
        payload["plugins/test-0.dll"] = b"changed"
        manifest = copy.deepcopy(self.entries)
        manifest[1]["sha256"] = hashlib.sha256(b"changed").hexdigest()
        with self.assertRaisesRegex(ValueError, "manifest differs"):
            self.verify(payload, manifest)

    def test_changed_dll_without_edited_manifest(self):
        payload = dict(self.payload)
        payload["plugins/test-0.dll"] = b"changed"
        with self.assertRaisesRegex(ValueError, "file differs"):
            self.verify(payload)

    def test_wrong_exe(self):
        payload = dict(self.payload)
        payload["tes3mp.exe"] += b"changed"
        with self.assertRaisesRegex(ValueError, "executable"):
            self.verify(payload)

    def test_missing_dll(self):
        payload = dict(self.payload)
        del payload["plugins/test-1.dll"]
        with self.assertRaises(KeyError):
            self.verify(payload)

    def test_manifest_invalid_or_wrong_set(self):
        for new_path in ("plugins/TEST-1.dll", "plugins/new.dll", "../outside.dll", "plugins/CON.dll"):
            with self.subTest(new_path=new_path):
                manifest = copy.deepcopy(self.entries)
                manifest[1]["path"] = new_path
                with self.assertRaises(ValueError):
                    self.verify(manifest=manifest)
        with self.assertRaises(ValueError):
            self.verify(manifest=self.entries[:-1])
        with self.assertRaises(ValueError):
            self.verify(manifest=self.entries + [{"path": "extra.dll", "sha256": "0" * 64}])

    def test_missing_corresponding_notice(self):
        with self.assertRaises(KeyError):
            self.verify(omit_notice=True)


if __name__ == "__main__":
    unittest.main()
