; Synthetic filesystem fixtures: never use actual launcher data or game input.

CTFixtureRequireFailure(action)
{
    rejected := false
    try action.Call()
    catch
        rejected := true
    if !rejected
        throw Error("Invalid Trainer storage operation succeeded.")
}

CheckNativeTrainerStorage()
{
    CheckNativeTrainerBookPlan()
    root := A_Temp "\tes3np-trainer-check-" NewLauncherFileId()
    ResourceEnsureDirectory(root, true)
    try
    {
        blank := CTStorageLoad(root)
        if blank.Present || blank.Profiles.Length || blank.Toggle != "F8" || blank.Restart != "F9"
            throw Error("Blank Trainer library was seeded or written.")
        plan := ParseMacroQuickKeyPlan("1|-,-,1")
        timings := CTTimingDefaults()
        one := CTRecord(CTStorageNextId(blank), "Fixture café", "LCtrl", plan,
            [AFSequenceInstance(1, "quick")], [AFSequenceInstance(1, "fish")], timings)
        saved := CTStorageSaveRecord(blank, one, true, root)
        if !CTStorageSame(saved, CTStorageLoad(root)) || saved.Profiles.Length != 1
            throw Error("Trainer first save did not round-trip.")
        initialBytes := SHA256File(CTStoragePath(root))
        CTFixtureRequireFailure(() => CTStorageSaveRecord(blank, one, true, root))
        CTFixtureRequireFailure(() => CTStorageSaveHotkeys(saved, "F8", "F8", root))
        lease := TryLauncherSettingsLease(root "\settings.ini")
        if !lease
            throw Error("Trainer fixture lease could not be obtained.")
        try CTFixtureRequireFailure(() => CTStorageSaveHotkeys(saved, "F10", "F11", root))
        finally DllCall("Kernel32\CloseHandle", "Ptr", lease)
        if initialBytes = "" || SHA256File(CTStoragePath(root)) != initialBytes
            throw Error("Rejected Trainer edit changed data.")

        edited := one.Clone(), edited.Name := "Edited trainer"
        appearance := Map("1:1", {Icon: "potion-blue", Label: "Potion café"})
        edited.Decor := CTSlotDecorFormat(appearance, plan)
        invalid := edited.Clone(), invalid.Decor := "1:1:invalid:"
        CTFixtureRequireFailure(() => CTStorageSaveRecord(saved, invalid, false, root))
        if SHA256File(CTStoragePath(root)) != initialBytes
            throw Error("Rejected appearance modified stored bytes.")
        saved := CTStorageSaveRecord(saved, edited, false, root)
        if saved.Profiles[1].Name != edited.Name || saved.Profiles[1].Decor != edited.Decor
            || CTStorageLoad(root).Profiles[1].Decor != edited.Decor
            throw Error("Trainer edit and appearance were not committed.")
        saved := CTStorageSaveHotkeys(saved, "F10", "F11", root)
        if saved.Toggle != "F10" || saved.Restart != "F11" || saved.Profiles[1].Decor != edited.Decor
            throw Error("Trainer global hotkeys or appearance did not persist.")
        sourceRoot := root "\legacy", targetRoot := root "\native"
        ResourceEnsureDirectory(sourceRoot, true)
        ResourceEnsureDirectory(targetRoot, true)
        source := sourceRoot "\trainers-v1.txt"
        CTStorageWriteNew(source, saved.Text)
        expected := CTStorageReadPath(source)
        sourceHash := SHA256File(source)
        wrong := expected.Clone(), wrong.Text .= "changed"
        CTFixtureRequireFailure(() => CTStorageImportLibrary(source, wrong, targetRoot))
        imported := CTStorageImportLibrary(source, expected, targetRoot)
        if !CTStorageSame(imported, saved) || SHA256File(CTStoragePath(targetRoot)) != sourceHash
            || SHA256File(source) != sourceHash
            throw Error("Legacy migration did not preserve exact source bytes.")
        CTFixtureRequireFailure(() => CTStorageImportLibrary(source, expected, targetRoot))
        deleted := CTStorageDeleteRecord(imported, imported.Profiles[1].Id, targetRoot)
        if !deleted.Present || deleted.Profiles.Length || deleted.Toggle != "F10"
            throw Error("Deleting the final Trainer did not preserve library settings.")
        CTFixtureRequireFailure(() => CTStorageImportLibrary(source, expected, targetRoot))

        oldIni := sourceRoot "\settings.ini", oldTarget := root "\old-native"
        ResourceEnsureDirectory(oldTarget, true)
        FileAppend("[Keys]`nFishing=LCtrl`nQuickPages=1|-,-,1`n[Sequence]`nPreparation=quick`nLoop=fish`n[Timing]`nFishingSeconds=9`n", oldIni, "UTF-8-RAW")
        oldHash := SHA256File(oldIni)
        oldPreview := CTStoragePreviewLegacySettings(oldIni, "Legacy fixture")
        oldImport := CTStorageImportLegacySettings(oldIni, oldPreview, oldTarget)
        if oldImport.Profiles.Length != 1 || oldImport.Profiles[1].Interval != 9
            || oldImport.Profiles[1].Name != "Legacy fixture" || SHA256File(oldIni) != oldHash
            throw Error("Single-trainer legacy conversion lost data or modified its source.")
        CTFixtureRequireFailure(() => CTStorageImportLegacySettings(oldIni, oldPreview, oldTarget))

        payload := root "\payload", normalized := root "\normalized", absent := root "\absent"
        ResourceEnsureDirectory(payload, true)
        ResourceEnsureDirectory(normalized, true)
        ResourceEnsureDirectory(absent, true)
        if IsObject(NormalizeNativeTrainerBackup(absent, normalized, targetRoot))
            throw Error("Old backup unexpectedly changed native Trainer data.")
        if !CaptureNativeTrainerBackup(payload, root)
            throw Error("Trainer backup was not captured.")
        restored := NormalizeNativeTrainerBackup(payload, normalized, targetRoot)
        if !CTStorageSame(restored.Incoming, saved) || !CTStorageSame(restored.Before, deleted)
            || !CTStorageSame(CTStorageLoad(normalized), saved) || !CTStorageSame(CTStorageLoad(targetRoot), deleted)
            throw Error("Trainer backup normalizer changed live data or lost the library.")
        if CTStorageMissing(source) || SHA256File(source) != sourceHash
            throw Error("Legacy Trainer source was modified.")
        ; Bad data must never be treated as blank or silently overwritten.
        badRoot := root "\malformed"
        ResourceEnsureDirectory(badRoot, true)
        ResourceEnsureDirectory(badRoot "\trainer", true)
        CTStorageWriteNew(CTStoragePath(badRoot), "invalid")
        CTFixtureRequireFailure(() => CTStorageLoad(badRoot))
        CTFixtureRequireFailure(() => CTStorageCommit(CTStorageEmpty(), [], "F8", "F9", badRoot))
        if FileRead(CTStoragePath(badRoot), "UTF-8") != "invalid"
            throw Error("Malformed Trainer data was overwritten.")
    }
    finally
    {
        ; The entire directory is the unique fixture exclusively created above.
        if LauncherPlainDirectoryPath(root)
            DirDelete(root, true)
    }
}


