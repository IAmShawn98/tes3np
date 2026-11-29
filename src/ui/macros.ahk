global MacroSessionLinks := Map()
global NativeMacroPanel := 0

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
    heading := CharacterPage.Add("Text", "x525 y45 w355 h32 Center BackgroundTrans", "Manage Macros")
    SetAccessibleTextFont(CharacterPage, "s11 Norm c241408", LauncherMorrowindFont)
    explanation := CharacterPage.Add("Text", "x525 y87 w355 h48 BackgroundTrans",
        "Macros allow you to automate processes like fishing and training. The launcher contains some pre-built macros right out of the box for you to use right away. If you'd like, you can also write your own macros and upload them here for daily use.")
    MacroEmptyNotice := CharacterPage.Add("Text", "x525 y150 w355 h28 BackgroundTrans",
        "No macros were found.")
    ; The hidden ListView retains every imported item and all existing handlers.
    ; Four reusable rows per page, not a limit on the number of macros.
    MacroList := CharacterPage.Add("ListView", "x525 y144 w355 h226 Hidden -Multi",
        ["Name", "Status", "Type"])
    MacroList.OnEvent("ItemSelect", RefreshMacroButtons)
    MacroBookControls.Push(heading, explanation, MacroEmptyNotice, MacroList)
    Loop 4
    {
        position := A_Index
        ; Name, state and rename share a header; actions occupy the full lane.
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
        stop := AddStyledButton(CharacterPage, 646, y + 29, 112, 24,
            "Stop", StopMacroBookRow.Bind(position))
        remove := AddStyledButton(CharacterPage, 768, y + 29, 112, 24,
            "Remove", RemoveMacroBookRow.Bind(position))
        MacroBookRows.Push({Tick: tick, Status: status, StatusError: false,
            Name: name, Rename: rename, Y: y, NameWidth: 125, NameScale: 0,
            Run: run, Stop: stop, Remove: remove})
        MacroBookControls.Push(tick, status, name, rename, run, stop, remove)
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
        "Upload Macro", ImportMacroPackage)
    ; Progress and failure feedback for imports appears under Upload.
    SetAccessibleTextFont(CharacterPage, "s9 Norm c241408", LauncherMorrowindFont)
    MacroStatus := CharacterPage.Add("Text",
        "x525 y224 w355 h30 Hidden BackgroundTrans c241408", "")
    MacroBookControls.Push(CharacterPage.MacroPreviousPage, CharacterPage.MacroPageLabel,
        CharacterPage.MacroNextPage, MacroImportButton, MacroStatus)
    LoadMacroPackages()
    ShowMacroBookPanel()
}

ShowMacroBookPanel()
{
    global MacroBookControls, MacroList, MacroNameEdit
    ; The editor's hide path may run before the book has built its controls.
    if !IsObject(MacroList)
        return
    MacroNameEdit.EditingItem := 0
    MacroNameEdit.ErrorText := ""
    for control in MacroBookControls
        if control != MacroList
            control.Visible := true
    ; Retain the legacy ListView only as an invisible selection model.
    MacroList.Visible := false
    RefreshMacroButtons()
}

HideMacroBookPanel()
{
    global MacroBookControls, MacroNameEdit
    if IsObject(MacroNameEdit)
    {
        MacroNameEdit.EditingItem := 0
        MacroNameEdit.Visible := false
    }
    for control in MacroBookControls
        try control.Visible := false
}

MacroProcessRunning(item)
{
    return item.ProcessHandle
        && DllCall("WaitForSingleObject", "Ptr", item.ProcessHandle, "UInt", 0, "UInt") = 258
}

MacroItemDisplayState(item)
{
    if item.Kind = "App" && !ValidMacroApplication(item)
        return {Text: "Application missing", Error: true}
    if item.Kind != "App" && !ValidMacroEntry(item.Folder, item.Entry)
        return {Text: "Script missing", Error: true}
    if item.HasOwnProp("LastError") && item.LastError != ""
        return {Text: item.LastError, Error: true}
    if MacroProcessRunning(item)
        return {Text: "Running", Error: false}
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
            displayName := PrepareAccessibleBookName(sample, item.Name, BookS(width - 8))
            height := Ceil((MeasureAccessibleWrappedText(sample, displayName,
                BookS(width - 8)) + BookS(4)) / scale)
            metrics := {Width: width, Display: displayName, Height: height}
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
            metrics := BookActionMetrics(MacroImportButton, "Upload Macro", 150, 29)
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
            for caption in ["Extracting and checking macro package...", "The script could not be imported.", MacroStatus.Text]
                feedbackHeight := Max(feedbackHeight, Ceil((MeasureAccessibleWrappedText(
                    MacroStatus, caption, BookS(351)) + BookS(4)) / scale))
        }
    }
    return {UploadWidth: width, UploadHeight: height, FeedbackHeight: feedbackHeight,
        FeedbackOffset: height + 7, NavigationHeight: navHeight}
}

GetMacroVisibleSlots()
{
    global CharacterPage, MacroBookRows
    return IsObject(CharacterPage) && CharacterPage.HasOwnProp("MacroVisibleSlots")
        ? CharacterPage.MacroVisibleSlots : Max(1, MacroBookRows.Length)
}

