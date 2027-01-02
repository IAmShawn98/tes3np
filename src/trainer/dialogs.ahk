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
    inset := popup.HasOwnProp("TrainerPaper") ? popup.TrainerPaper.Inset : 22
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
    if context.HasOwnProp("IconPicker") && IsObject(context.IconPicker)
        CTDialogCloseIconPicker(context.IconPicker)
    if context.HasOwnProp("SlotContext")
        CTDialogDetachSlotContext(context)
    if context.HasOwnProp("NameEditor")
        CTDialogDetachName(context)
    if context.HasOwnProp("ListEditor") && IsObject(context.ListEditor)
        CTCloseTrainerActionList(context)
    if context.ParentWasEnabled && DllCall("IsWindow", "Ptr", context.Owner.Hwnd)
        DllCall("EnableWindow", "Ptr", context.Owner.Hwnd, "Int", 1)
    CloseGoldNativePrompt(context.Gui)
    if context.HasOwnProp("SlotContext")
        CTDialogReleaseSlotContext(context)
    if context.HasOwnProp("Images")
        CTReleaseSlotImages(context.Images)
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
    ; Inline frame, behind the native cells; no independent window or focus.
    padding := 7
    frame := popup.Add("Text", "x" inset " y" y " w1 h1 BackgroundC5A45C", "")
    fill := popup.Add("Text", "x" inset " y" y " w1 h1 Background10100E", "")
    slots := [], size := 40
    Loop 10
    {
        button := AddStyledButton(popup, inset, y, size, size, "", CTDialogGridAction.Bind(context, "slot" A_Index))
        face := ButtonFaces[button.Hwnd]
        face.SquareSlot := true, face.SquareSelected := false, face.AccessibleWrappedButton := true
        face.TrainerSlot := true, face.NoAccessibleDownfit := true
        face.TrainerImages := context.Images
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
    available := inner - 2 * (arrow + arrowGap + padding)
    fitted := Floor((available - 4 * gap) / 5)
    if fitted < size
        throw Error("Trainer Quick Keys cannot fit the selected text size.")
    ; Compact target, bounded by measured legibility and the available lane.
    size := Min(fitted, Max(size, Floor((inner * 0.42 - 4 * gap) / 5)))
    gridWidth := size * 5 + gap * 4
    start := (width - gridWidth) // 2
    frame.Move(start - padding, y - padding, gridWidth + 2 * padding, 2 * size + gap + 2 * padding)
    fill.Move(start - padding + 2, y - padding + 2, gridWidth + 2 * padding - 4, 2 * size + gap + 2 * padding - 4)
    for index, button in slots
        MoveStyledButton(button, start + Mod(index - 1, 5) * (size + gap),
            y + ((index - 1) // 5) * (size + gap), size, size)
    sideY := y + (size * 2 + gap - arrow) // 2
    MoveStyledButton(left, start - padding - arrowGap - arrow, sideY, arrow, arrow)
    MoveStyledButton(right, start + gridWidth + padding + arrowGap, sideY, arrow, arrow)
    y += size * 2 + gap + padding + 6
    SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
    hover := AddBookLabel(popup, inset, y, inner, 24, "")
    hoverH := Max(24, MeasureAccessibleSingleLineText(hover, "Ag").Height + 4)
    hover.Move(, , , hoverH)
    hoverFace := ButtonFaces[hover.Hwnd]
    hoverFace.CharacterName := true, hoverFace.CharacterNameStart := 0
    hoverFace.CharacterNameOffset := 0, hoverFace.CharacterNameOverflow := 0
    hoverFace.NoAccessibleDownfit := true
    for button in slots
        ButtonFaces[button.Hwnd].TrainerHoverLabel := hover
    y += hoverH + 6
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
    context.Grid := {Heading: heading, Help: help, Slots: slots, Frame: frame, Hover: hover, Left: left, Right: right, Previous: previous, Next: next}
    CTDialogAttachSlotContext(context)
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
        name := CTSlotDisplayName(slot)
        button.Text := slot.Digit (slot.Marker != "" ? " " slot.Marker : "")
            . (name != "" ? Chr(10) name : "")
        face := ButtonFaces[button.Hwnd]
        face.SquareSelected := slot.Selected
        face.TrainerSlotDigit := slot.Digit, face.TrainerSlotMarker := slot.Marker
        face.TrainerSlotIcon := CTSlotDisplayIcon(slot), face.TrainerSlotLabel := slot.Label
        face.TrainerHoverText := name != "" ? slot.Digit ": " name (slot.Marker != "" ? " (" slot.Marker ")" : "") : ""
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

; Only the ten Quick Key HWNDs and their immediate owner are subclassed.
; Defer menu presentation until the native input procedure has returned.
CTDialogAttachSlotContext(context)
{
    state := context.SlotContext
    state.Callback := CallbackCreate(CTDialogSlotContextProc.Bind(context), "Fast", 6)
    handles := [context.Gui.Hwnd]
    for control in context.Grid.Slots
        handles.Push(control.Hwnd)
    for handle in handles
    {
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", handle, "Ptr", state.Callback,
            "UPtr", 0x43514B, "UPtr", 0, "Int")
            throw OSError()
        state.Handles.Push(handle)
    }
}

CTDialogDetachSlotContext(context)
{
    state := context.SlotContext
    if IsObject(state.Request)
    {
        if IsObject(state.Request.Timer)
            SetTimer(state.Request.Timer, 0)
        state.Request.Timer := 0
        state.Request := 0
    }
    ; TrackPopupMenuEx owns the active HMENU until it returns. Do not
    ; destroy it from a nested close event.
    if IsObject(context.SlotMenu)
        DllCall("user32\EndMenu")
    retained := []
    for handle in state.Handles
    {
        if DllCall("IsWindow", "Ptr", handle)
            && !DllCall("comctl32\RemoveWindowSubclass", "Ptr", handle, "Ptr", state.Callback,
                "UPtr", 0x43514B, "Int")
            retained.Push(handle)
    }
    state.Handles := retained
}

CTDialogReleaseSlotContext(context)
{
    state := context.SlotContext
    ; A live subclass always retains its callback. After owner destruction
    ; the OS has removed every remaining subclass.
    for handle in state.Handles
        if DllCall("IsWindow", "Ptr", handle)
            return
    state.Handles := []
    if state.Callback
        CallbackFree(state.Callback), state.Callback := 0
}

CTDialogSignedWord(value, shift := 0)
{
    word := (value >> shift) & 0xFFFF
    return word >= 0x8000 ? word - 0x10000 : word
}

CTDialogSlotContextProc(context, hwnd, message, wParam, lParam, subclassId, reference)
{
    if !context.Closed && (message = 0x0204 || message = 0x0205 || message = 0x007B) ; right-button / WM_CONTEXTMENU
    {
        ; Native right-button release is handled on the exact square, and
        ; keyboard/forwarded WM_CONTEXTMENU can arrive at the slot or owner.
        target := message = 0x007B ? wParam : hwnd
        for index, control in context.Grid.Slots
        {
            if target != control.Hwnd || (hwnd != target && hwnd != context.Gui.Hwnd)
                continue
            if message = 0x0204
                return 0 ; do not let native button state capture the right press
            x := CTDialogSignedWord(lParam), y := CTDialogSignedWord(lParam, 16)
            point := Buffer(8, 0)
            if message = 0x0205
            {
                NumPut("Int", x, "Int", y, point)
                if !DllCall("ClientToScreen", "Ptr", target, "Ptr", point)
                    return 0
                x := NumGet(point, 0, "Int"), y := NumGet(point, 4, "Int")
            }
            else if (lParam & 0xFFFFFFFF) = 0xFFFFFFFF
            {
                rect := Buffer(16, 0)
                if !DllCall("GetWindowRect", "Ptr", target, "Ptr", rect)
                    return 0
                x := (NumGet(rect, 0, "Int") + NumGet(rect, 8, "Int")) // 2
                y := (NumGet(rect, 4, "Int") + NumGet(rect, 12, "Int")) // 2
            }
            CTDialogQueueSlotMenu(context, index, target, x, y)
            ; Do not forward a second WM_CONTEXTMENU for the same release.
            return 0
        }
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", hwnd, "UInt", message,
        "Ptr", wParam, "Ptr", lParam, "Ptr")
}

CTDialogQueueSlotMenu(context, slot, handle, x, y)
{
    state := context.SlotContext
    if context.Closed || IsObject(state.Request) || IsObject(context.SlotMenu)
        || IsObject(context.IconPicker) || IsObject(context.ListEditor) || context.Draft.Direction
        return
    request := {Slot: slot, Page: context.Draft.Page, Handle: handle, X: x, Y: y, Timer: 0}
    context.MenuSerial += 1
    context.MenuTrace := {Serial: context.MenuSerial, Stage: "queued", ReturnedId: 0, Command: ""}
    state.Request := request
    request.Timer := CTDialogShowSlotMenu.Bind(context, request)
    SetTimer(request.Timer, -1)
}

CTDialogShowSlotMenu(context, request, *)
{
    if context.Closed || context.SlotContext.Request != request
        return
    context.SlotContext.Request := 0, request.Timer := 0
    trace := context.MenuTrace, owner := context.Gui.Hwnd
    if context.Draft.Page != request.Page || context.Draft.Direction || !context.CanEdit.Call()
        || IsObject(context.IconPicker) || IsObject(context.ListEditor)
        || !DllCall("IsWindowEnabled", "Ptr", owner) || !DllCall("IsWindowVisible", "Ptr", request.Handle)
        || !context.Grid.Slots[request.Slot].Enabled || DllCall("GetForegroundWindow", "Ptr") != owner
    {
        trace.Stage := "owner-or-draft-unavailable"
        return
    }
    try
    {
        menu := CTDialogBuildSlotMenu(context, request.Slot)
        context.SlotMenu := menu, trace.Stage := "tracking"
        try
        {
            ; Windows returns the actual selected native command ID; no
            ; asynchronous AHK Menu object's WM_COMMAND callback is involved.
            ; TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON | TPM_NOANIMATION
            selected := DllCall("user32\TrackPopupMenuEx", "Ptr", menu.Handle, "UInt", 0x4182,
                "Int", request.X, "Int", request.Y, "Ptr", owner, "Ptr", 0, "UInt")
            trace.ReturnedId := selected, trace.Stage := "returned"
        }
        finally
        {
            context.SlotMenu := 0
            CTDialogDestroySlotMenu(menu)
            if DllCall("IsWindow", "Ptr", owner)
                DllCall("PostMessageW", "Ptr", owner, "UInt", 0, "Ptr", 0, "Ptr", 0)
        }
        if !selected
        {
            trace.Stage := "cancelled"
            return
        }
        if context.Closed || !menu.Commands.Has(selected) || !menu.Commands[selected].Enabled
            || context.Draft.Page != request.Page || context.Draft.Direction
        {
            trace.Stage := "rejected"
            return
        }
        item := menu.Commands[selected]
        trace.Command := item.Command, trace.Stage := "dispatch"
        trace.Stage := CTDialogSlotCommand(context, request.Page, request.Slot, item.Command, item.Value)
            ? "dispatched" : "command-rejected"
    }
    catch as err
    {
        trace.Stage := "failed"
        CTDialogError(context, err.Message)
    }
}

CTDialogAddSlotMenuItem(menu, id, caption, command, enabled := true, value := "")
{
    if !DllCall("user32\AppendMenuW", "Ptr", menu.Handle, "UInt", enabled ? 0 : 3,
        "UPtr", id, "WStr", caption, "Int")
        throw OSError()
    menu.Commands[id] := {Command: command, Enabled: enabled, Value: value, Caption: caption}
}

CTDialogDestroySlotMenu(menu)
{
    if menu.Handle
        DllCall("user32\DestroyMenu", "Ptr", menu.Handle), menu.Handle := 0
}

CTDialogBuildSlotMenu(context, slot)
{
    state := CTDraftGridState(context.Draft), info := state.Slots[slot], page := context.Draft.Page
    handle := DllCall("user32\CreatePopupMenu", "Ptr")
    if !handle
        throw OSError()
    menu := {Handle: handle, Commands: Map()}
    try
    {
        CTDialogAddSlotMenuItem(menu, 101, info.Selected && !info.Link ? "Remove Quick Key action" : "Toggle Quick Key action",
            "toggle", !info.Link)
        CTDialogAddSlotMenuItem(menu, 102, "Assign Previous", "previous", state.AssignPrevious && info.Link != 1)
        CTDialogAddSlotMenuItem(menu, 103, "Assign Next", "next", state.AssignNext && info.Link != -1)
        if info.Link
            CTDialogAddSlotMenuItem(menu, 104, "Remove page key", "remove", !(page <= context.Draft.Plan.Start && info.Link < 0))
        if !DllCall("user32\AppendMenuW", "Ptr", handle, "UInt", 0x800, "UPtr", 0, "Ptr", 0, "Int")
            throw OSError()
        CTDialogAddSlotMenuItem(menu, 105, "Choose Icon", "choose")
        CTDialogAddSlotMenuItem(menu, 106, "Clear icon", "icon", info.Icon != "")
        CTDialogAddSlotMenuItem(menu, 107, "Clear label", "clear-label", info.Label != "")
        return menu
    }
    catch
    {
        CTDialogDestroySlotMenu(menu)
        throw
    }
}

CTDialogSlotCommand(context, page, slot, command, value := "", *)
{
    try
    {
        CTDialogRequireIdle(context)
        if context.Draft.Page != page || context.Draft.Direction || IsObject(context.IconPicker)
            return false
        switch command
        {
            case "toggle": CTDraftGridAction(context.Draft, "slot" slot)
            case "previous": CTDraftAssignSlot(context.Draft, slot, -1)
            case "next": CTDraftAssignSlot(context.Draft, slot, 1)
            case "remove": CTDraftRemoveSlotLink(context.Draft, slot)
            case "icon": CTDraftSetSlotDecor(context.Draft, slot, "Icon", value)
            case "clear-label": CTDraftSetSlotDecor(context.Draft, slot, "Label", "")
            case "choose":
                CTDialogOpenIconPicker(context, page, slot)
                return IsObject(context.IconPicker)
            default: return false
        }
        CTDialogRefreshGrid(context)
        return true
    }
    catch as err
    {
        CTDialogError(context, err.Message)
        return false
    }
}

; Local artwork is optional, fixed-name, bounded, read-only and never fetched.
CTLoadSlotImages()
{
    global AppDataDirectory
    InitButtonPainter()
    images := Map(), folder := AppDataDirectory "\trainer\icons"
    if !LauncherPlainDirectoryPath(folder)
        return images
    for choice in CTSlotChoices()
    {
        try
        {
            artwork := CTLoadSlotImage(folder "\" choice.Id ".png")
            if IsObject(artwork)
                images[choice.Id] := artwork
        }
    }
    return images
}

CTSlotPngDimension(bytes, offset)
{
    return NumGet(bytes, offset, "UChar") * 16777216 + NumGet(bytes, offset + 1, "UChar") * 65536
        + NumGet(bytes, offset + 2, "UChar") * 256 + NumGet(bytes, offset + 3, "UChar")
}

CTLoadSlotImage(path)
{
    handle := OpenLauncherPlainReadHandle(path)
    if handle = -1
        return 0
    try
    {
        length := 0, read := 0
        if !DllCall("GetFileSizeEx", "Ptr", handle, "Int64*", &length) || length < 33 || length > 65536
            return 0
        bytes := Buffer(length)
        if !DllCall("ReadFile", "Ptr", handle, "Ptr", bytes, "UInt", length, "UInt*", &read, "Ptr", 0)
            || read != length || NumGet(bytes, 0, "UInt") != 0x474E5089
            || NumGet(bytes, 4, "UInt") != 0x0A1A0A0D || NumGet(bytes, 12, "UInt") != 0x52444849
            return 0
        width := CTSlotPngDimension(bytes, 16), height := CTSlotPngDimension(bytes, 20)
        if width != height || width < 8 || width > 128
            return 0
    }
    finally
        DllCall("CloseHandle", "Ptr", handle)
    stream := DllCall("shlwapi\SHCreateMemStream", "Ptr", bytes, "UInt", length, "Ptr")
    if !stream
        return 0
    image := 0, w := 0, h := 0, accepted := false
    try
    {
        if DllCall("gdiplus\GdipCreateBitmapFromStream", "Ptr", stream, "Ptr*", &image)
            || DllCall("gdiplus\GdipGetImageWidth", "Ptr", image, "UInt*", &w)
            || DllCall("gdiplus\GdipGetImageHeight", "Ptr", image, "UInt*", &h) || w != width || h != height
            return 0
        accepted := true
        return {Image: image, Stream: stream}
    }
    finally
    {
        if !accepted
        {
            if image
                DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
            ObjRelease(stream)
        }
    }
}

CTReleaseSlotImages(images)
{
    for _, artwork in images
    {
        DllCall("gdiplus\GdipDisposeImage", "Ptr", artwork.Image)
        ObjRelease(artwork.Stream)
    }
    images.Clear()
}

CTDialogOpenIconPicker(context, page, slot)
{
    global LauncherMorrowindFont, ButtonFaces
    CTDialogRequireIdle(context)
    if context.Draft.Page != page || context.Draft.Direction || IsObject(context.IconPicker)
        return
    info := CTDraftGridState(context.Draft).Slots[slot], choices := CTSlotChoices()
    width := CTParchmentWidth(context.Gui, 420, 480)
    popup := CreateGoldNativePrompt(context.Gui, "tes3np - Choose Icon", width, 300)
    picker := {Gui: popup, Context: context, Page: page, Slot: slot, Choices: choices,
        Images: context.Images, Closed: false, Busy: false, Child: 0, DrawHandles: [],
        Subclasses: [], ScrollBars: [], SubclassCallback: 0, ParentDrawCallback: 0, ParentDrawHandle: 0,
        ParentWasEnabled: false, SelectedIcon: info.Icon, DefaultLabel: "", Buttons: Map()}
    context.IconPicker := picker
    try
    {
        x := 22, lane := width - 2 * x, y := 18
        SetAccessibleTextFont(popup, "s15 Bold cC5A45C", LauncherMorrowindFont)
        heading := AddGoldPromptCopyControl(popup, x, y, lane, 32, "Choose Icon - Quick Key " info.Digit, true)
        y += 32 + heading.ExtraHeight + 8
        SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
        captions := [], selected := 0
        for index, choice in choices
        {
            captions.Push(choice.Caption)
            if CTSlotArtworkId(info.Icon) = choice.Id
                selected := index, picker.DefaultLabel := choice.Caption
        }
        picker.Rows := popup.Add("ListBox", "x" x " y" y " w" lane " h140 +0x0010 +0x0040 +0x0100 -0x200000 -0x100000 Background171008 cEDE1C9", captions)
        rowH := Max(40, MeasureAccessibleSingleLineText(picker.Rows, "Ag").Height + 16)
        listH := rowH * Min(4, choices.Length) + 4
        picker.Rows.Move(x, y, lane, listH)
        picker.ScrollBars.Push(NativeListScrollCreate(picker, picker.Rows, x + lane - 20, y, listH))
        if selected
            picker.Rows.Choose(selected)
        y += listH + 13
        label := AddGoldPromptCopyControl(popup, x, y, lane, 24, "Display name", false)
        y += 24 + label.ExtraHeight + 4
        picker.Edit := AddThemedEdit(popup, "x" x " y" y " w" lane " h32 Limit32 -Multi", info.Label != "" ? info.Label : picker.DefaultLabel, true)
        editH := Max(32, MeasureAccessibleSingleLineText(picker.Edit, "Ag").Height + 10)
        picker.Edit.Move(, , , editH)
        y += editH + 12
        ; Shared measured themed footer and native prompt lifecycle.
        y := CTDialogFooter(popup, y, width, [["Apply", CTDialogApplyIconPicker.Bind(picker)],
            ["Cancel", CTDialogCloseIconPicker.Bind(picker)]], true)
        for _, face in ButtonFaces
            if face.Gui = popup && !face.HasOwnProp("IsLabel")
                picker.Buttons[face.Control.Text] := face.Control
        popup.NativePromptHeight := y + 18
        popup.NativePromptBackground.Move(, , , popup.NativePromptHeight - 4)
        picker.Rows.OnEvent("Change", CTDialogIconPickChanged.Bind(picker))
        popup.OnEvent("Close", CTDialogCloseIconPicker.Bind(picker))
        popup.OnEvent("Escape", CTDialogCloseIconPicker.Bind(picker))
        NativeIconChoiceAttach(picker)
        picker.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", context.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", context.Gui.Hwnd, "Int", 0)
        ShowGoldNativePrompt(popup)
        scale := popup.HasOwnProp("OwnedContentScale") ? popup.OwnedContentScale : 1
        DllCall("SendMessageW", "Ptr", picker.Rows.Hwnd, "UInt", 0x01A0, "Ptr", 0, "Ptr", Max(12, Round(rowH * scale)))
        NativeListScrollSync(picker.ScrollBars[1])
        return picker
    }
    catch
    {
        CTDialogCloseIconPicker(picker)
        throw
    }
}

CTDialogIconPickChanged(picker, *)
{
    if picker.Closed || !picker.Rows.Value
        return
    choice := picker.Choices[picker.Rows.Value]
    if picker.Edit.Value = "" || picker.Edit.Value = picker.DefaultLabel
        picker.Edit.Value := choice.Caption
    picker.SelectedIcon := choice.Id, picker.DefaultLabel := choice.Caption
}

CTDialogApplyIconPicker(picker, *)
{
    context := picker.Context
    try
    {
        CTDialogRequireIdle(context)
        if picker.Closed || context.Draft.Page != picker.Page || context.Draft.Direction
            return
        label := Trim(picker.Edit.Value)
        ; The default is derived from the icon; store only user-customized text.
        if label = picker.DefaultLabel
            label := ""
        CTDraftSetSlotAppearance(context.Draft, picker.Slot, picker.SelectedIcon, label)
        CTDialogCloseIconPicker(picker)
        CTDialogRefreshGrid(context)
    }
    catch as err
    {
        if !picker.Closed
        {
            picker.Gui.Opt("+OwnDialogs")
            MsgBox(err.Message, "Choose Icon", "Icon!")
        }
    }
}

CTDialogCloseIconPicker(picker, *)
{
    if picker.Closed
        return
    picker.Closed := true, context := picker.Context
    try NativeListV2DetachControls(picker)
    try CloseGoldNativePrompt(picker.Gui)
    try NativeListV2ReleaseCallback(picker)
    context.IconPicker := 0
    if !context.Closed && picker.ParentWasEnabled && DllCall("IsWindow", "Ptr", context.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", context.Gui.Hwnd, "Int", 1)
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
        Labels: labels, Edits: Map(), ListEditor: 0, IconPicker: 0, SlotMenu: 0, Images: Map(),
        SlotContext: {Callback: 0, Handles: [], Request: 0}, MenuSerial: 0,
        MenuTrace: {Serial: 0, Stage: "idle", ReturnedId: 0, Command: ""},
        Closed: false, ParentWasEnabled: false}
    try
    {
        context.Images := CTLoadSlotImages()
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
