; Stage first paint, position owned windows, and scale their native controls.

PrepareWindowDisplay(gui)
{
    ; Layered alpha hides construction paints while preserving the live controls.
    getter := A_PtrSize = 8 ? "GetWindowLongPtrW" : "GetWindowLongW"
    setter := A_PtrSize = 8 ? "SetWindowLongPtrW" : "SetWindowLongW"
    style := DllCall(getter, "Ptr", gui.Hwnd, "Int", -20, "Ptr")
    DllCall(setter, "Ptr", gui.Hwnd, "Int", -20, "Ptr", style | 0x80000, "Ptr")
    DllCall("SetLayeredWindowAttributes", "Ptr", gui.Hwnd, "UInt", 0, "UChar", 0, "UInt", 2)
}

RevealWindowDisplay(gui, book := false, paintButtons := true)
{
    ; DWM-staged pages paint their children in RevealPaintedPage.
    if paintButtons
        FinishButtonDisplay()
    ; The book retains its transparent outside area; the launcher is fully opaque.
    DllCall("SetLayeredWindowAttributes", "Ptr", gui.Hwnd, "UInt", book ? 0xFF00FF : 0,
        "UChar", 255, "UInt", book ? 3 : 2)
}

; Apply the color key by HWND so it works while the window is DWM-cloaked.
SetPageColorKey(gui, colorRef)
{
    if !IsObject(gui) || !DllCall("IsWindow", "Ptr", gui.Hwnd)
        return false
    gui.Opt("+E0x80000") ; WS_EX_LAYERED
    return DllCall("SetLayeredWindowAttributes", "Ptr", gui.Hwnd,
        "UInt", colorRef, "UChar", 255, "UInt", 1, "Int") != 0 ; LWA_COLORKEY
}

; Cloak pages while child controls paint so DWM presents the first frame complete.
; This preserves the Settings parchment's color key and keeps the launcher visible.
SetPageCompositorCloak(gui, cloak)
{
    if !IsObject(gui) || !DllCall("IsWindow", "Ptr", gui.Hwnd)
        return false
    value := Buffer(4, 0)
    NumPut("Int", cloak ? 1 : 0, value)
    try return DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", gui.Hwnd,
        "UInt", 13, "Ptr", value, "UInt", 4, "Int") = 0
    catch
        return false
}

RevealPaintedPage(gui)
{
    if !IsObject(gui) || !DllCall("IsWindow", "Ptr", gui.Hwnd)
        return
    ; RDW_INVALIDATE | RDW_ALLCHILDREN | RDW_UPDATENOW paints the controls before reveal.
    DllCall("RedrawWindow", "Ptr", gui.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0181)
    SetPageCompositorCloak(gui, false)
}

; Acquire only our own presentation cloak, not one held by another operation.
AcquireNativePresentation(gui)
{
    hwnd := LiveInterfaceWindowHwnd(gui)
    if !hwnd
        return false
    state := Buffer(4, 0)
    try
    {
        if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd,
            "UInt", 14, "Ptr", state, "UInt", 4, "Int") != 0
            || (NumGet(state, 0, "UInt") & 1)
            return false
    }
    catch
        return false
    return SetPageCompositorCloak(gui, true)
}

ReleaseNativePresentation(gui, acquired)
{
    if acquired && LiveInterfaceWindowHwnd(gui)
        SetPageCompositorCloak(gui, false)
}

PaintPreparedWindow(gui)
{
    if hwnd := LiveInterfaceWindowHwnd(gui)
        DllCall("RedrawWindow", "Ptr", hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0181)
}

; Size and style a new backdrop while hidden. Specialized paint callbacks
; finish before either acquired cloak is released.
PresentPreparedWindow(gui, options := "", backdrop := 0, finish := 0)
{
    backdropHwnd := LiveInterfaceWindowHwnd(backdrop)
    showBackdrop := backdropHwnd && !DllCall("IsWindowVisible", "Ptr", backdropHwnd)
    ownerStage := false, windowStage := false
    try
    {
        if showBackdrop
            ownerStage := AcquireNativePresentation(backdrop)
        if showBackdrop || !DllCall("IsWindowVisible", "Ptr", gui.Hwnd)
            windowStage := AcquireNativePresentation(gui)
        if showBackdrop
        {
            backdrop.Show("NA")
            PaintPreparedWindow(backdrop)
        }
        gui.Show(options)
        PaintPreparedWindow(gui)
        if IsObject(finish)
            finish.Call()
    }
    finally
    {
        ReleaseNativePresentation(gui, windowStage)
        ReleaseNativePresentation(backdrop, ownerStage)
    }
}

; Windows restores owned popups automatically. Stage the actual native GUI
; group without showing dormant windows or changing focus.
global LauncherRestoreStages := Map()
; A synchronous modal owner loop must not depend on a separate restore timer
; to reveal already-presented windows.
global LauncherRestoreModalDepth := 0

