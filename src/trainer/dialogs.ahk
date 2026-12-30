; Native launcher-owned Trainer dialogs. Use the existing parchment resource,
; modal backdrop, fonts, button painter and nested gold property editors.

CTParchmentPrompt(owner, title, width, height)
{
    popup := CreateGoldNativePrompt(owner, "tes3np - " title, width, height)
    try
    {
        popup.TrainerParchment := popup.Add("Picture", "x0 y0 w" width " h" height,
            A_ScriptDir "\assets\controls\scroll-panel.png")
        return popup
    }
    catch
    {
        CloseGoldNativePrompt(popup)
        throw
    }
}

CTParchmentResize(popup, height)
{
    popup.NativePromptHeight := height
    popup.NativePromptBackground.Move(, , , height - 4)
    popup.TrainerParchment.Move(, , , height)
}

CTDialogTitle(popup, title, width, y := 45)
{
    global LauncherMorrowindFont
    SetAccessibleTextFont(popup, "s23 Bold c241408", LauncherMorrowindFont)
    h := 42 + AddGoldPromptCopy(popup, 42, y, width - 84, 42, title, true)
    return y + h + 12
}

CTDialogCopy(popup, text, x, y, width, size := 12, center := false)
{
    global LauncherMorrowindFont
    SetAccessibleTextFont(popup, "s" size " Norm c241408", LauncherMorrowindFont)
    control := AddGoldPromptText(popup, "x" x " y" y " w" width " BackgroundTrans +Wrap", text, center)
    h := Max(26, MeasureAccessibleWrappedText(control, text, width) + 6)
    control.Move(, , , h)
    return {Control: control, Height: h}
}

