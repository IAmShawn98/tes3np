; Native launcher-owned Trainer dialogs. Use the existing parchment resource,
; modal backdrop, fonts, button painter and nested gold property editors.

; Keep the existing scroll artwork. Its 1142x1378 source has a rolled top,
; shadow, paper body and rolled bottom. Only the paper band is resampled
; vertically as the measured content grows; the caps have stable logical heights.
CTParchmentPlan(width)
{
    top := Max(76, Min(94, Round(width * 0.12)))
    bottom := Max(64, Min(82, Round(width * 0.10)))
    return {Inset: Max(48, Ceil(width * 0.075)), Top: top, Bottom: bottom,
        BodyTop: top + 10, FooterGap: 14}
}

; Fit to the current owner's monitor and requested text size before measuring
; any content. A narrow monitor uses the same whole-menu fit path as other
; owned menus; never shrink individual fonts to force a caption into a box.
CTParchmentWidth(owner, minimum, preferred)
{
    bounds := Buffer(16, 0)
    if !DllCall("GetWindowRect", "Ptr", owner.Hwnd, "Ptr", bounds)
        throw OSError()
    monitor := MonitorFromPoint((NumGet(bounds, 0, "Int") + NumGet(bounds, 8, "Int")) // 2,
        (NumGet(bounds, 4, "Int") + NumGet(bounds, 12, "Int")) // 2)
    MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
    available := Floor((right - left - 48) / GetOwnedMenuScale())
    dpi := DllCall("GetDpiForWindow", "Ptr", owner.Hwnd, "UInt")
    textFactor := AccessibilityFontMultiplier() * Max(1, dpi / 96)
    ; The compact layout is still a lower bound, so a very small work area
    ; uses existing uniform menu fit rather than truncating individual controls.
    return Max(Ceil(minimum * Max(1, dpi / 96)), Min(Ceil(preferred * textFactor), available))
}

CTParchmentPrompt(owner, title, width, height)
{
    popup := CreateGoldNativePrompt(owner, "tes3np - " title, width, height)
    try
    {
        popup.BackColor := "010101"
        popup.NativePromptBackground.Visible := false
        popup.TrainerPaper := CTParchmentPlan(width)
        popup.TrainerParchment := popup.Add("Picture", "x0 y0 w" width " h" height,
            A_ScriptDir "\assets\controls\scroll-panel.png")
        ; Use the existing parchment brush/cache for transparent text and
        ; rounded button corners, not the dark gold-dialog interior.
        popup.Parchment := popup.TrainerParchment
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

; Called once after all controls have their final positions and scale, before
; either the modal or its dimmer is visible. Share the exact raster between
; picture, parent erase, transparent captions and themed button faces.
CTParchmentPrepare(popup, scale)
{
    global ButtonFaces, SettingsParchmentFrames
    InitButtonPainter()
    for control in popup
        if ButtonFaces.Has(control.Hwnd)
            ButtonFaces[control.Hwnd].NoAccessibleDownfit := true
    ScaleOwnedMenuContent(popup, scale)
    width := Round(popup.NativePromptWidth * scale), height := Round(popup.NativePromptHeight * scale)
    popup.Show("Hide w" width " h" height)
    ; Read the realized native client dimensions, not independently rounded
    ; logical sizes. The physical paper and cache must share one rectangle.
    bounds := Buffer(16, 0)
    if !DllCall("GetClientRect", "Ptr", popup.Hwnd, "Ptr", bounds)
        throw OSError()
    width := NumGet(bounds, 8, "Int"), height := NumGet(bounds, 12, "Int")
    if width < 1 || height < 1
        throw Error("Invalid realized Trainer parchment dimensions.")
    popup.TrainerParchment.Move(0, 0, width, height)
    AttachSettingsParchmentPainter(popup)
    if !SetPageColorKey(popup, 0x010101)
        throw Error("Could not prepare Trainer parchment transparency.")
    dc := DllCall("GetDC", "Ptr", popup.Hwnd, "Ptr")
    if !dc
        throw OSError()
    try
    {
        if !PaintSettingsParchmentBackground(popup, popup.Hwnd, dc)
            || !SettingsParchmentFrames.Has(popup.Hwnd)
            throw Error("Could not compose the Trainer parchment.")
        CTParchmentCopyPicture(popup, dc, SettingsParchmentFrames[popup.Hwnd], width, height)
    }
    finally DllCall("ReleaseDC", "Ptr", popup.Hwnd, "Ptr", dc)
}

CTParchmentCopyPicture(popup, target, frame, width, height)
{
    ; A compatible device bitmap can carry undefined alpha when copied
    ; through the native Picture's HBITMAP loader. Use the established
    ; Book pattern: encode device-sized opaque pixels losslessly to PNG
    ; and let the native Picture own its newly loaded bitmap. The key is
    ; an ordinary RGB pixel, not alpha; only the window makes it transparent.
    dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", target, "Ptr")
    bitmap := 0, previous := 0, image := 0, bits := 0
    temporary := A_Temp "\tes3np-trainer-paper-" NewLauncherFileId() ".png"
    if !dc
        throw OSError()
    try
    {
        info := Buffer(40, 0)
        stride := (width * 3 + 3) & ~3
        NumPut("UInt", 40, "Int", width, "Int", -height,
            "UShort", 1, "UShort", 24, info)
        bitmap := DllCall("gdi32\CreateDIBSection", "Ptr", dc, "Ptr", info,
            "UInt", 0, "Ptr*", &bits, "Ptr", 0, "UInt", 0, "Ptr")
        if !bitmap || !bits
            throw OSError()
        previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !previous || previous = -1
        {
            previous := 0
            throw OSError()
        }
        if !DllCall("gdi32\BitBlt", "Ptr", dc, "Int", 0, "Int", 0, "Int", width, "Int", height,
            "Ptr", frame.DC, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
            || !DllCall("gdi32\GdiFlush", "Int")
            throw OSError()
        DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
        previous := 0
        ; PixelFormat24bppRGB; positive stride, top-down BGR scan lines.
        ; Keep the DIB alive until GDI+ has finished encoding its pixels.
        encoder := Buffer(16, 0)
        if DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", width, "Int", height,
            "Int", stride, "Int", 0x21808, "Ptr", bits, "Ptr*", &image)
            || !image
            || DllCall("ole32\CLSIDFromString",
                "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", encoder)
            || DllCall("gdiplus\GdipSaveImageToFile", "Ptr", image,
                "WStr", temporary, "Ptr", encoder, "Ptr", 0)
            throw Error("Could not encode the opaque Trainer parchment.")
        popup.TrainerParchment.Value := "*w0 *h0 " temporary
        popup.TrainerParchment.Move(0, 0, width, height)
    }
    finally
    {
        if image
            DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
        if previous
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
        DllCall("gdi32\DeleteDC", "Ptr", dc)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        if FileExist(temporary)
            try FileDelete(temporary)
    }
}

CTParchmentFinish(popup, contentBottom)
{
    return contentBottom + popup.TrainerPaper.FooterGap + popup.TrainerPaper.Bottom
}

; Draw strong, continuous brown rules using the shared native controls.
CTDecorativeRulePair(gui)
{
    left := [], right := []
    Loop 5
    {
        left.Push(gui.Add("Text", "x0 y0 w1 h1 Hidden Background67441E", ""))
        right.Push(gui.Add("Text", "x0 y0 w1 h1 Hidden Background67441E", ""))
    }
    return {Left: left, Right: right}
}

CTDecorativeRuleLayout(width, headingWidth, gap := 14)
{
    return Max(0, Floor((width - headingWidth - 2 * gap) / 2))
}

CTDecorativeRuleMove(pair, x, y, width, height, headingWidth, scale := 1)
{
    lane := CTDecorativeRuleLayout(width, headingWidth)
    ; Coordinates are logical; a cached book may already be physically scaled.
    shown := lane >= 26
    for index, control in pair.Left
    {
        start := Floor(lane * (index - 1) / 5)
        finish := Floor(lane * index / 5)
        thick := 3
        for side in [[control, x + start], [pair.Right[index], x + width - finish]]
        {
            if shown
                MoveMacroTextIfChanged(side[1], Round(side[2] * scale),
                    Round((y + (height - thick) / 2) * scale),
                    Max(1, Round((side[2] + finish - start) * scale) - Round(side[2] * scale)),
                    Max(1, Round(thick * scale)))
            if side[1].Visible != shown
                SetBookControlVisible(side[1], shown)
        }
    }
}

CTPaperOutline(popup, x, y, width, height, color := "79532A")
{
    for bounds in [[x,y,width,1], [x,y+height-1,width,1], [x,y,1,height], [x+width-1,y,1,height]]
        popup.Add("Text", "x" bounds[1] " y" bounds[2] " w" bounds[3] " h" bounds[4]
            " Background" color, "")
}

CTDialogTitle(popup, title, width)
{
    global LauncherMorrowindFont
    inset := popup.TrainerPaper.Inset, y := popup.TrainerPaper.BodyTop
    SetAccessibleTextFont(popup, "s23 Bold c241408", LauncherMorrowindFont)
    h := 42 + AddGoldPromptCopy(popup, inset, y, width - 2 * inset, 42, title, true)
    return y + h + 12
}

CTDialogSectionHeading(popup, title, width, y)
{
    inset := popup.TrainerPaper.Inset
    header := CTDialogCopy(popup, title, inset, y, width - 2 * inset, 16, true)
    pair := CTDecorativeRulePair(popup)
    extent := MeasureAccessibleSingleLineText(header.Control, title)
    CTDecorativeRuleMove(pair, inset, y, width - 2 * inset, header.Height, extent.Width)
    return y + header.Height + 10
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

CTDialogField(popup, label, value, y, width, limit := 48, suffix := "", readOnly := false, reserveRight := 0)
{
    global LauncherMorrowindFont
    left := popup.TrainerPaper.Inset, right := width - left - reserveRight
    labelWidth := Floor((width - 2 * left) * (reserveRight ? 0.38 : 0.49))
    x := left + labelWidth + 12
    copy := CTDialogCopy(popup, label, left, y, labelWidth, 12)
    SetAccessibleTextFont(popup, "s13 Norm c382314", LauncherThemeFont())
    input := AddThemedEdit(popup, "x" x " y" y " w" Max(64, right - x) " h30 Limit" limit " -Multi" (readOnly ? " +ReadOnly" : ""))
    input.Value := value
    h := Max(32, MeasureAccessibleSingleLineText(input, "Ag").Height + 10)
    minInput := Max(84, MeasureAccessibleSingleLineText(input, "0000").Width + 22)
    editY := y
    if suffix != ""
    {
        ; All timing fields share one measured unit lane. Keep the label and
        ; input columns stable, and use the existing attached suffix renderer.
        if !popup.HasOwnProp("TrainerTimingSuffixMetrics")
            popup.TrainerTimingSuffixMetrics := NativeMacroFieldSuffixMetrics(popup, ["seconds", "ms", "minutes"])
        suffixMetrics := popup.TrainerTimingSuffixMetrics
        minInput += suffixMetrics.Width
    }
    if right - x < minInput
    {
        labelWidth := right - left
        labelH := Max(26, MeasureAccessibleWrappedText(copy.Control, label, labelWidth) + 6)
        copy.Control.Move(left, y, labelWidth, labelH)
        x := left, editY := y + labelH + 4
    }
    input.Move(x, editY, right - x, h)
    if suffix != ""
        h := AddNativeMacroFieldSuffix(popup, input, suffix, suffixMetrics)
    height := Max(copy.Height, editY - y + h)
    return {Edit: input, Height: height, Next: y + height + 7}
}

CTDialogFooter(popup, y, width, definitions, compact := false)
{
    global ButtonFaces
    inset := popup.TrainerPaper.Inset
    count := definitions.Length, gap := 12, w := Floor((width - 2 * inset - (count - 1) * gap) / count)
    buttons := [], height := 36
    for index, definition in definitions
    {
        button := AddStyledButton(popup, inset + (index - 1) * (w + gap), y, w, height, definition[1], definition[2])
        ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
        ButtonFaces[button.Hwnd].DeferredAction := true
        height := Max(height, MeasureAccessibleWrappedText(button, definition[1], w - 20) + 14)
        buttons.Push(button)
    }
    if compact
    {
        measured := 0
        for index, button in buttons
            measured := Max(measured, MeasureAccessibleSingleLineText(button, definitions[index][1]).Width + 24)
        w := Min(w, Max(88, measured))
        height := 36
        for index, button in buttons
            height := Max(height, MeasureAccessibleWrappedText(button, definitions[index][1], w - 20) + 14)
    }
    start := (width - count * w - (count - 1) * gap) // 2
    for index, button in buttons
        MoveStyledButton(button, start + (index - 1) * (w + gap), y, w, height)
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
    scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(gui.NativePromptBackdrop, gui.NativePromptWidth, height))
    CTParchmentPrepare(gui, scale)
    ShowGoldNativePrompt(gui, scale)
}

CTDialogClose(context, *)
{
    if context.Closed
        return
    context.Closed := true
    if context.HasOwnProp("NameEditor")
        CTDialogDetachName(context)
    if context.HasOwnProp("ListEditor") && IsObject(context.ListEditor)
        CTCloseTrainerActionList(context)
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
    popup := context.Gui, frameX := popup.TrainerPaper.Inset, frameY := y
    inset := frameX + 14, inner := width - 2 * inset
    y += 12
    SetAccessibleTextFont(popup, "s15 Bold c241408", LauncherMorrowindFont)
    heading := AddGoldPromptText(popup, "x" inset " y" y " w" inner " h30 BackgroundTrans", "", true)
    headingH := Max(32, MeasureAccessibleSingleLineText(heading, "Quick Keys - Page 100").Height + 8)
    heading.Move(, , , headingH)
    y += headingH
    copy := CTDialogCopy(popup, CTDraftGridState(context.Draft).Help, inset, y, inner, 11, true)
    help := copy.Control
    helpHeight := copy.Height
    ; Reserve the longest of the actual draft help variants, including
    ; assignment mode. Probe a copy; never mutate selection/page data.
    for direction in [-1, 1]
    {
        probe := context.Draft.Clone()
        probe.Direction := direction, probe.Page := probe.Plan.Start + 99
        helpHeight := Max(helpHeight, MeasureAccessibleWrappedText(help, CTDraftGridState(probe).Help, inner) + 8)
    }
    help.Move(, , , helpHeight)
    y += helpHeight + 10
    slots := [], size := 40
    Loop 10
    {
        button := AddStyledButton(popup, inset, y, size, size, "", CTDialogGridAction.Bind(context, "slot" A_Index))
        face := ButtonFaces[button.Hwnd]
        face.SquareSlot := true, face.SquareSelected := false, face.AccessibleWrappedButton := true
        face.TrainerSlot := true, face.NoAccessibleDownfit := true
        size := Max(size, MeasureAccessibleSingleLineText(button, "0 #10").Width + 10,
            MeasureAccessibleSingleLineText(button, "Ag").Height * 2 + 8)
        slots.Push(button)
    }
    gap := 6, arrowGap := 10
    left := AddStyledButton(popup, inset, y, 38, 38, "<", CTDialogGridAction.Bind(context, "left"))
    right := AddStyledButton(popup, inset, y, 38, 38, ">", CTDialogGridAction.Bind(context, "right"))
    arrow := Max(38, MeasureAccessibleSingleLineText(left, "<").Width + 20,
        MeasureAccessibleSingleLineText(right, ">").Width + 20,
        MeasureAccessibleSingleLineText(left, "Ag").Height + 14)
    available := inner - 2 * (arrow + arrowGap)
    fitted := Floor((available - 4 * gap) / 5)
    if fitted < size
        throw Error("Trainer Quick Keys cannot fit the selected text size.")
    ; Compact target, bounded by measured legibility and the available lane.
    size := Min(fitted, Max(size, Floor((inner * 0.42 - 4 * gap) / 5)))
    gridWidth := size * 5 + gap * 4
    start := (width - gridWidth) // 2
    for index, button in slots
        MoveStyledButton(button, start + Mod(index - 1, 5) * (size + gap),
            y + ((index - 1) // 5) * (size + gap), size, size)
    sideY := y + (size * 2 + gap - arrow) // 2
    MoveStyledButton(left, start - arrowGap - arrow, sideY, arrow, arrow)
    MoveStyledButton(right, start + gridWidth + arrowGap, sideY, arrow, arrow)
    y += size * 2 + gap + 12
    w := (inner - 12) // 2
    previous := AddStyledButton(popup, inset, y, w, 35, "(<) Assign Previous", CTDialogGridAction.Bind(context, "previous"))
    next := AddStyledButton(popup, inset + 12 + w, y, w, 35, "Assign Next (>)", CTDialogGridAction.Bind(context, "next"))
    measured := 0
    for caption in ["(<) Assign Previous", "Cancel assignment", "Assign Next (>)", "Remove previous key", "Remove next key"]
        measured := Max(measured, MeasureAccessibleSingleLineText(previous, caption).Width + 24)
    w := Min(w, Max(110, measured))
    groupX := (width - 2 * w - 12) // 2
    h := 35
    for caption in ["(<) Assign Previous", "Cancel assignment"]
        h := Max(h, MeasureAccessibleWrappedText(previous, caption, w - 20) + 14)
    for caption in ["Assign Next (>)", "Remove previous key", "Remove next key"]
        h := Max(h, MeasureAccessibleWrappedText(next, caption, w - 20) + 14)
    MoveStyledButton(previous, groupX, y, w, h), MoveStyledButton(next, groupX + 12 + w, y, w, h)
    ButtonFaces[previous.Hwnd].AccessibleWrappedButton := true
    ButtonFaces[next.Hwnd].AccessibleWrappedButton := true
    context.Grid := {Heading: heading, Help: help, Slots: slots, Left: left, Right: right, Previous: previous, Next: next}
    popup.OnEvent("ContextMenu", CTDialogSlotMenu.Bind(context))
    CTDialogRefreshGrid(context)
    CTPaperOutline(popup, frameX, frameY, width - 2 * frameX, y + h + 12 - frameY)
    return y + h + 26
}

CTDialogRefreshGrid(context)
{
    global ButtonFaces
    state := CTDraftGridState(context.Draft), grid := context.Grid
    grid.Heading.Text := state.Heading, grid.Help.Text := state.Help
    for index, slot in state.Slots
    {
        button := grid.Slots[index]
        ; Native text contains the full label; the shared painter clips it
        ; visually to a single line without shrinking the requested font.
        button.Text := slot.Digit (slot.Marker != "" ? " " slot.Marker : "")
            . (slot.Label != "" ? Chr(10) slot.Label : "")
        face := ButtonFaces[button.Hwnd]
        face.SquareSelected := slot.Selected
        face.TrainerSlotDigit := slot.Digit, face.TrainerSlotMarker := slot.Marker
        face.TrainerSlotIcon := slot.Icon, face.TrainerSlotLabel := slot.Label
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

; Native context menu is scoped to these ten HWNDs and the current draft page.
CTDialogSlotMenu(context, gui, control, item, isRightClick, x, y)
{
    if context.Closed || !context.CanEdit.Call() || context.Draft.Direction || !IsObject(control)
        return
    slot := 0
    for index, button in context.Grid.Slots
        if button.Hwnd = control.Hwnd
            slot := index
    if !slot
        return
    slotMenu := CTDialogBuildSlotMenu(context, slot)
    slotMenu.Show()
}

CTDialogBuildSlotMenu(context, slot)
{
    state := CTDraftGridState(context.Draft), info := state.Slots[slot], page := context.Draft.Page
    slotMenu := Menu(), icons := Menu()
    slotMenu.Add(info.Selected && !info.Link ? "Remove Quick Key action" : "Toggle Quick Key action",
        CTDialogSlotCommand.Bind(context, page, slot, "toggle"))
    if info.Link
        slotMenu.Disable("Toggle Quick Key action")
    slotMenu.Add("Assign Previous", CTDialogSlotCommand.Bind(context, page, slot, "previous"))
    slotMenu.Add("Assign Next", CTDialogSlotCommand.Bind(context, page, slot, "next"))
    if !state.AssignPrevious || info.Link = 1
        slotMenu.Disable("Assign Previous")
    if !state.AssignNext || info.Link = -1
        slotMenu.Disable("Assign Next")
    if info.Link
    {
        slotMenu.Add("Remove page key", CTDialogSlotCommand.Bind(context, page, slot, "remove"))
        if page <= context.Draft.Plan.Start && info.Link < 0
            slotMenu.Disable("Remove page key")
    }
    slotMenu.Add()
    for id, label in CTSlotIcons()
        icons.Add(label, CTDialogSlotCommand.Bind(context, page, slot, "icon", id))
    slotMenu.Add("Potion icon", icons)
    slotMenu.Add("Set label...", CTDialogSlotCommand.Bind(context, page, slot, "label"))
    slotMenu.Add("Clear icon", CTDialogSlotCommand.Bind(context, page, slot, "icon", ""))
    slotMenu.Add("Clear label", CTDialogSlotCommand.Bind(context, page, slot, "clear-label"))
    if info.Icon = ""
        slotMenu.Disable("Clear icon")
    if info.Label = ""
        slotMenu.Disable("Clear label")
    ; The slotMenu is native, not a synthetic click or global hotkey.
    return slotMenu
}

CTDialogSlotCommand(context, page, slot, command, value := "", *)
{
    try
    {
        CTDialogRequireIdle(context)
        if context.Draft.Page != page || context.Draft.Direction
            return
        switch command
        {
            case "toggle": CTDraftGridAction(context.Draft, "slot" slot)
            case "previous": CTDraftAssignSlot(context.Draft, slot, -1)
            case "next": CTDraftAssignSlot(context.Draft, slot, 1)
            case "remove": CTDraftRemoveSlotLink(context.Draft, slot)
            case "icon": CTDraftSetSlotDecor(context.Draft, slot, "Icon", value)
            case "clear-label": CTDraftSetSlotDecor(context.Draft, slot, "Label", "")
            case "label":
                info := CTDraftGridState(context.Draft).Slots[slot]
                context.Gui.Opt("+OwnDialogs")
                answer := InputBox("Enter a label (up to 32 characters).", "Quick Key " info.Digit, "w360 h135", info.Label)
                if answer.Result != "OK"
                    return
                CTDialogRequireIdle(context)
                if context.Draft.Page != page || context.Draft.Direction
                    return
                CTDraftSetSlotDecor(context.Draft, slot, "Label", Trim(answer.Value))
        }
        CTDialogRefreshGrid(context)
    }
    catch as err
        CTDialogError(context, err.Message)
}

; The name belongs to the disposable draft until the main Trainer save.
CTDialogBuildName(context, y, width)
{
    global LauncherMorrowindFont, ButtonFaces
    popup := context.Gui, inset := popup.TrainerPaper.Inset
    lane := width - 2 * inset
    SetAccessibleTextFont(popup, "s16 Bold c241408", LauncherMorrowindFont)
    label := AddGoldPromptText(popup, "x" inset " y" y " w" lane " h36 BackgroundTrans +Wrap +0x100", context.Draft.Name, true)
    PrepareTrainerParchmentCaption(label, popup)
    label.OnEvent("Click", CTDialogBeginName.Bind(context))
    SetAccessibleTextFont(popup, "s13 Norm c382314", LauncherThemeFont())
    input := AddThemedEdit(popup, "x" inset " y" y " w" lane " h32 Hidden Limit48 -Multi +Center")
    input.Value := context.Draft.Name
    button := AddStyledButton(popup, inset, y, 76, 34, "Edit", CTDialogToggleName.Bind(context))
    ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
    buttonW := Max(64, MeasureAccessibleSingleLineText(button, "Save").Width + 22,
        MeasureAccessibleSingleLineText(button, "Edit").Width + 22)
    gap := 8, sample := ""
    Loop 48
        sample .= "W"
    nameW := Min(lane - buttonW - gap, Max(Round(lane * 0.55),
        MeasureAccessibleSingleLineText(label, "My Awesome Macro").Width + 24))
    buttonH := Max(34, MeasureAccessibleWrappedText(button, "Save", buttonW - 20) + 14)
    h := Max(36, MeasureAccessibleWrappedText(label, sample, nameW - 8) + 8,
        MeasureAccessibleSingleLineText(input, "Ag").Height + 10, buttonH)
    x := (width - nameW - buttonW - gap) // 2
    label.Move(x + 4, y + 2, nameW - 8, h - 4)
    input.Move(x + 1, y + 1, nameW - 2, h - 2)
    CTPaperOutline(popup, x, y, nameW, h, "21160C")
    MoveStyledButton(button, x + nameW + gap, y + (h - buttonH) // 2, buttonW, buttonH)
    context.NameEditor := {Label: label, Edit: input, Save: button, Editing: false, KeyCallback: 0}
    context.Edits["name"] := input
    context.NameEditor.KeyCallback := CallbackCreate(CTDialogNameKeyProc.Bind(context), "Fast", 6)
    if !DllCall("comctl32\SetWindowSubclass", "Ptr", input.Hwnd, "Ptr", context.NameEditor.KeyCallback,
        "UPtr", 0x4354, "UPtr", 0, "Int")
        throw OSError()
    return y + h + 12
}

CTDialogBeginName(context, *)
{
    if context.Closed || !context.CanEdit.Call() || context.NameEditor.Editing
        return
    state := context.NameEditor
    state.Editing := true
    state.Edit.Value := context.Draft.Name
    state.Label.Visible := false, state.Edit.Visible := true
    state.Save.Text := "Save"
    FocusBookInlineEdit(state.Edit)
}

CTDialogFinishName(context)
{
    state := context.NameEditor
    state.Editing := false
    if context.Closed
        return
    state.Edit.Visible := false, state.Save.Text := "Edit"
    SetNativeGoldCaption(state.Label, context.Draft.Name)
    state.Label.Visible := true
}

CTDialogCommitName(context)
{
    if !context.NameEditor.Editing
        return
    name := Trim(context.NameEditor.Edit.Value)
    if !CTNameValid(name)
        throw Error("Enter a valid Trainer name (up to 48 characters).")
    context.Draft.Name := name
    CTDialogFinishName(context)
}

CTDialogToggleName(context, *)
{
    if context.Closed
        return
    if context.NameEditor.Editing
        CTDialogConfirmName(context)
    else
        CTDialogBeginName(context)
}

CTDialogConfirmName(context, *)
{
    if context.Closed || !context.NameEditor.Editing
        return
    try
    {
        CTDialogRequireIdle(context)
        CTDialogCommitName(context)
    }
    catch as err
        CTDialogError(context, err.Message)
}

CTDialogNameKeyProc(context, hwnd, msg, wParam, lParam, subclassId, reference)
{
    ; Claim Enter only for this active, focused native edit (including numpad
    ; Enter). The ordinary dialog manager must not route it to a main button.
    state := context.NameEditor
    if !context.Closed && state.Editing && hwnd = state.Edit.Hwnd && wParam = 0x0D
        && DllCall("GetFocus", "Ptr") = hwnd
    {
        if msg = 0x0087
            return DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", msg,
                "Ptr", wParam, "Ptr", lParam, "Ptr") | 0x0004
        if msg = 0x0100
        {
            if !(lParam & 0x40000000)
                SetTimer(CTDialogConfirmName.Bind(context), -1)
            return 0
        }
        if msg = 0x0102
            return 0
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", msg,
        "Ptr", wParam, "Ptr", lParam, "Ptr")
}

CTDialogDetachName(context)
{
    state := context.NameEditor
    state.Editing := false
    if state.KeyCallback
    {
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", state.Edit.Hwnd,
            "Ptr", state.KeyCallback, "UPtr", 0x4354)
        CallbackFree(state.KeyCallback)
        state.KeyCallback := 0
    }
}

CTDialogReadFields(context, requireName := false)
{
    CTDialogCommitName(context)
    edits := context.Edits
    CTDraftSetFields(context.Draft, context.Draft.Name, edits["key"].Value,
        edits["interval"].Value, edits["first"].Value, edits["gap"].Value, edits["reboot"].Value, requireName)
}

CTOpenTrainerEditor(owner, snapshot, id, canEdit, changed, labels := 0)
{
    if !canEdit.Call()
        throw Error("Stop the active Trainer before editing.")
    draft := CTDraftOpen(snapshot, id)
    width := CTParchmentWidth(owner, 780, 780)
    popup := CTParchmentPrompt(owner, id ? "Edit Trainer" : "Create Trainer", width, 820)
    context := {Gui: popup, Owner: owner, Draft: draft, CanEdit: canEdit, Changed: changed,
        Labels: labels, Edits: Map(), ListEditor: 0, Closed: false, ParentWasEnabled: false}
    try
    {
        y := CTDialogTitle(popup, id ? "Edit Trainer" : "Create Trainer", width)
        y := CTDialogBuildName(context, y, width)
        y := CTDialogBuildQuickGrid(context, y, width)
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
            ["Action List", CTOpenTrainerActionList.Bind(context)], ["Cancel", CTDialogClose.Bind(context)]], true)
        CTDialogShow(context, CTParchmentFinish(popup, y))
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
    width := CTParchmentWidth(owner, 540, 560)
    popup := CTParchmentPrompt(owner, "Trainer Settings", width, 540)
    context := {Gui: popup, Owner: owner, Snapshot: snapshot, CanEdit: canEdit, Changed: changed,
        Edits: Map(), Closed: false, ParentWasEnabled: false}
    try
    {
        y := CTDialogTitle(popup, "Trainer Settings", width)
        y := CTDialogSectionHeading(popup, "Hotkeys", width, y)
        for definition in [["toggle", "Start / Pause", snapshot.Toggle], ["restart", "Full Restart", snapshot.Restart]]
        {
            button := AddStyledButton(popup, 0, y, 100, 34, "Set Key", CTDialogSetHotkey.Bind(context, definition[1]))
            extent := MeasureAccessibleSingleLineText(button, button.Text)
            buttonW := Max(100, extent.Width + 24), buttonH := Max(34, extent.Height + 14)
            field := CTDialogField(popup, definition[2], definition[3], y, width, 48, "", true, buttonW + 12)
            context.Edits[definition[1]] := field.Edit
            field.Edit.GetPos(, &editY, , &editH)
            buttonH := Max(buttonH, editH)
            field.Edit.Move(, , , buttonH)
            MoveStyledButton(button, width - popup.TrainerPaper.Inset - buttonW, editY, buttonW, buttonH)
            y := Max(field.Next, editY + buttonH + 10)
        }
        y := CTDialogSectionHeading(popup, "Logs", width, y + 10)
        y := CTDialogFooter(popup, y, width, [["Open Logs", CTDialogOpenLogs.Bind(context)],
            ["Clear Logs", CTDialogClearLogs.Bind(context)]])
        y := CTDialogFooter(popup, y + 16, width, [["Save Settings", CTDialogSaveSettings.Bind(context)],
            ["Cancel", CTDialogClose.Bind(context)]])
        CTDialogShow(context, CTParchmentFinish(popup, y))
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