LauncherRestoreGui(hwnd)
{
    global LauncherGui
    root := LiveInterfaceWindowHwnd(LauncherGui)
    if !root || !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
        return 0
    if hwnd != root && DllCall("GetAncestor", "Ptr", hwnd, "UInt", 3, "Ptr") != root
        return 0
    gui := 0
    try gui := GuiFromHwnd(hwnd)
    return IsObject(gui) ? gui : 0
}

ReadNativeCloakState(hwnd)
{
    state := Buffer(4, 0)
    try
    {
        if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd,
            "UInt", 14, "Ptr", state, "UInt", 4, "Int") = 0
            return NumGet(state, 0, "UInt")
    }
    catch
    {
        return -1
    }
    return -1
}

; Cloaking an owner can propagate to its owned windows. Windows may clear a
; previously independent child cloak when the owner is uncloaked. Inspect
; the entire owned subtree BEFORE acquiring an owner stage, not afterward.
RestoreHasProtectedDescendant(parent)
{
    root := DllCall("GetAncestor", "Ptr", parent, "UInt", 3, "Ptr")
    hwnd := DllCall("GetTopWindow", "Ptr", 0, "Ptr")
    Loop 4096
    {
        if !hwnd
            return false
        next := DllCall("GetWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
        ; Inspect real native ownership even for non-AHK owned dialogs.
        if hwnd != parent && DllCall("GetAncestor", "Ptr", hwnd, "UInt", 3, "Ptr") = root
        {
            owner := DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr")
            Loop 64
            {
                if !owner
                    break
                if owner = parent
                {
                    state := ReadNativeCloakState(hwnd)
                    ; Unknown or independent application/shell cloak: do
                    ; not acquire an ancestor cloak that could overwrite it.
                    if state < 0 || (state & 3)
                        return true
                    break
                }
                owner := DllCall("GetWindow", "Ptr", owner, "UInt", 4, "Ptr")
            }
        }
        hwnd := next
    }
    ; An incomplete enumeration must not be treated as proof of safety.
    return true
}

StageLauncherRestoreWindow(hwnd)
{
    global LauncherRestoreStages
    gui := LauncherRestoreGui(hwnd)
    if !IsObject(gui) || LauncherRestoreStages.Has(hwnd)
        return
    ; Do not adopt inherited, shell or independent application cloaks.
    if ReadNativeCloakState(hwnd) != 0 || RestoreHasProtectedDescendant(hwnd)
        return
    if AcquireNativePresentation(gui)
        LauncherRestoreStages[hwnd] := gui
}

QueueLauncherRestorePresentation(hwnd)
{
    global LauncherGui, LauncherRestoreModalDepth
    ; Windows restores the existing native modal chain itself. Do not add
    ; deferred application cloaks while a synchronous modal owns the thread.
    if LauncherRestoreModalDepth || !IsObject(LauncherRestoreGui(hwnd))
        return
    StageLauncherRestoreWindow(LauncherGui.Hwnd)
    StageLauncherRestoreWindow(hwnd)
    ; Defer until the native operation returns, not a fixed loading interval.
    SetTimer(FinishLauncherRestorePresentation, -1)
}

HandleLauncherRestoreQuery(wParam, lParam, message, hwnd)
{
    global LauncherGui
    if hwnd = LiveInterfaceWindowHwnd(LauncherGui) && DllCall("IsIconic", "Ptr", hwnd)
        QueueLauncherRestorePresentation(hwnd)
    ; Leave the native WM_QUERYOPEN result unchanged.
}

HandleLauncherOwnedVisibility(wParam, lParam, message, hwnd)
{
    ; SW_PARENTOPENING is distinct from an application-requested Show.
    if wParam && lParam = 3
        QueueLauncherRestorePresentation(hwnd)
}

RestoreWindowCoveredByStage(hwnd, stages)
{
    Loop 64
    {
        if !hwnd
            return false
        if stages.Has(hwnd)
            return true
        hwnd := DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr")
    }
    return false
}

FinishLauncherRestorePresentation()
{
    global LauncherRestoreStages, LauncherGui
    SetTimer(FinishLauncherRestorePresentation, 0)
    if !LauncherRestoreStages.Count
        return
    stages := LauncherRestoreStages
    LauncherRestoreStages := Map()
    root := LiveInterfaceWindowHwnd(LauncherGui)
    try
    {
        if root && !DllCall("IsIconic", "Ptr", root)
        {
            ; Include visible owned GUIs even if individual notifications
            ; were coalesced. Never force a dormant popup to appear.
            hwnd := DllCall("GetTopWindow", "Ptr", 0, "Ptr")
            Loop 4096
            {
                if !hwnd
                    break
                next := DllCall("GetWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
                if DllCall("IsWindowVisible", "Ptr", hwnd)
                    && !DllCall("IsIconic", "Ptr", hwnd)
                {
                    gui := LauncherRestoreGui(hwnd)
                    ; Paint our staged subtrees (including owned native
                    ; controls) and ordinary visible surfaces. Leave
                    ; independently cloaked subtrees outside our stages alone.
                    if IsObject(gui) && (RestoreWindowCoveredByStage(hwnd, stages)
                        || ReadNativeCloakState(hwnd) = 0)
                        PaintPreparedWindow(gui)
                }
                hwnd := next
            }
        }
    }
    finally
    {
        for hwnd, gui in stages
            if hwnd != root
                ReleaseNativePresentation(gui, true)
        if root && stages.Has(root)
            ReleaseNativePresentation(stages[root], true)
    }
}

; Center the menu on its owner's current bounds, including while the menu is cloaked.
PositionOwnedMenuAtParent(menu, owner)
{
    if !IsObject(menu) || !DllCall("IsWindow", "Ptr", menu.Hwnd)
        return false
    ownerHwnd := IsObject(owner) ? owner.Hwnd : owner
    if !ownerHwnd || !DllCall("IsWindow", "Ptr", ownerHwnd)
        return false
    ownerRect := Buffer(16, 0), menuRect := Buffer(16, 0)
    if !DllCall("GetWindowRect", "Ptr", ownerHwnd, "Ptr", ownerRect)
        || !DllCall("GetWindowRect", "Ptr", menu.Hwnd, "Ptr", menuRect)
        return false
    ox := NumGet(ownerRect, 0, "Int"), oy := NumGet(ownerRect, 4, "Int")
    ow := NumGet(ownerRect, 8, "Int") - ox
    oh := NumGet(ownerRect, 12, "Int") - oy
    mw := NumGet(menuRect, 8, "Int") - NumGet(menuRect, 0, "Int")
    mh := NumGet(menuRect, 12, "Int") - NumGet(menuRect, 4, "Int")
    if mw <= 0 || mh <= 0 || ow <= 0 || oh <= 0
        return false
    ; Clamp to the owner's monitor work area.
    monitor := MonitorFromPoint(ox + ow // 2, oy + oh // 2)
    MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
    x := Max(left, Min(right - mw, ox + (ow - mw) // 2))
    y := Max(top, Min(bottom - mh, oy + (oh - mh) // 2))
    ; SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE.
    return DllCall("SetWindowPos", "Ptr", menu.Hwnd, "Ptr", 0,
        "Int", x, "Int", y, "Int", 0, "Int", 0,
        "UInt", 0x0015, "Int") != 0
}

; Owned menus inherit the scale already applied to the launcher.
GetOwnedMenuScale()
{
    global LauncherScale
    return Max(0.1, Min(1.0, LauncherScale / 100))
}

GetOwnedMenuFitScale(owner, width, height, horizontalMargin := 24, verticalMargin := 24)
{
    ; Prompt backdrops are deliberately hidden during construction.
    rect := Buffer(16, 0)
    if !DllCall("GetWindowRect", "Ptr", owner.Hwnd, "Ptr", rect)
        throw OSError()
    x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int")
    w := NumGet(rect, 8, "Int") - x, h := NumGet(rect, 12, "Int") - y
    monitor := MonitorFromPoint(x + w // 2, y + h // 2)
    MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
    return Max(0.1, Min(1.0, (right - left - horizontalMargin) / width,
        (bottom - top - verticalMargin) / height))
}

; Scale child bounds and fonts together to keep text aligned with hit targets.
; Keep generated fonts alive while the controls use them.

; Shared text measurement for future accessibility-aware layout passes.
; Uses the *current native font* instead of assuming a character/line count.
; Read-only: this helper never changes a window rectangle or font. A caller
; must first establish that the entire view can accommodate a reflow.
AccessibleLayoutDpi(control)
{
    ; AHK default DPI-scaled GUI coordinates are logical; GDI metrics are
    ; physical pixels. Explicitly mark the DPI-scaled layouts and probes.
    ; Existing unscaled pixel fixtures/callers keep their original units.
    return control.Gui.HasOwnProp("AccessibleLayoutDpi")
        ? control.Gui.AccessibleLayoutDpi : 1.0
}

CreateAccessibleLayoutGui(options := "", title := "")
{
    panel := Gui(options, title)
    SetAccessibleTextFont(panel, "s10 Norm", LauncherThemeFont())
    panel.AccessibleLayoutDpi := A_ScreenDPI / 96
    return panel
}

MeasureAccessibleWrappedText(control, caption, width)
{
    if !IsObject(control) || !DllCall("IsWindow", "Ptr", control.Hwnd)
        throw Error("Cannot measure a missing interface text control.")
    ; Blank dynamic status labels have no text footprint. Do not turn a
    ; legitimate empty state into a GDI measurement exception.
    if caption = ""
        return 0
    dc := DllCall("user32\GetDC", "Ptr", control.Hwnd, "Ptr")
    if !dc
        throw Error("Cannot acquire interface text metrics.")
    previous := 0
    try
    {
        font := DllCall("user32\SendMessageW", "Ptr", control.Hwnd,
            "UInt", 0x31, "Ptr", 0, "Ptr", 0)
        if font
            previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font, "Ptr")
        bounds := Buffer(16, 0)
        dpi := AccessibleLayoutDpi(control)
        NumPut("Int", 0, "Int", 0, "Int", Max(1, Floor(width * dpi)), "Int", 0, bounds)
        ; DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX.
        if !DllCall("user32\DrawTextW", "Ptr", dc, "WStr", caption, "Int", -1,
            "Ptr", bounds, "UInt", 0xC10)
            throw Error("Failed to measure wrapped interface text.")
        return Ceil(NumGet(bounds, 12, "Int") / dpi)
    }
    finally
    {
        if previous
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous, "Ptr")
        DllCall("user32\ReleaseDC", "Ptr", control.Hwnd, "Ptr", dc)
    }
}



; Returns the unshortened single-line glyph extent from the current native
; font. Never modifies the control or replaces a larger requested text size.
; Used by future horizontal layout preflights for names, buttons and headings.
MeasureAccessibleSingleLineText(control, caption)
{
    if !IsObject(control) || !DllCall("IsWindow", "Ptr", control.Hwnd)
        throw Error("Cannot measure a missing text control.")
    dc := DllCall("user32\GetDC", "Ptr", control.Hwnd, "Ptr")
    if !dc
        throw Error("Cannot obtain horizontal text metrics.")
    previous := 0
    try
    {
        font := DllCall("user32\SendMessageW", "Ptr", control.Hwnd,
            "UInt", 0x31, "Ptr", 0, "Ptr", 0)
        if font
            previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font, "Ptr")
        bounds := Buffer(8, 0)
        if !DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc,
            "WStr", caption, "Int", StrLen(caption), "Ptr", bounds, "Int")
            throw Error("Failed to measure horizontal interface text.")
        dpi := AccessibleLayoutDpi(control)
        return {Width: Ceil(NumGet(bounds, 0, "Int") / dpi),
            Height: Ceil(NumGet(bounds, 4, "Int") / dpi)}
    }
    finally
    {
        if previous
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous, "Ptr")
        DllCall("user32\ReleaseDC", "Ptr", control.Hwnd, "Ptr", dc)
    }
}


; Wrap oversized individual name tokens for the painted Book label only.
; Preserve the complete source name (including spaces and Unicode grapheme
; clusters). Ordinary word wrapping stays with DrawText, while long tokens
; receive explicit visual line breaks. Cache by actual native font and width
; so the macro process refresh does not repeatedly measure the same name.
PrepareAccessibleBookName(control, caption, width)
{
    width := Max(1, Round(width))
    font := DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x31,
        "Ptr", 0, "Ptr", 0, "Ptr")
    if control.HasOwnProp("AccessibleNameCache")
    {
        cache := control.AccessibleNameCache
        if cache.Font = font && cache.Width = width && cache.Caption == caption
            return cache.Display
    }
    display := "", cursor := 1
    while RegExMatch(caption, "\S+", &word, cursor)
    {
        display .= SubStr(caption, cursor, word.Pos - cursor)
        token := word[0]
        if MeasureAccessibleSingleLineText(control, token).Width <= width
            display .= token
        else
        {
            chunk := "", pos := 1
            while RegExMatch(token, "\X", &cluster, pos)
            {
                nextChunk := chunk cluster[0]
                if chunk != "" && MeasureAccessibleSingleLineText(control, nextChunk).Width > width
                {
                    display .= chunk "`n"
                    chunk := cluster[0]
                }
                else
                    chunk := nextChunk
                pos := cluster.Pos + cluster.Len
            }
            display .= chunk
        }
        cursor := word.Pos + word.Len
    }
    display .= SubStr(caption, cursor)
    control.AccessibleNameCache := {Font: font, Width: width,
        Caption: caption, Display: display}
    return display
}

; Pure geometry preflight for text-aware native layouts. Callers provide
; actual measured text heights, then check Feasible BEFORE moving any HWND.
; Items: {Id, Height, MinimumHeight, GapAfter, MinimumTop}.
; This does NOT change any control, font, button face or cached book state.
PlanAccessibleVerticalStack(items, top, availableBottom)
{
    if top < 0 || availableBottom < top
        throw Error("Invalid accessible layout bounds.")
    result := []
    cursor := top
    for item in items
    {
        if !IsObject(item) || !item.HasOwnProp("Id") || !item.HasOwnProp("Height")
            throw Error("Missing accessible layout item fields.")
        minimum := item.HasOwnProp("MinimumHeight") ? item.MinimumHeight : 0
        gap := item.HasOwnProp("GapAfter") ? item.GapAfter : 0
        minimumTop := item.HasOwnProp("MinimumTop") ? item.MinimumTop : 0
        if item.Height < 0 || minimum < 0 || gap < 0 || minimumTop < 0
            throw Error("Negative accessible layout measurement.")
        cursor := Max(cursor, minimumTop)
        height := Max(item.Height, minimum)
        result.Push({Id: item.Id, Top: cursor, Bottom: cursor + height,
            Height: height})
        cursor += height + gap
    }
    neededBottom := top
    for entry in result
        neededBottom := Max(neededBottom, entry.Bottom)
    overflow := Max(0, neededBottom - availableBottom)
    return {Feasible: overflow = 0, Items: result, NeededBottom: neededBottom,
        AvailableBottom: availableBottom, Overflow: overflow}
}



; Shared, non-mutating collision and bounds validator. Pass independent
; controls only: their native hit targets and matching painted faces are one
; logical unit, not two rectangles to collide with each other.
ValidateAccessibleControlRectangles(rectangles, parentWidth, parentHeight)
{
    if parentWidth <= 0 || parentHeight <= 0
        throw Error("Invalid accessible layout parent dimensions.")
    errors := [], seen := Map()
    for index, rect in rectangles
    {
        if !IsObject(rect) || !rect.HasOwnProp("Id")
            || !rect.HasOwnProp("X") || !rect.HasOwnProp("Y")
            || !rect.HasOwnProp("Width") || !rect.HasOwnProp("Height")
            throw Error("Incomplete accessible layout control rectangle.")
        if seen.Has(rect.Id)
            errors.Push("Duplicate control: " rect.Id)
        else
            seen[rect.Id] := true
        if rect.X < 0 || rect.Y < 0 || rect.Width < 0 || rect.Height < 0
            errors.Push("Negative rectangle: " rect.Id)
        if rect.X + rect.Width > parentWidth
            || rect.Y + rect.Height > parentHeight
            errors.Push("Offscreen rectangle: " rect.Id)
        for nextIndex, nextRect in rectangles
        {
            if nextIndex <= index
                continue
            if rect.X < nextRect.X + nextRect.Width
                && nextRect.X < rect.X + rect.Width
                && rect.Y < nextRect.Y + nextRect.Height
                && nextRect.Y < rect.Y + rect.Height
                errors.Push("Overlapping controls: " rect.Id " / " nextRect.Id)
        }
    }
    return {Feasible: errors.Length = 0, Errors: errors}
}




; Pure horizontal flow for full-width labels, headings, and buttons across
; native launcher views. TextWidth/TextHeight must be real GDI measurements,
; never shortened or silently downfitted. Wrap whole controls when needed.
PlanAccessibleMeasuredControlFlow(items, x, y, availableWidth,
    horizontalGap := 8, verticalGap := 8)
{
    if Min(x, y, availableWidth, horizontalGap, verticalGap) < 0
        throw Error("Invalid accessible horizontal layout bounds.")
    positions := [], errors := [], known := Map()
    cursorX := x, cursorY := y, rowHeight := 0
    for item in items
    {
        if !IsObject(item) || !item.HasOwnProp("Id")
            || !item.HasOwnProp("TextWidth") || !item.HasOwnProp("TextHeight")
            || !item.HasOwnProp("MinimumWidth") || !item.HasOwnProp("MinimumHeight")
            throw Error("Incomplete measured interface text control.")
        if known.Has(item.Id)
            errors.Push("Duplicate control name: " item.Id)
        known[item.Id] := true
        paddingX := item.HasOwnProp("PaddingX") ? item.PaddingX : 0
        paddingY := item.HasOwnProp("PaddingY") ? item.PaddingY : 0
        if Min(item.TextWidth, item.TextHeight, item.MinimumWidth,
            item.MinimumHeight, paddingX, paddingY) < 0
            throw Error("Negative measured interface text.")
        width := Max(item.MinimumWidth, item.TextWidth + 2 * paddingX)
        height := Max(item.MinimumHeight, item.TextHeight + 2 * paddingY)
        if width > availableWidth
        {
            errors.Push("Unbroken control too wide: " item.Id)
            continue
        }
        if cursorX > x && cursorX + width > x + availableWidth
        {
            cursorX := x
            cursorY += rowHeight + verticalGap
            rowHeight := 0
        }
        positions.Push({Id: item.Id, X: cursorX, Y: cursorY,
            Width: width, Height: height})
        cursorX += width + horizontalGap
        rowHeight := Max(rowHeight, height)
    }
    neededBottom := positions.Length ? cursorY + rowHeight : y
    return {Feasible: errors.Length = 0,
        Items: errors.Length ? [] : positions,
        NeededBottom: neededBottom, Errors: errors}
}

; Future layout commit primitive. Preflight EVERY destination before movement,
; record native control snapshots, and restore all controls if an operation fails.
; Coordinates passed here are actual GUI control coordinates. Do NOT route
; through the Character Book's BookS scaling helper: this primitive must also
; work for all other owned menus without multiplying the scale twice.
; This is not called by the live launcher until artwork/content fit is solved.
ApplyAccessibleControlLayout(gui, placements, logicalWidth, logicalHeight,
    validatedPlan := false)
{
    global ButtonFaces
    ; Fail closed. Only an explicit COMPLETE, artwork-safe layout plan may
    ; authorize moving any control. Sandbox smoke must also supply approval.
    if !validatedPlan
        return {Applied: false, Errors: ["Layout plan lacks complete validation."]}
    if !IsObject(gui) || !DllCall("IsWindow", "Ptr", gui.Hwnd)
        throw Error("Cannot apply layout to a missing window.")
    rectangles := [], snapshots := []
    for index, placement in placements
    {
        if !IsObject(placement) || !placement.HasOwnProp("Control")
            || !IsObject(placement.Control)
            || placement.Control.Gui.Hwnd != gui.Hwnd
            throw Error("Layout contains a control not owned by this window.")
        if !DllCall("IsWindow", "Ptr", placement.Control.Hwnd)
            throw Error("Layout contains a destroyed control.")
        rectangles.Push({Id: placement.Id, X: placement.X, Y: placement.Y,
            Width: placement.Width, Height: placement.Height})
        placement.Control.GetPos(&x, &y, &w, &h)
        snapshots.Push({Control: placement.Control, X: x, Y: y,
            Width: w, Height: h})
    }
    validity := ValidateAccessibleControlRectangles(
        rectangles, logicalWidth, logicalHeight)
    if !validity.Feasible
        return {Applied: false, Errors: validity.Errors}
    visible := DllCall("IsWindowVisible", "Ptr", gui.Hwnd)
    if visible
        DllCall("user32\SendMessageW", "Ptr", gui.Hwnd,
            "UInt", 0x000B, "Ptr", 0, "Ptr", 0) ; WM_SETREDRAW
    try
    {
        for entry in placements
        {
            ctrl := entry.Control
            ctrl.Move(entry.X, entry.Y, entry.Width, entry.Height)
            if ButtonFaces.Has(ctrl.Hwnd)
            {
                face := ButtonFaces[ctrl.Hwnd]
                face.X := entry.X, face.Y := entry.Y
                face.W := entry.Width, face.H := entry.Height
                if face.HasOwnProp("Control") && IsObject(face.Control)
                    && face.Control.Hwnd != ctrl.Hwnd
                    face.Control.Move(entry.X, entry.Y, entry.Width, entry.Height)
            }
        }
    }
    catch Error as err
    {
        ; The original snapshots are already in *physical* control pixels.
        ; Do not route them through BookS a second time during recovery.
        for snapshot in snapshots
        {
            try
            {
                ctrl := snapshot.Control
                ctrl.Move(snapshot.X, snapshot.Y, snapshot.Width, snapshot.Height)
                if ButtonFaces.Has(ctrl.Hwnd)
                {
                    face := ButtonFaces[ctrl.Hwnd]
                    face.X := snapshot.X, face.Y := snapshot.Y
                    face.W := snapshot.Width, face.H := snapshot.Height
                    if face.HasOwnProp("Control") && IsObject(face.Control)
                        && face.Control.Hwnd != ctrl.Hwnd
                        face.Control.Move(snapshot.X, snapshot.Y,
                            snapshot.Width, snapshot.Height)
                }
            }
        }
        throw err
    }
    finally
    {
        if visible
        {
            DllCall("user32\SendMessageW", "Ptr", gui.Hwnd,
                "UInt", 0x000B, "Ptr", 1, "Ptr", 0)
            DllCall("user32\RedrawWindow", "Ptr", gui.Hwnd,
                "Ptr", 0, "Ptr", 0, "UInt", 0x0181)
            ; Synchronize live hitbox geometry AND painter baselines before
            ; repainting. RepaintMenuButtons alone leaves BaseWidth stale.
            FinishButtonDisplay()
        }
    }
    return {Applied: true, Errors: []}
}


; Pure native draft of the complete Character + Macro Book geometry. This
; matches the offline Python feasibility model; it never moves HWNDs.
; The caller must measure actual text heights first, and only APPLY a
; feasible plan after considering any additional editor/overlay controls.
PlanAccessibleBookGeometry(descriptionHeight, macroTextHeight,
    characterRowHeight, macroRowHeight, workWidth, workHeight,
    characterCount := 10, macroCount := 4, showLimitNotice := false,
    uiScale := 1.0, dpiScale := 1.0,
    measuredCharacterNameWidth := -1, measuredMacroNameWidth := -1,
    completeControlMetrics := false, artworkStrategyValidated := false)
{
    if Min(descriptionHeight, macroTextHeight, characterRowHeight,
        macroRowHeight, workWidth, workHeight, characterCount, macroCount) < 0
        throw Error("Invalid Character Book measurements.")
    if characterCount > 10 || macroCount > 4
        throw Error("Character Book has more rows than existing controls.")
    if showLimitNotice && !characterCount
        throw Error("Character limit notice requires saved characters.")
    if uiScale <= 0 || dpiScale <= 0
        throw Error("Invalid owned-menu or monitor DPI scale.")
    characterPitch := Max(26, characterRowHeight + 3)
    macroPitch := Max(70, macroRowHeight + 12)
    descriptionBottom := 80 + Max(81, descriptionHeight)
    characterTop := Max(164, descriptionBottom + 3)
    characterBottom := characterCount
        ? characterTop + (characterCount - 1) * characterPitch + characterRowHeight
        : characterTop
    noticeTop := showLimitNotice ? Max(429, characterBottom + 8) : 0
    noticeBottom := showLimitNotice ? noticeTop + 25 : 0
    addTop := characterCount ? Max(540, characterBottom + 10, noticeBottom + 10)
        : Max(164, descriptionBottom + 3)
    leftActionBottom := characterCount ? addTop + 30 : addTop + 65
    macroTextBottom := 87 + Max(48, macroTextHeight)
    macroTop := Max(140, macroTextBottom + 10)
    macroBottom := macroCount
        ? macroTop + (macroCount - 1) * macroPitch + macroRowHeight
        : macroTop
    uploadTop := Max(188, macroBottom + 16)
    footerTop := Max(575, leftActionBottom + 5, uploadTop + 37)
    pageHeight := Max(650, footerTop + 75)
    ; Work-area values are physical pixels; Book geometry is logical.
    physicalScale := uiScale * dpiScale
    fits := workWidth >= Ceil(960 * physicalScale)
        && workHeight >= Ceil(pageHeight * physicalScale)
    ; A geometric fit is NOT approval to stretch the 960x650 painted book.
    ; Require measured names AND complete horizontal room before the live
    ; transaction may be enabled. -1 explicitly means not measured.
    requiresHorizontalReflow := (characterCount
        && measuredCharacterNameWidth > 140)
        || (macroCount && measuredMacroNameWidth > 125)
    liveApplicationReady := fits && pageHeight <= 650
        && measuredCharacterNameWidth >= 0 && measuredMacroNameWidth >= 0
        && completeControlMetrics && artworkStrategyValidated
        && !requiresHorizontalReflow
    return {Feasible: fits, RequiresArtworkExtension: pageHeight > 650,
        RequiresHorizontalReflow: requiresHorizontalReflow,
        LiveApplicationReady: liveApplicationReady,
        Width: 960, Height: fits ? pageHeight : 0,
        RequiredHeight: pageHeight, CharacterTop: characterTop,
        CharacterPitch: characterPitch, CharacterBottom: characterBottom,
        AddTop: addTop, ImportTop: characterCount ? 0 : addTop + 35,
        NoticeTop: noticeTop, NoticeBottom: noticeBottom,
        WipeTop: characterCount ? footerTop + 2 : 0,
        MacroTop: macroTop, MacroPitch: macroPitch,
        MacroBottom: macroBottom, UploadTop: uploadTop, FooterTop: footerTop}
}

ScaleOwnedMenuContent(gui, scale)
{
    if !IsObject(gui) || !DllCall("IsWindow", "Ptr", gui.Hwnd)
        return
    scale := Max(0.1, Min(1.0, scale))
    previous := gui.HasOwnProp("OwnedContentScale") ? gui.OwnedContentScale : 1.0
    if Abs(previous - scale) < 0.001
        return
    ratio := scale / previous
    previousFonts := gui.HasOwnProp("OwnedGeneratedFonts") ? gui.OwnedGeneratedFonts : []
    newFonts := [], fontCache := Map(), retainedFonts := Map()
    ; Record allocations before assigning them to native controls. A partial
    ; resize must still leave the page owning both generations of fonts.
    ownedFonts := previousFonts.Clone()
    gui.OwnedGeneratedFonts := ownedFonts
    ; Preserve WS_VISIBLE and stage visible menus during font/geometry changes.
    visible := DllCall("IsWindowVisible", "Ptr", gui.Hwnd)
    stage := visible && AcquireNativePresentation(gui)
    try
    {
        for control in gui
        {
            if !DllCall("IsWindow", "Ptr", control.Hwnd)
                continue
            control.GetPos(&cx, &cy, &cw, &ch)
            control.Move(Round(cx * ratio), Round(cy * ratio),
                Max(1, Round(cw * ratio)), Max(1, Round(ch * ratio)))
            oldFont := DllCall("SendMessageW", "Ptr", control.Hwnd,
                "UInt", 0x0031, "Ptr", 0, "Ptr", 0, "Ptr") ; WM_GETFONT
            if !oldFont
                continue
            if !fontCache.Has(oldFont)
            {
                definition := Buffer(92, 0) ; LOGFONTW
                if DllCall("gdi32\GetObjectW", "Ptr", oldFont,
                    "Int", definition.Size, "Ptr", definition, "Int") < 92
                {
                    retainedFonts[oldFont] := true
                    continue
                }
                height := NumGet(definition, 0, "Int")
                if height = 0
                {
                    retainedFonts[oldFont] := true
                    continue
                }
                NumPut("Int", Round(height * ratio), definition, 0)
                NumPut("Int", 0, definition, 4) ; let GDI derive font width
                scaledFont := DllCall("gdi32\CreateFontIndirectW",
                    "Ptr", definition, "Ptr")
                if !scaledFont
                {
                    retainedFonts[oldFont] := true
                    continue
                }
                fontCache[oldFont] := scaledFont
                ownedFonts.Push(scaledFont)
                newFonts.Push(scaledFont)
            }
            ; WM_SETFONT, redraw=0; RevealPaintedPage handles one final paint.
            DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x0030,
                "Ptr", fontCache[oldFont], "Ptr", 0)
        }
        for font in previousFonts
            if retainedFonts.Has(font)
                newFonts.Push(font)
            else
                DllCall("gdi32\DeleteObject", "Ptr", font)
        gui.OwnedGeneratedFonts := newFonts
        gui.OwnedContentScale := scale
        if stage
            PaintPreparedWindow(gui)
    }
    finally ReleaseNativePresentation(gui, stage)
}

; Character Book is cached after Close. A saved Interface Text change must
; also update this hidden menu when it is next opened, without rebuilding
; its macro/editor data or shifting any control rectangles.
RefreshCachedBookTextPreference(book)
{
    global AccessibilityTextSize
    if !IsObject(book) || !DllCall("IsWindow", "Ptr", book.Hwnd)
        return
    previous := book.HasOwnProp("InterfaceFontMode") ? book.InterfaceFontMode : AccessibilityTextSize
    if previous = AccessibilityTextSize
        return
    ratio := AccessibilityFontMultiplier() / AccessibilityFontMultiplier(previous)
    previousFonts := book.HasOwnProp("OwnedGeneratedFonts") ? book.OwnedGeneratedFonts : []
    generated := previousFonts.Clone()
    book.OwnedGeneratedFonts := generated
    nextFonts := [], retainedFonts := Map(), fontCache := Map()
    for control in book
    {
        if !DllCall("IsWindow", "Ptr", control.Hwnd)
            continue
        oldFont := DllCall("SendMessageW", "Ptr", control.Hwnd,
            "UInt", 0x0031, "Ptr", 0, "Ptr", 0, "Ptr")
        if !oldFont
            continue
        if !fontCache.Has(oldFont)
        {
            definition := Buffer(92, 0)
            if DllCall("gdi32\GetObjectW", "Ptr", oldFont, "Int", definition.Size,
                "Ptr", definition, "Int") < 92
            {
                retainedFonts[oldFont] := true
                continue
            }
            height := NumGet(definition, 0, "Int")
            if !height
            {
                retainedFonts[oldFont] := true
                continue
            }
            NumPut("Int", (height < 0 ? -1 : 1) * Max(1, Round(Abs(height) * ratio)),
                definition, 0)
            NumPut("Int", 0, definition, 4)
            nextFont := DllCall("gdi32\CreateFontIndirectW", "Ptr", definition, "Ptr")
            if !nextFont
            {
                retainedFonts[oldFont] := true
                continue
            }
            fontCache[oldFont] := nextFont
            generated.Push(nextFont)
            nextFonts.Push(nextFont)
        }
        if fontCache.Has(oldFont)
            DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x0030,
                "Ptr", fontCache[oldFont], "Ptr", 0)
    }
    for font in previousFonts
    {
        if retainedFonts.Has(font)
            nextFonts.Push(font)
        else
            DllCall("gdi32\DeleteObject", "Ptr", font)
    }
    book.OwnedGeneratedFonts := nextFonts
    book.InterfaceFontMode := AccessibilityTextSize
}

DestroyScaledMenu(gui)
{
    fonts := gui.HasOwnProp("OwnedGeneratedFonts") ? gui.OwnedGeneratedFonts : []
    gui.Destroy()
    for font in fonts
        DllCall("gdi32\DeleteObject", "Ptr", font)
    gui.OwnedGeneratedFonts := []
}
