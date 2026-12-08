; Owner dimming, centering, and cleanup for the launcher's gold prompts.

CreateGoldPromptBackdrop(owner := 0)
{
    global LauncherGui, CharacterPage
    ; Use physical HWND bounds so the dimmer stays aligned at mixed DPI.
    if !owner
        owner := LauncherGui
    ownerHwnd := IsObject(owner) ? owner.Hwnd : owner
    bounds := Buffer(16, 0)
    if !ownerHwnd || !DllCall("user32\GetWindowRect", "Ptr", ownerHwnd, "Ptr", bounds)
        throw Error("Unable to locate owner for native prompt backdrop.")
    ; The Character Book is a launcher-owned page, not the whole visible
    ; surface. Cover both windows, but keep the prompt owned by the book.
    ; Nested dialogs must still dim only their immediate parent.
    anchorHwnd := 0
    if ownerHwnd = LiveInterfaceWindowHwnd(CharacterPage)
        && IsSet(LauncherGui) && LiveInterfaceWindowHwnd(LauncherGui)
        && DllCall("GetAncestor", "Ptr", ownerHwnd, "UInt", 3, "Ptr") = LauncherGui.Hwnd
        && DllCall("IsWindowVisible", "Ptr", LauncherGui.Hwnd)
        && !DllCall("IsIconic", "Ptr", LauncherGui.Hwnd)
    {
        launcherBounds := Buffer(16, 0)
        if !DllCall("user32\GetWindowRect", "Ptr", LauncherGui.Hwnd, "Ptr", launcherBounds)
            throw OSError()
        for offset in [0, 4]
            NumPut("Int", Min(NumGet(bounds, offset, "Int"), NumGet(launcherBounds, offset, "Int")), bounds, offset)
        for offset in [8, 12]
            NumPut("Int", Max(NumGet(bounds, offset, "Int"), NumGet(launcherBounds, offset, "Int")), bounds, offset)
        anchorHwnd := ownerHwnd
    }
    lx := NumGet(bounds, 0, "Int")
    ly := NumGet(bounds, 4, "Int")
    lw := NumGet(bounds, 8, "Int") - lx
    lh := NumGet(bounds, 12, "Int") - ly
    dim := Gui("-Caption -Border -DPIScale +ToolWindow +Owner" ownerHwnd, "tes3np Native Prompt Backdrop")
    dim.BackColor := "000000"
    if anchorHwnd
        dim.NativePromptAnchorHwnd := anchorHwnd
    try {
        ; Set final geometry and opacity without exposing a construction surface.
        dim.Show("Hide x" lx " y" ly " w" lw " h" lh)
        dim.Opt("+E0x80000")
        if !DllCall("SetLayeredWindowAttributes", "Ptr", dim.Hwnd,
            "UInt", 0, "UChar", 165, "UInt", 2, "Int")
            throw OSError()
        return dim
    } catch {
        try dim.Destroy()
        throw
    }
}

; Reposition a retained backdrop to its owner's current physical bounds
; without changing visibility, activation or native ownership.
ResizeGoldPromptBackdrop(backdrop, owner)
{
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetWindowRect", "Ptr", owner.Hwnd, "Ptr", bounds)
        throw OSError()
    x := NumGet(bounds, 0, "Int"), y := NumGet(bounds, 4, "Int")
    w := NumGet(bounds, 8, "Int") - x, h := NumGet(bounds, 12, "Int") - y
    if !DllCall("SetWindowPos", "Ptr", backdrop.Hwnd, "Ptr", 0,
        "Int", x, "Int", y, "Int", w, "Int", h, "UInt", 0x14, "Int")
        throw OSError()
}

