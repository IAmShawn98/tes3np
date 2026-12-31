"""Dependency-free source and payload validation for the launcher."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path, PurePosixPath

from game_chat_source import game_chat_sources

ROOT = Path(__file__).resolve().parents[1]
TEXT_SUFFIXES = {".ahk", ".ps1", ".py", ".md", ".yml", ".json"}
SKIP_DIRS = {".git", ".venv", ".vscode", ".idea", "__pycache__", "dist", "build", "bin", "obj"}
REQUIRED_ASSETS = (
    "christmas/background.png", "christmas/jiub.png", "christmas/jiub-happy-hour.png",
    "backgrounds/launcher.png", "backgrounds/character-book.png", "backgrounds/character-book-editor.png",
    "controls/scroll-panel.png", "controls/button.png", "controls/map-frame.png",
    "headings/quest.png", "headings/together.png", "icons/tes3np.ico",
)


def project_files() -> list[Path]:
    """Exclude operational data even if somebody accidentally copies it locally."""
    files = []
    for path in ROOT.rglob("*"):
        relative = path.relative_to(ROOT)
        if not path.is_file() or any(part in SKIP_DIRS for part in relative.parts):
            continue
        if path.suffix.lower() in {".log", ".tmp", ".bak", ".zip", ".pyc"}:
            continue
        if path.name.lower().endswith(".ini") or path.name.startswith(".env"):
            continue
        if relative.parts[0] == "client":
            continue
        if any(part in {"patch-jobs", "macros"} for part in relative.parts[:-1]):
            continue
        if path.suffix.lower() == ".exe" and relative.as_posix() != "patches/markerless/tes3mp.exe":
            continue
        files.append(path)
    return sorted(files)


def ahk_tokens(text: str) -> str:
    """Mask comments and strings for structural checks, keeping line numbers.

    This supports the source's ordinary quoted strings and comments. It is not
    an AutoHotkey parser and must not be advertised as runtime validation.
    """
    output = []
    quote = ""
    comment = False
    block = False
    index = 0
    while index < len(text):
        char = text[index]
        pair = text[index:index + 2]
        if block:
            if pair == "*/":
                output.extend("  ")
                index += 2
                block = False
                continue
            output.append("\n" if char == "\n" else " ")
        elif comment:
            output.append("\n" if char == "\n" else " ")
            if char == "\n":
                comment = False
        elif quote:
            if char == "`" and index + 1 < len(text):
                output.extend("  ")
                index += 2
                continue
            if char == quote:
                quote = ""
            output.append("\n" if char == "\n" else " ")
        elif char in {"'", '"'}:
            quote = char
            output.append(" ")
        elif pair == "/*":
            output.extend("  ")
            index += 2
            block = True
            continue
        elif char == ";":
            comment = True
            output.append(" ")
        else:
            output.append(char)
        index += 1
    if quote or block:
        raise ValueError("Unterminated string or block comment")
    return "".join(output)


def check(allow_missing_payload: bool = False) -> None:
    errors = []
    declarations = {}
    files = project_files()
    for asset in REQUIRED_ASSETS:
        if not (ROOT / "assets" / asset).is_file():
            errors.append(f"Missing required artwork: assets/{asset}")
    for path in files:
        relative = path.relative_to(ROOT).as_posix()
        if relative.startswith("patches/") or path.suffix not in TEXT_SUFFIXES:
            continue
        text = path.read_text(encoding="utf-8-sig")
        if any(line.rstrip() != line for line in text.splitlines()):
            errors.append(f"{relative}: trailing whitespace")
        if not text.endswith("\n"):
            errors.append(f"{relative}: missing final newline")
        if path.suffix != ".ahk":
            continue
        try:
            tokens = ahk_tokens(text)
            stack = []
            for position, char in enumerate(tokens):
                if char in "({[":
                    stack.append(char)
                elif char in ")}]":
                    if not stack or stack.pop() != dict(zip(")}]", "({["))[char]:
                        raise ValueError(f"Mismatched delimiter at line {tokens[:position].count(chr(10)) + 1}")
            if stack:
                raise ValueError("Unclosed delimiter")
            for match in re.finditer(r"(?m)^(\w+)\([^\n]*\)\s*\n\{", tokens):
                # The standalone fixture intentionally defines inert versions
                # of functions from the full launcher. They must not count as
                # duplicates: only the real executable's includes define its
                # production function namespace. Still check fixture syntax,
                # balance, whitespace and #Include paths above/below.
                if relative in {"scripts/test-expansion-diagnostics.ahk", "scripts/test-custom-client-cache.ahk"}:
                    continue
                name = match[1].lower()
                if name in declarations:
                    errors.append(f"{relative}: duplicate function {match[1]} ({declarations[name]})")
                declarations[name] = relative
            for match in re.finditer(r"(?i)\b(buffer|gui|map|array)\s*:=\s*\1\s*\(", tokens):
                errors.append(f"{relative}: local name shadows {match[1]} constructor")
            for match in re.finditer(r"(?m)^#Include\s+(.+)$", text):
                include_text = match[1].strip().replace("\\", "/")
                # Existing application includes are rooted at the repo;
                # standalone diagnostic fixture scripts may include their
                # neighbor paths relative to the file containing #Include.
                # SDK modules resolve their sibling includes via A_LineFile.
                if relative.startswith("sdk/") and include_text.startswith("%A_LineFile%/../"):
                    include_text = include_text.removeprefix("%A_LineFile%/../")
                    include = path.parent / include_text
                else:
                    include = ROOT / include_text
                if not include.is_file():
                    include = path.parent / include_text
                if not include.is_file():
                    errors.append(f"{relative}: missing include {match[1]}")
        except ValueError as error:
            errors.append(f"{relative}: {error}")
    # Retired scheduler and unreachable launch-all feature: no live
    # compilation root, orphan callback or persisted event transfer should
    # silently reintroduce automated logins or a hidden UI control.
    retired_names = (
        "daily-login-scheduler.ahk", "LoadDailyLoginSchedule",
        "ScheduledEvents", "ScheduledEvent", "ScheduledDailyLogin",
        "ScheduledLoginAction", "ScheduledCountdown", "ShowMissedScheduledEvents",
        "GetScheduledEvent", "MarkScheduledDailyLoginComplete",
        "CancelScheduledDailyLoginForToday", "SaveScheduledEventShutdownTime",
        "OpenScheduledEvents", "CloseScheduledEventsBook",
        "V016DailyLoginControls", "OpenDailyLoginScheduleSettings",
        "LaunchAllCharacters", "ShowLaunchAllExplanation",
        "AcceptLaunchAllExplanation", "LaunchCharacterButton",
        "HideLaunchAllExplanation", "ClaimWaitMs",
        "OpenTroubleshooting", "OpenLauncherLog", "ClearLauncherLog",
        "CopyLauncherDiagnostics", "BuildLauncherDiagnostics",
        "ResetDisplayAccessibility",
        # Dead preview chat window replaced by the embedded authenticated host.
        "OpenInGameChatWindow", "ResizeInGameChatWindow",
        "OpenInGameDiscordChannel", "InGameChatGui",
        # Unreachable startup dialog / old message handler.
        "ShowStartupChoice", "LaunchFromStartup", "ManageFromStartup",
        "OpenFromStartup", "LauncherChatCommandClick",
        # Retired intermediate UI helper and checkbox toggle variants.
        "AddMagicCardsInteractiveLabel", "ToggleV016ReadabilityParts",
        "ToggleV016FollowWindows",
        # First-run scanner/status overlay superseded by CheckFirstRunMorrowind.
        "OfferFirstRunSetup", "BeginGameDetectionDisplay",
        "EndGameDetectionDisplay", "RefreshGameDetectionText",
        "GameDetectionActive", "LauncherHelpText",
        # More dynamically unreachable legacy aliases / redundant implementations.
        "CheckModifiedClientForPatch", "ShouldSkipMarkerless",
        "BundledMarkerlessHash", "ConfirmInstalledUpdate",
        "HasSavedCharacters", "OpenMacros",
        "IsTES3MPSetupComplete", "BeginStartupPatchCheck",
        "FindTES3MPFolder", "FinishLauncherStartup", "ResizeEmbeddedInGameChat",
        "CharacterMenuButton", "SanitizeDiagnosticPath", "SetClientStatus",
        # Unused proprietary bitmap-font rasterizer path replaced by
        # the bundled native Mystic Cards TrueType font.
        "FindVanillaMagicCardsFont", "ReadMagicCardsTextureName",
        "LoadMagicCardsBitmapFont", "MagicCardsMeasureText",
        "MagicCardsGlyphRun", "MagicCardsCreateGlyphAtlas",
        "MagicCardsGlyphSourceRect", "MagicCardsWrapText",
        "MagicCardsRenderText", "MagicCardsBufferToHBitmap",
        "AddMagicCardsText", "LauncherMagicCardsData",
        "LauncherMagicCardsFnt", "LauncherMagicCardsTex",
        # Removed executable textbox and its disconnected Browse/save handlers.
        "ExecutableInput", "BrowseSharedExecutable", "SaveSharedExecutable",
        # Retired bundled v0.1 Install/Repair UI and worker callbacks.
        "OpenPatcher", "ClosePatcher", "StartPatchAction", "StartPatchWorker",
        "BrowsePatchFolder", "BrowsePatchConfiguration", "PatchPage",
        "PatchStatus", "PatchTesInput", "PatchMorrowindInput",
        "PatchConfigInput", "PatchApplyButton", "PatchVerifyButton",
        "PatchRestoreButton", "ReportPatchError", "FullPatchPath",
        "QuotePatchArgument", "WindowsPatchError",
    )
    if (ROOT / "src/app/daily-login-scheduler.ahk").exists():
        errors.append("Retired scheduler module must not be restored.")
    for source in [ROOT / "tes3np.ahk", *sorted((ROOT / "src").rglob("*.ahk")), ROOT / "scripts/test-expansion-diagnostics.ahk"]:
        content = source.read_text(encoding="utf-8-sig")
        for name in retired_names:
            if name.lower() in content.lower():
                errors.append(
                    f"{source.relative_to(ROOT)}: retired feature reference {name}"
                )
        if re.search(r"\bClient\.Queue\b", content):
            errors.append(f"{source.relative_to(ROOT)}: retired batch queue reference")
    # A retired scheduler must stay removed from ALL executable sources, not
    # only the AHK include graph. The words here are forbidden identifiers,
    # not a literal search for comments about scheduler retirement.
    inactive_scheduler_identifiers = (
        "LoadDailyLoginSchedule", "ScheduledDailyLogin",
        "OpenScheduledEvents", "ScheduledLoginAction",
        "MarkScheduledDailyLoginComplete", "CancelScheduledDailyLoginForToday",
        "SaveScheduledEventShutdownTime",
    )
    executable_secondary_sources = [
        *game_chat_sources(ROOT),
        *sorted((ROOT / "scripts").glob("*.ps1")),
    ]
    for secondary in executable_secondary_sources:
        secondary_text = secondary.read_text(encoding="utf-8-sig")
        for symbol in inactive_scheduler_identifiers:
            if symbol.lower() in secondary_text.lower():
                errors.append(
                    f"{secondary.relative_to(ROOT)}: retired scheduler reference {symbol}"
                )
    # The old v0.1 repair path is retired, but the shared import monitor,
    # Morrowind discovery, configuration toggling, and backup import stay live.
    if (ROOT / "scripts/patch-tes3mp.ps1").exists():
        errors.append("Legacy bundled Install/Repair worker was restored.")
    if (ROOT / "patches/expansion-pack").exists():
        errors.append("Obsolete Expansion Pack payload must not be stored in source.")
    resource_generator = (ROOT / "scripts/generate-bundled-resources.py").read_text(encoding="utf-8-sig")
    # The historical v0.1 files may remain in source history, but they are
    # no longer runtime or release dependencies.
    manifest = json.loads((ROOT / "patches/manifest.json").read_text(encoding="utf-8-sig"))
    if [item["Path"] for item in manifest["Files"]] != ["markerless/tes3mp.exe"]:
        errors.append("Release manifest must not require legacy Expansion Pack payload.")
    if '.rglob(' in resource_generator or '"assets/icons/tes3np.ico"' not in resource_generator:
        errors.append("Executable resource generator is bundling non-runtime patch payloads.")
    build_source = (ROOT / "scripts/build-windows.ps1").read_text(encoding="utf-8-sig")
    if "@('tes3np.ahk','src','assets','scripts')" not in build_source or "test-expansion-toggle.ps1" not in build_source:
        errors.append("Windows release build must omit old patch staging and test installed-only toggles.")

    patcher = (ROOT / "src/ui/patcher.ahk").read_text(encoding="utf-8-sig")
    if not all(token in patcher for token in ("VerifiedEspPath", "VerifiedEspSHA256", "SHA256File(esp) = verifiedHash")):
        errors.append("Expansion Pack state must verify imported ESP location and SHA-256.")
    upload = (ROOT / "src/ui/expansion-upload.ahk").read_text(encoding="utf-8-sig")
    bootstrap = (ROOT / "src/app/bootstrap.ahk").read_text(encoding="utf-8-sig")
    mismatch_ui = (ROOT / "src/game/expansion-mismatch.ahk").read_text(encoding="utf-8-sig")
    session = (ROOT / "src/game/session.ahk").read_text(encoding="utf-8-sig")
    if not all(token in mismatch_ui for token in (
        'cloaked := (mode = "Install" || mode = "Update" || mode = "Preflight")',
        'AddStyledButton(dialog, 25, 468, 210, 33, "Connect / Retry"',
        'ExpansionDiscordPromptPending := 0',
        'Sign in through Game Chat to view the latest official Expansion Pack ZIP',
        'AddStyledButton(dialog, 300, 580, 180, 38,',
        '"Browse for Pack"',
    )):
        errors.append("Expansion Pack dialog must always open, support retries, and clear pending authentication.")
    if 'Open Expansion Pack Downloads' not in bootstrap:
        errors.append("Expansion Pack downloads need a persistent reopen entry in the tray.")
    if 'case 12: RetryAuthenticatedExpansionPrompt' not in (ROOT / "game-chat/GameChatWindow.Launcher.cs").read_text(encoding="utf-8-sig"):
        errors.append("Game Chat retry command must remain available after a pending auth request.")
    if not all(token in session for token in ("MismatchExitGraceUntil", "MismatchWindowGraceUntil")):
        errors.append("Game exit/window loss must allow a bounded fresh-log mismatch capture.")

    expected_import = (
        '"patch-tes3mp.ps1"' not in resource_generator
        and 'UploadExpansionFromFile(args*)' in upload
        and 'StartExpansionImportWorker(package, morrowind, config)' in upload
        and 'SetTimer(CheckPatchWorker, 50)' in upload
        and 'CheckPatchWorker()' in patcher
        and 'if state = "success"' in patcher
        and 'job.Action' not in patcher
        and 'MsgBox(message, "Upload Expansion"' in patcher
        and 'PatchInProgress()' in patcher
        and 'FindMorrowindFolder(config)' in patcher
        and 'PatchConfigurationPath()' in patcher
        and 'ToggleExpansionPack(*)' in patcher
        and 'CanUseNPLauncher(showMessage := true)' in patcher
        and 'GuardPatchExit(*)' in patcher
        and 'A_TrayMenu.Add("Optional Expansion Pack", OpenPatcher)' not in bootstrap
    )
    if not expected_import:
        errors.append("Retiring legacy repair broke a live Expansion Pack/import or launcher dependency.")
    root_source = (ROOT / "tes3np.ahk").read_text(encoding="utf-8-sig")
    refinements = (ROOT / "src/ui/v016-refinements.ahk").read_text(encoding="utf-8-sig")
    main_menu = (ROOT / "src/ui/front-page.ahk").read_text(encoding="utf-8-sig")
    if not (
        "StartProfileSession(profile, executable, false, false, -1, 0, 0, cacheExpectation, approval)" in session
        and "CanStartAnotherTES3NPGame()" in session
        and 'MenuEntries.Push(["Launch " Profiles[SelectedProfile].Name, LaunchProfile])' in main_menu
        and "SetBookControlVisible(control, visible)" in refinements
        and "if !LauncherDataResetting" in bootstrap
        and "#Include src\\ui\\v016-refinements.ahk" in root_source
    ):
        errors.append("Retired feature cleanup broke an active launcher/UI dependency.")

    # The retired executable textbox is gone. Selecting a game client is
    # handled by the live TES3MP Setup workflow, not by a stale GUI
    # input. Protect that workflow and imported-pack persistence.
    client_settings = (ROOT / "src/data/settings.ahk").read_text(encoding="utf-8-sig")
    settings_transaction = (ROOT / "src/data/settings-transaction.ahk").read_text(encoding="utf-8-sig")
    client_detection = (ROOT / "src/app/client-detection.ahk").read_text(encoding="utf-8-sig")
    portable_backup = (ROOT / "src/data/backup.ahk").read_text(encoding="utf-8-sig")
    # Settings rows move when compact layouts need more room for wrapped text.
    settings_page = refinements.partition("\nBuildV016MainSettingsRows(settings)\n{")[2].partition("\n}")[0]
    settings_open = refinements.partition("\nOpenLauncherSettingsV016(*)\n{")[2].partition("\n}")[0]
    if "layout := BuildV016MainSettingsRows(settings)" not in settings_open or not re.search(
        r'^[ \t]*AddStyledButton\(\s*settings,[^"\r\n]*,\s*"TES3MP Setup",'
        r'\s*OpenClientSelectionSettings\)[ \t]*$',
        settings_page,
        re.MULTILINE,
    ):
        errors.append("Launcher Settings must wire the TES3MP Setup button to its live callback.")

    client_contract = (
        'AddStyledButton(menu, 30, 190 + textOffset, 620, 40, "Choose a Custom EXE", (*) => ConfigureCustomClientV016(menu))' in refinements
        and 'AddStyledButton(menu, 30, 238 + textOffset, 620, 40, "Use Custom Setup", (*) => ActivateSavedCustomClientV016(menu))' in refinements
        and 'AddStyledButton(menu, 30, restoreY, 620, 40, "Use Included TES3MP", (*) => RestoreBundledClientV016(menu))' in refinements
        and 'reactivate.Visible := saved' in refinements
        and 'reactivate.Enabled := saved' in refinements
        and 'restoreY := (saved ? 286 : 238) + textOffset' in refinements
        and 'initialHeight := saved ? 460 : 412' in refinements
        and 'RefreshGameClientSettingsLayoutV016(menu)' in refinements
        and 'WriteLauncherSetting("CustomOverrides", "Launch", "ClientMode")' in refinements
        and 'WriteLauncherSetting("Bundled", "Launch", "ClientMode")' in refinements
        and "InstallCustomClientOverrides(source, folder)" in refinements
        and 'OpenClientSelectionSettings(*)' in refinements
        and 'mode := IniRead(DataFile, "Launch", "ClientMode", "Bundled")' in client_settings
        and 'if mode = "CustomOverrides"' in client_settings
        and 'return GetMergedCustomClientExecutable(&expectation)' in client_settings
        and 'return A_ScriptDir "\\client\\tes3mp.exe"' in client_settings
        and "GetSharedExecutable(&expectation)" in client_settings
        and "InstallCustomClientOverrides(source, dependencies := \"\")" in client_detection
        and 'try executable := GetBackupExecutable(DataFile)' in portable_backup
        and not any(call in portable_backup for call in (
            "GetSharedExecutable(", "GetManagedCustomClientExecutable(",
            "GetMergedCustomClientExecutable(", "RecoverCustomClientOverrides(",
        ))
        and 'IniWrite(executable, temporary, "Launch", "Executable")' in portable_backup
        and 'IniRead(path, "Launch", "Executable"' not in portable_backup
        and 'restored.Push({Name: name, Password: password, Species: species, PortraitFile: "",' in portable_backup
        and 'MutateLauncherSettings(StageImportedProfiles.Bind(' in portable_backup
        and 'StageImportedProfiles(restored, selected, favoriteNotice, maximum, temporary)' in portable_backup
        and 'FileCopy(path, temporary, false)' in settings_transaction
        and 'MoveFileExW' in settings_transaction
    )
    if not client_contract:
        errors.append("Live TES3MP Setup, client executable resolution, or backup persistence was lost.")
    if not (
        session.count("GetSharedExecutable(&cacheExpectation)") == 3
        and "CacheExpectation: cacheExpectation" in session
        and "ResumeProfileLaunch.Bind(profile, executable, recoveryGeneration, record, macroClaim, cacheExpectation, approval)" in session
        and "ValidateManagedClientDispatch(session.Executable, session.CacheExpectation)" in session
        and "ResourceSelectGeneration(root, manifest, version," in client_detection
        and "ClientExtractSnapshot.Bind(manifest, version, bundled, overrides, source), true)" in client_detection
        and "ClientAssertPathBudget(manifest, bucket" in client_detection
        and "ClientAssertPathBudget(manifest, incoming)" in client_detection
        and "Custom client cache fixtures \\| 31" in build_source
        and "ResourceGenerationMatches(expectation.Folder, expectation.Manifest, expectation.Version)" in client_detection
        and "ResourceMatches(target, expected)" in client_detection
        and "using file metadata" not in client_detection
        and "test-custom-client-cache.ahk" in build_source
    ):
        errors.append("Managed client cache must verify captured bytes at publication, reuse and delayed dispatch.")


    # The Enhanced Readability control remains a live callback in Launcher
    # Settings. Its native label updater was incorrectly deleted in an audit;
    # protect the full control -> callback -> state -> text dependency chain.
    readability_contract = (
        'readability.OnEvent("Click", ToggleV016ReadabilityControl.Bind(readability))' in refinements
        and "ToggleV016ReadabilityControl(control, *)" in refinements
        and "UpdateV016ReadabilityLabel(control, V016ReadabilityState)" in refinements
        and "UpdateV016ReadabilityLabel(control, state)" in refinements
        and 'try control.Text := V016CheckLabel(state, "Enhanced readability")' in refinements
        and 'readability.Text := V016CheckLabel(0, "Enhanced readability")' in refinements
    )
    if not readability_contract:
        errors.append("Enhanced Readability callback or checkbox label updater is missing.")

    # Favorite-selection source contract: ensure the first saved character is
    # checked, the switch explanation appears once (regardless of answer),
    # and legacy loads/imports cannot strand a nonempty list without a favorite.
    character_ui = (ROOT / "src/ui/characters.ahk").read_text(encoding="utf-8-sig")
    favorite_notice = character_ui.find('result := MsgBox(prompt, "Favorite character", 0x124)')
    save_notice = character_ui.find('WriteLauncherSetting("1", "Launcher", "HideFavoriteSwitchExplanation")')
    save_favorite = character_ui.find("    try SaveDefaultProfile(index)")
    favorite_checks = {
        "first character auto-favorite": (
            "if Profiles.Length = 1 || SelectedProfile < 1" in character_ui
            and "SelectedProfile := 1" in character_ui
        ),
        "favorite switch explains once and remembers either answer": (
            'IniRead(DataFile, "Launcher", "HideFavoriteSwitchExplanation", "0") != "1"' in character_ui
            and 'if result != "Yes"\n            return' in character_ui
            and 0 <= favorite_notice < save_notice < save_favorite
        ),
        "favorite description and approved framed layout stay aligned": (
            'descriptionText := "This is a list of all your characters.' in character_ui
            and 'does not impact them in-game!"' in character_ui
            and 'CharacterDescription.Move(BookS(70), BookS(copyY), BookS(390), BookS(81))' in character_ui
            and 'CharacterRows.Push(CreateCharacterBookRow(CharacterPage, A_Index))' in character_ui
            and 'actionY := NormalCharacterAddY(Profiles.Length, Profiles.Length >= MaxCharacters)' in character_ui
            and 'pitch := layout.Height + 4' in character_ui
            and 'return count ? 120 : 370' in character_ui
            and '"No characters were found."' in character_ui
            and 'emptyNotice.Visible := !Profiles.Length' in character_ui
            and 'proposedAddY := Max(202, noticeY + Ceil(noticeHeight / scale) + 10)' in character_ui
            and 'NormalCharacterAddWidth(Profiles.Length), 30)' in character_ui
            and 'AddCharacterButton := AddStyledButton(CharacterPage, 70, 202, 370, 30,' in character_ui
            and 'transferY := footerY - 5 - footer.TransferHeight' in character_ui
            and 'addY := rowY + (noticeVisible ? noticeHeight + 8 : 0)' in character_ui
            and 'MoveMeasuredBookAction(AddCharacterButton, 70, addY, footer.AddWidth, footer.AddHeight)' in character_ui
            and 'MoveMeasuredBookAction(DataTransferButton, 70, stack.TransferY, 370, footer.TransferHeight)' in character_ui
            and 'MoveMeasuredBookAction(WipeCharacterButton, 70, stack.ResetY, 370, footer.FooterHeight)' in character_ui
            and 'MoveMeasuredBookAction(page.BookCloseButton, 885 - footer.CloseWidth, footerY,' in character_ui
            and 'AddStyledButton(CharacterPage, 795, 575, 90, 30, "Close", CloseCharacterPage)' in character_ui
            and 'DataTransferButton.Text := "Import Data"' in character_ui
            and 'UpdateCharacterBookImportVisibility()' in character_ui
            and 'visible := !Profiles.Length' in character_ui
            and 'DataTransferButton.Enabled := visible' in character_ui
            and 'SetBookControlVisible(DataTransferButton, visible)' in character_ui
            and 'SetBookControlVisible(DataTransferButton, true)' not in character_ui
            and "Click on the tick box before one of your characters" not in character_ui
        ),
        "favorite notice included in portable backup": (
            'IniWrite(IniRead(DataFile, "Launcher", "HideFavoriteSwitchExplanation", "0"), temporary, "Launcher", "HideFavoriteSwitchExplanation")' in portable_backup
            and 'IniWrite(favoriteNotice, temporary, "Launcher", "HideFavoriteSwitchExplanation")' in portable_backup
            and 'if IniRead(temporary, "Launcher", "HideFavoriteSwitchExplanation", "0") = "1"' in portable_backup
        ),
        "clicking selected favorite preserves it": (
            "index > Profiles.Length || SelectedProfile = index" in character_ui
        ),
        "old favorite moves when removed": (
            "? (Profiles.Length ? Min(index, Profiles.Length) : 0)" in character_ui
        ),
        "legacy saved profiles get first favorite": (
            "if Profiles.Length && !SelectedProfile" in client_settings
            and 'CommitProfileSelection(SelectedProfile)' in client_settings
        ),
        "legacy backup receives first favorite": (
            "if selected = 0\n            selected := 1" in portable_backup
        ),
    }
    for label, passing in favorite_checks.items():
        if not passing:
            errors.append(f"Favorite selection regression: {label}")

    macro = "\n".join((ROOT / path).read_text(encoding="utf-8-sig") for path in (
        "src/ui/macros.ahk", "src/data/list-view-model.ahk", "src/ui/ordered-list.ahk",
        "src/ui/session-overlay.ahk", "src/ui/list-controls.ahk",
    ))
    cleanup_checks = {
        "temporary build cleanup is nonfatal and isolated":
            "Step 'Cleaning temporary build directory (best effort)'" in build_source
            and "[IO.Directory]::Delete($buildRoot, $true)" in build_source
            and "if (-not [IO.Directory]::Exists($buildRoot))" in build_source
            and "if ($attempt -lt 3) { Start-Sleep -Milliseconds 750 }" in build_source
            and "Write-Warning 'Some temporary build tools remain locked." in build_source
            and "Remove-Item -LiteralPath $buildRoot -Recurse -Force -ErrorAction Stop" not in build_source
            and "Step 'Windows launcher build completed successfully'" in build_source
            and "exit 0" in build_source,
    }
    for name, passed in cleanup_checks.items():
        if not passed:
            errors.append("Build cleanup regression: " + name)

    profile_editor = character_ui.find("    CreateProfileEditor()\n")
    trainer_panel = character_ui.find("    CTLauncherBuildBook(CharacterPage)")
    editor_restore = character_ui.find("        HideProfileEditor()", trainer_panel)
    macro_checks = {
        "native Trainer is the only normal right-book mount; historical macros remain embedded":
            'MacroPage := CharacterPage' in macro
            and 'CTLauncherBuildBook(CharacterPage)' in character_ui
            and 'BuildMacroBookPanel()' not in character_ui
            and 'OpenOfficialCatalog()' not in character_ui
            and 'MacroPage := Gui(' not in macro,
        "up to four reusable viewport rows adapt to available height and preserve unlimited macro capacity":
            'Loop 4\n    {\n        position := A_Index' in macro
            and 'y := 140 + (position - 1) * 70' in macro
            and 'slots := MacroBookRows.Length - A_Index + 1' in macro
            and 'if SetCharacterBookLayoutExtra("Macros", requiredExtra)' in macro
            and 'slots := count ? GetMacroVisibleSlots() : MacroBookRows.Length' in macro
            and 'visible := shown && position <= plan.Count && ordinal <= count' in macro
            and 'index := visible ? indices[ordinal] : 0' in macro
            and 'itemRow.Item := visible ? MacroItems[index] : 0' in macro
            and 'pagePlan := GetMacroPagePlan(indices.Length, slots, MacroScrollOffset)' in macro
            and 'MacroScrollOffset := pagePlan.Offset' in macro
            and 'Loop pagePlan.Count' in macro
            and 'pages := PlanFixedBookPages(count, slots)' in macro
            and 'return PlanFixedBookPages(Profiles.Length, fixedSize)' in character_ui
            and 'ordinal := MacroScrollOffset + position' in macro
            and 'metrics := collection.Items[indices[MacroScrollOffset + position]]' in macro
            and 'for ordinal, index in indices' in macro
            and 'if index = row' in macro
            and 'MacroScrollOffset := ordinal - 1' in macro
            and 'MacroScrollOffset := GetMacroPagePlan(GetInstalledMacroIndices().Length, GetMacroVisibleSlots(), MacroScrollOffset).Offset' in macro
            and 'MacroList.Visible := false' in macro,
        "status between the name and inline rename button, full-width actions below":
            'status := CharacterPage.Add("Text",' in macro
            and '"x682 y" (y + 2) " w128 h22 BackgroundTrans c241408 +0x100", "")' in macro
            and 'AddBookTick(CharacterPage, 525, y + 2, SelectMacroBookRow.Bind(position))' in macro
            and 'AddBookLabel(CharacterPage, 551, y, 125, 22, "")' in macro
            and 'rename := AddStyledButton(CharacterPage, 818, y, 21, 22,' in macro
            and 'EditMacroBookRow.Bind(position)' in macro
            and 'AddStyledButton(CharacterPage, 525, y + 29, 111, 24,' in macro
            and 'AddStyledButton(CharacterPage, 646, y + 29, 112, 24,' in macro
            and 'AddStyledButton(CharacterPage, 768, y + 29, 112, 24,' in macro,
        "inline rename uses the name row and supports keyboard save":
            'MacroNameEdit := AddThemedEdit(CharacterPage,' in macro
            and 'MacroNameEdit.Move(BookS(551), BookS(row.Y),' in macro
            and 'caption := editing ? "Save" : Chr(0x270E)' in macro
            and '#HotIf MacroNameEditorFocused()\nEnter::SaveMacroName()' in macro
            and 'InputBox(' not in macro,
        "Compact Upload Extension follows paginated rows and stays pinned across pages":
            'MacroDetails' not in macro
            and 'MacroBindingsButton' not in macro
            and 'EditSelectedMacroBindings' not in macro
            and 'TES3NP_BINDINGS' not in macro
            and 'MacroImportButton := AddStyledButton(CharacterPage, 525, 188, 150, 29,' in macro
            and '"Upload Extension", ImportMacroPackage)' in macro
            and 'MacroStatus := CharacterPage.Add("Text",' in macro
            and '"x525 y224 w355 h30 Hidden BackgroundTrans c241408", "")' in macro
            and 'visibleCount := Min(count, slots)' in macro
            and 'emptyUploadY := count = 0 ? ReflowEmptyMacroBook() : 188' in macro
            and 'desiredUploadY := count = 0 ? emptyUploadY' in macro
            and ': 144 + visibleCount * rowPitch + populatedOffset' in macro
            and 'CharacterPage.MacroRowPitch := pitch' in macro
            and 'CharacterPage.MacroViewportHeight := slots * pitch - 12' in macro
            and 'desiredUploadY += upload.NavigationHeight + 8' in macro
            and 'if oldUploadY != BookS(desiredUploadY)' in macro
            and 'MoveStyledButton(MacroImportButton, 525, desiredUploadY, upload.UploadWidth, upload.UploadHeight)' in macro
            and 'MoveMacroTextIfChanged(MacroStatus, BookS(525), BookS(desiredUploadY + upload.FeedbackOffset),' in macro
            and 'BookS(355), BookS(upload.FeedbackHeight))' in macro
            and 'if wasVisible' in macro
            and 'DllCall("RedrawWindow", "Ptr", CharacterPage.Hwnd,' in macro
            and 'MoveStyledButton(control, x, y, width, height)' in character_ui
            and '"Add Macro / App"' not in macro,
        "per-macro status and red error text":
            'MacroItemDisplayState(item)' in macro
            and 'return {Text: "Ready", Error: false}' in macro
            and 'return {Text: "Running", Error: false}' in macro
            and 'return {Text: "Application missing", Error: true}' in macro
            and 'return {Text: "Script missing", Error: true}' in macro
            and 'return {Text: item.LastError, Error: true}' in macro
            and 'macro.LastError := missingRuntime ? "Runtime missing" : "Launch failed"' in macro
            and 'macro.LastError := "Could not stop"' in macro
            and 'macro.LastError := ""' in macro
            and 'SetAccessibleTextFont(itemRow.Status, state.Error ? "cB22222" : "c241408")' in macro
            and 'MacroStatus.Visible := shown && showFeedback' in macro
            and 'displayState := state.Error ? state.Text : "(" state.Text ")"' in macro
            and 'x := 557 + row.NameWidth' in macro
            and 'available := Max(1, 880 - x - 16 - width - row.RemoveWidth)' in macro
            and 'MoveMacroStyledIfChanged(row.Rename, x + statusW + 8, row.Y, width, row.NameHeight)' in macro
            and 'MoveMacroStyledIfChanged(row.Remove, x + statusW + 16 + width, row.Y, row.RemoveWidth, row.NameHeight)' in macro
            and 'Chr(0x1F5D1) Chr(0xFE0E), RemoveMacroBookRow.Bind(position)' in macro
            and '"Open Folder", OpenMacroFolderRow.Bind(position)' in macro
            and 'MoveMacroStyledIfChanged(row.Folder, 545 + runW + stopW, actionY, folderW, actionH)' in macro,
        "macro pagination uses shared page ranges and matching native navigation":
            'CharacterPage.MacroPreviousPage := AddStyledButton' in macro
            and 'CharacterPage.MacroNextPage := AddStyledButton' in macro
            and 'ChangeMacroBookPage.Bind(-1)' in macro
            and 'ChangeMacroBookPage.Bind(1)' in macro
            and 'caption := "Page " plan.Number " of " plan.Total' in macro
            and 'MacroScrollOffset := (nextPage - 1) * slots' in macro
            and 'navigation := count > slots ? upload.NavigationHeight + 8 : 0' in macro
            and 'shownCount := Min(count, slots)' in macro
            and 'FitMacroViewport(offset, pitch, upload, indices.Length)' in macro
            and 'plan := GetMacroPagePlan(GetInstalledMacroIndices().Length, slots, MacroScrollOffset)' in macro
            and 'MacroScrollTrack' not in macro
            and 'DragMacroScroll()' not in main_menu
            and 'ScrollMacroWheel(wParam)' not in main_menu
            and 'PressMacroScroll(hwnd)' not in (ROOT / "src/ui/controls.ahk").read_text(encoding="utf-8-sig")
            and 'ReleaseMacroScroll()' not in (ROOT / "src/ui/controls.ahk").read_text(encoding="utf-8-sig")
            and 'MacroScrollOffset := 0' in (ROOT / "src/state.ahk").read_text(encoding="utf-8-sig"),
        "hidden selection model delegates to tested macro handlers":
            'MacroList.Modify(index, "Select Focus")' in macro
            and 'index := MacroBookRowIndex(position)' in macro
            and 'index := FindInstalledMacroIndex(row.Item)' in macro
            and 'for candidate in GetInstalledMacroIndices()' in macro
            and 'ButtonFaces[itemRow.Run.Hwnd].DeferredIdentity := itemRow.Item' in macro
            and 'MacroList.OnEvent("ItemSelect", RefreshMacroButtons)' in macro
            and 'RunMacroBookRow(position, *)' in macro
            and 'StopMacroBookRow(position, *)' in macro
            and 'RemoveMacroBookRow(position, *)' in macro
            and 'if SelectMacroBookRow(position)\n        RunSelectedMacro()' in macro
            and 'if SelectMacroBookRow(position)\n        StopSelectedMacro()' in macro
            and 'if SelectMacroBookRow(position)\n        RemoveSelectedMacro()' in macro,
        "editing character still hides/restores the Trainer":
            'CTLauncherHideBook(CharacterPage)' in character_ui
            and 'CTLauncherShowBook(page)' in character_ui,
        "native Trainer controls exist before editor restoration":
            0 <= profile_editor < trainer_panel < editor_restore
            and 'if !IsObject(MacroList)\n        return' in macro,
        "uninitialized selection cannot call hidden ListView GetNext":
            'if !IsObject(MacroList) || !MacroBookRows.Length' in macro
            and 'MacroList.Visible := false' in macro,
        "native package omits standalone interpreter by default and preserves legacy update compatibility":
            'RunSelectedMacro(*)\n{\n    if LegacyExtensionsRetired()' in macro
            and 'param([switch]$LegacyUpdateCompatibility)' in (
                ROOT / "scripts/build-windows.ps1"
            ).read_text(encoding="utf-8-sig")
            and 'if ($LegacyUpdateCompatibility) {' in (
                ROOT / "scripts/build-windows.ps1"
            ).read_text(encoding="utf-8-sig")
            and 'check_legacy_runtime_layout' in (
                ROOT / "scripts/check-windows-package.py"
            ).read_text(encoding="utf-8-sig")
            and '--legacy-update-compatibility' in (
                ROOT / "scripts/publish-alpha.ps1"
            ).read_text(encoding="utf-8-sig")
            and 'scripts\\install-local-build.ps1' in (
                ROOT / "Build tes3np.bat"
            ).read_text(encoding="utf-8-sig")
            and "-LocalBuild" in (
                ROOT / "scripts/install-local-build.ps1"
            ).read_text(encoding="utf-8-sig")
            and "if ($relative -match '^runtime[" in (
                ROOT / "scripts/tes3np-updater.ps1"
            ).read_text(encoding="utf-8-sig")
            and "New-InstallPlan" in (
                ROOT / "scripts/tes3np-updater.ps1"
            ).read_text(encoding="utf-8-sig"),
        "macro imports and execution remain independent of launcher hotkey configuration":
            'ImportMacroScript(archive)' in macro
            and 'ImportMacroApplication(archive)' in macro
            and 'SetTimer(CheckMacroImport, 200)' in macro
            and 'Run(' in macro and 'interpreter' in macro
            and 'entry := macro.Folder' in macro
            and 'ReadMacroBindings' not in macro
            and 'ShowMacroBindings' not in macro
            and 'TES3NP_BINDINGS' not in macro,
        "linked application removal/exit remain non-destructive":
            'IniWrite(source, manifest, "Macro", "Target")' in macro
            and 'macro.Kind != "App" && MacroProcessRunning(macro)' in macro
            and 'DeleteSelectedMacro' not in macro,
    }
    for name, passed in macro_checks.items():
        if not passed:
            errors.append(f"Installed Macros regression: {name}")

    missing = 0
    seen = set()
    for item in manifest["Files"]:
        relative = PurePosixPath(item["Path"])
        key = str(relative).lower()
        if relative.is_absolute() or ".." in relative.parts or ":" in str(relative) or key in seen:
            errors.append(f"Invalid or duplicate payload path: {relative}")
            continue
        seen.add(key)
        path = ROOT / "patches" / relative
        if not path.is_file():
            missing += 1
            if not allow_missing_payload:
                errors.append(f"Missing payload: {relative}")
        elif hashlib.sha256(path.read_bytes()).hexdigest().lower() != item["SHA256"].lower():
            errors.append(f"Payload hash mismatch: {relative}")
    if errors:
        raise ValueError("\n".join(errors))
    print(f"Static checks passed: {len(declarations)} functions; {len(manifest['Files']) - missing} payload hashes checked.")
    if missing:
        print(f"Source-only mode: {missing} payload files absent. Full release packaging requires them.")
    print("AutoHotkey runtime and Windows GUI/game testing remain separate requirements.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    checks = commands.add_parser("check", help="Static source and payload checks")
    checks.add_argument("--allow-missing-payload", action="store_true")
    arguments = parser.parse_args()
    try:
        check(arguments.allow_missing_payload)
    except (ValueError, OSError, KeyError, json.JSONDecodeError) as error:
        print(error, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
