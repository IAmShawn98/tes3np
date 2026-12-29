#!/usr/bin/env python3
"""Test that launcher-wide source inventory cannot silently skip UI surfaces."""
from __future__ import annotations
import importlib.util
import sys
from pathlib import Path
import unittest

SOURCE = Path(__file__).with_name("audit-ui-layout.py")
spec = importlib.util.spec_from_file_location("tes3np_ui_audit", SOURCE)
if spec is None or spec.loader is None:
    raise RuntimeError("Missing source inventory utility")
audit = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = audit
spec.loader.exec_module(audit)


def macro_function(source, name, following):
    start = source.index("\n" + name + "()\n{")
    return source[start:source.index("\n" + following + "(", start)]


def require_ordered(test, source, *markers):
    offset = 0
    for marker in markers:
        index = source.find(marker, offset)
        test.assertNotEqual(index, -1, f"Missing or misplaced contract: {marker}")
        offset = index + len(marker)


def check_macro_reflow(test, source):
    require_ordered(test, macro_function(source, "ReflowPopulatedMacroBook", "ReflowEmptyMacroBook"),
                    "indices := GetInstalledMacroIndices()",
                    "pagePlan := GetMacroPagePlan(indices.Length, slots, MacroScrollOffset)",
                    "MacroScrollOffset := pagePlan.Offset",
                    "Loop pagePlan.Count", "position := A_Index",
                    "metrics := collection.Items[indices[MacroScrollOffset + position]]",
                    "widths.Push(metrics.Width)")


def check_macro_refresh(test, source):
    require_ordered(test, macro_function(source, "RefreshMacroBookRows", "FilterInstalledMacroIndices"),
                    "shown := !LaunchSettingsHeading.Visible",
                    "if !shown\n        return",
                    'if CharacterPage.HasOwnProp("ExtensionBrowseActive") && CharacterPage.ExtensionBrowseActive\n'
                    '    {\n        RefreshOfficialCatalogView()\n        return\n    }',
                    "indices := GetInstalledMacroIndices()", "count := indices.Length",
                    "selectedIndex := MacroList.GetNext()",
                    "plan := GetMacroPagePlan(count, slots, MacroScrollOffset)",
                    "MacroScrollOffset := plan.Offset", "ordinal := MacroScrollOffset + position",
                    "visible := shown && position <= plan.Count && ordinal <= count",
                    "index := visible ? indices[ordinal] : 0",
                    "itemRow.Item := visible ? MacroItems[index] : 0",
                    "DeferredIdentity := itemRow.Item", "item := MacroItems[index]",
                    "selected := index = selectedIndex")