; Prefer all four rows. On a constrained monitor retain the measured
; introduction and use fewer rows per page.
FitMacroViewport(offset, pitch, upload)
{
    global MacroItems, MacroBookRows
    Loop MacroBookRows.Length
    {
        slots := MacroBookRows.Length - A_Index + 1
        shownCount := Min(MacroItems.Length, slots)
        navigation := MacroItems.Length > slots ? upload.NavigationHeight + 8 : 0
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
    if !IsObject(CharacterPage) || !MacroItems.Length
        || MacroBookControls.Length < 2
        return 0
    scale := GetCharacterBookScale()
    explanation := MacroBookControls[2]
    copyY := BookHeadingCopyY(MacroBookControls[1], 525, 355, 32, 87)
    copyHeight := Max(BookS(48), MeasureAccessibleWrappedText(
        explanation, explanation.Text, Max(1, BookS(355) - BookS(4))) + BookS(4))
    offset := Max(0, copyY + Ceil(copyHeight / scale) + 10 - 140)
    statusH := 17, nameH := 22, actionH := 24, saveW := 49, pencilW := 21
    measured := true
    shownCount := Min(MacroItems.Length, MacroBookRows.Length)
    widths := [], displayNames := []
    if measured
    {
        sample := MacroBookRows[1]
        ; Reserve status/error lines before they appear so polling and
        ; entering rename mode do not shift a row for ordinary state changes.
        for caption in ["(Ready)", "(Running)", "Application missing", "Script missing",
            "Process tracking unavailable", "Runtime missing", "Launch failed",
            "Could not stop", "Enter a name (1–100 characters).", "Could not save the macro name."]
            statusH := Max(statusH, Ceil((MeasureAccessibleWrappedText(
                sample.Status, caption, BookS(124)) + BookS(2)) / scale))
        save := MeasureAccessibleSingleLineText(sample.Rename, "Save")
        pencil := MeasureAccessibleSingleLineText(sample.Rename, Chr(0x270E))
        saveW := Max(49, Ceil((save.Width + BookS(8)) / scale))
        pencilW := Max(21, Ceil((pencil.Width + BookS(8)) / scale))
        nameH := Max(nameH, Ceil((Max(save.Height, pencil.Height) + BookS(6)) / scale))
        if IsObject(MacroNameEdit)
        {
            editExtent := MeasureAccessibleSingleLineText(MacroNameEdit, "Ag")
            nameH := Max(nameH, Ceil((editExtent.Height + BookS(8)) / scale))
        }
        maxNameW := 329 - 14 - Max(saveW, pencilW) - 128
        if maxNameW < 64
            measured := false
        maxNameW := Max(32, maxNameW)
        collection := MeasureMacroNameCollection(sample.Name, MacroItems, maxNameW)
        nameH := Max(nameH, collection.Height)
        for position, row in MacroBookRows
        {
            if position > shownCount
                break
            for index, button in [row.Run, row.Stop, row.Remove]
            {
                extent := MeasureAccessibleSingleLineText(button, button.Text)
                if extent.Width + BookS(8) > BookS(index = 1 ? 111 : 112)
                    measured := false
                actionH := Max(actionH, Ceil((extent.Height + BookS(6)) / scale))
            }
        }
    }
    headerH := Max(nameH, statusH + 2)
    pitch := Max(70, headerH + 7 + actionH + 12)
    upload := GetMacroUploadMetrics()
    slots := (measured || AccessibilityTextSize = "Normal") ? FitMacroViewport(offset, pitch, upload) : 0
    if !slots
    {
        ; Keep the existing compact action-row fallback without clipping
        ; the longer introduction. Reduce visible slots before dropping copy.
        measured := false
        nameH := 22, actionH := 24, saveW := 49, pencilW := 21
        headerH := Max(nameH, statusH + 2)
        pitch := Max(70, headerH + 7 + actionH + 12)
        upload := {UploadWidth: upload.UploadWidth, UploadHeight: 29, FeedbackHeight: 30,
            FeedbackOffset: 36, NavigationHeight: upload.NavigationHeight}
        slots := FitMacroViewport(offset, pitch, upload)
        if !slots
        {
            SetCharacterBookLayoutExtra("Macros", 0)
            slots := 1
        }
    }
    CharacterPage.MacroVisibleSlots := slots
    pagePlan := GetMacroPagePlan(MacroItems.Length, slots, MacroScrollOffset)
    MacroScrollOffset := pagePlan.Offset
    if measured
    {
        Loop pagePlan.Count
        {
            position := A_Index
            metrics := collection.Items[MacroScrollOffset + position]
            widths.Push(metrics.Width)
            displayNames.Push(metrics.Display)
        }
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
        if measured && position <= widths.Length
            row.NameWidth := widths[position]
        else if !measured && row.NameScale = 0
            row.NameWidth := 125
        if ButtonFaces.Has(row.Name.Hwnd)
        {
            face := ButtonFaces[row.Name.Hwnd]
            face.AccessibleWrappedName := measured
            if measured && position <= displayNames.Length
                face.AccessibleNameText := displayNames[position]
            else if face.HasOwnProp("AccessibleNameText")
                face.DeleteProp("AccessibleNameText")
        }
        for button in [row.Rename, row.Run, row.Stop, row.Remove]
            if ButtonFaces.Has(button.Hwnd)
                ButtonFaces[button.Hwnd].NoAccessibleDownfit := measured
        LayoutMacroRowStatus(row, row.HasOwnProp("Editing") && row.Editing)
        MoveMacroStyledIfChanged(row.Tick, 525, nameY + 2, 18, 18)
        MoveMacroStyledIfChanged(row.Name, 551, nameY, row.NameWidth, nameH)
        MoveMacroStyledIfChanged(row.Run, 525, actionY, 111, actionH)
        MoveMacroStyledIfChanged(row.Stop, 646, actionY, 112, actionH)
        MoveMacroStyledIfChanged(row.Remove, 768, actionY, 112, actionH)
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
    copyY := BookHeadingCopyY(MacroBookControls[1], 525, 355, 32, 87)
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
    global MacroEmptyNotice, MacroStatus
    global MacroImportButton, CharacterPage, InterfaceUpdating, MacroNameEdit
    global LaunchSettingsHeading, ButtonFaces, LauncherMorrowindFont, AccessibilityTextSize
    if !IsObject(MacroList) || !MacroBookRows.Length
        return
    count := MacroItems.Length
    shown := !LaunchSettingsHeading.Visible
    ; The visible editor owns the right column while macro process polling
    ; continues. Its geometry must not be replaced by a hidden macro stack.
    if !shown
        return
    selectedIndex := MacroList.GetNext()
    busy := IsObject(MacroImport)
    populatedOffset := count ? ReflowPopulatedMacroBook() : 0
    slots := count ? GetMacroVisibleSlots() : MacroBookRows.Length
    plan := GetMacroPagePlan(count, slots, MacroScrollOffset)
    MacroScrollOffset := plan.Offset
    rowPitch := count ? CharacterPage.MacroRowPitch : 70
    editVisible := false
    MacroList.Visible := false
    for position, itemRow in MacroBookRows
    {
        index := MacroScrollOffset + position
        visible := shown && position <= plan.Count && index <= count
        for control in [itemRow.Tick, itemRow.Status, itemRow.Rename,
            itemRow.Run, itemRow.Stop, itemRow.Remove]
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
        canRun := !missing && (!running || IsObject(panelLink)) && !busy
        canStop := !!running
        canRemove := !running && !busy
        if itemRow.Run.Enabled != canRun
            itemRow.Run.Enabled := canRun
        if itemRow.Stop.Enabled != canStop
            itemRow.Stop.Enabled := canStop
        if itemRow.Remove.Enabled != canRemove
            itemRow.Remove.Enabled := canRemove
    }
    if MacroNameEdit.Visible != editVisible
        MacroNameEdit.Visible := editVisible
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

SelectMacroBookRow(position, *)
{
    global MacroList, MacroScrollOffset, MacroItems
    plan := GetMacroPagePlan(MacroItems.Length, GetMacroVisibleSlots(), MacroScrollOffset)
    if position < 1 || position > plan.Count
        return false
    index := plan.Offset + position
    MacroList.Modify(index, "Select Focus")
    RefreshMacroButtons()
    return true
}

LayoutMacroRowStatus(row, editing)
{
    width := editing ? row.SaveWidth : row.PencilWidth
    x := 557 + row.NameWidth
    available := Max(1, 880 - x - 8 - width)
    ; Short states sit directly beside the name; long errors use the
    ; remaining measured lane and wrap without displacing the actions.
    caption := row.Status.Text
    scale := GetCharacterBookScale()
    extent := caption = "" ? 0 : MeasureAccessibleSingleLineText(row.Status, caption).Width
    statusW := Min(available, Max(24, Ceil((extent + BookS(4)) / scale)))
    MoveMacroTextIfChanged(row.Status, BookS(x), BookS(row.Y + 2),
        BookS(statusW), BookS(row.StatusHeight))
    MoveMacroStyledIfChanged(row.Rename, x + statusW + 8, row.Y, width, row.NameHeight)
}

RefreshMacroNameRow(row, name, editing)
{
    global MacroNameEdit
    scale := GetCharacterBookScale()
    if !(row.Name.Text == name) || row.NameScale != scale
    {
        if !row.Measured
        {
        ; Measure the current font so the pencil follows short names, and
        ; reserve room for Save on long names at every launcher scale.
        handle := row.Name.Hwnd
        dc := DllCall("GetDC", "Ptr", handle, "Ptr")
        if dc
        {
            font := DllCall("SendMessageW", "Ptr", handle, "UInt", 0x0031, "Ptr", 0, "Ptr", 0, "Ptr")
            oldFont := font ? DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font, "Ptr") : 0
            size := Buffer(8, 0)
            try
                if DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "WStr", name,
                    "Int", StrLen(name), "Ptr", size, "Int")
                    row.NameWidth := Min(138, Max(70, Ceil(NumGet(size, 0, "Int") / (scale * A_ScreenDPI / 96)) + 4))
            finally
            {
                if oldFont
                    DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldFont, "Ptr")
                DllCall("ReleaseDC", "Ptr", handle, "Ptr", dc)
            }
        }
        }
        row.NameScale := scale
        MoveMacroStyledIfChanged(row.Name, 551, row.Y, row.NameWidth, row.NameHeight)
        ; WM_SETREDRAW must only be used on a visible control.
        if !(row.Name.Text == name)
        {
            if row.Name.Visible
                SetPaintedLabelText(row.Name, name)
            else
                row.Name.Text := name
        }
    }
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
    LayoutMacroRowStatus(row, editing)
    if row.Name.Visible = editing
        row.Name.Visible := !editing
}

EditMacroBookRow(position, *)
{
    global MacroPage, MacroScrollOffset, MacroItems, MacroNameEdit
    plan := GetMacroPagePlan(MacroItems.Length, GetMacroVisibleSlots(), MacroScrollOffset)
    if position < 1 || position > plan.Count
        return
    index := plan.Offset + position
    item := MacroItems[index]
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
    MacroNameEdit.Focus()
    DllCall("SendMessageW", "Ptr", MacroNameEdit.Hwnd, "UInt", 0x00B1, "Ptr", 0, "Ptr", -1)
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
    global MacroList, MacroItems, MacroNameEdit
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
        if !FileExist(metadata)
            throw Error("Macro package metadata is missing.")
        ; The INI reader strips the outer quotes, preserving quotes in the name.
        IniWrite(Chr(34) name Chr(34), metadata, "Macro", "Name")
    }
    catch
    {
        MacroNameEdit.ErrorText := "Could not save the macro name."
        RefreshMacroButtons()
        MacroNameEdit.Focus()
        return
    }
    item.Name := name
    MacroList.Modify(index, , name)
    FinishMacroNameEdit()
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
    global MacroScrollOffset, MacroItems, MacroBookRows, LaunchSettingsHeading
    if !IsObject(MacroBookRows) || !MacroBookRows.Length || LaunchSettingsHeading.Visible
        return
    slots := GetMacroVisibleSlots()
    plan := GetMacroPagePlan(MacroItems.Length, slots, MacroScrollOffset)
    nextPage := Max(1, Min(plan.Total, plan.Number + delta))
    if nextPage = plan.Number
        return
    MacroScrollOffset := (nextPage - 1) * slots
    RefreshMacroButtons()
}

