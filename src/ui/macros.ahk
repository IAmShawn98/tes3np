global MacroSessionLinks := Map()
global NativeMacroPanel := 0
global TrackedLauncherWorkers := Map()
global DetachedMacroProcesses := Map()

; Local macro packages. Import extracts files; only Run executes a chosen script.

BuildMacroBookPanel()
{
    global CharacterPage, LauncherMorrowindFont, ButtonFaces
    global MacroPage, MacroList, MacroStatus, MacroEmptyNotice
    global MacroImportButton, MacroBookControls, MacroBookRows, MacroNameEdit
    global MacroScrollOffset
    MacroPage := CharacterPage
    MacroBookControls := []
    MacroBookRows := []
    MacroScrollOffset := 0
    SetAccessibleTextFont(CharacterPage, "s19 Norm c241408", LauncherMorrowindFont)
    heading := CharacterPage.Add("Text", "x525 y45 w355 h30 Center BackgroundTrans", "Extensions")
    SetAccessibleTextFont(CharacterPage, "s11 Norm c241408", LauncherMorrowindFont)
    explanation := CharacterPage.Add("Text", "x525 y80 w355 h48 BackgroundTrans",
        "Extensions are small programs that enhance the launcher's functionality and improve your productivity in-game. Visit the Extension Browser to browse and install officially supported extensions directly from the launcher.")
    MacroEmptyNotice := CharacterPage.Add("Text", "x525 y150 w355 h28 BackgroundTrans",
        "No extensions were found.")
    ; The hidden ListView retains every imported item and all existing handlers.
    ; Four reusable rows per page, not a limit on the number of macros.
    MacroList := CharacterPage.Add("ListView", "x525 y144 w355 h226 Hidden -Multi",
        ["Name", "Status", "Type"])
    MacroList.OnEvent("ItemSelect", RefreshMacroButtons)
    MacroBookControls.Push(heading, explanation, MacroEmptyNotice, MacroList)
    CharacterPage.BookExtensionHeading := heading
    CharacterPage.BookExtensionDescription := explanation
    Loop 4
    {
        position := A_Index
        ; Name, state, pencil and trash share a header; folder access replaces Remove below.
        y := 140 + (position - 1) * 70
        SetAccessibleTextFont(CharacterPage, "s9 Norm c241408", LauncherMorrowindFont)
        status := CharacterPage.Add("Text",
            "x682 y" (y + 2) " w128 h22 BackgroundTrans c241408 +0x100", "")
        SetAccessibleTextFont(CharacterPage, "s12 Norm c241408", LauncherMorrowindFont)
        tick := AddBookTick(CharacterPage, 525, y + 2, SelectMacroBookRow.Bind(position))
        name := AddBookLabel(CharacterPage, 551, y, 125, 22, "")
        ButtonFaces[name.Hwnd].UseControlPosition := true
        rename := AddStyledButton(CharacterPage, 818, y, 21, 22,
            Chr(0x270E), EditMacroBookRow.Bind(position))
        ButtonFaces[rename.Hwnd].UseControlPosition := true
        SetAccessibleTextFont(rename, "s10 Bold", "Segoe UI Symbol")
        run := AddStyledButton(CharacterPage, 525, y + 29, 111, 24,
            "Run", RunMacroBookRow.Bind(position))
        ButtonFaces[run.Hwnd].DeferredAction := true
        stop := AddStyledButton(CharacterPage, 646, y + 29, 112, 24,
            "Stop", StopMacroBookRow.Bind(position))
        openFolder := AddStyledButton(CharacterPage, 768, y + 29, 112, 24,
            "Open Folder", OpenMacroFolderRow.Bind(position))
        remove := AddStyledButton(CharacterPage, 847, y, 26, 22,
            Chr(0x1F5D1) Chr(0xFE0E), RemoveMacroBookRow.Bind(position))
        ButtonFaces[remove.Hwnd].UseControlPosition := true
        SetAccessibleTextFont(remove, "s10 Bold", "Segoe UI Symbol")
        MacroBookRows.Push({Tick: tick, Status: status, StatusError: false,
            Name: name, Rename: rename, Y: y, NameWidth: 104, NameScale: 0,
            Run: run, Stop: stop, Folder: openFolder, Remove: remove})
        MacroBookControls.Push(tick, status, name, rename, run, stop, openFolder, remove)
    }
    SetAccessibleTextFont(CharacterPage, "s10 c382314", LauncherThemeFont())
    MacroNameEdit := AddThemedEdit(CharacterPage, "x551 y140 w125 h22 Hidden Limit100 -Multi")
    MacroNameEdit.EditingItem := 0
    MacroNameEdit.ErrorText := ""
    ; Match the Character Book's Previous / Page N of M / Next navigation.
    CharacterPage.MacroPreviousPage := AddStyledButton(CharacterPage, 525, 424, 105, 30,
        "Previous", ChangeMacroBookPage.Bind(-1))
    CharacterPage.MacroNextPage := AddStyledButton(CharacterPage, 775, 424, 105, 30,
        "Next", ChangeMacroBookPage.Bind(1))
    SetAccessibleTextFont(CharacterPage, "s12 Norm c241408", LauncherMorrowindFont)
    CharacterPage.MacroPageLabel := CharacterPage.Add("Text", "x632 y424 w141 h30 Center BackgroundTrans Hidden", "")
    CharacterPage.MacroPreviousPage.Visible := false
    CharacterPage.MacroNextPage.Visible := false
    ; Keep the compact Upload action aligned with the introduction.
    MacroImportButton := AddStyledButton(CharacterPage, 525, 188, 150, 29,
        "Upload Extension", ImportMacroPackage)
    ButtonFaces[MacroImportButton.Hwnd].DeferredAction := true
    CharacterPage.MacroUpdateButton := AddStyledButton(CharacterPage, 685, 188, 150, 29,
        "Update Extensions", UpdateInstalledMacros)
    ButtonFaces[CharacterPage.MacroUpdateButton.Hwnd].DeferredAction := true
    CharacterPage.MacroUpdateButton.Visible := false
    ; Progress and failure feedback for imports appears under Upload.
    SetAccessibleTextFont(CharacterPage, "s9 Norm c241408", LauncherMorrowindFont)
    MacroStatus := CharacterPage.Add("Text",
        "x525 y224 w355 h30 Hidden BackgroundTrans c241408", "")
    MacroBookControls.Push(CharacterPage.MacroPreviousPage, CharacterPage.MacroPageLabel,
        CharacterPage.MacroNextPage, MacroImportButton, CharacterPage.MacroUpdateButton, MacroStatus)
    BuildOfficialCatalogControls(CharacterPage)
    LoadMacroPackages()
    ShowMacroBookPanel()
}

ShowMacroBookPanel()
{
    global MacroBookControls, MacroList, MacroNameEdit, CharacterPage
    ; The editor's hide path may run before the book has built its controls.
    if !IsObject(MacroList)
        return
    MacroNameEdit.EditingItem := 0
    MacroNameEdit.ErrorText := ""
    ResetOfficialCatalogTab(CharacterPage)
    for control in MacroBookControls
        if control != MacroList && control != CharacterPage.MacroUpdateButton
            control.Visible := true
    ; Retain the legacy ListView only as an invisible selection model.
    MacroList.Visible := false
    RefreshMacroSourceChanges(true)
    RefreshMacroButtons()
}

HideMacroBookPanel()
{
    global MacroBookControls, MacroNameEdit, CharacterPage
    HideOfficialCatalogControls(CharacterPage)
    if IsObject(MacroNameEdit)
    {
        MacroNameEdit.EditingItem := 0
        MacroNameEdit.Visible := false
    }
    for control in MacroBookControls
        try control.Visible := false
}

ExtensionWriterMarker(folder)
{
    global MacroRoot
    SplitPath(folder, &leaf, &parent)
    if parent != MacroRoot || leaf = "" || !ResourcePlainDirectory(parent)
        throw Error("Invalid extension writer directory.")
    return folder ".writer"
}

; A record is prepared before dispatch. Unknown or malformed records are
; retained, including the crash window before identity publication.
PrepareExtensionWriterMarker(folder)
{
    marker := ExtensionWriterMarker(folder)
    if ExtensionWriterPending(folder, true) || FileExist(marker)
        throw Error("Previous extension writer has not been resolved.")
    if !ResourcePlainDirectory(folder)
        throw Error("Extension writer directory unavailable.")
    WriteExclusiveExtensionWriterRecord(marker, "tes3np-writer-v1|pending")
    if FileRead(marker, "UTF-8") != "tes3np-writer-v1|pending"
        throw Error("Could not verify extension writer record.")
    return marker
}

WriteExclusiveExtensionWriterRecord(path, record)
{
    ; CREATE_NEW cannot overwrite another launcher's existing record.
    handle := DllCall("CreateFileW", "Str", path, "UInt", 0x40000000, "UInt", 0,
        "Ptr", 0, "UInt", 1, "UInt", 0x80, "Ptr", 0, "Ptr")
    if handle = -1
        throw Error("Could not prepare extension writer record.")
    try
    {
        bytes := Buffer(StrPut(record, "UTF-8"), 0)
        StrPut(record, bytes, "UTF-8")
        written := 0
        if !DllCall("WriteFile", "Ptr", handle, "Ptr", bytes.Ptr, "UInt", bytes.Size - 1,
            "UInt*", &written, "Ptr", 0, "Int") || written != bytes.Size - 1
            || !DllCall("FlushFileBuffers", "Ptr", handle, "Int")
            throw Error("Unable to flush extension writer record.")
    }
    finally DllCall("CloseHandle", "Ptr", handle)
}

PublishExtensionWriterMarker(marker, job)
{
    birth := ProcessCreationStamp(job.ProcessHandle)
    if !birth || !job.PID
        return false
    record := "tes3np-writer-v1|" job.PID "|" birth
    stage := marker "." NewLauncherFileId() ".tmp"
    try
    {
        if FileRead(marker, "UTF-8") != "tes3np-writer-v1|pending" || FileExist(stage)
            return false
        WriteExclusiveExtensionWriterRecord(stage, record)
        if FileRead(stage, "UTF-8") != record
            return false
        return !!DllCall("MoveFileExW", "Str", stage, "Str", marker, "UInt", 9, "Int")
    }
    catch
        return false
    finally
        if FileExist(stage)
            try FileDelete(stage)
}

ExtensionWriterPending(folder, clearExited := false)
{
    try
    {
        marker := ExtensionWriterMarker(folder)
        attrs := DllCall("GetFileAttributesW", "Str", marker, "UInt")
        failure := A_LastError
        if attrs = 0xFFFFFFFF
            return failure != 2 && failure != 3
        if (attrs & 0x410) || FileGetSize(marker) > 128
            return true
        record := FileRead(marker, "UTF-8")
        if !RegExMatch(record, "^tes3np-writer-v1\|([1-9][0-9]{0,9})\|([1-9][0-9]{0,18})\z", &identity)
            return true
        pid := Integer(identity[1]), birth := Integer(identity[2])
        if pid > 0xFFFFFFFF
            return true
        handle := DllCall("OpenProcess", "UInt", 0x101000, "Int", false, "UInt", pid, "Ptr")
        failure := A_LastError
        if !handle
        {
            ; ERROR_INVALID_PARAMETER: no process with this PID. Access
            ; denial is unknown; never use a PID-only termination fallback.
            if failure != 87
                return true
        }
        else
        {
            try
            {
                currentBirth := ProcessCreationStamp(handle)
                if !currentBirth || (currentBirth = birth && GameProcessWaitState(handle) != "exited")
                    return true
            }
            finally DllCall("CloseHandle", "Ptr", handle)
        }
        if clearExited
        {
            if FileRead(marker, "UTF-8") != record
                return true
            FileDelete(marker)
        }
        return false
    }
    catch
        return true
}

ExtensionWriterRecordsPending(exceptFolder := "", skipKnownRunning := false)
{
    global MacroRoot, MacroItems
    attributes := DllCall("GetFileAttributesW", "Str", MacroRoot, "UInt")
    failure := A_LastError
    if attributes = 0xFFFFFFFF
        return failure != 2 && failure != 3
    if !ResourcePlainDirectory(MacroRoot)
        return true
    Loop Files MacroRoot "\*.writer", "FD"
    {
        folder := SubStr(A_LoopFileFullPath, 1, -7)
        if folder = exceptFolder
            continue
        observed := false
        if skipKnownRunning
            for item in MacroItems
                if item.Folder = folder && MacroProcessRunning(item)
                {
                    observed := true
                    break
                }
        if !observed && ExtensionWriterPending(folder)
            return true
    }
    return false
}

MacroProcessRunning(item)
{
    return GameProcessWaitState(item.ProcessHandle) = "running"
}

MacroProcessMayBeLive(item)
{
    return (item.HasOwnProp("TrackingUncertain") && item.TrackingUncertain)
        || (item.ProcessHandle && GameProcessWaitState(item.ProcessHandle) != "exited")
        || (!item.ProcessHandle && item.HasOwnProp("Folder") && item.HasOwnProp("Kind")
            && item.Kind = "Macro" && ExtensionWriterPending(item.Folder))
}

MacroReleaseExitedHandle(item)
{
    if item.ProcessHandle && GameProcessWaitState(item.ProcessHandle) = "exited"
    {
        if item.HasOwnProp("WriterMarker")
        {
            try
            {
                if FileRead(item.WriterMarker, "UTF-8") = "tes3np-writer-v1|pending"
                    FileDelete(item.WriterMarker)
                else
                    ExtensionWriterPending(item.Folder, true)
            }
        }
        DllCall("CloseHandle", "Ptr", item.ProcessHandle)
        item.ProcessHandle := 0
    }
}

MacroItemDisplayState(item)
{
    if OfficialExtensionRecoveryBlocked(item.Folder)
        return {Text: "Update recovery needed", Error: true}
    if item.Kind = "App" && !ValidMacroApplication(item)
        return {Text: "Application missing", Error: true}
    if item.Kind != "App" && !ValidMacroEntry(item.Folder, item.Entry)
        return {Text: "Script missing", Error: true}
    if item.HasOwnProp("LastError") && item.LastError != ""
        return {Text: item.LastError, Error: true}
    if MacroProcessRunning(item)
        return {Text: "Running", Error: false}
    if MacroProcessMayBeLive(item)
        return {Text: "Process state unknown", Error: true}
    return {Text: "Ready", Error: false}
}

; A one-second macro-process refresh must not needlessly repaint a
; stationary text control. Positions are already in GUI pixels.
MoveMacroTextIfChanged(control, x, y, width, height)
{
    control.GetPos(&oldX, &oldY, &oldWidth, &oldHeight)
    if oldX != x || oldY != y || oldWidth != width || oldHeight != height
        control.Move(x, y, width, height)
}

; Coordinates are immutable Book design units. Keep native hitboxes and
; their separately painted Morrowind buttons synchronized without a timer
; repaint when the same arrangement is already visible.
MoveMacroStyledIfChanged(control, x, y, width, height)
{
    control.GetPos(&oldX, &oldY, &oldWidth, &oldHeight)
    if oldX != BookS(x) || oldY != BookS(y)
        || oldWidth != BookS(width) || oldHeight != BookS(height)
        MoveStyledButton(control, x, y, width, height)
}

; Cache name measurements for the entire collection, not just the four
; visible slots. Paging changes the visible labels, never the row pitch.
MeasureMacroNameCollection(sample, items, maxNameW)
{
    global CharacterPage, AccessibilityTextSize
    scale := GetCharacterBookScale()
    font := DllCall("SendMessageW", "Ptr", sample.Hwnd, "UInt", 0x31,
        "Ptr", 0, "Ptr", 0, "Ptr")
    previous := CharacterPage.HasOwnProp("MacroNameMetrics") ? CharacterPage.MacroNameMetrics : 0
    key := Format("{}|{}|{}|{}|{}", font, maxNameW, scale, A_ScreenDPI, AccessibilityTextSize)
    cache := Map()
    cache.CaseSense := true
    ordered := [], maxHeight := 22
    for item in items
    {
        if cache.Has(item.Name)
            metrics := cache[item.Name]
        else if IsObject(previous) && previous.Key == key && previous.Names.Has(item.Name)
            metrics := previous.Names[item.Name]
        else
        {
            extent := MeasureAccessibleSingleLineText(sample, item.Name)
            width := Min(maxNameW, Max(70, Ceil((extent.Width + BookS(8)) / scale)))
            ; The shared label painter uses single-line end ellipsis.
            ; Measure the original caption and font, never a wrapped substitute.
            height := Ceil((extent.Height + BookS(4)) / scale)
            metrics := {Width: width, Height: height}
        }
        cache[item.Name] := metrics
        ordered.Push(metrics)
        maxHeight := Max(maxHeight, metrics.Height)
    }
    CharacterPage.MacroNameMetrics := {Key: key, Names: cache}
    return {Items: ordered, Height: maxHeight}
}

; Measure Upload and its complete feedback copy before the shared height
; request. Keep the seven-pixel original gap below Upload and the approved
; Normal bottom of the four-row feedback stack (490), not the footer (570).
GetMacroUploadMetrics()
{
    global AccessibilityTextSize, MacroImportButton, MacroStatus, CharacterPage, MacroItems
    width := 150, height := 29, feedbackHeight := 30, navHeight := 30
    if AccessibilityTextSize != "Normal"
    {
        if IsSet(MacroImportButton) && IsObject(MacroImportButton)
        {
            metrics := BookActionMetrics(MacroImportButton, "Upload Extension", 150, 29)
            width := Min(355, metrics.Width), height := metrics.Height
        }
        if IsObject(CharacterPage) && CharacterPage.HasOwnProp("MacroPreviousPage")
        {
            for button in [CharacterPage.MacroPreviousPage, CharacterPage.MacroNextPage]
                navHeight := Max(navHeight, BookActionMetrics(button, button.Text, 105, 30).Height)
            label := CharacterPage.MacroPageLabel
            caption := "Page " Max(1, MacroItems.Length) " of " Max(1, MacroItems.Length)
            navHeight := Max(navHeight, Ceil((MeasureAccessibleWrappedText(label, caption,
                BookS(137)) + BookS(4)) / GetCharacterBookScale()))
        }
        if IsSet(MacroStatus) && IsObject(MacroStatus)
        {
            scale := GetCharacterBookScale()
            for caption in ["Extracting and checking extension package...", "The script could not be imported.", MacroStatus.Text]
                feedbackHeight := Max(feedbackHeight, Ceil((MeasureAccessibleWrappedText(
                    MacroStatus, caption, BookS(351)) + BookS(4)) / scale))
        }
    }
    hasUpdate := IsObject(CharacterPage) && CharacterPage.HasOwnProp("MacroUpdateButton")
        && (HasMacroSourceChanges() || HasOfficialExtensionUpdates())
    updateWidth := 150, updateHeight := 29, stackUpdate := false
    if hasUpdate
    {
        metrics := BookActionMetrics(CharacterPage.MacroUpdateButton, "Update Extensions", 150, 29)
        updateWidth := Min(355, metrics.Width), updateHeight := metrics.Height
        stackUpdate := width + updateWidth + 10 > 355
    }
    stackHeight := !hasUpdate ? height : (stackUpdate ? height + updateHeight + 7 : Max(height, updateHeight))
    return {UploadWidth: width, UploadHeight: height, FeedbackHeight: feedbackHeight,
        UpdateWidth: updateWidth, UpdateHeight: updateHeight, StackUpdate: stackUpdate, HasUpdate: hasUpdate,
        FeedbackOffset: stackHeight + 7, NavigationHeight: navHeight}
}

GetMacroVisibleSlots()
{
    global CharacterPage, MacroBookRows
    return IsObject(CharacterPage) && CharacterPage.HasOwnProp("MacroVisibleSlots")
        ? CharacterPage.MacroVisibleSlots : Max(1, MacroBookRows.Length)
}

; Prefer all four rows. On a constrained monitor retain the measured
; introduction and use fewer rows per page.
FitMacroViewport(offset, pitch, upload, count)
{
    global MacroBookRows
    Loop MacroBookRows.Length
    {
        slots := MacroBookRows.Length - A_Index + 1
        shownCount := Min(count, slots)
        navigation := count > slots ? upload.NavigationHeight + 8 : 0
        requiredExtra := Max(0, 144 + offset + shownCount * pitch + navigation + upload.FeedbackOffset + upload.FeedbackHeight - 490)
        if SetCharacterBookLayoutExtra("Macros", requiredExtra)
            return slots
    }
    return 0
}

; Recompute the introduction and viewport from immutable design anchors.
; Normal text also requires measurement for the longer introduction.
ReflowPopulatedMacroBook()
{
    global CharacterPage, MacroItems, MacroBookControls, MacroBookRows
    global AccessibilityTextSize
    global MacroScrollOffset, MacroNameEdit, ButtonFaces
    if !IsObject(CharacterPage) || MacroBookControls.Length < 2
        return 0
    indices := GetInstalledMacroIndices()
    if !indices.Length
        return 0
    scale := GetCharacterBookScale()
    explanation := MacroBookControls[2]
    copyY := BookHeadingCopyY(MacroBookControls[1], 525, 355, 30, 80)
    copyHeight := Max(BookS(48), MeasureAccessibleWrappedText(
        explanation, explanation.Text, Max(1, BookS(355) - BookS(4))) + BookS(4))
    offset := Max(0, copyY + Ceil(copyHeight / scale) + 10 - 140)
    tabBottom := PositionOfficialCatalogTabs(CharacterPage, copyY, copyHeight)
    if tabBottom
        offset := Max(offset, PositionInstalledExtensionSearch(CharacterPage, tabBottom) - 140)
    statusH := 17, nameH := 22, actionH := 24, saveW := 49, pencilW := 21
    deleteW := 26, runW := 111, stopW := 112, folderW := 112, maxNameW := 104
    statusLaneW := 64, errorLaneW := 128
    measured := true
    shownCount := Min(indices.Length, MacroBookRows.Length)
    widths := []
    if measured
    {
        sample := MacroBookRows[1]
        ; Reserve status/error lines before they appear so polling and
        ; entering rename mode do not shift a row for ordinary state changes.
        for caption in ["(Ready)", "(Running)", "Application missing", "Script missing",
            "Process tracking unavailable", "Runtime missing", "Launch failed",
            "Could not stop", "Enter a name (1–100 characters).", "Could not save the extension name."]
            statusH := Max(statusH, Ceil((MeasureAccessibleWrappedText(
                sample.Status, caption, BookS(124)) + BookS(2)) / scale))
        save := MeasureAccessibleSingleLineText(sample.Rename, "Save")
        pencil := MeasureAccessibleSingleLineText(sample.Rename, Chr(0x270E))
        saveW := Max(49, Ceil((save.Width + BookS(8)) / scale))
        pencilW := Max(21, Ceil((pencil.Width + BookS(8)) / scale))
        trash := MeasureAccessibleSingleLineText(sample.Remove, sample.Remove.Text)
        deleteW := Max(26, Ceil((trash.Width + BookS(8)) / scale))
        nameH := Max(nameH, Ceil((Max(save.Height, pencil.Height, trash.Height) + BookS(6)) / scale))
        folderExtent := MeasureAccessibleSingleLineText(sample.Folder, "Open Folder")
        folderW := Min(195, Max(112, Ceil((folderExtent.Width + BookS(8)) / scale)))
        runW := Floor((335 - folderW) / 2), stopW := 335 - folderW - runW
        if IsObject(MacroNameEdit)
        {
            editExtent := MeasureAccessibleSingleLineText(MacroNameEdit, "Ag")
            nameH := Max(nameH, Ceil((editExtent.Height + BookS(8)) / scale))
        }
        ; Reserve the measured Ready/Running lane for ordinary names, rather
        ; than permanently giving long-error space to every row.
        for caption in ["(Ready)", "(Running)"]
        {
            extent := MeasureAccessibleSingleLineText(sample.Status, caption)
            statusLaneW := Max(statusLaneW, Ceil((extent.Width + BookS(8)) / scale))
        }
        errorLaneW := Max(128, statusLaneW)
        maxNameW := 329 - 22 - Max(saveW, pencilW) - deleteW - statusLaneW
        if maxNameW < 32
            measured := false
        maxNameW := Max(32, maxNameW)
        collection := MeasureMacroNameCollection(sample.Name, MacroItems, maxNameW)
        nameH := Max(nameH, collection.Height)
        for position, row in MacroBookRows
        {
            if position > shownCount
                break
            for index, button in [row.Run, row.Stop, row.Folder]
            {
                extent := MeasureAccessibleSingleLineText(button, button.Text)
                actionWidth := index = 1 ? runW : index = 2 ? stopW : folderW
                if extent.Width + BookS(8) > BookS(actionWidth)
                    measured := false
                actionH := Max(actionH, Ceil((extent.Height + BookS(6)) / scale))
            }
            openExtent := MeasureAccessibleSingleLineText(row.Run, "Open")
            if openExtent.Width + BookS(8) > BookS(runW)
                measured := false
            actionH := Max(actionH, Ceil((openExtent.Height + BookS(6)) / scale))
        }
    }
    headerH := Max(nameH, statusH + 2)
    pitch := Max(70, headerH + 7 + actionH + 12)
    upload := GetMacroUploadMetrics()
    slots := (measured || AccessibilityTextSize = "Normal") ? FitMacroViewport(offset, pitch, upload, indices.Length) : 0
    if !slots
    {
        ; Keep the existing compact action-row fallback without clipping
        ; the longer introduction. Reduce visible slots before dropping copy.
        measured := false
        actionH := 24, saveW := 49, pencilW := 21
        maxNameW := Max(32, 329 - 22 - Max(saveW, pencilW) - deleteW - statusLaneW)
        collection := MeasureMacroNameCollection(sample.Name, MacroItems, maxNameW)
        nameH := Max(nameH, collection.Height)
        headerH := Max(nameH, statusH + 2)
        pitch := Max(70, headerH + 7 + actionH + 12)
        if !upload.HasUpdate
        {
            upload.UploadHeight := 29, upload.FeedbackHeight := 30, upload.FeedbackOffset := 36
        }
        slots := FitMacroViewport(offset, pitch, upload, indices.Length)
        if !slots
        {
            SetCharacterBookLayoutExtra("Macros", 0)
            slots := 1
        }
    }
    CharacterPage.MacroVisibleSlots := slots
    pagePlan := GetMacroPagePlan(indices.Length, slots, MacroScrollOffset)
    MacroScrollOffset := pagePlan.Offset
    Loop pagePlan.Count
    {
        position := A_Index
        metrics := collection.Items[indices[MacroScrollOffset + position]]
        widths.Push(metrics.Width)
    }
    CharacterPage.MacroUploadMetrics := upload
    CharacterPage.MacroRowsMeasured := measured
    CharacterPage.MacroRowPitch := pitch
    CharacterPage.MacroViewportHeight := slots * pitch - 12
    MoveMacroTextIfChanged(explanation, BookS(525), BookS(copyY),
        BookS(355), copyHeight)
    for position, row in MacroBookRows
    {
        targetY := 140 + (position - 1) * pitch + offset
        nameY := targetY
        actionY := nameY + headerH + 7
        if row.Y != nameY || !row.HasOwnProp("Measured") || row.Measured != measured
            row.NameScale := 0
        row.Y := nameY
        row.Measured := measured
        row.NameHeight := nameH
        row.StatusHeight := headerH - 2
        row.SaveWidth := saveW
        row.PencilWidth := pencilW
        row.RemoveWidth := deleteW
        row.MaxNameWidth := maxNameW
        row.ErrorNameWidth := Max(32, 329 - 22 - Max(saveW, pencilW) - deleteW - errorLaneW)
        row.PreferredNameWidth := position <= widths.Length ? widths[position] : Min(70, maxNameW)
        if ButtonFaces.Has(row.Name.Hwnd)
        {
            face := ButtonFaces[row.Name.Hwnd]
            ; Never wrap or shrink extension titles, including at larger
            ; interface text sizes. The full name remains on the control.
            face.AccessibleWrappedName := false
            if face.HasOwnProp("AccessibleNameText")
                face.DeleteProp("AccessibleNameText")
        }
        for button in [row.Rename, row.Remove, row.Run, row.Stop, row.Folder]
            if ButtonFaces.Has(button.Hwnd)
                ButtonFaces[button.Hwnd].NoAccessibleDownfit := measured
        LayoutMacroRowStatus(row, row.HasOwnProp("Editing") && row.Editing)
        MoveMacroStyledIfChanged(row.Tick, 525, nameY + 2, 18, 18)
        MoveMacroStyledIfChanged(row.Name, 551, nameY, row.NameWidth, nameH)
        MoveMacroStyledIfChanged(row.Run, 525, actionY, runW, actionH)
        MoveMacroStyledIfChanged(row.Stop, 535 + runW, actionY, stopW, actionH)
        MoveMacroStyledIfChanged(row.Folder, 545 + runW + stopW, actionY, folderW, actionH)
    }
    CharacterPage.MacroViewportOffset := offset
    return offset
}

; The empty Macro Book shares the approved fixed parchment with Characters.
; Measure its complete copy and move the notice and Upload as a single stack.
; Populated rows have a separate pagination/rename layout and stay untouched.
ReflowEmptyMacroBook()
{
    global CharacterPage, MacroItems, MacroBookControls
    global MacroEmptyNotice, AccessibilityTextSize
    if !IsObject(CharacterPage) || MacroBookControls.Length < 2
        return 188
    upload := GetMacroUploadMetrics()
    CharacterPage.MacroUploadMetrics := upload
    explanation := MacroBookControls[2]
    copyY := BookHeadingCopyY(MacroBookControls[1], 525, 355, 30, 80)
    CharacterPage.MacroVisibleSlots := 4
    CharacterPage.MacroViewportOffset := 0
    CharacterPage.MacroRowPitch := 70
    CharacterPage.MacroViewportHeight := 268
    scale := GetCharacterBookScale()
    copyHeight := Max(BookS(48), MeasureAccessibleWrappedText(
        explanation, explanation.Text, Max(1, BookS(355) - BookS(4)))
        + BookS(4))
    emptyHeight := Max(BookS(28), MeasureAccessibleWrappedText(
        MacroEmptyNotice, MacroEmptyNotice.Text,
        Max(1, BookS(355) - BookS(4))) + BookS(4))
    copyHeightLogical := Ceil(copyHeight / scale)
    emptyHeightLogical := Ceil(emptyHeight / scale)
    noticeY := Max(150, copyY + copyHeightLogical + 15)
    tabBottom := PositionOfficialCatalogTabs(CharacterPage, copyY, copyHeight)
    if tabBottom
        noticeY := Max(noticeY, PositionInstalledExtensionSearch(CharacterPage, tabBottom))
    uploadY := Max(188, noticeY + emptyHeightLogical + 10)
    ; Reserve room for existing upload-progress copy below Upload, even
    ; when this particular refresh has no visible error.
    if !SetCharacterBookLayoutExtra("Macros", Max(0, uploadY + upload.FeedbackOffset + upload.FeedbackHeight - 490))
    {
        SetCharacterBookLayoutExtra("Macros", 0)
        CharacterPage.MacroUploadMetrics := {UploadWidth: upload.UploadWidth, UploadHeight: 29,
            FeedbackHeight: 30, FeedbackOffset: 36, NavigationHeight: upload.NavigationHeight}
        ; Keep the measured introduction even if artwork cannot grow.
    }
    MoveMacroTextIfChanged(explanation, BookS(525), BookS(copyY),
        BookS(355), copyHeight)
    MoveMacroTextIfChanged(MacroEmptyNotice, BookS(525), BookS(noticeY),
        BookS(355), BookS(emptyHeightLogical))
    return uploadY
}

RefreshMacroBookRows()
{
    global MacroList, MacroItems, MacroBookRows, MacroScrollOffset, MacroImport
    global MacroEmptyNotice, MacroStatus, MacroRoot
    global MacroImportButton, CharacterPage, InterfaceUpdating, MacroNameEdit
    global LaunchSettingsHeading, ButtonFaces, LauncherMorrowindFont, AccessibilityTextSize
    if !IsObject(MacroList) || !MacroBookRows.Length
        return
    shown := !LaunchSettingsHeading.Visible
    ; The visible editor owns the right column while macro process polling
    ; continues. Its geometry must not be replaced by a hidden macro stack.
    if !shown
        return
    if CharacterPage.HasOwnProp("ExtensionBrowseActive") && CharacterPage.ExtensionBrowseActive
    {
        RefreshOfficialCatalogView()
        return
    }
    indices := GetInstalledMacroIndices()
    count := indices.Length
    selectedIndex := MacroList.GetNext()
    busy := IsObject(MacroImport)
    if CharacterPage.HasOwnProp("InstalledExtensionSearch")
        CharacterPage.InstalledExtensionSearch.Enabled := !IsObject(MacroNameEdit.EditingItem)
    populatedOffset := count ? ReflowPopulatedMacroBook() : 0
    slots := count ? GetMacroVisibleSlots() : MacroBookRows.Length
    plan := GetMacroPagePlan(count, slots, MacroScrollOffset)
    MacroScrollOffset := plan.Offset
    rowPitch := count ? CharacterPage.MacroRowPitch : 70
    editVisible := false
    MacroList.Visible := false
    for position, itemRow in MacroBookRows
    {
        ordinal := MacroScrollOffset + position
        visible := shown && position <= plan.Count && ordinal <= count
        index := visible ? indices[ordinal] : 0
        itemRow.Item := visible ? MacroItems[index] : 0
        if ButtonFaces.Has(itemRow.Run.Hwnd)
            ButtonFaces[itemRow.Run.Hwnd].DeferredIdentity := itemRow.Item
        for control in [itemRow.Tick, itemRow.Status, itemRow.Rename,
            itemRow.Run, itemRow.Stop, itemRow.Folder, itemRow.Remove]
            if control.Visible != visible
                control.Visible := visible
        if !visible
        {
            if itemRow.Name.Visible
                itemRow.Name.Visible := false
            continue
        }
        item := MacroItems[index]
        editing := IsObject(MacroNameEdit.EditingItem) && MacroNameEdit.EditingItem = item
        editVisible := editVisible || editing
        selected := index = selectedIndex
        if ButtonFaces[itemRow.Tick.Hwnd].Checked != selected
            SetBookTick(itemRow.Tick, selected)
        state := editing && MacroNameEdit.ErrorText != ""
            ? {Text: MacroNameEdit.ErrorText, Error: true} : MacroItemDisplayState(item)
        displayState := state.Error ? state.Text : "(" state.Text ")"
        if itemRow.Status.Text != displayState
            itemRow.Status.Text := displayState
        if itemRow.StatusError != state.Error
        {
            ; Only the ink changes: preserve the measured scaled font.
            SetAccessibleTextFont(itemRow.Status, state.Error ? "cB22222" : "c241408")
            itemRow.StatusError := state.Error
        }
        RefreshMacroNameRow(itemRow, item.Name, editing)
        running := MacroProcessRunning(item)
        missing := !ValidMacroApplication(item)
            || (item.Kind != "App" && !ValidMacroEntry(item.Folder, item.Entry))
        panelLink := running ? NativeMacroPanelLink(item) : 0
        runCaption := IsObject(panelLink) ? "Open" : "Run"
        if itemRow.Run.Text != runCaption
            SetPaintedLabelText(itemRow.Run, runCaption)
        recoveryBlocked := OfficialExtensionRecoveryBlocked(item.Folder)
        canRun := !missing && (!MacroProcessMayBeLive(item) || IsObject(panelLink)) && !busy && !recoveryBlocked
            && !(item.HasOwnProp("Launching") && item.Launching)
        canStop := !!running
        canRemove := !MacroProcessMayBeLive(item) && !busy && !recoveryBlocked
            && !(item.HasOwnProp("Launching") && item.Launching)
        if itemRow.Rename.Enabled != (!busy && !recoveryBlocked)
            itemRow.Rename.Enabled := !busy && !recoveryBlocked
        canFolder := !busy && MacroOpenFolderPath(item, MacroRoot) != ""
        if itemRow.Run.Enabled != canRun
            itemRow.Run.Enabled := canRun
        if itemRow.Stop.Enabled != canStop
            itemRow.Stop.Enabled := canStop
        if itemRow.Remove.Enabled != canRemove
            itemRow.Remove.Enabled := canRemove
        if itemRow.Folder.Enabled != canFolder
            itemRow.Folder.Enabled := canFolder
    }
    if MacroNameEdit.Visible != editVisible
        MacroNameEdit.Visible := editVisible
    emptyText := MacroItems.Length ? "No extensions found." : "No extensions were found."
    if MacroEmptyNotice.Text != emptyText
        MacroEmptyNotice.Text := emptyText
    MacroEmptyNotice.Visible := shown && count = 0
    ; Keep empty-state content close to the introduction, then follow
    ; paginated rows. Keep navigation and Upload stationary across pages.
    visibleCount := Min(count, slots)
    emptyUploadY := count = 0 ? ReflowEmptyMacroBook() : 188
    desiredUploadY := count = 0 ? emptyUploadY
        : 144 + visibleCount * rowPitch + populatedOffset
    upload := CharacterPage.MacroUploadMetrics
    if PositionMacroBookNavigation(CharacterPage, plan, desiredUploadY, upload.NavigationHeight)
        desiredUploadY += upload.NavigationHeight + 8
    MacroImportButton.GetPos(, &oldUploadY, &oldUploadWidth, &oldUploadHeight)
    if ButtonFaces.Has(MacroImportButton.Hwnd)
        ButtonFaces[MacroImportButton.Hwnd].NoAccessibleDownfit := AccessibilityTextSize != "Normal"
    if oldUploadY != BookS(desiredUploadY) || oldUploadWidth != BookS(upload.UploadWidth)
        || oldUploadHeight != BookS(upload.UploadHeight)
    {
        ; Move the themed hit target and painted face together. Hide while
        ; relocating to avoid leaving stale button artwork on parchment.
        wasVisible := MacroImportButton.Visible
        if wasVisible
            MacroImportButton.Visible := false
        MoveStyledButton(MacroImportButton, 525, desiredUploadY, upload.UploadWidth, upload.UploadHeight)
        if wasVisible
        {
            MacroImportButton.Visible := true
            if !InterfaceUpdating
                DllCall("RedrawWindow", "Ptr", CharacterPage.Hwnd,
                    "Ptr", 0, "Ptr", 0, "UInt", 0x385)
        }
    }
    if CharacterPage.HasOwnProp("MacroUpdateButton")
    {
        updateButton := CharacterPage.MacroUpdateButton
        if upload.HasOwnProp("HasUpdate") && upload.HasUpdate
        {
            x := upload.StackUpdate ? 525 : 525 + upload.UploadWidth + 10
            y := upload.StackUpdate ? desiredUploadY + upload.UploadHeight + 7 : desiredUploadY
            MoveMacroStyledIfChanged(updateButton, x, y, upload.UpdateWidth, upload.UpdateHeight)
            if !updateButton.Visible
                updateButton.Visible := true
            if updateButton.Enabled = busy
                updateButton.Enabled := !busy
        }
        else if updateButton.Visible
            updateButton.Visible := false
    }
    ; Follow Upload when its stack changes, but do not move/repaint this
    ; native HWND every one-second macro process polling refresh.
    MoveMacroTextIfChanged(MacroStatus, BookS(525), BookS(desiredUploadY + upload.FeedbackOffset),
        BookS(355), BookS(upload.FeedbackHeight))
    ; Only import failures/progress use the message area below Upload.
    ; Regular Ready/Running/Missing appears beside each macro's name.
    feedback := MacroStatus.Text
    showFeedback := busy || RegExMatch(feedback,
        "i)^(Import failed:|The script could not be imported)")
    if MacroStatus.Visible != (shown && showFeedback)
        MacroStatus.Visible := shown && showFeedback
}

FilterInstalledMacroIndices(items, query)
{
    matches := [], words := StrSplit(Trim(RegExReplace(StrLower(query), "\s+", " ")), " ")
    for index, item in items
    {
        haystack := StrLower(item.Name " " (item.HasOwnProp("Description") ? item.Description : ""))
        matched := true
        for word in words
            if word != "" && !InStr(haystack, word)
            {
                matched := false
                break
            }
        if matched
            matches.Push(index)
    }
    return matches
}

GetInstalledMacroIndices()
{
    global CharacterPage, MacroItems
    query := IsObject(CharacterPage) && CharacterPage.HasOwnProp("InstalledExtensionSearch")
        ? CharacterPage.InstalledExtensionSearch.Value : ""
    return FilterInstalledMacroIndices(MacroItems, query)
}

FindInstalledMacroIndex(item)
{
    global MacroItems
    if IsObject(item)
        for index, candidate in MacroItems
            if candidate = item
                return index
    return 0
}

MacroBookRowIndex(position)
{
    global CharacterPage, MacroBookRows, MacroItems, LaunchSettingsHeading
    if !IsObject(CharacterPage) || LaunchSettingsHeading.Visible
        || (CharacterPage.HasOwnProp("ExtensionBrowseActive") && CharacterPage.ExtensionBrowseActive)
        || position < 1 || position > MacroBookRows.Length
        return 0
    row := MacroBookRows[position]
    if !row.HasOwnProp("Item") || !IsObject(row.Item) || !row.Tick.Visible
        return 0
    index := FindInstalledMacroIndex(row.Item)
    for candidate in GetInstalledMacroIndices()
        if candidate = index
            return index
    return 0
}

SelectMacroBookRow(position, *)
{
    global MacroList
    index := MacroBookRowIndex(position)
    if !index
        return false
    MacroList.Modify(index, "Select Focus")
    RefreshMacroButtons()
    return true
}

LayoutMacroRowStatus(row, editing)
{
    width := editing ? row.SaveWidth : row.PencilWidth
    caption := row.Status.Text
    ; A real diagnostic can borrow the reserved error lane. Ordinary
    ; Ready/Running transitions keep the same single-line name width.
    diagnostic := caption != "" && caption != "(Ready)" && caption != "(Running)"
    row.NameWidth := diagnostic ? Min(row.PreferredNameWidth, row.ErrorNameWidth) : row.PreferredNameWidth
    MoveMacroStyledIfChanged(row.Name, 551, row.Y, row.NameWidth, row.NameHeight)
    x := 557 + row.NameWidth
    available := Max(1, 880 - x - 16 - width - row.RemoveWidth)
    ; Long errors retain their existing measured wrapping lane.
    scale := GetCharacterBookScale()
    extent := caption = "" ? 0 : MeasureAccessibleSingleLineText(row.Status, caption).Width
    statusW := Min(available, Max(24, Ceil((extent + BookS(4)) / scale)))
    MoveMacroTextIfChanged(row.Status, BookS(x), BookS(row.Y + 2),
        BookS(statusW), BookS(row.StatusHeight))
    MoveMacroStyledIfChanged(row.Rename, x + statusW + 8, row.Y, width, row.NameHeight)
    MoveMacroStyledIfChanged(row.Remove, x + statusW + 16 + width, row.Y, row.RemoveWidth, row.NameHeight)
}

RefreshMacroNameRow(row, name, editing)
{
    global MacroNameEdit
    scale := GetCharacterBookScale()
    if !(row.Name.Text == name) || row.NameScale != scale
    {
        row.NameScale := scale
        ; WM_SETREDRAW must only be used on a visible control.
        if !(row.Name.Text == name)
        {
            if row.Name.Visible
                SetPaintedLabelText(row.Name, name)
            else
                row.Name.Text := name
        }
    }
    LayoutMacroRowStatus(row, editing)
    x := 557 + row.NameWidth
    if editing
    {
        MacroNameEdit.GetPos(, &fieldY, &fieldWidth, &fieldHeight)
        if fieldY != BookS(row.Y) || fieldWidth != BookS(x - 557)
            || fieldHeight != BookS(row.NameHeight)
            MacroNameEdit.Move(BookS(551), BookS(row.Y), BookS(x - 557), BookS(row.NameHeight))
    }
    caption := editing ? "Save" : Chr(0x270E)
    if row.Rename.Text != caption
        SetPaintedLabelText(row.Rename, caption)
    row.Editing := editing
    if row.Name.Visible = editing
        row.Name.Visible := !editing
}

EditMacroBookRow(position, *)
{
    global MacroPage, MacroScrollOffset, MacroItems, MacroNameEdit, MacroImport
    if IsObject(MacroImport)
        return
    index := MacroBookRowIndex(position)
    if !index
        return
    item := MacroItems[index]
    if OfficialExtensionRecoveryBlocked(item.Folder)
        return
    if IsObject(MacroNameEdit.EditingItem) && MacroNameEdit.EditingItem = item
    {
        SaveMacroName()
        return
    }
    BeginInterfaceUpdate(MacroPage)
    try
    {
        MacroNameEdit.EditingItem := item
        MacroNameEdit.ErrorText := ""
        MacroNameEdit.Value := item.Name
        SelectMacroBookRow(position)
    }
    finally EndInterfaceUpdate()
    FocusBookInlineEdit(MacroNameEdit)
}

SaveMacroName()
{
    previousCritical := Critical("On")
    try
        CommitMacroName()
    finally Critical(previousCritical)
}

CommitMacroName()
{
    global MacroPage, MacroList, MacroItems, MacroNameEdit
    item := MacroNameEdit.EditingItem
    if !IsObject(item)
        return
    index := 0
    for row, candidate in MacroItems
        if candidate = item
        {
            index := row
            break
        }
    if !index
        return FinishMacroNameEdit()

    name := Trim(MacroNameEdit.Value)
    if name = "" || StrLen(name) > 100
    {
        MacroNameEdit.ErrorText := "Enter a name (1–100 characters)."
        RefreshMacroButtons()
        MacroNameEdit.Focus()
        return
    }
    if name == item.Name
        return FinishMacroNameEdit()
    metadata := item.Folder "\.tes3np-package.ini"
    try
    {
        BeginInterfaceUpdate(MacroPage, "Saving extension name...", false, 0, true)
        try
        {
            if !FileExist(metadata)
                throw Error("Macro package metadata is missing.")
            ; The INI reader strips the outer quotes, preserving quotes in the name.
            IniWrite(Chr(34) name Chr(34), metadata, "Macro", "Name")
        }
        catch
        {
            MacroNameEdit.ErrorText := "Could not save the extension name."
            RefreshMacroButtons()
            MacroNameEdit.Focus()
            return
        }
        item.Name := name
        MacroList.Modify(index, , name)
        FinishMacroNameEdit()
    }
    finally EndInterfaceUpdate()
}

FinishMacroNameEdit()
{
    global MacroPage, MacroNameEdit
    BeginInterfaceUpdate(MacroPage)
    try
    {
        MacroNameEdit.EditingItem := 0
        MacroNameEdit.ErrorText := ""
        RefreshMacroButtons()
    }
    finally EndInterfaceUpdate()
}

MacroNameEditorFocused()
{
    global MacroPage, MacroNameEdit
    return IsObject(MacroNameEdit) && IsObject(MacroNameEdit.EditingItem)
        && IsObject(MacroPage) && MacroNameEdit.Visible && WinActive("ahk_id " MacroPage.Hwnd)
        && MacroNameEdit.Focused
}

; Restrict macro editing shortcuts to the focused name field.
#HotIf MacroNameEditorFocused()
Enter::SaveMacroName()
NumpadEnter::SaveMacroName()
Escape::FinishMacroNameEdit()
#HotIf

; Row actions update the existing ListView selection before delegating to
; the tested macro execution, stop and removal callbacks.
RunMacroBookRow(position, *)
{
    if SelectMacroBookRow(position)
        RunSelectedMacro()
}

StopMacroBookRow(position, *)
{
    if SelectMacroBookRow(position)
        StopSelectedMacro()
}

RemoveMacroBookRow(position, *)
{
    if SelectMacroBookRow(position)
        RemoveSelectedMacro()
}

; Open only the selected installed package directory or linked application's
; containing directory, never its entry point. Revalidate at the moment of use.
MacroOpenFolderPath(item, root)
{
    if item.Kind = "App"
    {
        if !ValidMacroApplication(item)
            return ""
        SplitPath(item.Target, , &folder)
        if RegExMatch(folder, "i)^[a-z]:$")
            folder .= "\"
    }
    else
    {
        folder := item.Folder
        SplitPath(folder, &leaf, &parent)
        if parent != root || leaf = "" || IsMacroImportFolderName(leaf)
            || !IsPlainLauncherFolder(root)
            return ""
        metadata := folder "\.tes3np-package.ini"
        attributes := FileExist(metadata)
        if attributes = "" || InStr(attributes, "L") || InStr(attributes, "D")
            return ""
    }
    if folder = "" || RegExMatch(folder, '["\r\n]') || !IsPlainLauncherFolder(folder)
        return ""
    return folder
}

OpenMacroFolderRow(position, *)
{
    global MacroItems, MacroList, MacroRoot
    if !SelectMacroBookRow(position)
        return
    row := MacroList.GetNext()
    if !row || row > MacroItems.Length
        return
    try
    {
        folder := MacroOpenFolderPath(MacroItems[row], MacroRoot)
        if folder = ""
            throw Error("Extension folder unavailable.")
        Run('"' A_WinDir '\explorer.exe" "' folder '\."')
    }
    catch
        MsgBox("Could not open the extension folder.", "Extensions", "Icon!")
}

; The offset is the first item of a non-overlapping page, never a sliding
; last viewport. Reuse the same fixed-capacity planner as Manage Characters.
GetMacroPagePlan(count, slots, offset)
{
    pages := PlanFixedBookPages(count, slots)
    pageNumber := Max(1, Min(pages.Length, Floor(Max(0, offset) / Max(1, slots)) + 1))
    current := pages[pageNumber]
    return {Number: pageNumber, Total: pages.Length, Offset: current.First - 1, Count: current.Count}
}

PositionMacroBookNavigation(page, plan, y, height)
{
    if !page.HasOwnProp("MacroPreviousPage")
        return false
    showNav := plan.Total > 1
    if showNav
    {
        MoveMacroStyledIfChanged(page.MacroPreviousPage, 525, y, 105, height)
        MoveMacroStyledIfChanged(page.MacroNextPage, 775, y, 105, height)
        MoveMacroTextIfChanged(page.MacroPageLabel, BookS(632), BookS(y), BookS(141), BookS(height))
        caption := "Page " plan.Number " of " plan.Total
        if page.MacroPageLabel.Text != caption
            page.MacroPageLabel.Text := caption
        if page.MacroPreviousPage.Enabled != (plan.Number > 1)
            page.MacroPreviousPage.Enabled := plan.Number > 1
        if page.MacroNextPage.Enabled != (plan.Number < plan.Total)
            page.MacroNextPage.Enabled := plan.Number < plan.Total
    }
    for control in [page.MacroPreviousPage, page.MacroPageLabel, page.MacroNextPage]
        if control.Visible != showNav
            control.Visible := showNav
    return showNav
}

ChangeMacroBookPage(delta, *)
{
    global MacroScrollOffset, MacroItems, MacroBookRows, LaunchSettingsHeading, MacroNameEdit, CharacterPage
    if !IsObject(MacroBookRows) || !MacroBookRows.Length || LaunchSettingsHeading.Visible
        || IsObject(MacroNameEdit.EditingItem)
        || (CharacterPage.HasOwnProp("ExtensionBrowseActive") && CharacterPage.ExtensionBrowseActive)
        return
    slots := GetMacroVisibleSlots()
    plan := GetMacroPagePlan(GetInstalledMacroIndices().Length, slots, MacroScrollOffset)
    nextPage := Max(1, Min(plan.Total, plan.Number + delta))
    if nextPage = plan.Number
        return
    MacroScrollOffset := (nextPage - 1) * slots
    RefreshMacroButtons()
}

CloseMacroPage(*)
{
    CloseOfficialCatalog()
    SetTimer(RefreshMacroProcesses, 0)
}


LoadMacroPackages()
{
    global MacroRoot, MacroItems, MacroList, MacroScrollOffset, DetachedMacroProcesses
    MacroScrollOffset := 0
    DirCreate(MacroRoot)
    RecoverOfficialExtensionUpdates()
    ; Preserve complete process ownership, including uncertain states and
    ; in-flight launch references, across character book rebuilds.
    PollMacroSessionLinks()
    tracked := Map()
    tracked.CaseSense := "Off"
    for folder, item in DetachedMacroProcesses
        if MacroProcessMayBeLive(item) || (item.HasOwnProp("Launching") && item.Launching)
            tracked[folder] := item
        else
            MacroReleaseExitedHandle(item)
    for item in MacroItems
        if MacroProcessMayBeLive(item) || (item.HasOwnProp("Launching") && item.Launching)
            tracked[item.Folder] := item
        else
            MacroReleaseExitedHandle(item)
    MacroItems := []
    MacroList.Delete()
    Loop Files MacroRoot "\*", "D"
    {
        if IsMacroImportFolderName(A_LoopFileName) || InStr(A_LoopFileAttrib, "L")
            continue
        folder := A_LoopFileFullPath
        metadata := folder "\.tes3np-package.ini"
        if !FileExist(metadata)
            continue
        kind := IniRead(metadata, "Macro", "Kind", "Macro")
        entry := IniRead(metadata, "Macro", "Entry", "")
        target := kind = "App" ? IniRead(metadata, "Macro", "Target", "") : ""
        if kind != "App" && kind != "Macro"
            continue
        name := IniRead(metadata, "Macro", "Name", "Macro")
        description := IniRead(metadata, "Macro", "Description", "")
        if tracked.Has(folder)
        {
            item := tracked.Delete(folder)
            ; A live record retains the identity of what was dispatched.
            ; The refreshed package metadata is adopted on the next idle rebuild.
        }
        else
            item := {Folder: folder, Entry: entry, Name: name, Description: description,
                Kind: kind, Target: target, ProcessHandle: 0}
        item.Official := ReadOfficialPackageIdentity(folder)
        if kind = "Macro" && !MacroProcessMayBeLive(item)
            && !(item.HasOwnProp("Launching") && item.Launching)
            RecoverExtensionDataImports(folder)
        MacroItems.Push(item)
        RefreshMacroSourceChange(item, true)
        MacroList.Add(, name, kind = "App" && !ValidMacroApplication(item) ? "Missing"
            : MacroItemDisplayState(item).Text, MacroTypeLabel(item))
    }
    DetachedMacroProcesses := tracked
    ; Make the first installed tool immediately available for Run.
    if MacroItems.Length
        MacroList.Modify(1, "Select Focus")
    RefreshMacroButtons()
}

MacroTypeLabel(item)
{
    return item.Kind = "App" ? "App" : "Macro"
}

ValidMacroApplication(item)
{
    if item.Kind != "App"
        return true
    if item.Target = "" || !RegExMatch(item.Target, "i)\.exe$")
        return false
    attributes := FileExist(item.Target)
    return attributes != "" && !InStr(attributes, "D")
}

ValidMacroEntry(folder, entry)
{
    if entry = "" || !RegExMatch(entry, "i)\.ahk$") || RegExMatch(entry, "[:\r\n]") || SubStr(entry, 1, 1) = "\" || SubStr(entry, 1, 1) = "/"
        return false
    for part in StrSplit(StrReplace(entry, "/", "\"), "\")
        if part = ".."
            return false
    attributes := FileExist(folder "\" entry)
    return attributes != "" && !InStr(attributes, "D")
}

MacroSourceSnapshot(folder)
{
    if !IsPlainLauncherFolder(folder)
        return 0
    try
    {
        records := [], total := 0, visited := 0
        if !CollectMacroSourceSnapshot(folder, "", records, &total, &visited, 0)
            return 0
        copy := ""
        for record in records
            copy .= record Chr(10)
        return {Text: "tes3np-source-v1" Chr(10) Sort(copy, "C")}
    }
    catch
        return 0
}

CollectMacroSourceSnapshot(folder, relative, records, &total, &visited, depth)
{
    if depth > 16
        return false
    directory := relative = "" ? folder : folder "\" relative
    Loop Files directory "\*", "FD"
    {
        visited += 1
        if visited > 4000
            return false
        if InStr(A_LoopFileAttrib, "L")
            continue
        if !depth && IsExtensionDataLeaf(A_LoopFileName)
            continue
        name := relative = "" ? A_LoopFileName : relative "\" A_LoopFileName
        if InStr(A_LoopFileAttrib, "D")
        {
            if !CollectMacroSourceSnapshot(folder, name, records, &total, &visited, depth + 1)
                return false
            continue
        }
        if !RegExMatch(name, "i)\.ahk$") && !RegExMatch(name, "i)^(macro|panel|body|(?:panel|body)-[a-z][a-z0-9_]{0,15})\.ini$")
            continue
        total += A_LoopFileSize
        if records.Length >= 500 || total > 26214400
            return false
        digest := SHA256File(A_LoopFileFullPath)
        if !RegExMatch(digest, "^[0-9a-f]{64}$")
            return false
        records.Push(StrLower(name) "|" digest)
    }
    return true
}

SaveMacroSourceSnapshot(folder, snapshot)
{
    path := folder "\.tes3np-source-state.txt"
    temp := folder "\.tes3np-source-state.tmp"
    try
    {
        if !IsPlainLauncherFolder(folder)
            return false
        for candidate in [path, temp]
            if FileExist(candidate) && (InStr(FileExist(candidate), "L") || InStr(FileExist(candidate), "D"))
                return false
        if FileExist(temp)
            FileDelete(temp)
        FileAppend(snapshot.Text, temp, "UTF-8-RAW")
        FileMove(temp, path, true)
        return true
    }
    catch
        return false
}

RefreshMacroSourceChange(item, initialize := false)
{
    item.SourceChanged := false
    if item.Kind != "Macro"
        return
    snapshot := MacroSourceSnapshot(item.Folder)
    if !IsObject(snapshot)
        return
    path := item.Folder "\.tes3np-source-state.txt"
    try
    {
        if !FileExist(path)
        {
            if initialize && ValidMacroEntry(item.Folder, item.Entry)
                SaveMacroSourceSnapshot(item.Folder, snapshot)
            return
        }
        if InStr(FileExist(path), "L") || FileGetSize(path) > 262144
            return
        baseline := FileRead(path, "UTF-8")
        if SubStr(baseline, 1, 17) != "tes3np-source-v1" Chr(10)
            return
        item.SourceChanged := baseline != snapshot.Text
    }
}

HasMacroSourceChanges()
{
    global MacroItems
    for item in MacroItems
        if item.HasOwnProp("SourceChanged") && item.SourceChanged
            return true
    return false
}

RefreshMacroSourceChanges(force := false)
{
    global MacroItems, MacroImport
    static lastScan := 0, scanning := false
    if scanning || IsObject(MacroImport) || (!force && A_TickCount - lastScan < 3000)
        return
    scanning := true
    try
    {
        for item in MacroItems
            RefreshMacroSourceChange(item, true)
        lastScan := A_TickCount
    }
    finally scanning := false
}

UpdateInstalledMacros(*)
{
    global MacroPage, MacroItems, MacroList, MacroImport, MacroNameEdit
    if IsObject(MacroImport)
        return
    try
    {
        BeginInterfaceUpdate(MacroPage, "Checking extension changes...", false, 0, true)
        RefreshMacroSourceChanges(true)
    }
    finally EndInterfaceUpdate()
    updated := 0, blocked := 0
    for row, item in MacroItems
    {
        if !item.HasOwnProp("SourceChanged") || !item.SourceChanged
            continue
        if MacroProcessMayBeLive(item) || OfficialExtensionRecoveryBlocked(item.Folder)
            || (item.HasOwnProp("Launching") && item.Launching)
            || (IsObject(MacroNameEdit.EditingItem) && MacroNameEdit.EditingItem = item)
        {
            blocked += 1
            continue
        }
        try
        {
            manifest := item.Folder "\macro.ini"
            entry := IniRead(manifest, "Macro", "Entry", item.Entry)
            if !ValidMacroEntry(item.Folder, entry)
                throw Error("Invalid macro entry.")
            if IniRead(manifest, "Macro", "PanelProtocol", "") = "1"
                && !IsObject(ReadNativeMacroPanelSpec(item.Folder))
                throw Error("Invalid macro panel.")
            reviewStatus := CheckExtensionPathReview(item.Folder, item.Name, false, item.Folder, "Update")
            if !reviewStatus
            {
                blocked += 1
                continue
            }
            ; Never retain a loading cover across the interactive review above.
            try
            {
                BeginInterfaceUpdate(MacroPage, "Updating extension...", true, 0, true)
                ; Recheck the existing admission conditions after review/rendering.
                if IsObject(MacroImport) || !FindInstalledMacroIndex(item)
                    || MacroProcessMayBeLive(item) || OfficialExtensionRecoveryBlocked(item.Folder)
                    || (item.HasOwnProp("Launching") && item.Launching)
                    || (IsObject(MacroNameEdit.EditingItem) && MacroNameEdit.EditingItem = item)
                {
                    blocked += 1
                    continue
                }
                row := FindInstalledMacroIndex(item)
                snapshot := MacroSourceSnapshot(item.Folder)
                if !IsObject(snapshot)
                    throw Error("Source check failed.")
                metadata := item.Folder "\.tes3np-package.ini"
                if !FileExist(metadata) || InStr(FileExist(metadata), "L")
                    throw Error("Missing package metadata.")
                if entry != item.Entry
                    IniWrite(entry, metadata, "Macro", "Entry")
                if !SaveMacroSourceSnapshot(item.Folder, snapshot)
                {
                    if entry != item.Entry
                        IniWrite(item.Entry, metadata, "Macro", "Entry")
                    throw Error("Could not save source snapshot.")
                }
                MarkExtensionPathReviewed(item.Folder, reviewStatus)
                item.Entry := entry
                item.SourceChanged := false
                item.LastError := ""
                MacroList.Modify(row, , item.Name, "Ready", MacroTypeLabel(item))
                updated += 1
            }
            finally EndInterfaceUpdate()
        }
        catch
            blocked += 1
    }
    try
    {
        BeginInterfaceUpdate(MacroPage, "Refreshing extension list...", false, 0, true)
        RefreshMacroSourceChanges(true)
        RefreshMacroButtons()
    }
    finally EndInterfaceUpdate()
    if blocked
        MsgBox("Updated " updated " extension(s). " blocked " could not be updated. Stop running extensions, finish renaming, or correct invalid package files and try again.", "Update Extensions")
    QueueOfficialExtensionUpdates()
}

RefreshMacroButtons(*)
{
    global MacroList
    ; The selected macro and its row are driven by the existing invisible
    ; ListView, without restoring either crossed-out footer control.
    if !IsObject(MacroList)
        return
    RefreshMacroBookRows()
}

ImportMacroPackage(*)
{
    global MacroImport, MacroImportButton, MacroStatus, MacroRoot, CharacterPage
    if IsObject(MacroImport)
        return
    CharacterPage.Opt("+OwnDialogs")
    archive := FileSelect(1, , "Upload Extension",
        "AutoHotkey scripts, ZIPs and applications (*.ahk;*.zip;*.exe)")
    if archive = "" || IsObject(MacroImport)
        return
    MacroStatus.Text := ""
    RefreshMacroButtons()
    if RegExMatch(archive, "i)\.ahk$")
    {
        ImportMacroScript(archive)
        return
    }
    if RegExMatch(archive, "i)\.exe$")
    {
        ImportMacroApplication(archive)
        return
    }
    if !RegExMatch(archive, "i)\.zip$")
    {
        MsgBox("Choose an .ahk script, ZIP containing scripts, or installed .exe.", "Upload Extension")
        return
    }
    try
    {
        signature := FileOpen(archive, "r")
        try magic := signature.Length >= 4 ? signature.ReadUInt() : 0
        finally signature.Close()
    }
    catch
    {
        MsgBox("The archive could not be read. Check that it is available on this computer.", "Import Extension")
        return
    }
    if magic != 0x04034B50 && magic != 0x06054B50
    {
        MsgBox("This file is not a ZIP archive. Create a ZIP containing your .ahk script.", "Import Extension")
        return
    }
    staging := ""
    try
    {
        staging := MacroRoot "\import-" FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
        DirCreate(staging)
        helper := BundledWorkerPath("import-macro.ps1")
        if helper = ""
            throw Error("Bundled helper could not be verified. Restart TES3NP.")
        powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        worker := StartTrackedLauncherWorker(powershell,
            '"' powershell '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' helper '" -Archive "' archive '" -Destination "' staging '"', "", staging)
    }
    catch
    {
        if staging != "" && !ExtensionWriterPending(staging)
            DeleteLauncherStagingTree(staging)
        MsgBox("Could not start ZIP import. Windows PowerShell is required.", "Import Extension")
        return
    }
    MacroImport := worker
    worker.Folder := staging, worker.Archive := archive, worker.Started := A_TickCount
    SetTimer(CheckMacroImport, 200)
    try
    {
        MacroImportButton.Enabled := false
        MacroStatus.Text := "Extracting and checking extension package..."
        RefreshMacroButtons()
    }
}

; Obtain the original worker handle at dispatch, without a PID lookup or
; shell fallback. The caller supplies the complete existing command line.
StartLauncherOwnedProcess(executable, command, directory := "", hide := false)
{
    mutableCommand := Buffer(StrPut(command, "UTF-16") * 2, 0)
    StrPut(command, mutableCommand, "UTF-16")
    startup := Buffer(A_PtrSize = 8 ? 104 : 68, 0)
    NumPut("UInt", startup.Size, startup, 0)
    if hide
        ; STARTF_USESHOWWINDOW / SW_HIDE preserve hidden worker presentation.
        NumPut("UInt", 1, startup, A_PtrSize = 8 ? 60 : 44)
    info := Buffer(2 * A_PtrSize + 8, 0)
    job := {PID: 0, ProcessHandle: 0}
    if !DllCall("Kernel32\CreateProcessW", "Str", executable, "Ptr", mutableCommand.Ptr,
        "Ptr", 0, "Ptr", 0, "Int", false, "UInt", 0, "Ptr", 0,
        "Str", directory = "" ? A_WorkingDir : directory,
        "Ptr", startup.Ptr, "Ptr", info.Ptr, "Int")
        throw Error("Could not start launcher process.")
    job.ProcessHandle := NumGet(info, 0, "Ptr")
    job.PID := NumGet(info, 2 * A_PtrSize, "UInt")
    DllCall("CloseHandle", "Ptr", NumGet(info, A_PtrSize, "Ptr"))
    return job
}

StartTrackedLauncherWorker(executable, command, directory := "", folder := "")
{
    global TrackedLauncherWorkers, LauncherDataResetting, DataFile
    previous := Critical("On")
    lease := 0
    try
    {
        if LauncherDataResetting
            throw Error("Launcher data reset is in progress.")
        lease := TryLauncherSettingsLease(DataFile)
        if !lease
            throw Error("Launcher data is busy.")
        TrackedLauncherWorkers.Capacity := Max(TrackedLauncherWorkers.Capacity, TrackedLauncherWorkers.Count + 1)
        marker := folder = "" ? "" : PrepareExtensionWriterMarker(folder)
        try job := StartLauncherOwnedProcess(executable, command, directory, true)
        catch
        {
            if marker != "" && FileRead(marker, "UTF-8") = "tes3np-writer-v1|pending"
                try FileDelete(marker)
            throw
        }
        TrackedLauncherWorkers[job.ProcessHandle] := job
        if marker != ""
        {
            job.Folder := folder, job.WriterMarker := marker
            PublishExtensionWriterMarker(marker, job)
        }
        return job
    }
    finally
    {
        if lease
            DllCall("CloseHandle", "Ptr", lease)
        Critical(previous)
    }
}

StopMacroImportWorker(pending)
{
    global TrackedLauncherWorkers
    previous := Critical("On")
    try
    {
        handle := pending.ProcessHandle
        if !handle || !TrackedLauncherWorkers.Has(handle) || TrackedLauncherWorkers[handle] != pending
            return false
        state := GameProcessWaitState(handle)
        if state = "running"
            DllCall("TerminateProcess", "Ptr", handle, "UInt", 1)
        if DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 1000, "UInt") != 0
            return false
        if pending.HasOwnProp("WriterMarker")
        {
            ; A positively signaled original handle also resolves a failed
            ; identity publication in this same launcher session.
            try
            {
                if FileRead(pending.WriterMarker, "UTF-8") = "tes3np-writer-v1|pending"
                    FileDelete(pending.WriterMarker)
                else if ExtensionWriterPending(pending.Folder, true)
                    return false
            }
            catch
                return false
        }
        TrackedLauncherWorkers.Delete(handle)
        DllCall("CloseHandle", "Ptr", handle)
        pending.ProcessHandle := 0
        return true
    }
    finally Critical(previous)
}

CheckMacroImport()
{
    global MacroImport, MacroImportButton, MacroStatus
    if !IsObject(MacroImport)
        return
    pending := MacroImport
    timedOut := GameProcessWaitState(pending.ProcessHandle) != "exited"
        || (pending.HasOwnProp("StopPending") && pending.StopPending)
    if timedOut && A_TickCount - pending.Started < 120000
        return
    SetTimer(CheckMacroImport, 0)
    workerClosed := false
    try
    {
        workerClosed := StopMacroImportWorker(pending)
        if !workerClosed
        {
            pending.StopPending := true
            MacroStatus.Text := "Waiting for the ZIP extractor to close..."
            SetTimer(CheckMacroImport, 1000)
            return
        }
        if timedOut
            throw Error("ZIP extraction timed out after 120 seconds.")
        if !FileExist(pending.Folder "\.import-success") || FileExist(pending.Folder "\.import-error")
        {
            detail := FileExist(pending.Folder "\.import-error") ? SubStr(FileRead(pending.Folder "\.import-error", "UTF-8"), 1, 200) : "ZIP extraction helper did not complete. Check that scripts/import-macro.ps1 is present and PowerShell can run."
            throw Error(detail)
        }
        if pending.HasOwnProp("OfficialEntry")
            FinishOfficialPackageImport(pending)
        else
            FinishMacroImport(pending)
    }
    catch Error as err
    {
        if workerClosed
            CleanupMacroImportStage(pending)
        detail := SanitizeDiagnosticText(err.Message)
        if detail = ""
            detail := "The extension ZIP could not be imported."
        MacroStatus.Text := "Import failed: " detail
        MsgBox("The ZIP could not be imported.`n`n" detail, "Import Extension")
    }
    finally
    {
        if workerClosed
        {
            MacroImport := 0
            MacroImportButton.Enabled := true
            RefreshMacroButtons()
            ContinueOfficialExtensionUpdates()
        }
    }
}

FinishMacroImport(pending)
{
    global MacroRoot
    scripts := []
    Loop Files pending.Folder "\*.ahk", "R"
        scripts.Push(SubStr(A_LoopFileFullPath, StrLen(pending.Folder) + 2))
    if !scripts.Length
        throw Error("No AutoHotkey script")
    entry := "", manifest := pending.Folder "\macro.ini"
    if FileExist(manifest)
        entry := IniRead(manifest, "Macro", "Entry", "")
    if entry != "" && !ValidMacroEntry(pending.Folder, entry)
        throw Error("Invalid entry script")
    if entry = ""
        entry := scripts.Length = 1 ? scripts[1] : ChooseMacroScript(scripts)
    if entry = ""
    {
        DeleteLauncherStagingTree(pending.Folder)
        return
    }
    SplitPath(pending.Archive, , , , &defaultName)
    name := IniRead(manifest, "Macro", "Name", defaultName)
    description := IniRead(manifest, "Macro", "Description", "")
    name := SubStr(Trim(name), 1, 100)
    if name = ""
        name := "Macro"
    reviewStatus := CheckExtensionPathReview(pending.Folder, name, true)
    if !reviewStatus
    {
        DeleteLauncherStagingTree(pending.Folder)
        return
    }
    metadata := pending.Folder "\.tes3np-package.ini"
    IniWrite(name, metadata, "Macro", "Name")
    IniWrite(SubStr(description, 1, 500), metadata, "Macro", "Description")
    IniWrite(entry, metadata, "Macro", "Entry")
    if FileExist(pending.Folder "\.import-success")
        FileDelete(pending.Folder "\.import-success")
    ; Immutable unique install folders allow ZIPs with the same display name.
    destination := MacroRoot "\package-" FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
    DirMove(pending.Folder, destination)
    AddImportedMacro(destination, name, description, entry, "Macro", "", reviewStatus)
}

AddImportedMacro(folder, name, description, entry, kind := "Macro", target := "", reviewStatus := "")
{
    global MacroPage, MacroItems, MacroList, MacroScrollOffset
    try
    {
        try
        {
            BeginInterfaceUpdate(MacroPage, "Updating extension list...")
            row := MacroList.Add(, name, "Ready", kind = "App" ? "App" : "Macro")
            item := {Folder: folder, Entry: entry, Name: name, Description: description,
                Kind: kind, Target: target, ProcessHandle: 0}
            item.Official := ReadOfficialPackageIdentity(folder)
            MacroItems.Push(item)
            RefreshMacroSourceChange(item, true)
            if reviewStatus != "" && item.Kind = "Macro"
                MarkExtensionPathReviewed(folder, reviewStatus)
            MacroList.Modify(row, "Select Focus")
            indices := GetInstalledMacroIndices()
            for ordinal, index in indices
                if index = row
                {
                    MacroScrollOffset := ordinal - 1
                    break
                }
            RefreshMacroButtons()
        }
        finally EndInterfaceUpdate()
    }
    catch
    {
        try LoadMacroPackages()
        LogLauncherEvent("MACRO | Package saved. Installed macro list refresh needed recovery.")
    }
}

; An installed EXE is linked by path. Copying only its EXE would break apps
; with side-by-side resources and would make launcher removal destructive.
ImportMacroApplication(source)
{
    global MacroRoot
    if !ValidMacroApplication({Kind: "App", Target: source})
        return
    SplitPath(source, &filename, , , &name)
    name := SubStr(Trim(name), 1, 100)
    if name = ""
        name := filename
    staging := ""
    try
    {
        id := FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
        staging := MacroRoot "\import-" id
        folder := MacroRoot "\app-" id
        DirCreate(staging)
        manifest := staging "\.tes3np-package.ini"
        IniWrite(name, manifest, "Macro", "Name")
        IniWrite("App", manifest, "Macro", "Kind")
        IniWrite(filename, manifest, "Macro", "Entry")
        IniWrite(source, manifest, "Macro", "Target")
        IniWrite("Linked local application", manifest, "Macro", "Description")
        DirMove(staging, folder)
    }
    catch
    {
        if staging != ""
            DeleteLauncherStagingTree(staging)
        MsgBox("Could not register that application.", "Upload Extension")
        return
    }
    AddImportedMacro(folder, name, "Linked local application", filename, "App", source)
}

ChooseMacroScript(scripts)
{
    global MacroPage
    result := {Entry: ""}
    chooser := Gui("+Owner" MacroPage.Hwnd " -MinimizeBox -MaximizeBox", "Choose macro script")
    chooser.BackColor := "E2CEA2"
    SetAccessibleTextFont(chooser, "s10 c382314", LauncherThemeFont())
    chooser.Add("Text", "x20 y20 w460 h40", "This package has more than one script. Choose the main .ahk file to run.")
    list := chooser.Add("DropDownList", "x20 y70 w460 Choose1", scripts)
    button := chooser.Add("Button", "x260 y115 w100 h30 Default", "Import")
    cancel := chooser.Add("Button", "x380 y115 w100 h30", "Cancel")
    button.OnEvent("Click", AcceptMacroScript.Bind(chooser, list, scripts, result))
    cancel.OnEvent("Click", (*) => chooser.Hide())
    chooser.OnEvent("Close", (*) => chooser.Hide())
    chooser.OnEvent("Escape", (*) => chooser.Hide())
    MacroPage.Opt("+Disabled")
    try
    {
        chooserScale := GetOwnedMenuScale()
        ScaleOwnedMenuContent(chooser, chooserScale)
        chooser.Show("Hide w" Round(500 * chooserScale) " h" Round(165 * chooserScale))
        PositionOwnedMenuAtParent(chooser, MacroPage)
        PresentPreparedWindow(chooser)
        WinWaitClose("ahk_id " chooser.Hwnd)
    }
    finally
    {
        MacroPage.Opt("-Disabled")
        DestroyScaledMenu(chooser)
    }
    return result.Entry
}

AcceptMacroScript(chooser, list, scripts, result, *)
{
    result.Entry := scripts[list.Value]
    chooser.Hide()
}

LaunchLinkedMacroApplication(item, directory)
{
    global LauncherDataResetting, DataFile
    previous := Critical("On"), lease := 0
    try
    {
        if LauncherDataResetting || MacroProcessMayBeLive(item)
            throw Error("Application process state unavailable.")
        lease := TryLauncherSettingsLease(DataFile)
        if !lease
            throw Error("Launcher data is busy.")
        MacroReleaseExitedHandle(item)
        ; Preserve the Windows shell's app launch semantics, including UAC,
        ; but request its original process handle instead of reopening a PID.
        info := Buffer(A_PtrSize = 8 ? 112 : 60, 0)
        NumPut("UInt", info.Size, info, 0)
        NumPut("UInt", 0x140, info, 4) ; NOCLOSEPROCESS | NOASYNC
        target := item.Target
        NumPut("Ptr", StrPtr(target), info, A_PtrSize = 8 ? 24 : 16)
        NumPut("Ptr", StrPtr(directory), info, A_PtrSize = 8 ? 40 : 24)
        NumPut("Int", 1, info, A_PtrSize = 8 ? 48 : 28)
        if !DllCall("Shell32\ShellExecuteExW", "Ptr", info.Ptr, "Int")
            throw Error("Application launch failed.")
        item.ProcessHandle := NumGet(info, A_PtrSize = 8 ? 104 : 56, "Ptr")
        item.TrackingUncertain := !item.ProcessHandle
    }
    finally
    {
        if lease
            DllCall("CloseHandle", "Ptr", lease)
        Critical(previous)
    }
}

RunSelectedMacro(*)
{
    global MacroItems, MacroList, MacroImport
    static launching := false
    if launching
        return
    row := MacroList.GetNext()
    if !row || row > MacroItems.Length || IsObject(MacroImport)
        return
    macro := MacroItems[row]
    if OfficialExtensionRecoveryBlocked(macro.Folder)
        return
    if MacroProcessRunning(macro)
    {
        link := NativeMacroPanelLink(macro)
        if IsObject(link)
            OpenNativeMacroPanel(macro, link)
        return
    }
    if MacroProcessMayBeLive(macro)
        return
    if !ValidMacroApplication(macro)
        || (macro.Kind != "App" && !ValidMacroEntry(macro.Folder, macro.Entry))
    {
        RefreshMacroButtons()
        return
    }
    RefreshMacroSourceChange(macro)
    if macro.HasOwnProp("SourceChanged") && macro.SourceChanged
    {
        RefreshMacroButtons()
        MsgBox("This extension's installed source files changed. Use Update Extensions before running it.", "Update Extensions")
        return
    }
    if MsgBox("Run " macro.Name "? This tool executes code on your computer. Only run files you trust.", "Run Extension", 0x124) != "Yes"
        return
    if IsObject(MacroImport) || OfficialExtensionRecoveryBlocked(macro.Folder)
        || !FindInstalledMacroIndex(macro) || MacroProcessMayBeLive(macro)
        return
    sessionAware := false
    launching := true
    macro.Launching := true
    try
    {
        if macro.Kind = "App"
        {
            if !ValidMacroApplication(macro)
                throw Error("App executable is missing")
            SplitPath(macro.Target, , &directory)
            LaunchLinkedMacroApplication(macro, directory)
        }
        else
        {
            interpreter := A_IsCompiled ? A_ScriptDir "\runtime\AutoHotkey64.exe" : A_AhkPath
            if !FileExist(interpreter)
                throw Error("Bundled AutoHotkey macro runtime missing")
            entry := macro.Folder "\" macro.Entry
            if !ValidMacroEntry(macro.Folder, macro.Entry)
                throw Error("Script no longer exists")
            SplitPath(entry, , &directory)
            if !EnsureExtensionPathReviewed(macro) || !PrepareExtensionData(macro)
                return
            ; Macro-specific shortcuts and settings belong to the script.
            sessionOptIn := IniRead(macro.Folder "\macro.ini", "Macro", "SessionProtocol", "") = "1"
            panelOptIn := IniRead(macro.Folder "\macro.ini", "Macro", "PanelProtocol", "") = "1"
            if sessionOptIn || panelOptIn
            {
                sessionAware := true
                existingSpec := ReadNativeMacroExistingSpec(macro.Folder)
                if !IsObject(existingSpec) || (!sessionOptIn && existingSpec.Enabled)
                    throw Error("Invalid existing-session manifest")
                panelSpec := ReadNativeMacroPanelSpec(macro.Folder)
                if panelOptIn && !IsObject(panelSpec)
                    throw Error("Invalid native panel manifest")
                if IniRead(macro.Folder "\macro.ini", "Macro", "OverlayProtocol", "") != ""
                    && (!IsObject(panelSpec) || !IsObject(panelSpec.OverlaySpec))
                    throw Error("Invalid overlay manifest")
                if !StartSessionAwareMacro(interpreter, entry, directory, &pid, panelSpec, existingSpec, macro, !sessionOptIn)
                    return
            }
            else
                RunExtensionWithData(interpreter, '"' interpreter '" "' entry '"', directory, macro, &pid)
        }
        if macro.Kind = "App"
        {
            if !macro.ProcessHandle
            {
                macro.TrackingUncertain := true
                macro.LastError := "Process tracking unavailable"
                RefreshMacroButtons()
                return
            }
        }
        macro.LastError := ""
        MacroList.Modify(row, , macro.Name, "Running", MacroTypeLabel(macro))
        RefreshMacroButtons()
        link := NativeMacroPanelLink(macro)
        if IsObject(link)
            OpenNativeMacroPanel(macro, link)
    }
    catch Error as err
    {
        ; A missing package runtime is a launcher installation problem, not
        ; a request for an arbitrary interpreter selected by the user.
        missingRuntime := InStr(err.Message, "Bundled AutoHotkey macro runtime missing") > 0
        macro.LastError := missingRuntime ? "Runtime missing" : "Launch failed"
        RefreshMacroButtons()
        MsgBox(missingRuntime
            ? "TES3NP's bundled AutoHotkey runtime is missing.`n`nRebuild or re-extract the complete TES3NP Windows package, keeping the runtime folder beside tes3np.exe."
            : "Could not run this tool. Check its installation.",
            "Run Extension", "Icon!")
    }
    finally
    {
        macro.Launching := false
        launching := false
    }
}


StopSelectedMacro(*)
{
    global MacroItems, MacroList
    row := MacroList.GetNext()
    if !row || row > MacroItems.Length
        return
    macro := MacroItems[row]
    if MacroProcessRunning(macro)
    {
        if !StopTrackedMacroProcess(macro.ProcessHandle)
        {
            macro.LastError := "Could not stop"
            RefreshMacroButtons()
            return
        }
    }
    macro.LastError := ""
    RefreshMacroProcesses()
}

RefreshMacroProcesses()
{
    global MacroItems, MacroList, DetachedMacroProcesses
    if !IsObject(MacroList)
        return
    PollMacroSessionLinks()
    released := []
    for folder, item in DetachedMacroProcesses
        if !MacroProcessMayBeLive(item) && !(item.HasOwnProp("Launching") && item.Launching)
        {
            MacroReleaseExitedHandle(item)
            released.Push(folder)
        }
    for folder in released
        DetachedMacroProcesses.Delete(folder)
    for row, macro in MacroItems
        if macro.ProcessHandle && GameProcessWaitState(macro.ProcessHandle) = "exited"
        {
            MacroReleaseExitedHandle(macro)
            MacroList.Modify(row, , macro.Name,
                ValidMacroApplication(macro) ? "Ready" : "Missing", MacroTypeLabel(macro))
        }
    RefreshMacroSourceChanges()
    RefreshMacroButtons()
}

RemoveSelectedMacro(*)
{
    global MacroPage, MacroItems, MacroList, MacroScrollOffset, MacroNameEdit, MacroImport
    if IsObject(MacroImport)
        return
    row := MacroList.GetNext()
    if !row || row > MacroItems.Length
        return
    RemoveInstalledMacroItem(MacroItems[row])
}

RemoveInstalledMacroItem(macro, officialId := "")
{
    global MacroPage, MacroItems, MacroList, MacroScrollOffset, MacroNameEdit, MacroImport
    if IsObject(MacroImport) || !FindInstalledMacroIndex(macro)
        || (officialId != "" && FindOfficialExtension(officialId) != macro)
        || MacroProcessMayBeLive(macro) || OfficialExtensionRecoveryBlocked(macro.Folder)
        || (macro.HasOwnProp("Launching") && macro.Launching)
        return
    if MsgBox(ExtensionRemovalDescription(macro), "Remove Extension", 0x124) != "Yes"
        return
    row := FindInstalledMacroIndex(macro)
    if !row || IsObject(MacroImport) || MacroProcessMayBeLive(macro) || OfficialExtensionRecoveryBlocked(macro.Folder)
        || (officialId != "" && FindOfficialExtension(officialId) != macro)
        || (macro.HasOwnProp("Launching") && macro.Launching)
        return
    removalFailed := false
    try
    {
        BeginInterfaceUpdate(MacroPage, "Removing extension...", true, 0, true)
        row := FindInstalledMacroIndex(macro)
        if !row || IsObject(MacroImport) || MacroProcessMayBeLive(macro) || OfficialExtensionRecoveryBlocked(macro.Folder)
            || (officialId != "" && FindOfficialExtension(officialId) != macro)
            || (macro.HasOwnProp("Launching") && macro.Launching)
            return
        try RemoveOwnedExtensionPackage(macro.Folder)
        catch
            removalFailed := true
        if !removalFailed
        {
            SetInterfaceLoadingText("Updating extension list...")
            if IsObject(MacroNameEdit.EditingItem) && MacroNameEdit.EditingItem = macro
                MacroNameEdit.EditingItem := 0
            if macro.ProcessHandle
                DllCall("CloseHandle", "Ptr", macro.ProcessHandle)
            MacroItems.RemoveAt(row)
            MacroList.Delete(row)
            if MacroItems.Length
                MacroList.Modify(Min(row, MacroItems.Length), "Select Focus")
            MacroScrollOffset := GetMacroPagePlan(GetInstalledMacroIndices().Length, GetMacroVisibleSlots(), MacroScrollOffset).Offset
            RefreshMacroButtons()
        }
    }
    finally EndInterfaceUpdate()
    if removalFailed
        MsgBox("Extension removal could not complete. Some files may remain. Stop related processes and retry; linked paths must be removed manually.", "Remove Extension")
}

CleanupMacros()
{
    global MacroImport, MacroItems, DetachedMacroProcesses
    CleanupOfficialCatalog()
    SetTimer(CheckMacroImport, 0)
    SetTimer(RefreshMacroProcesses, 0)
    CloseNativeMacroPanel()
    if IsObject(MacroImport)
    {
        try
            if StopMacroImportWorker(MacroImport)
                CleanupMacroImportStage(MacroImport)
        MacroImport := 0
    }
    ; Macro scripts remain launcher-owned; linked apps should remain running
    ; if the user closes TES3NP instead of being forcibly terminated.
    owned := []
    for macro in MacroItems
        owned.Push(macro)
    for _, macro in DetachedMacroProcesses
        owned.Push(macro)
    for macro in owned
        if macro.Kind != "App" && MacroProcessRunning(macro)
            StopTrackedMacroProcess(macro.ProcessHandle)
    CleanupMacroSessionLinks()
    for macro in owned
        MacroReleaseExitedHandle(macro)
}

; Single scripts need no archive or manifest. Supporting files belong in a ZIP.
ImportMacroScript(source)
{
    global MacroRoot, MacroStatus
    staging := ""
    try
    {
        staging := MacroRoot "\import-" FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
        DirCreate(staging)
        SplitPath(source, &filename)
        FileCopy(source, staging "\" filename)
        FinishMacroImport({Folder: staging, Archive: source})
    }
    catch
    {
        if staging != ""
            DeleteLauncherStagingTree(staging)
        MacroStatus.Text := "The script could not be imported."
        RefreshMacroButtons()
        MsgBox("Could not copy this AutoHotkey script. Check that the file is readable.", "Import Extension")
    }
}


; Generic optional session protocol. Ordinary macros receive no extra arguments.
StartSessionAwareMacro(interpreter, entry, directory, &pid, panelSpec := 0, existingSpec := 0, item := 0, panelOnly := false)
{
    global MacroSessionLinks, MacroItems, MacroList
    PollMacroSessionLinks()
    choice := {Action: "waiting", Id: "", Claim: 0}
    if panelOnly && (!IsObject(panelSpec) || (IsObject(existingSpec) && existingSpec.Enabled)
        || IsObject(panelSpec.OverlaySpec) || panelSpec.MaintenanceRestart)
        throw Error("Panel-only extensions cannot claim game sessions")
    if IsObject(existingSpec) && existingSpec.Enabled
    {
        if !IsObject(panelSpec) || !IsObject(item)
            throw Error("Existing-session choices require a valid native panel")
        choice := ChooseExistingMacroSession(item, panelSpec, existingSpec)
        if !IsObject(choice)
            return false
    }
    ; Revalidate the selected package and exact process after the prompt.
    previousCritical := Critical("On")
    link := 0
    try
    {
        if IsObject(item)
        {
            selected := MacroList.GetNext()
            if !selected || selected > MacroItems.Length || MacroItems[selected] != item
                return false
            RefreshMacroSourceChange(item)
            if item.SourceChanged || MacroProcessMayBeLive(item) || !ValidMacroEntry(item.Folder, item.Entry)
                return false
        }
        if choice.Action = "attach" && !MacroExistingClaimAvailable(choice.Claim)
            return false
        sessionBase := IsObject(item) && IniRead(item.Folder "\macro.ini", "Macro", "DataProtocol", "") = "1"
            ? ExtensionDataDirectory(item.Folder, true) "\temp" : A_Temp
        folder := sessionBase "\tes3np-macro-session-" NewLauncherFileId()
        if FileExist(folder)
            throw Error("Macro session directory already exists")
        DirCreate(folder)
        link := {Folder: folder, Handle: 0, Serial: 1, State: "Waiting", Record: 0, LastPayload: "",
            PanelSpec: panelSpec, PanelSerial: 0, IdleOnly: panelOnly, Overlay: 0,
            ContinuousAttach: !panelOnly && IsObject(existingSpec) && existingSpec.Enabled && existingSpec.Mode = "direct",
            FollowCharacter: "", ActiveRunRecovery: !panelOnly && IsObject(panelSpec)
                && panelSpec.HasOwnProp("ActiveRunRecovery") && panelSpec.ActiveRunRecovery
                && IsObject(existingSpec) && existingSpec.Enabled && existingSpec.Mode = "direct"}
        if panelOnly
            link.State := "Stopped"
        existingArg := ""
        if choice.Action = "attach"
        {
            record := choice.Claim.Record
            link.Record := record
            record.Link := link
            link.State := "Ready"
            if DirectMacroSessionEnabled(link)
                link.FollowCharacter := record.CharacterKey
            existingArg := " --tes3np-existing-v1 " choice.Id " " choice.Claim.Birth
        }
        else if choice.Action = "idle"
        {
            link.State := "Stopped"
            link.IdleOnly := true
            existingArg := " --tes3np-existing-v1 " choice.Id " 0"
        }
        PublishMacroSessionLink(link)
        if link.LastPayload = ""
            throw Error("Macro session state could not be initialized")
        parent := DllCall("GetCurrentProcessId", "UInt")
        birth := ProcessCreationStamp(DllCall("GetCurrentProcess", "Ptr"))
        if !birth
            throw Error("Launcher process identity unavailable")
        panelArg := IsObject(panelSpec) ? " --tes3np-panel-v1" : ""
        panelOnlyArg := panelOnly ? " --tes3np-panel-only-v1" : ""
        overlayArg := IsObject(panelSpec) && panelSpec.HasOwnProp("OverlaySpec") && IsObject(panelSpec.OverlaySpec)
            ? " --tes3np-overlay-v1" : ""
        maintenanceArg := IsObject(panelSpec) && panelSpec.HasOwnProp("MaintenanceRestart") && panelSpec.MaintenanceRestart
            ? " --tes3np-maintenance-v1" : ""
        listArg := NativeMacroListLaunchArguments(panelSpec)
        activeRunArg := link.ActiveRunRecovery ? " --tes3np-active-run-v1" : ""
        MacroSessionLinks.Capacity := Max(MacroSessionLinks.Capacity, MacroSessionLinks.Count + 1)
        RunExtensionWithData(interpreter, '"' interpreter '" "' entry '" --tes3np-session-v1 "' folder '" ' parent ' ' birth panelArg panelOnlyArg existingArg overlayArg maintenanceArg listArg activeRunArg, directory, item, &pid)
        self := DllCall("GetCurrentProcess", "Ptr"), duplicate := 0
        if DllCall("DuplicateHandle", "Ptr", self, "Ptr", item.ProcessHandle, "Ptr", self,
            "Ptr*", &duplicate, "UInt", 0, "Int", false, "UInt", 2)
            link.Handle := duplicate
        else
        {
            ; The item retains the original handle. Keep the sidecar until
            ; that exact handle signals; never delete it on duplicate failure.
            link.Handle := item.ProcessHandle
            link.BorrowedHandle := true
        }
        MacroSessionLinks[pid] := link
        SetTimer(PollMacroSessionLinks, 250)
        return true
    }
    catch
    {
        if IsObject(link)
            DisposeMacroSessionLink(link)
        throw
    }
    finally Critical(previousCritical)
}

; Optional existing-session choices are extension-defined.
ReadNativeMacroExistingSpec(folder)
{
    try
    {
        version := IniRead(folder "\macro.ini", "Macro", "ExistingSessionProtocol", "")
        if version = ""
            return {Enabled: false}
        if version != "1" || IniRead(folder "\macro.ini", "Macro", "PanelProtocol", "") != "1"
            return 0
        path := folder "\panel.ini"
        if !FileExist(path) || FileGetSize(path) > 8192
            return 0
        mode := IniRead(path, "ExistingSession", "Mode", "prompt")
        if mode != "prompt" && mode != "direct"
            return 0
        heading := IniRead(path, "ExistingSession", "Heading", "")
        count := IniRead(path, "ExistingSession", "Choices", "")
        if heading = "" || !NativeMacroPanelText(heading, 280) || !RegExMatch(count, "^[1-6]\z")
            return 0
        choices := [], seen := Map(), attaches := 0
        seen.CaseSense := "Off"
        Loop count + 0
        {
            section := "ExistingChoice" A_Index
            id := IniRead(path, section, "Id", "")
            caption := IniRead(path, section, "Caption", "")
            description := IniRead(path, section, "Description", "")
            action := IniRead(path, section, "Action", "")
            if !RegExMatch(id, "^[a-z][a-z0-9_]{0,23}\z") || seen.Has(id)
                || caption = "" || !NativeMacroPanelText(caption, 32)
                || !NativeMacroPanelText(description, 280) || (action != "attach" && action != "idle")
                return 0
            seen[id] := true
            if action = "attach"
                attaches += 1
            choices.Push({Id: id, Caption: caption, Description: description, Action: action})
        }
        if mode = "direct" && (choices.Length != 1 || attaches != 1)
            return 0
        return attaches ? {Enabled: true, Heading: heading, Choices: choices, Mode: mode} : 0
    }
    catch
        return 0
}

MacroExistingClaimMatches(record, claim)
{
    return IsObject(record) && IsObject(claim) && record == claim.Record
        && record.State = "Ready" && record.RecoveryCause = "" && !IsObject(record.Link)
        && record.Handle && record.Handle = claim.Handle && record.PID && record.PID = claim.PID
        && record.HWND && record.HWND = claim.HWND && record.Birth && record.Birth = claim.Birth
}

MacroExistingClaimAvailable(claim)
{
    global TES3NPCrashRecovery
    if !IsObject(claim) || !MacroExistingClaimMatches(claim.Record, claim)
        return false
    record := claim.Record
    return TES3NPCrashRecovery.Has(claim.Handle) && TES3NPCrashRecovery[claim.Handle] == record
        && DllCall("WaitForSingleObject", "Ptr", claim.Handle, "UInt", 0, "UInt") = 258
        && ProcessCreationStamp(claim.Handle) = claim.Birth
        && DllCall("GetProcessId", "Ptr", claim.Handle, "UInt") = claim.PID
        && FindGameWindow(claim.PID) = claim.HWND
        && !DllCall("IsHungAppWindow", "Ptr", claim.HWND)
}

ChooseExistingMacroSession(item, panelSpec, spec)
{
    global TES3NPCrashRecovery
    candidates := []
    for handle, record in TES3NPCrashRecovery
    {
        claim := {Record: record, Handle: handle, PID: record.PID, HWND: record.HWND, Birth: record.Birth}
        if MacroExistingClaimAvailable(claim)
            candidates.Push(claim)
    }
    if !candidates.Length
        return {Action: "waiting", Id: "", Claim: 0}
    heading := panelSpec.WindowHeading = "" ? SubStr(item.Name, 1, 100) : panelSpec.WindowHeading
    claim := candidates[1]
    if candidates.Length > 1
    {
        targets := []
        for candidate in candidates
        {
            name := SubStr(RegExReplace(candidate.Record.CharacterLabel, "[\x00-\x1F\x7F]", " "), 1, 32)
            targets.Push({Caption: name = "" ? "Game session" : name,
                Description: "Process " candidate.PID, Claim: candidate})
        }
        targets.Push({Caption: "Cancel", Description: "", Claim: 0})
        target := ShowNativeMacroLaunchChoices(heading, "Select the game session to use.", targets, panelSpec.WindowWidth)
        if !IsObject(target) || !IsObject(target.Claim)
            return 0
        claim := target.Claim
    }
    if !MacroExistingClaimAvailable(claim)
        return 0
    ; Direct attachment still requires explicit target selection when ambiguous.
    picked := spec.Mode = "direct" ? spec.Choices[1]
        : ShowNativeMacroLaunchChoices(heading, spec.Heading, spec.Choices, panelSpec.WindowWidth)
    if !IsObject(picked)
        return 0
    return {Action: picked.Action, Id: picked.Id, Claim: picked.Action = "attach" ? claim : 0}
}

AddBoundedMacroChoiceCopy(panel, x, y, width, minimumHeight, source, centered := false)
{
    ; Explicit dimensions prevent native Static autosizing from widening the
    ; entire paragraph when a path contains an unbroken filename or token.
    label := AddGoldPromptText(panel, "x" x " y" y " w" width " h" minimumHeight
        " BackgroundTrans +Wrap +0x80", "", centered)
    ; Retain source copy; break oversized tokens using the current native font.
    ; The inner measurement margin also accommodates scaled-font rounding.
    display := PrepareAccessibleBookName(label, source, Max(1, width - 24))
    label.Text := display
    height := Max(minimumHeight, MeasureAccessibleWrappedText(label, display, Max(1, width - 16)) + 10)
    label.Move(x, y, width, height)
    label.ChoiceCopySource := source
    return height
}

ShowNativeMacroLaunchChoices(heading, message, choices, width)
{
    global CharacterPage, LauncherGui, ButtonFaces
    panel := 0, owner := 0, ownerDisabled := false
    result := {Value: 0, Closed: false}
    try
    {
        owner := IsObject(CharacterPage) && DllCall("IsWindowVisible", "Ptr", CharacterPage.Hwnd)
            ? CharacterPage.Hwnd : LauncherGui.Hwnd
        panel := CreateGoldNativePrompt(owner, "tes3np - " heading, width, 400)
        contentWidth := width - 56
        boundedCopy := heading = "Extension Path Review" || heading = "Extension Data"
        y := 22
        SetAccessibleTextFont(panel, "s17 Bold cC5A45C", LauncherThemeFont())
        if boundedCopy
            y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 34, heading, true) + 8
        else
            y += 34 + AddGoldPromptCopy(panel, 28, y, contentWidth, 34, heading, true) + 8
        SetAccessibleTextFont(panel, "s11 Norm cEDE1C9", LauncherThemeFont())
        if boundedCopy
            y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 24, message) + 16
        else
            y += 24 + AddGoldPromptCopy(panel, 28, y, contentWidth, 24, message, true) + 16
        for choice in choices
        {
            button := AddStyledButton(panel, 28, y, contentWidth, 44, choice.Caption,
                FinishNativeMacroLaunchChoice.Bind(panel, result, choice))
            ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
            extent := MeasureAccessibleWrappedText(button, choice.Caption, contentWidth - 20)
            height := Max(44, extent + 14)
            MoveStyledButton(button, 28, y, contentWidth, height)
            y += height + 6
            if choice.Description != ""
            {
                SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
                if boundedCopy
                    y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 20, choice.Description, true)
                else
                    y += 20 + AddGoldPromptCopy(panel, 28, y, contentWidth, 20, choice.Description, true)
            }
            y += 12
        }
        panel.NativePromptHeight := y + 12
        panel.NativePromptBackground.Move(, , , panel.NativePromptHeight - 4)
        panel.OnEvent("Escape", FinishNativeMacroLaunchChoice.Bind(panel, result, 0))
        panel.OnEvent("Close", FinishNativeMacroLaunchChoice.Bind(panel, result, 0))
        hwnd := panel.Hwnd
        if DllCall("IsWindowEnabled", "Ptr", owner)
        {
            DllCall("EnableWindow", "Ptr", owner, "Int", 0)
            ownerDisabled := true
        }
        ShowGoldNativePrompt(panel)
        WinWaitClose("ahk_id " hwnd)
        return result.Value
    }
    finally
    {
        if IsObject(panel) && !result.Closed
            try CloseGoldNativePrompt(panel)
        if ownerDisabled && DllCall("IsWindow", "Ptr", owner)
            DllCall("EnableWindow", "Ptr", owner, "Int", 1)
    }
}

FinishNativeMacroLaunchChoice(panel, result, choice, *)
{
    if result.Closed
        return
    result.Value := choice
    result.Closed := true
    CloseGoldNativePrompt(panel)
}

MacroSessionLinkAlive(link)
{
    return IsObject(link) && link.Handle
        && DllCall("WaitForSingleObject", "Ptr", link.Handle, "UInt", 0, "UInt") = 258
}

ParseMacroSessionRequest(value)
{
    if RegExMatch(value, "^([1-9][0-9]{0,8})\|(arm|stop)\z", &match)
        return {Serial: match[1] + 0, Action: match[2]}
    if RegExMatch(value, "^([1-9][0-9]{0,8})\|restart\|([1-9][0-9]{0,18})\z", &match)
        return {Serial: match[1] + 0, Action: "restart", Birth: match[2] + 0}
    return 0
}

MacroSessionPayload(link)
{
    record := link.Record
    state := link.State, pid := 0, hwnd := 0, birth := 0
    if state = "Ready" && IsObject(record)
    {
        if record.Handle && record.Birth
            && DllCall("WaitForSingleObject", "Ptr", record.Handle, "UInt", 0, "UInt") = 258
        {
            pid := record.PID, hwnd := record.HWND, birth := record.Birth
        }
        else
            state := "Recovering"
    }
    return "1|" link.Serial "|" state "|" pid "|" hwnd "|" birth
}

PublishMacroSessionLink(link)
{
    payload := MacroSessionPayload(link)
    if payload = link.LastPayload
        return
    try
    {
        file := FileOpen(link.Folder "\state.tmp", "w", "UTF-8-RAW")
        file.Write(payload)
        file.Close()
        FileMove(link.Folder "\state.tmp", link.Folder "\state.txt", true)
        link.LastPayload := payload
    }
    catch
    {
        ; Retry on the next poll. An unreadable state never authorizes input.
    }
}

DetachMacroSessionLink(link)
{
    if IsObject(link.Record) && link.Record.Link == link
        link.Record.Link := 0
    link.Record := 0
}

DisposeMacroSessionLink(link)
{
    if link.Handle && GameProcessWaitState(link.Handle) != "exited"
        return false
    DestroyNativeMacroOverlay(link)
    DetachMacroSessionLink(link)
    if link.Handle && !(link.HasOwnProp("BorrowedHandle") && link.BorrowedHandle)
        DllCall("CloseHandle", "Ptr", link.Handle)
    link.Handle := 0
    CloseNativeMacroPanelForLink(link)
    for name in ["state.txt", "state.tmp", "request.txt", "request.tmp",
        "panel-view.ini", "panel-view.tmp", "panel-command.ini", "panel-command.tmp", "overlay-view.ini", "overlay-view.tmp",
        "active-run.txt", "active-run.tmp"]
        try FileDelete(link.Folder "\" name)
    try DirDelete(link.Folder)
}

StopUntrackedMacroSession(pid)
{
    global MacroSessionLinks
    if MacroSessionLinks.Has(pid)
    {
        link := MacroSessionLinks[pid]
        if MacroSessionLinkAlive(link)
            DllCall("TerminateProcess", "Ptr", link.Handle, "UInt", 0)
        if GameProcessWaitState(link.Handle) = "exited"
            DisposeMacroSessionLink(MacroSessionLinks.Delete(pid))
    }
}

PollMacroSessionLinks(*)
{
    global MacroSessionLinks
    static checking := false
    if checking
        return
    checking := true
    try
    {
        dead := []
        for pid, link in MacroSessionLinks
        {
            state := GameProcessWaitState(link.Handle)
            if state = "exited"
                dead.Push(pid)
            if state != "running"
                continue
            RefreshMacroSessionRequest(link)
            RearmDirectMacroSession(link)
        }
        for pid in dead
            if MacroSessionLinks.Has(pid)
                DisposeMacroSessionLink(MacroSessionLinks.Delete(pid))
        ; Refresh all requests before considering competing waiting links.
        for _, link in MacroSessionLinks
        {
            if !MacroSessionLinkAlive(link)
                continue
            TryAttachDirectMacroSession(link)
            PublishMacroSessionLink(link)
            RefreshNativeMacroOverlay(link)
        }
        if !MacroSessionLinks.Count
            SetTimer(PollMacroSessionLinks, 0)
    }
    finally checking := false
}

DirectMacroSessionEnabled(link)
{
    return link.HasOwnProp("ContinuousAttach") && link.ContinuousAttach
        && !(link.HasOwnProp("IdleOnly") && link.IdleOnly)
}

MacroWaitingForCharacter(link, characterKey)
{
    return link.State = "Waiting" && !IsObject(link.Record)
        && !(link.HasOwnProp("IdleOnly") && link.IdleOnly)
        && (!DirectMacroSessionEnabled(link) || (characterKey != ""
            && (link.FollowCharacter = "" || link.FollowCharacter == characterKey)))
}

RearmDirectMacroSession(link)
{
    ; Direct observers remain armed across a terminal game lifetime, but
    ; never turn a deliberate stop into an arm or detach a recovery queue.
    if !DirectMacroSessionEnabled(link) || (link.State != "Ended" && link.State != "Failed")
        return false
    record := link.Record
    if !IsObject(record) || record.Link != link || record.State != link.State
        return false
    link.FollowCharacter := record.CharacterKey
    DetachMacroSessionLink(link)
    link.State := "Waiting"
    return true
}

TryAttachDirectMacroSession(link)
{
    global MacroSessionLinks, TES3NPCrashRecovery
    if !DirectMacroSessionEnabled(link) || link.State != "Waiting"
        return false
    previous := Critical("On")
    try
    {
        RefreshMacroSessionRequest(link)
        if !MacroSessionLinkAlive(link) || link.State != "Waiting" || IsObject(link.Record)
            return false
        candidate := 0
        for handle, record in TES3NPCrashRecovery
        {
            if !MacroWaitingForCharacter(link, record.CharacterKey)
                continue
            claim := {Record: record, Handle: handle, PID: record.PID, HWND: record.HWND, Birth: record.Birth}
            if !MacroExistingClaimAvailable(claim)
                continue
            if IsObject(candidate)
                return false
            candidate := claim
        }
        if !IsObject(candidate)
            return false
        record := candidate.Record
        ; A background search must not pick between competing direct
        ; observers. The explicit Play path retains its existing selection.
        for _, other in MacroSessionLinks
            if other != link && DirectMacroSessionEnabled(other)
                && MacroWaitingForCharacter(other, record.CharacterKey) && MacroSessionLinkAlive(other)
                return false
        RefreshMacroSessionRequest(link)
        if !MacroWaitingForCharacter(link, record.CharacterKey) || !MacroSessionLinkAlive(link)
            || !MacroExistingClaimAvailable(candidate)
            return false
        record.Link := link
        link.Record := record
        link.FollowCharacter := record.CharacterKey
        link.State := "Ready"
        return true
    }
    finally Critical(previous)
}

GetWaitingMacroSession(characterKey)
{
    global MacroSessionLinks
    PollMacroSessionLinks()
    for _, link in MacroSessionLinks
        if MacroWaitingForCharacter(link, characterKey) && MacroSessionLinkAlive(link)
            return {Link: link, Serial: link.Serial}
    return 0
}

AttachWaitingMacroSession(record, claim)
{
    if !IsObject(claim)
        return
    link := claim.Link
    RefreshMacroSessionRequest(link)
    ; A delayed expansion approval must not bind a stopped/rearmed macro.
    if link.Serial != claim.Serial || !MacroWaitingForCharacter(link, record.CharacterKey)
        || !MacroSessionLinkAlive(link) || IsObject(record.Link)
        return
    record.Link := link
    link.Record := record
    if DirectMacroSessionEnabled(link)
        link.FollowCharacter := record.CharacterKey
    link.State := "LoggingIn"
}

CleanupMacroSessionLinks()
{
    global MacroSessionLinks
    SetTimer(PollMacroSessionLinks, 0)
    ; Preserve live/uncertain sidecars. The exiting launcher cannot assert
    ; child exit merely by releasing its own handles.
    dead := []
    for pid, link in MacroSessionLinks
        if GameProcessWaitState(link.Handle) = "exited"
            dead.Push(pid)
    for pid in dead
        DisposeMacroSessionLink(MacroSessionLinks.Delete(pid))
}


; A direct observer may explicitly request recovery of its existing character
; while its own run is active. The short lease is scoped to its private
; session directory and live process; absent/malformed/paused is not consent.
MacroActiveRunOptedIn(link)
{
    return IsObject(link) && link.HasOwnProp("ActiveRunRecovery") && link.ActiveRunRecovery
        && DirectMacroSessionEnabled(link)
}

MacroActiveRunLeaseValid(raw, now)
{
    if !RegExMatch(raw, "^1\|active\|([1-9][0-9]{0,18})\z", &match)
        return false
    stamp := match[1] + 0
    return now >= stamp && now - stamp <= 5000
}

MacroActiveRunAuthorized(link)
{
    if !MacroActiveRunOptedIn(link) || link.State = "Stopping" || link.State = "Stopped"
        || !MacroSessionLinkAlive(link)
        return false
    try
    {
        path := link.Folder "\active-run.txt"
        attributes := FileExist(path)
        if !attributes || RegExMatch(attributes, "[DL]") || FileGetSize(path) > 80
            return false
        raw := FileRead(path, "UTF-8")
        return MacroActiveRunLeaseValid(raw, DllCall("GetTickCount64", "UInt64"))
    }
    catch
        return false
}


RefreshMacroSessionRequest(link)
{
    if link.State = "Stopping"
        return
    try
    {
        path := link.Folder "\request.txt"
        if FileExist(path) && FileGetSize(path) <= 128
        {
            request := ParseMacroSessionRequest(FileRead(path, "UTF-8"))
            if IsObject(request) && request.Serial > link.Serial
            {
                link.Serial := request.Serial
                if request.Action = "restart"
                {
                    ; A denied request acknowledges the serial without
                    ; detaching or changing the live game.
                    if IsObject(link.PanelSpec) && link.PanelSpec.HasOwnProp("MaintenanceRestart")
                        && link.PanelSpec.MaintenanceRestart && link.State = "Ready"
                        RequestTrackedGameMaintenanceRestart(link, request.Birth)
                    return
                }
                DetachMacroSessionLink(link)
                idleOnly := link.HasOwnProp("IdleOnly") && link.IdleOnly
                if request.Action = "arm" && DirectMacroSessionEnabled(link)
                    link.FollowCharacter := ""
                link.State := request.Action = "arm" && !idleOnly ? "Waiting" : "Stopped"
            }
        }
    }
}

StopTrackedMacroProcess(handle)
{
    global MacroSessionLinks
    ; Only opted-in scripts have query access and a separate matching link.
    ; Ordinary uploaded scripts retain the existing direct Stop behavior.
    pid := DllCall("GetProcessId", "Ptr", handle, "UInt")
    if pid && MacroSessionLinks.Has(pid)
    {
        link := MacroSessionLinks[pid]
        if MacroSessionLinkAlive(link) && ProcessCreationStamp(handle)
            && ProcessCreationStamp(handle) = ProcessCreationStamp(link.Handle)
        {
            CloseNativeMacroPanelForLink(link)
            DestroyNativeMacroOverlay(link)
            DetachMacroSessionLink(link)
            link.State := "Stopping"
            PublishMacroSessionLink(link)
            if DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 1500, "UInt") = 0
                return true
        }
    }
    if GameProcessWaitState(handle) = "exited"
        return true
    if GameProcessWaitState(handle) != "running"
        return false
    if !DllCall("TerminateProcess", "Ptr", handle, "UInt", 0)
        return false
    return DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 1500, "UInt") = 0
}


; Lightweight optional native panel. A package supplies labels/field IDs,
; not code to execute in the launcher. The running macro owns validation,
; preferences and actions. The existing session transport is unchanged.
NativeMacroPanelText(value, limit)
{
    return StrLen(value) <= limit && !RegExMatch(value, "[\x00-\x1F\x7F]")
}

; Optional native list editor: extensions supply list names, choices and
; current values. The host owns only a transient, locally editable draft.
NativeMacroListEditorEnabled(spec)
{
    return IsObject(spec) && spec.HasOwnProp("ListEditor") && spec.ListEditor.Enabled
}

; Advertise the capabilities of all validated layouts, not just the initial view.
; A package uses one consistent list wire protocol across its views.
NativeMacroListLaunchArguments(spec)
{
    if !IsObject(spec)
        return ""
    editor := NativeMacroListEditorEnabled(spec) ? spec.ListEditor : 0
    if spec.HasOwnProp("Layouts")
        for id, layout in spec.Layouts
            if NativeMacroListEditorEnabled(layout)
            {
                if !IsObject(editor)
                    editor := layout.ListEditor
                else if !NativeMacroListCapabilitiesEqual(editor, layout.ListEditor)
                    throw Error("Inconsistent list editor capabilities")
            }
    if !IsObject(editor)
        return ""
    return editor.Version = 2
        ? ((editor.NumericProperties ? " --tes3np-list-numeric-v1" : "")
            (editor.RouteTiming ? " --tes3np-list-route-timing-v1" : "")
            (editor.RouteSubset ? " --tes3np-list-route-subset-v1" : "") " --tes3np-list-editor-v2")
        : " --tes3np-list-editor-v1"
}

NativeMacroListCapabilitiesEqual(first, second)
{
    return first.Version = second.Version && first.NumericProperties = second.NumericProperties
        && first.RouteTiming = second.RouteTiming && first.RouteSubset = second.RouteSubset
        && first.ChoiceDefaults = second.ChoiceDefaults
}

ReadNativeMacroListEditorSpec(path, actions)
{
    protocol := IniRead(path, "ListEditor", "Protocol", "")
    if protocol = ""
        return {Enabled: false}
    button := IniRead(path, "ListEditor", "Button", "")
    title := IniRead(path, "ListEditor", "Title", "")
    count := IniRead(path, "ListEditor", "Lists", "")
    if (protocol != "1" && protocol != "2") || title = "" || !NativeMacroPanelText(title, 64)
        || !RegExMatch(count, "^[1-4]$")
        return 0
    found := false
    for item in actions
        if item.Id == button && item.Action = "command"
            found := true
    if !found
        return 0
    names := [], descriptions := []
    description := IniRead(path, "ListEditor", "Description", "")
    shortcutDescription := IniRead(path, "ListEditor", "ShortcutDescription", "")
    shortcutDescription2 := IniRead(path, "ListEditor", "ShortcutDescription2", "")
    modernCopy := protocol = "2" && count + 0 <= 2
    if !NativeMacroPanelText(description, 512) || !NativeMacroPanelText(shortcutDescription, 256)
        || !NativeMacroPanelText(shortcutDescription2, 256) || (shortcutDescription2 != "" && shortcutDescription = "")
        || (!modernCopy && (description != "" || shortcutDescription != "" || shortcutDescription2 != ""))
        return 0
    Loop count + 0
    {
        label := IniRead(path, "ListEditor", "List" A_Index, "")
        listDescription := IniRead(path, "ListEditor", "List" A_Index "Description", "")
        if label = "" || !NativeMacroPanelText(label, 48)
            || !NativeMacroPanelText(listDescription, 256) || (!modernCopy && listDescription != "")
            return 0
        names.Push(label), descriptions.Push(listDescription)
    }
    numeric := IniRead(path, "ListEditor", "NumericProperties", "0")
    routeTiming := IniRead(path, "ListEditor", "RouteTiming", "0")
    routeSubset := IniRead(path, "ListEditor", "RouteSubset", "0")
    choiceDefaults := IniRead(path, "ListEditor", "ChoiceDefaults", "0")
    if !RegExMatch(numeric, "^[01]$") || (numeric = "1" && protocol != "2")
        || !RegExMatch(routeTiming, "^[01]$") || (routeTiming = "1" && (numeric != "1" || protocol != "2"))
        || !RegExMatch(routeSubset, "^[01]$") || (routeSubset = "1" && protocol != "2")
        || !RegExMatch(choiceDefaults, "^[01]$") || (choiceDefaults = "1" && protocol != "2")
        return 0
    spec := {Enabled: true, Version: protocol + 0, Button: button, Title: title, Names: names,
        Description: description, ShortcutDescription: shortcutDescription, ShortcutDescription2: shortcutDescription2,
        ListDescriptions: descriptions,
        NumericProperties: numeric = "1", RouteTiming: routeTiming = "1",
        RouteSubset: routeSubset = "1", ChoiceDefaults: choiceDefaults = "1"}
    uiVersion := IniRead(path, "ListEditor", "ContentVersion", "")
    if uiVersion != ""
    {
        if uiVersion != "1" || !modernCopy
            return 0
        content := ReadNativeListContentSpec(path)
        if !IsObject(content)
            return 0
        spec.Content := content
    }
    return spec
}

; Declarative presentation only: validate generic native operations,
; while the package supplies captions, order and layout preferences.
ReadNativeListContentSpec(path)
{
    section := "ListEditor"
    actions := [], footer := []
    for group in [["ActionButtons", ["add", "duplicate", "replace", "edit", "remove", "up", "down"], actions],
        ["FooterButtons", ["apply", "cancel"], footer]]
    {
        keys := StrSplit(IniRead(path, section, group[1], ""), ",")
        seen := Map()
        for key in keys
        {
            allowed := false
            for candidate in group[2]
                if key == candidate
                    allowed := true
            caption := IniRead(path, section, "Caption_" key, "")
            if !allowed || seen.Has(key) || caption = "" || !NativeMacroPanelText(caption, 48)
                return 0
            seen[key] := true, group[3].Push([key, caption])
        }
        if group[1] = "FooterButtons" && (!seen.Has("apply") || !seen.Has("cancel"))
            return 0
    }
    focus := IniRead(path, section, "FocusCaption", "")
    busy := IniRead(path, section, "BusyCloseCaption", "")
    actionAlign := IniRead(path, section, "ActionAlignment", "")
    contentAlign := IniRead(path, section, "ContentAlignment", "left")
    if contentAlign != "left" && contentAlign != "center"
        return 0
    controlsHeading := IniRead(path, section, "ControlsHeading", "")
    if !NativeMacroPanelText(controlsHeading, 48) || (controlsHeading != "" && contentAlign != "center")
        return 0
    footerAlign := IniRead(path, section, "FooterAlignment", "")
    wide := IniRead(path, section, "WideWidth", "")
    narrow := IniRead(path, section, "NarrowWidth", "")
    threshold := IniRead(path, section, "ColumnThreshold", "")
    wideRows := IniRead(path, section, "WideRows", "")
    narrowRows := IniRead(path, section, "NarrowRows", "")
    if !NativeMacroPanelText(focus, 48) || busy = "" || !NativeMacroPanelText(busy, 48)
        || !RegExMatch(actionAlign, "^(left|center|right|fill)$") || !RegExMatch(footerAlign, "^(left|center|right|fill)$")
        || !RegExMatch(wide, "^[0-9]{3,4}$") || wide + 0 < 660 || wide + 0 > 1200
        || !RegExMatch(narrow, "^[0-9]{3,4}$") || narrow + 0 < 480 || narrow + 0 > wide + 0
        || !RegExMatch(threshold, "^[0-9]{3,4}$") || threshold + 0 < 500 || threshold + 0 > 1144
        || !RegExMatch(wideRows, "^[1-9]$") || !RegExMatch(narrowRows, "^[1-9]$")
        return 0
    cancelCaption := ""
    for definition in footer
        if definition[1] = "cancel"
            cancelCaption := definition[2]
    return {Actions: actions, Footer: footer, FocusCaption: focus, BusyCloseCaption: busy,
        CancelCaption: cancelCaption, ActionAlignment: actionAlign, FooterAlignment: footerAlign, ContentAlignment: contentAlign, ControlsHeading: controlsHeading,
        WideWidth: wide + 0, NarrowWidth: narrow + 0, ColumnThreshold: threshold + 0,
        WideRows: wideRows + 0, NarrowRows: narrowRows + 0}
}

NativeMacroListTokenText(items)
{
    value := ""
    for item in items
        value .= (value = "" ? "" : ",") item
    return value = "" ? "-" : value
}

ParseNativeMacroListTokens(value, choices)
{
    if value == "-"
        return []
    if value = "" || StrLen(value) > 2499
        return 0
    items := StrSplit(value, ",")
    if items.Length > 100
        return 0
    for item in items
        if !choices.Has(item)
            return 0
    return items
}

; Read one complete snapshot, rejecting duplicate keys and stale revisions.
ParseNativeMacroListSnapshot(text, spec, expectedAck)
{
    if StrLen(text) > 32767
        return 0
    sections := Map(), current := ""
    for line in StrSplit(StrReplace(text, Chr(13), ""), Chr(10))
    {
        if line = ""
            continue
        if RegExMatch(line, "^\[(ListEditor|Choices|Lists)\]$", &heading)
        {
            current := heading[1]
            if sections.Has(current)
                return 0
            sections[current] := Map()
            continue
        }
        if current = "" || !RegExMatch(line, "^([A-Za-z][A-Za-z0-9]*)=(.*)$", &entry)
            return 0
        if sections[current].Has(entry[1])
            return 0
        sections[current][entry[1]] := entry[2]
    }
    if sections.Count != 3 || !sections.Has("ListEditor") || !sections.Has("Choices") || !sections.Has("Lists")
        return 0
    header := sections["ListEditor"], rawChoices := sections["Choices"], rawLists := sections["Lists"]
    if header.Count != 2 || !header.Has("Ack") || !header.Has("Choices")
        || !RegExMatch(header["Ack"], "^(0|[1-9][0-9]{0,8})$") || header["Ack"] + 0 != expectedAck
        || !RegExMatch(header["Choices"], "^([1-9]|[1-5][0-9]|6[0-4])$")
        return 0
    count := header["Choices"] + 0
    if rawChoices.Count != count * 3 || rawLists.Count != spec.Names.Length
        return 0
    choices := [], byId := Map()
    Loop count
    {
        index := A_Index
        if !rawChoices.Has("Id" index) || !rawChoices.Has("Caption" index) || !rawChoices.Has("Expand" index)
            return 0
        id := rawChoices["Id" index], caption := rawChoices["Caption" index]
        if !RegExMatch(id, "^[a-z][a-z0-9_]{0,23}$") || byId.Has(id)
            || caption = "" || !NativeMacroPanelText(caption, 64)
            return 0
        choice := {Id: id, Caption: caption, Expansion: 0}
        choices.Push(choice)
        byId[id] := choice
    }
    for index, choice in choices
    {
        value := rawChoices["Expand" index]
        if value != ""
        {
            choice.Expansion := ParseNativeMacroListTokens(value, byId)
            if !IsObject(choice.Expansion)
                return 0
        }
    }
    lists := []
    Loop spec.Names.Length
    {
        if !rawLists.Has("List" A_Index)
            return 0
        items := ParseNativeMacroListTokens(rawLists["List" A_Index], byId)
        if !IsObject(items)
            return 0
        lists.Push(items)
    }
    return {Choices: choices, ById: byId, Lists: lists}
}

ReadNativeMacroListView(link, spec)
{
    try
    {
        path := link.Folder "\list-view.ini"
        if !FileExist(path) || InStr(FileExist(path), "L") || FileGetSize(path) > 65536
            return 0
        return ParseNativeMacroListSnapshot(FileRead(path), spec, link.PanelSerial)
    }
    catch
        return 0
}

NativeMacroListMove(items, from, target)
{
    if from < 1 || from > items.Length || target < 1 || target > items.Length || from = target
        return false
    item := items.RemoveAt(from)
    items.InsertAt(target, item)
    return true
}

AddNativeMacroListButtons(popup, editor, definitions, y, contentWidth, sharedMetrics := 0, alignment := "left")
{
    global ButtonFaces
    controls := [], minWidth := 0, height := IsObject(sharedMetrics) ? sharedMetrics.ButtonHeight : 36
    for definition in definitions
    {
        button := AddStyledButton(popup, 28, y, 100, height, definition[2],
            NativeMacroListAction.Bind(editor, definition[1]))
        editor.Buttons[definition[1]] := button
        controls.Push(button)
        extent := MeasureAccessibleSingleLineText(button, button.Text)
        minWidth := Max(minWidth, extent.Width + 20)
        height := Max(height, extent.Height + 12)
    }
    layout := IsObject(sharedMetrics) ? alignment : (editor.HasOwnProp("ListRows") ? "left" : "fill")
    preferred := IsObject(sharedMetrics) ? sharedMetrics.ButtonWidth
        : (layout = "left" ? Max(96, Floor((contentWidth - 18) / Max(2, controls.Length))) : 96)
    plan := NativeMacroPanelActionPlan(controls.Length, contentWidth, minWidth, height, false, layout, preferred)
    for index, button in controls
    {
        position := plan.Positions[index]
        if minWidth > position.Width
            ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
        height := Max(height, MeasureAccessibleWrappedText(button, button.Text, Max(1, position.Width - 20)) + 12)
    }
    plan := NativeMacroPanelActionPlan(controls.Length, contentWidth, minWidth, height, false, layout, preferred)
    for index, button in controls
    {
        position := plan.Positions[index]
        MoveStyledButton(button, position.X, y + position.Y, position.Width, position.Height)
    }
    return y + plan.Height + 8
}

AddNativeMacroListEditorContent(popup, parent, spec, view, contentWidth)
{
    editor := {Gui: popup, Parent: parent, Spec: spec, Choices: view.Choices,
        ById: view.ById, Lists: view.Lists, Index: 1, Buttons: Map(),
        Busy: false, Closed: false, DragFrom: 0, DragMessage: 0, DragCallback: 0, ParentWasEnabled: false}
    y := 18
    SetAccessibleTextFont(popup, "s17 Bold cC5A45C", LauncherThemeFont())
    y += 34 + AddGoldPromptCopy(popup, 28, y, contentWidth, 34, spec.Title, true) + 6
    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
    copy := "Drag a row to its new position. Select a list to edit; changes stay in draft until applied."
    y += 24 + AddGoldPromptCopy(popup, 28, y, contentWidth, 24, copy) + 6
    SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
    editor.Mode := popup.Add("DropDownList", "x28 y" y " w" contentWidth " Choose1 BackgroundE0C99D c382314", spec.Names)
    editor.Mode.GetPos(, , , &height)
    y += height + 10
    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
    editor.Rows := popup.Add("ListBox", "x28 y" y " w" contentWidth " r8 +0x100000 Background241C12 cEDE1C9", [])
    editor.Rows.GetPos(, , , &height)
    y += height + 8
    y := AddNativeMacroListButtons(popup, editor, [["up", "Move up"], ["down", "Move down"]], y, contentWidth)
    labels := []
    for choice in view.Choices
        labels.Push(choice.Caption)
    SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
    editor.Choice := popup.Add("DropDownList", "x28 y" y " w" contentWidth " r10 Choose1 BackgroundE0C99D c382314", labels)
    editor.Choice.GetPos(, , , &height)
    y += height + 8
    y := AddNativeMacroListButtons(popup, editor, [["add", "Add"], ["replace", "Replace"], ["remove", "Remove"]], y, contentWidth)
    y := AddNativeMacroListButtons(popup, editor, [["duplicate", "Duplicate"], ["expand", "Expand selected"]], y, contentWidth)
    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
    editor.Feedback := AddGoldPromptText(popup, "x28 y" y " w" contentWidth " Background171008 +Wrap", "", true)
    PrepareNativeGoldCaption(editor.Feedback)
    height := Max(MeasureAccessibleWrappedText(editor.Feedback,
        "Changes are not saved. Check the selected list and its events before applying.", contentWidth),
        MeasureAccessibleSingleLineText(editor.Feedback, "Ag").Height * 2) + 6
    editor.Feedback.Move(, , , height)
    y += height + 6
    y := AddNativeMacroListButtons(popup, editor, [["apply", "Apply"], ["cancel", "Cancel"]], y, contentWidth)
    editor.Height := y + 16
    editor.Mode.OnEvent("Change", NativeMacroListSwitch.Bind(editor))
    editor.Rows.OnEvent("Change", NativeMacroListUpdateActions.Bind(editor))
    NativeMacroListRefreshRows(editor, 1)
    return editor
}

NativeMacroListRefreshRows(editor, selected := 0)
{
    if editor.HasOwnProp("Version") && editor.Version = 2
        return NativeListV2RefreshRows(editor, selected)
    items := editor.Lists[editor.Index], captions := [], extent := 0
    for index, id in items
    {
        caption := Format("{:02}", index) "    " editor.ById[id].Caption
        captions.Push(caption)
        extent := Max(extent, MeasureAccessibleSingleLineText(editor.Rows, caption).Width)
    }
    top := DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Ptr")
    editor.Rows.Delete()
    if captions.Length
    {
        editor.Rows.Add(captions)
        DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x0197,
            "Ptr", Max(0, Min(top, captions.Length - 1)), "Ptr", 0)
        if selected
            editor.Rows.Choose(Min(selected, captions.Length))
    }
    ; Keep long captions readable without increasing the popup width.
    DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x0194,
        "Ptr", extent + 16, "Ptr", 0)
    NativeMacroListUpdateActions(editor)
}

NativeMacroListUpdateActions(editor, *)
{
    if editor.HasOwnProp("Version") && editor.Version = 2
        return NativeListV2UpdateActions(editor)
    if editor.Closed || !DllCall("IsWindow", "Ptr", editor.Gui.Hwnd)
        return
    items := editor.Lists[editor.Index], selected := editor.Rows.Value
    valid := selected >= 1 && selected <= items.Length
    editor.Mode.Enabled := !editor.Busy
    editor.Rows.Enabled := !editor.Busy
    editor.Choice.Enabled := !editor.Busy
    for id, button in editor.Buttons
    {
        allowed := !editor.Busy
        switch id
        {
            case "add": allowed := allowed && items.Length < 100
            case "replace", "remove": allowed := allowed && valid
            case "duplicate": allowed := allowed && valid && items.Length < 100
            case "expand": allowed := allowed && valid && IsObject(editor.ById[items[selected]].Expansion)
                && items.Length - 1 + editor.ById[items[selected]].Expansion.Length <= 100
            case "up": allowed := allowed && valid && selected > 1
            case "down": allowed := allowed && valid && selected < items.Length
            case "cancel": allowed := true
        }
        button.Enabled := !!allowed
    }
    editor.Buttons["cancel"].Text := editor.Busy ? "Close" : "Cancel"
}

NativeMacroListSwitch(editor, *)
{
    if editor.Closed || editor.Busy || editor.Mode.Value < 1 || editor.Mode.Value > editor.Lists.Length
        return
    editor.Index := editor.Mode.Value
    editor.DragFrom := 0
    SetNativeGoldCaption(editor.Feedback, "")
    NativeMacroListRefreshRows(editor, 1)
}

NativeMacroListAction(editor, action, *)
{
    if editor.HasOwnProp("Version") && editor.Version = 2
    {
        if editor.HasOwnProp("IsDetail") && editor.IsDetail
            return NativeListV2DetailAction(editor, action)
        if editor.HasOwnProp("IsChild") && editor.IsChild
            return NativeListV2PropertyAction(editor, action)
        return NativeListV2Action(editor, action)
    }
    if editor.Closed
        return
    if action = "cancel"
    {
        CloseNativeMacroListEditor(editor.Parent)
        return
    }
    if editor.Busy || !editor.Buttons[action].Enabled
        return
    if action = "apply"
    {
        SendNativeMacroPanelCommand("list-save", "", "", editor.Lists)
        return
    }
    items := editor.Lists[editor.Index], selected := editor.Rows.Value
    if action = "add"
    {
        if items.Length >= 100 || !editor.Choice.Value
            return
        selected := selected ? selected + 1 : items.Length + 1
        items.InsertAt(selected, editor.Choices[editor.Choice.Value].Id)
    }
    else
    {
        if selected < 1 || selected > items.Length
            return
        switch action
        {
            case "replace": items[selected] := editor.Choices[editor.Choice.Value].Id
            case "remove": items.RemoveAt(selected)
            case "duplicate":
                items.InsertAt(selected + 1, items[selected])
                selected += 1
            case "expand":
                expanded := editor.ById[items[selected]].Expansion
                if !IsObject(expanded) || items.Length - 1 + expanded.Length > 100
                    return
                items.RemoveAt(selected)
                for offset, item in expanded
                    items.InsertAt(selected + offset - 1, item)
            case "up", "down":
                target := selected + (action = "up" ? -1 : 1)
                if NativeMacroListMove(items, selected, target)
                    selected := target
        }
    }
    SetNativeGoldCaption(editor.Feedback, "")
    NativeMacroListRefreshRows(editor, selected)
}

; Native common-control drag list. The highlighted target row is the
; final position; leaving the list and releasing cancels the move.
NativeMacroListDrag(editor, wParam, lParam, msg, hwnd)
{
    if editor.Closed || !lParam || hwnd != editor.Gui.Hwnd || editor.Busy
        || (editor.HasOwnProp("Child") && IsObject(editor.Child))
        return
    handle := NumGet(lParam, A_PtrSize, "Ptr")
    notification := NumGet(lParam, 0, "UInt")
    if editor.HasOwnProp("ListRows")
        return NativeListV2Drag(editor, handle, notification, lParam)
    if handle != editor.Rows.Hwnd
        return
    point := NumGet(lParam, A_PtrSize * 2, "Int64")
    index := DllCall("comctl32\LBItemFromPt", "Ptr", editor.Rows.Hwnd,
        "Int64", point, "Int", notification = 1158, "Int") + 1
    items := editor.Lists[editor.Index]
    switch notification
    {
        case 1157: ; DL_BEGINDRAG
            editor.DragFrom := index >= 1 && index <= items.Length ? index : 0
            return editor.DragFrom ? 1 : 0
        case 1158: ; DL_DRAGGING
            if editor.DragFrom && index >= 1 && index <= items.Length
            {
                editor.Rows.Choose(index)
                return 3 ; DL_MOVECURSOR
            }
            return 1 ; DL_STOPCURSOR
        case 1159: ; DL_DROPPED
            from := editor.DragFrom, editor.DragFrom := 0
            if NativeMacroListMove(items, from, index)
                NativeMacroListRefreshRows(editor, index)
            else if from
                editor.Rows.Choose(from)
            NativeMacroListUpdateActions(editor)
            return 0
        case 1160: ; DL_CANCELDRAG
            if editor.DragFrom
                editor.Rows.Choose(editor.DragFrom)
            editor.DragFrom := 0
            NativeMacroListUpdateActions(editor)
            return 0
    }
}

AttachNativeMacroListDrag(editor)
{
    controls := editor.HasOwnProp("ListRows") ? editor.ListRows : [editor.Rows]
    for control in controls
        if !DllCall("comctl32\MakeDragList", "Ptr", control.Hwnd, "Int")
            return false
    editor.DragMessage := DllCall("user32\RegisterWindowMessageW", "WStr", "commctrl_DragListMsg", "UInt")
    if !editor.DragMessage
        return false
    editor.DragCallback := NativeMacroListDrag.Bind(editor)
    OnMessage(editor.DragMessage, editor.DragCallback, 1)
    return true
}

DetachNativeMacroListDrag(editor)
{
    if editor.DragMessage && IsObject(editor.DragCallback)
        OnMessage(editor.DragMessage, editor.DragCallback, 0)
    editor.DragMessage := 0, editor.DragCallback := 0, editor.DragFrom := 0
    if editor.HasOwnProp("DragList")
        editor.DragList := 0, editor.DragId := 0
}

OpenNativeMacroListEditor(panel)
{
    if !panel.Loaded || panel.PendingAction != "" || IsObject(panel.ListEditor)
        return
    spec := panel.HasOwnProp("Spec") ? panel.Spec.ListEditor : panel.Link.PanelSpec.ListEditor
    if spec.Version = 2
        return OpenNativeListV2Editor(panel)
    view := ReadNativeMacroListView(panel.Link, spec)
    if !IsObject(view)
    {
        UpdateNativeMacroPanelFeedback(panel, "The list is not ready. Try opening it again.")
        return
    }
    popup := 0
    try
    {
        popup := CreateGoldNativePrompt(panel.Gui, "tes3np - " spec.Title, 660, 620)
        editor := AddNativeMacroListEditorContent(popup, panel, spec, view, 604)
        panel.ListEditor := editor
        if !AttachNativeMacroListDrag(editor)
            throw Error("Could not initialize the native drag list.")
        popup.NativePromptHeight := editor.Height
        popup.NativePromptBackground.Move(, , , editor.Height - 4)
        popup.OnEvent("Escape", CloseNativeMacroListEditor.Bind(panel))
        popup.OnEvent("Close", CloseNativeMacroListEditor.Bind(panel))
        editor.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", panel.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", panel.Gui.Hwnd, "Int", 0)
        ShowGoldNativePrompt(popup)
        NativeMacroListRefreshRows(editor, 1)
    }
    catch
    {
        if IsObject(panel.ListEditor)
            CloseNativeMacroListEditor(panel)
        else if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        UpdateNativeMacroPanelFeedback(panel, "Could not open the list editor. Close and reopen the extension.")
    }
}

CloseNativeMacroListEditor(panel, *)
{
    if !panel.HasOwnProp("ListEditor") || !IsObject(panel.ListEditor)
        return
    ReleaseNativeMacroPendingLoading(panel)
    editor := panel.ListEditor
    panel.ListEditor := 0
    if editor.HasOwnProp("Version") && editor.Version = 2
        return CloseNativeListV2Editor(editor)
    editor.Closed := true
    try DetachNativeMacroListDrag(editor)
    ; Re-enable the modal owner before Windows chooses the next active window.
    if editor.ParentWasEnabled && DllCall("IsWindow", "Ptr", panel.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", panel.Gui.Hwnd, "Int", 1)
    try CloseGoldNativePrompt(editor.Gui)
}

ReadNativeMacroPanelSpec(folder)
{
    base := ReadNativeMacroPanelLayout(folder)
    if !IsObject(base)
        return 0
    path := folder "\panel.ini"
    try
    {
        layouts := IniRead(path, "Panel", "Layouts", "")
        if layouts = ""
            return base
        if !RegExMatch(layouts, "^[a-z][a-z0-9_]{0,15}(,[a-z][a-z0-9_]{0,15}){0,3}$")
            return 0
        variants := Map()
        for id in StrSplit(layouts, ",")
        {
            if id = "main" || variants.Has(id)
                return 0
            layout := ReadNativeMacroPanelLayout(folder, id)
            if !IsObject(layout) || layout.MaintenanceRestart != base.MaintenanceRestart
                || layout.ActiveRunRecovery != base.ActiveRunRecovery
                return 0
            variants[id] := layout
        }
        base.Layouts := variants
        NativeMacroListLaunchArguments(base)
        return base
    }
    catch
        return 0
}

ReadNativeMacroPanelLayout(folder, layout := "")
{
    try
    {
        if IniRead(folder "\macro.ini", "Macro", "PanelProtocol", "") != "1"
            return 0
        path := folder (layout = "" ? "\panel.ini" : "\panel-" layout ".ini")
        if !FileExist(path) || InStr(FileExist(path), "L") || FileGetSize(path) > 8192
            return 0
        count := IniRead(path, "Panel", "Fields", "")
        if layout = ""
        {
            if !RegExMatch(count, "^[0-8]$")
                return 0
        }
        else if !RegExMatch(count, "^([0-9]|1[0-2])$")
            return 0
        fields := [], seen := Map(), orderedCount := 0
        seen.CaseSense := "Off"
        Loop count + 0
        {
            section := "Field" A_Index
            id := IniRead(path, section, "Id", "")
            label := IniRead(path, section, "Label", "")
            if !RegExMatch(id, "^[a-z][a-z0-9_]{0,23}$") || seen.Has(id)
                || label = "" || !NativeMacroPanelText(label, 64)
                return 0
            seen[id] := true
            kind := IniRead(path, section, "Type", "text")
            suffix := IniRead(path, section, "Suffix", "")
            if !NativeMacroPanelText(suffix, 24) || (suffix != "" && kind != "text")
                return 0
            field := {Id: id, Label: label, Kind: kind, Suffix: suffix}
            if kind = "ordered-choice"
            {
                orderedCount += 1
                if orderedCount > 1
                    return 0
                choices := IniRead(path, section, "Choices", "")
                limit := IniRead(path, section, "MaxSelections", "")
                if !RegExMatch(choices, "^[0-9A-Z](,[0-9A-Z]){0,9}$") || !RegExMatch(limit, "^([1-9]|10)$")
                    return 0
                style := IniRead(path, section, "Style", "buttons")
                if style != "buttons" && style != "square-grid"
                    return 0
                field.Style := style
                field.Choices := StrSplit(choices, ",")
                field.Limit := limit + 0
                unique := Map()
                for choice in field.Choices
                {
                    if unique.Has(choice)
                        return 0
                    unique[choice] := true
                }
                if field.Limit > field.Choices.Length
                    return 0
            }
            else if kind = "event-grid"
            {
                orderedCount += 1
                if orderedCount > 1 || !ReadNativeMacroGridSpec(path, section, field)
                    return 0
            }
            else if kind != "text"
                return 0
            fields.Push(field)
        }
        extra := IniRead(path, "Panel", "ExtraAction", "")
        if extra != "" && !NativeMacroPanelText(extra, 22)
            return 0
        intro := ReadNativeMacroPanelIntro(path)
        if !IsObject(intro)
            return 0
        fieldsHeading := IniRead(path, "Panel", "FieldsHeading", "")
        if !NativeMacroPanelText(fieldsHeading, 64)
            return 0
        windowTitle := IniRead(path, "Panel", "WindowTitle", "Macro")
        windowHeading := IniRead(path, "Panel", "WindowHeading", "")
        windowWidth := IniRead(path, "Panel", "WindowWidth", "680")
        windowHeight := IniRead(path, "Panel", "WindowHeight", "auto")
        minWidth := fields.Length ? 600 : 360
        if windowTitle = "" || !NativeMacroPanelText(windowTitle, 64) || !NativeMacroPanelText(windowHeading, 100)
            || !RegExMatch(windowWidth, "^[0-9]{3}$") || windowWidth + 0 < minWidth || windowWidth + 0 > 900
            return 0
        if windowHeight != "auto" && (!RegExMatch(windowHeight, "^[0-9]{3,4}$")
            || windowHeight + 0 < 160 || windowHeight + 0 > 1200)
            return 0
        minHeight := windowHeight = "auto" ? 0 : windowHeight + 0
        bodySpec := layout = "" ? ReadNativeMacroBody(folder, fields) : ReadNativeMacroBodyLayout(folder, fields, layout)
        if !IsObject(bodySpec) || (!fields.Length && !bodySpec.Custom)
            return 0
        actionSpec := ReadNativeMacroPanelActions(path, extra, !fields.Length)
        if !IsObject(actionSpec)
            return 0
        listEditor := ReadNativeMacroListEditorSpec(path, actionSpec.Items)
        if !IsObject(listEditor)
            return 0
        bodyPath := folder (layout = "" ? "\body.ini" : "\body-" layout ".ini")
        if FileExist(bodyPath) && RegExMatch(IniRead(bodyPath), "im)^ListPropertyEditor\r?$")
        {
            if !listEditor.Enabled || listEditor.Version != 2
                return 0
            propertyContent := ReadNativeListPropertyContent(bodyPath)
            if !IsObject(propertyContent)
                return 0
            listEditor.PropertyContent := propertyContent
        }
        if FileExist(bodyPath) && RegExMatch(IniRead(bodyPath), "im)^ListModalComposition\r?$")
        {
            if !listEditor.Enabled || listEditor.Version != 2 || !listEditor.HasOwnProp("Content")
                || !listEditor.HasOwnProp("PropertyContent")
                return 0
            composition := ReadNativeListComposition(bodyPath)
            if !IsObject(composition)
                return 0
            listEditor.Composition := composition
        }
        boundId := IniRead(path, "ListEditor", "Field", "")
        if boundId != ""
        {
            if !listEditor.Enabled || listEditor.Version != 2
                return 0
            bound := 0
            for field in fields
                if field.Id == boundId && field.Kind = "text"
                    bound := field
            if !IsObject(bound)
                return 0
            bound.ListEditorField := true
            description := IniRead(path, "ListEditor", "FieldDescription", "")
            if !NativeMacroPanelText(description, 160)
                return 0
            bound.Description := description
            listEditor.BoundField := bound
        }
        else if IniRead(path, "ListEditor", "FieldDescription", "") != ""
            return 0
        buttonLayout := IniRead(path, "Panel", "ButtonLayout", "fill")
        buttonWidth := IniRead(path, "Panel", "ButtonWidth", "96")
        buttonHeight := IniRead(path, "Panel", "ButtonHeight", "44")
        if !RegExMatch(buttonLayout, "^(fill|left|center|right)$")
            || !RegExMatch(buttonWidth, "^[0-9]{2,3}$") || buttonWidth + 0 < 80 || buttonWidth + 0 > 300
            || !RegExMatch(buttonHeight, "^[0-9]{2,3}$") || buttonHeight + 0 < 32 || buttonHeight + 0 > 100
            return 0
        if actionSpec.Legacy && (buttonLayout != "fill" || buttonWidth != "96" || buttonHeight != "44")
            return 0
        if IniRead(folder "\macro.ini", "Macro", "ExistingSessionProtocol", "") != ""
            && IniRead(folder "\macro.ini", "Macro", "SessionProtocol", "") != "1"
            return 0
        overlayVersion := IniRead(folder "\macro.ini", "Macro", "OverlayProtocol", "")
        overlaySpec := 0
        if overlayVersion != ""
        {
            if overlayVersion != "1" || IniRead(folder "\macro.ini", "Macro", "SessionProtocol", "") != "1"
                return 0
            overlaySpec := ReadNativeMacroOverlaySpec(path)
            if !IsObject(overlaySpec)
                return 0
        }
        maintenance := IniRead(folder "\macro.ini", "Macro", "MaintenanceRestartProtocol", "")
        if maintenance != "" && (maintenance != "1" || IniRead(folder "\macro.ini", "Macro", "SessionProtocol", "") != "1")
            return 0
        activeRun := IniRead(folder "\macro.ini", "Macro", "ActiveRunRecoveryProtocol", "")
        if activeRun != "" && (activeRun != "1" || maintenance != "1"
            || IniRead(folder "\macro.ini", "Macro", "ExistingSessionProtocol", "") != "1"
            || IniRead(path, "ExistingSession", "Mode", "prompt") != "direct")
            return 0
        return {Fields: fields, ExtraAction: extra, Intro: intro, FieldsHeading: fieldsHeading,
            WindowTitle: windowTitle, WindowHeading: windowHeading, WindowWidth: windowWidth + 0,
            MinHeight: minHeight, ButtonLayout: buttonLayout, ButtonWidth: buttonWidth + 0, ButtonHeight: buttonHeight + 0,
            Actions: actionSpec.Items, LegacyActions: actionSpec.Legacy, BodySpec: bodySpec, OverlaySpec: overlaySpec,
            MaintenanceRestart: maintenance = "1", ActiveRunRecovery: activeRun = "1", ListEditor: listEditor}
    }
    catch
        return 0
}

ReadNativeMacroBody(folder, fields)
{
    return ReadNativeMacroBodyLayout(folder, fields)
}

NativeListV2DefaultPropertyContent()
{
    copy := Map("Title", "Edit event", "Help", "Properties - double-click to edit",
        "NameLabel", "Display name", "NameDefault", "Original event name",
        "DefaultSuffix", "(default)", "RouteHelp", "Double-click a step to edit its delay. * = custom delay.",
        "DefaultOnly", "The current route can use its default order only.", "Stale", "The saved order needs review. Restore its default order to continue.",
        "OpenFailed", "Could not open event properties.", "Required", "Enter the required property value.",
        "RestoreFirst", "Restore the default order before applying.", "InvalidOrder", "The ordered property is invalid.",
        "InvalidText", "Use single-line values within the field limits.", "DataLimit", "The list exceeds its data limit. Shorten this property.",
        "EditProperty", "Edit selected property", "MoveUp", "Move up",
        "MoveDown", "Move down", "EditStep", "Edit step",
        "RemoveStep", "Remove selected step", "ResetTimed", "Restore default route and step delays",
        "ResetOrder", "Restore default order", "Apply", "Apply event",
        "Cancel", "Cancel")
    return {Copy: copy, RouteOrder: ["route-up", "route-down", "edit-step"], FooterOrder: ["ok", "cancel"]}
}

ReadNativeListPropertyContent(path)
{
    section := "ListPropertyEditor"
    if IniRead(path, section, "Version", "") != "1"
        return 0
    content := NativeListV2DefaultPropertyContent()
    declaredCopy := Map()
    for key, fallback in content.Copy
    {
        value := IniRead(path, section, key, "")
        limit := (key = "Title" || key = "NameLabel" || key = "NameDefault" || key = "DefaultSuffix") ? 64 : 128
        if (key = "EditProperty" || key = "MoveUp" || key = "MoveDown" || key = "EditStep"
            || key = "RemoveStep" || key = "ResetTimed" || key = "ResetOrder" || key = "Apply" || key = "Cancel")
            limit := 48
        if value = "" || !NativeMacroPanelText(value, limit)
            return 0
        declaredCopy[key] := value
    }
    content.Copy := declaredCopy
    for group in [["RouteOrder", content.RouteOrder], ["FooterOrder", content.FooterOrder]]
    {
        keys := StrSplit(IniRead(path, section, group[1], ""), ",")
        if keys.Length != group[2].Length
            return 0
        seen := Map()
        for key in keys
        {
            allowed := false
            for candidate in group[2]
                if key == candidate
                    allowed := true
            if !allowed || seen.Has(key)
                return 0
            seen[key] := true
        }
        if group[1] = "RouteOrder"
            content.RouteOrder := keys
        else
            content.FooterOrder := keys
    }
    return content
}

NativeListV2PropertyButtons(content, keys, timed := true)
{
    captions := Map("edit-property", "EditProperty", "route-up", "MoveUp", "route-down", "MoveDown",
        "edit-step", "EditStep", "route-remove", "RemoveStep", "reset-timed", "ResetTimed",
        "reset-route", "ResetOrder", "ok", "Apply", "cancel", "Cancel")
    definitions := []
    for key in keys
    {
        if key = "edit-step" && !timed
            continue
        definitions.Push([key = "reset-timed" ? "reset-route" : key, content.Copy[captions[key]]])
    }
    return definitions
}

NativeListV2DefaultComposition()
{
    return {Copy: Map("DetailTitle", "Edit property", "DefaultPrefix", "Default:",
        "RestoreDefault", "Restore default", "RestoreName", "Restore original name",
        "DetailApply", "Apply", "DetailCancel", "Cancel",
        "DetailRange", "Enter a value within the allowed range.", "DetailInvalid", "Enter a valid value within the allowed range.",
        "DetailOpenFailed", "Could not open the property editor.", "StepLabel", "Delay after step (ms)",
        "ListHint", "Changes are not saved. Check the selected list and its events before applying.", "ListDataLimit", "The list exceeds its data limit. Shorten a property or remove an event.",
        "ListNotReady", "The list is not ready. Try opening it again.", "ListOpenFailed", "Could not open the list editor. Close and reopen the extension.",
        "BoundInvalid", "Use a single-line value.", "Applying", "Applying...",
        "SendFailed", "Could not send the request. Try again.", "Waiting", "Waiting for extension status. Close and reopen if needed.",
        "Pending", "Request pending. Close and reopen, or Stop and Run if needed.", "Applied", "Lists updated. Save settings to apply."),
        ListOrder: ["title", "overview", "shortcuts", "lists", "choice", "actions", "field", "feedback", "footer"],
        PropertyOrder: ["title", "summary", "help", "properties", "property-actions", "route", "feedback", "footer"],
        DetailOrder: ["title", "context", "label", "default", "input", "restore", "feedback", "footer"],
        DetailFooter: ["ok", "cancel"],
        RowActions: ["edit", "remove"]}
}

NativeListV2Composition(spec)
{
    return spec.HasOwnProp("Composition") ? spec.Composition : NativeListV2DefaultComposition()
}

NativeListV2ContentCopy(editor, key, fallback)
{
    if editor.HasOwnProp("Spec") && editor.Spec.HasOwnProp("Composition")
        return editor.Spec.Composition.Copy[key]
    return fallback
}

ReadNativeListComposition(path)
{
    section := "ListModalComposition"
    if IniRead(path, section, "Version", "") != "1"
        return 0
    result := NativeListV2DefaultComposition(), declaredCopy := Map()
    for key, fallback in result.Copy
    {
        value := IniRead(path, section, key, "")
        limit := (key = "DetailTitle" || key = "DefaultPrefix" || key = "StepLabel") ? 64
            : (key = "RestoreDefault" || key = "RestoreName" || key = "DetailApply" || key = "DetailCancel") ? 48 : 128
        if value = "" || !NativeMacroPanelText(value, limit)
            return 0
        declaredCopy[key] := value
    }
    if !RegExMatch(declaredCopy["StepLabel"], " \(ms\)$")
        return 0
    result.Copy := declaredCopy
    for key in ["ListOrder", "PropertyOrder", "DetailOrder", "DetailFooter", "RowActions"]
    {
        declared := StrSplit(IniRead(path, section, key, ""), ","), allowed := result.%key%, seen := Map()
        if declared.Length != allowed.Length
            return 0
        for index, token in declared
        {
            found := false
            for candidate in allowed
                if token == candidate
                    found := true
            if !found || seen.Has(token)
                return 0
            seen[token] := index
        }
        ; Keep the dependency edges required by shared native control setup.
        if key = "ListOrder" && (seen["lists"] > seen["choice"] || seen["choice"] > seen["actions"]
            || seen["choice"] > seen["feedback"] || seen["actions"] > seen["feedback"] || seen["field"] > seen["feedback"] || seen["feedback"] > seen["footer"])
            return 0
        if key = "PropertyOrder" && (seen["properties"] > seen["property-actions"] || seen["route"] > seen["feedback"])
            return 0
        result.%key% := declared
    }
    return result
}

NativeListV2DetailButtons(composition, keys, timing)
{
    definitions := []
    for key in keys
    {
        caption := key = "default" ? (timing ? "RestoreDefault" : "RestoreName")
            : (key = "ok" ? "DetailApply" : "DetailCancel")
        definitions.Push([key, composition.Copy[caption]])
    }
    return definitions
}

ReadNativeMacroBodyLayout(folder, fields, layout := "")
{
    path := folder (layout = "" ? "\body.ini" : "\body-" layout ".ini")
    if !FileExist(path)
        return {Custom: false, Controls: []}
    if InStr(FileExist(path), "L") || FileGetSize(path) > 16384
        return 0
    count := IniRead(path, "Body", "Controls", "")
    if !RegExMatch(count, "^([0-9]|1[0-9]|2[0-4])$")
        return 0
    controls := [], fieldMap := Map(), seen := Map(), bindings := Map()
    for field in fields
        fieldMap[field.Id] := field
    Loop count + 0
    {
        section := "Control" A_Index
        kind := IniRead(path, section, "Type", "")
        options := IniRead(path, section, "Options", "")
        if options != "" && options != "Center"
            return 0
        gap := IniRead(path, section, "Gap", "8")
        if !RegExMatch(gap, "^([0-9]|[12][0-9]|3[0-2])$")
            return 0
        block := {Kind: kind, Centered: options = "Center", Gap: gap + 0}
        if kind = "field"
        {
            id := IniRead(path, section, "Field", "")
            if !fieldMap.Has(id) || seen.Has(id)
                return 0
            seen[id] := true
            block.Field := fieldMap[id]
        }
        else if kind = "text"
        {
            style := IniRead(path, section, "Style", "body")
            binding := IniRead(path, section, "Bind", "")
            copy := IniRead(path, section, "Text", "")
            if (style != "title" && style != "heading" && style != "body" && style != "status")
                || !NativeMacroPanelText(copy, 280)
                || (binding != "" && binding != "name" && binding != "status" && binding != "message")
                || (binding = "" && copy = "") || (binding != "" && copy != "")
                || (binding != "" && bindings.Has(binding))
                return 0
            if binding != ""
                bindings[binding] := true
            block.Style := style, block.Binding := binding, block.Copy := copy
        }
        else
            return 0
        controls.Push(block)
    }
    if seen.Count != fields.Length
        return 0
    return {Custom: true, Controls: controls}
}

ReadNativeMacroPanelActions(path, extra, zeroFields := false)
{
    count := IniRead(path, "Panel", "Buttons", Chr(1))
    items := []
    if count = Chr(1)
    {
        if zeroFields
            return 0 ; Explicit footer (including Buttons=0) for a field-free body.
        items.Push({Id: "save", Caption: "Save settings", Action: "save"})
        if extra != ""
            items.Push({Id: "extra", Caption: extra, Action: "extra"})
        items.Push({Id: "close", Caption: "Close", Action: "close"})
        return {Items: items, Legacy: true}
    }
    if !RegExMatch(count, "^[0-6]$") || extra != ""
        return 0
    seen := Map()
    seen.CaseSense := "Off"
    Loop count + 0
    {
        section := "Button" A_Index
        id := IniRead(path, section, "Id", "")
        caption := IniRead(path, section, "Caption", "")
        action := IniRead(path, section, "Action", "command")
        if !RegExMatch(id, "^[a-z][a-z0-9_]{0,23}$") || seen.Has(id)
            || caption = "" || !NativeMacroPanelText(caption, 32)
            || (action != "save" && action != "extra" && action != "close" && action != "command")
            return 0
        seen[id] := true
        items.Push({Id: id, Caption: caption, Action: action})
    }
    return {Items: items, Legacy: false}
}

ReadNativeMacroPanelIntro(path)
{
    heading := IniRead(path, "Intro", "Heading", "")
    count := IniRead(path, "Intro", "Paragraphs", "0")
    if !RegExMatch(count, "^[0-5]$") || !NativeMacroPanelText(heading, 64)
        return 0
    paragraphs := []
    Loop count + 0
    {
        copy := IniRead(path, "Intro", "Paragraph" A_Index, "")
        if copy = "" || !NativeMacroPanelText(copy, 280)
            return 0
        paragraphs.Push(copy)
    }
    return {Heading: heading, Paragraphs: paragraphs}
}

; Measure each paragraph using the same wrapping and font as other gold prompts.
AddNativeMacroPanelIntro(panel, intro, y, contentWidth := 624)
{
    if intro.Heading = "" && !intro.Paragraphs.Length
        return y
    if intro.Heading != ""
    {
        SetAccessibleTextFont(panel, "s12 Bold cC5A45C", LauncherThemeFont())
        y += 24 + AddGoldPromptCopy(panel, 28, y, contentWidth, 24, intro.Heading) + 4
    }
    SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
    for copy in intro.Paragraphs
        y += 20 + AddGoldPromptCopy(panel, 28, y, contentWidth, 20, copy) + 5
    return y + 8
}

NativeMacroPanelLink(item)
{
    global MacroSessionLinks
    if !MacroProcessRunning(item)
        return 0
    pid := DllCall("GetProcessId", "Ptr", item.ProcessHandle, "UInt")
    if !pid || !MacroSessionLinks.Has(pid)
        return 0
    link := MacroSessionLinks[pid]
    if !MacroSessionLinkAlive(link) || !link.HasOwnProp("PanelSpec") || !IsObject(link.PanelSpec)
        || !ProcessCreationStamp(item.ProcessHandle)
        || ProcessCreationStamp(item.ProcessHandle) != ProcessCreationStamp(link.Handle)
        return 0
    return link
}

ReadNativeMacroPanelView(link)
{
    try return ParseNativeMacroPanelSnapshot(ReadNativeMacroPanelSnapshot(link.Folder "\panel-view.ini"), link)
    catch
        return 0
}

; Capture at most one complete 8192-byte publication from one open handle.
; All fields and grid controls below are decoded from this same snapshot.
ReadNativeMacroPanelSnapshot(path)
{
    try
    {
        stream := FileOpen(path, "r", "CP0")
        try
        {
            stream.Pos := 0
            bytes := Buffer(8193, 0)
            count := stream.RawRead(bytes, 8193)
            if !count || count > 8192 || !stream.AtEOF
                return 0
        }
        finally stream.Close()
        offset := 0, encoding := "CP0", unit := 1
        if count >= 2 && NumGet(bytes, 0, "UShort") = 0xFEFF
            offset := 2, encoding := "UTF-16", unit := 2
        else if count >= 3 && NumGet(bytes, 0, "UChar") = 0xEF
            && NumGet(bytes, 1, "UChar") = 0xBB && NumGet(bytes, 2, "UChar") = 0xBF
            offset := 3, encoding := "UTF-8"
        length := count - offset
        if !length || Mod(length, unit)
            return 0
        ; Reject embedded NULs before decoding (StrGet can truncate at NUL).
        Loop length // unit
            if !NumGet(bytes, offset + (A_Index - 1) * unit, unit = 2 ? "UShort" : "UChar")
                return 0
        return ParseNativeMacroPanelIni(StrGet(bytes.Ptr + offset, length // unit, encoding))
    }
    catch
        return 0
}

ParseNativeMacroPanelIni(raw)
{
    sections := Map(), current := ""
    sections.CaseSense := "Off"
    for line in StrSplit(raw, Chr(10))
    {
        line := Trim(line, " " Chr(9) Chr(13))
        if line = "" || SubStr(line, 1, 1) = ";"
            continue
        if RegExMatch(line, "^\[([A-Za-z][A-Za-z0-9_.]{0,63})\]$", &match)
        {
            current := match[1]
            if sections.Has(current)
                return 0
            entries := Map()
            entries.CaseSense := "Off"
            sections[current] := entries
            continue
        }
        if current = "" || !RegExMatch(line, "^([A-Za-z][A-Za-z0-9_]{0,23})[ \t]*=(.*)$", &match)
            return 0
        entries := sections[current]
        if entries.Has(match[1])
            return 0
        value := Trim(match[2], " " Chr(9))
        quote := SubStr(value, 1, 1)
        if StrLen(value) >= 2 && (quote = Chr(34) || quote = "'") && SubStr(value, -1) = quote
            value := SubStr(value, 2, StrLen(value) - 2)
        entries[match[1]] := value
    }
    return sections
}

NativeMacroPanelSnapshotValue(snapshot, section, key, fallback)
{
    return snapshot.Has(section) ? snapshot[section].Get(key, fallback) : fallback
}

ParseNativeMacroPanelSnapshot(snapshot, link)
{
    try
    {
        if !IsObject(snapshot)
            return 0
        ack := NativeMacroPanelSnapshotValue(snapshot, "Panel", "Ack", "")
        status := NativeMacroPanelSnapshotValue(snapshot, "Panel", "Status", "")
        message := NativeMacroPanelSnapshotValue(snapshot, "Panel", "Message", "")
        if !RegExMatch(ack, "^(0|[1-9][0-9]{0,8})$") || ack + 0 > link.PanelSerial
            || !NativeMacroPanelText(status, 120) || !NativeMacroPanelText(message, 120)
            return 0
        spec := link.PanelSpec, layout := "main", title := ""
        if spec.HasOwnProp("Layouts")
        {
            layout := NativeMacroPanelSnapshotValue(snapshot, "Panel", "Layout", "main")
            if layout != "main"
            {
                if !spec.Layouts.Has(layout)
                    return 0
                spec := spec.Layouts[layout]
            }
            title := NativeMacroPanelSnapshotValue(snapshot, "Panel", "Title", "")
            if !NativeMacroPanelText(title, 100)
                return 0
        }
        values := Map(), grids := Map()
        for field in spec.Fields
        {
            value := NativeMacroPanelSnapshotValue(snapshot, "Values", field.Id, Chr(1))
            if field.Kind = "event-grid"
            {
                gridState := ParseNativeMacroGridView(snapshot, field)
                if !IsObject(gridState)
                    return 0
                grids[field.Id] := gridState
            }
            if !NativeMacroPanelText(value, 80)
                return 0
            if field.Kind = "ordered-choice" && !IsObject(ParseNativeMacroChoices(field, value))
                return 0
            values[field.Id] := value
        }
        return {Ack: ack + 0, Status: status, Message: message, Values: values, Grids: grids,
            Spec: spec, Layout: layout, Title: title}
    }
    catch
        return 0
}

ParseNativeMacroChoices(field, value)
{
    selected := []
    if value == ""
        return selected
    seen := Map()
    for token in StrSplit(value, ",")
    {
        choice := Trim(token)
        found := false
        for option in field.Choices
            if option == choice
                found := true
        if !found || seen.Has(choice) || selected.Length >= field.Limit
            return 0
        seen[choice] := true
        selected.Push(choice)
    }
    return selected
}

NativeMacroChoicesText(selected)
{
    value := ""
    for choice in selected
        value .= (value == "" ? "" : ", ") choice
    return value
}

ToggleNativeMacroChoiceValue(field, value, choice)
{
    selected := ParseNativeMacroChoices(field, value)
    if !IsObject(selected)
        return value
    for index, option in selected
        if option == choice
        {
            selected.RemoveAt(index)
            return NativeMacroChoicesText(selected)
        }
    if selected.Length >= field.Limit
        return value
    for option in field.Choices
        if option == choice
        {
            selected.Push(choice)
            return NativeMacroChoicesText(selected)
        }
    return value
}

NativeMacroChoiceGridPlan(count, minWidth, buttonHeight, contentWidth := 312)
{
    columns := Max(1, Min(3, Floor((contentWidth + 6) / (minWidth + 6))))
    width := Floor((contentWidth - (columns - 1) * 6) / columns)
    return {Columns: columns, Width: width, Height: Ceil(count / columns) * (buttonHeight + 6) + 4}
}

NativeMacroSquareGridPlan(count, minSize, contentWidth := 312)
{
    ; Keep a measured square hit target in the right column.
    columns := Max(1, Min(5, Floor((contentWidth + 6) / (minSize + 6))))
    size := Floor((contentWidth - (columns - 1) * 6) / columns)
    return {Columns: columns, Width: size, CellHeight: size,
        Height: Ceil(count / columns) * (size + 6) + 4}
}

RefreshNativeMacroPicker(picker, enabled)
{
    global ButtonFaces
    selected := ParseNativeMacroChoices(picker.Field, picker.Edit.Value)
    if !IsObject(selected)
        selected := []
    for choice, button in picker.Buttons
    {
        position := 0
        for index, option in selected
            if option == choice
                position := index
        quick := picker.Field.Style = "square-grid"
        caption := quick ? choice : choice (position ? " (" position ")" : "")
        changed := false
        if button.Text != caption
        {
            button.Text := caption
            changed := true
        }
        if quick && ButtonFaces.Has(button.Hwnd)
        {
            face := ButtonFaces[button.Hwnd]
            if face.SquareSelected != !!position
            {
                face.SquareSelected := !!position
                changed := true
            }
        }
        allowed := enabled && (position || selected.Length < picker.Field.Limit)
        if button.Enabled != !!allowed
        {
            button.Enabled := !!allowed
            changed := true
        }
        if changed
            DllCall("InvalidateRect", "Ptr", button.Hwnd, "Ptr", 0, "Int", 0)
    }
}

ToggleNativeMacroChoice(id, choice, *)
{
    global NativeMacroPanel
    if !IsObject(NativeMacroPanel)
        return
    panel := NativeMacroPanel
    if !panel.Loaded || panel.PendingAction != "" || !panel.Pickers.Has(id)
        return
    picker := panel.Pickers[id]
    if !picker.Edit.Enabled
        return
    picker.Edit.Value := ToggleNativeMacroChoiceValue(picker.Field, picker.Edit.Value, choice)
    RefreshNativeMacroPicker(picker, true)
}

SetNativeMacroPanelFieldsEnabled(panel, enabled)
{
    for id, edit in panel.Edits
        if edit.Enabled != enabled
            edit.Enabled := enabled
    for id, picker in panel.Pickers
        if picker.Field.Kind = "event-grid"
            RefreshNativeMacroEventGrid(picker, enabled)
        else
            RefreshNativeMacroPicker(picker, enabled)
}

NativeMacroStatusHeight(control, caption)
{
    control.GetPos(, , &width)
    scale := control.Gui.HasOwnProp("OwnedContentScale") ? control.Gui.OwnedContentScale : 1.0
    lineHeight := MeasureAccessibleSingleLineText(control, "Ag").Height
    return Max(lineHeight, MeasureAccessibleWrappedText(control, caption, width)) + Max(4, Round(6 * scale))
}

UpdateNativeMacroPanelStatus(panel, caption)
{
    status := panel.Status
    if !IsObject(status) || status.Text = caption
        return
    gui := panel.Gui
    status.GetPos(, , , &oldHeight)
    height := NativeMacroStatusHeight(status, caption)
    SetNativeGoldCaption(status, caption)
    delta := height - oldHeight
    if !delta
        return
    ; Move only controls after the status. The title, settings values,
    ; selection state, pending actions and focus remain untouched.
    status.Move(, , , height)
    for control in panel.Body
    {
        control.GetPos(, &cy)
        control.Move(, cy + delta)
    }
    scale := gui.HasOwnProp("OwnedContentScale") ? gui.OwnedContentScale : 1.0
    if !gui.HasOwnProp("NativeMacroContentHeight")
        gui.NativeMacroContentHeight := gui.NativePromptHeight
    gui.NativeMacroContentHeight += delta / scale
    minimum := gui.HasOwnProp("NativeMacroMinHeight") ? gui.NativeMacroMinHeight : 0
    gui.NativePromptHeight := Max(gui.NativeMacroContentHeight, minimum)
    gui.NativePromptBackground.Move(, , , Max(1, Round((gui.NativePromptHeight - 4) * scale)))
    if !DllCall("IsWindowVisible", "Ptr", gui.Hwnd)
        return
    ; Keep the current display scale unless the longer message needs more
    ; room than the monitor provides. Resize without reopening or activating.
    fit := Min(scale, GetOwnedMenuFitScale(gui.NativePromptBackdrop,
        gui.NativePromptWidth, gui.NativePromptHeight))
    if fit < scale - 0.001
        ScaleOwnedMenuContent(gui, fit)
    scale := gui.HasOwnProp("OwnedContentScale") ? gui.OwnedContentScale : 1.0
    width := Round(gui.NativePromptWidth * scale)
    height := Round(gui.NativePromptHeight * scale)
    WinGetPos(&x, &y, &oldWidth, &oldHeight, "ahk_id " gui.Hwnd)
    monitor := MonitorFromPoint(x + oldWidth // 2, y + oldHeight // 2)
    MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
    WinMove(Max(left, Min(right - width, x)), Max(top, Min(bottom - height, y)),
        width, height, "ahk_id " gui.Hwnd)
    SyncDynamicButtonGeometry()
}

; Shared native extension input: enlarge the theme font independently of
; label size and reserve room for its actual accessible glyph height.
AddNativeMacroPanelEdit(panel, y, minHeight, readOnly := false, contentWidth := 624)
{
    columnWidth := contentWidth // 2
    edit := AddThemedEdit(panel, "x" (28 + columnWidth) " y" y " w" (contentWidth - columnWidth) " h" minHeight " Limit80 -Multi"
        (readOnly ? " +ReadOnly" : ""))
    SetAccessibleTextFont(edit, "s14 Norm c382314", LauncherThemeFont())
    height := Max(minHeight, MeasureAccessibleSingleLineText(edit, "Ag").Height + 10)
    edit.Move(, , , height)
    return edit
}

; Optional fixed suffix: native static text shares the input's parchment
; palette, but is not editable, serialized, or included in panel requests.
AddNativeMacroFieldSuffix(panel, edit, caption)
{
    edit.GetPos(&x, &y, &width, &height)
    SetAccessibleTextFont(panel, "s10 Norm c382314", LauncherThemeFont())
    suffix := AddGoldPromptText(panel, "x" x " y" y " w" width " h" height " BackgroundE2CEA2 +0x200 +Border", caption, true)
    extent := MeasureAccessibleSingleLineText(suffix, caption)
    suffixWidth := extent.Width + 16
    minEditWidth := Max(MeasureAccessibleSingleLineText(edit, "0000").Width,
        MeasureAccessibleSingleLineText(edit, "1440").Width) + 20
    if width >= suffixWidth + minEditWidth
    {
        height := Max(height, extent.Height + 10)
        edit.Move(x, y, width - suffixWidth, height)
        suffix.Move(x + width - suffixWidth, y, suffixWidth, height)
    }
    else
    {
        ; Very large accessibility fonts may need a second, attached row.
        ; Keep the edit's full width rather than clipping either caption.
        suffixHeight := Max(extent.Height + 10, MeasureAccessibleWrappedText(suffix, caption, Max(1, width - 12)) + 10)
        ; SS_CENTERIMAGE would force a single line; allow wrapping here.
        style := DllCall("GetWindowLongW", "Ptr", suffix.Hwnd, "Int", -16, "Int")
        DllCall("SetWindowLongW", "Ptr", suffix.Hwnd, "Int", -16, "Int", style & ~0x200)
        suffix.Move(x, y + height, width, suffixHeight)
        height += suffixHeight
    }
    edit.NativeMacroSuffixControl := suffix
    return height
}

NativeMacroPanelActionPlan(count, contentWidth, minWidth, buttonHeight, legacy := false, layout := "fill", preferredWidth := 96)
{
    if !count
        return {Positions: [], Height: 0}
    compact := !legacy && layout != "fill"
    if compact
        minWidth := Max(minWidth, preferredWidth)
    if legacy
        columns := minWidth > (contentWidth - 36) // 3 ? 1 : 3
    else
        columns := Max(1, Min(count, 3, Floor((contentWidth + 18) / (minWidth + 18))))
    width := compact ? Min(contentWidth, minWidth) : Floor((contentWidth - (columns - 1) * 18) / columns)
    positions := []
    Loop count
    {
        index := A_Index - 1
        row := index // columns
        column := Mod(index, columns)
        if legacy && columns = 3 && count = 2 && index = 1
            column := 2
        offset := 0
        if compact
        {
            rowCount := Min(columns, count - row * columns)
            remaining := contentWidth - rowCount * width - (rowCount - 1) * 18
            offset := layout = "center" ? remaining // 2 : layout = "right" ? remaining : 0
        }
        positions.Push({X: 28 + offset + column * (width + 18), Y: row * (buttonHeight + 8),
            Width: width, Height: buttonHeight})
    }
    return {Positions: positions, Height: Ceil(count / columns) * (buttonHeight + 8) - 8}
}

AddNativeMacroPanelActions(panel, spec, y, contentWidth)
{
    global ButtonFaces
    controls := [], byId := Map(), buttonHeight := spec.ButtonHeight, minWidth := 0
    for actionSpec in spec.Actions
    {
        button := AddStyledButton(panel, 28, y, 196, 44, actionSpec.Caption,
            DispatchNativeMacroPanelAction.Bind(actionSpec.Id))
        button.Enabled := actionSpec.Action = "close"
        extent := MeasureAccessibleSingleLineText(button, button.Text)
        buttonHeight := Max(buttonHeight, extent.Height + 12)
        minWidth := Max(minWidth, extent.Width + 20)
        controls.Push(button)
        byId[actionSpec.Id] := {Spec: actionSpec, Control: button}
    }
    plan := NativeMacroPanelActionPlan(controls.Length, contentWidth, minWidth, buttonHeight, spec.LegacyActions, spec.ButtonLayout, spec.ButtonWidth)
    if !spec.LegacyActions
    {
        for index, button in controls
        {
            position := plan.Positions[index]
            if minWidth > position.Width
                ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
            height := MeasureAccessibleWrappedText(button, button.Text, Max(1, position.Width - 20)) + 12
            buttonHeight := Max(buttonHeight, height)
        }
        plan := NativeMacroPanelActionPlan(controls.Length, contentWidth, minWidth, buttonHeight, spec.LegacyActions, spec.ButtonLayout, spec.ButtonWidth)
    }
    for index, button in controls
    {
        position := plan.Positions[index]
        MoveStyledButton(button, position.X, y + position.Y, position.Width, position.Height)
    }
    return {Controls: controls, ById: byId, Height: plan.Height}
}

SetNativeMacroPanelActionsEnabled(panel, enabled)
{
    for id, actionButton in panel.ActionButtons
    {
        allowed := !!(enabled || actionButton.Spec.Action = "close")
        if actionButton.Control.Enabled != allowed
            actionButton.Control.Enabled := allowed
    }
}

DispatchNativeMacroPanelAction(id, *)
{
    global NativeMacroPanel
    if !IsObject(NativeMacroPanel) || !NativeMacroPanel.ActionButtons.Has(id)
        return
    actionButton := NativeMacroPanel.ActionButtons[id]
    if !actionButton.Control.Enabled
        return
    action := actionButton.Spec.Action
    spec := NativeMacroPanel.HasOwnProp("Spec") ? NativeMacroPanel.Spec : NativeMacroPanel.Link.PanelSpec
    if action = "command" && NativeMacroListEditorEnabled(spec)
        && id == spec.ListEditor.Button
    {
        OpenNativeMacroListEditor(NativeMacroPanel)
        return
    }
    if action = "close"
        CloseNativeMacroPanel()
    else if action = "command"
        SendNativeMacroPanelCommand("button", "", id)
    else
        SendNativeMacroPanelCommand(action)
}

AddNativeMacroBodyField(panel, field, y, contentWidth, edits, pickers, centered := false)
{
    global ButtonFaces
    if field.HasOwnProp("ListEditorField") && field.ListEditorField
    {
        edit := panel.Add("Edit", "x28 y" y " w1 h1 Hidden Limit80 -Multi", "")
        edit.Enabled := false
        edits[field.Id] := edit
        return y
    }
    columnWidth := contentWidth // 2
    editX := 28 + columnWidth
    editWidth := contentWidth - columnWidth
    labelWidth := columnWidth - 12
    if field.Kind = "event-grid"
    {
        picker := AddNativeMacroEventGrid(panel, field, &y, contentWidth)
        edits[field.Id] := picker.Edit
        pickers[field.Id] := picker
        return y
    }
    SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
    label := AddGoldPromptText(panel, "x28 y" (y + 4) " w" labelWidth " BackgroundTrans +Wrap", field.Label, centered)
    label.GetPos(, , , &lh)
    height := Max(34, lh + 8, MeasureAccessibleSingleLineText(label, "Ag").Height + 10)
    edit := AddNativeMacroPanelEdit(panel, y, height, field.Kind = "ordered-choice", contentWidth)
    edit.Enabled := false
    edits[field.Id] := edit
    edit.GetPos(, , , &height)
    if field.HasOwnProp("Suffix") && field.Suffix != ""
        height := AddNativeMacroFieldSuffix(panel, edit, field.Suffix)
    y += height + 10
    if field.Kind = "ordered-choice"
    {
        quick := field.Style = "square-grid"
        buttons := Map(), buttonHeight := 34, minWidth := quick ? 40 : 72
        for choice in field.Choices
        {
            button := AddStyledButton(panel, editX, y, 100, 34, choice,
                ToggleNativeMacroChoice.Bind(field.Id, choice))
            if quick
            {
                ButtonFaces[button.Hwnd].SquareSlot := true
                ButtonFaces[button.Hwnd].SquareSelected := false
                ButtonFaces[button.Hwnd].NoAccessibleDownfit := true
            }
            extent := MeasureAccessibleSingleLineText(button, quick ? choice : choice " (" field.Limit ")")
            minWidth := Max(minWidth, extent.Width + (quick ? 12 : 20))
            buttonHeight := Max(buttonHeight, extent.Height + 12)
            button.Enabled := false
            buttons[choice] := button
        }
        if quick
        {
            grid := NativeMacroSquareGridPlan(field.Choices.Length, Max(minWidth, buttonHeight), editWidth)
            buttonHeight := grid.CellHeight
        }
        else
            grid := NativeMacroChoiceGridPlan(field.Choices.Length, minWidth, buttonHeight, editWidth)
        for index, choice in field.Choices
            MoveStyledButton(buttons[choice], editX + Mod(index - 1, grid.Columns) * (grid.Width + 6),
                y + ((index - 1) // grid.Columns) * (buttonHeight + 6), grid.Width, buttonHeight)
        y += grid.Height
        pickers[field.Id] := {Field: field, Edit: edit, Buttons: buttons}
    }
    return y
}

NativeMacroFollowingControls(panel, anchor)
{
    following := []
    if !IsObject(anchor)
        return following
    anchor.GetPos(, &anchorY)
    for control in panel
    {
        control.GetPos(, &controlY)
        if controlY > anchorY
            following.Push(control)
    }
    return following
}

AddNativeMacroBody(panel, spec, name, initialStatus, contentWidth, edits, pickers)
{
    y := 22, status := 0, feedback := 0
    for block in spec.Controls
    {
        if block.Kind = "field"
        {
            y := AddNativeMacroBodyField(panel, block.Field, y, contentWidth, edits, pickers, block.Centered)
            y += block.Gap
            continue
        }
        font := "s10 Norm cEDE1C9", reserve := 20
        if block.Style = "title"
            font := "s17 Bold cC5A45C", reserve := 34
        else if block.Style = "heading"
            font := "s12 Bold cC5A45C", reserve := 24
        else if block.Style = "status"
            font := "s11 Norm cEDE1C9"
        SetAccessibleTextFont(panel, font, LauncherThemeFont())
        if block.Binding = "status" || block.Binding = "message"
        {
            copy := block.Binding = "status" ? initialStatus : ""
            control := AddGoldPromptText(panel, "x28 y" y " w" contentWidth " Background171008 +Wrap", copy, block.Centered)
            PrepareNativeGoldCaption(control)
            height := NativeMacroStatusHeight(control, copy)
            control.Move(, , , height)
            if block.Binding = "status"
                status := control
            else
                feedback := control
            y += height + block.Gap
        }
        else
        {
            copy := block.Binding = "name" ? SubStr(name, 1, 100) : block.Copy
            y += reserve + AddGoldPromptCopy(panel, 28, y, contentWidth, reserve, copy, block.Centered) + block.Gap
        }
    }
    return {Y: y, Status: status, Feedback: feedback}
}

OpenNativeMacroPanel(item, link)
{
    global NativeMacroPanel, CharacterPage, LauncherGui, ButtonFaces
    if !MacroSessionLinkAlive(link)
        return
    previous := 0, backdrop := 0, panel := 0
    try
    {
        owner := IsObject(CharacterPage) && DllCall("IsWindowVisible", "Ptr", CharacterPage.Hwnd)
            ? CharacterPage.Hwnd : LauncherGui.Hwnd
        ; Replace an acknowledged layout on the same link without exposing
        ; the underlying page or stacking a second dimmer. The old panel
        ; remains complete but cannot accept new input during construction.
        if IsObject(NativeMacroPanel) && NativeMacroPanel.Link == link
            && !IsObject(NativeMacroPanel.ListEditor)
            && LiveInterfaceWindowHwnd(NativeMacroPanel.Gui)
            && DllCall("IsWindowVisible", "Ptr", NativeMacroPanel.Gui.Hwnd)
            && LiveInterfaceWindowHwnd(NativeMacroPanel.Gui.NativePromptBackdrop)
            && DllCall("GetWindow", "Ptr", NativeMacroPanel.Gui.NativePromptBackdrop.Hwnd, "UInt", 4, "Ptr") = owner
        {
            SetTimer(RefreshNativeMacroPanel, 0)
            ReleaseNativeMacroPendingLoading(NativeMacroPanel)
            previous := NativeMacroPanel.Gui
            backdrop := previous.NativePromptBackdrop
            DllCall("EnableWindow", "Ptr", previous.Hwnd, "Int", 0)
            NativeMacroPanel := 0
        }
        else
            CloseNativeMacroPanel()
        initialView := ReadNativeMacroPanelView(link)
        spec := IsObject(initialView) && initialView.Ack >= link.PanelSerial ? initialView.Spec : link.PanelSpec
        layout := IsObject(initialView) && initialView.Ack >= link.PanelSerial ? initialView.Layout : "main"
        headingOverride := IsObject(initialView) && initialView.Ack >= link.PanelSerial ? initialView.Title : ""
        contentWidth := spec.WindowWidth - 56
        panel := CreateGoldNativePrompt(owner, "tes3np - " spec.WindowTitle, spec.WindowWidth, 620, backdrop)
        initialStatus := IsObject(initialView) ? initialView.Status : "Waiting for extension status..."
        edits := Map(), pickers := Map()
        if spec.BodySpec.Custom
        {
            heading := headingOverride != "" ? headingOverride : (spec.WindowHeading = "" ? item.Name : spec.WindowHeading)
            custom := AddNativeMacroBody(panel, spec.BodySpec, heading, initialStatus, contentWidth, edits, pickers)
            y := custom.Y, status := custom.Status, feedback := custom.Feedback
        }
        else
        {
            SetAccessibleTextFont(panel, "s17 Bold cC5A45C", LauncherThemeFont())
            windowHeading := spec.WindowHeading = "" ? SubStr(item.Name, 1, 100) : spec.WindowHeading
            y := 22 + 42 + AddGoldPromptCopy(panel, 28, 22, contentWidth, 34, windowHeading)
            SetAccessibleTextFont(panel, "s11 Norm cEDE1C9", LauncherThemeFont())
            status := panel.Add("Text", "x28 y" y " w" contentWidth " Background171008 +Wrap", initialStatus)
            PrepareNativeGoldCaption(status)
            statusHeight := NativeMacroStatusHeight(status, initialStatus)
            status.Move(, , , statusHeight)
            y += statusHeight + 12
            y := AddNativeMacroPanelIntro(panel, spec.Intro, y, contentWidth)
            if spec.FieldsHeading != ""
            {
                SetAccessibleTextFont(panel, "s12 Bold cC5A45C", LauncherThemeFont())
                y += 24 + AddGoldPromptCopy(panel, 28, y, contentWidth, 24, spec.FieldsHeading) + 4
            }
            for field in spec.Fields
                y := AddNativeMacroBodyField(panel, field, y, contentWidth, edits, pickers)
            SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
            feedback := panel.Add("Text", "x28 y" y " w" contentWidth " Background171008 +Wrap", "")
            PrepareNativeGoldCaption(feedback)
            feedbackHeight := NativeMacroStatusHeight(feedback, "")
            feedback.Move(, , , feedbackHeight)
            y += feedbackHeight + 10
        }
        footer := AddNativeMacroPanelActions(panel, spec, y, contentWidth)
        required := y + footer.Height + 24
        panel.NativeMacroContentHeight := required
        panel.NativeMacroMinHeight := spec.MinHeight
        panel.NativePromptHeight := Max(required, spec.MinHeight)
        panel.NativePromptBackground.Move(, , , panel.NativePromptHeight - 4)
        body := NativeMacroFollowingControls(panel, status)
        feedbackBody := NativeMacroFollowingControls(panel, feedback)
        NativeMacroPanel := {Gui: panel, Link: link, Item: item, Spec: spec, Layout: layout, Status: status, Feedback: feedback,
            Body: body, FeedbackBody: feedbackBody, Actions: footer.Controls, ActionButtons: footer.ById,
            Edits: edits, Pickers: pickers, ListEditor: 0,
            Loaded: false, Waiting: link.PanelSerial,
            PendingAction: "", PendingSince: A_TickCount}
        panel.OnEvent("Escape", CloseNativeMacroPanelFromGui)
        panel.OnEvent("Close", CloseNativeMacroPanelFromGui)
        RefreshNativeMacroPanel()
        if IsObject(NativeMacroPanel) && NativeMacroPanel.Gui == panel
        {
            ShowGoldNativePrompt(panel)
            SetTimer(RefreshNativeMacroPanel, 400)
        }
    }
    catch
    {
        if IsObject(NativeMacroPanel)
            CloseNativeMacroPanel()
        else if IsObject(panel)
            try CloseGoldNativePrompt(panel)
        MsgBox("Could not open this extension's native panel. Stop and run the extension again.", "Extensions", "Icon!")
    }
    finally
    {
        if LiveInterfaceWindowHwnd(previous)
        {
            ; A successful replacement owns the same backdrop; destroy only
            ; the retired panel. Failed/aborted replacements release both.
            if IsObject(NativeMacroPanel) && LiveInterfaceWindowHwnd(NativeMacroPanel.Gui)
                && NativeMacroPanel.Gui.NativePromptBackdrop == backdrop
            {
                try DestroyScaledMenu(previous)
            }
            else
            {
                try CloseGoldNativePrompt(previous)
            }
        }
    }
}

CloseNativeMacroPanelFromGui(gui, *)
{
    global NativeMacroPanel
    if IsObject(NativeMacroPanel) && NativeMacroPanel.Gui == gui
        CloseNativeMacroPanel()
}

CloseNativeMacroPanel(*)
{
    global NativeMacroPanel
    SetTimer(RefreshNativeMacroPanel, 0)
    if !IsObject(NativeMacroPanel)
        return
    ReleaseNativeMacroPendingLoading(NativeMacroPanel)
    CloseNativeMacroListEditor(NativeMacroPanel)
    panel := NativeMacroPanel.Gui
    NativeMacroPanel := 0
    try CloseGoldNativePrompt(panel)
}

CloseNativeMacroPanelForLink(link)
{
    global NativeMacroPanel
    if IsObject(NativeMacroPanel) && NativeMacroPanel.Link == link
        CloseNativeMacroPanel()
}

UpdateNativeMacroPanelFeedback(panel, caption)
{
    following := panel.HasOwnProp("FeedbackBody") ? panel.FeedbackBody : panel.Actions
    UpdateNativeMacroPanelStatus({Gui: panel.Gui, Status: panel.Feedback, Body: following}, caption)
}

; Asynchronous requests must not keep InterfaceUpdateDepth or a desktop
; snapshot alive across polls. Use the existing painter in a passive owned
; card only while the current panel is visible, active and awaiting evidence.
NativeMacroPendingLoadingText(panel)
{
    switch panel.PendingAction
    {
        case "save": return "Saving extension settings..."
        case "list-save", "list-save-v2": return "Applying list changes..."
        case "extra": return "Opening extension..."
        case "button", "event": return "Waiting for extension..."
        default: return "Loading extension settings..."
    }
}

NativeMacroPendingLoadingEligible(panel, waiting, elapsed)
{
    ; Fast responses never need a card. A timeout leaves the existing
    ; truthful status/close controls visible, without cancelling the request.
    return waiting && elapsed >= 120 && elapsed < 10000
        && (!panel.Loaded || panel.PendingAction != "")
}

ReleaseNativeMacroPendingLoading(panel)
{
    if !panel.HasOwnProp("PendingLoading") || !IsObject(panel.PendingLoading)
        return
    pending := panel.PendingLoading
    panel.PendingLoading := 0
    DestroyLoadingCard(pending.Loading)
}

SyncNativeMacroPendingLoading(panel, waiting)
{
    ; Prevent close/replacement callbacks interleaving with HWND registration.
    previousCritical := Critical("On")
    try UpdateNativeMacroPendingLoading(panel, waiting)
    finally Critical(previousCritical)
}

UpdateNativeMacroPendingLoading(panel, waiting)
{
    if !NativeMacroPendingLoadingEligible(panel, waiting, A_TickCount - panel.PendingSince)
    {
        ReleaseNativeMacroPendingLoading(panel)
        return
    }
    if panel.HasOwnProp("PendingLoadingFailedSerial") && panel.PendingLoadingFailedSerial = panel.Waiting
        return
    owner := IsObject(panel.ListEditor) ? panel.ListEditor.Gui : panel.Gui
    hwnd := LiveInterfaceWindowHwnd(owner)
    if !hwnd || !DllCall("IsWindowVisible", "Ptr", hwnd) || DllCall("IsIconic", "Ptr", hwnd)
        || DllCall("GetForegroundWindow", "Ptr") != hwnd || ReadNativeCloakState(hwnd) != 0
    {
        ReleaseNativeMacroPendingLoading(panel)
        return
    }
    rect := Buffer(16, 0), origin := Buffer(8, 0)
    if !DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rect)
        || !DllCall("ClientToScreen", "Ptr", hwnd, "Ptr", origin)
    {
        ReleaseNativeMacroPendingLoading(panel)
        return
    }
    x := NumGet(origin, 0, "Int"), y := NumGet(origin, 4, "Int")
    w := NumGet(rect, 8, "Int"), h := NumGet(rect, 12, "Int")
    if w <= 0 || h <= 0
    {
        ReleaseNativeMacroPendingLoading(panel)
        return
    }
    key := hwnd ":" x ":" y ":" w ":" h ":" panel.Waiting
    if panel.HasOwnProp("PendingLoading") && IsObject(panel.PendingLoading)
    {
        if panel.PendingLoading.Key = key && LiveInterfaceWindowHwnd(panel.PendingLoading.Loading.Card)
            return
        ReleaseNativeMacroPendingLoading(panel)
    }
    ; No estimated percentage or fake completion. The empty track and
    ; truthful caption represent pending work; the ack owns completion.
    try
    {
        loading := CreateLoadingCard(owner, x, y, w, h, NativeMacroPendingLoadingText(panel), true)
        panel.PendingLoading := {Key: key, Loading: loading}
    }
    catch Error as err
    {
        panel.PendingLoadingFailedSerial := panel.Waiting
        try ReportLoadingFailure(err)
    }
}

RefreshNativeMacroPanel(*)
{
    global NativeMacroPanel
    if !IsObject(NativeMacroPanel)
        return
    panel := NativeMacroPanel, link := panel.Link
    if !MacroSessionLinkAlive(link)
    {
        CloseNativeMacroPanel()
        return
    }
    view := ReadNativeMacroPanelView(link)
    if NativeMacroPanel != panel
        return
    if !IsObject(view)
    {
        SyncNativeMacroPendingLoading(panel, true)
        if NativeMacroPanel != panel
            return
        if A_TickCount - panel.PendingSince > 10000
        {
            if IsObject(panel.ListEditor)
                SetNativeGoldCaption(panel.ListEditor.Feedback, NativeListV2ContentCopy(panel.ListEditor, "Waiting", "Waiting for extension status. Close and reopen if needed."))
            else
                UpdateNativeMacroPanelFeedback(panel, "Waiting for extension status. Close and reopen, or Stop and Run if needed.")
        }
        SetNativeMacroPanelActionsEnabled(panel, false)
        SetNativeMacroPanelFieldsEnabled(panel, false)
        return
    }
    waiting := view.Ack < panel.Waiting
    SyncNativeMacroPendingLoading(panel, waiting)
    if NativeMacroPanel != panel
        return
    ; Only capture a real visual change on the foreground panel. A live
    ; poll with identical data must not repeatedly capture the desktop.
    ; Layout replacements and child modals keep their own presentation path.
    if !(panel.HasOwnProp("PendingLoading") && IsObject(panel.PendingLoading))
        && NativeMacroPanelNeedsPresentation(panel, view)
        PresentNativeMacroPanelView(panel, view)
    else
        ApplyNativeMacroPanelView(panel, view)
}

NativeMacroPanelNeedsPresentation(panel, view)
{
    if IsObject(panel.ListEditor) || !LiveInterfaceWindowHwnd(panel.Gui)
        return false
    hwnd := panel.Gui.Hwnd
    if !DllCall("IsWindowVisible", "Ptr", hwnd) || DllCall("IsIconic", "Ptr", hwnd)
        || DllCall("GetForegroundWindow", "Ptr") != hwnd || ReadNativeCloakState(hwnd) != 0
        return false
    return NativeMacroPanelViewChanged(panel, view)
}

NativeMacroPanelViewChanged(panel, view)
{
    if view.Ack >= panel.Waiting && panel.HasOwnProp("Layout") && view.Layout != panel.Layout
        return false
    if IsObject(panel.Status) && panel.Status.Text != view.Status
        return true
    if view.Ack < panel.Waiting
        return false
    if !panel.Loaded || panel.PendingAction != ""
        return true
    for id, state in view.Grids
    {
        if !panel.Pickers.Has(id)
            continue
        old := panel.Pickers[id].State
        if !IsObject(old) || old.Heading != state.Heading || old.Help != state.Help
            || old.Detail != state.Detail || old.Buttons.Count != state.Buttons.Count
            return true
        if state.HasOwnProp("PageCaption")
            && (!old.HasOwnProp("PageCaption") || old.PageCaption != state.PageCaption)
            return true
        for buttonId, spec in state.Buttons
        {
            if !old.Buttons.Has(buttonId)
                return true
            prior := old.Buttons[buttonId]
            if prior.Caption != spec.Caption || prior.Detail != spec.Detail
                || prior.Selected != spec.Selected || prior.Enabled != spec.Enabled
                || prior.Visible != spec.Visible
                return true
        }
    }
    return false
}

PresentNativeMacroPanelView(panel, view)
{
    ; No global interface-update state, progress timer, pointer reset, or
    ; artificial delay. The complete old panel stays above the live one
    ; while the acknowledged data and native geometry are committed.
    previousCritical := Critical("On")
    frame := 0
    try
    {
        frame := CaptureInterfaceFrame(panel.Gui)
        ApplyNativeMacroPanelView(panel, view)
        if LiveInterfaceWindowHwnd(panel.Gui)
            PaintPreparedWindow(panel.Gui)
    }
    finally
    {
        try ReleaseCapturedInterfaceFrame(frame)
        finally Critical(previousCritical)
    }
}

ApplyNativeMacroPanelView(panel, view)
{
    link := panel.Link
    if !IsObject(panel.ListEditor)
        UpdateNativeMacroPanelStatus(panel, view.Status)
    if view.Ack < panel.Waiting
    {
        if A_TickCount - panel.PendingSince > 10000
        {
            if IsObject(panel.ListEditor)
                SetNativeGoldCaption(panel.ListEditor.Feedback, NativeListV2ContentCopy(panel.ListEditor, "Pending", "Request pending. Close and reopen, or Stop and Run if needed."))
            else
                UpdateNativeMacroPanelFeedback(panel, "Extension has not acknowledged the request. Close, or Stop and Run if needed.")
        }
        return
    }
    if panel.HasOwnProp("Layout") && view.Layout != panel.Layout
    {
        if IsObject(panel.ListEditor)
            return
        OpenNativeMacroPanel(panel.Item, link)
        return
    }
    if !panel.Loaded || panel.PendingAction != ""
    {
        ; Preserve unsaved edits on rejected saves and don't overwrite edits
        ; merely because live status changed.
        if !panel.Loaded || (panel.PendingAction = "save" && view.Message = "Saved")
            for id, edit in panel.Edits
            {
                edit.Value := view.Values[id]
            }
        panel.Loaded := true
        action := panel.PendingAction
        panel.PendingAction := ""
        caption := action = "save" && view.Message = "Saved" ? "Settings saved" : view.Message
        if action = "list-save" || action = "list-save-v2"
        {
            if view.Message == "ListApplied"
            {
                if action = "list-save-v2" && panel.Spec.ListEditor.HasOwnProp("BoundField")
                {
                    id := panel.Spec.ListEditor.BoundField.Id
                    panel.Edits[id].Value := view.Values[id]
                }
                caption := IsObject(panel.ListEditor) ? NativeListV2ContentCopy(panel.ListEditor, "Applied", "Lists updated. Save settings to apply.")
                    : "Lists updated. Save settings to apply."
                CloseNativeMacroListEditor(panel)
            }
            else if IsObject(panel.ListEditor)
            {
                panel.ListEditor.Busy := false
                SetNativeGoldCaption(panel.ListEditor.Feedback, view.Message)
                NativeMacroListUpdateActions(panel.ListEditor)
            }
        }
        if !IsObject(panel.ListEditor)
            UpdateNativeMacroPanelFeedback(panel, caption)
        if action = "extra" && view.Message = "Opened"
        {
            CloseNativeMacroPanel()
            return
        }
    }
    for id, gridState in view.Grids
        if panel.Pickers.Has(id)
            panel.Pickers[id].State := gridState
    SetNativeMacroPanelFieldsEnabled(panel, true)
    SetNativeMacroPanelActionsEnabled(panel, true)
}

SendNativeMacroPanelCommand(action, fieldId := "", eventId := "", listValues := 0, *)
{
    global NativeMacroPanel
    if !IsObject(NativeMacroPanel)
        return
    panel := NativeMacroPanel, link := panel.Link
    spec := panel.HasOwnProp("Spec") ? panel.Spec : link.PanelSpec
    if !panel.Loaded || panel.PendingAction != "" || !MacroSessionLinkAlive(link)
        return
    if action != "save" && action != "extra" && action != "event" && action != "button" && action != "list-save" && action != "list-save-v2"
        return
    if action = "list-save-v2"
    {
        if !NativeMacroListEditorEnabled(spec) || spec.ListEditor.Version != 2
            || !IsObject(panel.ListEditor) || panel.ListEditor.Busy || !IsObject(listValues)
            || listValues.Length != panel.ListEditor.Spec.Names.Length
            return
    }
    if action = "list-save-v2" && spec.ListEditor.HasOwnProp("BoundField")
    {
        if !panel.ListEditor.HasOwnProp("BoundEdit")
            return
        boundValue := panel.ListEditor.BoundEdit.Value
        if !NativeMacroPanelText(boundValue, 80)
        {
            SetNativeGoldCaption(panel.ListEditor.Feedback, NativeListV2ContentCopy(panel.ListEditor, "BoundInvalid", "Use a single-line value."))
            return
        }
    }
    if action = "list-save"
    {
        if !NativeMacroListEditorEnabled(spec) || !IsObject(panel.ListEditor)
            || spec.ListEditor.Version != 1 || panel.ListEditor.Busy
            || !IsObject(listValues) || listValues.Length != panel.ListEditor.Spec.Names.Length
            return
        for items in listValues
            if !IsObject(ParseNativeMacroListTokens(NativeMacroListTokenText(items), panel.ListEditor.ById))
                return
    }
    if action = "button" && (!panel.ActionButtons.Has(eventId)
        || panel.ActionButtons[eventId].Spec.Action != "command" || !panel.ActionButtons[eventId].Control.Enabled)
        return
    if action = "event" && (!panel.Pickers.Has(fieldId) || panel.Pickers[fieldId].Field.Kind != "event-grid"
        || !panel.Pickers[fieldId].Buttons.Has(eventId) || !panel.Pickers[fieldId].Buttons[eventId].Enabled
        || !panel.Pickers[fieldId].Buttons[eventId].Visible)
        return
    if link.PanelSerial >= 999999999
        return
    if action = "save" || action = "button"
        for field in spec.Fields
        {
            value := panel.Edits[field.Id].Value
            if !NativeMacroPanelText(value, 80)
            {
                UpdateNativeMacroPanelFeedback(panel, "Use single-line values (up to 80 characters).")
                return
            }
        }
    try
    {
        path := link.Folder "\panel-command.tmp"
        if FileExist(path)
            FileDelete(path)
        serial := link.PanelSerial + 1
        IniWrite(serial, path, "Command", "Serial")
        IniWrite(action, path, "Command", "Action")
        if action = "list-save-v2"
        {
            payload := ListV2CommandText(serial, listValues)
            sidecar := link.Folder "\list-command-v2.tmp"
            try
            {
                if FileExist(sidecar)
                    FileDelete(sidecar)
                FileAppend(payload, sidecar, "UTF-8-RAW")
                FileMove(sidecar, link.Folder "\list-command-v2.txt", true)
            }
            finally
            {
                if FileExist(sidecar)
                    try FileDelete(sidecar)
            }
        }
        if action = "list-save-v2" && spec.ListEditor.HasOwnProp("BoundField")
            IniWrite(boundValue, path, "Values", spec.ListEditor.BoundField.Id)
        if action = "event"
        {
            IniWrite(fieldId, path, "Command", "Field")
            IniWrite(eventId, path, "Command", "Event")
        }
        if action = "button"
            IniWrite(eventId, path, "Command", "Event")
        if action = "list-save"
            for index, items in listValues
                IniWrite(NativeMacroListTokenText(items), path, "Lists", "List" index)
        if action = "save" || action = "button"
            for id, edit in panel.Edits
                IniWrite(edit.Value, path, "Values", id)
        if action = "list-save" && FileGetSize(path) > 32768
            throw Error("List command exceeds the protocol limit.")
        if action = "list-save-v2" && FileGetSize(path) > 8192
            throw Error("List command header exceeds the protocol limit.")
        ; Publish only a complete request; don't overwrite an unacknowledged
        ; command even if the user closes and reopens this panel.
        FileMove(path, link.Folder "\panel-command.ini", true)
        link.PanelSerial := serial
        panel.Waiting := serial
        panel.PendingAction := action
        panel.PendingSince := A_TickCount
        ; Event requests are serialized by PendingAction. Keep the current
        ; presentation stable until the acknowledged state arrives.
        if action = "list-save" || action = "list-save-v2"
        {
            panel.ListEditor.Busy := true
            SetNativeGoldCaption(panel.ListEditor.Feedback, NativeListV2ContentCopy(panel.ListEditor, "Applying", "Applying..."))
            NativeMacroListUpdateActions(panel.ListEditor)
            SetNativeMacroPanelActionsEnabled(panel, false)
            SetNativeMacroPanelFieldsEnabled(panel, false)
        }
        else if action != "event"
        {
            UpdateNativeMacroPanelFeedback(panel, action = "save" ? "Saving..." : (action = "extra" ? "Opening..." : "Working..."))
            SetNativeMacroPanelActionsEnabled(panel, false)
            SetNativeMacroPanelFieldsEnabled(panel, false)
        }
    }
    catch
    {
        if IsObject(panel.ListEditor)
            SetNativeGoldCaption(panel.ListEditor.Feedback, NativeListV2ContentCopy(panel.ListEditor, "SendFailed", "Could not send the request. Try again."))
        else
            UpdateNativeMacroPanelFeedback(panel, "Could not send the request. Try again.")
    }
}

; Bounded declarative grid. Extensions own labels, actions and state.
ReadNativeMacroGridSpec(path, section, field)
{
    slots := IniRead(path, section, "Slots", "")
    columns := IniRead(path, section, "Columns", "")
    if !RegExMatch(slots, "^([1-9]|1[0-9]|20)$") || !RegExMatch(columns, "^[1-5]$")
        || columns + 0 > slots + 0
        return false
    style := IniRead(path, section, "Style", "square")
    if (style != "square" && style != "rows") || (style = "rows" && columns != "1")
        return false
    field.RowStyle := style = "rows"
    pagination := IniRead(path, section, "Pagination", "side")
    if (pagination != "side" && pagination != "below") || (pagination = "below" && !field.RowStyle)
        return false
    field.PaginationBelow := pagination = "below"
    footerLayout := IniRead(path, section, "FooterLayout", "pair")
    if (footerLayout != "pair" && footerLayout != "center-single") || (footerLayout = "center-single" && !field.RowStyle)
        return false
    field.FooterCenterSingle := footerLayout = "center-single"
    detailGap := IniRead(path, section, "DetailGap", "0")
    if !RegExMatch(detailGap, "^([0-9]|1[0-9]|2[0-4])$") || (detailGap != "0" && !field.RowStyle)
        return false
    field.DetailGap := detailGap + 0
    field.PageSample := IniRead(path, section, "PageSample", "")
    if !NativeMacroPanelText(field.PageSample, 32) || (field.PaginationBelow && field.PageSample = "")
        return false
    rowActions := IniRead(path, section, "RowActions", "0")
    if !RegExMatch(rowActions, "^[0-3]$") || (rowActions != "0" && !field.RowStyle)
        return false
    field.RowActions := rowActions + 0
    field.RowActionSample := IniRead(path, section, "RowActionSample", "")
    if !NativeMacroPanelText(field.RowActionSample, 32)
        return false
    field.Slots := slots + 0
    field.Columns := columns + 0
    for name, limit in Map("HeadingSample", 64, "HelpSample", 280, "DetailSample", 120, "FooterSample", 32, "SlotSample", 12, "SideSample", 12)
    {
        value := IniRead(path, section, name, "")
        if !NativeMacroPanelText(value, limit)
            return false
        field.%name% := value
    }
    return true
}

ParseNativeMacroGridView(snapshot, field)
{
    if !IsObject(snapshot)
        return 0
    root := "Grid." field.Id
    heading := NativeMacroPanelSnapshotValue(snapshot, root, "Heading", Chr(1))
    help := NativeMacroPanelSnapshotValue(snapshot, root, "Help", Chr(1))
    detail := NativeMacroPanelSnapshotValue(snapshot, root, "Detail", Chr(1))
    if !NativeMacroPanelText(heading, 64) || !NativeMacroPanelText(help, 280)
        || !NativeMacroPanelText(detail, 120)
        return 0
    buttons := Map()
    ids := ["left", "right", "footer1", "footer2"]
    Loop field.Slots
        ids.Push("slot" A_Index)
    actionCount := field.HasOwnProp("RowActions") ? field.RowActions : 0
    Loop actionCount
        ids.Push("action" A_Index)
    for id in ids
    {
        section := root "." id
        caption := NativeMacroPanelSnapshotValue(snapshot, section, "Caption", Chr(1))
        secondary := NativeMacroPanelSnapshotValue(snapshot, section, "Detail", Chr(1))
        selected := NativeMacroPanelSnapshotValue(snapshot, section, "Selected", "")
        enabled := NativeMacroPanelSnapshotValue(snapshot, section, "Enabled", "")
        visible := NativeMacroPanelSnapshotValue(snapshot, section, "Visible", "")
        slot := SubStr(id, 1, 4) = "slot"
        if !NativeMacroPanelText(caption, slot ? (field.HasOwnProp("RowStyle") && field.RowStyle ? 64 : 12) : 32)
            || !NativeMacroPanelText(secondary, slot ? 12 : 0)
            || !RegExMatch(selected, "^[01]$") || !RegExMatch(enabled, "^[01]$")
            || !RegExMatch(visible, "^[01]$")
            return 0
        buttons[id] := {Caption: caption, Detail: secondary, Selected: selected + 0,
            Enabled: enabled + 0, Visible: visible + 0}
    }
    if field.HasOwnProp("FooterCenterSingle") && field.FooterCenterSingle && buttons["footer2"].Visible
        return 0
    ; An inline action strip must belong to exactly one visible selected row.
    ; Its commands remain extension-defined and use the ordinary event gate.
    actionRow := 0, actionsVisible := false
    Loop actionCount
        if buttons["action" A_Index].Visible
            actionsVisible := true
    if actionsVisible
    {
        Loop field.Slots
        {
            row := buttons["slot" A_Index]
            if row.Selected && row.Visible
            {
                if actionRow
                    return 0
                actionRow := A_Index
            }
        }
        if !actionRow
            return 0
    }
    pageCaption := ""
    if field.HasOwnProp("PaginationBelow") && field.PaginationBelow
    {
        pageCaption := NativeMacroPanelSnapshotValue(snapshot, root, "PageCaption", Chr(1))
        if !NativeMacroPanelText(pageCaption, 32) || pageCaption = ""
            return 0
    }
    return {Heading: heading, Help: help, Detail: detail, Buttons: buttons, ActionRow: actionRow,
        PageCaption: pageCaption}
}

NativeMacroEventGridPlan(count, preferredColumns, minSize, sideWidth, contentWidth := 624)
{
    available := contentWidth - 2 * (sideWidth + 10)
    columns := Max(1, Min(preferredColumns, Floor((available + 6) / (minSize + 6))))
    size := Floor((available - (columns - 1) * 6) / columns)
    return {Columns: columns, Size: size, Height: Ceil(count / columns) * (size + 6) - 6}
}

AddNativeMacroEventGrid(panel, field, &y, contentWidth := 624)
{
    global ButtonFaces
    y += 18
    edit := panel.Add("Edit", "x28 y" y " w1 h1 Hidden Limit80", "")
    edit.Enabled := false
    SetAccessibleTextFont(panel, "s11 Bold cC5A45C", LauncherThemeFont())
    heading := AddGoldPromptText(panel, "x28 y" y " w" contentWidth " Background171008 +Wrap", field.Label, true)
    PrepareNativeGoldCaption(heading)
    hh := Max(MeasureAccessibleWrappedText(heading, field.Label, contentWidth),
        MeasureAccessibleWrappedText(heading, field.HeadingSample, contentWidth)) + 4
    heading.Move(, , , hh)
    y += hh + 6
    SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
    help := AddGoldPromptText(panel, "x28 y" y " w" contentWidth " Background171008 +Wrap", "", true)
    PrepareNativeGoldCaption(help)
    detail := 0
    if field.HasOwnProp("DetailGap") && field.DetailGap
    {
        height := Max(MeasureAccessibleWrappedText(help, field.HelpSample, contentWidth),
            MeasureAccessibleWrappedText(help, "Ag", contentWidth)) + 6
        help.Move(, , , height)
        y += height + field.DetailGap
        detail := AddGoldPromptText(panel, "x28 y" y " w" contentWidth " Background171008 +Wrap", "", true)
        PrepareNativeGoldCaption(detail)
        height := Max(MeasureAccessibleWrappedText(detail, field.DetailSample, contentWidth),
            MeasureAccessibleWrappedText(detail, "Ag", contentWidth)) + 6
        detail.Move(, , , height)
        y += height + 5
    }
    else
    {
        sample := field.HelpSample
        if field.DetailSample != ""
            sample .= Chr(10) field.DetailSample
        height := Max(MeasureAccessibleWrappedText(help, sample, contentWidth),
            MeasureAccessibleWrappedText(help, "Ag" Chr(10) "Ag", contentWidth))
        help.Move(, , , height + 6)
        ; Keep the six-unit text padding and five-unit clear gap.
        y += height + 11
    }
    buttons := Map(), minSize := 48
    rowStyle := field.HasOwnProp("RowStyle") && field.RowStyle
    Loop field.Slots
    {
        id := "slot" A_Index
        button := AddStyledButton(panel, 28, y, 60, 60, "", SendNativeMacroPanelCommand.Bind("event", field.Id, id))
        face := ButtonFaces[button.Hwnd]
        face.SquareSlot := !rowStyle
        face.SquareSelected := false
        face.MacroSelected := false
        face.AccessibleWrappedButton := true
        extent := MeasureAccessibleSingleLineText(button, field.SlotSample = "" ? "Ag" : field.SlotSample)
        minSize := Max(minSize, extent.Width + 12, extent.Height * 2 + 12)
        button.Enabled := false
        buttons[id] := button
    }
    left := AddStyledButton(panel, 28, y, 56, 44, "", SendNativeMacroPanelCommand.Bind("event", field.Id, "left"))
    right := AddStyledButton(panel, 28 + contentWidth - 56, y, 56, 44, "", SendNativeMacroPanelCommand.Bind("event", field.Id, "right"))
    buttons["left"] := left, buttons["right"] := right
    extent := MeasureAccessibleSingleLineText(left, field.SideSample = "" ? "Ag" : field.SideSample)
    sideWidth := Min(Max(44, extent.Width + 16), (contentWidth - 68) // 2)
    sideHeight := Max(44, extent.Height + 12)
    rowActions := 0
    if rowStyle
    {
        rowWidth := contentWidth - 2 * (sideWidth + 10)
        rowHeight := Max(44, MeasureAccessibleSingleLineText(left, "Ag").Height + 16)
        grid := {Height: field.Slots * (rowHeight + 6) - 6}
        Loop field.Slots
            MoveStyledButton(buttons["slot" A_Index], 28 + sideWidth + 10, y + (A_Index - 1) * (rowHeight + 6), rowWidth, rowHeight)
        actionCount := field.HasOwnProp("RowActions") ? field.RowActions : 0
        if actionCount
        {
            actionWidth := Max(1, (rowWidth - (actionCount - 1) * 6) // actionCount)
            actionHeight := 36
            Loop actionCount
            {
                id := "action" A_Index
                button := AddStyledButton(panel, 28 + sideWidth + 10, y, actionWidth, 36, "",
                    SendNativeMacroPanelCommand.Bind("event", field.Id, id))
                ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
                sample := field.RowActionSample = "" ? "Ag" : field.RowActionSample
                actionHeight := Max(actionHeight,
                    MeasureAccessibleWrappedText(button, sample, Max(1, actionWidth - 16)) + 12)
                button.Visible := false
                buttons[id] := button
            }
            ; Reserve only one strip, regardless of how many rows are declared.
            ; Moving it never changes the page capacity or the following footer.
            grid.Height += actionHeight + 6
            rowActions := {Count: actionCount, Pitch: rowHeight + 6, Height: actionHeight, Gap: 6}
        }
    }
    else
    {
        grid := NativeMacroEventGridPlan(field.Slots, field.Columns, minSize, sideWidth, contentWidth)
        startX := 28 + (contentWidth - (grid.Columns * grid.Size + (grid.Columns - 1) * 6)) // 2
        Loop field.Slots
            MoveStyledButton(buttons["slot" A_Index], startX + Mod(A_Index - 1, grid.Columns) * (grid.Size + 6),
                y + ((A_Index - 1) // grid.Columns) * (grid.Size + 6), grid.Size, grid.Size)
    }
    pageLabel := 0
    if field.HasOwnProp("PaginationBelow") && field.PaginationBelow
    {
        ; A stable footer lane below the complete row/action area. The label
        ; and arrows share one measured, centered navigation group.
        y += grid.Height + 12
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        labelWidth := Max(1, Min(contentWidth - 2 * (sideWidth + 10), contentWidth // 2))
        pageLabel := AddGoldPromptText(panel, "x28 y" y " w" labelWidth " Background171008 +Wrap", "", true)
        PrepareNativeGoldCaption(pageLabel)
        labelHeight := MeasureAccessibleWrappedText(pageLabel, field.PageSample, labelWidth) + 6
        navHeight := Max(sideHeight, labelHeight)
        labelX := 28 + (contentWidth - labelWidth) // 2
        pageLabel.Move(labelX, y + (navHeight - labelHeight) // 2, labelWidth, labelHeight)
        MoveStyledButton(left, labelX - sideWidth - 10, y + (navHeight - sideHeight) // 2, sideWidth, sideHeight)
        MoveStyledButton(right, labelX + labelWidth + 10, y + (navHeight - sideHeight) // 2, sideWidth, sideHeight)
        y += navHeight + 12
    }
    else
    {
        sideY := y + (grid.Height - sideHeight) // 2
        MoveStyledButton(left, 28, sideY, sideWidth, sideHeight)
        MoveStyledButton(right, 28 + contentWidth - sideWidth, sideY, sideWidth, sideHeight)
        y += grid.Height + 12
    }
    footerWidth := (contentWidth - 24) // 2
    footerX := 28 + footerWidth + 24
    first := AddStyledButton(panel, 28, y, footerWidth, 36, "", SendNativeMacroPanelCommand.Bind("event", field.Id, "footer1"))
    second := AddStyledButton(panel, footerX, y, footerWidth, 36, "", SendNativeMacroPanelCommand.Bind("event", field.Id, "footer2"))
    buttons["footer1"] := first, buttons["footer2"] := second
    extent := MeasureAccessibleSingleLineText(first, field.FooterSample)
    footerHeight := Max(36, extent.Height + 12)
    stack := extent.Width + 20 > footerWidth
    if stack
    {
        MoveStyledButton(first, 28, y, contentWidth, footerHeight)
        MoveStyledButton(second, 28, y + footerHeight + 6, contentWidth, footerHeight)
    }
    else
    {
        firstX := field.HasOwnProp("FooterCenterSingle") && field.FooterCenterSingle
            ? 28 + (contentWidth - footerWidth) // 2 : 28
        MoveStyledButton(first, firstX, y, footerWidth, footerHeight)
        MoveStyledButton(second, footerX, y, footerWidth, footerHeight)
    }
    for id, button in buttons
    {
        button.Enabled := false
        if SubStr(id, 1, 6) = "footer"
            button.Visible := false
    }
    y += (stack ? 2 * footerHeight + 6 : footerHeight) + 26
    return {Field: field, Edit: edit, Buttons: buttons, Heading: heading, Help: help,
        State: 0, RowActions: rowActions, ActionRow: -1, PageLabel: pageLabel, DetailLabel: detail}
}

PositionNativeMacroRowActions(picker, selectedRow)
{
    if !picker.HasOwnProp("RowActions") || !IsObject(picker.RowActions)
        return
    if picker.ActionRow = selectedRow
        return
    layout := picker.RowActions
    first := picker.Buttons["slot1"]
    first.GetPos(&x, &y, &width, &height)
    panel := first.Gui
    scale := panel.HasOwnProp("OwnedContentScale") ? panel.OwnedContentScale : 1.0
    gap := Max(1, Round(layout.Gap * scale))
    actionHeight := Max(1, Round(layout.Height * scale))
    strip := Round((layout.Height + layout.Gap) * scale)
    Loop layout.Count
        picker.Buttons["action" A_Index].Visible := false
    Loop picker.Field.Slots
    {
        rowY := y + Round((A_Index - 1) * layout.Pitch * scale)
        if selectedRow && A_Index > selectedRow
            rowY += strip
        MoveStyledButton(picker.Buttons["slot" A_Index], x, rowY, width, height)
    }
    if selectedRow
    {
        anchor := picker.Buttons["slot" selectedRow]
        anchor.GetPos(, &rowY, , &rowHeight)
        available := width - (layout.Count - 1) * gap
        Loop layout.Count
        {
            left := ((A_Index - 1) * available) // layout.Count
            right := (A_Index * available) // layout.Count
            MoveStyledButton(picker.Buttons["action" A_Index],
                x + left + (A_Index - 1) * gap, rowY + rowHeight + gap, Max(1, right - left), actionHeight)
        }
    }
    PositionNativeMacroLowerPagination(picker, selectedRow, scale)
    picker.ActionRow := selectedRow
}

PositionNativeMacroLowerPagination(picker, selectedRow, scale)
{
    if !picker.HasOwnProp("PageLabel") || !IsObject(picker.PageLabel)
        return
    layout := picker.RowActions
    last := picker.Buttons["slot" picker.Field.Slots]
    last.GetPos(, &lastY, , &lastH)
    bottom := lastY + lastH
    if selectedRow = picker.Field.Slots
    {
        picker.Buttons["action1"].GetPos(, &actionY, , &actionH)
        bottom := Max(bottom, actionY + actionH)
    }
    ; Recover part of the reserved action-strip space when collapsed.
    ; Keep the full clearance when expanded and the footer stationary.
    reserve := selectedRow ? 0 : Max(0, layout.Height + layout.Gap - 28)
    target := bottom + Max(1, Round((12 + reserve) * scale))
    left := picker.Buttons["left"], right := picker.Buttons["right"]
    left.GetPos(&lx, &ly, &lw, &lh)
    right.GetPos(&rx, &ry, &rw, &rh)
    picker.PageLabel.GetPos(, &py)
    delta := target - Min(ly, ry, py)
    if !delta
        return
    MoveStyledButton(left, lx, ly + delta, lw, lh)
    MoveStyledButton(right, rx, ry + delta, rw, rh)
    picker.PageLabel.Move(, py + delta)
}

RefreshNativeMacroEventGrid(picker, enabled)
{
    global ButtonFaces
    if !IsObject(picker.State)
    {
        for id, button in picker.Buttons
            button.Enabled := false
        return
    }
    state := picker.State
    if state.HasOwnProp("ActionRow")
        PositionNativeMacroRowActions(picker, state.ActionRow)
    if picker.HasOwnProp("PageLabel") && IsObject(picker.PageLabel)
        && state.HasOwnProp("PageCaption") && picker.PageLabel.Text != state.PageCaption
        SetNativeGoldCaption(picker.PageLabel, state.PageCaption)
    if picker.Heading.Text != state.Heading
        SetNativeGoldCaption(picker.Heading, state.Heading)
    copy := state.Help
    if picker.HasOwnProp("DetailLabel") && IsObject(picker.DetailLabel)
    {
        if picker.DetailLabel.Text != state.Detail
            SetNativeGoldCaption(picker.DetailLabel, state.Detail)
    }
    else if state.Detail != ""
        copy .= Chr(10) state.Detail
    if picker.Help.Text != copy
        SetNativeGoldCaption(picker.Help, copy)
    for id, button in picker.Buttons
    {
        spec := state.Buttons[id]
        caption := spec.Caption
        if spec.Detail != ""
            caption .= Chr(10) spec.Detail
        face := ButtonFaces[button.Hwnd]
        slot := SubStr(id, 1, 4) = "slot"
        selection := slot && !(picker.Field.HasOwnProp("RowStyle") && picker.Field.RowStyle) ? "SquareSelected" : "MacroSelected"
        allowed := !!(enabled && spec.Enabled && spec.Visible)
        changed := false
        if button.Text != caption
        {
            button.Text := caption
            changed := true
        }
        if !face.HasOwnProp(selection) || face.%selection% != !!spec.Selected
        {
            face.%selection% := !!spec.Selected
            changed := true
        }
        if button.Enabled != allowed
        {
            button.Enabled := allowed
            changed := true
        }
        if button.Visible != !!spec.Visible
        {
            button.Visible := !!spec.Visible
            changed := true
        }
        if changed && button.Visible
            DllCall("InvalidateRect", "Ptr", button.Hwnd, "Ptr", 0, "Int", 0)
    }
}


; Generic native, non-interactive game overlay. The package describes its
; ordered blocks and publishes display values; the launcher resolves the
; associated character identity and owns window lifetime and presentation.
ReadNativeMacroOverlaySpec(path)
{
    count := IniRead(path, "Overlay", "Controls", "")
    width := IniRead(path, "Overlay", "Width", "460")
    if !RegExMatch(count, "^([1-9]|1[0-9]|2[0-4])$") || !RegExMatch(width, "^[0-9]{3}$")
        || width + 0 < 300 || width + 0 > 640
        return 0
    initialMode := IniRead(path, "Overlay", "InitialView", "0")
    if initialMode != "0" && initialMode != "1"
        return 0
    blocks := [], binds := Map(), seen := Map(), initial := Map(), waiting := Map()
    seen.CaseSense := "Off"
    Loop count + 0
    {
        section := "OverlayControl" A_Index
        kind := IniRead(path, section, "Type", "")
        gap := IniRead(path, section, "Gap", "4")
        if !RegExMatch(gap, "^([0-9]|[12][0-9]|3[0-2])$")
            return 0
        block := {Kind: kind, Gap: gap + 0}
        if kind = "portrait"
        {
            size := IniRead(path, section, "Size", "64")
            if !RegExMatch(size, "^[0-9]{2,3}$") || size + 0 < 32 || size + 0 > 128
                return 0
            block.Size := size + 0
        }
        else if kind = "text" || kind = "pair" || kind = "keypair"
        {
            style := IniRead(path, section, "Style", "body")
            align := IniRead(path, section, "Options", "Center")
            if (style != "title" && style != "heading" && style != "body")
                || (align != "Center" && align != "Left")
                return 0
            block.Style := style, block.Centered := align = "Center", block.Cells := []
            Loop (kind = "text" ? 1 : 2)
            {
                prefix := A_Index = 2 ? "Second" : ""
                binding := IniRead(path, section, prefix "Bind", "")
                copy := IniRead(path, section, prefix "Text", "")
                sample := IniRead(path, section, prefix "Sample", "")
                if !NativeMacroPanelText(copy, 120) || !NativeMacroPanelText(sample, 120)
                    return 0
                if kind = "keypair"
                {
                    if binding = "" || copy = "" || !NativeMacroPanelText(copy, 32)
                        || binding = "character_name" || binding = "character_race"
                        return 0
                }
                else if (binding = "" && copy = "") || (binding != "" && copy != "")
                    return 0
                if binding != ""
                {
                    if !RegExMatch(binding, "^[a-z][a-z0-9_]{0,23}$") || seen.Has(binding)
                        return 0
                    seen[binding] := true
                    if binding != "character_name" && binding != "character_race"
                    {
                        binds[binding] := true
                        if initialMode = "1"
                        {
                            initialCopy := IniRead(path, section, prefix "Initial", "")
                            waitingCopy := IniRead(path, section, prefix "Waiting", initialCopy)
                            initialColor := NativeMacroOverlayTone(IniRead(path, section, prefix "InitialTone", "muted"))
                            if !NativeMacroPanelText(initialCopy, 120) || !NativeMacroPanelText(waitingCopy, 120)
                                || initialColor = ""
                                return 0
                            initial[binding] := {Copy: initialCopy, Color: initialColor}
                            waiting[binding] := {Copy: waitingCopy, Color: initialColor}
                        }
                    }
                }
                block.Cells.Push({Bind: binding, Copy: copy, Sample: sample})
            }
        }
        else if kind != "divider"
            return 0
        blocks.Push(block)
    }
    return {Width: width + 0, Blocks: blocks, Binds: binds, InitialMode: initialMode = "1", Initial: initial, Waiting: waiting}
}

NativeMacroOverlayTone(tone)
{
    colors := Map("neutral", "EDE1C9", "active", "E6BD61", "complete", "83B98B",
        "muted", "999999", "skipped", "AAAAAA", "warning", "E7A769")
    return colors.Has(tone) ? colors[tone] : ""
}

; Parse one immutable snapshot, rather than mixing separate INI reads across
; a producer's atomic replacement. Accept the UTF-16 BOM written by IniWrite.
ParseNativeMacroOverlaySnapshot(raw, spec, serial, birth)
{
    if StrLen(raw) > 16384
        return 0
    sections := Map()
    sections.CaseSense := "Off"
    sections["Overlay"] := Map(), sections["Text"] := Map(), sections["Tone"] := Map()
    for _, entries in sections
        entries.CaseSense := "Off"
    section := "", seen := Map()
    seen.CaseSense := "Off"
    for line in StrSplit(raw, Chr(10))
    {
        line := Trim(line, " " Chr(9) Chr(13) Chr(0xFEFF))
        if line = ""
            continue
        if RegExMatch(line, "^\[([A-Za-z]+)\]$", &matched)
        {
            section := matched[1]
            if !sections.Has(section) || seen.Has(section)
                return 0
            seen[section] := true
            continue
        }
        if section = "" || !RegExMatch(line, "^([a-zA-Z][a-zA-Z0-9_]{0,23})=(.*)$", &matched)
            return 0
        key := matched[1], value := matched[2]
        if sections[section].Has(key) || !NativeMacroPanelText(value, 120)
            return 0
        sections[section][key] := value
    }
    metadata := sections["Overlay"]
    if metadata.Count != 2 || !metadata.Has("Serial") || !metadata.Has("Birth")
        || !RegExMatch(metadata["Serial"], "^[1-9][0-9]{0,8}$") || metadata["Serial"] + 0 != serial
        || !RegExMatch(metadata["Birth"], "^[1-9][0-9]{0,18}$") || metadata["Birth"] + 0 != birth
        || sections["Text"].Count != spec.Binds.Count || sections["Tone"].Count != spec.Binds.Count
        return 0
    values := Map()
    for id, _ in spec.Binds
    {
        if !sections["Text"].Has(id) || !sections["Tone"].Has(id)
            return 0
        color := NativeMacroOverlayTone(sections["Tone"][id])
        if color = ""
            return 0
        values[id] := {Copy: sections["Text"][id], Color: color}
    }
    return values
}

ReadNativeMacroOverlayView(link, spec, record)
{
    try
    {
        path := link.Folder "\overlay-view.ini"
        if !FileExist(path) || InStr(FileExist(path), "L") || FileGetSize(path) > 16384
            return 0
        raw := FileRead(path, "UTF-8")
        return ParseNativeMacroOverlaySnapshot(raw, spec, link.Serial, record.Birth)
    }
    catch
        return 0
}

ResolveNativeMacroOverlayCell(cell, view, record, style)
{
    color := style = "title" || style = "heading" ? "C5A45C" : "EDE1C9"
    if cell.Bind = "character_name"
        copy := SubStr(RegExReplace(record.CharacterLabel, "[\x00-\x1F\x7F]", " "), 1, 100)
    else if cell.Bind = "character_race"
        copy := record.CharacterSpecies
    else if cell.Bind != ""
        return view[cell.Bind]
    else
        copy := cell.Copy
    return {Copy: copy, Color: color}
}

DestroyNativeMacroOverlay(link)
{
    if !link.HasOwnProp("Overlay") || !IsObject(link.Overlay)
        return
    overlay := link.Overlay
    link.Overlay := 0
    StopNativeMacroOverlayTracking(overlay)
    try overlay.Window.Destroy()
}

HideNativeMacroOverlay(link)
{
    if link.HasOwnProp("Overlay") && IsObject(link.Overlay) && link.Overlay.Shown
    {
        try link.Overlay.Window.Hide()
        link.Overlay.Shown := false
    }
}

NativeMacroOverlayGameReady(link)
{
    record := link.Record
    ; LoggingIn presentation is opt-in and does not authorize input.
    initial := IsObject(link.PanelSpec) && IsObject(link.PanelSpec.OverlaySpec)
        && link.PanelSpec.OverlaySpec.InitialMode
    return (link.State = "Ready" || (initial && link.State = "LoggingIn"))
        && IsObject(record) && record.Link == link
        && record.State = link.State && record.RecoveryCause = "" && record.Handle && record.Birth
        && DllCall("WaitForSingleObject", "Ptr", record.Handle, "UInt", 0, "UInt") = 258
        && ProcessCreationStamp(record.Handle) = record.Birth
        && DllCall("GetProcessId", "Ptr", record.Handle, "UInt") = record.PID
        && record.HWND && FindGameWindow(record.PID) = record.HWND
        && !DllCall("IsHungAppWindow", "Ptr", record.HWND)
}

; Build a bounded, measured layout while hidden. All controls use the shared
; theme font. Profiles are resolved by the host, not from extension file paths.
CreateNativeMacroOverlay(spec, view, record, scale, maxHeight)
{
    window := Gui("-Caption -Border +ToolWindow -DPIScale +E0x08080020", "tes3np Extension Overlay")
    try
    {
        window.MarginX := 0, window.MarginY := 0
        ; Transparent ICO pixels inherit the actual GUI background, not
        ; the gold border. Render the border as four independent controls.
        window.BackColor := "18120B"
        width := Round(spec.Width * scale), rim := Max(1, Round(2 * scale))
        pad := Max(5, Round(16 * scale)), contentWidth := width - 2 * pad
        y := Max(rim + 2, Round(12 * scale)), cells := []
        for block in spec.Blocks
        {
            if block.Kind = "portrait"
            {
                size := Round(block.Size * scale)
                path := GetCharacterLoginIconPath(record.CharacterSpecies, record.CharacterPortrait)
                opts := "x" ((width - size) // 2) " y" y " w" size " h" size
                if RegExMatch(path, "i)\.ico$")
                    opts .= " Icon1"
                try window.Add("Picture", opts, path)
                catch
                {
                    ; Missing or invalid custom images fall back to the
                    ; same race/icon resolution used by character login.
                    fallback := GetCharacterLoginIconPath(record.CharacterSpecies, "")
                    window.Add("Picture", opts " Icon1", fallback)
                }
                y += size
            }
            else if block.Kind = "divider"
            {
                ; Gold rule with a centered diamond, using the native text font.
                center := width // 2, diamond := Max(12, Round(18 * scale))
                rule := Max(1, Round(scale))
                SetAccessibleTextFont(window, "s" GameLoginProgressFontSize(11, scale) " Norm cC5A45C", LauncherThemeFont())
                ornament := AddGoldPromptText(window, "x" (center - diamond) " y" y " w" (2 * diamond) " BackgroundTrans", Chr(0x25C6), true)
                dh := Max(diamond, MeasureAccessibleWrappedText(ornament, Chr(0x25C6), 2 * diamond) + 2)
                ornament.Move(, , , dh)
                window.Add("Text", "x" pad " y" (y + dh // 2) " w" (center - pad - diamond) " h" rule " Background967C47", "")
                window.Add("Text", "x" (center + diamond) " y" (y + dh // 2) " w" (width - pad - center - diamond) " h" rule " Background967C47", "")
                y += dh
            }
            else if block.Kind = "keypair"
            {
                y += AddNativeMacroOverlayKeyPair(window, block, view, record, scale, pad, contentWidth, y, cells)
            }
            else
            {
                points := block.Style = "title" ? 17 : block.Style = "heading" ? 13 : 10
                font := "s" GameLoginProgressFontSize(points, scale) (block.Style = "body" ? " Norm" : " Bold")
                gap := block.Kind = "pair" ? Max(4, Round(12 * scale)) : 0
                lane := (contentWidth - gap) // block.Cells.Length
                row := [], height := 0
                for index, cell in block.Cells
                {
                    value := ResolveNativeMacroOverlayCell(cell, view, record, block.Style)
                    SetAccessibleTextFont(window, font " c" value.Color, LauncherThemeFont())
                    x := pad + (index - 1) * (lane + gap)
                    control := AddGoldPromptText(window, "x" x " y" y " w" lane " BackgroundTrans +Wrap +0x80", value.Copy, block.Centered)
                    measured := Max(MeasureAccessibleWrappedText(control, cell.Sample, lane),
                        MeasureAccessibleWrappedText(control, value.Copy, lane),
                        MeasureAccessibleWrappedText(control, "Ag", lane)) + Max(3, Round(4 * scale))
                    height := Max(height, measured)
                    row.Push({Control: control, Cell: cell, Style: block.Style, Width: lane,
                        Copy: value.Copy, Color: value.Color})
                }
                for item in row
                {
                    item.Control.Move(, , , height)
                    item.Height := height
                    cells.Push(item)
                }
                y += height
            }
            y += Round(block.Gap * scale)
        }
        height := y + Max(rim + 2, Round(12 * scale))
        if height > maxHeight
        {
            window.Destroy()
            return {Fits: false, Height: height}
        }
        window.Add("Text", "x0 y0 w" width " h" rim " BackgroundC5A45C", "")
        window.Add("Text", "x0 y" (height - rim) " w" width " h" rim " BackgroundC5A45C", "")
        window.Add("Text", "x0 y" rim " w" rim " h" (height - 2 * rim) " BackgroundC5A45C", "")
        window.Add("Text", "x" (width - rim) " y" rim " w" rim " h" (height - 2 * rim) " BackgroundC5A45C", "")
        window.Show("Hide w" width " h" height)
        if !DllCall("SetLayeredWindowAttributes", "Ptr", window.Hwnd, "UInt", 0, "UChar", 255, "UInt", 2)
            throw Error("Overlay layered presentation failed")
        return {Fits: true, Window: window, Cells: cells, Width: width, Height: height, Shown: false,
            Birth: record.Birth, GameHwnd: record.HWND, X: 0, Y: 0}
    }
    catch
    {
        try window.Destroy()
        throw
    }
}


; Two independently bound keycaps and two extension-owned descriptions.
; Each group remains in its own column, stacking its description only when
; the actual key and description cannot fit on the same line.
AddNativeMacroOverlayKeyPair(window, block, view, record, scale, pad, contentWidth, y, cells)
{
    spacing := Max(4, Round(8 * scale)), lane := (contentWidth - spacing) // 2
    inset := Max(3, Round(5 * scale)), rowHeight := 0
    for index, cell in block.Cells
    {
        x := pad + (index - 1) * (lane + spacing)
        value := ResolveNativeMacroOverlayCell(cell, view, record, "body")
        SetAccessibleTextFont(window, "s" GameLoginProgressFontSize(11, scale) " Bold c" value.Color, LauncherThemeFont())
        border := window.Add("Text", "x0 y0 w1 h1 Background967C47", "")
        fill := window.Add("Text", "x0 y0 w1 h1 Background18120B", "")
        key := AddGoldPromptText(window, "x0 y0 w" lane " BackgroundTrans +Wrap +0x80", value.Copy, true)
        keyWidth := Max(MeasureAccessibleSingleLineText(key, value.Copy).Width,
            MeasureAccessibleSingleLineText(key, cell.Sample = "" ? "F12" : cell.Sample).Width) + 2 * inset + 2
        keyWidth := Min(lane, Max(Round(40 * scale), keyWidth))
        keyTextW := keyWidth - 2 * inset - 2
        keyDisplay := MeasureAccessibleSingleLineText(key, value.Copy).Width > keyTextW
            ? StrReplace(value.Copy, "+", " + ") : value.Copy
        key.Text := keyDisplay
        keyHeight := Max(MeasureAccessibleWrappedText(key, keyDisplay, keyTextW),
            MeasureAccessibleWrappedText(key, cell.Sample, keyTextW), MeasureAccessibleWrappedText(key, "Ag", keyTextW))
            + 2 * inset + 2
        SetAccessibleTextFont(window, "s" GameLoginProgressFontSize(10, scale) " Norm cEDE1C9", LauncherThemeFont())
        label := AddGoldPromptText(window, "x0 y0 w" lane " BackgroundTrans +Wrap +0x80", cell.Copy, true)
        labelWidth := MeasureAccessibleSingleLineText(label, cell.Copy).Width + 4
        stack := keyWidth + spacing + labelWidth > lane
        if stack
        {
            keyX := x + (lane - keyWidth) // 2, keyY := y
            labelY := y + keyHeight + spacing
            labelHeight := MeasureAccessibleWrappedText(label, cell.Copy, lane) + 4
            label.Move(x, labelY, lane, labelHeight)
            height := keyHeight + spacing + labelHeight
        }
        else
        {
            groupWidth := keyWidth + spacing + labelWidth
            keyX := x + (lane - groupWidth) // 2, keyY := y
            labelHeight := MeasureAccessibleWrappedText(label, cell.Copy, labelWidth) + 4
            height := Max(keyHeight, labelHeight)
            keyY += (height - keyHeight) // 2
            label.Move(keyX + keyWidth + spacing, y + (height - labelHeight) // 2, labelWidth, labelHeight)
        }
        border.Move(keyX, keyY, keyWidth, keyHeight)
        fill.Move(keyX + 1, keyY + 1, keyWidth - 2, keyHeight - 2)
        key.Move(keyX + inset + 1, keyY + inset + 1, keyTextW, keyHeight - 2 * inset - 2)
        cells.Push({Control: key, Cell: cell, Style: "body", Width: keyTextW,
            Height: keyHeight - 2 * inset - 2, Copy: value.Copy, Color: value.Color, Keycap: true})
        rowHeight := Max(rowHeight, height)
    }
    return rowHeight
}

UpdateNativeMacroOverlayCells(overlay, view, record)
{
    for item in overlay.Cells
    {
        value := ResolveNativeMacroOverlayCell(item.Cell, view, record, item.Style)
        if value.Copy != item.Copy
        {
            ; Keycap widths are measured against the actual binding: reflow
            ; rather than clipping a longer newly saved modifier combination.
            if item.HasOwnProp("Keycap") || MeasureAccessibleWrappedText(item.Control, value.Copy, item.Width) + 2 > item.Height
                return false
        }
    }
    for item in overlay.Cells
    {
        value := ResolveNativeMacroOverlayCell(item.Cell, view, record, item.Style)
        if value.Color != item.Color
        {
            SetAccessibleTextFont(item.Control, "c" value.Color)
            item.Color := value.Color
        }
        if value.Copy != item.Copy
        {
            item.Control.Text := value.Copy
            item.Copy := value.Copy
        }
    }
    return true
}


; Keep presentation attached to the game's own movement notifications, just
; like the login card. The polling path still handles new content and resize.
TrackNativeMacroOverlay(overlay, hwnd)
{
    static callback := 0
    pid := 0
    threadId := DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", &pid, "UInt")
    if !threadId || !pid
        return
    overlay.Tracking := {Hwnd: hwnd, ThreadId: threadId, Hook: 0}
    if !callback
        callback := CallbackCreate(OnNativeMacroOverlayLocationChange)
    overlay.Tracking.Hook := DllCall("SetWinEventHook", "UInt", 0x800B, "UInt", 0x800B,
        "Ptr", 0, "Ptr", callback, "UInt", pid, "UInt", threadId, "UInt", 0, "Ptr")
}

StopNativeMacroOverlayTracking(overlay)
{
    if overlay.HasOwnProp("Tracking") && IsObject(overlay.Tracking)
    {
        hook := overlay.Tracking.Hook
        overlay.Tracking := 0
        if hook
            DllCall("UnhookWinEvent", "Ptr", hook, "Int")
    }
}

NativeMacroOverlayWindowVisible(hwnd)
{
    ; An inactive game still owns its overlay. Only actual window visibility
    ; matters here; input authorization remains a separate extension concern.
    if !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
        || !DllCall("IsWindowVisible", "Ptr", hwnd) || DllCall("IsIconic", "Ptr", hwnd)
        return false
    cloaked := 0
    try DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14, "UInt*", &cloaked, "UInt", 4, "Int")
    return !cloaked
}

PositionNativeMacroOverlay(overlay, hwnd)
{
    if !NativeMacroOverlayWindowVisible(hwnd)
        return false
    WinGetClientPos(&x, &y, &w, &h, "ahk_id " hwnd)
    if w < overlay.Width + 24 || h < overlay.Height + 24
        return false
    px := x + Max(12, Min(w - overlay.Width - 12, Round(w * 0.77 - overlay.Width / 2)))
    py := y + Max(12, Min(h - overlay.Height - 12, Round(h * 0.56 - overlay.Height / 2)))
    layout := {X: px, Y: py, Width: overlay.Width, Height: overlay.Height}
    if !PositionGameLoginProgress(overlay.Window.Hwnd, hwnd, layout,
        !overlay.Shown, px != overlay.X || py != overlay.Y)
        return false
    overlay.Shown := true, overlay.X := px, overlay.Y := py
    return true
}

OnNativeMacroOverlayLocationChange(hook, event, hwnd, objectId, childId, threadId, eventTime)
{
    global MacroSessionLinks
    previous := Critical("On")
    try
    {
        if event != 0x800B || objectId || childId
            return
        for _, link in MacroSessionLinks
        {
            overlay := link.HasOwnProp("Overlay") ? link.Overlay : 0
            if !IsObject(overlay) || !overlay.Shown || !overlay.HasOwnProp("Tracking")
                || !IsObject(overlay.Tracking) || overlay.Tracking.Hook != hook
                || overlay.Tracking.Hwnd != hwnd || !IsObject(link.Record)
                || link.Record.HWND != hwnd || link.Record.Birth != overlay.Birth
                || !link.Record.Handle
                || DllCall("WaitForSingleObject", "Ptr", link.Record.Handle, "UInt", 0, "UInt") != 258
                || DllCall("GetProcessId", "Ptr", link.Record.Handle, "UInt") != link.Record.PID
                continue
            if !NativeMacroOverlayWindowVisible(hwnd)
            {
                HideNativeMacroOverlay(link)
                return
            }
            ; Fast path: translate the already painted card; never read INI,
            ; rebuild the layout or take keyboard focus inside the callback.
            try PositionNativeMacroOverlay(overlay, hwnd)
            return
        }
    }
    finally Critical(previous)
}

RefreshNativeMacroOverlay(link)
{
    global AccessibilityTextSize
    if !IsObject(link.PanelSpec) || !link.PanelSpec.HasOwnProp("OverlaySpec") || !IsObject(link.PanelSpec.OverlaySpec)
        return
    candidate := 0
    try
    {
        if !NativeMacroOverlayGameReady(link)
        {
            DestroyNativeMacroOverlay(link)
            return
        }
        record := link.Record
        target := "ahk_id " record.HWND
        old := link.Overlay
        ; Never retain a prior character's card over a new lifetime or a
        ; different window; the cached view is also scoped by serial/birth.
        if IsObject(old) && (old.Birth != record.Birth || old.GameHwnd != record.HWND)
        {
            DestroyNativeMacroOverlay(link)
            old := 0
        }
        if !NativeMacroOverlayWindowVisible(record.HWND)
        {
            HideNativeMacroOverlay(link)
            return
        }
        spec := link.PanelSpec.OverlaySpec
        cacheKey := link.Serial "|" record.Birth
        view := link.State = "Ready" ? ReadNativeMacroOverlayView(link, spec, record) : 0
        if IsObject(view)
            link.OverlayView := view, link.OverlayViewKey := cacheKey
        else if link.State = "Ready" && link.HasOwnProp("OverlayViewKey") && link.OverlayViewKey = cacheKey
            view := link.OverlayView
        else if spec.InitialMode
            view := link.State = "Ready" ? spec.Initial : spec.Waiting
        else
        {
            HideNativeMacroOverlay(link)
            return
        }
        WinGetClientPos(&x, &y, &w, &h, target)
        if w < 320 || h < 240
        {
            HideNativeMacroOverlay(link)
            return
        }
        if IsObject(old) && (old.Width + 24 > w || old.Height + 24 > h)
            HideNativeMacroOverlay(link)
        portrait := GetCharacterLoginIconPath(record.CharacterSpecies, record.CharacterPortrait)
        layoutKey := record.Birth "|" w "|" h "|" A_ScreenDPI "|" AccessibilityTextSize "|" portrait
        if !IsObject(old) || old.LayoutKey != layoutKey || !UpdateNativeMacroOverlayCells(old, view, record)
        {
            scale := Min(A_ScreenDPI / 96, (w - 24) / spec.Width)
            Loop 5
            {
                if scale < 0.35
                    return
                candidate := CreateNativeMacroOverlay(spec, view, record, scale, h - 24)
                if candidate.Fits
                    break
                scale *= Min(0.92, (h - 24) / candidate.Height * 0.96)
            }
            if !candidate.Fits
                return
            candidate.LayoutKey := layoutKey
            if !NativeMacroOverlayGameReady(link) || !NativeMacroOverlayWindowVisible(record.HWND)
                return
            ; Reveal a complete replacement before retiring the previous
            ; card. No deliberate hide/destroy gap during ordinary reflow.
            if !PositionNativeMacroOverlay(candidate, record.HWND)
                return
            previous := Critical("On")
            try
            {
                link.Overlay := candidate
                candidate := 0
                TrackNativeMacroOverlay(link.Overlay, record.HWND)
                if IsObject(old)
                {
                    StopNativeMacroOverlayTracking(old)
                    try old.Window.Destroy()
                }
            }
            finally Critical(previous)
        }
        else if !PositionNativeMacroOverlay(old, record.HWND)
            HideNativeMacroOverlay(link)
    }
    catch
    {
        ; Keep a matching painted card on a transient layout error only
        ; while the same valid game window remains visible.
        try
        {
            if !NativeMacroOverlayGameReady(link)
                DestroyNativeMacroOverlay(link)
            else if !NativeMacroOverlayWindowVisible(link.Record.HWND)
                HideNativeMacroOverlay(link)
        }
        catch
            HideNativeMacroOverlay(link)
    }
    finally
    {
        if IsObject(candidate) && candidate.HasOwnProp("Window")
            try candidate.Window.Destroy()
    }
}

; Optional native ordered-list protocol v2, pure data helpers shared by the
; extension and host. The host has no knowledge of the extension's actions.
; All arbitrary strings are canonical UTF-8 hex, including empty strings.
ListV2Text(value, limit)
{
    return Type(value) = "String" && StrLen(value) <= limit
        && !RegExMatch(value, "[\x00-\x1F\x7F-\x9F\x{2028}\x{2029}]")
}

ListV2Hex(value)
{
    bytes := StrPut(value, "UTF-8"), data := Buffer(bytes, 0)
    StrPut(value, data, "UTF-8")
    result := ""
    Loop bytes - 1
        result .= Format("{:02X}", NumGet(data, A_Index - 1, "UChar"))
    return result
}

ListV2Unhex(value, limit)
{
    if StrLen(value) > limit * 8 || Mod(StrLen(value), 2) || !RegExMatch(value, "^[0-9A-F]*$")
        throw Error("Invalid list text encoding.")
    count := StrLen(value) // 2
    if !count
        return ""
    data := Buffer(count + 1, 0)
    Loop count
    {
        byte := Integer("0x" SubStr(value, A_Index * 2 - 1, 2))
        if !byte
            throw Error("Invalid null in list text.")
        NumPut("UChar", byte, data, A_Index - 1)
    }
    decoded := StrGet(data, count, "UTF-8")
    if !ListV2Text(decoded, limit) || ListV2Hex(decoded) != value
        throw Error("Invalid list text.")
    return decoded
}

ListV2Id(value)
{
    return !!RegExMatch(value, "^[a-z][a-z0-9_]{0,23}$")
}

ListV2Number(value, low, high)
{
    if !RegExMatch(value, "^(0|[1-9][0-9]{0,8})$") || value + 0 < low || value + 0 > high
        throw Error("Invalid list number.")
    return value + 0
}

; Optional extension-declared bounded numeric properties. Old rows and types
; retain their exact wire representation when no overrides are present.
ListV2NumericFields(value)
{
    fields := [], seen := Map()
    if value = ""
        return fields
    if !ListV2Text(value, 512)
        throw Error("Invalid numeric property definitions.")
    for record in StrSplit(value, ";")
    {
        bits := StrSplit(record, "|")
        if bits.Length != 5 || fields.Length >= 4 || !ListV2Id(bits[1]) || seen.Has(bits[1])
            || bits[2] = "" || !ListV2Text(bits[2], 64)
            throw Error("Invalid numeric property definition.")
        low := ListV2Number(bits[4], 0, 3600000), high := ListV2Number(bits[5], low, 3600000)
        fields.Push({Id: bits[1], Label: bits[2], Default: ListV2Number(bits[3], low, high), Low: low, High: high})
        seen[bits[1]] := true
    }
    return fields
}

ListV2NumericValues(value, fields := 0)
{
    values := Map()
    if value = ""
        return values
    if !ListV2Text(value, 128)
        throw Error("Invalid numeric property values.")
    for record in StrSplit(value, ";")
    {
        bits := StrSplit(record, "=")
        if bits.Length != 2 || values.Count >= 4 || !ListV2Id(bits[1]) || values.Has(bits[1])
            throw Error("Invalid numeric property value.")
        number := ListV2Number(bits[2], 0, 3600000)
        if IsObject(fields)
        {
            valid := false
            for field in fields
                if field.Id == bits[1] && number >= field.Low && number <= field.High
                    valid := true
            if !valid
                throw Error("Numeric property is outside its allowed range.")
        }
        values[bits[1]] := number
    }
    return values
}

ListV2NumericRow(row)
{
    return row.HasOwnProp("Numeric") ? row.Numeric : ""
}

; Generic row values are UI properties, not domain-specific storage values.
ListV2RowText(rows)
{
    if !(rows is Array) || rows.Length > 100
        throw Error("Too many list rows.")
    seen := Map(), result := "v2|"
    for index, row in rows
    {
        if !IsObject(row) || Type(row.Id) != "Integer" || row.Id < 1 || row.Id > 999999999
            || seen.Has(row.Id) || !ListV2Id(row.Kind) || !ListV2Text(row.Name, 64) || !ListV2Text(row.Value, 3000)
            throw Error("Invalid list row.")
        seen[row.Id] := true
        numeric := ListV2NumericRow(row)
        ListV2NumericValues(numeric)
        result .= (index = 1 ? "" : ",") row.Id ":" row.Kind ":" ListV2Hex(row.Value) ":" ListV2Hex(row.Name)
        if numeric != ""
            result .= ":" ListV2Hex(numeric)
    }
    if StrLen(result) > 30000
        throw Error("List row data exceeds limit.")
    return result
}

ListV2ParseRows(value)
{
    if StrLen(value) > 30000 || SubStr(value, 1, 3) != "v2|"
        throw Error("Invalid row format.")
    rows := [], body := SubStr(value, 4)
    if body != ""
        for record in StrSplit(body, ",")
        {
            bits := StrSplit(record, ":")
            if (bits.Length != 4 && bits.Length != 5) || rows.Length >= 100 || !ListV2Id(bits[2])
                throw Error("Invalid row record.")
            row := {Id: ListV2Number(bits[1], 1, 999999999), Kind: bits[2],
                Value: ListV2Unhex(bits[3], 3000), Name: ListV2Unhex(bits[4], 64)}
            if bits.Length = 5
                row.Numeric := ListV2Unhex(bits[5], 128)
            rows.Push(row)
        }
    if !(ListV2RowText(rows) == value)
        throw Error("Noncanonical list rows.")
    return rows
}

; Wire values are length-bounded and record-separated; no IniRead truncation
; or quote/whitespace interpretation for user-entered names or properties.
ListV2Line(fields*)
{
    result := ""
    for index, field in fields
        result .= (index = 1 ? "" : Chr(9)) field
    return result Chr(10)
}

ListV2Lines(text, limit)
{
    if StrLen(text) > limit || !RegExMatch(text, "^[\x09\x0A\x20-\x7E]*$") || StrLen(text) = 0 || SubStr(text, StrLen(text), 1) != Chr(10)
        throw Error("Invalid list wire text.")
    lines := StrSplit(SubStr(text, 1, StrLen(text) - 1), Chr(10))
    return lines
}

; V2 snapshot records: header, ordered groups, types, choices, ordered-route
; context/default steps, then lists. Exact record order is significant.
ListV2ParseView(text, expectedAck, expectedLists, allowSubset := false)
{
    try
    {
        lines := ListV2Lines(text, 262144), head := StrSplit(lines[1], Chr(9))
        if head.Length != 7 || head[1] != "LIST2" || ListV2Number(head[2], 0, 999999999) != expectedAck
            return 0
        listCount := ListV2Number(head[3], 1, 4), groupCount := ListV2Number(head[4], 1, 16)
        typeCount := ListV2Number(head[5], 1, 64), choiceCount := ListV2Number(head[6], 1, 64)
        routeCount := ListV2Number(head[7], 0, 64)
        if listCount != expectedLists
            return 0
        offset := 2, groups := [], groupIds := Map(), types := Map(), choices := [], routes := Map(), lists := []
        Loop groupCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 3 || bits[1] != "G" || !ListV2Id(bits[2]) || groupIds.Has(bits[2])
                return 0
            caption := ListV2Unhex(bits[3], 64)
            if caption = ""
                return 0
            groups.Push({Id: bits[2], Caption: caption, Choices: []}), groupIds[bits[2]] := groups[groups.Length]
        }
        Loop typeCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if (bits.Length != 8 && bits.Length != 9) || bits[1] != "T" || !ListV2Id(bits[2]) || types.Has(bits[2])
                || !RegExMatch(bits[3], "^(none|text|order)$") || !RegExMatch(bits[4], "^[01]$")
                return 0
            ; Hidden/saved-only types remain displayable but cannot be added.
            types[bits[2]] := {Id: bits[2], Editor: bits[3], Addable: bits[4] = "1",
                Label: ListV2Unhex(bits[5], 64), Prefix: ListV2Unhex(bits[6], 120), Suffix: ListV2Unhex(bits[7], 120),
                MaxLength: ListV2Number(bits[8], 0, 3000),
                NumericFields: ListV2NumericFields(bits.Length = 9 ? ListV2Unhex(bits[9], 512) : "")}
        }
        Loop choiceCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 5 || bits[1] != "C" || !groupIds.Has(bits[2]) || !types.Has(bits[3]) || !types[bits[3]].Addable
                return 0
            caption := ListV2Unhex(bits[4], 120), value := ListV2Unhex(bits[5], types[bits[3]].MaxLength)
            if caption = ""
                return 0
            choice := {Group: bits[2], Kind: bits[3], Caption: caption, Value: value}
            choices.Push(choice), groupIds[bits[2]].Choices.Push(choice)
        }
        for group in groups
            if !group.Choices.Length
                return 0
        Loop routeCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 4 || bits[1] != "O" || !types.Has(bits[2]) || types[bits[2]].Editor != "order" || routes.Has(bits[2])
                return 0
            kind := bits[2], context := ListV2Unhex(bits[3], 2000), count := ListV2Number(bits[4], 0, 100)
            if InStr(context, "#")
                return 0
            route := {Context: context, Steps: [], ByToken: Map(), Timing: Map(), AllowSubset: allowSubset}
            Loop count
            {
                step := StrSplit(lines[offset++], Chr(9))
                if (step.Length != 3 && step.Length != 5) || step[1] != "S" || !ListV2Id(step[2])
                    return 0
                caption := ListV2Unhex(step[3], 120)
                if caption = "" || (route.ByToken.Has(step[2]) && route.ByToken[step[2]] != caption)
                    return 0
                if step.Length = 5
                {
                    fallback := step[4], first := step[5]
                    if !ListV2RouteField(types[kind], fallback) || (first != "" && !ListV2RouteField(types[kind], first))
                        return 0
                    if route.Timing.Has(step[2]) && (route.Timing[step[2]].Fallback != fallback || route.Timing[step[2]].First != first)
                        return 0
                    route.Timing[step[2]] := {Fallback: fallback, First: first}
                }
                route.ByToken[step[2]] := caption, route.Steps.Push(step[2])
            }
            if route.Timing.Count
                for token in route.Steps
                    if !route.Timing.Has(token)
                        return 0
            routes[kind] := route
        }
        Loop listCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 2 || bits[1] != "L"
                return 0
            rows := ListV2ParseRows(bits[2])
            for row in rows
            {
                if !types.Has(row.Kind) || StrLen(row.Value) > types[row.Kind].MaxLength
                    return 0
                ListV2NumericValues(ListV2NumericRow(row), types[row.Kind].NumericFields)
            }
            lists.Push(rows)
        }
        if offset != lines.Length + 1
            return 0
        return {Groups: groups, Types: types, Choices: choices, Routes: routes, Lists: lists, Ack: expectedAck}
    }
    catch
        return 0
}

; Command is kept in a dedicated atomically published file. The ordinary
; panel command serial remains the single acknowledgement authority.
ListV2CommandText(serial, lists)
{
    if !(lists is Array) || lists.Length < 1 || lists.Length > 4
        throw Error("Invalid list count.")
    result := ListV2Line("APPLY2", ListV2Number(String(serial), 1, 999999999), lists.Length)
    for rows in lists
        result .= ListV2Line("L", ListV2RowText(rows))
    if StrLen(result) > 131072
        throw Error("List command exceeds limit.")
    return result
}

ListV2ParseCommand(text, serial, expectedLists)
{
    try
    {
        lines := ListV2Lines(text, 131072), head := StrSplit(lines[1], Chr(9))
        if head.Length != 3 || head[1] != "APPLY2" || ListV2Number(head[2], 1, 999999999) != serial
            || ListV2Number(head[3], 1, 4) != expectedLists || lines.Length != expectedLists + 1
            return 0
        lists := []
        Loop expectedLists
        {
            bits := StrSplit(lines[A_Index + 1], Chr(9))
            if bits.Length != 2 || bits[1] != "L"
                return 0
            lists.Push(ListV2ParseRows(bits[2]))
        }
        return ListV2CommandText(serial, lists) == text ? lists : 0
    }
    catch
        return 0
}

ListV2CloneRows(rows)
{
    return ListV2ParseRows(ListV2RowText(rows))
}

ListV2NewRow(rows, kind, value := "", name := "")
{
    if rows.Length >= 100
        return 0
    highest := 0
    for row in rows
        highest := Max(highest, row.Id)
    if highest >= 999999999
        return 0
    return {Id: highest + 1, Kind: kind, Value: value, Name: name}
}

ListV2RowCaption(row, view, honorName := true)
{
    if honorName && row.Name != ""
        return row.Name
    type := view.Types[row.Kind]
    return type.Editor = "order" ? type.Prefix : type.Prefix row.Value type.Suffix
}

; A stale route remains in the draft unchanged. Only an explicit restore or
; successful property edit adopts the currently advertised context.
ListV2OrderTokens(row, view)
{
    if !view.Routes.Has(row.Kind)
        return 0
    route := view.Routes[row.Kind]
    if row.Value == ""
        return route.Steps.Clone()
    parts := StrSplit(row.Value, "#")
    if parts.Length != 2 || parts[1] != route.Context || parts[2] = ""
        return 0
    tokens := StrSplit(parts[2], ",")
    return ListV2OrderMatches(tokens, route) ? tokens : 0
}

; Step overrides stay attached to their ordered token occurrence, not a page.
ListV2RouteField(type, id)
{
    for field in type.NumericFields
        if field.Id == id && field.Low = 0 && field.High = 3600000
            return field
    return 0
}

ListV2StepParts(value)
{
    bits := StrSplit(value, "~")
    if (bits.Length != 1 && bits.Length != 2) || !ListV2Id(bits[1])
        throw Error("Invalid ordered step.")
    return {Token: bits[1], Delay: bits.Length = 2 ? String(ListV2Number(bits[2], 0, 3600000)) : ""}
}

ListV2OrderMatches(tokens, route)
{
    subset := route.HasOwnProp("AllowSubset") && route.AllowSubset
    if tokens.Length > route.Steps.Length || (!tokens.Length && route.Steps.Length)
        || (!subset && tokens.Length != route.Steps.Length)
        return false
    remaining := Map()
    for token in route.Steps
        remaining[token] := remaining.Has(token) ? remaining[token] + 1 : 1
    for entry in tokens
    {
        try step := ListV2StepParts(entry)
        catch
            return false
        token := step.Token
        if step.Delay != "" && (!route.HasOwnProp("Timing") || !route.Timing.Has(token))
            return false
        if !remaining.Has(token) || remaining[token] = 0
            return false
        remaining[token] -= 1
    }
    return true
}

ListV2OrderValue(tokens, route)
{
    if !ListV2OrderMatches(tokens, route)
        throw Error("Invalid ordered properties.")
    if !tokens.Length
        return ""
    value := route.Context "#"
    for index, token in tokens
        value .= (index = 1 ? "" : ",") token
    if !ListV2Text(value, 3000)
        throw Error("Ordered property exceeds limit.")
    return value
}

; Generic opt-in list editor v2. All action kinds, labels, editable values,
; and ordered-property definitions come from the extension's validated view.
ReadNativeListV2View(link, spec)
{
    try
    {
        path := link.Folder "\list-view-v2.txt"
        if !FileExist(path) || InStr(FileExist(path), "L") || FileGetSize(path) > 262144
            return 0
        view := ListV2ParseView(FileRead(path, "UTF-8"), link.PanelSerial, spec.Names.Length,
            spec.HasOwnProp("RouteSubset") && spec.RouteSubset)
        if IsObject(view) && (!spec.HasOwnProp("NumericProperties") || !spec.NumericProperties)
            for kind, type in view.Types
                if type.NumericFields.Length
                    return 0
        if IsObject(view) && (!spec.HasOwnProp("RouteTiming") || !spec.RouteTiming)
            for kind, route in view.Routes
                if route.Timing.Count
                    return 0
        return view
    }
    catch
        return 0
}

NativeListV2DrawRegistry()
{
    static entries := Map()
    return entries
}

NativeListV2SubclassRegistry()
{
    static entries := Map()
    return entries
}

NativeListV2IsChoice(editor, index)
{
    return index >= 1 && index <= editor.ChoiceRows.Length && !editor.ChoiceRows[index].Header
}

NativeListV2NextChoice(editor, start, direction)
{
    index := start + direction
    while index >= 1 && index <= editor.ChoiceRows.Length
    {
        if NativeListV2IsChoice(editor, index)
            return index
        index += direction
    }
    return NativeListV2IsChoice(editor, start) ? start : editor.LastChoice
}

NativeListV2ChoiceChanged(editor, *)
{
    if editor.Closed || editor.Choosing
        return
    index := editor.Choice.Value
    if NativeListV2IsChoice(editor, index)
        editor.LastChoice := index
    else
    {
        editor.Choosing := true
        try editor.Choice.Choose(editor.LastChoice)
        finally editor.Choosing := false
    }
    NativeListV2UpdateActions(editor)
}

NativeListV2Choose(editor, index)
{
    if !NativeListV2IsChoice(editor, index)
        return
    editor.Choosing := true
    try editor.Choice.Choose(index), editor.LastChoice := index
    finally editor.Choosing := false
    NativeListV2UpdateActions(editor)
}

; Draw into the supplied native DC; no extra windows or external assets.
NativeListV2Rect(left, top, right, bottom)
{
    rect := Buffer(16, 0)
    NumPut("Int", left, "Int", top, "Int", right, "Int", bottom, rect)
    return rect
}

NativeListV2LineDraw(dc, x1, y1, x2, y2)
{
    DllCall("gdi32\MoveToEx", "Ptr", dc, "Int", x1, "Int", y1, "Ptr", 0)
    DllCall("gdi32\LineTo", "Ptr", dc, "Int", x2, "Int", y2)
}

NativeListV2DrawIcon(dc, left, top, right, bottom, color, edit)
{
    size := Max(8, Min(right - left, bottom - top) - 10)
    x := left + (right - left - size) // 2, y := top + (bottom - top - size) // 2
    pen := DllCall("gdi32\CreatePen", "Int", 0, "Int", Max(1, size // 10), "UInt", color, "Ptr")
    if !pen
        return
    oldPen := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", pen, "Ptr")
    try
    {
        if edit
        {
            inset := Max(2, size // 4)
            NativeListV2LineDraw(dc, x, y + size, x + inset, y + size - inset)
            NativeListV2LineDraw(dc, x + inset, y + size - inset, x + size, y + inset)
            NativeListV2LineDraw(dc, x + size, y + inset, x + size - inset, y)
            NativeListV2LineDraw(dc, x + size - inset, y, x, y + size - inset)
            NativeListV2LineDraw(dc, x, y + size - inset, x, y + size)
        }
        else
        {
            inset := Max(2, size // 6)
            NativeListV2LineDraw(dc, x, y + inset, x + size, y + inset)
            NativeListV2LineDraw(dc, x + size // 3, y, x + 2 * size // 3, y)
            NativeListV2LineDraw(dc, x + inset, y + inset * 2, x + inset, y + size)
            NativeListV2LineDraw(dc, x + inset, y + size, x + size - inset, y + size)
            NativeListV2LineDraw(dc, x + size - inset, y + size, x + size - inset, y + inset * 2)
            NativeListV2LineDraw(dc, x + size // 2, y + inset * 2, x + size // 2, y + size - inset)
        }
    }
    finally
    {
        if oldPen
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldPen)
        DllCall("gdi32\DeleteObject", "Ptr", pen)
    }
}

PaintNativeListV2(wParam, lParam)
{
    if !lParam
        return false
    kind := NumGet(lParam, 0, "UInt")
    if kind != 2 && kind != 3
        return false
    handle := NumGet(lParam, A_PtrSize = 8 ? 24 : 20, "Ptr"), registry := NativeListV2DrawRegistry()
    if !registry.Has(handle)
        return false
    entry := registry[handle], editor := entry.Editor
    if editor.Closed
        return false
    index := NumGet(lParam, 8, "UInt") + 1, state := NumGet(lParam, 16, "UInt")
    dc := NumGet(lParam, A_PtrSize = 8 ? 32 : 24, "Ptr"), offset := A_PtrSize = 8 ? 40 : 28
    left := NumGet(lParam, offset, "Int"), top := NumGet(lParam, offset + 4, "Int")
    right := NumGet(lParam, offset + 8, "Int"), bottom := NumGet(lParam, offset + 12, "Int")
    isChoice := entry.Role = "choice", heading := false, caption := ""
    if isChoice && index <= editor.ChoiceRows.Length
    {
        option := editor.ChoiceRows[index], heading := option.Header, caption := option.Caption
    }
    else if !isChoice
    {
        labels := entry.HasOwnProp("ListIndex") && editor.HasOwnProp("ListLabels")
            ? editor.ListLabels[entry.ListIndex] : editor.RowLabels
        if index <= labels.Length
            caption := labels[index]
    }
    active := isChoice || !entry.HasOwnProp("ListIndex") || editor.Index = entry.ListIndex
    selected := (state & 1) && !heading && active
    background := selected ? DllCall("user32\GetSysColor", "Int", 13, "UInt") : (isChoice ? 0x9DC9E0 : 0x121C24)
    foreground := selected ? DllCall("user32\GetSysColor", "Int", 14, "UInt") : (isChoice ? 0x142338 : 0xC9E1ED)
    area := NativeListV2Rect(left, top, right, bottom)
    brush := DllCall("gdi32\CreateSolidBrush", "UInt", background, "Ptr")
    if brush
    {
        DllCall("user32\FillRect", "Ptr", dc, "Ptr", area, "Ptr", brush)
        DllCall("gdi32\DeleteObject", "Ptr", brush)
    }
    saved := DllCall("gdi32\SaveDC", "Ptr", dc, "Int"), boldFont := 0
    if !saved
        return true
    try
    {
        font := DllCall("SendMessageW", "Ptr", handle, "UInt", 0x0031, "Ptr", 0, "Ptr", 0, "Ptr")
        if heading && font
        {
            definition := Buffer(92, 0)
            if DllCall("gdi32\GetObjectW", "Ptr", font, "Int", 92, "Ptr", definition, "Int") = 92
            {
                NumPut("Int", 700, definition, 16)
                boldFont := DllCall("gdi32\CreateFontIndirectW", "Ptr", definition, "Ptr")
            }
        }
        if font
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", boldFont ? boldFont : font)
        DllCall("gdi32\SetBkMode", "Ptr", dc, "Int", 1)
        DllCall("gdi32\SetTextColor", "Ptr", dc, "UInt", foreground)
        rowHeight := bottom - top, lane := Max(18, rowHeight)
        dragHint := !isChoice && editor.HasOwnProp("ListRows") && caption != ""
        inset := isChoice ? (heading ? 5 : Max(12, rowHeight // 2)) : 5
        if dragHint
        {
            number := Format("{:02}", index), extent := Buffer(8, 0)
            DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "WStr", number, "Int", StrLen(number), "Ptr", extent)
            numberWidth := Max(10, NumGet(extent, 0, "Int"))
            numberRect := NativeListV2Rect(left + 5, top, left + 5 + numberWidth, bottom)
            DllCall("user32\DrawTextW", "Ptr", dc, "WStr", number, "Int", -1, "Ptr", numberRect, "UInt", 0x0824)
            markWidth := Max(8, rowHeight // 2), markX := left + 5 + numberWidth + Max(3, rowHeight // 6)
            NativeListV2DrawCarets(dc, markX, top, markX + markWidth, bottom, foreground)
            inset := markX + markWidth + Max(4, rowHeight // 5) - left
            caption := SubStr(caption, StrLen(number) + 5)
        }
        end := !isChoice && caption != "" ? right - lane * 2 - 4 : right - 4
        textRect := NativeListV2Rect(left + inset, top, Max(left + inset, end), bottom)
        DllCall("user32\DrawTextW", "Ptr", dc, "WStr", caption, "Int", -1, "Ptr", textRect, "UInt", 0x8824)
        if !isChoice && caption != ""
        {
            rowActions := editor.RowActions
            for position, action in rowActions
                NativeListV2DrawIcon(dc, right - lane * (3 - position), top, right - lane * (2 - position), bottom, foreground, action = "edit")
        }
        if (state & 0x10) && !heading
            DllCall("user32\DrawFocusRect", "Ptr", dc, "Ptr", area)
    }
    finally
    {
        if saved
            DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", saved)
        if boldFont
            DllCall("gdi32\DeleteObject", "Ptr", boldFont)
    }
    return true
}

NativeListV2PointIndex(handle, lParam)
{
    hit := DllCall("SendMessageW", "Ptr", handle, "UInt", 0x01A9, "Ptr", 0, "Ptr", lParam, "UInt")
    return (hit >> 16) ? 0 : (hit & 0xFFFF) + 1
}

NativeListV2IconHit(editor, handle, lParam)
{
    listIndex := editor.Index
    if editor.HasOwnProp("ListRows")
        for candidate, control in editor.ListRows
            if control.Hwnd = handle
                listIndex := candidate
    index := NativeListV2PointIndex(handle, lParam), items := editor.Lists[listIndex]
    if index < 1 || index > items.Length
        return 0
    rect := Buffer(16, 0)
    if DllCall("SendMessageW", "Ptr", handle, "UInt", 0x0198, "Ptr", index - 1, "Ptr", rect, "Int") = -1
        return 0
    x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
    if x > 32767 || y > 32767 || y < NumGet(rect, 4, "Int") || y >= NumGet(rect, 12, "Int")
        return 0
    right := NumGet(rect, 8, "Int"), lane := Max(18, NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int"))
    if x < right - lane * 2 || x >= right
        return 0
    return {Index: index, Id: items[index].Id, List: listIndex, Action: editor.RowActions[x >= right - lane ? 2 : 1]}
}

NativeListV2ActivateIcon(editor, hit)
{
    if editor.Closed || editor.Busy || IsObject(editor.Child) || editor.Index != hit.List
        return
    items := editor.Lists[editor.Index]
    if hit.Index > items.Length || items[hit.Index].Id != hit.Id
        return
    editor.Rows.Choose(hit.Index)
    NativeListV2UpdateActions(editor)
    NativeListV2Action(editor, hit.Action)
}

; Native combo list headers are not selectable. Use the existing Win32 combo
; rather than a replacement menu. Only messages owned by this editor are
; intercepted. Icon clicks never become drag starts.
NativeListV2SubclassProc(handle, message, wParam, lParam, subclassId, data)
{
    try
    {
        result := NativeListV2HandleMessage(handle, message, wParam, lParam)
        if IsObject(result)
            return result.Value
    }
    catch
    {
        ; Unhandled native messages must still reach the original procedure.
    }
    result := DllCall("comctl32\DefSubclassProc", "Ptr", handle, "UInt", message, "Ptr", wParam, "Ptr", lParam, "Ptr")
    ; Selection, keyboard and native top-index changes remain native list
    ; operations. Synchronize the separate scrollbar, never repaint Windows.
    if message = 0x0100 || message = 0x0101 || message = 0x0201 || message = 0x0202
        || message = 0x020A || message = 0x0115 || message = 0x0197 || message = 0x0186
    {
        try
        {
            registry := NativeListV2SubclassRegistry()
            if registry.Has(handle)
            {
                entry := registry[handle], editor := entry.Editor
                if entry.Role = "rows" && entry.HasOwnProp("ListIndex") && editor.HasOwnProp("ScrollBars")
                    NativeListScrollSync(editor.ScrollBars[entry.ListIndex])
            }
        }
    }
    return result
}

NativeListV2HandleMessage(handle, message, wParam, lParam)
{
    registry := NativeListV2SubclassRegistry()
    if registry.Has(handle)
    {
        entry := registry[handle], editor := entry.Editor
        if entry.HasOwnProp("ScrollBar")
            return NativeListScrollMessage(entry, handle, message, wParam, lParam)
        if entry.Role = "rows" && entry.HasOwnProp("ListIndex") && editor.HasOwnProp("ScrollBars")
            && message = 0x020A && !editor.Closed && !editor.Busy && !IsObject(editor.Child)
        {
            bar := editor.ScrollBars[entry.ListIndex]
            NativeListScrollSync(bar)
            result := UpdateNotesMouseWheel(handle, bar.Page, bar.Refresh, wParam, lParam, message, handle)
            if Type(result) != "Integer" && bar.Page.MaxOffset > 1
                result := UpdateNotesMouseWheel(bar.Lane.Hwnd, bar.Page, bar.Refresh, wParam, lParam, message, handle)
            if Type(result) = "Integer"
                return {Value: result}
        }
        if entry.Role = "route-rows" && message = 0x0203
        {
            child := entry.Child
            index := NativeListV2PointIndex(handle, lParam)
            if !editor.Closed && !child.Closed && !child.Stale && !child.DragFrom && !IsObject(child.Detail)
                && index >= 1 && index <= child.Steps.Length && child.Route.Timing.Count
            {
                SetTimer(NativeListV2EditRouteAt.Bind(child, index, child.Steps[index]), -1)
                return {Value: 0}
            }
        }
        if !editor.Closed && !editor.Busy && !IsObject(editor.Child)
        {
            if entry.Role = "rows" && entry.HasOwnProp("ListIndex")
            {
                if message = 0x0007 || message = 0x0201 || message = 0x0203
                    NativeListV2SelectList(editor, entry.ListIndex)
                if message = 0x0100 && !NativeListV2SelectList(editor, entry.ListIndex)
                    return 0
            }
            if entry.Role = "rows" && (message = 0x001F || message = 0x0215)
                editor.IconPressed := 0
            if entry.Role = "rows" && (message = 0x0201 || message = 0x0202 || message = 0x0203)
            {
                hit := NativeListV2IconHit(editor, handle, lParam)
                if message = 0x0201 && IsObject(hit)
                {
                    DllCall("user32\SetCapture", "Ptr", handle, "Ptr")
                    editor.IconPressed := hit
                    return {Value: 0}
                }
                if message = 0x0203
                {
                    if IsObject(hit)
                        return {Value: 0}
                    index := NativeListV2PointIndex(handle, lParam), items := editor.Lists[editor.Index]
                    if !editor.DragFrom && !IsObject(editor.IconPressed) && index >= 1 && index <= items.Length
                    {
                        SetTimer(NativeListV2ActivateIcon.Bind(editor, {Index: index, Id: items[index].Id, List: editor.Index, Action: "edit"}), -1)
                        return {Value: 0}
                    }
                }
                if message = 0x0202 && IsObject(editor.IconPressed)
                {
                    prior := editor.IconPressed, editor.IconPressed := 0
                    if DllCall("user32\GetCapture", "Ptr") = handle
                        DllCall("user32\ReleaseCapture")
                    if IsObject(hit) && hit.Id = prior.Id && hit.List = prior.List && hit.Action = prior.Action
                        SetTimer(NativeListV2ActivateIcon.Bind(editor, hit), -1)
                    return {Value: 0}
                }
            }
            if entry.Role = "choice-list" && (message = 0x0201 || message = 0x0202 || message = 0x0203)
            {
                index := NativeListV2PointIndex(handle, lParam)
                if index && !NativeListV2IsChoice(editor, index)
                    return {Value: 0}
            }
            if (entry.Role = "choice" || entry.Role = "choice-list") && message = 0x0100
            {
                index := editor.Choice.Value
                switch wParam
                {
                    case 0x26, 0x25: target := NativeListV2NextChoice(editor, index, -1)
                    case 0x28, 0x27: target := NativeListV2NextChoice(editor, index, 1)
                    case 0x24: target := NativeListV2NextChoice(editor, 0, 1)
                    case 0x23: target := NativeListV2NextChoice(editor, editor.ChoiceRows.Length + 1, -1)
                    case 0x21, 0x22:
                        direction := wParam = 0x21 ? -1 : 1, target := index
                        Loop 8
                            target := NativeListV2NextChoice(editor, target, direction)
                    default: target := 0
                }
                if target
                {
                    NativeListV2Choose(editor, target)
                    return {Value: 0}
                }
            }
        }
    }
    return 0
}

; Synchronous owner-draw messages must not depend on the script message
; monitor being interruptible. Scope the native callback to this popup.
NativeListV2ParentDrawProc(handle, message, wParam, lParam, subclassId, data)
{
    if message = 0x002B ; WM_DRAWITEM
    {
        try
        {
            if PaintNativeListV2(wParam, lParam)
                return 1
        }
        catch
        {
            ; Preserve the original procedure for unhandled native messages.
        }
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", handle, "UInt", message, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

NativeListV2AttachControls(editor)
{
    draw := NativeListV2DrawRegistry(), subclasses := NativeListV2SubclassRegistry()
    editor.DrawHandles := [editor.Choice.Hwnd]
    draw[editor.Choice.Hwnd] := {Editor: editor, Role: "choice"}
    entries := []
    if editor.HasOwnProp("ListRows")
    {
        for index, rows in editor.ListRows
        {
            editor.DrawHandles.Push(rows.Hwnd)
            draw[rows.Hwnd] := {Editor: editor, Role: "rows", ListIndex: index}
            entries.Push([rows.Hwnd, "rows", index])
        }
    }
    else
    {
        editor.DrawHandles.Push(editor.Rows.Hwnd)
        draw[editor.Rows.Hwnd] := {Editor: editor, Role: "rows"}
        entries.Push([editor.Rows.Hwnd, "rows", 0])
    }
    info := Buffer(A_PtrSize = 8 ? 64 : 52, 0)
    NumPut("UInt", info.Size, info, 0)
    if !DllCall("user32\GetComboBoxInfo", "Ptr", editor.Choice.Hwnd, "Ptr", info, "Int")
        return false
    listHandle := NumGet(info, 40 + A_PtrSize * 2, "Ptr")
    if !listHandle
        return false
    if editor.HasOwnProp("ScrollBars")
    {
        editor.ScrollTexture := NativeListScrollLoadTexture()
        for index, bar in editor.ScrollBars
            for part in ["Up", "Track", "Down"]
                entries.Push([bar.%part%.Hwnd, "gold-" part, index])
    }
    editor.SubclassCallback := CallbackCreate(NativeListV2SubclassProc, , 6)
    entries.Push([editor.Choice.Hwnd, "choice", 0], [listHandle, "choice-list", 0])
    for entry in entries
    {
        handle := entry[1]
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", handle, "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "UPtr", 0, "Int")
            return false
        editor.Subclasses.Push(handle)
        subclasses[handle] := {Editor: editor, Role: entry[2]}
        if entry[3]
            subclasses[handle].ListIndex := entry[3]
        if InStr(entry[2], "gold-") = 1
            subclasses[handle].ScrollBar := editor.ScrollBars[entry[3]]
    }
    editor.ParentDrawCallback := CallbackCreate(NativeListV2ParentDrawProc, "Fast", 6)
    if !DllCall("comctl32\SetWindowSubclass", "Ptr", editor.Gui.Hwnd,
        "Ptr", editor.ParentDrawCallback, "UPtr", 0x4C33, "UPtr", 0, "Int")
        return false
    editor.ParentDrawHandle := editor.Gui.Hwnd
    return true
}

NativeListV2DetachControls(editor)
{
    if editor.HasOwnProp("ScrollBars")
        for bar in editor.ScrollBars
            NativeListScrollClose(bar)
    parent := editor.ParentDrawHandle
    if parent && (!DllCall("IsWindow", "Ptr", parent)
        || DllCall("comctl32\RemoveWindowSubclass", "Ptr", parent,
            "Ptr", editor.ParentDrawCallback, "UPtr", 0x4C33, "Int"))
        editor.ParentDrawHandle := 0
    draw := NativeListV2DrawRegistry(), subclasses := NativeListV2SubclassRegistry()
    for handle in editor.DrawHandles
        if draw.Has(handle)
            draw.Delete(handle)
    editor.DrawHandles := []
    retained := []
    for handle in editor.Subclasses
    {
        if subclasses.Has(handle)
            subclasses.Delete(handle)
        if DllCall("IsWindow", "Ptr", handle)
            && !DllCall("comctl32\RemoveWindowSubclass", "Ptr", handle, "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "Int")
            retained.Push(handle)
    }
    editor.Subclasses := retained
    ; Do not free a callback still installed on a live native control.
}

NativeListV2ReleaseCallback(editor)
{
    if !editor.ParentDrawHandle || !DllCall("IsWindow", "Ptr", editor.ParentDrawHandle)
    {
        editor.ParentDrawHandle := 0
        if editor.ParentDrawCallback
            CallbackFree(editor.ParentDrawCallback), editor.ParentDrawCallback := 0
    }
    for handle in editor.Subclasses
        if DllCall("IsWindow", "Ptr", handle)
            return
    editor.Subclasses := []
    if editor.HasOwnProp("ScrollTexture") && IsObject(editor.ScrollTexture)
    {
        DllCall("gdiplus\GdipDisposeImage", "Ptr", editor.ScrollTexture.Image)
        ObjRelease(editor.ScrollTexture.Stream)
        editor.ScrollTexture := 0
    }
    if editor.HasOwnProp("ScrollBars")
        editor.ScrollBars := []
    if editor.SubclassCallback
        CallbackFree(editor.SubclassCallback), editor.SubclassCallback := 0
}

NativeListV2SetItemHeights(editor)
{
    scale := editor.Gui.HasOwnProp("OwnedContentScale") ? editor.Gui.OwnedContentScale : 1
    rowHeight := Max(12, Round(editor.RowHeight * scale)), choiceHeight := Max(12, Round(editor.ChoiceHeight * scale))
    controls := editor.HasOwnProp("ListRows") ? editor.ListRows : [editor.Rows]
    for control in controls
        DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x01A0, "Ptr", 0, "Ptr", rowHeight)
    DllCall("SendMessageW", "Ptr", editor.Choice.Hwnd, "UInt", 0x0153, "Ptr", 0, "Ptr", choiceHeight)
    DllCall("SendMessageW", "Ptr", editor.Choice.Hwnd, "UInt", 0x0153, "Ptr", -1, "Ptr", choiceHeight)
    if editor.HasOwnProp("ChoiceDropWidth")
        DllCall("SendMessageW", "Ptr", editor.Choice.Hwnd, "UInt", 0x0160, "Ptr", Max(1, Round(editor.ChoiceDropWidth * scale)), "Ptr", 0)
    if editor.HasOwnProp("ScrollBars")
        for bar in editor.ScrollBars
            NativeListScrollSync(bar)
}

; Generic modern-list layout: one list fills the window; two lists share
; columns at wide widths or stack at narrower widths. No package identity.
NativeBalancedCopy(control, copy, width)
{
    if InStr(copy, Chr(10)) || MeasureAccessibleSingleLineText(control, copy).Width <= width
        return copy
    words := StrSplit(copy, " "), lines := [], line := ""
    for word in words
    {
        candidate := line = "" ? word : line " " word
        if line != "" && MeasureAccessibleSingleLineText(control, candidate).Width > width
            lines.Push(line), line := word
        else
            line := candidate
    }
    lines.Push(line)
    if lines.Length > 1 && !InStr(lines[-1], " ")
    {
        prior := lines[-2], split := InStr(prior, " ", , -1)
        if split
        {
            last := SubStr(prior, split + 1) " " lines[-1]
            if MeasureAccessibleSingleLineText(control, last).Width <= width
                lines[-2] := SubStr(prior, 1, split - 1), lines[-1] := last
        }
    }
    result := ""
    for line in lines
        result .= (result = "" ? "" : Chr(10)) line
    return result
}

AddNativeBalancedCopy(popup, x, y, width, copy, centered := true)
{
    control := AddGoldPromptText(popup, "x" x " y" y " w" width " BackgroundTrans +Wrap", copy, centered)
    control.Text := NativeBalancedCopy(control, copy, Max(1, width - 8))
    height := Max(24, MeasureAccessibleWrappedText(control, control.Text, width) + 6)
    control.Move(, , , height)
    return y + height
}

NativeListV2FocusLabels(editor)
{
    caption := editor.Spec.HasOwnProp("Content") ? editor.Spec.Content.FocusCaption : "Focused List"
    for index, label in editor.ListFocus
    {
        copy := editor.ListFocus.Length > 1 && editor.Index = index ? caption : ""
        if label.Text != copy
        {
            if editor.HasOwnProp("FramedControls") && editor.FramedControls
                SetNativeGoldCaption(label, copy)
            else
                label.Text := copy
        }
    }
}

NativeListV2DrawCarets(dc, left, top, right, bottom, foreground)
{
    center := (left + right) // 2, middle := (top + bottom) // 2
    half := Max(2, (right - left - 2) // 2), rise := Max(2, (bottom - top) // 7)
    pen := DllCall("gdi32\CreatePen", "Int", 0, "Int", 1, "UInt", foreground, "Ptr")
    if !pen
        return
    oldPen := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", pen, "Ptr")
    try
    {
        NativeListV2LineDraw(dc, center - half, middle - 2, center, middle - 2 - rise)
        NativeListV2LineDraw(dc, center, middle - 2 - rise, center + half, middle - 2)
        NativeListV2LineDraw(dc, center - half, middle + 2, center, middle + 2 + rise)
        NativeListV2LineDraw(dc, center, middle + 2 + rise, center + half, middle + 2)
    }
    finally
    {
        if oldPen
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldPen)
        DllCall("gdi32\DeleteObject", "Ptr", pen)
    }
}

; Actual screen-coordinate hit testing: blank destination space appends.
NativeListV2DropTarget(editor, point, autoScroll := false)
{
    for index, rows in editor.ListRows
    {
        pt := Buffer(8, 0), rect := Buffer(16, 0)
        NumPut("Int64", point, pt)
        if !DllCall("user32\ScreenToClient", "Ptr", rows.Hwnd, "Ptr", pt)
            || !DllCall("user32\GetClientRect", "Ptr", rows.Hwnd, "Ptr", rect)
            continue
        x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")
        if x < 0 || y < 0 || x >= NumGet(rect, 8, "Int") || y >= NumGet(rect, 12, "Int")
            continue
        count := editor.Lists[index].Length
        if autoScroll && count
        {
            height := NumGet(rect, 12, "Int")
            itemHeight := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int")
            if itemHeight > 0
            {
                topIndex := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Int")
                page := Max(1, Floor(height / itemHeight))
                edge := Max(4, Min(itemHeight // 2, height // 4))
                direction := y < edge ? -1 : (y >= height - edge ? 1 : 0)
                nextTop := Max(0, Min(Max(0, count - page), topIndex + direction))
                if direction && nextTop != topIndex && A_TickCount - editor.DragScrollTick >= 120
                {
                    editor.DragScrollTick := A_TickCount
                    DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x0197, "Ptr", nextTop, "Ptr", 0)
                }
            }
        }
        row := DllCall("comctl32\LBItemFromPt", "Ptr", rows.Hwnd, "Int64", point, "Int", 0, "Int") + 1
        if row >= 1 && row <= count
        {
            itemRect := Buffer(16, 0)
            if DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x0198, "Ptr", row - 1, "Ptr", itemRect, "Int") = -1
                return 0
            mid := (NumGet(itemRect, 4, "Int") + NumGet(itemRect, 12, "Int")) // 2
            return {List: index, Row: row, Insert: row + (y >= mid ? 1 : 0), Blank: false}
        }
        if count
        {
            last := Buffer(16, 0)
            if DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x0198, "Ptr", count - 1, "Ptr", last, "Int") = -1
                || y < NumGet(last, 12, "Int")
                return 0
        }
        return {List: index, Row: count, Insert: count + 1, Blank: true}
    }
    return 0
}

NativeListV2MoveAcross(editor, source, from, expectedId, destination, insertAt)
{
    if source = destination || source < 1 || destination < 1
        || source > editor.Lists.Length || destination > editor.Lists.Length
        return false
    original := editor.Lists[source], target := editor.Lists[destination]
    if from < 1 || from > original.Length || original[from].Id != expectedId
        || insertAt < 1 || insertAt > target.Length + 1 || target.Length >= 100
        return false
    try
    {
        sourceDraft := original.Clone(), targetDraft := target.Clone()
        row := ListV2CloneRows([sourceDraft.RemoveAt(from)])[1], nextId := editor.NextIds[destination]
        for existing in targetDraft
            if existing.Id = row.Id
            {
                if nextId > 999999999
                    return false
                row.Id := nextId
                break
            }
        targetDraft.InsertAt(insertAt, row)
        listsDraft := editor.Lists.Clone()
        listsDraft[source] := sourceDraft, listsDraft[destination] := targetDraft
        ListV2CommandText(999999999, listsDraft)
        nextId := Max(nextId, row.Id + 1)
    }
    catch
        return false
    editor.Lists[source] := sourceDraft, editor.Lists[destination] := targetDraft
    editor.NextIds[destination] := nextId
    return true
}

NativeListV2Drag(editor, handle, notification, lParam)
{
    point := NumGet(lParam, A_PtrSize * 2, "Int64")
    if notification = 1157
    {
        source := 0
        for index, rows in editor.ListRows
            if rows.Hwnd = handle
                source := index
        if !source || !NativeListV2SelectList(editor, source)
            return 0
        hit := NativeListV2DropTarget(editor, point)
        if !IsObject(hit) || hit.List != source || hit.Blank
            return 0
        editor.DragFrom := hit.Row, editor.DragList := source, editor.DragId := editor.Lists[source][hit.Row].Id
        editor.DragScrollTick := A_TickCount
        return 1
    }
    if !editor.DragFrom || !editor.HasOwnProp("DragList") || !editor.DragList
        || editor.ListRows[editor.DragList].Hwnd != handle
        return 0
    source := editor.DragList, from := editor.DragFrom, id := editor.DragId
    if notification = 1158
    {
        hit := NativeListV2DropTarget(editor, point, true)
        if !IsObject(hit)
            return 1
        if hit.List = source
            return hit.Row >= 1 ? 3 : 1
        return editor.Lists[hit.List].Length < 100 ? 3 : 1
    }
    if notification != 1159 && notification != 1160
        return 0
    editor.DragFrom := 0, editor.DragList := 0, editor.DragId := 0
    if notification = 1159
    {
        hit := NativeListV2DropTarget(editor, point)
        if IsObject(hit) && from <= editor.Lists[source].Length && editor.Lists[source][from].Id = id
        {
            if hit.List = source
            {
                ; Preserve the previous same-list reorder behavior.
                if NativeMacroListMove(editor.Lists[source], from, hit.Row)
                    NativeListV2RefreshRows(editor, hit.Row)
                else
                    editor.Rows.Choose(from)
                NativeListV2UpdateActions(editor)
                return 0
            }
            if NativeListV2MoveAcross(editor, source, from, id, hit.List, hit.Insert)
            {
                NativeListV2SelectList(editor, source)
                NativeListV2RefreshRows(editor, Min(from, editor.Lists[source].Length))
                NativeListV2SelectList(editor, hit.List)
                NativeListV2RefreshRows(editor, hit.Insert)
                return 0
            }
        }
    }
    NativeListV2SelectList(editor, source)
    if from <= editor.Lists[source].Length
        editor.Rows.Choose(from)
    NativeListV2UpdateActions(editor)
    return 0
}

NativeGoldScrollFill(dc, left, top, right, bottom, color)
{
    if right <= left || bottom <= top
        return
    rect := NativeListV2Rect(left, top, right, bottom)
    brush := DllCall("gdi32\CreateSolidBrush", "UInt", color, "Ptr")
    if brush
    {
        DllCall("user32\FillRect", "Ptr", dc, "Ptr", rect, "Ptr", brush)
        DllCall("gdi32\DeleteObject", "Ptr", brush)
    }
}

; The Game Chat renderer is WinForms in a different process. Use its exact
; pinned artwork and geometry, and the existing AHK release-note scrollbar
; mouse-wheel, track jump and capture/drag handlers. No Windows bar underneath.
NativeListScrollTextureText()
{
    return "iVBORw0KGgoAAAANSUhEUgAAABQAAADUBAMAAABuTx6KAAAAMFBMVEXKtYKllGuNflt8a0tZSjNAOCkwJRgfGRMYFBASEQ8RDgwPDQsODAoNCwkMCgkJCAczH5RcAAAEpElEQVR42m2Vz24mVxHFf1W+WVpd1SZkEZHp/myZrT0THiBKsk8kBI8wLwQvAYIVCyQ2QQoL0GRsKZtI2P21R8kCKelbDUIChLtY3M+xF+xKpVt/zqlzq2Sy7XVd368XIvtffmYA/LDEzZQ4spUS8qJbO+H+XwXRny1Xp8OfPy9k/9N//+adj79CIeO30wqoEdvV8lWQmuR9zWkGBaYgrkEjuApbgmhe314lihEu9q1Y2cjVU7qg7MDpVoWyirwcXv3z8nefFyP/ANz8jRL56gbp1u28RD9mGCZejj8+nQHkReGk/8H77x11YYUYBUUsSr15BWKyvVWO/vJHQ7o1z8uKG2CblpTTAeD+m5LIR5WTD3/xpXqaOL2lqBDhtgAFEM81SO1gt7OcQQOSEUAJtjsjamiF7vYfhqOjwTKPHaYC5GtfW5jadjeAIoQtVwgKpNuWoJFsbyzWRAOGRToINbCEwLSCsLJEKJDAgum9yAyWgkqayCCeUpQI38VKqpMZunsOai3O2twgwNA58JxqZJSEStY30uZGRmLlXgiquFBOAGMhKEMSAImOgglkAzRgSKt2kTSiUpxAsikqEZpKIOgbO5AYptfCDOBoa1EAHdJT2KJKAe4MbkGDmmokqQDhlm1uSc9hhD7XXgkFGajri6QAA1VxU4OTju+uW79qsAdFMp4Hm1ACbDPy0GR/IRYoSawjnqhBVu30AKgKceB3WccwNAR5tt8diynpS0xvLqs0bBk9KFQnb6WhmHvL2dCAex2zgoIMgUWEWtBnL1uigyEuY4ppSAY4gs6NM2+sZxqSFBMsWBYokN5o1YCQ9IP69mSQaAdLCE7oJQx7wzE1GAk5wJQOAysI2J6/OzqnBBZZ0RnDMkE0CGJ1b9i6OQOjtGlXhaZqywzUIjGoGSrG3c5BTIFldQDdw/aFmIAeI0Ne2WLoC0nPabUVvQRhm2mAMCqJzoCQQuh8+AWYduDevAMwGoGVERHpZYMCVmVkRRTCADvojNVoMxY2aWbiw2GaEJKSoSCgY7R/gcXuGFM8r1jejE6hMpnVi9rWSlgeBPMMMgStsKu7rKCZeBdJogSzrcwRmkYF2zDtYbrLHkJXsMAdKyGQzuCUCq5igHbpq1W8io4RwAKoW1aI2bIA1aWrgc6QNWMCncFqVjIUsJzZgT4DqBUxHZFLSwlDgaORChSEvj+7PfsTBbaXAMcU+O+vAfmUEpkVkHpYTACh0RYMoEG7XpiGNEtQ2nohRbvv43R8sPIxGU/NeCxh8eg9VMCUxxL1McwfqvH0QfyfvE86Q/MBRTxNth3KGSp+SGbaP0HxiG14aPegXYAs7ZMj9nUJjj5CUqCQXxiespwXTsYE4aSX279e7QHkTG6kLpFxNoTO/e55rjaFya+26y4A3i7x+88e7qbX7++m+lsPd3NFdsM+9D9fFstumra7/l0psG6R+/Xd1HYj9t5EMGblBLQil4SegmZwaex2NdThxOg/cdSNMvantLsZH2hPy7Dp8/euo8noxy8v5WtKzW9/DnBPMaZbHMnz8qOfvN3YOZfvXnv4Nq1nF7o+q8sUkhP6+shJzLv1fz0bX3/jI3z6AAAAAElFTkSuQmCC"
}

NativeListScrollLoadTexture()
{
    encoded := NativeListScrollTextureText(), size := 0
    if !DllCall("crypt32\CryptStringToBinaryW", "WStr", encoded, "UInt", 0, "UInt", 1,
        "Ptr", 0, "UInt*", &size, "Ptr", 0, "Ptr", 0, "Int") || !size
        throw Error("Could not decode the shared scrollbar artwork.")
    bytes := Buffer(size)
    if !DllCall("crypt32\CryptStringToBinaryW", "WStr", encoded, "UInt", 0, "UInt", 1,
        "Ptr", bytes, "UInt*", &size, "Ptr", 0, "Ptr", 0, "Int")
        throw Error("Could not decode the shared scrollbar artwork.")
    stream := DllCall("shlwapi\SHCreateMemStream", "Ptr", bytes, "UInt", size, "Ptr")
    if !stream
        throw Error("Could not open the shared scrollbar artwork.")
    image := 0, width := 0, height := 0
    try
    {
        if DllCall("gdiplus\GdipCreateBitmapFromStream", "Ptr", stream, "Ptr*", &image)
            || DllCall("gdiplus\GdipGetImageWidth", "Ptr", image, "UInt*", &width)
            || DllCall("gdiplus\GdipGetImageHeight", "Ptr", image, "UInt*", &height)
            || !width || height < 54
            throw Error("Invalid shared scrollbar artwork.")
        return {Stream: stream, Image: image, Width: width, Height: height}
    }
    catch
    {
        if image
            DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
        ObjRelease(stream)
        throw
    }
}

NativeListScrollCreate(editor, rows, x, y, height)
{
    popup := editor.Gui
    ; The invisible fixed bounds control participates in the existing DPI
    ; scaler; actual visible parts occupy the same lane only on overflow.
    lane := popup.Add("Text", "x" x " y" y " w20 h" height " Hidden", "")
    parts := []
    Loop 3
        parts.Push(popup.Add("Text", "x" x " y" y " w20 h20 +0x100 Hidden Background000000", ""))
    ; The thumb is geometry only. The track owns its pixels and input.
    ; Retain a hidden HWND for the shared screen-coordinate drag helper.
    parts.Push(popup.Add("Text", "x" x " y" y " w20 h20 Hidden", ""))
    bar := {Editor: editor, Rows: rows, Lane: lane, Up: parts[1], Track: parts[2], Down: parts[3], Thumb: parts[4],
        Page: {Closed: false, Offset: 1, MaxOffset: 1, VisibleRows: 1, Total: 0},
        Drag: {Active: false, StartY: 0, StartOffset: 1, Timer: 0, PanelHwnd: popup.Hwnd}, Syncing: false}
    bar.Refresh := NativeListScrollApply.Bind(bar)
    return bar
}

NativeListScrollClose(bar)
{
    bar.Page.Closed := true
    if bar.Drag.Active
    {
        bar.Drag.Active := false
        if IsObject(bar.Drag.Timer)
            SetTimer(bar.Drag.Timer, 0)
        if DllCall("user32\GetCapture", "Ptr") = bar.Drag.PanelHwnd
            DllCall("user32\ReleaseCapture")
    }
    bar.Drag.Timer := 0, bar.Refresh := 0
}

NativeListScrollApply(bar, *)
{
    if bar.Page.Closed || bar.Editor.Closed || bar.Syncing || !DllCall("IsWindow", "Ptr", bar.Rows.Hwnd)
        return
    page := bar.Page
    page.Offset := Max(1, Min(page.MaxOffset, page.Offset))
    if bar.HasOwnProp("ApplyViewport")
    {
        bar.ApplyViewport.Call(page.Offset)
        NativeListScrollSync(bar)
        return
    }
    DllCall("SendMessageW", "Ptr", bar.Rows.Hwnd, "UInt", 0x0197, "Ptr", page.Offset - 1, "Ptr", 0)
    NativeListScrollSync(bar)
}

NativeListScrollSync(bar)
{
    if bar.Page.Closed || bar.Editor.Closed || bar.Syncing || !DllCall("IsWindow", "Ptr", bar.Rows.Hwnd)
        return
    bar.Syncing := true
    try
    {
        if bar.HasOwnProp("SyncViewport")
        {
            bar.SyncViewport.Call(bar.Page)
            NativeListScrollLayout(bar)
            return
        }
        rows := bar.Rows, page := bar.Page
        ; The ListBox never owns a visible vertical scrollbar. Keep native
        ; row selection/top-index handling; the separate control scrolls it.
        if DllCall("user32\GetWindowLongW", "Ptr", rows.Hwnd, "Int", -16, "Int") & 0x200000
            DllCall("user32\ShowScrollBar", "Ptr", rows.Hwnd, "Int", 1, "Int", 0)
        rows.GetPos(&rx, &ry, &rw, &rh)
        bar.Lane.GetPos(&x, &y, &w, &h)
        client := Buffer(16, 0)
        DllCall("user32\GetClientRect", "Ptr", rows.Hwnd, "Ptr", client)
        itemH := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int")
        count := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x018B, "Ptr", 0, "Ptr", 0, "Int")
        page.Total := Max(0, count), page.VisibleRows := Max(1, Floor(NumGet(client, 12, "Int") / Max(1, itemH)))
        page.MaxOffset := Max(1, page.Total - page.VisibleRows + 1)
        page.Offset := Max(1, Min(page.MaxOffset, 1 + DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Int")))
        MoveMacroTextIfChanged(rows, rx, ry, x - rx + (page.MaxOffset > 1 ? 0 : w), rh)
        NativeListScrollLayout(bar)
    }
    finally
        bar.Syncing := false
}

; Shared artwork and geometry for native ListBox and recycled row viewports.
NativeListScrollLayout(bar)
{
    page := bar.Page
    bar.Lane.GetPos(&x, &y, &w, &h)
    if page.MaxOffset <= 1
    {
        for part in ["Up", "Track", "Down"]
            if bar.%part%.Visible
                bar.%part%.Visible := false
        return
    }
    ; The same dimensions and scroll ratio as Game Chat's
    ; PaintGoldScrollbar / GoldScrollbarThumbY (20 wide, 27px caps).
    cap := Min(Max(1, Round(w * 27 / 20)), Max(1, (h - 1) // 2))
    trackH := Max(1, h - cap * 2)
    thumbH := Min(trackH, Max(Min(w, trackH), Floor(trackH * Min(page.Total, page.VisibleRows) / Max(1, page.Total))))
    thumbY := y + cap + Floor((trackH - thumbH) * (page.Offset - 1) / Max(1, page.MaxOffset - 1))
    MoveMacroTextIfChanged(bar.Up, x, y, w, cap)
    MoveMacroTextIfChanged(bar.Track, x, y + cap, w, trackH)
    MoveMacroTextIfChanged(bar.Down, x, y + h - cap, w, cap)
    MoveMacroTextIfChanged(bar.Thumb, x + Round(w * 5 / 20), thumbY, Max(1, Round(w * 10 / 20)), thumbH)
    for part in ["Up", "Track", "Down"]
        if !bar.%part%.Visible
            bar.%part%.Visible := true
    ; A single buffered track paint includes the thumb. Do not expose
    ; an overlapping sibling window or change the prompt's z-order.
    DllCall("user32\InvalidateRect", "Ptr", bar.Track.Hwnd, "Ptr", 0, "Int", 0)
}

NativeListScrollMessage(entry, handle, message, wParam, lParam)
{
    bar := entry.ScrollBar, editor := bar.Editor
    part := SubStr(entry.Role, 6)
    if message = 0x0014
        return {Value: 1}
    if message = 0x000F || message = 0x0318
    {
        if message = 0x0318
            NativeListScrollPaint(bar, part, handle, wParam)
        else
        {
            paint := Buffer(A_PtrSize = 8 ? 72 : 64, 0)
            dc := DllCall("user32\BeginPaint", "Ptr", handle, "Ptr", paint, "Ptr")
            try NativeListScrollPaint(bar, part, handle, dc)
            finally DllCall("user32\EndPaint", "Ptr", handle, "Ptr", paint)
        }
        return {Value: 0}
    }
    if editor.Closed || editor.Busy || IsObject(editor.Child) || bar.Page.Closed
        return 0
    if message = 0x020A
    {
        NativeListScrollSync(bar)
        result := UpdateNotesMouseWheel(bar.Lane.Hwnd, bar.Page, bar.Refresh, wParam, lParam, message, handle)
        if Type(result) = "Integer"
            return {Value: result}
    }
    if message = 0x0201
    {
        NativeListScrollSync(bar)
        if part = "Up" || part = "Down"
        {
            step := bar.HasOwnProp("ArrowStep") ? bar.ArrowStep : 3
            bar.Page.Offset += part = "Up" ? -step : step
            NativeListScrollApply(bar)
        }
        else
        {
            ; Reuse the release-note scrollbar's proven capture and timer.
            StartUpdateNotesDrag(bar.Drag.PanelHwnd, bar.Thumb.Hwnd, bar.Track.Hwnd, bar.Drag,
                bar.Page, bar.Refresh, wParam, lParam, message, handle)
            if bar.Drag.Active && bar.HasOwnProp("PollDrag") && bar.PollDrag
                SetTimer(bar.Drag.Timer, 0)
            if !bar.Drag.Active
                JumpMissedUpdateList(bar.Page, bar.Track, bar.Refresh)
        }
        return {Value: 0}
    }
    return 0
}

NativeListScrollPaint(bar, part, handle, target)
{
    if !target || !bar.Editor.HasOwnProp("ScrollTexture") || !IsObject(bar.Editor.ScrollTexture)
        return
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", handle, "Ptr", bounds)
        return
    w := NumGet(bounds, 8, "Int"), h := NumGet(bounds, 12, "Int")
    if w < 1 || h < 1
        return
    dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", target, "Ptr")
    if !dc
        return
    bitmap := 0, oldBitmap := 0, graphics := 0
    try
    {
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", target, "Int", w, "Int", h, "Ptr")
        if !bitmap
            return
        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        ; GameChatWindow.Surface.cs PaintGoldScrollbar: exact artwork caps
        ; and the same recessed track, gold edge and parchment thumb colors.
        NativeGoldScrollFill(dc, 0, 0, w, h, 0x000000)
        if part = "Up" || part = "Down"
        {
            image := bar.Editor.ScrollTexture
            if !DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
            {
                DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 5)
                DllCall("gdiplus\GdipDrawImageRectRectI", "Ptr", graphics, "Ptr", image.Image,
                    "Int", 0, "Int", 0, "Int", w, "Int", h, "Int", 0,
                    "Int", part = "Up" ? 0 : image.Height - 27, "Int", image.Width, "Int", 27,
                    "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics), graphics := 0
            }
        }
        else if part = "Track"
        {
            edge := Max(1, Round(w * 2 / 20)), inner := Max(edge + 1, Round(w * 4 / 20))
            NativeGoldScrollFill(dc, edge, 0, w - edge, h, 0x366580)
            NativeGoldScrollFill(dc, edge + 1, 1, w - edge - 1, h - 1, 0x070A0C)
            NativeGoldScrollFill(dc, inner, 2, w - inner, h - 2, 0x192A35)
            NativeGoldScrollFill(dc, inner + 1, 3, w - inner - 1, h - 3, 0x070A0C)
            bar.Track.GetPos(&tx, &ty)
            bar.Thumb.GetPos(&mx, &my, &mw, &mh)
            left := Max(0, mx - tx), top := Max(0, my - ty)
            right := Min(w, mx - tx + mw), bottom := Min(h, my - ty + mh)
            if right > left && bottom > top
            {
                NativeGoldScrollFill(dc, left, top, right, bottom, 0x6FA6BC)
                NativeGoldScrollFill(dc, left, top, right, top + 1, 0x97CBDF)
                NativeGoldScrollFill(dc, left, top, left + 1, bottom, 0x97CBDF)
                NativeGoldScrollFill(dc, right - 1, top + 1, right, bottom, 0x284557)
                NativeGoldScrollFill(dc, left + 1, bottom - 1, right, bottom, 0x284557)
            }
        }
        DllCall("gdi32\BitBlt", "Ptr", target, "Int", 0, "Int", 0, "Int", w, "Int", h,
            "Ptr", dc, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
    }
    finally
    {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if oldBitmap && oldBitmap != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldBitmap)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        DllCall("gdi32\DeleteDC", "Ptr", dc)
    }
}

NativeListV2LayoutPlan(count, width)
{
    columns := count = 2 && width >= 800 ? 2 : 1
    rows := count = 2 && columns = 1 ? 4 : 7
    return {Columns: columns, VisibleRows: rows, Width: Floor((width - (columns - 1) * 16) / columns)}
}

NativeListV2BuildLists(editor, y, width)
{
    popup := editor.Gui, spec := editor.Spec
    parchment := spec.HasOwnProp("TrainerParchment") && spec.TrainerParchment
    plan := NativeListV2LayoutPlan(spec.Names.Length, width)
    if spec.HasOwnProp("Content")
    {
        content := spec.Content
        columns := spec.Names.Length = 2 && width >= content.ColumnThreshold ? 2 : 1
        rows := spec.Names.Length = 2 && columns = 1 ? content.NarrowRows : content.WideRows
        plan := {Columns: columns, VisibleRows: rows, Width: Floor((width - (columns - 1) * 16) / columns)}
    }
    editor.ListRows := [], editor.ListLabels := [], editor.ListHeadings := [], editor.ListFocus := [], editor.ScrollBars := []
    headingH := 24
    SetAccessibleTextFont(popup, parchment ? "s11 Bold c241408" : "s11 Bold cC5A45C", LauncherThemeFont())
    for index, caption in spec.Names
    {
        title := AddGoldPromptText(popup, "x28 y" y " w" plan.Width " BackgroundTrans +Wrap", caption, true)
        headingH := Max(headingH, MeasureAccessibleWrappedText(title, caption, plan.Width) + 6)
        editor.ListHeadings.Push(title)
    }
    ; Optional package-supplied explanatory copy uses measured wrapping.
    ; Reserve equal space for both headings so side-by-side lists align.
    editor.ListDescriptionControls := [], descriptionH := 0
    SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
    for index, caption in spec.Names
    {
        copy := spec.HasOwnProp("ListDescriptions") ? spec.ListDescriptions[index] : ""
        if copy = ""
        {
            editor.ListDescriptionControls.Push(0)
            continue
        }
        control := AddGoldPromptText(popup, "x28 y" y " w" plan.Width " BackgroundTrans +Wrap", copy)
        control.Text := NativeBalancedCopy(control, copy, Max(1, plan.Width - 8))
        descriptionH := Max(descriptionH, MeasureAccessibleWrappedText(control, control.Text, plan.Width) + 6)
        editor.ListDescriptionControls.Push(control)
    }
    descriptionSpace := descriptionH ? descriptionH + 4 : 0
    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
    for index, caption in spec.Names
    {
        rows := popup.Add("ListBox", "x28 y" y " w" plan.Width " h210 +0x0010 +0x0040 +0x0100 -0x200000 -0x100000 Background241C12 cEDE1C9", [])
        editor.ListRows.Push(rows), editor.ListLabels.Push([])
    }
    editor.RowHeight := Max(26, MeasureAccessibleSingleLineText(editor.ListRows[1], "Ag").Height + 10)
    rowH := editor.RowHeight * plan.VisibleRows + 4
    SetAccessibleTextFont(popup, "s10 Norm cC5A45C", LauncherThemeFont())
    focusCaption := spec.HasOwnProp("Content") ? spec.Content.FocusCaption : "Focused List"
    framed := editor.HasOwnProp("FramedControls") && editor.FramedControls
    focusH := 24
    for rows in editor.ListRows
    {
        focus := AddGoldPromptText(popup, "x28 y" y " w" plan.Width
            (framed ? " Background171008 +Wrap" : " BackgroundTrans +Wrap"), focusCaption, true)
        if framed
            PrepareNativeGoldCaption(focus)
        focusH := Max(focusH, MeasureAccessibleWrappedText(focus, focusCaption, plan.Width) + 6)
        editor.ListFocus.Push(focus)
    }
    blockH := headingH + 4 + descriptionSpace + rowH + 4 + focusH + 10
    for index, rows in editor.ListRows
    {
        x := 28 + Mod(index - 1, plan.Columns) * (plan.Width + 16)
        top := y + ((index - 1) // plan.Columns) * blockH
        editor.ListHeadings[index].Move(x, top, plan.Width, headingH)
        descriptionControl := editor.ListDescriptionControls[index]
        if IsObject(descriptionControl)
            descriptionControl.Move(x, top + headingH + 4, plan.Width, descriptionH)
        rowTop := top + headingH + 4 + descriptionSpace
        rows.Move(x, rowTop, plan.Width, rowH)
        editor.ScrollBars.Push(NativeListScrollCreate(editor, rows, x + plan.Width - 20, rowTop, rowH))
        editor.ListFocus[index].Move(x, rowTop + rowH + 4, plan.Width, focusH)
    }
    y += Ceil(spec.Names.Length / plan.Columns) * blockH
    editor.Rows := editor.ListRows[1]
    NativeListV2FocusLabels(editor)
    return y
}

NativeListV2SelectList(editor, index)
{
    if !editor.HasOwnProp("ListRows") || editor.Closed || editor.Busy || IsObject(editor.Child)
        || index < 1 || index > editor.ListRows.Length || (editor.DragFrom && index != editor.Index)
        return false
    if editor.Index != index
    {
        previous := editor.Rows
        editor.Index := index, editor.Rows := editor.ListRows[index], editor.RowLabels := editor.ListLabels[index]
        editor.IconPressed := 0
        NativeListV2FocusLabels(editor)
        DllCall("user32\InvalidateRect", "Ptr", previous.Hwnd, "Ptr", 0, "Int", 1)
        DllCall("user32\InvalidateRect", "Ptr", editor.Rows.Hwnd, "Ptr", 0, "Int", 1)
    }
    NativeListV2UpdateActions(editor)
    return true
}

NativeListV2SelectionAt(editor, index, *)
{
    NativeListV2SelectList(editor, index)
}

NativeListV2RefreshAll(editor)
{
    if !editor.HasOwnProp("ListRows")
        return NativeListV2RefreshRows(editor, 1)
    active := editor.Index
    for index, rows in editor.ListRows
    {
        editor.Index := index, editor.Rows := rows
        NativeListV2RefreshRows(editor, rows.Value ? rows.Value : 1)
    }
    editor.Index := active, editor.Rows := editor.ListRows[active], editor.RowLabels := editor.ListLabels[active]
    NativeListV2FocusLabels(editor)
    NativeListV2UpdateActions(editor)
}

; Use the actual owner panel's native dimensions, normalized back to
; logical units before the usual modal DPI/fit scaling is applied.
NativeListV2ParentMetrics(parent)
{
    metrics := {ButtonWidth: 196, ButtonHeight: 44, InputWidth: 312, InputHeight: 34}
    if parent.HasOwnProp("Spec")
    {
        ownerSpec := parent.Spec
        if ownerSpec.HasOwnProp("WindowWidth")
            metrics.InputWidth := Max(1, (ownerSpec.WindowWidth - 56) - ((ownerSpec.WindowWidth - 56) // 2))
        if ownerSpec.HasOwnProp("ButtonWidth") && ownerSpec.ButtonLayout != "fill"
            metrics.ButtonWidth := ownerSpec.ButtonWidth
        if ownerSpec.HasOwnProp("ButtonHeight")
            metrics.ButtonHeight := ownerSpec.ButtonHeight
    }
    scale := parent.HasOwnProp("Gui") && parent.Gui.HasOwnProp("OwnedContentScale")
        ? parent.Gui.OwnedContentScale : 1.0
    if parent.HasOwnProp("Actions") && parent.Actions.Length
    {
        parent.Actions[1].GetPos(, , &w, &h)
        metrics.ButtonWidth := Max(1, Round(w / scale)), metrics.ButtonHeight := Max(1, Round(h / scale))
    }
    if parent.HasOwnProp("Spec") && parent.HasOwnProp("Edits")
    {
        for field in parent.Spec.Fields
        {
            if field.Kind != "text" || field.HasOwnProp("ListEditorField") || !parent.Edits.Has(field.Id)
                continue
            reference := parent.Edits[field.Id]
            reference.GetPos(, , &w, &h)
            if w <= 1 || h <= 1
                continue
            if reference.HasOwnProp("NativeMacroSuffixControl")
            {
                reference.GetPos(, &editY)
                reference.NativeMacroSuffixControl.GetPos(, &suffixY, &suffixW, &suffixH)
                if editY = suffixY
                    w += suffixW, h := Max(h, suffixH)
                else
                    continue
            }
            metrics.InputWidth := Max(1, Round(w / scale)), metrics.InputHeight := Max(34, Round(h / scale))
            break
        }
    }
    return metrics
}

; Optional framed composition: native controls retain their normal command
; bindings and keyboard behavior. Only contiguous choice/actions/field
; blocks participate, leaving other package-defined compositions unchanged.
NativeListV2UseControlsFrame(spec, composition)
{
    if !spec.HasOwnProp("Content") || !spec.Content.HasOwnProp("ControlsHeading")
        || spec.Content.ControlsHeading = "" || !spec.HasOwnProp("BoundField")
        || spec.Names.Length != 2 || spec.Content.Actions.Length != 2
        return false
    order := composition.ListOrder
    Loop Max(0, order.Length - 2)
        if order[A_Index] = "choice" && order[A_Index + 1] = "actions" && order[A_Index + 2] = "field"
            return true
    return false
}

NativeListV2GoldLine(popup, x, y, width, height)
{
    if width > 0 && height > 0
        popup.Add("Text", "x" x " y" y " w" width " h" height " BackgroundC5A45C", "")
}

NativeListV2ChamferFrame(popup, x, y, width, height, gapLeft := 0, gapRight := 0)
{
    cut := 8, rim := 2, right := x + width, bottom := y + height
    if gapRight > gapLeft
    {
        NativeListV2GoldLine(popup, x + cut, y, gapLeft - x - cut, rim)
        NativeListV2GoldLine(popup, gapRight, y, right - cut - gapRight, rim)
    }
    else
        NativeListV2GoldLine(popup, x + cut, y, width - 2 * cut, rim)
    NativeListV2GoldLine(popup, x + cut, bottom - rim, width - 2 * cut, rim)
    NativeListV2GoldLine(popup, x, y + cut, rim, height - 2 * cut)
    NativeListV2GoldLine(popup, right - rim, y + cut, rim, height - 2 * cut)
    Loop 4
    {
        d := (A_Index - 1) * rim
        NativeListV2GoldLine(popup, x + cut - rim - d, y + d, rim, rim)
        NativeListV2GoldLine(popup, right - cut + d, y + d, rim, rim)
        NativeListV2GoldLine(popup, x + cut - rim - d, bottom - rim - d, rim, rim)
        NativeListV2GoldLine(popup, right - cut + d, bottom - rim - d, rim, rim)
    }
}

NativeListV2OpenControlsFrame(editor, y, width)
{
    popup := editor.Gui
    SetAccessibleTextFont(popup, "s13 Bold cC5A45C", LauncherThemeFont())
    heading := AddGoldPromptText(popup, "x28 y" y " w" width " Background171008 +Wrap", editor.Spec.Content.ControlsHeading, true)
    headingW := Min(width - 32, Max(160, MeasureAccessibleSingleLineText(heading, heading.Text).Width + 48))
    headingH := Max(36, MeasureAccessibleWrappedText(heading, heading.Text, headingW - 16) + 12)
    headingX := 28 + (width - headingW) // 2
    heading.Move(headingX + 8, y + 6, headingW - 16, headingH - 12)
    editor.ControlFrame := {X: 28, Y: y + headingH // 2, Width: width,
        HeadingX: headingX, HeadingY: y, HeadingW: headingW, HeadingH: headingH, Heading: heading}
    return y + headingH + 16
}

; Measure each caption separately, then use the full inner row. The
; dropdown keeps its expanded width for longer option captions.
NativeListV2ControlsRowPlan(width, choice, first, second)
{
    gap := 18, inner := width - 32, available := inner - 2 * gap
    choiceMin := Min(choice, 220)
    if available < choiceMin + first + second
        return 0
    choiceW := Min(Max(choiceMin, Floor(available * 0.35)), available - first - second)
    ; Divide the remaining button lane proportionally to measured captions.
    ; A shorter second caption no longer receives the largest button.
    buttonSpace := available - choiceW
    firstW := Min(Max(first, Round(buttonSpace * first / Max(1, first + second))), buttonSpace - second)
    return {X: 44, Choice: choiceW, First: firstW, Second: available - choiceW - firstW, Gap: gap}
}

NativeListV2FramedActions(editor, y, width, metrics)
{
    popup := editor.Gui, definitions := editor.Spec.Content.Actions
    nextY := AddNativeMacroListButtons(popup, editor, definitions, y, width - 32, metrics, "center")
    first := editor.Buttons[definitions[1][1]], second := editor.Buttons[definitions[2][1]]
    editor.Choice.GetPos(, &choiceY, &choiceW, &choiceH)
    first.GetPos(&firstX), second.GetPos(&secondX)
    minFirst := MeasureAccessibleSingleLineText(first, first.Text).Width + 20
    minSecond := MeasureAccessibleSingleLineText(second, second.Text).Width + 20
    plan := NativeListV2ControlsRowPlan(width, choiceW, minFirst, minSecond)
    editor.ChoiceDropWidth := choiceW
    if IsObject(plan)
    {
        height := Max(choiceH, metrics.ButtonHeight,
            MeasureAccessibleSingleLineText(first, first.Text).Height + 12,
            MeasureAccessibleSingleLineText(second, second.Text).Height + 12)
        editor.Choice.Move(plan.X, choiceY + (height - choiceH) // 2, plan.Choice)
        MoveStyledButton(first, plan.X + plan.Choice + plan.Gap, choiceY, plan.First, height)
        MoveStyledButton(second, plan.X + plan.Choice + plan.Gap + plan.First + plan.Gap, choiceY, plan.Second, height)
        editor.ControlsInline := true
        return choiceY + height + 8
    }
    ; At narrow widths the measured centered buttons may occupy two rows.
    ; Preserve the same visual frame and do not clip longer accessibility text.
    first.GetPos(, &fy, &fw, &fh), second.GetPos(, &sy, &sw, &sh)
    MoveStyledButton(first, firstX + 16, fy, fw, fh)
    MoveStyledButton(second, secondX + 16, sy, sw, sh)
    choiceW := Min(choiceW, width - 32)
    editor.Choice.Move(28 + (width - choiceW) // 2, choiceY, choiceW)
    editor.ControlsInline := false
    return nextY
}

NativeListV2ControlsDivider(editor, y, width)
{
    popup := editor.Gui, center := 28 + width // 2, diamond := 18
    SetAccessibleTextFont(popup, "s13 Norm cC5A45C", LauncherThemeFont())
    ornament := AddGoldPromptText(popup, "x" (center - diamond) " y" y " w" (2 * diamond) " Background171008", Chr(0x25C6), true)
    h := Max(24, MeasureAccessibleWrappedText(ornament, ornament.Text, 2 * diamond) + 2)
    ornament.Move(, , , h)
    NativeListV2GoldLine(popup, 58, y + h // 2, center - diamond - 58, 2)
    NativeListV2GoldLine(popup, center + diamond, y + h // 2, 28 + width - 30 - center - diamond, 2)
    return y + h + 8
}

NativeListV2CloseControlsFrame(editor, y)
{
    frame := editor.ControlFrame, popup := editor.Gui
    frame.Height := y + 8 - frame.Y
    NativeListV2ChamferFrame(popup, frame.X, frame.Y, frame.Width, frame.Height,
        frame.HeadingX, frame.HeadingX + frame.HeadingW)
    NativeListV2ChamferFrame(popup, frame.HeadingX, frame.HeadingY, frame.HeadingW, frame.HeadingH)
    return frame.Y + frame.Height + 8
}

NativeListV2CenterLowerContent(spec)
{
    return spec.HasOwnProp("Content") && spec.Content.HasOwnProp("ContentAlignment")
        && spec.Content.ContentAlignment = "center"
}

NativeListV2BoundField(editor, parent, field, y, width, metrics)
{
    popup := editor.Gui
    parchment := editor.Spec.HasOwnProp("TrainerParchment") && editor.Spec.TrainerParchment
    if !parent.HasOwnProp("Edits") || !parent.Edits.Has(field.Id)
        throw Error("List editor field is unavailable")
    ; Use the same label/font and themed edit/suffix helpers as the main
    ; panel. The label's width never determines the input's height.
    SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
    framed := editor.HasOwnProp("FramedControls") && editor.FramedControls
    origin := framed ? 44 : 28
    if framed
        width -= 32
    label := AddGoldPromptText(popup, "x" origin " y" y " w" width " BackgroundTrans +Wrap", field.Label)
    labelExtent := MeasureAccessibleSingleLineText(label, field.Label)
    labelWidth := framed ? labelExtent.Width + 12 : Max(metrics.InputWidth - 12, labelExtent.Width + 12)
    inputWidth := framed ? Min(width, metrics.InputWidth, Max(180, Round(width * 0.29))) : Min(width, metrics.InputWidth)
    gap := framed ? 24 : 12
    centered := NativeListV2CenterLowerContent(editor.Spec)
    stacked := labelWidth + gap + inputWidth > width
    if stacked && labelExtent.Width + 12 + gap + inputWidth <= width
    {
        labelWidth := labelExtent.Width + 12
        stacked := false
    }
    labelX := origin
    if stacked
    {
        label.Text := NativeBalancedCopy(label, field.Label, Max(1, width - 8))
        labelH := Max(labelExtent.Height + 6, MeasureAccessibleWrappedText(label, label.Text, width) + 6)
        if centered
            label.Opt("+Center")
        label.Move(origin, y, width, labelH)
        inputX := centered ? origin + (width - inputWidth) // 2 : origin
        inputY := y + labelH + 4
    }
    else
    {
        if centered
            labelX += (width - labelWidth - gap - inputWidth) // 2
        inputX := labelX + labelWidth + gap, inputY := y
    }
    editor.BoundEdit := AddNativeMacroPanelEdit(popup, inputY, metrics.InputHeight, false, inputWidth * 2)
    editor.BoundEdit.Move(inputX, inputY, inputWidth)
    editor.BoundEdit.Value := parent.Edits[field.Id].Value
    if field.Suffix != ""
        height := AddNativeMacroFieldSuffix(popup, editor.BoundEdit, field.Suffix)
    else
        editor.BoundEdit.GetPos(, , , &height)
    if !stacked
    {
        ; Center the single-line label against the actual input, including
        ; the suffix's measured height, without expanding either control.
        editor.BoundEdit.GetPos(, , , &editHeight)
        labelH := labelExtent.Height + 4
        label.Move(labelX, inputY + Max(0, (editHeight - labelH) // 2), labelWidth, labelH)
    }
    y := inputY + height + 8
    if field.HasOwnProp("Description") && field.Description != ""
    {
        SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
        if framed
            y := AddNativeBalancedCopy(popup, origin, y, width, field.Description, true)
        else if centered
            y := AddNativeBalancedCopy(popup, inputX, y, inputWidth, field.Description, false)
        else
            y := AddNativeBalancedCopy(popup, 28, y, stacked ? width : Min(width, inputX + inputWidth - 28), field.Description, false)
    }
    return y + 8
}

NativeListV2Content(popup, parent, spec, view, width)
{
    editor := {Version: 2, Gui: popup, Parent: parent, Spec: spec, View: view, Lists: view.Lists,
        Index: 1, Buttons: Map(), Busy: false, Closed: false, Child: 0, DragFrom: 0, DragMessage: 0,
        DragCallback: 0, ParentWasEnabled: false, ChoiceRows: [], RowLabels: [], LastChoice: 2, Choosing: false,
        Subclasses: [], DrawHandles: [], SubclassCallback: 0, ParentDrawCallback: 0,
        ParentDrawHandle: 0, IconPressed: 0, NextIds: []}
    for rows in editor.Lists
    {
        highest := 0
        for row in rows
            highest := Max(highest, row.Id)
        editor.NextIds.Push(highest + 1)
    }
    parchment := spec.HasOwnProp("TrainerParchment") && spec.TrainerParchment
    y := parchment ? 44 : 18
    composition := NativeListV2Composition(spec)
    editor.RowActions := composition.RowActions
    editor.FramedControls := NativeListV2UseControlsFrame(spec, composition)
    modern := spec.Names.Length <= 2
    sharedMetrics := modern ? NativeListV2ParentMetrics(parent) : 0
    lowerWidth := modern ? Min(width, sharedMetrics.ButtonWidth * 2 + 18) : width
    for block in composition.ListOrder
    {
        switch block
        {
            case "title":
                SetAccessibleTextFont(popup, parchment ? "s17 Bold c241408" : "s17 Bold cC5A45C", LauncherThemeFont())
                y += 34 + AddGoldPromptCopy(popup, 28, y, width, 34, spec.Title, true) + 6
            case "overview":
                SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
                help := modern ? (spec.Names.Length = 2 ? "Drag actions to reorder them or move them between lists." : "Drag actions to reorder them.")
                    : "Drag to reorder. Edit or remove individual rows; Apply stages the changes."
                if modern && spec.HasOwnProp("Description") && spec.Description != ""
                    y := AddNativeBalancedCopy(popup, 28, y, width, spec.Description, editor.FramedControls)
                        + (editor.FramedControls ? 14 : 6)
                else if !spec.HasOwnProp("Content")
                    y := AddNativeBalancedCopy(popup, 28, y, width, help) + 6
            case "shortcuts":
                SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
                if modern && spec.HasOwnProp("ShortcutDescription") && spec.ShortcutDescription != ""
                {
                    y := AddNativeBalancedCopy(popup, 28, y, width, spec.ShortcutDescription, editor.FramedControls)
                    if spec.HasOwnProp("ShortcutDescription2") && spec.ShortcutDescription2 != ""
                        y := AddNativeBalancedCopy(popup, 28, y, width, spec.ShortcutDescription2, editor.FramedControls)
                    y += 6
                }
            case "lists":
                if modern
                    y := NativeListV2BuildLists(editor, y, width)
                else
                {
                    SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
                    editor.Mode := popup.Add("DropDownList", "x28 y" y " w" width " Choose1 BackgroundE0C99D c382314", spec.Names)
                    editor.Mode.GetPos(, , , &height)
                    y += height + 10
                    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                    editor.Rows := popup.Add("ListBox", "x28 y" y " w" width " h210 +0x0010 +0x0040 +0x0100 +0x100000 Background241C12 cEDE1C9", [])
                    editor.RowHeight := Max(26, MeasureAccessibleSingleLineText(editor.Rows, "Ag").Height + 10)
                    height := editor.RowHeight * 7 + 4
                    editor.Rows.Move(, , , height)
                    y += height + 8
                    y := AddNativeMacroListButtons(popup, editor, [["up", "Move up"], ["down", "Move down"]], y, width)
                }
            case "choice":
                if editor.FramedControls
                    y := NativeListV2OpenControlsFrame(editor, y, width)
                ; Size action controls from their owning native panel, not a fixed
                ; percentage of the wider list window. The interval row measures its
                ; own label and field separately. Legacy list layouts are unchanged.
                labels := []
                for group in view.Groups
                {
                    editor.ChoiceRows.Push({Header: true, Caption: group.Caption}), labels.Push(group.Caption)
                    for choice in group.Choices
                    {
                        editor.ChoiceRows.Push({Header: false, Caption: choice.Caption, Choice: choice})
                        labels.Push(choice.Caption)
                    }
                }
                SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
                editor.Choice := popup.Add("DropDownList", "x28 y" y " w" lowerWidth " r10 Choose2 +0x0010 +0x0200 BackgroundE0C99D c382314", labels)
                if modern
                {
                    choiceWidth := Min(width, Max(sharedMetrics.InputWidth, sharedMetrics.ButtonWidth))
                    for caption in labels
                        choiceWidth := Max(choiceWidth, Min(width, MeasureAccessibleSingleLineText(editor.Choice, caption).Width + 48))
                    choiceX := NativeListV2CenterLowerContent(spec) ? 28 + (width - choiceWidth) // 2 : 28
                    editor.Choice.Move(choiceX, , choiceWidth)
                }
                editor.ChoiceHeight := Max(modern ? sharedMetrics.InputHeight - 4 : 23,
                    MeasureAccessibleSingleLineText(editor.Choice, "Ag").Height + 8)
                NativeListV2SetItemHeights(editor)
                editor.Choice.GetPos(, , , &height)
                y += Max(height, editor.ChoiceHeight + 4) + 8
            case "actions":
                definitions := modern ? [["add", "Add"], ["duplicate", "Duplicate"]]
                    : [["add", "Add"], ["replace", "Replace"], ["duplicate", "Duplicate"]]
                if editor.FramedControls
                    y := NativeListV2FramedActions(editor, y, width, sharedMetrics)
                else if spec.HasOwnProp("Content")
                    y := AddNativeMacroListButtons(popup, editor, spec.Content.Actions, y, width, sharedMetrics, spec.Content.ActionAlignment)
                else
                    y := AddNativeMacroListButtons(popup, editor, definitions, y, modern ? width : lowerWidth, sharedMetrics)
                if !modern
                    y := AddNativeMacroListButtons(popup, editor, [["edit", "Edit selected"], ["remove", "Remove selected"]], y, width)
            case "field":
                if editor.FramedControls
                {
                    y := NativeListV2ControlsDivider(editor, y + 4, width)
                    y := NativeListV2BoundField(editor, parent, spec.BoundField, y, width, sharedMetrics)
                    y := NativeListV2CloseControlsFrame(editor, y)
                }
                else if modern && spec.HasOwnProp("BoundField")
                    y := NativeListV2BoundField(editor, parent, spec.BoundField, y + 6, width, sharedMetrics)
                else if spec.HasOwnProp("BoundField")
                {
                    field := spec.BoundField
                    if !parent.HasOwnProp("Edits") || !parent.Edits.Has(field.Id)
                        throw Error("List editor field is unavailable")
                    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                    labelWidth := lowerWidth // 2 - 12
                    label := AddGoldPromptText(popup, "x28 y" (y + 4) " w" labelWidth " BackgroundTrans +Wrap", field.Label)
                    if modern
                        label.Text := NativeBalancedCopy(label, field.Label, Max(1, labelWidth - 8))
                    labelH := MeasureAccessibleWrappedText(label, label.Text, labelWidth) + 8
                    label.Move(, , , labelH)
                    editor.BoundEdit := AddNativeMacroPanelEdit(popup, y, Max(34, labelH + 4), false, lowerWidth)
                    editor.BoundEdit.Value := parent.Edits[field.Id].Value
                    if field.Suffix != ""
                        height := AddNativeMacroFieldSuffix(popup, editor.BoundEdit, field.Suffix)
                    else
                        editor.BoundEdit.GetPos(, , , &height)
                    y += height + 6
                    if field.HasOwnProp("Description") && field.Description != ""
                    {
                        SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                        y := AddNativeBalancedCopy(popup, 28, y, lowerWidth, field.Description, !modern)
                    }
                    y += 8
                }
            case "feedback":
                SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                if modern
                    lowerWidth := width
                editor.Feedback := AddGoldPromptText(popup, "x28 y" y " w" lowerWidth " Background171008 +Wrap", "", !modern)
                PrepareNativeGoldCaption(editor.Feedback)
                height := MeasureAccessibleSingleLineText(editor.Feedback, "Ag").Height * (editor.FramedControls ? 1 : 2)
                feedbackKeys := spec.HasOwnProp("Composition") ? ["ListHint", "ListDataLimit", "BoundInvalid", "Applying", "SendFailed", "Waiting", "Pending"] : ["ListHint"]
                for key in feedbackKeys
                    height := Max(height, MeasureAccessibleWrappedText(editor.Feedback, composition.Copy[key], lowerWidth))
                height += 6
                editor.Feedback.Move(, , , height), y += height + 6
            case "footer":
                if editor.FramedControls
                {
                    footerMetrics := {ButtonWidth: Max(sharedMetrics.ButtonWidth, Round(width * 0.25)),
                        ButtonHeight: sharedMetrics.ButtonHeight}
                    y := AddNativeMacroListButtons(popup, editor, spec.Content.Footer, y, lowerWidth, footerMetrics, spec.Content.FooterAlignment)
                }
                else if spec.HasOwnProp("Content")
                    y := AddNativeMacroListButtons(popup, editor, spec.Content.Footer, y, lowerWidth, sharedMetrics, spec.Content.FooterAlignment)
                else
                    y := AddNativeMacroListButtons(popup, editor, [["apply", "Apply"], ["cancel", "Cancel"]], y, lowerWidth, sharedMetrics, "center")
        }
    }
    editor.Height := y + (parchment ? 42 : 16)
    if modern
    {
        for index, rows in editor.ListRows
            rows.OnEvent("Change", NativeListV2SelectionAt.Bind(editor, index))
    }
    else
    {
        editor.Mode.OnEvent("Change", NativeMacroListSwitch.Bind(editor))
        editor.Rows.OnEvent("Change", NativeMacroListV2Selection.Bind(editor))
    }
    editor.Choice.OnEvent("Change", NativeListV2ChoiceChanged.Bind(editor))
    NativeListV2RefreshAll(editor)
    return editor
}

NativeMacroListV2Selection(editor, *)
{
    NativeListV2UpdateActions(editor)
}

NativeListV2RefreshRows(editor, selected := 0)
{
    if editor.Closed
        return
    labels := [], items := editor.Lists[editor.Index]
    for index, row in items
    {
        caption := Format("{:02}", index) "    " ListV2RowCaption(row, editor.View)
        if editor.View.Types[row.Kind].Editor = "order" && row.Value != "" && !IsObject(ListV2OrderTokens(row, editor.View))
            caption .= " (Review order)"
        labels.Push(caption)
    }
    top := DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Ptr")
    editor.RowLabels := labels
    if editor.HasOwnProp("ListLabels")
        editor.ListLabels[editor.Index] := labels
    editor.Rows.Delete()
    if labels.Length
    {
        editor.Rows.Add(labels)
        DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x0197, "Ptr", Max(0, Min(top, labels.Length - 1)), "Ptr", 0)
        if selected
            editor.Rows.Choose(Min(selected, labels.Length))
    }
    if editor.HasOwnProp("ScrollBars")
        NativeListScrollSync(editor.ScrollBars[editor.Index])
    DllCall("user32\InvalidateRect", "Ptr", editor.Rows.Hwnd, "Ptr", 0, "Int", 1)
    NativeListV2UpdateActions(editor)
}

NativeListV2UpdateActions(editor)
{
    if editor.Closed || !DllCall("IsWindow", "Ptr", editor.Gui.Hwnd)
        return
    items := editor.Lists[editor.Index], index := editor.Rows.Value
    valid := index >= 1 && index <= items.Length, ready := !editor.Busy && !IsObject(editor.Child)
    if editor.HasOwnProp("ListRows")
    {
        for rows in editor.ListRows
            rows.Enabled := ready
        if editor.HasOwnProp("ScrollBars")
            for bar in editor.ScrollBars
                for part in ["Up", "Track", "Thumb", "Down"]
                    bar.%part%.Enabled := ready
    }
    else
        editor.Mode.Enabled := ready, editor.Rows.Enabled := ready
    editor.Choice.Enabled := ready
    if editor.HasOwnProp("BoundEdit")
        editor.BoundEdit.Enabled := ready
    for action, button in editor.Buttons
    {
        allowed := ready
        switch action
        {
            case "add": allowed := allowed && items.Length < 100 && editor.NextIds[editor.Index] <= 999999999 && NativeListV2IsChoice(editor, editor.Choice.Value)
            case "duplicate": allowed := allowed && valid && items.Length < 100 && editor.NextIds[editor.Index] <= 999999999
            case "replace": allowed := allowed && valid && NativeListV2IsChoice(editor, editor.Choice.Value)
            case "edit", "remove": allowed := allowed && valid
            case "up": allowed := allowed && valid && index > 1
            case "down": allowed := allowed && valid && index < items.Length
            case "cancel": allowed := true
        }
        button.Enabled := !!allowed
    }
    if editor.Spec.HasOwnProp("Content")
        editor.Buttons["cancel"].Text := editor.Busy ? editor.Spec.Content.BusyCloseCaption : editor.Spec.Content.CancelCaption
    else
        editor.Buttons["cancel"].Text := editor.Busy ? "Close" : "Cancel"
}

NativeListV2CommitRow(editor, mode, index, row)
{
    if editor.Closed || editor.Busy
        return false
    items := editor.Lists[editor.Index], candidate := items.Clone()
    if (mode = "add" && (index < 1 || index > items.Length + 1))
        || (mode != "add" && (index < 1 || index > items.Length || items[index].Id != row.Id))
        return false
    if mode = "add"
        candidate.InsertAt(index, row)
    else
        candidate[index] := row
    try ListV2RowText(candidate)
    catch
    {
        SetNativeGoldCaption(editor.Feedback, NativeListV2ContentCopy(editor, "ListDataLimit", "The list exceeds its data limit. Shorten a property or remove an event."))
        return false
    }
    editor.Lists[editor.Index] := candidate
    if mode = "add"
        editor.NextIds[editor.Index] += 1
    NativeListV2RefreshRows(editor, index)
    return true
}

NativeListV2Action(editor, action, *)
{
    if editor.Closed
        return
    if action = "cancel"
    {
        CloseNativeMacroListEditor(editor.Parent)
        return
    }
    if editor.Busy || IsObject(editor.Child)
        return
    if editor.Buttons.Has(action)
    {
        if !editor.Buttons[action].Enabled
            return
    }
    else if !editor.HasOwnProp("ListRows") || (action != "edit" && action != "remove" && action != "up" && action != "down")
        return
    if action = "apply"
    {
        if editor.HasOwnProp("LocalApply")
            editor.LocalApply.Call(editor)
        else
            SendNativeMacroPanelCommand("list-save-v2", "", "", editor.Lists)
        return
    }
    items := editor.Lists[editor.Index], selected := editor.Rows.Value
    SetNativeGoldCaption(editor.Feedback, "")
    if action = "add" || action = "replace"
    {
        if !NativeListV2IsChoice(editor, editor.Choice.Value)
            return
        choice := editor.ChoiceRows[editor.Choice.Value].Choice
        index := action = "add" ? (selected ? selected + 1 : items.Length + 1) : selected
        id := action = "add" ? editor.NextIds[editor.Index] : items[selected].Id
        row := {Id: id, Kind: choice.Kind, Name: "", Value: choice.Value}
        type := editor.View.Types[row.Kind]
        defaults := editor.Spec.HasOwnProp("ChoiceDefaults") && editor.Spec.ChoiceDefaults
        if type.Editor != "none" && (!defaults || (type.Editor = "text" && row.Value == ""))
            OpenNativeListV2Property(editor, action, index, row, defaults)
        else
            NativeListV2CommitRow(editor, action, index, row)
        return
    }
    if selected < 1 || selected > items.Length
        return
    switch action
    {
        case "edit":
            source := items[selected]
            OpenNativeListV2Property(editor, "replace", selected, ListV2CloneRows([source])[1])
            return
        case "remove": items.RemoveAt(selected)
        case "duplicate":
            source := items[selected]
            copy := ListV2CloneRows([source])[1]
            copy.Id := editor.NextIds[editor.Index]
            NativeListV2CommitRow(editor, "add", selected + 1, copy)
            return
        case "up", "down":
            target := selected + (action = "up" ? -1 : 1)
            if NativeMacroListMove(items, selected, target)
                selected := target
    }
    NativeListV2RefreshRows(editor, selected)
}

OpenNativeListV2Editor(panel)
{
    spec := panel.HasOwnProp("Spec") ? panel.Spec.ListEditor : panel.Link.PanelSpec.ListEditor
    composition := NativeListV2Composition(spec)
    view := ReadNativeListV2View(panel.Link, spec)
    if !IsObject(view)
    {
        UpdateNativeMacroPanelFeedback(panel, composition.Copy["ListNotReady"])
        return
    }
    popup := 0
    try
    {
        narrowWidth := spec.HasOwnProp("Content") ? spec.Content.NarrowWidth : 660
        wideWidth := spec.HasOwnProp("Content") ? spec.Content.WideWidth : 1000
        width := spec.Names.Length = 2 ? wideWidth : narrowWidth
        popup := CreateGoldNativePrompt(panel.Gui, "tes3np - " spec.Title, width, 620)
        ; Use the narrower stacked presentation if two columns would require
        ; shrinking the user's requested interface scale.
        if width > narrowWidth && GetOwnedMenuFitScale(popup.NativePromptBackdrop, width, 620) < GetOwnedMenuScale() - 0.001
        {
            CloseGoldNativePrompt(popup)
            width := narrowWidth
            popup := CreateGoldNativePrompt(panel.Gui, "tes3np - " spec.Title, width, 620)
        }
        editor := NativeListV2Content(popup, panel, spec, view, width - 56), panel.ListEditor := editor
        if !AttachNativeMacroListDrag(editor) || !NativeListV2AttachControls(editor)
            throw Error("Could not initialize native list controls.")
        popup.NativePromptHeight := editor.Height
        popup.NativePromptBackground.Move(, , , editor.Height - 4)
        popup.OnEvent("Escape", CloseNativeMacroListEditor.Bind(panel))
        popup.OnEvent("Close", CloseNativeMacroListEditor.Bind(panel))
        editor.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", panel.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", panel.Gui.Hwnd, "Int", 0)
        ; Finish the row geometry and contents before revealing the popup.
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(popup.NativePromptBackdrop,
            popup.NativePromptWidth, popup.NativePromptHeight))
        ScaleOwnedMenuContent(popup, scale)
        NativeListV2SetItemHeights(editor)
        NativeListV2RefreshAll(editor)
        ShowGoldNativePrompt(popup, scale)
    }
    catch
    {
        if IsObject(panel.ListEditor)
            CloseNativeMacroListEditor(panel)
        else if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        UpdateNativeMacroPanelFeedback(panel, composition.Copy["ListOpenFailed"])
    }
}

CloseNativeListV2Editor(editor)
{
    if editor.Closed
        return
    editor.Closed := true
    if IsObject(editor.Child)
        CloseNativeListV2Property(editor.Child)
    try NativeListV2DetachControls(editor)
    try DetachNativeMacroListDrag(editor)
    ; Keep the settings owner eligible for activation during popup destruction.
    if editor.ParentWasEnabled && DllCall("IsWindow", "Ptr", editor.Parent.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", editor.Parent.Gui.Hwnd, "Int", 1)
    try CloseGoldNativePrompt(editor.Gui)
    try NativeListV2ReleaseCallback(editor)
}

; Per-instance properties are local to the nested draft. The host edits text
; or a bounded ordered multiset; semantic validation remains extension-owned.
OpenNativeListV2Property(editor, mode, index, row, requiredValueOnly := false)
{
    type := editor.View.Types[row.Kind], popup := 0, width := 504
    content := editor.Spec.HasOwnProp("PropertyContent") ? editor.Spec.PropertyContent : NativeListV2DefaultPropertyContent()
    copy := content.Copy, composition := NativeListV2Composition(editor.Spec)
    try
    {
        popup := CreateGoldNativePrompt(editor.Gui, "tes3np - " copy["Title"], 560, 400)
        child := {Version: 2, IsChild: true, Gui: popup, Editor: editor, Mode: mode, Index: index, Row: row,
            Type: type, Content: content, Closed: false, Buttons: Map(), Route: 0, Steps: [], UseDefault: row.Value = "", Stale: false,
            ParentWasEnabled: false, DragFrom: 0, DragMessage: 0, DragCallback: 0,
            Detail: 0, RouteHandle: 0, DraftName: row.Name, DraftValue: row.Value,
            RequiredValueOnly: requiredValueOnly,
            Numeric: ListV2NumericValues(ListV2NumericRow(row), type.NumericFields)}
        editor.Child := child
        y := 18
        for block in composition.PropertyOrder
        {
            switch block
            {
                case "title":
                    SetAccessibleTextFont(popup, "s17 Bold cC5A45C", LauncherThemeFont())
                    y += 34 + AddGoldPromptCopy(popup, 28, y, width, 34, copy["Title"], true) + 6
                case "summary":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    y += 22 + AddGoldPromptCopy(popup, 28, y, width, 22, ListV2RowCaption(row, editor.View, false), true) + 8
                case "help":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["Help"])
                case "properties":
                    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                    propertyCount := requiredValueOnly ? 1 : 1 + (type.Editor = "text" ? 1 : 0) + type.NumericFields.Length
                    child.Properties := popup.Add("ListBox", "x28 y" y " w" width " r" propertyCount " +0x100000 Background241C12 cEDE1C9", [])
                    child.Properties.GetPos(, , , &height), y += height + 6
                    child.Properties.OnEvent("DoubleClick", (*) => NativeListV2PropertyAction(child, "edit-property"))
                case "property-actions":
                    y := AddNativeMacroListButtons(popup, child, NativeListV2PropertyButtons(content, ["edit-property"]), y, width)
                    NativeListV2PropertyRefresh(child, 1)
                case "route":
                    if type.Editor = "order"
                    {
                        SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                        y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, type.Label)
                        if editor.View.Routes.Has(row.Kind)
                        {
                            child.Route := editor.View.Routes[row.Kind], tokens := ListV2OrderTokens(row, editor.View)
                            child.Stale := !IsObject(tokens), child.Steps := child.Stale ? [] : tokens
                            SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                            if child.Route.Timing.Count
                            {
                                SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                                y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["RouteHelp"])
                                SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                            }
                            child.Rows := popup.Add("ListBox", "x28 y" y " w" width " r5 +0x100000 Background241C12 cEDE1C9", [])
                            child.Rows.GetPos(, , , &height), y += height + 6
                            buttons := NativeListV2PropertyButtons(content, content.RouteOrder, !!child.Route.Timing.Count)
                            y := AddNativeMacroListButtons(popup, child, buttons, y, width)
                            child.Rows.OnEvent("Change", NativeListV2RouteSelection.Bind(child))
                            if !NativeListV2AttachRouteDrag(child)
                                throw Error("Could not initialize ordered property drag list.")
                        }
                        else
                        {
                            child.Stale := row.Value != ""
                            y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["DefaultOnly"])
                        }
                        if IsObject(child.Route) && child.Route.AllowSubset
                            y := AddNativeMacroListButtons(popup, child, NativeListV2PropertyButtons(content, ["route-remove"]), y, width)
                        resetKey := IsObject(child.Route) && child.Route.Timing.Count ? "reset-timed" : "reset-route"
                        y := AddNativeMacroListButtons(popup, child, NativeListV2PropertyButtons(content, [resetKey]), y, width)
                    }
                case "feedback":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    child.Feedback := AddGoldPromptText(popup, "x28 y" y " w" width " Background171008 +Wrap", "", true)
                    PrepareNativeGoldCaption(child.Feedback)
                    height := MeasureAccessibleSingleLineText(child.Feedback, "Ag").Height * 2
                    for key in ["Stale", "Required", "RestoreFirst", "InvalidOrder", "InvalidText", "DataLimit"]
                        height := Max(height, MeasureAccessibleWrappedText(child.Feedback, copy[key], width))
                    height += 6
                    child.Feedback.Move(, , , height), y += height + 6
                case "footer":
                    y := AddNativeMacroListButtons(popup, child, NativeListV2PropertyButtons(content, content.FooterOrder), y, width)
            }
        }
        if child.Stale
            SetNativeGoldCaption(child.Feedback, copy["Stale"])
        if child.HasOwnProp("Rows")
            NativeListV2RouteRefresh(child, 1)
        popup.NativePromptHeight := y + 16
        popup.NativePromptBackground.Move(, , , popup.NativePromptHeight - 4)
        popup.OnEvent("Close", CloseNativeListV2Property.Bind(child))
        popup.OnEvent("Escape", CloseNativeListV2Property.Bind(child))
        child.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", editor.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", editor.Gui.Hwnd, "Int", 0)
        ShowGoldNativePrompt(popup)
        if requiredValueOnly
            NativeListV2OpenPropertyAt(child, 1)
    }
    catch
    {
        if IsObject(editor.Child)
            CloseNativeListV2Property(editor.Child)
        else if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        SetNativeGoldCaption(editor.Feedback, copy["OpenFailed"])
    }
}

CloseNativeListV2Property(child, *)
{
    if child.Closed
        return
    child.Closed := true, editor := child.Editor, editor.Child := 0
    if IsObject(child.Detail)
        CloseNativeListV2Detail(child.Detail)
    NativeListV2DetachRouteDoubleClick(child)
    if child.DragMessage && IsObject(child.DragCallback)
        OnMessage(child.DragMessage, child.DragCallback, 0)
    if child.ParentWasEnabled && !editor.Closed && DllCall("IsWindow", "Ptr", editor.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", editor.Gui.Hwnd, "Int", 1)
    try CloseGoldNativePrompt(child.Gui)
    if !editor.Closed
        NativeListV2UpdateActions(editor)
}

NativeListV2PropertyAction(child, action, *)
{
    if child.Closed || IsObject(child.Detail)
        return
    switch action
    {
        case "cancel": CloseNativeListV2Property(child)
        case "edit-property": NativeListV2OpenPropertyAt(child, child.Properties.Value)
        case "edit-step":
            index := child.Rows.Value
            if index >= 1 && index <= child.Steps.Length
                NativeListV2EditRouteAt(child, index, child.Steps[index])
        case "reset-route":
            child.Steps := IsObject(child.Route) ? child.Route.Steps.Clone() : []
            child.Stale := false, child.UseDefault := true, SetNativeGoldCaption(child.Feedback, "")
            if child.HasOwnProp("Rows")
                NativeListV2RouteRefresh(child, 1)
        case "route-remove":
            if child.HasOwnProp("Rows") && IsObject(child.Route) && child.Route.AllowSubset && !child.Stale
            {
                index := child.Rows.Value
                if child.Steps.Length > 1 && index >= 1 && index <= child.Steps.Length
                {
                    child.Steps.RemoveAt(index)
                    child.UseDefault := false
                    NativeListV2RouteRefresh(child, Min(index, child.Steps.Length))
                }
            }
        case "route-up", "route-down":
            index := child.Rows.Value, target := index + (action = "route-up" ? -1 : 1)
            if !child.Stale && NativeMacroListMove(child.Steps, index, target)
            {
                child.UseDefault := false
                NativeListV2RouteRefresh(child, target)
            }
        case "ok":
            name := child.DraftName, value := child.DraftValue
            if child.RequiredValueOnly && value == ""
            {
                SetNativeGoldCaption(child.Feedback, child.Content.Copy["Required"])
                return
            }
            if child.Type.Editor = "order"
            {
                if child.Stale
                {
                    SetNativeGoldCaption(child.Feedback, child.Content.Copy["RestoreFirst"])
                    return
                }
                try value := child.UseDefault ? "" : ListV2OrderValue(child.Steps, child.Route)
                catch
                {
                    SetNativeGoldCaption(child.Feedback, child.Content.Copy["InvalidOrder"])
                    return
                }
            }
            if !ListV2Text(name, 64) || !ListV2Text(value, child.Type.MaxLength)
            {
                SetNativeGoldCaption(child.Feedback, child.Content.Copy["InvalidText"])
                return
            }
            numeric := ""
            for field in child.Type.NumericFields
            {
                if child.Numeric.Has(field.Id)
                    numeric .= (numeric = "" ? "" : ";") field.Id "=" child.Numeric[field.Id]
            }
            row := {Id: child.Row.Id, Kind: child.Row.Kind, Name: name, Value: value, Numeric: numeric}
            if !NativeListV2CommitRow(child.Editor, child.Mode, child.Index, row)
            {
                SetNativeGoldCaption(child.Feedback, child.Content.Copy["DataLimit"])
                return
            }
            CloseNativeListV2Property(child)
    }
}

NativeListV2RouteRefresh(child, selected := 0)
{
    labels := []
    extent := 0
    for index, entry in child.Steps
    {
        step := ListV2StepParts(entry), caption := Format("{:02}", index) "    "
        if child.Route.Timing.Count
        {
            timing := NativeListV2RouteTiming(child, index)
            caption .= ListV2SecondsText(timing.Effective) " s" (step.Delay = "" ? "" : "*") "  |  "
        }
        caption .= child.Route.ByToken[step.Token]
        labels.Push(caption)
        extent := Max(extent, MeasureAccessibleSingleLineText(child.Rows, caption).Width)
    }
    DllCall("SendMessageW", "Ptr", child.Rows.Hwnd, "UInt", 0x0194, "Ptr", extent + 16, "Ptr", 0)
    child.Rows.Delete()
    if labels.Length
    {
        child.Rows.Add(labels)
        if selected
            child.Rows.Choose(Min(selected, labels.Length))
    }
    NativeListV2RouteSelection(child)
}

NativeListV2RouteSelection(child, *)
{
    if child.Closed
        return
    index := child.Rows.Value
    child.Buttons["route-up"].Enabled := !child.Stale && index > 1
    child.Buttons["route-down"].Enabled := !child.Stale && index >= 1 && index < child.Steps.Length
    if child.Buttons.Has("edit-step")
        child.Buttons["edit-step"].Enabled := !child.Stale && index >= 1 && index <= child.Steps.Length
    if child.Buttons.Has("route-remove")
        child.Buttons["route-remove"].Enabled := !child.Stale && child.Steps.Length > 1
            && index >= 1 && index <= child.Steps.Length
}

NativeListV2AttachRouteDrag(child)
{
    if !DllCall("comctl32\MakeDragList", "Ptr", child.Rows.Hwnd, "Int")
        return false
    child.DragMessage := DllCall("user32\RegisterWindowMessageW", "WStr", "commctrl_DragListMsg", "UInt")
    if !child.DragMessage
        return false
    child.DragCallback := NativeListV2RouteDrag.Bind(child)
    OnMessage(child.DragMessage, child.DragCallback, 1)
    if child.Route.Timing.Count
    {
        handle := child.Rows.Hwnd, editor := child.Editor
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", handle, "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "UPtr", 0, "Int")
            return false
        child.RouteHandle := handle
        NativeListV2SubclassRegistry()[handle] := {Editor: editor, Child: child, Role: "route-rows"}
        editor.Subclasses.Push(handle)
    }
    return true
}

NativeListV2RouteDrag(child, wParam, lParam, msg, hwnd)
{
    if child.Closed || child.Stale || IsObject(child.Detail) || !lParam || hwnd != child.Gui.Hwnd || NumGet(lParam, A_PtrSize, "Ptr") != child.Rows.Hwnd
        return
    notification := NumGet(lParam, 0, "UInt"), point := NumGet(lParam, A_PtrSize * 2, "Int64")
    index := DllCall("comctl32\LBItemFromPt", "Ptr", child.Rows.Hwnd, "Int64", point, "Int", notification = 1158, "Int") + 1
    switch notification
    {
        case 1157:
            child.DragFrom := index >= 1 && index <= child.Steps.Length ? index : 0
            return child.DragFrom ? 1 : 0
        case 1158:
            if child.DragFrom && index >= 1 && index <= child.Steps.Length
            {
                child.Rows.Choose(index)
                return 3
            }
            return 1
        case 1159:
            from := child.DragFrom, child.DragFrom := 0
            if NativeMacroListMove(child.Steps, from, index)
            {
                child.UseDefault := false
                NativeListV2RouteRefresh(child, index)
            }
            else if from
                child.Rows.Choose(from)
            NativeListV2RouteSelection(child)
            return 0
        case 1160:
            if child.DragFrom
                child.Rows.Choose(child.DragFrom)
            child.DragFrom := 0
            NativeListV2RouteSelection(child)
            return 0
    }
}

; Compact property list: edits are local until Apply event, then Apply, then
; the extension's ordinary Save Settings. A nested dialog never sends input.
NativeListV2PropertyRefresh(child, selected := 1)
{
    entries := [], labels := []
    if !child.RequiredValueOnly
        entries.Push({Kind: "name", Label: child.Content.Copy["NameLabel"], Value: child.DraftName,
            Default: child.Content.Copy["NameDefault"], Limit: 64})
    if child.Type.Editor = "text"
        entries.Push({Kind: "value", Label: child.Type.Label, Value: child.DraftValue, Limit: child.Type.MaxLength})
    if !child.RequiredValueOnly
        for field in child.Type.NumericFields
            entries.Push({Kind: "numeric", Label: field.Label, Field: field,
                Value: child.Numeric.Has(field.Id) ? String(child.Numeric[field.Id]) : "", Default: String(field.Default), Limit: 7,
                Seconds: RegExMatch(field.Label, " \(ms\)$") != 0})
    extent := 0
    for entry in entries
    {
        effective := entry.Value == "" && entry.HasOwnProp("Default") ? entry.Default : entry.Value
        caption := ListV2PropertyLabel(entry) ": " ListV2PropertyDisplay(entry, effective)
            . (entry.Value == "" && entry.HasOwnProp("Default") ? " " child.Content.Copy["DefaultSuffix"] : "")
        labels.Push(caption)
        extent := Max(extent, MeasureAccessibleSingleLineText(child.Properties, caption).Width)
    }
    child.PropertyEntries := entries
    child.Properties.Delete()
    child.Properties.Add(labels)
    child.Properties.Choose(Min(Max(selected, 1), labels.Length))
    DllCall("SendMessageW", "Ptr", child.Properties.Hwnd, "UInt", 0x0194, "Ptr", extent + 16, "Ptr", 0)
}

NativeListV2RouteTiming(child, index)
{
    seen := Map()
    for position, entry in child.Steps
    {
        step := ListV2StepParts(entry), timing := child.Route.Timing[step.Token]
        id := timing.Fallback
        if timing.First != "" && !seen.Has(timing.First)
        {
            id := timing.First
            seen[id] := true
        }
        if position = index
        {
            field := ListV2RouteField(child.Type, id)
            inherited := child.Numeric.Has(id) ? child.Numeric[id] : field.Default
            return {Default: inherited, Effective: step.Delay = "" ? inherited : step.Delay + 0, Step: step}
        }
    }
    throw Error("Unknown route step.")
}

NativeListV2OpenPropertyAt(child, index)
{
    if child.Closed || IsObject(child.Detail) || index < 1 || index > child.PropertyEntries.Length
        return
    NativeListV2OpenDetail(child, child.PropertyEntries[index], index)
}

NativeListV2EditRouteAt(child, index, expected)
{
    if child.Closed || child.Stale || IsObject(child.Detail) || index < 1 || index > child.Steps.Length
        || child.Steps[index] != expected || !child.Route.Timing.Count
        return
    child.Rows.Choose(index)
    timing := NativeListV2RouteTiming(child, index)
    entry := {Kind: "step", Label: NativeListV2ContentCopy(child.Editor, "StepLabel", "Delay after step (ms)"), Value: timing.Step.Delay,
        Default: String(timing.Default), Limit: 7, Seconds: true, StepCaption: child.Route.ByToken[timing.Step.Token], Expected: expected}
    NativeListV2OpenDetail(child, entry, index)
}

NativeListV2OpenDetail(child, entry, index)
{
    if child.Closed || IsObject(child.Detail)
        return
    popup := 0, width := 444
    composition := NativeListV2Composition(child.Editor.Spec), copy := composition.Copy
    timing := entry.Kind = "numeric" || entry.Kind = "step"
    try
    {
        popup := CreateGoldNativePrompt(child.Gui, "tes3np - " copy["DetailTitle"], 500, 260)
        detail := {Version: 2, IsDetail: true, Gui: popup, Parent: child, Entry: entry, Index: index,
            Closed: false, ParentWasEnabled: false, Buttons: Map(), RestoreDefault: false}
        child.Detail := detail
        y := 18
        for block in composition.DetailOrder
        {
            switch block
            {
                case "title":
                    SetAccessibleTextFont(popup, "s17 Bold cC5A45C", LauncherThemeFont())
                    y += 34 + AddGoldPromptCopy(popup, 28, y, width, 34, copy["DetailTitle"], true) + 6
                case "context":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    if entry.HasOwnProp("StepCaption")
                        y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, entry.StepCaption, true) + 4
                case "label":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, ListV2PropertyLabel(entry))
                case "default":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    if timing
                        y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["DefaultPrefix"] " " ListV2PropertyDisplay(entry, entry.Default))
                case "input":
                    initial := ListV2PropertyDisplay(entry, timing && entry.Value == "" ? entry.Default : entry.Value)
                    SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
                    detail.Edit := popup.Add("Edit", "x28 y" y " w" width " Limit" ListV2PropertyLimit(entry) " BackgroundE0C99D c382314", initial)
                    detail.Edit.GetPos(, , , &height), y += height + 6
                case "restore":
                    if entry.HasOwnProp("Default")
                        y := AddNativeMacroListButtons(popup, detail, NativeListV2DetailButtons(composition, ["default"], timing), y, width)
                case "feedback":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    detail.Feedback := AddGoldPromptText(popup, "x28 y" y " w" width " Background171008 +Wrap", "", true)
                    PrepareNativeGoldCaption(detail.Feedback)
                    height := NativeMacroStatusHeight(detail.Feedback, copy["DetailRange"])
                    if child.Editor.Spec.HasOwnProp("Composition")
                        height := Max(height, NativeMacroStatusHeight(detail.Feedback, copy["DetailInvalid"]))
                    detail.Feedback.Move(, , , height), y += height + 6
                case "footer":
                    y := AddNativeMacroListButtons(popup, detail, NativeListV2DetailButtons(composition, composition.DetailFooter, timing), y, width)
            }
        }
        popup.NativePromptHeight := y + 12
        popup.NativePromptBackground.Move(, , , popup.NativePromptHeight - 4)
        popup.OnEvent("Close", CloseNativeListV2Detail.Bind(detail))
        popup.OnEvent("Escape", CloseNativeListV2Detail.Bind(detail))
        detail.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", child.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", child.Gui.Hwnd, "Int", 0)
        ShowGoldNativePrompt(popup)
    }
    catch
    {
        if IsObject(child.Detail)
            CloseNativeListV2Detail(child.Detail)
        else if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        SetNativeGoldCaption(child.Feedback, copy["DetailOpenFailed"])
    }
}

CloseNativeListV2Detail(detail, *)
{
    if detail.Closed
        return
    detail.Closed := true, child := detail.Parent, child.Detail := 0
    if detail.ParentWasEnabled && !child.Closed && DllCall("IsWindow", "Ptr", child.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", child.Gui.Hwnd, "Int", 1)
    try CloseGoldNativePrompt(detail.Gui)
}

; Show the effective default without pinning an inherited value just by
; opening and applying its editor. Explicit zero and existing overrides stay
; distinct from inheritance; only Restore default clears an existing override.
ListV2PropertySeconds(entry)
{
    return entry.HasOwnProp("Seconds") && entry.Seconds
}

ListV2PropertyLabel(entry)
{
    return ListV2PropertySeconds(entry) ? RegExReplace(entry.Label, " \(ms\)$", " (seconds)") : entry.Label
}

ListV2PropertyDisplay(entry, value)
{
    return ListV2PropertySeconds(entry) ? ListV2SecondsText(value + 0) : value
}

ListV2PropertyLimit(entry)
{
    return ListV2PropertySeconds(entry) ? 8 : entry.Limit
}

ListV2SecondsText(milliseconds)
{
    whole := milliseconds // 1000, fraction := Mod(milliseconds, 1000)
    return fraction ? whole "." RTrim(Format("{:03}", fraction), "0") : String(whole)
}

ListV2SecondsMilliseconds(value, low, high)
{
    if !RegExMatch(value, "^(0|[1-9][0-9]{0,3})(?:\.([0-9]{1,3}))?$", &parts)
        throw Error("Enter seconds with up to three decimal places.")
    fraction := parts[2]
    milliseconds := (parts[1] + 0) * 1000
    if fraction != ""
        milliseconds += SubStr(fraction "000", 1, 3) + 0
    return ListV2Number(String(milliseconds), low, high)
}

NativeListV2TimingOverride(detail, value, low, high)
{
    number := ListV2PropertySeconds(detail.Entry) ? ListV2SecondsMilliseconds(value, low, high) : ListV2Number(value, low, high)
    if number = detail.Entry.Default + 0 && (detail.RestoreDefault || detail.Entry.Value == "")
        return ""
    return String(number)
}

NativeListV2DetailAction(detail, action, *)
{
    if detail.Closed
        return
    if action = "cancel"
        return CloseNativeListV2Detail(detail)
    if action = "default"
    {
        detail.RestoreDefault := true
        detail.Edit.Value := detail.Entry.Kind = "name" ? "" : ListV2PropertyDisplay(detail.Entry, detail.Entry.Default)
        return
    }
    if action != "ok"
        return
    child := detail.Parent, entry := detail.Entry, value := detail.Edit.Value
    try
    {
        if !ListV2Text(value, ListV2PropertyLimit(entry))
            throw Error("Use a single-line value within the field limit.")
        switch entry.Kind
        {
            case "name": child.DraftName := value
            case "value":
                if child.RequiredValueOnly && value == ""
                    throw Error("Enter the required property value.")
                child.DraftValue := value
            case "numeric":
                field := entry.Field
                override := NativeListV2TimingOverride(detail, value, field.Low, field.High)
                if override == ""
                {
                    if child.Numeric.Has(field.Id)
                        child.Numeric.Delete(field.Id)
                }
                else
                    child.Numeric[field.Id] := override + 0
            case "step":
                index := detail.Index
                if child.Stale || index > child.Steps.Length || child.Steps[index] != entry.Expected
                    throw Error("The selected step has changed.")
                token := ListV2StepParts(entry.Expected).Token
                override := NativeListV2TimingOverride(detail, value, 0, 3600000)
                child.Steps[index] := override == "" ? token : token "~" override
                ; Returning every step to the advertised order and inherited
                ; timing should not pin a previously default-only route.
                child.UseDefault := child.Steps.Length = child.Route.Steps.Length
                for position, stepValue in child.Steps
                    if stepValue != child.Route.Steps[position]
                        child.UseDefault := false
        }
    }
    catch
    {
        SetNativeGoldCaption(detail.Feedback, NativeListV2ContentCopy(detail.Parent.Editor, "DetailInvalid", "Enter a valid value within the allowed range."))
        return
    }
    if entry.Kind != "step"
        NativeListV2PropertyRefresh(child, detail.Index)
    if child.HasOwnProp("Rows")
        NativeListV2RouteRefresh(child, entry.Kind = "step" ? detail.Index : child.Rows.Value)
    CloseNativeListV2Detail(detail)
}

NativeListV2DetachRouteDoubleClick(child)
{
    handle := child.RouteHandle
    if !handle
        return
    registry := NativeListV2SubclassRegistry(), editor := child.Editor
    if registry.Has(handle)
        registry.Delete(handle)
    if !DllCall("IsWindow", "Ptr", handle) || DllCall("comctl32\RemoveWindowSubclass", "Ptr", handle,
        "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "Int")
        for index, saved in editor.Subclasses
            if saved = handle
            {
                editor.Subclasses.RemoveAt(index)
                break
            }
    child.RouteHandle := 0
}
