"""Validate the exact user-facing TES3NP Windows ZIP without extracting it.

Usage: python scripts/check-windows-package.py dist/tes3np-windows.zip
This check never runs game code or modifies the installation.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import stat
import struct
import sys
import zipfile
from pathlib import Path, PurePosixPath

from render_user_guide import GUIDE_FILE, render_user_guide

REQUIRED_FILES = (
    "tes3np.exe",
    "tes3np-trainer-worker.exe",
    "RELEASE_NOTES.md",
    GUIDE_FILE,
    "licenses/AutoHotkey/license.txt",
    "licenses/AutoHotkey/REDISTRIBUTION-NOTICE.txt",
    "client/tes3mp.exe",
    "client/tes3mp-client-default.cfg",
    "client/defaults.bin",
    "client/openmw.cfg",
    "chat-host/tes3np.ChatHost.exe",
    "chat-host/chat.ini",
    "chat-host/chat.css",
    "chat-host/assets/DiscordInt.png",
    "chat-host/licenses/DotNet/LICENSE.TXT",
    "chat-host/licenses/DotNet/THIRD-PARTY-NOTICES.TXT",
    "chat-host/licenses/WindowsDesktop/LICENSE",
    "chat-host/licenses/WebView2/LICENSE.txt",
    "chat-host/licenses/WebView2/NOTICE.txt",
    "licenses/TES3MP/LICENSE",
    "licenses/TES3MP/DejaVuFontLicense.txt",
    "licenses/TES3MP/REDISTRIBUTION-NOTICE.txt",
)
MINIMUM_SIZE = {
    "tes3np.exe": 100_000,
    "tes3np-trainer-worker.exe": 100_000,
    "client/tes3mp.exe": 100_000,
    "chat-host/tes3np.ChatHost.exe": 100_000,
}
RUNTIME_ROOTS = {"client", "chat-host", "licenses"}
LEGACY_RUNTIME = "runtime/AutoHotkey64.exe"
ROOT_FILES = {"tes3np.exe", "tes3np-trainer-worker.exe", "release_notes.md", GUIDE_FILE.casefold()}


def console_file_map(entries: list[dict]) -> dict[str, str]:
    result: dict[str, str] = {}
    for entry in entries:
        name, checksum = entry["path"], entry["sha256"]
        if (not re.fullmatch(r"[A-Za-z0-9_-]+(?:[.][A-Za-z0-9_-]+)*(?:/[A-Za-z0-9_-]+(?:[.][A-Za-z0-9_-]+)*)*", name)
                or re.search(r"(^|/)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])([.]|/|$)", name, re.I)
                or (name != "tes3mp.exe" and not name.lower().endswith(".dll"))
                or not re.fullmatch(r"[0-9a-fA-F]{64}", checksum)
                or name.casefold() in result):
            raise ValueError(f"Invalid or duplicate console-client inventory entry: {name}")
        result[name.casefold()] = checksum.lower()
    return result


def approved_console_map(candidate: dict) -> dict[str, str]:
    approved = console_file_map(candidate["files"])
    if (candidate["dllCount"] != 45 or len(approved) != 46
            or approved.get("tes3mp.exe") != candidate["executableSha256"].lower()
            or not all(name.casefold() in approved for name in candidate["requiredDlls"])):
        raise ValueError("Incomplete or inconsistent approved console-client inventory")
    return approved


def check_console_client(archive: zipfile.ZipFile, root: Path, executable: bytes,
                         members: dict[str, zipfile.ZipInfo]) -> None:
    candidate = json.loads((root / "research/markerless/console-candidate.json").read_text(encoding="utf-8"))
    approved = approved_console_map(candidate)
    if hashlib.sha256(executable).hexdigest() != approved["tes3mp.exe"]:
        raise ValueError("Packaged console executable does not match the playtested build")
    if len(executable) < 64 or executable[:2] != b"MZ":
        raise ValueError("Packaged console client has no Windows executable header")
    pe = struct.unpack_from("<I", executable, 0x3C)[0]
    if (pe + 94 > len(executable) or executable[pe:pe + 4] != b"PE\0\0"
            or struct.unpack_from("<H", executable, pe + 4)[0] != 0x8664
            or struct.unpack_from("<H", executable, pe + 24)[0] != 0x20B
            or struct.unpack_from("<H", executable, pe + 92)[0] != 3):
        raise ValueError("Packaged markerless client must be a Windows x64 console executable")

    source_dir = "licenses/TES3MP/markerless-source/"
    for name in ("README.md", "build-markerless.ps1", "Restore-Markerless-Console.ps1",
                 "tes3mp-0.8.1-markerless-experimental.patch", "tes3mp-release-console.patch",
                 "CrabNet-LICENSE.txt"):
        expected = (root / "research/markerless" / name).read_bytes().replace(b"\r\n", b"\n")
        if archive.read(members[(source_dir + name).casefold()]).replace(b"\r\n", b"\n") != expected:
            raise ValueError(f"Packaged markerless source material or notice differs: {name}")

    manifest = json.loads(archive.read(members[(source_dir + "client-files.json").casefold()]).decode("utf-8-sig"))
    if console_file_map(manifest["files"]) != approved:
        raise ValueError("Packaged console-client manifest differs from approved inventory")
    for name, expected in approved.items():
        member = members["client/" + name]
        if hashlib.sha256(archive.read(member)).hexdigest() != expected:
            raise ValueError(f"Packaged console-client file differs from approved inventory: {name}")


def check_trainer_worker(worker: bytes, launcher: bytes, expected_hash: str | None) -> None:
    # Require the minimal PE signature in addition to the package size gate.
    # Runtime identity is independently verified by the compiled launcher.
    if len(worker) < 64 or worker[:2] != b"MZ" or worker == launcher:
        raise ValueError("Invalid fixed Trainer worker executable")
    pe_offset = struct.unpack_from("<I", worker, 0x3C)[0]
    if pe_offset < 64 or pe_offset + 4 > len(worker) or worker[pe_offset:pe_offset + 4] != b"PE\0\0":
        raise ValueError("Invalid fixed Trainer worker PE signature")
    if expected_hash is not None and (
        not re.fullmatch(r"[0-9a-f]{64}", expected_hash)
        or hashlib.sha256(worker).hexdigest() != expected_hash
    ):
        raise ValueError("Packaged Trainer worker differs from compiled launcher identity")


def check_legacy_runtime_layout(members: dict[str, zipfile.ZipInfo],
                                legacy_update_compatibility: bool) -> None:
    # The historical installed updater requires this exact file. Do not
    # silently accept it in a normal native-only development package.
    entries = {name for name in members if name == "runtime" or name.startswith("runtime/")}
    if not legacy_update_compatibility:
        if entries:
            raise ValueError("Native-only package contains retired standalone interpreter content")
        return
    required = LEGACY_RUNTIME.casefold()
    if required not in entries:
        raise ValueError("Legacy updater requires runtime/AutoHotkey64.exe; native-only ZIP is development-only")
    if entries - {"runtime", required}:
        raise ValueError("Unexpected legacy compatibility runtime member")
    item = members[required]
    if item.filename.endswith(("/", "\\")) or item.file_size < 100_000:
        raise ValueError("Legacy updater compatibility file is not a complete executable")
    if "runtime" in members and not members["runtime"].filename.endswith(("/", "\\")):
        raise ValueError("Legacy compatibility runtime must be a directory")


def check_package(path: Path, require_console_client: bool = False, trainer_worker_sha256: str | None = None,
                  legacy_update_compatibility: bool = False) -> None:
    if not path.is_file():
        raise ValueError(f"Package does not exist: {path}")
    with zipfile.ZipFile(path) as archive:
        members: dict[str, zipfile.ZipInfo] = {}
        for entry in archive.infolist():
            name = entry.filename.replace("\\", "/")
            normalized = name.rstrip("/")
            parts = normalized.split("/")
            if (not normalized or any(not part or part in {".", ".."} or ":" in part
                    or part.rstrip(" .") != part for part in parts)):
                raise ValueError(f"Unsafe path inside package: {name!r}")
            if entry.create_system == 3 and stat.S_ISLNK(entry.external_attr >> 16):
                raise ValueError(f"Linked entry inside package: {name!r}")
            if normalized.casefold() in members:
                raise ValueError(f"Duplicate or case-conflicting package entry: {name!r}")
            members[normalized.casefold()] = entry
        for name in members:
            for parent in PurePosixPath(name).parents:
                entry = members.get(parent.as_posix())
                if entry is not None and not entry.filename.endswith(("/", "\\")):
                    raise ValueError(f"Package file blocks a directory path: {parent}")

        check_legacy_runtime_layout(members, legacy_update_compatibility)
        allowed_roots = RUNTIME_ROOTS | ({"runtime"} if legacy_update_compatibility else set())
        for name in members:
            if name not in ROOT_FILES and name.split("/", 1)[0] not in allowed_roots:
                raise ValueError(f"Unexpected package root entry: {name}")
        missing = [item for item in REQUIRED_FILES
                   if item.casefold() not in members or members[item.casefold()].filename.endswith(("/", "\\"))]
        if missing:
            raise ValueError("Windows package is missing: " + ", ".join(missing))
        for name in REQUIRED_FILES:
            if members[name.casefold()].file_size == 0:
                raise ValueError(f"Required package file is empty: {name}")
        for name, minimum in MINIMUM_SIZE.items():
            if members[name.casefold()].file_size < minimum:
                raise ValueError(f"Packaged executable is suspiciously small: {name}")

        check_trainer_worker(archive.read(members["tes3np-trainer-worker.exe"]),
                             archive.read(members["tes3np.exe"]), trainer_worker_sha256)

        if legacy_update_compatibility:
            # Build independently checks that the file is the verified
            # upstream interpreter. The archive gate also rejects non-PE
            # data and accidental substitution of launcher or Trainer.
            interpreter = archive.read(members[LEGACY_RUNTIME.casefold()])
            try:
                check_trainer_worker(interpreter, archive.read(members["tes3np.exe"]), None)
                if interpreter == archive.read(members["tes3np-trainer-worker.exe"]):
                    raise ValueError("Trainer cannot serve as the legacy compatibility interpreter")
            except ValueError as exc:
                raise ValueError("Invalid legacy updater compatibility executable") from exc

        root = Path(__file__).resolve().parents[1]
        state = (root / "src/state.ahk").read_text(encoding="utf-8-sig")
        version = re.search(r'AppConfig\s*:=\s*\{Version:\s*"([^"]+)"', state)
        notes = archive.read(members["release_notes.md"]).decode("utf-8-sig")
        if not version or not re.search(rf"^##[ \t]+v{re.escape(version[1])}(?=\s|$)", notes, re.MULTILINE):
            raise ValueError("Packaged release notes do not contain the launcher version")

        guide_source = (root / "docs/USER-GUIDE.md").read_text(encoding="utf-8-sig")
        expected_guide = render_user_guide(guide_source).encode("utf-8")
        if archive.read(members[GUIDE_FILE.casefold()]) != expected_guide:
            raise ValueError("Packaged user guide differs from docs/USER-GUIDE.md")

        executable = archive.read(members["client/tes3mp.exe"])
        has_console_manifest = "licenses/tes3mp/markerless-source/client-files.json" in members
        if require_console_client and not has_console_manifest:
            raise ValueError("Windows package is missing the markerless client file manifest")
        if has_console_manifest:
            check_console_client(archive, root, executable, members)
        else:
            manifest = json.loads((root / "patches/manifest.json").read_text(encoding="utf-8-sig"))
            entry = next((f for f in manifest["Files"] if f["Path"] == "markerless/tes3mp.exe"), None)
            if not entry or hashlib.sha256(executable).hexdigest() != entry["SHA256"].casefold():
                raise ValueError("Packaged TES3MP executable SHA-256 differs from manifest")

        bad_entry = archive.testzip()
        if bad_entry is not None:
            raise ValueError(f"Corrupted compressed package member: {bad_entry}")

    print(f"PASS: packaged ZIP structure, integrity and markerless checksum: {path}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", nargs="?", type=Path, default=Path("dist/tes3np-windows.zip"))
    parser.add_argument("--require-console-client", action="store_true")
    parser.add_argument("--trainer-worker-sha256")
    parser.add_argument("--legacy-update-compatibility", action="store_true",
                        help="Require the exact legacy interpreter member for pre-native updater compatibility")
    args = parser.parse_args()
    try:
        check_package(args.path, args.require_console_client, args.trainer_worker_sha256,
                      args.legacy_update_compatibility)
    except (OSError, KeyError, TypeError, ValueError, zipfile.BadZipFile) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