ShowCenteredGoldPrompt(dialog, backdrop, width, height)
{
    rect := Buffer(16, 0)
    ; Coverage may extend beyond a book; retain its original centering anchor.
    anchorHwnd := backdrop.HasOwnProp("NativePromptAnchorHwnd")
        ? backdrop.NativePromptAnchorHwnd : backdrop.Hwnd
    if !DllCall("user32\GetWindowRect", "Ptr", anchorHwnd, "Ptr", rect)
        throw Error("Unable to center update dialog.")
    left := NumGet(rect, 0, "Int")
    top := NumGet(rect, 4, "Int")
    dw := NumGet(rect, 8, "Int") - left
    dh := NumGet(rect, 12, "Int") - top
    monitor := MonitorFromPoint(left + dw // 2, top + dh // 2)
    MonitorGetWorkArea(monitor, &workLeft, &workTop, &workRight, &workBottom)
    x := Max(workLeft, Min(workRight - width, left + Round((dw - width) / 2)))
    y := Max(workTop, Min(workBottom - height, top + Round((dh - height) / 2)))
    PresentPreparedWindow(dialog, "w" width " h" height " x" x " y" y, backdrop)
}

CreateGoldNativePrompt(owner, title, width, height, backdrop := 0)
{
    ; A replacement dialog may reuse the already-presented owner dimmer.
    newBackdrop := !IsObject(backdrop)
    if newBackdrop
        backdrop := CreateGoldPromptBackdrop(owner)
    panel := 0
    try
    {
        panel := Gui("-Caption -Border -DPIScale +Owner" backdrop.Hwnd, title)
        SetAccessibleTextFont(panel, "s10 Norm", LauncherThemeFont())
        panel.MarginX := 0, panel.MarginY := 0
        panel.BackColor := "C5A45C"
        ; Keep the interior control so prompts that change height can resize the frame and fill together.
        panel.NativePromptBackground := panel.Add("Text",
            "x2 y2 w" (width - 4) " h" (height - 4) " Background171008")
        panel.NativePromptBackdrop := backdrop
        panel.NativePromptWidth := width
        panel.NativePromptHeight := height
        return panel
    }
    catch
    {
        if IsObject(panel)
            try panel.Destroy()
        if newBackdrop
            try backdrop.Destroy()
        throw
    }
}

AddGoldPromptCopy(panel, x, y, width, reservedHeight, text, centered := false)
{
    return AddGoldPromptCopyControl(panel, x, y, width, reservedHeight, text, centered).ExtraHeight
}

AddGoldPromptCopyControl(panel, x, y, width, reservedHeight, text, centered := false)
{
    options := "x" x " y" y " w" width " BackgroundTrans +Wrap"
    label := AddGoldPromptText(panel, options, text, centered)
    label.GetPos(, , , &measuredHeight)
    ; Leave a little room for independent font and control rounding when scaled.
    height := Max(reservedHeight, measuredHeight + 4)
    label.Move(, , , height)
    return {Control: label, ExtraHeight: height - reservedHeight}
}

AddGoldPromptText(panel, options, text, centered := false)
{
    label := panel.Add("Text", options (centered ? " Center" : ""), text)
    if centered
    {
        ; Native static controls can lose the named alignment option in the
        ; compiled runtime. Apply SS_CENTER to the HWND before measurement.
        hwnd := label.Hwnd
        style := DllCall("user32\GetWindowLongW", "Ptr", hwnd, "Int", -16, "UInt")
        if (style & 0x1F) != 1
        {
            DllCall("user32\SetWindowLongW", "Ptr", hwnd, "Int", -16,
                "UInt", (style & 0xFFFFFFE0) | 1, "Int")
            DllCall("user32\SetWindowPos", "Ptr", hwnd, "Ptr", 0,
                "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x237, "Int")
        }
        if (DllCall("user32\GetWindowLongW", "Ptr", hwnd, "Int", -16, "UInt") & 0x1F) != 1
            throw Error("Native text alignment could not be applied.")
    }
    return label
}

GrowGoldNativePrompt(panel, extraHeight)
{
    if extraHeight <= 0
        return
    panel.NativePromptHeight += extraHeight
    panel.NativePromptBackground.Move(, , , panel.NativePromptHeight - 4)
}

ShowGoldNativePrompt(panel, scale := unset)
{
    if !IsObject(panel) || !panel.HasOwnProp("NativePromptBackdrop")
        return
    if !IsSet(scale)
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(panel.NativePromptBackdrop,
            panel.NativePromptWidth, panel.NativePromptHeight))
    ScaleOwnedMenuContent(panel, scale)
    ShowCenteredGoldPrompt(panel, panel.NativePromptBackdrop,
        Round(panel.NativePromptWidth * scale), Round(panel.NativePromptHeight * scale))
}

CloseGoldNativePrompt(panel)
{
    if !IsObject(panel)
        return
    backdrop := panel.HasOwnProp("NativePromptBackdrop") ? panel.NativePromptBackdrop : 0
    ; Remove the dialog and dimmer as one presentation group.
    ownerStage := LiveInterfaceWindowHwnd(backdrop)
        && DllCall("IsWindowVisible", "Ptr", backdrop.Hwnd)
        && AcquireNativePresentation(backdrop)
    panelStage := LiveInterfaceWindowHwnd(panel)
        && DllCall("IsWindowVisible", "Ptr", panel.Hwnd)
        && AcquireNativePresentation(panel)
    try
    {
        try DestroyScaledMenu(panel)
        if IsObject(backdrop)
            try backdrop.Destroy()
    }
    finally
    {
        ReleaseNativePresentation(panel, panelStage)
        ReleaseNativePresentation(backdrop, ownerStage)
    }
}


; Lightweight owned notice using the established gold prompt palette and
; button renderer. No dimmer, modal lock, fake percentage or focus stealing.
global GameRecoveryNotice := 0

UpdateGameRecoveryNotice(record, status)
{
    global GameRecoveryNotice, LauncherGui
    if IsObject(GameRecoveryNotice) && GameRecoveryNotice.Record == record
    {
        if GameRecoveryNotice.Status.Text != status
            GameRecoveryNotice.Status.Text := status
        PositionOwnedMenuAtParent(GameRecoveryNotice.Panel, LauncherGui)
        AnimateGameRecoveryNoticeBar(GameRecoveryNotice)
        return
    }
    DisposeGameRecoveryNotice()
    panel := Gui("-Caption -Border -DPIScale +ToolWindow +Owner" LauncherGui.Hwnd, "Recovering Session")
    button := 0
    try
    {
        width := 540
        panel.MarginX := 0, panel.MarginY := 0
        panel.BackColor := "C5A45C"
        backdrop := panel.Add("Text", "x2 y2 w536 h184 Background171008")
        SetAccessibleTextFont(panel, "s14 Bold cC5A45C", LauncherThemeFont())
        heading := AddGoldPromptCopyControl(panel, 22, 14, 496, 30, "Recovering Session", true)
        extra := heading.ExtraHeight
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        name := record.CharacterLabel
        if StrLen(name) > 32
            name := SubStr(name, 1, 29) "..."
        character := AddGoldPromptCopyControl(panel, 22, 48 + extra, 496, 22, name, true)
        extra += character.ExtraHeight
        copy := AddGoldPromptCopyControl(panel, 22, 74 + extra, 496, 27,
            "Waiting for game client...", true)
        extra += copy.ExtraHeight
        copy.Control.Text := status
        ; Match PaintLoadingPanel: gold outline, dark brown track and
        ; turquoise fill (renderer COLORREF 0xA1AB55 = RGB 55ABA1).
        ; A moving segment indicates waiting, not percentage or countdown.
        panel.Add("Text", "x22 y" (109 + extra) " w496 h11 BackgroundC5A45C")
        track := panel.Add("Text", "x23 y" (110 + extra) " w494 h9 Background42341A")
        bar := panel.Add("Text", "x23 y" (110 + extra) " w124 h9 Background55ABA1")
        button := AddStyledButton(panel, 125, 137 + extra, 290, 34, "Cancel Recovery",
            CancelGameRecoveryNotice.Bind(record))
        height := 188 + extra
        backdrop.Move(, , , height - 4)
        panel.OnEvent("Close", CancelGameRecoveryNotice.Bind(record))
        panel.OnEvent("Escape", CancelGameRecoveryNotice.Bind(record))
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(LauncherGui, width, height))
        ScaleOwnedMenuContent(panel, scale)
        panel.Show("Hide w" Round(width * scale) " h" Round(height * scale))
        PositionOwnedMenuAtParent(panel, LauncherGui)
        PresentPreparedWindow(panel, "NA")
        GameRecoveryNotice := {Panel: panel, Record: record, Status: copy.Control, Button: button,
            Track: track, Bar: bar}
        AnimateGameRecoveryNoticeBar(GameRecoveryNotice)
    }
    catch
    {
        if IsObject(button)
            try UnregisterThemedControl(button)
        try DestroyScaledMenu(panel)
        throw
    }
}

AnimateGameRecoveryNoticeBar(notice)
{
    notice.Track.GetPos(&x, &y, &w, &h)
    segment := Max(1, Round(w / 4))
    travel := Max(0, w - segment)
    step := Mod(DllCall("GetTickCount64", "UInt64") // 250, 16)
    offset := Round(travel * (step <= 8 ? step : 16 - step) / 8)
    notice.Bar.Move(x + offset, y, segment, h)
    DllCall("RedrawWindow", "Ptr", notice.Track.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
    DllCall("RedrawWindow", "Ptr", notice.Bar.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x101)
}

DisposeGameRecoveryNotice()
{
    global GameRecoveryNotice
    notice := GameRecoveryNotice
    GameRecoveryNotice := 0
    if !IsObject(notice)
        return
    try UnregisterThemedControl(notice.Button)
    try DestroyScaledMenu(notice.Panel)
}