CTDialogField(popup, label, value, y, width, limit := 48, suffix := "", readOnly := false)
{
    global LauncherMorrowindFont
    labelWidth := Floor((width - 96) * 0.49)
    left := 48, x := left + labelWidth + 12, right := width - 48
    copy := CTDialogCopy(popup, label, left, y, labelWidth, 12)
    SetAccessibleTextFont(popup, "s13 Norm c382314", LauncherThemeFont())
    input := AddThemedEdit(popup, "x" x " y" y " w" (right - x) " h30 Limit" limit " -Multi" (readOnly ? " +ReadOnly" : ""))
    input.Value := value
    h := Max(32, MeasureAccessibleSingleLineText(input, "Ag").Height + 10)
    input.Move(, , , h)
    if suffix != ""
    {
        SetAccessibleTextFont(popup, "s11 Norm c241408", LauncherMorrowindFont)
        unit := AddGoldPromptText(popup, "x" x " y" y " w100 h" h " BackgroundTrans", suffix)
        ext := MeasureAccessibleSingleLineText(unit, suffix)
        unitWidth := Max(50, ext.Width + 8)
        input.Move(, , Max(64, right - x - unitWidth - 6))
        unit.Move(right - unitWidth, y + Max(0, (h - ext.Height) // 2), unitWidth, ext.Height + 4)
    }
    return {Edit: input, Next: y + Max(h, copy.Height) + 7}
}

CTDialogFooter(popup, y, width, definitions)
{
    global ButtonFaces
    count := definitions.Length, gap := 12, w := Floor((width - 96 - (count - 1) * gap) / count)
    buttons := [], height := 36
    for index, definition in definitions
    {
        button := AddStyledButton(popup, 48 + (index - 1) * (w + gap), y, w, height, definition[1], definition[2])
        ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
        ButtonFaces[button.Hwnd].DeferredAction := true
        height := Max(height, MeasureAccessibleWrappedText(button, definition[1], w - 12) + 12)
        buttons.Push(button)
    }
    for button in buttons
    {
        button.GetPos(&bx, &by, &bw)
        MoveStyledButton(button, bx, by, bw, height)
    }
    return y + height
}

CTDialogShow(context, height)
{
    gui := context.Gui
    CTParchmentResize(gui, height)
    context.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", context.Owner.Hwnd)
    DllCall("EnableWindow", "Ptr", context.Owner.Hwnd, "Int", 0)
    gui.OnEvent("Close", CTDialogClose.Bind(context))
    gui.OnEvent("Escape", CTDialogClose.Bind(context))
    ShowGoldNativePrompt(gui)
}

CTDialogClose(context, *)
{
    if context.Closed
        return
    context.Closed := true
    if context.HasOwnProp("ListEditor") && IsObject(context.ListEditor)
        CloseNativeMacroListEditor(context)
    if context.ParentWasEnabled && DllCall("IsWindow", "Ptr", context.Owner.Hwnd)
        DllCall("EnableWindow", "Ptr", context.Owner.Hwnd, "Int", 1)
    CloseGoldNativePrompt(context.Gui)
}

CTDialogError(context, message)
{
    if !context.Closed
    {
        context.Gui.Opt("+OwnDialogs")
        MsgBox(message, "Character Trainer", "Icon!")
    }
}

CTDialogRequireIdle(context)
{
    if context.Closed || !context.CanEdit.Call()
        throw Error("Stop the active Trainer and wait for it to finish.")
}

CTDialogBuildQuickGrid(context, y, width)
{
    global ButtonFaces, LauncherMorrowindFont
    popup := context.Gui, inner := width - 96
    SetAccessibleTextFont(popup, "s15 Bold c241408", LauncherMorrowindFont)
    heading := AddGoldPromptText(popup, "x48 y" y " w" inner " h30 BackgroundTrans", "", true)
    y += Max(32, MeasureAccessibleSingleLineText(heading, "Quick Keys - Page 100").Height + 8)
    copy := CTDialogCopy(popup, CTDraftGridState(context.Draft).Help, 48, y, inner, 11, true)
    help := copy.Control
    y += copy.Height + 10
    slots := [], size := 54
    Loop 10
    {
        button := AddStyledButton(popup, 48, y, size, size, "", CTDialogGridAction.Bind(context, "slot" A_Index))
        face := ButtonFaces[button.Hwnd]
        face.SquareSlot := true, face.SquareSelected := false, face.AccessibleWrappedButton := true
        size := Max(size, MeasureAccessibleSingleLineText(button, "#10").Width + 14,
            MeasureAccessibleSingleLineText(button, "Ag").Height * 2 + 12)
        slots.Push(button)
    }
    gap := 8, gridWidth := size * 5 + gap * 4
    if gridWidth + 104 > inner
        throw Error("Trainer Quick Keys cannot fit the selected text size.")
    start := (width - gridWidth) // 2
    for index, button in slots
        MoveStyledButton(button, start + Mod(index - 1, 5) * (size + gap),
            y + ((index - 1) // 5) * (size + gap), size, size)
    sideY := y + size - 17
    left := AddStyledButton(popup, 48, sideY, 38, 38, "<", CTDialogGridAction.Bind(context, "left"))
    right := AddStyledButton(popup, width - 86, sideY, 38, 38, ">", CTDialogGridAction.Bind(context, "right"))
    y += size * 2 + gap + 12
    w := (inner - 12) // 2
    previous := AddStyledButton(popup, 48, y, w, 35, "(<) Assign Previous", CTDialogGridAction.Bind(context, "previous"))
    next := AddStyledButton(popup, 60 + w, y, w, 35, "Assign Next (>)", CTDialogGridAction.Bind(context, "next"))
    h := Max(35, MeasureAccessibleWrappedText(previous, "Remove previous key", w - 12) + 12,
        MeasureAccessibleWrappedText(next, "Assign Next (>)", w - 12) + 12)
    MoveStyledButton(previous, 48, y, w, h), MoveStyledButton(next, 60 + w, y, w, h)
    ButtonFaces[previous.Hwnd].AccessibleWrappedButton := true
    ButtonFaces[next.Hwnd].AccessibleWrappedButton := true
    context.Grid := {Heading: heading, Help: help, Slots: slots, Left: left, Right: right, Previous: previous, Next: next}
    CTDialogRefreshGrid(context)
    return y + h + 16
}

CTDialogRefreshGrid(context)
{
    global ButtonFaces
    state := CTDraftGridState(context.Draft), grid := context.Grid
    grid.Heading.Text := state.Heading, grid.Help.Text := state.Help
    for index, slot in state.Slots
    {
        button := grid.Slots[index]
        button.Text := slot.Digit (slot.Marker != "" ? Chr(10) slot.Marker : "")
        ButtonFaces[button.Hwnd].SquareSelected := slot.Selected
        button.Enabled := slot.Enabled
        DllCall("InvalidateRect", "Ptr", button.Hwnd, "Ptr", 0, "Int", 0)
    }
    grid.Left.Enabled := state.Previous, grid.Right.Enabled := state.Next
    grid.Previous.Text := state.PreviousCaption, grid.Previous.Enabled := state.AssignPrevious
    grid.Next.Text := state.NextCaption, grid.Next.Enabled := state.AssignNext
    SetBookControlVisible(grid.Next, state.ShowNext)
}

CTDialogGridAction(context, action, *)
{
    try
    {
        CTDialogRequireIdle(context)
        CTDraftGridAction(context.Draft, action)
        CTDialogRefreshGrid(context)
    }
    catch as err
        CTDialogError(context, err.Message)
}

CTDialogReadFields(context, requireName := false)
{
    edits := context.Edits
    CTDraftSetFields(context.Draft, edits["name"].Value, edits["key"].Value,
        edits["interval"].Value, edits["first"].Value, edits["gap"].Value, edits["reboot"].Value, requireName)
}

CTOpenTrainerEditor(owner, snapshot, id, canEdit, changed, labels := 0)
{
    if !canEdit.Call()
        throw Error("Stop the active Trainer before editing.")
    draft := CTDraftOpen(snapshot, id)
    width := 680, popup := CTParchmentPrompt(owner, id ? "Edit Trainer" : "Create Trainer", width, 720)
    context := {Gui: popup, Owner: owner, Draft: draft, CanEdit: canEdit, Changed: changed,
        Labels: labels, Edits: Map(), ListEditor: 0, Closed: false, ParentWasEnabled: false}
    try
    {
        y := CTDialogTitle(popup, id ? "Edit Trainer" : "Create Trainer", width)
        field := CTDialogField(popup, "Trainer Name", draft.Name, y, width)
        context.Edits["name"] := field.Edit
        y := CTDialogBuildQuickGrid(context, field.Next + 6, width)
        for definition in [["key", "Fishing key", draft.Key, 32, ""],
            ["interval", "Repeat until stopped intervals", draft.Timings["FishingSeconds"], 3, "seconds"],
            ["first", "First action wait", draft.Timings["FirstPotionMs"], 5, "ms"],
            ["gap", "Quick Key gap", draft.Timings["PotionGapMs"], 5, "ms"],
            ["reboot", "Reboot every", draft.Timings["MaintenanceMinutes"], 4, "minutes"]]
        {
            field := CTDialogField(popup, definition[2], definition[3], y, width, definition[4], definition[5])
            context.Edits[definition[1]] := field.Edit, y := field.Next
        }
        y := CTDialogFooter(popup, y + 14, width, [["Save Trainer", CTDialogSaveTrainer.Bind(context)],
            ["Action List", CTOpenTrainerActionList.Bind(context)], ["Cancel", CTDialogClose.Bind(context)]])
        CTDialogShow(context, y + 45)
        return context
    }
    catch
    {
        CTDialogClose(context)
        throw
    }
}

CTDialogSaveTrainer(context, *)
{
    try
    {
        CTDialogRequireIdle(context)
        CTDialogReadFields(context, true)
        record := CTDraftRecord(context.Draft)
        saved := CTStorageSaveRecord(context.Draft.Snapshot, record, context.Draft.Creating)
        context.Gui.Opt("+OwnDialogs")
        MsgBox("Trainer saved.", "Character Trainer", "Iconi")
        CTDialogClose(context)
        context.Changed.Call(saved, record.Id)
    }
    catch as err
        CTDialogError(context, err.Message)
}

; Settings retains the existing chord grammar (including Win). Set opens a
; standard text-entry prompt rather than narrowing the accepted key syntax.
CTOpenTrainerSettings(owner, snapshot, canEdit, changed)
{
    if !canEdit.Call()
        throw Error("Stop the active Trainer before changing settings.")
    width := 600, popup := CTParchmentPrompt(owner, "Trainer Settings", width, 460)
    context := {Gui: popup, Owner: owner, Snapshot: snapshot, CanEdit: canEdit, Changed: changed,
        Edits: Map(), Closed: false, ParentWasEnabled: false}
    try
    {
        y := CTDialogTitle(popup, "Trainer Settings", width)
        header := CTDialogCopy(popup, "Hotkeys", 48, y, width - 96, 16)
        y += header.Height + 10
        for definition in [["toggle", "Start / Pause", snapshot.Toggle], ["restart", "Full Restart", snapshot.Restart]]
        {
            field := CTDialogField(popup, definition[2], definition[3], y, width - 100, 48, "", true)
            context.Edits[definition[1]] := field.Edit
            button := AddStyledButton(popup, width - 140, y, 92, 32, "Set...", CTDialogSetHotkey.Bind(context, definition[1]))
            y := Max(field.Next, y + 38)
        }
        header := CTDialogCopy(popup, "Logs", 48, y + 10, width - 96, 16)
        y += header.Height + 20
        y := CTDialogFooter(popup, y, width, [["Open Logs", CTDialogOpenLogs.Bind(context)],
            ["Clear Logs", CTDialogClearLogs.Bind(context)]])
        y := CTDialogFooter(popup, y + 30, width, [["Save Settings", CTDialogSaveSettings.Bind(context)],
            ["Cancel", CTDialogClose.Bind(context)]])
        CTDialogShow(context, y + 45)
        return context
    }
    catch
    {
        CTDialogClose(context)
        throw
    }
}

CTDialogSetHotkey(context, id, *)
{
    try
    {
        CTDialogRequireIdle(context)
        context.Gui.Opt("+OwnDialogs")
        result := InputBox("Enter a key or chord (for example F8 or Ctrl+F8).", "Set Trainer hotkey", "w400 h145", context.Edits[id].Value)
        if result.Result = "OK"
            context.Edits[id].Value := Trim(result.Value)
    }
    catch as err
        CTDialogError(context, err.Message)
}

CTDialogSaveSettings(context, *)
{
    try
    {
        CTDialogRequireIdle(context)
        saved := CTStorageSaveHotkeys(context.Snapshot, context.Edits["toggle"].Value, context.Edits["restart"].Value)
        context.Gui.Opt("+OwnDialogs")
        MsgBox("Trainer settings saved.", "Character Trainer", "Iconi")
        CTDialogClose(context)
        context.Changed.Call(saved, 0)
    }
    catch as err
        CTDialogError(context, err.Message)
}

CTDialogOpenLogs(context, *)
{
    try
    {
        CTDialogRequireIdle(context)
        Run(CTLogFolder(, true))
    }
    catch as err
        CTDialogError(context, err.Message)
}

CTDialogClearLogs(context, *)
{
    try
    {
        CTDialogRequireIdle(context)
        context.Gui.Opt("+OwnDialogs")
        if MsgBox("Delete the Character Trainer's own activity and error logs?", "Clear Trainer Logs", "YesNo Icon?") != "Yes"
            return
        CTDialogRequireIdle(context)
        result := CTClearLogFiles()
        message := result.Deleted " log file(s) deleted."
        if result.Failed
            message .= Chr(10) result.Failed " file(s) could not be deleted."
        MsgBox(message, "Character Trainer", "Iconi")
    }
    catch as err
        CTDialogError(context, err.Message)
}