CloseMacroPage(*)
{
    SetTimer(RefreshMacroProcesses, 0)
}


LoadMacroPackages()
{
    global MacroRoot, MacroItems, MacroList, MacroScrollOffset
    MacroScrollOffset := 0
    DirCreate(MacroRoot)
    ; Transfer process handles when the character book is rebuilt.
    tracked := Map()
    tracked.CaseSense := "Off"
    for item in MacroItems
        if MacroProcessRunning(item)
            tracked[item.Folder] := item.ProcessHandle
        else if item.ProcessHandle
            DllCall("CloseHandle", "Ptr", item.ProcessHandle)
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
        if kind != "App" && (kind != "Macro" || !ValidMacroEntry(folder, entry))
            continue
        name := IniRead(metadata, "Macro", "Name", "Macro")
        description := IniRead(metadata, "Macro", "Description", "")
        handle := tracked.Has(folder) ? tracked.Delete(folder) : 0
        item := {Folder: folder, Entry: entry, Name: name, Description: description,
            Kind: kind, Target: target, ProcessHandle: handle}
        MacroItems.Push(item)
        MacroList.Add(, name, kind = "App" && !ValidMacroApplication(item) ? "Missing"
            : (handle ? "Running" : "Ready"), MacroTypeLabel(item))
    }
    for folder, handle in tracked
        DllCall("CloseHandle", "Ptr", handle)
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
    global MacroImport, MacroImportButton, MacroStatus, MacroRoot
    if IsObject(MacroImport)
        return
    archive := FileSelect(1, , "Upload Macro",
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
        MsgBox("Choose an .ahk script, ZIP containing scripts, or installed .exe.", "Upload Macro")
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
        MsgBox("The archive could not be read. Check that it is available on this computer.", "Import Macro")
        return
    }
    if magic != 0x04034B50 && magic != 0x06054B50
    {
        MsgBox("This file is not a ZIP archive. Create a ZIP containing your .ahk script.", "Import Macro")
        return
    }
    staging := ""
    try
    {
        staging := MacroRoot "\import-" FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
        DirCreate(staging)
        helper := A_ScriptDir "\scripts\import-macro.ps1"
        powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        Run('"' powershell '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' helper '" -Archive "' archive '" -Destination "' staging '"', , "Hide", &pid)
    }
    catch
    {
        if staging != ""
            DeleteLauncherStagingTree(staging)
        MsgBox("Could not start ZIP import. Windows PowerShell is required.", "Import Macro")
        return
    }
    handle := DllCall("OpenProcess", "UInt", 0x100001, "Int", 0, "UInt", pid, "Ptr")
    MacroImport := {PID: pid, ProcessHandle: handle, Folder: staging, Archive: archive, Started: A_TickCount}
    SetTimer(CheckMacroImport, 200)
    try
    {
        MacroImportButton.Enabled := false
        MacroStatus.Text := "Extracting and checking macro package..."
        RefreshMacroButtons()
    }
}

StopMacroImportWorker(pending)
{
    handle := pending.ProcessHandle
    if !handle
        return !ProcessExist(pending.PID)
    try
    {
        if MacroProcessRunning(pending)
            DllCall("TerminateProcess", "Ptr", handle, "UInt", 1)
        return DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 1000, "UInt") = 0
    }
    finally
    {
        DllCall("CloseHandle", "Ptr", handle)
        pending.ProcessHandle := 0
    }
}