CheckNativeTrainerBookPlan()
{
    snapshot := CTStorageEmpty()
    empty := CTBookPagePlan(snapshot, 100, 0, 0, true)
    if empty.Page != 1 || empty.Pages != 1 || empty.Rows.Length || empty.Previous || empty.Next
        || !empty.CanCreate || !empty.CanSettings
        throw Error("Empty Trainer book pagination or actions changed.")
    Loop 20
        snapshot.Profiles.Push({Id: A_Index, Name: "Synthetic " A_Index})
    ninth := CTBookPagePlan(snapshot, 2, 9, 0, true)
    if ninth.Rows.Length != 5 || ninth.Rows[4].Id != 9 || !ninth.Rows[4].CanEdit
        || ninth.Rows[3].Selected || !ninth.Previous || !ninth.Next || ninth.CanCreate
        throw Error("Trainer book selection or five-row paging failed.")
    active := CTBookPagePlan(snapshot, 1, 1, 19, false)
    if active.Page != 4 || active.Selected != 19 || !active.Rows[4].CanStop
        || active.Rows[4].CanEdit || active.Rows[4].CanRun || active.Rows[4].CanDelete
        || active.Previous || active.Next || active.CanCreate || active.CanSettings
        throw Error("Active Trainer book did not lock unsafe actions.")
    snapshot.Profiles.Pop()
    last := CTBookPagePlan(snapshot, 10, 20, 0, true)
    if last.Page != 4 || last.Rows.Length != 4 || last.Next || !last.CanCreate
        throw Error("Trainer book page did not clamp after deletion.")
}
