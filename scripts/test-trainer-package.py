"""Synthetic fixed-worker package gate tests; no executable is run."""
import hashlib
import importlib.util
import struct
import re
import unittest
import zipfile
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
        # The standalone client cache must not depend on the retired macro UI.
        resolver = cache.split("\nBundledWorkerPath(name)\n{", 1)[1].split("\n}", 1)[0]
        self.assertNotIn("LegacyExtensionsRetired", resolver)
        self.assertIn('if name = "import-macro.ps1" || name = "extension-catalog.ps1"\n        return ""', resolver)
        standalone = (root / "scripts/test-custom-client-cache.ahk").read_text()
        self.assertIn("#Warn VarUnset, StdOut", standalone)
        self.assertIn("#Warn Unreachable, StdOut", standalone)
        self.assertIn('FixtureAssert(BundledWorkerPath("import-macro.ps1") = ""', standalone)
        self.assertIn('&& BundledWorkerPath("extension-catalog.ps1") = ""', standalone)
        build = (root / "scripts/build-windows.ps1").read_text(encoding="utf-8-sig")
        self.assertIn(r"COMPLETE \| Custom client cache fixtures \| 32\r?$", build)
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

    def test_diagnostics_trainer_warning_contract(self):
        root = Path(__file__).resolve().parents[1]
        ui = (root / "src/ui/v016-refinements.ahk").read_text(encoding="utf-8-sig")
        smoke = (root / "scripts/launcher-smoke-tests.ahk").read_text(encoding="utf-8-sig")
        copy_contract = "including your saved characters, personal settings, Trainer data, and game logs"
        for source in (ui, smoke):
            self.assertIn(copy_contract, source)
            self.assertNotIn("personal settings, extension data, and game logs", source)
            self.assertIn("Your backup contains sensitive personal and character information.", source)
        self.assertIn('throw Error("Diagnostics backup warning text changed.")', smoke)
        self.assertIn('throw Error("Diagnostics labels or reading order changed.")', smoke)

    def test_native_and_legacy_package_profiles(self):
        item = zipfile.ZipInfo("runtime/AutoHotkey64.exe")
        item.file_size = 100_000
        compatible = {"runtime/autohotkey64.exe": item}
        package.check_legacy_runtime_layout({}, False)
        package.check_legacy_runtime_layout(compatible, True)
        for members, legacy in (({}, True), (compatible, False),
                                (dict(compatible, **{"runtime/extra.exe": item}), True)):
            with self.subTest(legacy=legacy, members=list(members)), self.assertRaises(ValueError):
                package.check_legacy_runtime_layout(members, legacy)
        directory = zipfile.ZipInfo("runtime/")
        with self.assertRaises(ValueError):
            package.check_legacy_runtime_layout({"runtime": directory}, False)
        package.check_legacy_runtime_layout(dict(compatible, runtime=directory), True)
        item.file_size = 99_999
        with self.assertRaises(ValueError):
            package.check_legacy_runtime_layout(compatible, True)

    def test_retirement_update_admission(self):
        root = Path(__file__).resolve().parents[1]
        build = (root / "scripts/build-windows.ps1").read_text(encoding="utf-8-sig")
        updater = (root / "scripts/tes3np-updater.ps1").read_text(encoding="utf-8-sig")
        publisher = (root / "scripts/publish-alpha.ps1").read_text(encoding="utf-8-sig")
        self.assertIn("param([switch]$LegacyUpdateCompatibility)", build)
        self.assertIn("if ($LegacyUpdateCompatibility) {", build)
        self.assertIn("if ($relative -match '^runtime[", updater)
        required = updater.split("function Assert-CompletePayload", 1)[1].split("foreach($relative", 1)[0]
        self.assertNotIn("runtime\\AutoHotkey64.exe", required)
        self.assertIn("tes3np-trainer-worker.exe", required)
        self.assertIn("licenses\\AutoHotkey\\license.txt", required)
        self.assertIn("--require-console-client --legacy-update-compatibility", publisher)
        self.assertNotIn(package.LEGACY_RUNTIME, package.REQUIRED_FILES)

    def test_native_local_install_and_gui_report(self):
        root = Path(__file__).resolve().parents[1]
        read = lambda path: (root / path).read_text(encoding="utf-8-sig")
        local = read("scripts/build-local-development.ps1")
        build = read("scripts/build-windows.ps1")
        report = build.split("function Save-RegressionReport", 1)[1].split("function GetOfficialRelease", 1)[0]
        self.assertIn(r"COMPLETE \| Native Trainer GUI smoke test \| 6", report)
        self.assertNotIn(r"COMPLETE \| Native Trainer GUI smoke test \| 5", report)
        self.assertIn("Assert-MatchingFile (Join-Path $dist 'tes3np-trainer-worker.exe') (Join-Path $root 'tes3np-trainer-worker.exe')", local)
        self.assertIn("if (Test-Path -LiteralPath (Join-Path $dist 'runtime'))", local)
        self.assertIn("foreach ($folder in @('client','licenses','chat-host'))", local)
        self.assertNotIn("'client','runtime','licenses','chat-host'", local)
        self.assertIn("'tes3np-trainer-worker' -ErrorAction SilentlyContinue", local)
        self.assertIn("if (!$NoLaunch)", local)
        self.assertIn("--require-console-client", local)

    def test_native_list_modules_and_owner_boundary(self):
        root = Path(__file__).resolve().parents[1]
        read = lambda path: (root / path).read_text(encoding="utf-8-sig")
        launcher = read("tes3np.ahk")
        worker = read("tes3np-trainer-worker.ahk")
        codec = read("src/data/list-view-model.ahk")
        ui = read("src/ui/ordered-list.ahk")
        legacy = read("src/ui/macros.ahk")
        trainer = read("src/trainer/action-list.ahk")
        for path in ("src/data/list-view-model.ahk", "src/ui/ordered-list.ahk"):
            directive = "#Include " + path.replace("/", "\\")
            self.assertEqual(launcher.count(directive), 1)
            self.assertNotIn(directive, worker)
        self.assertIn("ListV2ParseView(text, expectedAck, expectedLists", codec)
        self.assertNotIn("ListV2ParseView(text, expectedAck, expectedLists", legacy)
        self.assertIn("NativeListV2Content(popup, parent, spec, view, width,", ui)
        self.assertNotIn("NativeListV2Content(popup, parent, spec, view, width,", legacy)
        for token in ("FileRead(", "FileAppend(", "IniRead(", "IniWrite(", "Run(", "Gui("):
            self.assertNotIn(token, codec)
        for token in ("SendNativeMacroPanelCommand(", "NativeMacroPanel,",
                      "ReadNativeListV2View(", "OpenNativeListV2Editor("):
            self.assertNotIn(token, ui)
        self.assertIn("ReadNativeListV2View(link, spec)", legacy)
        self.assertIn('NativeListV2InvokeOwner(editor, "apply")', ui)
        self.assertIn("NativeListV2DispatchAction(editor, action, *)", ui)
        self.assertIn("AddNativeOrderedListButtons(popup, editor, definitions, y, contentWidth, NativeListV2DispatchAction", ui)
        self.assertIn("AddNativeOrderedListButtons(popup, editor, definitions, y, contentWidth, NativeMacroListAction", legacy)
        self.assertIn("CTApplyTrainerActionList.Bind(context), CTCloseTrainerActionList.Bind(context)", trainer)
        self.assertNotIn("CloseNativeMacroListEditor(", trainer)
        self.assertIn("global NativeMacroPanel\n    if LegacyExtensionsRetired()\n        return", legacy)
        self.assertIn("CheckNativeTrainerListOwner()", read("scripts/trainer-dialog-fixtures.ahk"))

    def test_native_overlay_owner_boundary(self):
        root = Path(__file__).resolve().parents[1]
        read = lambda path: (root / path).read_text(encoding="utf-8-sig")
        launcher = read("tes3np.ahk")
        worker = read("tes3np-trainer-worker.ahk")
        native = read("src/trainer/overlay.ahk")
        shared = read("src/ui/session-overlay.ahk")
        legacy = read("src/ui/macros.ahk")
        directive = "#Include src\\ui\\session-overlay.ahk"
        self.assertEqual(launcher.count(directive), 1)
        self.assertNotIn(directive, worker)
        self.assertIn("CallbackCreate(CTLauncherOverlayLocationChange)", native)
        self.assertIn("TrackSessionOverlay(overlay, host.Record.HWND, callback, host.Record.PID)", native)
        self.assertNotIn("TrackNativeMacroOverlay(", native)
        self.assertNotIn("CTLauncherOverlayLocation", legacy)
        for token in ("MacroSessionLinks", "ReadNativeMacroOverlayView(", "FileRead(", "WinActive("):
            self.assertNotIn(token, shared)
        self.assertIn("PositionGameLoginProgress(overlay.Window.Hwnd", shared)
        self.assertIn("TrackSessionOverlay(overlay, hwnd, callback, expectedPid := 0)", shared)
        self.assertIn("CTWorkerExactLive(host.Identity, -1, host.Process, host.Game)", native)
        self.assertIn("NativeTrainerOverlay.Overlay == expectedOverlay", native)
        self.assertIn("overlay.OwnerHost == host", native)
        self.assertIn("overlay.Tracking.ThreadId = threadId", native)
        self.assertIn("CheckNativeTrainerSourceFixtures()", launcher)
        self.assertIn("CheckNativeTrainerOverlay()", read("scripts/trainer-worker-fixtures.ahk"))

    def test_native_shared_control_boundary_and_preflight(self):
        root = Path(__file__).resolve().parents[1]
        read = lambda path: (root / path).read_text(encoding="utf-8-sig")
        launcher = read("tes3np.ahk")
        worker = read("tes3np-trainer-worker.ahk")
        legacy = read("src/ui/macros.ahk")
        controls = read("src/ui/list-controls.ahk")
        ui = read("src/ui/ordered-list.ahk")
        trainer = read("src/trainer/action-list.ahk")
        overlay = read("src/trainer/overlay.ahk")
        legacy_functions = {name.lower() for name in re.findall(r"(?m)^([A-Za-z_]\w*)\([^\n]*\)\n\{", legacy)}
        for source in (controls, ui, trainer, overlay, read("src/ui/session-overlay.ahk")):
            words = {name.lower() for name in re.findall(r"\b[A-Za-z_]\w*\b", source)}
            self.assertFalse(words & legacy_functions)
        directive = "#Include src\\ui\\list-controls.ahk"
        self.assertEqual(launcher.count(directive), 1)
        self.assertNotIn(directive, worker)
        self.assertIn("AttachNativeListV2Drag(editor)", trainer)
        self.assertIn("NativeListV2ModeSwitch.Bind(editor)", ui)
        self.assertIn("NativeListV2RefreshRows, NativeListV2UpdateActions", ui)
        self.assertIn("handler.Bind(editor, definition[1])", controls)
        smoke = read("scripts/launcher-smoke-tests.ahk")
        build = read("scripts/build-windows.ps1")
        self.assertIn('case "--check-trainer-regressions":', smoke)
        self.assertIn("COMPLETE | Native Trainer regressions | 10", smoke)
        self.assertIn("--check-trainer-regressions", build)
        self.assertIn("-RequiredReceipt", build.split("'Resource-free Trainer validation'", 1)[1].split("$smokeSource", 1)[0])
        self.assertIn("CheckMacroRegressionFixtures()", smoke)
        self.assertIn("CheckOfficialExtensionCatalogContracts, CheckExtensionEnvironmentFixture", smoke)
        self.assertIn("CheckNativeListV2ModalClose(fixtureGui, fixture.Spec, view)", smoke)
        self.assertIn("CTCloseTrainerActionList.Bind(parent)", smoke)
        self.assertIn('NativeListV2InvokeOwner(editor, "cancel")', smoke)
        self.assertIn("CheckNativeTrainerSharedControls()", read("scripts/trainer-dialog-fixtures.ahk"))
        self.assertIn("'Launcher source preflight'", build)
        self.assertIn("'Staged launcher source preflight'", build)
        self.assertIn("'Compiled launcher --check'", build)

    def test_native_book_route_and_measured_artwork(self):
        root = Path(__file__).resolve().parents[1]
        read = lambda path: (root / path).read_text(encoding="utf-8-sig")
        characters = read("src/ui/characters.ahk")
        launcher = read("src/trainer/launcher.ahk")
        book = read("src/trainer/book.ahk")
        fixture = read("scripts/trainer-gui-fixtures.ahk")
        opening = characters.split("OpenCharacterPage(*)", 1)[1].split("RefreshProfiles()\n{", 1)[0]
        self.assertIn("CTLauncherBuildBook(CharacterPage)", opening)
        self.assertIn("CTLauncherShowBook(CharacterPage)", opening)
        for legacy in ("BuildMacroBookPanel()", "OpenOfficialCatalog()", "RefreshMacroProcesses()"):
            self.assertNotIn(legacy, opening)
        self.assertIn("CTLauncherBookEnabled()\n{\n    return true", launcher)
        self.assertIn("CTCreateBookController(page, worker, false)", launcher)
        for marker in ('CTBookLayoutPlan(m)', 'SetCharacterBookLayoutExtra("Macros", layout.Extra)',
                       'CTBookRenderEmptyIcon(', 'RenderLauncherMapFrame(path, width, emptyH',
                       'panel.EmptyFrame', 'panel.EmptyIcon', 'CharacterNameOverflow',
                       'CTBookDetailCaption(', 'MeasureAccessibleWrappedText('):
            self.assertIn(marker, book)
        for marker in ('CTGuiFixtureNativeNavigation()', 'OpenCharacterPage()', 'EditProfile(0)',
                       'HideProfileEditor()', 'AccessibilityTextSize := "Extra Large"',
                       'CTBookLayoutPlan(metrics)', 'panel.EmptyIcon.Visible',
                       'CharacterPage = book && NativeTrainerBook = controller',
                       '!FileExist(CTStoragePath(AppDataDirectory))'):
            self.assertIn(marker, fixture)

    def test_native_gui_gate_and_disposable_profile(self):
        root = Path(__file__).resolve().parents[1]
        read = lambda path: (root / path).read_text(encoding="utf-8-sig")
        launcher = read("tes3np.ahk")
        worker = read("tes3np-trainer-worker.ahk")
        smoke = read("scripts/launcher-smoke-tests.ahk")
        gui = read("scripts/trainer-gui-fixtures.ahk")
        build = read("scripts/build-windows.ps1")
        ci = read("scripts/check-ahk-compile.ps1")
        directive = "#Include scripts\\trainer-gui-fixtures.ahk"
        self.assertEqual(launcher.count(directive), 1)
        self.assertNotIn(directive, worker)
        for marker in ('-owned-menu-scaling|-trainer-gui|-extension-review-input',
                       'case "--check-trainer-gui":', 'CheckNativeTrainerGuiSmoke()',
                       'case "--check-extension-review-input":', 'CheckExtensionReviewSmoke()',
                       'InitializeLauncherCheckProfile()'):
            self.assertIn(marker, smoke)
        for source in (build, ci):
            self.assertIn('--check-trainer-gui', source)
            self.assertNotIn('--check-extension-review-input', source)
            self.assertIn('COMPLETE | Native Trainer GUI smoke test | 6', source)
            self.assertIn('foreach ($case in', source)
            self.assertIn('TEST \\| ', source)
            self.assertIn('--check-owned-menu-scaling', source)
            for case in ('Themed input isolation', 'Trainer native book navigation', 'Trainer book inline controls',
                         'Trainer editor and nested dialogs', 'Trainer settings and logs',
                         'Trainer overlay presentation'):
                self.assertIn(case, source)
                self.assertIn('RunMenuSmokeCase("' + case + '"', gui)
        for marker in ('CTCreateBookController(LauncherGui, worker)', 'CheckThemedReleaseIsolation(LauncherGui)',
                       'CTGuiFixtureActivate(', '"UInt", 0x0201', '"UInt", 0x0202', '"UInt", 0x0100',
                       '"UInt", 0x0203', 'DllCall("GetCapture"', 'CTGuiFixturePrompt(child.Gui, editor.Gui, false)',
                       'CTGuiFixturePrompt(detail.Gui, child.Gui, false)',
                       'CTGuiFixturePrompt(editor.Gui, context.Gui, false)', 'CTGuiFixtureOpenName(context)',
                       'CTGuiFixtureEditorGeometry(context)', 'Trainer name Enter did not confirm the draft.', 'SHA256File(CTStoragePath(AppDataDirectory))',
                       'CTGuiFixturePromptAction(context.Gui, save', 'CTGuiFixturePromptAction(context.Gui, clear',
                       'CTLauncherOverlaySpec()', 'CTLauncherOverlayView(host)', 'CTLauncherOverlayTag(',
                       'InStr(AppDataDirectory, A_Temp "\\tes3np-launcher-check-") = 1',
                       '!IsObject(NativeTrainerOwner)', '!FileExist(MacroRoot)'):
            self.assertIn(marker, gui)
        for forbidden in ('Run(', 'RunWait(', 'SendInput(', 'SendEvent(', 'CTHostCreate(', 'CTLauncherStart(',
                          'CTLauncherOverlayTick(', 'CheckExtensionReviewInputDispatch('):
            self.assertNotIn(forbidden, gui)

    def test_fixture_only_native_confirmation_automation(self):
        root = Path(__file__).resolve().parents[1]
        gui = (root / "scripts/trainer-gui-fixtures.ahk").read_text(encoding="utf-8-sig")
        dialogs = (root / "src/trainer/dialogs.ahk").read_text(encoding="utf-8-sig")
        action = gui.split("CTGuiFixturePromptAction(owner, control, title, copy, button, predicate, step)", 1)[1].split("CTGuiFixturePrompt(panel", 1)[0]
        match = gui.split("CTGuiFixtureMatchPrompt(state, handle, activating := false)", 1)[1].split("CTGuiFixtureReply(state)", 1)[0]
        hook = gui.split("CTGuiFixturePromptHook(state, code, wParam, lParam)", 1)[1].split("CTGuiFixturePromptAction(owner", 1)[0]
        for token in ('A_Args[1] = "--check-trainer-gui"', 'InStr(AppDataDirectory, A_Temp',
                      'CallbackCreate(CTGuiFixturePromptHook.Bind(state), "F", 3)',
                      'SetWindowsHookExW", "Int", 5, "Ptr", callback, "Ptr", 0',
                      '"UInt", state.ThreadId', 'SetTimer(reply, 25)', 'SetTimer(reply, 0)',
                      'state.Posted && predicate.Call()', '!DllCall("IsWindow", "Ptr", state.Hwnd)',
                      'state.Armed := false', 'UnhookWindowsHookEx', 'CallbackFree(callback)'):
            self.assertIn(token, action)
        for token in ('!state.Armed || state.Posted', 'pid != state.Pid || threadId != state.ThreadId',
                      'CTGuiFixtureWindowText(handle, true) != "#32770"',
                      'CTGuiFixtureWindowText(handle) == state.Title',
                      'GetWindow", "Ptr", handle, "UInt", 4, "Ptr") != state.Owner',
                      'CTGuiFixtureWindowText(child) == state.Copy',
                      'GetDlgItem", "Ptr", handle, "Int", state.Button',
                      'CTGuiFixtureWindowText(button, true) != "Button"',
                      'PostMessageW", "Ptr", button, "UInt", 0x00F5'):
            self.assertIn(token, match)
        self.assertLess(match.index("if !expectedCopy"), match.index("PostMessageW"))
        self.assertLess(match.index("PostMessageW"), match.index("state.Posted := true"))
        self.assertIn("if code = 5", hook)
        self.assertIn("CTGuiFixtureMatchPrompt(state, wParam, true)", hook)
        self.assertIn("CallNextHookEx", hook)
        for copy in ("Trainer saved.", "Trainer settings saved.", "Delete the Character Trainer's own activity and error logs?"):
            self.assertIn('"' + copy + '"', dialogs)
            self.assertIn('"' + copy + '"', gui)
        self.assertIn('"Save Trainer confirmation"', gui)
        self.assertIn('"Save Settings confirmation"', gui)
        self.assertIn('"Decline Clear Logs confirmation"', gui)
        self.assertIn('Native Trainer control did not complete its action: " step', gui)
        self.assertNotIn("CTGuiFixturePromptHook", dialogs)
        self.assertNotIn("SendInput(", gui)
        self.assertNotIn("WinActivate(", gui)
        self.assertNotIn("ControlSend(", gui)

    def test_invalid_executable(self):
        for data in (b"", b"MZ" + bytes(100), bytes(100)):
            with self.subTest(data=data), self.assertRaises(ValueError):
                package.check_trainer_worker(data, b"launcher", None)


if __name__ == "__main__":
    unittest.main()
