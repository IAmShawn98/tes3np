"""Generate AutoHotkey v2 FileInstall statements for the standalone Windows build.

Run from the repository root after copying the project to a staging directory.
The generated include is build-only and is not required for source execution.
"""
from pathlib import Path
import hashlib
import json
import sys

root = Path(sys.argv[1]).resolve()
output = root / "src" / "app" / "bundled-resources.generated.ahk"
# List runtime artwork, the font and its license, and the launcher workers.
# Keep editable PNG masters and checkout-only files out of the executable.
required = (
    "assets/backgrounds/launcher.png", "assets/backgrounds/character-book.png",
    "assets/backgrounds/character-book-editor.png",
    "assets/controls/button.png", "assets/controls/scroll-panel.png",
    "assets/controls/update-badge.png", "assets/controls/map-frame.png",
    "assets/controls/update-unread-circle.png",
    "assets/fonts/MysticCards.ttf", "assets/fonts/MysticCardsFontLicense.txt",
    "assets/happy-hour/jiub-happy-hour.png", "assets/happy-hour/pixie-dust.png",
    "assets/headings/quest.png", "assets/headings/together.png", "assets/icons/tes3np.ico",
    "assets/icons/discord.png",
    "scripts/import-macro.ps1", "scripts/extension-catalog.ps1", "scripts/toggle-expansion-pack.ps1",
    "scripts/import-expansion-pack.ps1", "scripts/select-expansion-package.ps1",
    "scripts/tes3np-updater.ps1", "scripts/fetch-release-notes.ps1",
)
required += (
    "assets/carousel/clean.png",
    "assets/christmas/background.png", "assets/christmas/jiub.png",
    "assets/christmas/jiub-happy-hour.png",
)
resources = []
for name in required:
    path = root / name
    if not path.is_file():
        raise SystemExit(f"Missing bundled resource: {path}")
    resources.append(path)
for species in ("argonian", "breton", "dark-elf", "high-elf", "imperial",
                "khajiit", "nord", "orc", "redguard", "wood-elf"):
    icon = root / "assets/icons/species" / f"{species}.ico"
    if icon.is_file():
        resources.append(icon)

digest = hashlib.sha256()
entries = []
for path in sorted(resources):
    relative = path.relative_to(root).as_posix()
    content = path.read_bytes()
    sha = hashlib.sha256(content)
    digest.update(relative.encode("utf-8"))
    digest.update(sha.digest())
    entries.append({"path": relative, "size": len(content), "sha256": sha.hexdigest()})
version = digest.hexdigest()
# Build-only evidence; runtime trust is the literal manifest inside the EXE,
# not this external JSON or the mutable cache marker.
resource_id = "v-" + version
(root / "bundled-resource-id.txt").write_text(resource_id + "\n", encoding="ascii")
(root / "bundled-resource-manifest.json").write_text(
    json.dumps({"version": version, "files": entries}, indent=2) + "\n", encoding="ascii")

lines = [
    "; Generated at build time. Do not edit.",
    "PrepareBundledResources(probe := false)",
    "{",
    "    manifest := Map()",
]
for entry in entries:
    relative = entry["path"].replace("/", "\\")
    if '"' in relative:
        raise SystemExit(f"Unsupported resource name: {relative}")
    lines.append(f'    manifest["{relative}"] := {{Size: {entry["size"]}, Hash: "{entry["sha256"]}"}}')
lines.extend([
    f'    InitializeBundledResourceCache(manifest, "{version}", ExtractBundledResources, probe)',
    "}",
    "",
    "ExtractBundledResources(stage)",
    "{",
])
for entry in entries:
    relative = entry["path"].replace("/", "\\")
    parent = entry["path"].rsplit("/", 1)[0].replace("/", "\\")
    lines.append(f'    ResourceExtractDirectory(stage, "{parent}")')
    # FileInstall source must be a literal. Never overwrite an existing entry.
    lines.extend([
        "    Loop 3",
        "    {",
        "        try",
        "        {",
        f'            FileInstall("{relative}", stage "\\{relative}", 0)',
        "            break",
        "        }",
        "        catch",
        "        {",
        "            if A_Index = 3",
        '                throw Error("Bundled resource extraction failed.")',
        "            Sleep(350)",
        "        }",
        "    }",
    ])
lines.extend(["}", ""])
output.write_text("\n".join(lines), encoding="utf-8")
print(f"Generated {len(resources)} embedded resources")