CheckMacroImport()
{
    global MacroImport, MacroImportButton, MacroStatus
    if !IsObject(MacroImport)
        return
    pending := MacroImport
    timedOut := pending.ProcessHandle ? MacroProcessRunning(pending) : ProcessExist(pending.PID)
    if timedOut && A_TickCount - pending.Started < 120000
        return
    SetTimer(CheckMacroImport, 0)
    workerClosed := false
    try
    {
        workerClosed := StopMacroImportWorker(pending)
        if timedOut
            throw Error("ZIP extraction timed out after 120 seconds.")
        if !workerClosed
            throw Error("Could not confirm the ZIP extractor closed.")
        if !FileExist(pending.Folder "\.import-success") || FileExist(pending.Folder "\.import-error")
        {
            detail := FileExist(pending.Folder "\.import-error") ? SubStr(FileRead(pending.Folder "\.import-error", "UTF-8"), 1, 200) : "ZIP extraction helper did not complete. Check that scripts/import-macro.ps1 is present and PowerShell can run."
            throw Error(detail)
        }
        FinishMacroImport(pending)
    }
    catch Error as err
    {
        if workerClosed
            DeleteLauncherStagingTree(pending.Folder)
        detail := SanitizeDiagnosticText(err.Message)
        if detail = ""
            detail := "The macro ZIP could not be imported."
        MacroStatus.Text := "Import failed: " detail
        MsgBox("The ZIP could not be imported.`n`n" detail, "Import Macro")
    }
    finally
    {
        MacroImport := 0
        MacroImportButton.Enabled := true
        RefreshMacroButtons()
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
    metadata := pending.Folder "\.tes3np-package.ini"
    IniWrite(name, metadata, "Macro", "Name")
    IniWrite(SubStr(description, 1, 500), metadata, "Macro", "Description")
    IniWrite(entry, metadata, "Macro", "Entry")
    if FileExist(pending.Folder "\.import-success")
        FileDelete(pending.Folder "\.import-success")
    ; Immutable unique install folders allow ZIPs with the same display name.
    destination := MacroRoot "\package-" FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
    DirMove(pending.Folder, destination)
    AddImportedMacro(destination, name, description, entry)
}

AddImportedMacro(folder, name, description, entry, kind := "Macro", target := "")
{
    global MacroPage, MacroItems, MacroList, MacroScrollOffset
    try
    {
        try
        {
            BeginInterfaceUpdate(MacroPage, "Updating macro list...")
            row := MacroList.Add(, name, "Ready", kind = "App" ? "App" : "Macro")
            MacroItems.Push({Folder: folder, Entry: entry, Name: name, Description: description,
                Kind: kind, Target: target, ProcessHandle: 0})
            MacroList.Modify(row, "Select Focus")
            MacroScrollOffset := Max(0, row - 1)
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
        MsgBox("Could not register that application.", "Upload Macro")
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
        chooser.Show()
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

RunSelectedMacro(*)
{
    global MacroItems, MacroList, MacroImport
    row := MacroList.GetNext()
    if !row || row > MacroItems.Length || IsObject(MacroImport)
        return
    macro := MacroItems[row]
    if MacroProcessRunning(macro)
    {
        link := NativeMacroPanelLink(macro)
        if IsObject(link)
            OpenNativeMacroPanel(macro, link)
        return
    }
    if !ValidMacroApplication(macro)
        || (macro.Kind != "App" && !ValidMacroEntry(macro.Folder, macro.Entry))
    {
        RefreshMacroButtons()
        return
    }
    if MsgBox("Run " macro.Name "? This tool executes code on your computer. Only run files you trust.", "Run macro / app", 0x124) != "Yes"
        return
    sessionAware := false
    try
    {
        if macro.Kind = "App"
        {
            if !ValidMacroApplication(macro)
                throw Error("App executable is missing")
            SplitPath(macro.Target, , &directory)
            Run('"' macro.Target '"', directory, , &pid)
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
            ; Macro-specific shortcuts and settings belong to the script.
            if IniRead(macro.Folder "\macro.ini", "Macro", "SessionProtocol", "") = "1"
            {
                sessionAware := true
                StartSessionAwareMacro(interpreter, entry, directory, &pid, ReadNativeMacroPanelSpec(macro.Folder))
            }
            else
                Run('"' interpreter '" "' entry '"', directory, , &pid)
        }
        if macro.ProcessHandle
            DllCall("CloseHandle", "Ptr", macro.ProcessHandle)
        ; SYNCHRONIZE and PROCESS_TERMINATE bind Stop to this exact process.
        macro.ProcessHandle := DllCall("OpenProcess", "UInt", sessionAware ? 0x101001 : 0x100001, "Int", 0, "UInt", pid, "Ptr")
        if !macro.ProcessHandle
        {
            StopUntrackedMacroSession(pid)
            if ProcessExist(pid)
            {
                macro.LastError := "Process tracking unavailable"
                RefreshMacroButtons()
                return
            }
            macro.LastError := ""
            RefreshMacroButtons()
            return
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
            "Run macro / app", "Icon!")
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
    global MacroItems, MacroList
    if !IsObject(MacroList)
        return
    for row, macro in MacroItems
        if macro.ProcessHandle && !MacroProcessRunning(macro)
        {
            DllCall("CloseHandle", "Ptr", macro.ProcessHandle)
            macro.ProcessHandle := 0
            MacroList.Modify(row, , macro.Name,
                ValidMacroApplication(macro) ? "Ready" : "Missing", MacroTypeLabel(macro))
        }
    PollMacroSessionLinks()
    RefreshMacroButtons()
}

RemoveSelectedMacro(*)
{
    global MacroPage, MacroItems, MacroList, MacroScrollOffset, MacroNameEdit
    row := MacroList.GetNext()
    if !row || row > MacroItems.Length
        return
    macro := MacroItems[row]
    if MacroProcessRunning(macro)
        return
    if MsgBox("Remove " macro.Name " from Installed Macros? This does not uninstall linked applications.", "Remove macro / app", 0x124) != "Yes"
        return
    try
        DirDelete(macro.Folder, true)
    catch
    {
        MsgBox("Could not remove this macro package. Check that its files are not in use.", "Remove macro")
        return
    }
    BeginInterfaceUpdate(MacroPage, "Updating macro list...")
    try
    {
        if IsObject(MacroNameEdit.EditingItem) && MacroNameEdit.EditingItem = macro
            MacroNameEdit.EditingItem := 0
        if macro.ProcessHandle
            DllCall("CloseHandle", "Ptr", macro.ProcessHandle)
        MacroItems.RemoveAt(row)
        MacroList.Delete(row)
        if MacroItems.Length
            MacroList.Modify(Min(row, MacroItems.Length), "Select Focus")
        MacroScrollOffset := GetMacroPagePlan(MacroItems.Length, GetMacroVisibleSlots(), MacroScrollOffset).Offset
        RefreshMacroButtons()
    }
    finally EndInterfaceUpdate()
}

CleanupMacros()
{
    global MacroImport, MacroItems
    SetTimer(CheckMacroImport, 0)
    SetTimer(RefreshMacroProcesses, 0)
    CloseNativeMacroPanel()
    if IsObject(MacroImport)
    {
        try
            if StopMacroImportWorker(MacroImport)
                DeleteLauncherStagingTree(MacroImport.Folder)
        MacroImport := 0
    }
    ; Macro scripts remain launcher-owned; linked apps should remain running
    ; if the user closes TES3NP instead of being forcibly terminated.
    for macro in MacroItems
    {
        if macro.Kind != "App" && MacroProcessRunning(macro)
            StopTrackedMacroProcess(macro.ProcessHandle)
        if macro.ProcessHandle
        {
            DllCall("CloseHandle", "Ptr", macro.ProcessHandle)
            macro.ProcessHandle := 0
        }
    }
    CleanupMacroSessionLinks()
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
        MsgBox("Could not copy this AutoHotkey script. Check that the file is readable.", "Import Macro")
    }
}


; Generic optional session protocol. Ordinary macros receive no extra arguments.
StartSessionAwareMacro(interpreter, entry, directory, &pid, panelSpec := 0)
{
    global MacroSessionLinks
    PollMacroSessionLinks()
    folder := A_Temp "\tes3np-macro-session-" NewLauncherFileId()
    if FileExist(folder)
        throw Error("Macro session directory already exists")
    DirCreate(folder)
    link := {Folder: folder, Handle: 0, Serial: 1, State: "Waiting", Record: 0, LastPayload: "",
        PanelSpec: panelSpec, PanelSerial: 0}
    try
    {
        PublishMacroSessionLink(link)
        if link.LastPayload = ""
            throw Error("Macro session state could not be initialized")
        parent := DllCall("GetCurrentProcessId", "UInt")
        birth := ProcessCreationStamp(DllCall("GetCurrentProcess", "Ptr"))
        if !birth
            throw Error("Launcher process identity unavailable")
        panelArg := IsObject(panelSpec) ? " --tes3np-panel-v1" : ""
        Run('"' interpreter '" "' entry '" --tes3np-session-v1 "' folder '" ' parent ' ' birth panelArg, directory, , &pid)
        link.Handle := DllCall("OpenProcess", "UInt", 0x101001, "Int", 0, "UInt", pid, "Ptr")
        if !link.Handle
            throw Error("Macro session process tracking unavailable")
        MacroSessionLinks[pid] := link
        SetTimer(PollMacroSessionLinks, 250)
    }
    catch
    {
        DisposeMacroSessionLink(link)
        throw
    }
}

MacroSessionLinkAlive(link)
{
    return IsObject(link) && link.Handle
        && DllCall("WaitForSingleObject", "Ptr", link.Handle, "UInt", 0, "UInt") = 258
}

ParseMacroSessionRequest(value)
{
    if !RegExMatch(value, "^([1-9][0-9]{0,8})\|(arm|stop)\z", &match)
        return 0
    return {Serial: match[1] + 0, Action: match[2]}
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
    DetachMacroSessionLink(link)
    if link.Handle
        DllCall("CloseHandle", "Ptr", link.Handle)
    link.Handle := 0
    CloseNativeMacroPanelForLink(link)
    for name in ["state.txt", "state.tmp", "request.txt", "request.tmp",
        "panel-view.ini", "panel-view.tmp", "panel-command.ini", "panel-command.tmp"]
        try FileDelete(link.Folder "\" name)
    try DirDelete(link.Folder)
}

StopUntrackedMacroSession(pid)
{
    global MacroSessionLinks
    if MacroSessionLinks.Has(pid)
    {
        link := MacroSessionLinks.Delete(pid)
        if MacroSessionLinkAlive(link)
            DllCall("TerminateProcess", "Ptr", link.Handle, "UInt", 0)
        DisposeMacroSessionLink(link)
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
            if !MacroSessionLinkAlive(link)
            {
                dead.Push(pid)
                continue
            }
            RefreshMacroSessionRequest(link)
            PublishMacroSessionLink(link)
        }
        for pid in dead
            if MacroSessionLinks.Has(pid)
                DisposeMacroSessionLink(MacroSessionLinks.Delete(pid))
        if !MacroSessionLinks.Count
            SetTimer(PollMacroSessionLinks, 0)
    }
    finally checking := false
}

GetWaitingMacroSession()
{
    global MacroSessionLinks
    PollMacroSessionLinks()
    for _, link in MacroSessionLinks
        if link.State = "Waiting" && MacroSessionLinkAlive(link)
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
    if link.Serial != claim.Serial || link.State != "Waiting" || !MacroSessionLinkAlive(link)
        return
    record.Link := link
    link.Record := record
    link.State := "LoggingIn"
}

CleanupMacroSessionLinks()
{
    global MacroSessionLinks
    SetTimer(PollMacroSessionLinks, 0)
    for _, link in MacroSessionLinks
        DisposeMacroSessionLink(link)
    MacroSessionLinks.Clear()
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
                DetachMacroSessionLink(link)
                link.Serial := request.Serial
                link.State := request.Action = "arm" ? "Waiting" : "Stopped"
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
            DetachMacroSessionLink(link)
            link.State := "Stopping"
            PublishMacroSessionLink(link)
            if DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 1500, "UInt") = 0
                return true
        }
    }
    return !!DllCall("TerminateProcess", "Ptr", handle, "UInt", 0)
}


; Lightweight optional native panel. A package supplies labels/field IDs,
; not code to execute in the launcher. The running macro owns validation,
; preferences and actions. The existing session transport is unchanged.
NativeMacroPanelText(value, limit)
{
    return StrLen(value) <= limit && !RegExMatch(value, "[\x00-\x1F\x7F]")
}

ReadNativeMacroPanelSpec(folder)
{
    try
    {
        if IniRead(folder "\macro.ini", "Macro", "PanelProtocol", "") != "1"
            return 0
        path := folder "\panel.ini"
        if !FileExist(path) || FileGetSize(path) > 8192
            return 0
        count := IniRead(path, "Panel", "Fields", "")
        if !RegExMatch(count, "^[1-6]$")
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
            field := {Id: id, Label: label, Kind: kind}
            if kind = "ordered-choice"
            {
                orderedCount += 1
                if orderedCount > 1
                    return 0
                choices := IniRead(path, section, "Choices", "")
                limit := IniRead(path, section, "MaxSelections", "")
                if !RegExMatch(choices, "^[0-9A-Z](,[0-9A-Z]){0,9}$") || !RegExMatch(limit, "^[1-3]$")
                    return 0
                style := IniRead(path, section, "Style", "buttons")
                if style != "buttons" && (style != "quick-keys" || choices != "1,2,3,4,5,6,7,8,9,0")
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
            else if kind = "quick-key-pages"
            {
                orderedCount += 1
                if orderedCount > 1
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
        return {Fields: fields, ExtraAction: extra, Intro: intro}
    }
    catch
        return 0
}

ReadNativeMacroPanelIntro(path)
{
    heading := IniRead(path, "Intro", "Heading", "")
    count := IniRead(path, "Intro", "Paragraphs", "0")
    if !RegExMatch(count, "^[0-4]$") || !NativeMacroPanelText(heading, 64)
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
AddNativeMacroPanelIntro(panel, intro, y)
{
    if intro.Heading = "" && !intro.Paragraphs.Length
        return y
    if intro.Heading != ""
    {
        SetAccessibleTextFont(panel, "s12 Bold cC5A45C", LauncherThemeFont())
        y += 24 + AddGoldPromptCopy(panel, 28, y, 624, 24, intro.Heading) + 4
    }
    SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
    for copy in intro.Paragraphs
        y += 20 + AddGoldPromptCopy(panel, 28, y, 624, 20, copy) + 5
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
    try
    {
        path := link.Folder "\panel-view.ini"
        if !FileExist(path) || FileGetSize(path) > 8192
            return 0
        ack := IniRead(path, "Panel", "Ack", "")
        status := IniRead(path, "Panel", "Status", "")
        message := IniRead(path, "Panel", "Message", "")
        if !RegExMatch(ack, "^(0|[1-9][0-9]{0,8})$") || ack + 0 > link.PanelSerial
            || !NativeMacroPanelText(status, 120) || !NativeMacroPanelText(message, 120)
            return 0
        values := Map()
        for field in link.PanelSpec.Fields
        {
            value := IniRead(path, "Values", field.Id, Chr(1))
            if field.Kind = "quick-key-pages"
            {
                if !IsObject(ParseMacroQuickKeyPlan(value))
                    return 0
            }
            else if !NativeMacroPanelText(value, 80)
                return 0
            if field.Kind = "ordered-choice" && !IsObject(ParseNativeMacroChoices(field, value))
                return 0
            values[field.Id] := value
        }
        return {Ack: ack + 0, Status: status, Message: message, Values: values}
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

NativeMacroChoiceGridPlan(count, minWidth, buttonHeight)
{
    columns := Max(1, Min(3, Floor(318 / (minWidth + 6))))
    width := Floor((312 - (columns - 1) * 6) / columns)
    return {Columns: columns, Width: width, Height: Ceil(count / columns) * (buttonHeight + 6) + 4}
}

NativeMacroQuickKeyGridPlan(minSize)
{
    ; The ten digit keys use the in-game 1–5 / 6–0 ordering.
    ; The right column is 312 pixels wide; keep a measured square hit target.
    columns := Max(1, Min(5, Floor(318 / (minSize + 6))))
    size := Floor((312 - (columns - 1) * 6) / columns)
    return {Columns: columns, Width: size, CellHeight: size,
        Height: Ceil(10 / columns) * (size + 6) + 4}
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
        quick := picker.Field.Style = "quick-keys"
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
            if face.QuickKeySelected != !!position
            {
                face.QuickKeySelected := !!position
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
        if picker.Field.Kind = "quick-key-pages"
            RefreshNativeMacroPages(picker, enabled)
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
    if status.Text = caption
        return
    gui := panel.Gui
    status.GetPos(, , , &oldHeight)
    height := NativeMacroStatusHeight(status, caption)
    status.Text := caption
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
    gui.NativePromptHeight += delta / scale
    gui.NativePromptBackground.GetPos(, , , &backgroundHeight)
    gui.NativePromptBackground.Move(, , , backgroundHeight + delta)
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

OpenNativeMacroPanel(item, link)
{
    global NativeMacroPanel, CharacterPage, LauncherGui, ButtonFaces
    if !MacroSessionLinkAlive(link)
        return
    CloseNativeMacroPanel()
    panel := 0
    try
    {
        owner := IsObject(CharacterPage) && DllCall("IsWindowVisible", "Ptr", CharacterPage.Hwnd)
            ? CharacterPage.Hwnd : LauncherGui.Hwnd
        panel := CreateGoldNativePrompt(owner, "tes3np - Macro", 680, 620)
        SetAccessibleTextFont(panel, "s17 Bold cC5A45C", LauncherThemeFont())
        y := 22 + 42 + AddGoldPromptCopy(panel, 28, 22, 624, 34, SubStr(item.Name, 1, 100))
        SetAccessibleTextFont(panel, "s11 Norm cEDE1C9", LauncherThemeFont())
        initialView := ReadNativeMacroPanelView(link)
        initialStatus := IsObject(initialView) ? initialView.Status : "Waiting for macro status..."
        status := panel.Add("Text", "x28 y" y " w624 BackgroundTrans +Wrap", initialStatus)
        statusHeight := NativeMacroStatusHeight(status, initialStatus)
        status.Move(, , , statusHeight)
        y += statusHeight + 12
        y := AddNativeMacroPanelIntro(panel, link.PanelSpec.Intro, y)
        edits := Map(), pickers := Map()
        for field in link.PanelSpec.Fields
        {
            if field.Kind = "quick-key-pages"
            {
                picker := AddNativeMacroPages(panel, field, &y)
                edits[field.Id] := picker.Edit
                pickers[field.Id] := picker
                continue
            }
            SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
            label := panel.Add("Text", "x28 y" (y + 4) " w300 BackgroundTrans +Wrap", field.Label)
            label.GetPos(, , , &lh)
            height := Max(34, lh + 8, MeasureAccessibleSingleLineText(label, "Ag").Height + 10)
            edit := AddThemedEdit(panel, "x340 y" y " w312 h" height " Limit80 -Multi"
                (field.Kind = "ordered-choice" ? " +ReadOnly" : ""))
            edit.Enabled := false
            edits[field.Id] := edit
            y += height + 10
            if field.Kind = "ordered-choice"
            {
                quick := field.Style = "quick-keys"
                buttons := Map(), buttonHeight := 34, minWidth := quick ? 40 : 72
                for choice in field.Choices
                {
                    button := AddStyledButton(panel, 340, y, 100, 34, choice,
                        ToggleNativeMacroChoice.Bind(field.Id, choice))
                    if quick
                    {
                        ButtonFaces[button.Hwnd].QuickKeySlot := true
                        ButtonFaces[button.Hwnd].QuickKeySelected := false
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
                    grid := NativeMacroQuickKeyGridPlan(Max(minWidth, buttonHeight))
                    buttonHeight := grid.CellHeight
                }
                else
                    grid := NativeMacroChoiceGridPlan(field.Choices.Length, minWidth, buttonHeight)
                for index, choice in field.Choices
                    MoveStyledButton(buttons[choice], 340 + Mod(index - 1, grid.Columns) * (grid.Width + 6),
                        y + ((index - 1) // grid.Columns) * (buttonHeight + 6), grid.Width, buttonHeight)
                y += grid.Height
                pickers[field.Id] := {Field: field, Edit: edit, Buttons: buttons}
            }
        }
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        feedback := panel.Add("Text", "x28 y" y " w624 h66 BackgroundTrans +Wrap", "")
        y += 76
        save := AddStyledButton(panel, 28, y, 196, 44, "Save settings", SendNativeMacroPanelCommand.Bind("save"))
        save.Enabled := false
        extra := 0
        if link.PanelSpec.ExtraAction != ""
        {
            extra := AddStyledButton(panel, 242, y, 196, 44, link.PanelSpec.ExtraAction, SendNativeMacroPanelCommand.Bind("extra"))
            extra.Enabled := false
        }
        close := AddStyledButton(panel, 456, y, 196, 44, "Close", CloseNativeMacroPanel)
        ; Reflow all native actions together at the selected text size.
        buttons := [save]
        if IsObject(extra)
            buttons.Push(extra)
        buttons.Push(close)
        buttonHeight := 44, stackButtons := false
        for button in buttons
        {
            extent := MeasureAccessibleSingleLineText(button, button.Text)
            buttonHeight := Max(buttonHeight, extent.Height + 12)
            stackButtons := stackButtons || extent.Width + 20 > 196
        }
        for index, button in buttons
        {
            bx := stackButtons ? 28 : (index = buttons.Length ? 456 : (index = 1 ? 28 : 242))
            by := stackButtons ? y + (index - 1) * (buttonHeight + 8) : y
            MoveStyledButton(button, bx, by, stackButtons ? 624 : 196, buttonHeight)
        }
        required := y + (stackButtons ? buttons.Length * (buttonHeight + 8) - 8 : buttonHeight) + 24
        panel.NativePromptHeight := required
        panel.NativePromptBackground.Move(, , , required - 4)
        body := []
        status.GetPos(, &statusY)
        for control in panel
        {
            control.GetPos(, &controlY)
            if controlY > statusY
                body.Push(control)
        }
        NativeMacroPanel := {Gui: panel, Link: link, Status: status, Feedback: feedback,
            Body: body, Edits: edits, Pickers: pickers, Save: save, Extra: extra, Loaded: false, Waiting: link.PanelSerial,
            PendingAction: "", PendingSince: A_TickCount}
        panel.OnEvent("Escape", CloseNativeMacroPanel)
        panel.OnEvent("Close", CloseNativeMacroPanel)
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
        MsgBox("Could not open this macro's native panel. Stop and run the macro again.", "Macro Manager", "Icon!")
    }
}

CloseNativeMacroPanel(*)
{
    global NativeMacroPanel
    SetTimer(RefreshNativeMacroPanel, 0)
    if !IsObject(NativeMacroPanel)
        return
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
    if !IsObject(view)
    {
        if A_TickCount - panel.PendingSince > 10000
            panel.Feedback.Text := "Waiting for macro status. Close and reopen, or Stop and Run if needed."
        panel.Save.Enabled := false
        if IsObject(panel.Extra)
            panel.Extra.Enabled := false
        SetNativeMacroPanelFieldsEnabled(panel, false)
        return
    }
    if NativeMacroPanel != panel
        return
    UpdateNativeMacroPanelStatus(panel, view.Status)
    if view.Ack < panel.Waiting
    {
        if A_TickCount - panel.PendingSince > 10000
            panel.Feedback.Text := "Macro has not acknowledged the request. Close, or Stop and Run if needed."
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
                if panel.Pickers.Has(id) && panel.Pickers[id].Field.Kind = "quick-key-pages"
                {
                    picker := panel.Pickers[id]
                    plan := ParseMacroQuickKeyPlan(edit.Value)
                    if !panel.Loaded || picker.Page < 1 || picker.Page > plan.Pages.Length
                        picker.Page := plan.Start
                    picker.Direction := 0
                }
            }
        panel.Loaded := true
        action := panel.PendingAction
        panel.PendingAction := ""
        if panel.Feedback.Text != view.Message
            panel.Feedback.Text := view.Message
        if action = "extra" && view.Message = "Opened"
        {
            CloseNativeMacroPanel()
            return
        }
    }
    SetNativeMacroPanelFieldsEnabled(panel, true)
    panel.Save.Enabled := true
    if IsObject(panel.Extra)
        panel.Extra.Enabled := true
}

SendNativeMacroPanelCommand(action, *)
{
    global NativeMacroPanel
    if !IsObject(NativeMacroPanel)
        return
    panel := NativeMacroPanel, link := panel.Link
    if !panel.Loaded || panel.PendingAction != "" || !MacroSessionLinkAlive(link)
        return
    if action != "save" && action != "extra"
        return
    if link.PanelSerial >= 999999999
        return
    if action = "save"
        for field in link.PanelSpec.Fields
        {
            if panel.Pickers.Has(field.Id) && field.Kind = "quick-key-pages"
                && panel.Pickers[field.Id].Direction
            {
                panel.Feedback.Text := "Choose a page-switch key or cancel the assignment before saving."
                return
            }
            value := panel.Edits[field.Id].Value
            if field.Kind = "quick-key-pages"
            {
                plan := ParseMacroQuickKeyPlan(value)
                if !IsObject(plan) || !IsObject(MacroQuickKeyRoute(plan))
                {
                    panel.Feedback.Text := "Connect every selected page using its navigation keys before saving."
                    return
                }
            }
            else if !NativeMacroPanelText(value, 80)
            {
                panel.Feedback.Text := "Use single-line values (up to 80 characters)."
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
        if action = "save"
            for id, edit in panel.Edits
                IniWrite(edit.Value, path, "Values", id)
        ; Publish only a complete request; don't overwrite an unacknowledged
        ; command even if the user closes and reopens this panel.
        FileMove(path, link.Folder "\panel-command.ini", true)
        link.PanelSerial := serial
        panel.Waiting := serial
        panel.PendingAction := action
        panel.PendingSince := A_TickCount
        panel.Feedback.Text := "Waiting for macro..."
        panel.Save.Enabled := false
        if IsObject(panel.Extra)
            panel.Extra.Enabled := false
        SetNativeMacroPanelFieldsEnabled(panel, false)
    }
    catch
        panel.Feedback.Text := "Could not send the request. Try again."
}

; Page plan wire format: start index|prev,next,ordered digits|...
; '-' represents an unassigned navigation key or empty selection.
MacroQuickKeyEmptyPage()
{
    return {Prev: "-", Next: "-", Keys: "-"}
}

ParseMacroQuickKeyPlan(value)
{
    if StrLen(value) > 2000 || !RegExMatch(value, "^[1-9][0-9]*\|[-0-9,|]+$")
        return 0
    parts := StrSplit(value, "|")
    start := parts.RemoveAt(1) + 0
    if start < 1 || start > parts.Length
        return 0
    pages := []
    for index, part in parts
    {
        bits := StrSplit(part, ",")
        if bits.Length != 3
            return 0
        prevKey := bits[1], nextKey := bits[2], keys := bits[3]
        if !RegExMatch(prevKey, "^[-0-9]$") || !RegExMatch(nextKey, "^[-0-9]$")
            || !RegExMatch(keys, "^(-|[0-9]{1,10})$")
            || (prevKey != "-" && prevKey == nextKey)
            || (index = 1 && prevKey != "-") || (index = parts.Length && nextKey != "-")
            return 0
        if keys != "-"
        {
            seen := Map()
            for digit in StrSplit(keys)
            {
                if seen.Has(digit) || digit == prevKey || digit == nextKey
                    return 0
                seen[digit] := true
            }
        }
        pages.Push({Prev: prevKey, Next: nextKey, Keys: keys})
    }
    return {Start: start, Pages: pages}
}

FormatMacroQuickKeyPlan(plan)
{
    value := String(plan.Start)
    for page in plan.Pages
        value .= "|" page.Prev "," page.Next "," page.Keys
    return value
}

MacroQuickKeyPageLabel(plan, pageIndex)
{
    number := pageIndex - plan.Start + 1
    return "Page " number (pageIndex = plan.Start ? " (start)" : "")
}

; Toggle action digits or assign a direction, creating an adjacent page only
; when the user supplies its navigation key. A digit cannot play two roles.
EditMacroQuickKeyPlan(plan, index, digit, direction := 0)
{
    if !RegExMatch(digit, "^[0-9]$") || index < 1 || index > plan.Pages.Length
        return 0
    page := plan.Pages[index]
    if !direction
    {
        if digit == page.Prev || digit == page.Next
            return 0
        keys := page.Keys = "-" ? "" : page.Keys
        keys := InStr(keys, digit, true) ? StrReplace(keys, digit, "", true) : keys digit
        page.Keys := keys == "" ? "-" : keys
        return index
    }
    if direction != -1 && direction != 1
        return 0
    if digit == (direction < 0 ? page.Next : page.Prev)
        return 0
    if page.Keys != "-"
    {
        keys := StrReplace(page.Keys, digit, "", true)
        page.Keys := keys == "" ? "-" : keys
    }
    if direction < 0
    {
        page.Prev := digit
        if index = 1
        {
            plan.Pages.InsertAt(1, MacroQuickKeyEmptyPage())
            plan.Start += 1
            return 1
        }
        return index - 1
    }
    page.Next := digit
    if index = plan.Pages.Length
        plan.Pages.Push(MacroQuickKeyEmptyPage())
    return index + 1
}

; Construct a complete, deterministic traversal before sending any input.
; Begin at the start page, visit each selected page once, and return to start
; when the configured reverse links permit it. Try either direction first.
MacroQuickKeyRoute(plan)
{
    low := plan.Start, high := plan.Start
    for index, page in plan.Pages
        if page.Keys != "-"
            low := Min(low, index), high := Max(high, index)
    for targets in [low = plan.Start ? [high] : high = plan.Start ? [low] : [high, low],
        low = plan.Start ? [high] : high = plan.Start ? [low] : [low, high]]
    {
        steps := [], visited := Map(), current := plan.Start, valid := true
        AppendMacroQuickKeyActions(plan, current, steps, visited)
        for target in targets
        {
            while current != target
            {
                direction := target > current ? 1 : -1
                key := direction > 0 ? plan.Pages[current].Next : plan.Pages[current].Prev
                if key = "-"
                {
                    valid := false
                    break
                }
                steps.Push({Page: current, Key: key, Navigation: true})
                current += direction
                AppendMacroQuickKeyActions(plan, current, steps, visited)
            }
            if !valid
                break
        }
        if !valid
            continue
        ; Only append a return leg if the whole return is available.
        returnSteps := [], finalPage := current
        while current != plan.Start
        {
            direction := current < plan.Start ? 1 : -1
            key := direction > 0 ? plan.Pages[current].Next : plan.Pages[current].Prev
            if key = "-"
                break
            returnSteps.Push({Page: current, Key: key, Navigation: true})
            current += direction
        }
        if current = plan.Start
            for step in returnSteps
                steps.Push(step)
        return {Steps: steps, End: current = plan.Start ? current : finalPage}
    }
    return 0
}

AppendMacroQuickKeyActions(plan, index, steps, visited)
{
    if visited.Has(index)
        return
    visited[index] := true
    keys := plan.Pages[index].Keys
    if keys != "-"
        for digit in StrSplit(keys)
            steps.Push({Page: index, Key: digit, Navigation: false})
}


; The paged picker is generic: its hidden edit is only the existing IPC
; backing value. No redundant text field is presented to the player.
AddNativeMacroPages(panel, field, &y)
{
    global ButtonFaces
    y += 18
    edit := panel.Add("Edit", "x28 y" y " w1 h1 Hidden Limit2000", "1|-,-,-")
    edit.Enabled := false
    SetAccessibleTextFont(panel, "s11 Bold cC5A45C", LauncherThemeFont())
    heading := panel.Add("Text", "x28 y" y " w624 Center BackgroundTrans +Wrap", field.Label " - Page 1")
    hh := Max(MeasureAccessibleWrappedText(heading, field.Label " - Page -999 (login page)", 624),
        MeasureAccessibleWrappedText(heading, "Choose PREVIOUS page key", 624),
        MeasureAccessibleWrappedText(heading, "Choose NEXT page key", 624)) + 4
    heading.Move(, , , hh)
    y += hh + 6
    SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
    help := panel.Add("Text", "x28 y" y " w624 Center BackgroundTrans +Wrap", "")
    height := 0
    for sample in ["Click quick keys to select actions such as auto-potting, mounting, or other in-game actions. Use the arrows to browse pages; assign the in-game page-switch key when prompted." Chr(10) "Click a marked < or > slot to change its page-switch key.",
        "Which number opens Page -999 in-game from Page -999?" Chr(10) "Click that number below. It switches pages instead of performing an action.",
        "Which number opens Page -999 in-game from Page -999?" Chr(10) "Choose a replacement, or cancel to keep key 0.",
        "Click quick keys to select actions such as auto-potting, mounting, or other in-game actions. Use the arrows to browse pages; assign the in-game page-switch key when prompted." Chr(10) "Use Assign previous/next page key to set a missing in-game direction."]
        height := Max(height, MeasureAccessibleWrappedText(help, sample, 624))
    help.Move(, , , height + 6)
    y += height + 14
    buttons := Map(), minSize := 48
    for digit in StrSplit("1234567890")
    {
        button := AddStyledButton(panel, 28, y, 60, 60, digit, ClickNativeMacroPageSlot.Bind(field.Id, digit))
        face := ButtonFaces[button.Hwnd]
        face.QuickKeySlot := true
        face.QuickKeySelected := false
        face.NoAccessibleDownfit := true
        face.AccessibleWrappedButton := true
        extent := MeasureAccessibleSingleLineText(button, "#10")
        minSize := Max(minSize, extent.Width + 12, extent.Height * 2 + 12)
        button.Enabled := false
        buttons[digit] := button
    }
    previous := AddStyledButton(panel, 28, y, 56, 44, "<", ChooseNativeMacroPageDirection.Bind(field.Id, -1))
    nextButton := AddStyledButton(panel, 596, y, 56, 44, ">", ChooseNativeMacroPageDirection.Bind(field.Id, 1))
    arrowExtent := MeasureAccessibleSingleLineText(previous, "<")
    arrowWidth := Max(44, arrowExtent.Width + 16)
    arrowHeight := Max(44, arrowExtent.Height + 12)
    grid := NativeMacroPagedGridPlan(minSize, arrowWidth)
    startX := 28 + (624 - (grid.Columns * grid.Size + (grid.Columns - 1) * 6)) // 2
    for index, digit in StrSplit("1234567890")
        MoveStyledButton(buttons[digit], startX + Mod(index - 1, grid.Columns) * (grid.Size + 6),
            y + ((index - 1) // grid.Columns) * (grid.Size + 6), grid.Size, grid.Size)
    arrowY := y + (grid.Height - arrowHeight) // 2
    MoveStyledButton(previous, 28, arrowY, arrowWidth, arrowHeight)
    MoveStyledButton(nextButton, 652 - arrowWidth, arrowY, arrowWidth, arrowHeight)
    y += grid.Height + 12
    ; Contextual controls share one fixed area so the grid never jumps.
    home := AddStyledButton(panel, 28, y, 624, 36, "Assign previous page key", AssignMissingNativeMacroPageDirection.Bind(field.Id, -1))
    nextAssign := AddStyledButton(panel, 352, y, 300, 36, "Assign next page key", AssignMissingNativeMacroPageDirection.Bind(field.Id, 1))
    cancel := AddStyledButton(panel, 28, y, 300, 36, "Cancel assignment", CancelNativeMacroPageDirection.Bind(field.Id))
    clear := AddStyledButton(panel, 352, y, 300, 36, "Remove previous key", ClearNativeMacroPageLink.Bind(field.Id))
    footerHeight := 36, clearWidth := 0
    for sample in ["Remove previous key", "Remove next key", "Assign previous page key", "Assign next page key"]
    {
        extent := MeasureAccessibleSingleLineText(clear, sample)
        clearWidth := Max(clearWidth, extent.Width + 20)
        footerHeight := Max(footerHeight, extent.Height + 12)
    }
    extent := MeasureAccessibleSingleLineText(cancel, cancel.Text)
    cancelWidth := Max(extent.Width + 20, clearWidth)
    footerHeight := Max(footerHeight, extent.Height + 12,
        MeasureAccessibleSingleLineText(home, home.Text).Height + 12)
    stackFooter := clearWidth + cancelWidth + 12 > 624
    if stackFooter
    {
        MoveStyledButton(cancel, 28, y, 624, footerHeight)
        MoveStyledButton(clear, 28, y + footerHeight + 6, 624, footerHeight)
    }
    else
    {
        clearWidth := Min(Max(300, clearWidth), 612 - cancelWidth)
        MoveStyledButton(cancel, 28, y, 612 - clearWidth, footerHeight)
        MoveStyledButton(clear, 652 - clearWidth, y, clearWidth, footerHeight)
    }
    footerBlock := stackFooter ? 2 * footerHeight + 6 : footerHeight
    cancel.GetPos(&cx, &cy, &cw, &ch)
    clear.GetPos(&nx, &ny, &nw, &nh)
    MoveStyledButton(home, cx, cy, cw, ch)
    MoveStyledButton(nextAssign, nx, ny, nw, nh)
    home.Visible := false
    nextAssign.Visible := false
    cancel.Visible := false
    clear.Visible := false
    y += footerBlock + 26
    return {Field: field, Edit: edit, Buttons: buttons, Heading: heading, Help: help,
        Previous: previous, Next: nextButton, AssignPrevious: home, AssignNext: nextAssign,
        Cancel: cancel, Clear: clear, Page: 1, Direction: 0}
}

NativeMacroPagedGridPlan(minSize, arrowWidth)
{
    available := 624 - 2 * (arrowWidth + 10)
    columns := Max(1, Min(5, Floor((available + 6) / (minSize + 6))))
    size := Floor((available - (columns - 1) * 6) / columns)
    return {Columns: columns, Size: size, Height: Ceil(10 / columns) * (size + 6) - 6}
}

GetNativeMacroPages(id)
{
    global NativeMacroPanel
    if !IsObject(NativeMacroPanel) || !NativeMacroPanel.Loaded
        || NativeMacroPanel.PendingAction != "" || !NativeMacroPanel.Pickers.Has(id)
        return 0
    picker := NativeMacroPanel.Pickers[id]
    return picker.Field.Kind = "quick-key-pages" && picker.Edit.Enabled ? picker : 0
}

NativeMacroPagePrompt(plan, index, direction, label)
{
    page := plan.Pages[index]
    current := index - plan.Start + 1
    if !direction
    {
        detail := "Click a marked < or > slot to change its page-switch key."
        if (index > 1 && page.Prev = "-") || (index < plan.Pages.Length && page.Next = "-")
            detail := "Use Assign previous/next page key to set a missing in-game direction."
        heading := label " - Page " current
        if index = plan.Start
            heading .= " (login page)"
        help := "Click quick keys to select actions such as auto-potting, mounting, or other in-game actions. Use the arrows to browse pages; assign the in-game page-switch key when prompted."
        help .= Chr(10) detail
        return {Heading: heading, Help: help}
    }
    key := direction < 0 ? page.Prev : page.Next
    heading := direction < 0 ? "Choose PREVIOUS page key" : "Choose NEXT page key"
    help := "Which number opens Page " (current + direction) " in-game from Page " current "?"
    if key = "-"
        detail := "Click that number below. It switches pages instead of performing an action."
    else
        detail := "Choose a replacement, or cancel to keep key " key "."
    help .= Chr(10) detail
    return {Heading: heading, Help: help}
}

NativeMacroPageArrowTarget(plan, index, direction)
{
    target := index + direction
    return target >= 1 && target <= plan.Pages.Length ? target : 0
}

NativeMacroPageSlotState(page, digit, assigning)
{
    position := page.Keys = "-" ? 0 : InStr(page.Keys, digit, true)
    direction := digit == page.Prev ? -1 : digit == page.Next ? 1 : 0
    if assigning
        return {Label: digit (direction ? Chr(10) (direction < 0 ? "<" : ">") : ""),
            Selected: direction = assigning, Allowed: direction != -assigning}
    return {Label: digit (direction ? Chr(10) (direction < 0 ? "<" : ">") : position ? Chr(10) "#" position : ""),
        Selected: !!(position || direction), Allowed: true}
}

RefreshNativeMacroPages(picker, enabled)
{
    global ButtonFaces
    plan := ParseMacroQuickKeyPlan(picker.Edit.Value)
    if !IsObject(plan)
        return
    if picker.Page < 1 || picker.Page > plan.Pages.Length
        picker.Page := plan.Start
    page := plan.Pages[picker.Page]
    prompt := NativeMacroPagePrompt(plan, picker.Page, picker.Direction, picker.Field.Label)
    if picker.Heading.Text != prompt.Heading
        picker.Heading.Text := prompt.Heading
    if picker.Help.Text != prompt.Help
        picker.Help.Text := prompt.Help
    for digit, button in picker.Buttons
    {
        state := NativeMacroPageSlotState(page, digit, picker.Direction)
        face := ButtonFaces[button.Hwnd]
        allowed := enabled && state.Allowed
        changed := button.Text != state.Label || face.QuickKeySelected != state.Selected || button.Enabled != !!allowed
        if changed
        {
            button.Text := state.Label
            face.QuickKeySelected := state.Selected
            button.Enabled := !!allowed
            DllCall("InvalidateRect", "Ptr", button.Hwnd, "Ptr", 0, "Int", 0)
        }
    }
    for direction, arrow in Map(-1, picker.Previous, 1, picker.Next)
    {
        face := ButtonFaces[arrow.Hwnd]
        active := picker.Direction = direction
        if !face.HasOwnProp("MacroSelected") || face.MacroSelected != active
        {
            face.MacroSelected := active
            DllCall("InvalidateRect", "Ptr", arrow.Hwnd, "Ptr", 0, "Int", 0)
        }
        arrow.Enabled := enabled && (!picker.Direction || active)
    }
    assigning := picker.Direction != 0
    hasKey := assigning && (picker.Direction < 0 ? page.Prev : page.Next) != "-"
    missingPrevious := !assigning && picker.Page > 1 && page.Prev = "-"
    missingNext := !assigning && picker.Page < plan.Pages.Length && page.Next = "-"
    picker.AssignPrevious.Visible := missingPrevious
    picker.AssignPrevious.Enabled := enabled && missingPrevious
    picker.AssignNext.Visible := missingNext
    picker.AssignNext.Enabled := enabled && missingNext
    picker.Cancel.Visible := assigning
    picker.Cancel.Enabled := enabled && assigning
    picker.Clear.Visible := hasKey
    picker.Clear.Enabled := enabled && hasKey
    if hasKey
    {
        caption := picker.Direction < 0 ? "Remove previous key" : "Remove next key"
        if picker.Clear.Text != caption
        {
            picker.Clear.Text := caption
            DllCall("InvalidateRect", "Ptr", picker.Clear.Hwnd, "Ptr", 0, "Int", 0)
        }
    }
}

ChooseNativeMacroPageDirection(id, direction, *)
{
    picker := GetNativeMacroPages(id)
    if !IsObject(picker)
        return
    if picker.Direction
        picker.Direction := 0
    else
    {
        plan := ParseMacroQuickKeyPlan(picker.Edit.Value)
        target := NativeMacroPageArrowTarget(plan, picker.Page, direction)
        if target
            picker.Page := target
        else
            picker.Direction := direction
    }
    RefreshNativeMacroPages(picker, true)
}

CancelNativeMacroPageDirection(id, *)
{
    picker := GetNativeMacroPages(id)
    if !IsObject(picker)
        return
    picker.Direction := 0
    RefreshNativeMacroPages(picker, true)
}

ClickNativeMacroPageSlot(id, digit, *)
{
    global NativeMacroPanel
    picker := GetNativeMacroPages(id)
    if !IsObject(picker)
        return
    plan := ParseMacroQuickKeyPlan(picker.Edit.Value)
    if !IsObject(plan)
        return
    if !picker.Direction
    {
        page := plan.Pages[picker.Page]
        direction := digit == page.Prev ? -1 : digit == page.Next ? 1 : 0
        if direction
        {
            picker.Direction := direction
            RefreshNativeMacroPages(picker, true)
            return
        }
    }
    target := EditMacroQuickKeyPlan(plan, picker.Page, digit, picker.Direction)
    if !target
        return
    value := FormatMacroQuickKeyPlan(plan)
    if !IsObject(ParseMacroQuickKeyPlan(value))
    {
        NativeMacroPanel.Feedback.Text := "Quick-key configuration is too large."
        return
    }
    picker.Edit.Value := value
    picker.Page := target
    picker.Direction := 0
    RefreshNativeMacroPages(picker, true)
}

AssignMissingNativeMacroPageDirection(id, direction, *)
{
    picker := GetNativeMacroPages(id)
    if !IsObject(picker) || picker.Direction
        return
    plan := ParseMacroQuickKeyPlan(picker.Edit.Value)
    if !IsObject(plan) || !NativeMacroPageArrowTarget(plan, picker.Page, direction)
        return
    page := plan.Pages[picker.Page]
    if (direction < 0 ? page.Prev : page.Next) != "-"
        return
    picker.Direction := direction
    RefreshNativeMacroPages(picker, true)
}

ClearNativeMacroPageLink(id, *)
{
    picker := GetNativeMacroPages(id)
    if !IsObject(picker) || !picker.Direction
        return
    plan := ParseMacroQuickKeyPlan(picker.Edit.Value)
    if !IsObject(plan)
        return
    page := plan.Pages[picker.Page]
    if picker.Direction < 0
        page.Prev := "-"
    else
        page.Next := "-"
    picker.Edit.Value := FormatMacroQuickKeyPlan(plan)
    picker.Direction := 0
    RefreshNativeMacroPages(picker, true)
}
