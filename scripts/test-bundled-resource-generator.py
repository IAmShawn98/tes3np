"""Inert generator fixture: independent allowlist and compiled literals."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

GENERATOR = Path(__file__).with_name("generate-bundled-resources.py")
REQUIRED = {
    "assets/christmas/background.png", "assets/christmas/jiub.png",
    "assets/christmas/jiub-happy-hour.png",
    "assets/backgrounds/launcher.png", "assets/backgrounds/character-book.png",
    "assets/backgrounds/character-book-editor.png",
    "assets/controls/button.png", "assets/controls/scroll-panel.png",
    "assets/controls/update-badge.png", "assets/controls/map-frame.png",
    "assets/controls/update-unread-circle.png", "assets/fonts/MysticCards.ttf",
    "assets/fonts/MysticCardsFontLicense.txt", "assets/happy-hour/jiub-happy-hour.png",
    "assets/happy-hour/pixie-dust.png", "assets/headings/quest.png",
    "assets/headings/together.png", "assets/icons/tes3np.ico", "assets/icons/discord.png",
    "scripts/toggle-expansion-pack.ps1", "scripts/import-expansion-pack.ps1",
    "scripts/select-expansion-package.ps1", "scripts/tes3np-updater.ps1",
    "scripts/fetch-release-notes.ps1", "assets/carousel/clean.png",
}
SPECIES = {f"assets/icons/species/{name}.ico" for name in (
    "argonian", "breton", "dark-elf", "high-elf", "imperial", "khajiit",
    "nord", "orc", "redguard", "wood-elf")}


def require(condition, message):
    if not condition:
        raise AssertionError(message)


# Owner-confirmed Altmer/Bosmer artwork identities. Both the editable master
# and the runtime ICO must stay under the correct race name; a deliberate
# artwork replacement must update these reviewed identities.
portrait_artwork = {
    "high-elf.ico": "bb27b0a7bd03347d4cc244da349a0b2c4250ab4fe9bec4a028aa22ccca8a1c10",
    "high-elf.png": "96244fa7fa966481846c47737f3ab6c680317077fd13d41d1355e17412e60982",
    "wood-elf.ico": "d0ae266721d39427bda52faab5a341812a8015c14e37a0c578f3280790d9f27a",
    "wood-elf.png": "ac8904162cba7c410a1fc77326ccbcc315102140a5c55b8dc844c0cc585b806f",
}
for name, expected in portrait_artwork.items():
    asset = GENERATOR.parent.parent / "assets/icons/species" / name
    require(asset.is_file() and hashlib.sha256(asset.read_bytes()).hexdigest() == expected,
            f"reviewed elf portrait artwork mismatch: {name}")


def generate(root, success=True):
    process = subprocess.run([sys.executable, str(GENERATOR), str(root)],
                             capture_output=True, text=True, check=False)
    require((process.returncode == 0) == success, "unexpected generator exit")
    if success:
        return ((root / "src/app/bundled-resources.generated.ahk").read_text(),
                (root / "bundled-resource-manifest.json").read_text(),
                (root / "bundled-resource-id.txt").read_text())


def verify(root, expected, output):
    generated, raw, identity = output
    manifest = json.loads(raw)
    require([item["path"] for item in manifest["files"]] == sorted(expected),
            "runtime allowlist mismatch")
    digest = hashlib.sha256()
    for item in manifest["files"]:
        path = item["path"]
        content = (root / path).read_bytes()
        sha = hashlib.sha256(content)
        require(item == {"path": path, "size": len(content), "sha256": sha.hexdigest()},
                "metadata does not match independent fixture bytes")
        digest.update(path.encode("utf-8"))
        digest.update(sha.digest())
        literal = path.replace("/", "\\")
        require(f'manifest["{literal}"] := {{Size: {len(content)}, Hash: "{sha.hexdigest()}"}}'
                in generated, "compiled manifest literal missing")
        require(f'FileInstall("{literal}", stage "\\{literal}", 0)' in generated,
                "literal exclusive extraction missing")
    require(manifest["version"] == digest.hexdigest() and
            identity.strip() == "v-" + digest.hexdigest(), "content identity differs")
    require(f'InitializeBundledResourceCache(manifest, "{digest.hexdigest()}", ExtractBundledResources, probe)'
            in generated, "compiled manifest is not passed to resource owner")
    require(len(re.findall(r'FileInstall\(', generated)) == len(expected) and
            len(re.findall(r'manifest\["', generated)) == len(expected),
            "unexpected literal extraction or manifest member")


# Keep the real compiled probe's name grammar aligned with the independent
# worker inventory. Membership and byte verification remain runtime gates.
probe_source = (GENERATOR.parent.parent / "src/app/bundled-resource-cache.ahk").read_text(encoding="utf-8")
probe = probe_source.split("ReportBundledResourceProbe(args)", 1)[1]
grammar = re.search(r'RegExMatch\(args\[2\], "([^"]+)"\)', probe)
require(grammar is not None, "worker probe grammar missing")
for worker in sorted(path.split("/")[-1] for path in REQUIRED if path.startswith("scripts/")):
    require(re.fullmatch(grammar.group(1), worker) is not None,
            f"worker probe rejects required worker: {worker}")
for invalid in ("../tes3np-updater.ps1", "scripts/tes3np-updater.ps1",
                r"scripts\tes3np-updater.ps1", "tes3np-updater.ps1:stream", "tes3np-updater.exe"):
    require(re.fullmatch(grammar.group(1), invalid) is None, "unsafe worker probe name accepted")
require("BundledWorkerPath(args[2])" in probe, "worker probe verification missing")

with tempfile.TemporaryDirectory(prefix="tes3np-resource-generator-") as temp:
    root = Path(temp)
    (root / "src/app").mkdir(parents=True)
    for name in REQUIRED | SPECIES | {"assets/icons/tes3np.png", "patches/tes3mp.exe",
                                      "assets/icons/species/nord.png", "scripts/extraneous.ps1",
                                      "scripts/import-macro.ps1", "scripts/extension-catalog.ps1"}:
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b"fixture\x00" + name.encode())
    first = generate(root)
    verify(root, REQUIRED | SPECIES, first)
    require(generate(root) == first, "generation is not deterministic")
    worker = root / "scripts/toggle-expansion-pack.ps1"
    data = worker.read_bytes()
    worker.write_bytes(bytes([data[0] ^ 1]) + data[1:])
    changed = generate(root)
    verify(root, REQUIRED | SPECIES, changed)
    require(changed[2] != first[2], "same-length mutation did not change identity")
    (root / "assets/icons/species/nord.ico").unlink()
    verify(root, (REQUIRED | SPECIES) - {"assets/icons/species/nord.ico"}, generate(root))
    worker.unlink()
    generate(root, success=False)
print("PASS | Bundled resource manifest, exact allowlist, deterministic generation, byte mutation, missing inputs and elf portrait artwork")