class InventoryCoverageTests(unittest.TestCase):
    def test_all_known_native_and_chat_surfaces_are_present(self):
        result = audit.summarize(audit.inventory())
        found = {entry["path"] for entry in result["files"]}
        required = {
            "src/ui/characters.ahk",
            "src/ui/macros.ahk",
            "src/ui/renderer.ahk",
            "src/ui/controls.ahk",
            "src/ui/launcher-layout.ahk",
            "src/ui/launcher-settings.ahk",
            "src/ui/windows.ahk",
            "src/ui/front-page.ahk",
            "src/ui/v016-refinements.ahk",
            "src/ui/update-dialogs.ahk",
            "src/ui/update-notes.ahk",
            "src/ui/bug-report.ahk",
            "src/ui/loading.ahk",
            "src/ui/login-progress.ahk",
            "src/ui/patcher.ahk",
            "src/ui/embedded-chat.ahk",
            "src/ui/server-map.ahk",
            "src/app/bootstrap.ahk",
            "game-chat/GameChatWindow.Layout.cs",
            "game-chat/GameChatWindow.Surface.cs",
            "game-chat/GameChatWindow.ChatComposer.cs",
            "game-chat/ServerMapHost.cs",
            "game-chat/web/map-filters.js",
            "game-chat/chat.css",
        }
        self.assertEqual(set(), required - found,
                         "Known production UI source files missing from audit")
        self.assertGreater(result["finding_counts"].get("geometry", 0), 0)
        self.assertGreater(result["finding_counts"].get("font", 0), 0)
        self.assertGreater(result["finding_counts"].get("renderer", 0), 0)
        self.assertGreater(result["finding_counts"].get("font-risk", 0), 0)

    def test_never_treat_comments_as_geometry(self):
        source = audit.inventory()
        self.assertTrue(source)
        for entry in source:
            for item in entry["findings"]:
                self.assertFalse(item["source"].startswith(";"))
                self.assertFalse(item["source"].startswith("//"))

    def test_layout_transaction_has_no_character_book_scaling_dependency(self):
        source = (SOURCE.parents[1] / "src/ui/windows.ahk").read_text(
            encoding="utf-8-sig")
        start = source.index("ApplyAccessibleControlLayout(gui, placements,")
        end = source.index("\n; Pure native draft", start)
        body = source[start:end]
        self.assertIn("validity := ValidateAccessibleControlRectangles(", body)
        self.assertIn("for snapshot in snapshots", body)
        self.assertIn("ctrl.Move(entry.X, entry.Y, entry.Width, entry.Height)", body)
        self.assertNotIn("MoveStyledButton(", body)
        self.assertNotIn("BookS(", body)
        self.assertNotIn("GetCharacterBookScale(", body)

    def test_empty_character_book_reflows_measured_copy_not_populated_rows(self):
        source = (SOURCE.parents[1] / "src/ui/characters.ahk").read_text(
            encoding="utf-8-sig")
        begin = source.index("RefreshProfiles()\n{")
        end = source.index("\nMoveStyledButton(control,", begin)
        refresh = source[begin:end]
        self.assertIn("CharacterDescription.Move(BookS(70), BookS(copyY), BookS(390), BookS(81))", refresh)
        self.assertIn("if !Profiles.Length", refresh)
        self.assertIn('"No characters were found."', source)
        self.assertIn("emptyNotice.Visible := !Profiles.Length", refresh)
        self.assertIn("MeasureAccessibleWrappedText(\n                emptyNotice, emptyNotice.Text", refresh)
        self.assertIn("proposedAddY := Max(202, noticeY + Ceil(noticeHeight / scale) + 10)", refresh)
        self.assertIn("emptyNotice.Move(BookS(70), BookS(noticeY), BookS(370), noticeHeight)", refresh)
        macros = (SOURCE.parents[1] / "src/ui/macros.ahk").read_text(encoding="utf-8-sig")
        self.assertIn('"No extensions were found."', macros)
        self.assertNotIn('"No extensions were found"', macros)
        self.assertIn("MeasureAccessibleWrappedText(CharacterDescription, descriptionText,", refresh)
        self.assertIn("if proposedAddY + addMetrics.Height + 5 + importMetrics.Height <= 570", refresh)
        self.assertIn("MoveMeasuredBookAction(AddCharacterButton, 70, actionY, addMetrics.Width, addMetrics.Height)", refresh)
        self.assertIn("actionY := NormalCharacterAddY(Profiles.Length, Profiles.Length >= MaxCharacters)", refresh)
        self.assertIn('addMetrics := BookActionMetrics(AddCharacterButton, "Add character",\n            NormalCharacterAddWidth(Profiles.Length), 30)', refresh)
        self.assertIn('return count ? 120 : 370', source)
        self.assertIn('AddCharacterButton := AddStyledButton(CharacterPage, 70, 202, 370, 30,', source)
        refinements = (SOURCE.parents[1] / "src/ui/v016-refinements.ahk").read_text(encoding="utf-8-sig")
        self.assertIn('NormalCharacterAddWidth(Profiles.Length), 30)', refinements)
        self.assertIn(": actionY + addMetrics.Height + 5", refresh)
        self.assertIn('DataTransferButton.Text := "Import Data"', refresh)
        self.assertIn('ButtonFaces[DataTransferButton.Hwnd].DeferredAction := true', source)
        self.assertNotIn('Export Character List', source)
        backup = (SOURCE.parents[1] / "src/data/backup.ahk").read_text(encoding="utf-8-sig")
        portable = (SOURCE.parents[1] / "src/data/portable-backup.ahk").read_text(encoding="utf-8-sig")
        self.assertIn('RunPortableLauncherDataAction("import", CharacterPage, true)', backup)
        self.assertIn('RunPortableLauncherDataAction(mode, settings)', portable)
        self.assertIn('SetTimer(FinishPortableRestoreExit.Bind(completed && !recoveryRequired ? restartHash : ""), -50)', portable)
        self.assertIn('DisposeLauncherResetPresentation()', portable)
        self.assertIn('StartLauncherRestoreRestart(restoreHash)', portable)
        self.assertIn('LauncherSettingsIdentity(DataFile) != proposedHash', portable)
        bootstrap = (SOURCE.parents[1] / "src/app/bootstrap.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("if (!$parent.WaitForExit(20000) -or $parent.ExitCode -ne 0)", bootstrap)
        self.assertIn("Restored settings changed.", bootstrap)
        self.assertIn("Reset directory exists.", bootstrap)
        self.assertIn('UpdateCharacterBookImportVisibility()', refresh)
        self.assertIn('visible := !Profiles.Length', source)
        self.assertIn('DataTransferButton.Enabled := visible', source)
        self.assertIn('SetBookControlVisible(DataTransferButton, visible)', source)
        self.assertIn('if Profiles.Length\n        return\n    ; The Character Book', backup)
        self.assertNotIn('SetBookControlVisible(DataTransferButton, true)', refresh)
        self.assertIn("MoveMeasuredBookAction(DataTransferButton, 70, transferY, 370, transferMetrics.Height)", refresh)
        self.assertNotIn("CharacterDescription.Text := StrReplace", refresh)
        # Cached books must remeasure only when the font choice changed.
        open_section = source[
            source.index("OpenCharacterPage(*)"):source.index("\nRefreshProfiles()\n{")]
        self.assertIn("cachedTextChanged := CharacterPage.HasOwnProp", open_section)
        self.assertIn("if cachedTextChanged", open_section)
        self.assertIn("RefreshProfiles()", open_section)
        self.assertIn('CharacterPage.Show("Hide w" Round(960 * bookScale)', open_section)

    def test_populated_book_reflow_measures_and_restores_every_row(self):
        root = SOURCE.parents[1] / "src/ui"
        characters = (root / "characters.ahk").read_text(encoding="utf-8-sig")
        renderer = (root / "renderer.ahk").read_text(encoding="utf-8-sig")
        start = characters.index("ReflowAccessiblePopulatedCharacters()\n{")
        end = characters.index("\nMoveStyledButton(control,", start)
        section = characters[start:end]
        self.assertIn("MeasureAccessibleWrappedText(CharacterDescription,", section)
        self.assertIn("copyY := CharacterBookDescriptionY()", section)
        self.assertIn("return BookHeadingCopyY(CharacterPage.BookCharacterHeading, 70, 380, 30, 80)", characters)
        right_anchor = "copyY := BookHeadingCopyY(MacroBookControls[1], 525, 355, 30, 80)"
        macro_source = (root / "macros.ahk").read_text(encoding="utf-8-sig")
        catalog_source = (root / "extension-catalog.ahk").read_text(encoding="utf-8-sig")
        self.assertEqual(macro_source.count(right_anchor), 2)
        self.assertIn(right_anchor, catalog_source)
        self.assertIn('x525 y80 w355 h48 BackgroundTrans', macro_source)
        self.assertIn('x525 y45 w355 h30 Center BackgroundTrans', macro_source)
        self.assertIn("PlanCharacterCardGeometry(CharacterRows[1])", section)
        self.assertIn("MeasureAccessibleSingleLineText(controls.Name, controls.Name.Text)", section)
        self.assertIn("face.CharacterNameOverflow :=", section)
        self.assertIn('RenderCharacterCardPortrait(path, size)', characters)
        self.assertIn('"UShort", 1, "UShort", 24, info', characters)
        self.assertIn('0x121A21', characters)
        self.assertIn('0xFF211A12, true)', characters)
        self.assertIn('CharacterBookAlignedActionY(CharacterPage)', section)
        self.assertIn('CharacterBookAlignedActionY(page)', catalog_source)
        self.assertIn('BookS(40), BookS(40)', section)
        self.assertIn('HBITMAP:*', characters)
        self.assertIn("face.CharacterNameOffset := 0", section)
        self.assertIn("labelText := face.AccessibleNameText", renderer)
        macros = (root / "macros.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("extent := MeasureAccessibleSingleLineText(sample, item.Name)", macros)
        self.assertIn("height := Ceil((extent.Height + BookS(4)) / scale)", macros)
        self.assertNotIn("PrepareAccessibleBookName(sample, item.Name,", macros)
        self.assertIn("drawFlags := isLabel ? 0x8820", renderer)
        self.assertIn("MeasureMacroNameCollection(sample.Name, MacroItems, maxNameW)", macros)
        check_macro_reflow(self, macros)
        self.assertIn("pages := PlanFixedBookPages(count, slots)", macros)
        self.assertIn("Loop pagePlan.Count", macros)
        self.assertIn("return PlanFixedBookPages(Profiles.Length, fixedSize)", characters)
        self.assertIn("desiredUploadY += upload.NavigationHeight + 8", macros)
        self.assertIn("upload.UploadWidth", macros)
        self.assertNotIn("MacroScrollThumb", macros)
        self.assertIn("nameH := Max(nameH, collection.Height)", macros)
        self.assertIn("headerH := Max(nameH, statusH + 2)", macros)
        self.assertIn("LayoutMacroRowStatus(row, editing)", macros)
        self.assertIn("available := Max(1, 880 - x - 16 - width - row.RemoveWidth)", macros)
        self.assertIn("MoveMacroStyledIfChanged(row.Rename, x + statusW + 8, row.Y, width, row.NameHeight)", macros)
        self.assertIn('SetAccessibleTextFont(itemRow.Status, state.Error ? "cB22222" : "c241408")', macros)
        self.assertIn('displayState := state.Error ? state.Text : "(" state.Text ")"', macros)
        self.assertIn("MoveMacroStyledIfChanged(row.Run, 525, actionY, runW, actionH)", macros)
        self.assertIn("MoveMacroStyledIfChanged(row.Folder, 545 + runW + stopW, actionY, folderW, actionH)", macros)
        self.assertIn("MoveMacroStyledIfChanged(row.Remove, x + statusW + 16 + width, row.Y, row.RemoveWidth, row.NameHeight)", macros)
        self.assertIn("GetMacroUploadMetrics()", macros)
        self.assertIn("upload.FeedbackOffset + upload.FeedbackHeight - 490", macros)
        self.assertIn("MoveMacroTextIfChanged(MacroStatus, BookS(525), BookS(desiredUploadY + upload.FeedbackOffset)", macros)
        self.assertIn("face.AccessibleWrappedName := false", macros)
        self.assertIn("row.PreferredNameWidth", macros)
        self.assertIn("row.ErrorNameWidth", macros)
        self.assertIn("statusLaneW := Max(statusLaneW,", macros)
        self.assertNotIn("face.AccessibleNameText := displayNames[position]", macros)
        self.assertIn('face.DeleteProp("AccessibleNameText")', macros)
        self.assertIn("BookActionMetrics(button, button.Text, minimum, 26)", characters)
        self.assertIn('SetCharacterBookLayoutExtra("Characters", 0)', section)
        self.assertIn('footer := GetBookFooterMetrics(CharacterPage)', section)
        self.assertIn('transferY := PlanCharacterBookActionStack(575, footer).TransferY', section)
        self.assertIn('limitY := transferY - 8 - footer.AddHeight', section)
        self.assertIn('addY := rowY + (noticeVisible ? noticeHeight + 8 : 0)', section)
        self.assertIn('MoveMeasuredBookAction(AddCharacterButton, 70, addY, footer.AddWidth, footer.AddHeight)', section)
        self.assertIn("RefreshCharacterCardFrames(CharacterRows, layout.Height)", section)
        self.assertIn('PlanCharacterBookPages(pitches, limitY - firstY)', section)
        self.assertIn("actionY := layout.Stacked ?", section)
        self.assertIn('VisibleCharacterProfileIndex(position)', section)
        self.assertIn('BindCharacterBookRows(pages)', section)
        self.assertIn('CharacterPage.BookVisibleCount', section)
        self.assertIn("x += layout.Widths[index] + 4", section)
        parent = characters[characters.index('SetCharacterBookLayoutExtra(side, required, editorArtwork := unset)'):characters.index('\nGetCharacterBookExtra()')]
        self.assertIn('extra := Max(leftExtra, rightExtra) + footer.FooterHeight - 30', parent)
        self.assertIn('required := Max(0, Ceil(required))', parent)
        self.assertNotIn('Ceil(required / 8)', parent)
        self.assertIn('MonitorGetWorkArea(monitor', parent)
        self.assertIn('DllCall("GetWindowRect", "Ptr", LauncherGui.Hwnd', parent)
        self.assertNotIn('WinGetPos(', parent)
        self.assertIn('ApplyExtendedBookArtwork(page, extra)', parent)
        self.assertIn('if extra != oldExtra || artworkChanged', parent)
        self.assertIn('page.BookEditorArtwork := oldEditorArtwork', parent)
        self.assertIn('SetWindowPos', parent)
        self.assertNotIn('if DllCall("IsWindowVisible"', parent)
        self.assertIn('footerY := 605 + extra - footer.FooterHeight', parent)
        self.assertIn('MoveMeasuredBookAction(page.BookCloseButton, 885 - footer.CloseWidth, footerY,', parent)
        self.assertIn('AddStyledButton(CharacterPage, 795, 575, 90, 30, "Close", CloseCharacterPage)', characters)
        self.assertIn('stack := PlanCharacterBookActionStack(footerY, footer)', parent)
        self.assertNotIn('MoveMeasuredBookAction(AddCharacterButton,', parent)
        self.assertIn('MoveMeasuredBookAction(DataTransferButton, 70, stack.TransferY, 370, footer.TransferHeight)', parent)
        self.assertIn('MoveMeasuredBookAction(WipeCharacterButton, 70, stack.ResetY, 370, footer.FooterHeight)', parent)
        self.assertIn('transferY := footerY - 5 - footer.TransferHeight', characters)
        self.assertIn('164 + Min(count, 6) * 56', characters)
        self.assertIn('"Reset Character List", WipeCharacterData', characters)
        self.assertIn('MeasureAccessibleSingleLineText(control, caption)', characters)
        self.assertIn('GdipBitmapLockBits', renderer)
        self.assertIn('CopyBookPixelRows', renderer)
        self.assertIn('RtlMoveMemory', renderer)
        self.assertIn('width, seam - 1, dest, half, -1', renderer)
        self.assertIn('bookImage := extended ? ButtonPaint.BookExtended : BookArtworkSource(face.Gui)', renderer)
        self.assertIn("MoveStyledButton(controls.Tick,", section)
        self.assertIn("MoveStyledButton(controls.Name,", section)
        self.assertIn("MoveStyledButton(button, x, actionY,", section)
        self.assertIn("layout := PlanCharacterCardGeometry(CharacterRows[1])", section)
        self.assertIn("NoAccessibleDownfit := AccessibilityTextSize != \"Normal\"", section)
        self.assertIn('face.HasOwnProp("NoAccessibleDownfit")', renderer)
        self.assertIn('AccessibleWrappedName := true', section)
        self.assertIn("drawFlags := 0x8824", renderer)
        self.assertIn("drawFlags := 0x0810 ; DT_NOPREFIX | DT_WORDBREAK", renderer)
        self.assertIn("if cachedTextChanged", characters)

    def test_import_data_success_message(self):
        source = (SOURCE.parents[1] / "src/data/backup.ahk").read_text(
            encoding="utf-8-sig")
        self.assertIn('MsgBox("Launcher data imported.", "Import Data", "Iconi")', source)

    def test_reset_character_list_warning_preserves_confirmation_gate(self):
        source = (SOURCE.parents[1] / "src/ui/characters.ahk").read_text(
            encoding="utf-8-sig")
        reset = source[source.index("WipeCharacterData(*)\n{"):]
        expected = (
            "This action will remove all registered characters from the launcher and disable auto-login until you add at least one character to the list. Your actual in-game characters will NOT be deleted. You can back up your character list using 'Export Launcher Data' in Launcher Settings > Launcher Data and import it again at any time.`n`n"
            "Are you sure you want to reset your character list?"
        )
        confirmation = 'if MsgBox("' + expected + '", "Reset Character List", 0x124) != "Yes"'
        cancelled = 'MsgBox("Character list reset cancelled. No changes were made.", "Character List Reset", "Iconi")'
        success = 'MsgBox("Your character list has been successfully reset.", "Character List Reset", "Iconi")'
        self.assertIn(confirmation + "\n    {\n        " + cancelled + "\n        return\n    }", reset)
        self.assertLess(reset.index(confirmation), reset.index("StopGameRecovery()"))
        self.assertLess(reset.index(cancelled), reset.index("Profiles := []"))
        self.assertIn('catch\n        {\n            Profiles := previousProfiles', reset)
        self.assertIn('MsgBox("Could not save the character list. Check launcher data permissions.", "tes3np", "Icon!")\n            return', reset)
        self.assertIn("RefreshProfiles()\n    }\n    finally EndInterfaceUpdate()\n    CharacterPage.Opt(\"+OwnDialogs\")\n    " + success, reset)
        self.assertEqual(reset.count(success), 1)
        self.assertEqual(reset.count(cancelled), 1)

    def test_editor_uses_measured_stack_and_right_column_ownership(self):
        root = SOURCE.parents[1] / "src/ui"
        characters = (root / "characters.ahk").read_text(encoding="utf-8-sig")
        macros = (root / "macros.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("PlanBookEditorGeometry(LaunchSettingsHeading,", characters)
        self.assertIn('"Auto Login"', characters)
        self.assertIn('"Race Info"', characters)
        self.assertIn('return index ? "Registered Character" : "Register Existing Character"', characters)
        self.assertIn("CharacterPage.BookEditorControls.AccountHeading.Text := GetBookEditorAccountHeading(index)", characters)
        self.assertIn("EditorControls.Push(accountHeading)", characters)
        self.assertIn("EditorControls.Push(autoLoginHeading)", characters)
        self.assertIn("MoveMacroStyledIfChanged(controls.AutoLoginHeading, 525, plan.SectionY", characters)
        self.assertIn("accountHeading := AddBookLabel(CharacterPage", characters)
        self.assertIn("autoLoginHeading := AddBookLabel(CharacterPage", characters)
        self.assertIn("speciesLabel := AddBookLabel(CharacterPage", characters)
        editor = characters[characters.index("CreateProfileEditor()\n{"):characters.index("\nBookEditorSafeBottom(")]
        bold = 'SetAccessibleTextFont(CharacterPage, "s10 Bold c382314", LauncherThemeFont())'
        for marker in ("Loading setting label", "speciesOptions :=", "EditorControls.Push(speciesLabel"):
            self.assertEqual(editor[editor.rfind("SetAccessibleTextFont", 0, editor.index(marker)):].splitlines()[0], bold)
        self.assertIn("BookEditorSafeBottom(x, width)", characters)
        self.assertIn("reconnectY + reconnectH + 5 - BookEditorSafeBottom(525, 355)", characters)
        self.assertIn("saveY + saveH + 5 - BookEditorSafeBottom(saveX, saveW)", characters)
        self.assertIn("dismissY + dismissH + 5 - BookEditorSafeBottom(dismissX, dismissW)", characters)
        self.assertIn("inputY := compact ? rowY : rowY + labelH + 1", characters)
        self.assertIn("rowGap := index = 1 ? (compact ? 9 : 10) : (compact ? 5 : 2)", characters)
        self.assertIn("rowY := Max(rowY + labelH, inputY + inputH) + rowGap", characters)
        renderer = (root / "renderer.ahk").read_text(encoding="utf-8-sig")
        native_bounds = renderer[renderer.index("BookPictureBounds(page, handle)"):renderer.index("CopyNativeBookPictureSlice(bounds, target")]
        self.assertNotIn("OwnedContentScale", native_bounds)
        self.assertIn("MapWindowPoints", native_bounds)
        self.assertIn("nativeSlice := CopyNativeBookPictureSlice(bookBounds, dc, width, height)", renderer)
        self.assertIn("if TryLoadBookPicture(CharacterPage, BookArtworkSource(CharacterPage))", characters)
        self.assertIn("BookS(metrics.InputX), BookS(metrics.InputY)", characters)
        self.assertIn("if !plan.FitsWidth || !SetCharacterBookLayoutExtra(\"Macros\", plan.Extra, true)\n            return false", characters)
        self.assertIn("sectionY := rowY + sectionGap - 2", characters)
        self.assertIn("rowY := sectionY + sectionH + sectionGap", characters)
        self.assertIn("raceY := rowY + sectionGap - 2", characters)
        self.assertIn("rowY := accountY + accountH + sectionGap", characters)
        self.assertIn("dismissY := compact ? saveY : saveY + saveH + 12", characters)
        self.assertIn('controls.Hint.Text = "" ? ddlY + ddlH + 12', characters)
        self.assertIn("MeasureAccessibleWrappedText(", characters)
        self.assertIn('SetCharacterBookLayoutExtra("Macros", plan.Extra, true)', characters)
        self.assertIn("ReflowProfileEditor()", characters)
        check_macro_refresh(self, macros)
        self.assertIn("controls.Species.Move(BookS(525), BookS(plan.DropdownY))", characters)
        self.assertIn("ButtonFaces[button.Hwnd].NoAccessibleDownfit := measured", characters)

    def test_macro_contracts_reject_filtered_row_and_view_regressions(self):
        macros = (SOURCE.parents[1] / "src/ui/macros.ahk").read_text(encoding="utf-8-sig")
        cases = (
            (check_macro_reflow, "collection.Items[indices[MacroScrollOffset + position]]",
             "collection.Items[MacroScrollOffset + position]"),
            (check_macro_refresh, "if !shown\n        return", "if !shown\n        shown := true"),
            (check_macro_refresh, "RefreshOfficialCatalogView()\n        return",
             "RefreshOfficialCatalogView()"),
            (check_macro_refresh, "index := visible ? indices[ordinal] : 0",
             "index := visible ? ordinal : 0"),
            (check_macro_refresh, "DeferredIdentity := itemRow.Item", "DeferredIdentity := 0"),
        )
        for check, current, regression in cases:
            with self.subTest(regression=regression):
                self.assertIn(current, macros)
                with self.assertRaises(AssertionError):
                    check(self, macros.replace(current, regression))

    def test_settings_and_data_measure_existing_action_rows(self):
        root = SOURCE.parents[1] / "src/ui"
        settings = (root / "v016-refinements.ahk").read_text(encoding="utf-8-sig")
        renderer = (root / "renderer.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("PlanV016MeasuredRows(groups)", settings)
        self.assertIn("copyExtra += ApplyV016MeasuredRows([[mainRows[1]]", settings)
        self.assertIn("[mainRows[15]]], true)", settings)
        self.assertIn("layout := BuildV016MainSettingsRows(settings)", settings)
        self.assertIn("FitV016SettingsSelector(scaleLabel, scaleList, choices)", settings)
        self.assertIn('ShowV016SettingsViewport(settings, "Hide")', settings)
        self.assertIn("SetV016SettingsScroll(settings)", settings)
        data = settings[settings.index("BuildV016LauncherDataRows(settings)\n{"):
                        settings.index("\nOpenAppDataSettingsV016(settings, *)")]
        self.assertIn("ApplyV016MeasuredRows([[rows[1]], [rows[2]], [rows[3]], [rows[4]],\n"
                      "        [rows[5], rows[6]], [rows[7]], [rows[8]], [rows[9]], [rows[10], rows[11]], [rows[12]], [rows[13]]])", data)
        self.assertIn("V016ParchmentExtraFromFooter(rows[13])", data)
        self.assertIn('PortableLauncherDataAction.Bind("export", settings)', data)
        self.assertIn('PortableLauncherDataAction.Bind("import", settings)', data)
        self.assertLess(data.index('"Go Back"'), data.index('"Report A Bug"'))
        self.assertIn("return {Rows: rows, Extra: V016ParchmentExtraFromFooter(rows[13])}", data)
        self.assertIn("layout := BuildV016LauncherDataRows(settings)", settings)
        self.assertIn("settings.MainParchmentExtra := layout.Extra", settings)
        self.assertIn("settings.DataParchmentExtra := layout.Extra", settings)
        self.assertIn("if extra = settings.ParchmentExtra", settings)
        self.assertIn("ResizeV016SettingsView(settings, settings.DataParchmentExtra)", settings)
        self.assertIn("ResizeV016SettingsView(settings, settings.MainParchmentExtra)", settings)
        self.assertIn("ShowV016SettingsViewport(settings, \"Resize\", available)", settings)
        self.assertIn("ResizeV016SettingsNativeWindow(settings, V016S(512), viewport.Height, !!viewport.Limit)", settings)
        self.assertIn('"UInt", 0x0036, "Int")', settings)
        self.assertIn("return y + height - V016S(513)", settings)
        self.assertIn("PositionOwnedMenuAtParent(settings, LauncherGui)", settings)
        report = (root / "bug-report.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("return V016ParchmentExtraFromFooter(settings.ReportSend)", report)
        self.assertIn("ResizeV016SettingsView(settings, extra, oldScroll, center)", report)
        self.assertIn("ResizeV016SettingsView(settings, settings.DataParchmentExtra)", report)
        self.assertIn("boxHeight := emptyH + pad * 2", report)
        self.assertIn("Loop count", report)
        self.assertIn('SetBookControlVisible(settings.ReportStatus, settings.ReportStatus.Text != "")', report)
        loading = (root / "loading.ahk").read_text(encoding="utf-8-sig")
        controls = (root / "controls.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("InterfaceResizeDestination(InterfaceUpdateGui)", loading)
        self.assertIn("CaptureInterfaceFrame(InterfaceUpdateGui, showLoading, destination)", loading)
        self.assertIn("frame.SourceX, frame.SourceY, frame.SourceWidth, frame.SourceHeight", loading)
        self.assertIn("false, reserveResize)", controls)
        self.assertIn('BeginInterfaceUpdate(settings, "Opening Launcher Data...", false, 0, false, true)', settings)
        self.assertIn('BeginInterfaceUpdate(settings, "Returning to Launcher Settings...", false, 0, false, true)', settings)
        self.assertIn("laneWidth := book ? width", loading)
        combined = renderer[renderer.index("ApplyExtendedBookArtwork(page, extra)\n{"):renderer.index("global LauncherFaceCache")]
        self.assertLess(combined.index("if !TryLoadBookPicture(page, candidate)"), combined.index("GdipSaveImageToFile"))
        self.assertIn("previousBottom + V016S(4) - originalTop", settings)
        self.assertIn("face.NoAccessibleDownfit := true", settings)
        self.assertIn("face.AccessibleWrappedButton := true", settings)
        self.assertIn("drawFlags := 0x0811", renderer)

    def test_accessible_native_measurements_use_matching_coordinate_units(self):
        root = SOURCE.parents[1] / "src/ui"
        windows = (root / "windows.ahk").read_text(encoding="utf-8-sig")
        characters = (root / "characters.ahk").read_text(encoding="utf-8-sig")
        settings = (root / "v016-refinements.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("panel.AccessibleLayoutDpi := A_ScreenDPI / 96", windows)
        self.assertIn("Floor(width * dpi)", windows)
        self.assertIn('Ceil(NumGet(bounds, 12, "Int") / dpi)', windows)
        self.assertIn('Ceil(NumGet(bounds, 0, "Int") / dpi)', windows)
        self.assertIn("CharacterPage := CreateCharacterBookWindow(LauncherGui)", characters)
        constructor = characters[characters.index("CreateCharacterBookWindow(owner)"):
                                 characters.index("\nPrepareCharacterBookBackdrop(page, owner)")]
        self.assertIn('page := CreateAccessibleLayoutGui("-Caption -Border +Owner" backdrop.Hwnd', constructor)
        self.assertIn("page.BookBackdrop := backdrop", constructor)
        self.assertIn("settings := CreateAccessibleLayoutGui(", settings)
        self.assertNotIn("Round((w - padding) * A_ScreenDPI / 96)", settings)

    def test_book_smoke_artwork_uses_compiled_resource_root(self):
        smoke = (SOURCE.parents[1] / "scripts/launcher-smoke-tests.ahk").read_text(encoding="utf-8-sig")
        self.assertIn("assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir", smoke)
        self.assertIn('path := assetRoot "\\assets\\backgrounds\\character-book.png"', smoke)
        self.assertNotIn('A_ScriptDir "\\assets\\backgrounds\\character-book.png"', smoke)
        # Audit every artwork constructor and reset, not a fixed call count.
        # New fixtures must use the helper without requiring a count update.
        self.assertEqual(smoke.count("\\assets\\backgrounds\\character-book.png"), 1)
        lines = smoke.splitlines()
        constructors = resets = 0
        for index, line in enumerate(lines):
            if ".BookBackground :=" in line:
                constructors += 1
                assignment = line.strip()
                if assignment.endswith(","):
                    assignment += " " + lines[index + 1].strip()
                self.assertTrue(assignment.endswith("GetBookSmokeArtworkPath())"), assignment)
            elif ".BookBackground.Value :=" in line:
                resets += 1
                self.assertTrue(line.strip().endswith(":= GetBookSmokeArtworkPath()"), line)
        self.assertGreater(constructors, 0)
        self.assertGreater(resets, 0)

    def test_inventory_serializes_with_expected_categories(self):
        report = audit.summarize(audit.inventory())
        self.assertEqual(report["scope"], ["src", "game-chat"])
        self.assertGreaterEqual(report["flagged_files"], 21)
        self.assertIn("files", report)
        self.assertTrue(all(item["findings"] for item in report["files"]))


if __name__ == "__main__":
    unittest.main()
