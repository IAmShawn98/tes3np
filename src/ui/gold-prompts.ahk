; Owner dimming, centering, and cleanup for the launcher's gold prompts.

CreateGoldPromptBackdrop(owner := 0)
{
    global LauncherGui
    ; Use the owner's physical bounds so the dimmer stays aligned at mixed DPI.
    if !owner
        owner := LauncherGui
    ownerHwnd := IsObject(owner) ? owner.Hwnd : owner
    bounds := Buffer(16, 0)
    if !ownerHwnd || !DllCall("user32\GetWindowRect", "Ptr", ownerHwnd, "Ptr", bounds)
        throw Error("Unable to locate owner for native prompt backdrop.")
    lx := NumGet(bounds, 0, "Int")
    ly := NumGet(bounds, 4, "Int")
    lw := NumGet(bounds, 8, "Int") - lx
    lh := NumGet(bounds, 12, "Int") - ly
    dim := Gui("-Caption -Border -DPIScale +ToolWindow +Owner" ownerHwnd, "tes3np Native Prompt Backdrop")
    dim.BackColor := "000000"
    try {
        dim.Show("NA x" lx " y" ly " w" lw " h" lh)
        WinSetTransparent(165, "ahk_id " dim.Hwnd)
        return dim
    } catch {
        try dim.Destroy()
        throw
    }
}

ShowCenteredGoldPrompt(dialog, backdrop, width, height)
{
    rect := Buffer(16, 0)
    if !DllCall("user32\GetWindowRect", "Ptr", backdrop.Hwnd, "Ptr", rect)
        throw Error("Unable to center update dialog.")
    left := NumGet(rect, 0, "Int")
    top := NumGet(rect, 4, "Int")
    dw := NumGet(rect, 8, "Int") - left
    dh := NumGet(rect, 12, "Int") - top
    monitor := MonitorFromPoint(left + dw // 2, top + dh // 2)
    MonitorGetWorkArea(monitor, &workLeft, &workTop, &workRight, &workBottom)
    x := Max(workLeft, Min(workRight - width, left + Round((dw - width) / 2)))
    y := Max(workTop, Min(workBottom - height, top + Round((dh - height) / 2)))
    dialog.Show("w" width " h" height " x" x " y" y)
}

CreateGoldNativePrompt(owner, title, width, height)
{
    backdrop := CreateGoldPromptBackdrop(owner)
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
        backdrop.Destroy()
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
    try DestroyScaledMenu(panel)
    if IsObject(backdrop)
        try backdrop.Destroy()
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
        return
    }
    DisposeGameRecoveryNotice()
    panel := Gui("-Caption -Border -DPIScale +ToolWindow +Owner" LauncherGui.Hwnd, "Recovering session")
    button := 0
    try
    {
        width := 540
        panel.MarginX := 0, panel.MarginY := 0
        panel.BackColor := "C5A45C"
        backdrop := panel.Add("Text", "x2 y2 w536 h184 Background171008")
        SetAccessibleTextFont(panel, "s14 Bold cC5A45C", LauncherThemeFont())
        heading := AddGoldPromptCopyControl(panel, 22, 14, 496, 30, "Recovering session...", true)
        extra := heading.ExtraHeight
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        name := record.CharacterLabel
        if StrLen(name) > 32
            name := SubStr(name, 1, 29) "..."
        character := AddGoldPromptCopyControl(panel, 22, 48 + extra, 496, 22, name, true)
        extra += character.ExtraHeight
        copy := AddGoldPromptCopyControl(panel, 22, 74 + extra, 496, 27,
            "Waiting for a fresh Online server status...", true)
        extra += copy.ExtraHeight
        copy.Control.Text := status
        ; The wait may be indefinite. Use a marquee, not a fictitious percent.
        bar := panel.Add("Progress", "x22 y" (109 + extra) " w496 h11 +0x8", 0)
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
        panel.Show("NA")
        DllCall("SendMessageW", "Ptr", bar.Hwnd, "UInt", 0x40A, "Ptr", 1, "Ptr", 60)
        GameRecoveryNotice := {Panel: panel, Record: record, Status: copy.Control, Button: button}
    }
    catch
    {
        if IsObject(button)
            try UnregisterThemedControl(button)
        try DestroyScaledMenu(panel)
        throw
    }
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
