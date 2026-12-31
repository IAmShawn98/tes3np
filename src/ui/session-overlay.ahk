; Shared launcher session-card presentation. No legacy session registry,
; extension file reader, or input dispatch. Owners supply their own callback.
; Historical helper names retained for existing regression fixtures.

NativeMacroOverlayTone(tone)
{
    colors := Map("neutral", "EDE1C9", "active", "E6BD61", "complete", "83B98B",
        "muted", "999999", "skipped", "AAAAAA", "warning", "E7A769")
    return colors.Has(tone) ? colors[tone] : ""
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

; Build a bounded, measured layout while hidden. All controls use the shared
; theme font. Profiles are resolved by the launcher, not from extension file paths.
CreateNativeMacroOverlay(spec, view, record, scale, maxHeight, title := "tes3np Extension Overlay")
{
    window := Gui("-Caption -Border +ToolWindow -DPIScale +E0x08080020", title)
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

; Two independently bound keycaps and two owner-supplied descriptions.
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
    ; matters here; input authorization belongs to the authenticated worker, not this card.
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


; The caller owns the stable callback pointer for its own lifetime. Hooks
; are limited to the target window's thread and PID. Polling remains active
; if hook registration is unavailable; no callback falls back to another owner.
TrackSessionOverlay(overlay, hwnd, callback, expectedPid := 0)
{
    StopNativeMacroOverlayTracking(overlay)
    pid := 0
    threadId := DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", &pid, "UInt")
    if !callback || !threadId || !pid || (expectedPid && pid != expectedPid)
        return false
    overlay.Tracking := {Hwnd: hwnd, ThreadId: threadId, PID: pid, Hook: 0}
    overlay.Tracking.Hook := DllCall("SetWinEventHook", "UInt", 0x800B, "UInt", 0x800B,
        "Ptr", 0, "Ptr", callback, "UInt", pid, "UInt", threadId, "UInt", 0, "Ptr")
    return !!overlay.Tracking.Hook
}
