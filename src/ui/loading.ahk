; Buffered interface updates and loading feedback.

BeginInterfaceUpdate(gui := 0, message := "", showLoading := false, totalSteps := 0, foregroundOnly := false, reserveResize := false)
{
    global CharacterPage, InterfaceUpdating, InterfaceUpdateDepth, InterfaceFrameCover, InterfaceUpdateGui, InterfaceCompletedSteps, InterfaceTotalSteps
    global InterfaceParentRedrawSuppressed
    InterfaceUpdateDepth += 1
    if InterfaceUpdateDepth > 1
    {
        if showLoading && IsObject(InterfaceFrameCover)
            EnsureInterfaceLoading()
        if message != ""
            SetInterfaceLoadingText(message)
        return
    }
    previousCritical := A_IsCritical
    Critical("On")
    try
    {
        SetTimer(ShowSlowInterfaceLoading, 0)
        startedAt := A_TickCount
        SetTimer(ReleaseInterfaceFrame, 0)
        ReleaseInterfaceFrame()
        target := IsObject(gui) ? gui : CharacterPage
        InterfaceUpdateGui := 0
        InterfaceParentRedrawSuppressed := false
        ; Hidden pages are already staged. WM_SETREDRAW(TRUE) would make a
        ; hidden book visible if an asynchronous macro import finishes there.
        targetWindow := LiveInterfaceWindowHwnd(target)
        if !targetWindow || !DllCall("IsWindowVisible", "Ptr", targetWindow)
            || DllCall("IsIconic", "Ptr", targetWindow)
            || (foregroundOnly && DllCall("GetForegroundWindow", "Ptr") != targetWindow)
            return
        InterfaceUpdateGui := target
        InterfaceCompletedSteps := 0
        InterfaceTotalSteps := Max(1, totalSteps ? totalSteps : DefaultLoadingSteps(InterfaceUpdateGui, message))
        InterfaceUpdating := true
        SetInterfaceLoadingText("Waiting for Jiub...")
        destination := reserveResize ? InterfaceResizeDestination(InterfaceUpdateGui) : 0
        InterfaceFrameCover := IsObject(destination)
            ? CaptureInterfaceFrame(InterfaceUpdateGui, showLoading, destination)
            : CaptureInterfaceFrame(InterfaceUpdateGui, showLoading)
        ; Keep the completed frame above the real owner. Top-level
        ; WM_SETREDRAW(FALSE) removes WS_VISIBLE and disturbs owned windows.
        if message != ""
            SetInterfaceLoadingText(message)
        if IsObject(InterfaceFrameCover) && !IsObject(InterfaceFrameCover.Panel)
            SetTimer(ShowSlowInterfaceLoading, -Max(1, 120 - (A_TickCount - startedAt)))
    }
    finally Critical(previousCritical)
}

; Only measured Book and Settings transitions opt in. Their final heights
; are not known before the old frame is captured; reserve the maximum
; onscreen vertical lane, not the whole monitor. Book resize re-centers
; at the launcher, while Settings retains its top-left and may add a scrollbar.
; The capture remains memory-only and is released by EndInterfaceUpdate.
InterfaceResizeDestination(gui)
{
    global CharacterPage, LauncherGui
    hwnd := LiveInterfaceWindowHwnd(gui)
    if !hwnd
        return 0
    rect := Buffer(16, 0)
    if !DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rect)
        return 0
    x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int")
    width := NumGet(rect, 8, "Int") - x, height := NumGet(rect, 12, "Int") - y
    book := IsObject(CharacterPage) && gui = CharacterPage
    ownerRect := Buffer(16, 0)
    owner := LiveInterfaceWindowHwnd(LauncherGui)
    if !owner || !DllCall("GetWindowRect", "Ptr", owner, "Ptr", ownerRect)
        return 0
    ox := NumGet(ownerRect, 0, "Int"), oy := NumGet(ownerRect, 4, "Int")
    ow := NumGet(ownerRect, 8, "Int") - ox, oh := NumGet(ownerRect, 12, "Int") - oy
    monitor := MonitorFromPoint(ox + ow // 2, oy + oh // 2)
    MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
    if book
        return {X: Max(left, Min(right - width, ox + (ow - width) // 2)),
            Y: top, Width: width, Height: bottom - top}
    ; Existing Settings Show retains its top-left. Limit the extra native
    ; capture to the visible monitor lane and possible vertical scrollbar.
    extraWidth := DllCall("GetSystemMetrics", "Int", 2, "Int")
    return {X: x, Y: y, Width: Max(width, Min(right - x, width + extraWidth)),
        Height: Max(height, bottom - y)}
}

LiveInterfaceWindowHwnd(window)
{
    if !IsObject(window)
        return 0
    hwnd := 0
    ; A destroyed AHK Gui is still an object, but reading Hwnd throws.
    try hwnd := window.Hwnd
    return hwnd && DllCall("IsWindow", "Ptr", hwnd) ? hwnd : 0
}

EndInterfaceUpdate()
{
    global CharacterPage, InterfaceUpdateGui, InterfaceUpdating, InterfaceUpdateDepth, InterfaceFrameCover
    global InterfaceParentRedrawSuppressed
    ; Be defensive about mismatched cleanup. A stray EndInterfaceUpdate must not
    ; drive the depth negative or dereference a GUI that has already been closed.
    if InterfaceUpdateDepth <= 0
    {
        InterfaceUpdateDepth := 0
        InterfaceUpdating := false
        InterfaceParentRedrawSuppressed := false
        return
    }
    InterfaceUpdateDepth -= 1
    if InterfaceUpdateDepth > 0
        return
    targetWindow := LiveInterfaceWindowHwnd(InterfaceUpdateGui)
    if !targetWindow
    {
        SetTimer(ShowSlowInterfaceLoading, 0)
        InterfaceUpdating := false
        InterfaceParentRedrawSuppressed := false
        InterfaceUpdateGui := 0
        ReleaseInterfaceFrame()
        return
    }
    previousCritical := Critical("On")
    try
    {
        ; Commit geometry and pointer state while the captured frame still
        ; covers the real window. This makes the first click after loading use
        ; the final controls even if the pointer never moved during the update.
        SyncDynamicButtonGeometry()
        ResetThemedPointerState()
        UpdateButtonHover()
        ; Complete every native child before removing the captured frame.
        PaintPreparedWindow(InterfaceUpdateGui)
        if IsObject(InterfaceFrameCover)
        {
            for layer in [InterfaceFrameCover.Gui, InterfaceFrameCover.Dim, InterfaceFrameCover.Card]
                if layerHwnd := LiveInterfaceWindowHwnd(layer)
                    DllCall("SetWindowPos", "Ptr", layerHwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
            ; DwmFlush synchronously waits for Desktop Window Manager and
            ; can hold the GUI thread indefinitely under GPU/remote-display
            ; contention; do not use it in an interactive menu transition.
        }
    }
    finally
    {
        try
        {
            SetTimer(ShowSlowInterfaceLoading, 0)
            InterfaceUpdating := false
            InterfaceParentRedrawSuppressed := false
            InterfaceUpdateGui := 0
            ReleaseInterfaceFrame()
        }
        finally Critical(previousCritical)
    }
}


; A transient owned window preserves the last visible frame during layout updates.
; Its bitmap stays in memory and is released after the completed redraw.

CaptureInterfaceFrame(sourceWindow, showLoading := false, destination := unset)
{
    if !DllCall("IsWindowVisible", "Ptr", sourceWindow.Hwnd)
        || DllCall("IsIconic", "Ptr", sourceWindow.Hwnd)
    {
        if showLoading
            LogLauncherEvent("EXPANSION | Native capture source window not visible.")
        return 0
    }
    rect := Buffer(16, 0)
    DllCall("GetClientRect", "Ptr", sourceWindow.Hwnd, "Ptr", rect)
    width := NumGet(rect, 8, "Int")
    height := NumGet(rect, 12, "Int")
    if width <= 0 || height <= 0
    {
        if showLoading
            LogLauncherEvent("EXPANSION | Native capture source window has no client area.")
        return 0
    }
    origin := Buffer(8, 0)
    DllCall("ClientToScreen", "Ptr", sourceWindow.Hwnd, "Ptr", origin)
    x := NumGet(origin, 0, "Int")
    y := NumGet(origin, 4, "Int")
    ; Source bounds anchor the progress card. For display Preview/Restore
    ; and opted-in measured resize transitions capture the full union from the desktop
    ; BEFORE any owned image, dim or loading card is shown. This avoids
    ; recapturing our own overlay and avoids a synthetic black filler.
    sourceX := x, sourceY := y, sourceWidth := width, sourceHeight := height
    expanded := false
    if IsSet(destination)
    {
        left := Min(x, destination.X)
        top := Min(y, destination.Y)
        right := Max(x + width, destination.X + destination.Width)
        bottom := Max(y + height, destination.Y + destination.Height)
        x := left, y := top, width := right - left, height := bottom - top
        expanded := x != sourceX || y != sourceY
            || width != sourceWidth || height != sourceHeight
    }
    screenDC := DllCall("GetDC", "Ptr", 0, "Ptr")
    memoryDC := DllCall("CreateCompatibleDC", "Ptr", screenDC, "Ptr")
    bitmap := DllCall("CreateCompatibleBitmap", "Ptr", screenDC, "Int", width, "Int", height, "Ptr")
    if !screenDC || !memoryDC || !bitmap
    {
        if showLoading
            LogLauncherEvent("EXPANSION | Native capture GDI allocation failed.")
        if bitmap
            DllCall("DeleteObject", "Ptr", bitmap)
        if memoryDC
            DllCall("DeleteDC", "Ptr", memoryDC)
        if screenDC
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", screenDC)
        return 0
    }
    previous := DllCall("SelectObject", "Ptr", memoryDC, "Ptr", bitmap, "Ptr")
    copied := DllCall("BitBlt", "Ptr", memoryDC, "Int", 0, "Int", 0,
        "Int", width, "Int", height, "Ptr", screenDC, "Int", x, "Int", y, "UInt", 0x00CC0020)
    DllCall("SelectObject", "Ptr", memoryDC, "Ptr", previous)
    DllCall("DeleteDC", "Ptr", memoryDC)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", screenDC)
    if !copied
    {
        if showLoading
            LogLauncherEvent("EXPANSION | Native capture screen BitBlt failed.")
        DllCall("DeleteObject", "Ptr", bitmap)
        return 0
    }
    cover := 0
    try
    {
        cover := Gui("-Caption -Border -DPIScale +ToolWindow +E0x08000000 +Owner" sourceWindow.Hwnd)
        ; Native extension panels are already smaller than the launcher. Avoid
        ; shrinking their progress card a second time relative to the root.
        cover.NativeMacroLoadingCard := sourceWindow.HasOwnProp("NativeMacroContentHeight") && !expanded
        face := cover.Add("Custom", "ClassStatic x0 y0 w" width " h" height " +0xE")
        DllCall("SendMessageW", "Ptr", face.Hwnd, "UInt", 0x172, "Ptr", 0, "Ptr", bitmap)
        PresentPreparedWindow(cover, "NA x" x " y" y " w" width " h" height)
        DllCall("SetWindowPos", "Ptr", cover.Hwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
        frame := {Gui: cover, Face: face, Bitmap: bitmap, Dim: 0, Card: 0, Panel: 0,
            X: x, Y: y, Width: width, Height: height, Expanded: expanded,
            SourceX: sourceX, SourceY: sourceY, SourceWidth: sourceWidth, SourceHeight: sourceHeight}
        if showLoading
        {
            ; Keep progress over the old, complete launcher rather than
            ; moving it to the center of a much larger desktop union.
            loading := CreateLoadingCard(cover, sourceX, sourceY, sourceWidth, sourceHeight)
            frame.Dim := loading.Dim
            frame.Card := loading.Card
            frame.Panel := loading.Panel
        }
        return frame
    }
    catch Error as err
    {
        if showLoading
        {
            ; Error type + first-party source line and operation are sufficient
            ; for diagnosis. Do not expose err.Message, paths or personal data.
            operation := SubStr(RegExReplace(err.What, "[^A-Za-z0-9_]", ""), 1, 70)
            LogLauncherEvent("EXPANSION | Native captured frame construction failed ("
                . Type(err) ", line " err.Line ", operation " operation ").")
        }
        if IsObject(cover)
            try cover.Destroy()
        DllCall("DeleteObject", "Ptr", bitmap)
        try ReportLoadingFailure(err)
        return 0
    }
}

ReleaseInterfaceFrame()
{
    global InterfaceFrameCover
    if !IsObject(InterfaceFrameCover)
        return
    frame := InterfaceFrameCover
    InterfaceFrameCover := 0
    ReleaseCapturedInterfaceFrame(frame)
}

ReleaseCapturedInterfaceFrame(frame)
{
    if !IsObject(frame)
        return
    stage := AcquireNativePresentation(frame.Gui)
    try
    {
        ; Avoid exposing an undimmed stale snapshot during cleanup.
        try frame.Gui.Hide()
        if IsObject(frame.Panel)
            DestroyLoadingCard(frame)
        ; Detach before deletion: the native Static control does not own our bitmap.
        try DllCall("SendMessageW", "Ptr", frame.Face.Hwnd, "UInt", 0x172, "Ptr", 0, "Ptr", 0)
        try frame.Gui.Destroy()
    }
    finally
    {
        ReleaseNativePresentation(frame.Gui, stage)
        DllCall("DeleteObject", "Ptr", frame.Bitmap)
    }
}

; Keep the proven screenshot cover unmodified. Native windows supply dimming
; and the status card, so bitmap alpha cannot erase the card text or progress bar.

NativeLoadingCardScale(width, height, enlarged := false)
{
    return enlarged ? Min(width / 560, height / 90) : width / 960
}

CreateLoadingCard(owner, x, y, width, height, message := unset, passive := false)
{
    global ButtonFaces, InterfaceLoadingText
    dim := 0, card := 0, panel := 0
    try
    {
        ; A passive card reports a pending asynchronous request without
        ; intercepting input (including Close/Escape) or dimming the owner.
        exStyle := passive ? "+E0x08000020" : "+E0x08000000"
        dim := Gui("-Caption -Border -DPIScale +ToolWindow " exStyle " +Owner" owner.Hwnd)
        dim.BackColor := "000000"
        dim.Show("Hide x" x " y" y " w" width " h" height)
        PrepareWindowDisplay(dim)
        card := Gui("-Caption -Border -DPIScale +ToolWindow " exStyle " +Owner" dim.Hwnd)
        card.BackColor := "C5A45C"
        ; Buttons overlay the painted dark panel, not the gold card border.
        card.ThemedButtonBackground := 0xFF161007
        enlarged := passive || (owner.HasOwnProp("NativeMacroLoadingCard") && owner.NativeMacroLoadingCard)
        scale := NativeLoadingCardScale(width, height, enlarged)
        cw := Max(1, Round(320 * scale))
        ch := Max(1, Round(68 * scale))
        SetAccessibleTextFont(card, "s" Max(1, Round(11 * scale * 96 / A_ScreenDPI)) " cC5A45C", LauncherThemeFont())
        panel := card.Add("Custom", "ClassStatic x0 y0 w" cw " h" ch, IsSet(message) ? message : InterfaceLoadingText)
        ButtonFaces[panel.Hwnd] := {Control: panel, Label: panel, Gui: card, Window: card.Hwnd, IsLabel: true,
            IsLoading: true, Progress: 0, State: "normal", Action: 0}
        AttachButtonPainter(panel.Hwnd)
        PrepareWindowDisplay(card)
        PresentPreparedWindow(card,
            "NA x" (x + Round((width - cw) / 2)) " y" (y + Round((height - ch) / 2)) " w" cw " h" ch,
            dim, FinishPreparedLoadingCard.Bind(dim, card, panel, passive))
        DllCall("SetWindowPos", "Ptr", card.Hwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
        ; Do not wait synchronously on DWM. The card is already painted and
        ; all three owned windows have been positioned before returning.
        return {Dim: dim, Card: card, Panel: panel}
    }
    catch as err
    {
        if IsObject(panel)
            try DestroyBookControl(panel)
        if IsObject(card)
            try card.Destroy()
        if IsObject(dim)
            try dim.Destroy()
        throw err
    }
}

FinishPreparedLoadingCard(dim, card, panel, passive := false)
{
    ; Preserve specialized paint and opacity inside the presentation transaction.
    DllCall("RedrawWindow", "Ptr", card.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
    PaintButtonNow(panel.Hwnd)
    DllCall("SetLayeredWindowAttributes", "Ptr", dim.Hwnd, "UInt", 0, "UChar", passive ? 0 : 130, "UInt", 2)
    DllCall("SetLayeredWindowAttributes", "Ptr", card.Hwnd, "UInt", 0, "UChar", 255, "UInt", 2)
    DllCall("SetWindowPos", "Ptr", dim.Hwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)
}

DestroyLoadingCard(loading)
{
    try DestroyBookControl(loading.Panel)
    try loading.Card.Destroy()
    try loading.Dim.Destroy()
}

SetLoadingCardProgress(panel, message, progress)
{
    global ButtonFaces
    panel.Text := message
    ButtonFaces[panel.Hwnd].Progress := progress
    PaintButtonNow(panel.Hwnd)
}

; Reset releases every cache-backed renderer/font before removing AppData.
; Render the final two states through the existing loading painter into
; ordinary GDI bitmaps first; the independent Static owns no themed resources.
CaptureResetLoadingBitmap(panel, message, progress, width, height)
{
    global ButtonFaces
    handle := panel.Hwnd, face := ButtonFaces[handle]
    dc := DllCall("GetDC", "Ptr", handle, "Ptr")
    memory := 0, bitmap := 0, selected := 0, complete := false
    oldProgress := face.Progress
    hadText := face.HasOwnProp("ProgressText")
    oldText := hadText ? face.ProgressText : ""
    try
    {
        if !dc
            throw Error("Reset loading surface is unavailable.")
        memory := DllCall("CreateCompatibleDC", "Ptr", dc, "Ptr")
        bitmap := DllCall("CreateCompatibleBitmap", "Ptr", dc, "Int", width, "Int", height, "Ptr")
        if !memory || !bitmap
            throw Error("Reset loading bitmap could not be created.")
        selected := DllCall("SelectObject", "Ptr", memory, "Ptr", bitmap, "Ptr")
        if !selected || selected = -1
            throw Error("Reset loading bitmap could not be selected.")
        face.Progress := progress, face.ProgressText := message
        PaintLoadingPanel(handle, memory, width, height)
        complete := true
        return bitmap
    }
    finally
    {
        face.Progress := oldProgress
        if hadText
            face.ProgressText := oldText
        else if face.HasOwnProp("ProgressText")
            face.DeleteProp("ProgressText")
        if selected && selected != -1
            DllCall("SelectObject", "Ptr", memory, "Ptr", selected)
        if memory
            DllCall("DeleteDC", "Ptr", memory)
        if dc
            DllCall("ReleaseDC", "Ptr", handle, "Ptr", dc)
        if bitmap && !complete
            DllCall("DeleteObject", "Ptr", bitmap)
    }
}

CreateResetLoadingHandoff()
{
    global InterfaceFrameCover
    if !IsObject(InterfaceFrameCover) || !IsObject(InterfaceFrameCover.Panel)
        throw Error("Reset loading presentation is unavailable.")
    panel := InterfaceFrameCover.Panel
    rect := Buffer(16, 0)
    if !DllCall("GetWindowRect", "Ptr", panel.Hwnd, "Ptr", rect)
        throw Error("Reset loading position is unavailable.")
    x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int")
    w := NumGet(rect, 8, "Int") - x, h := NumGet(rect, 12, "Int") - y
    if w <= 0 || h <= 0
        throw Error("Reset loading dimensions are invalid.")
    feedback := {Window: 0, Face: 0, ResetBitmap: 0, ReloadBitmap: 0}
    try
    {
        feedback.ResetBitmap := CaptureResetLoadingBitmap(panel, "Resetting AppData...", 0.7, w, h)
        feedback.ReloadBitmap := CaptureResetLoadingBitmap(panel, "Preparing to reload launcher...", 1, w, h)
        feedback.Window := Gui("-Caption -Border -DPIScale +AlwaysOnTop +ToolWindow +E0x08000000", "tes3np — Reset AppData")
        feedback.Face := feedback.Window.Add("Custom", "ClassStatic x0 y0 w" w " h" h " +0xE")
        DllCall("SendMessageW", "Ptr", feedback.Face.Hwnd, "UInt", 0x172, "Ptr", 0, "Ptr", feedback.ResetBitmap)
        feedback.Window.Show("NA x" x " y" y " w" w " h" h)
        DllCall("RedrawWindow", "Ptr", feedback.Window.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
        return feedback
    }
    catch
    {
        DestroyResetLoadingHandoff(feedback)
        throw
    }
}

ShowResetReloadFeedback(feedback)
{
    if !IsObject(feedback) || !LiveInterfaceWindowHwnd(feedback.Window)
        throw Error("Reset reload presentation is unavailable.")
    DllCall("SendMessageW", "Ptr", feedback.Face.Hwnd, "UInt", 0x172, "Ptr", 0, "Ptr", feedback.ReloadBitmap)
    DllCall("RedrawWindow", "Ptr", feedback.Window.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x185)
}

DestroyResetLoadingHandoff(feedback)
{
    if !IsObject(feedback)
        return
    if IsObject(feedback.Face)
        try DllCall("SendMessageW", "Ptr", feedback.Face.Hwnd, "UInt", 0x172, "Ptr", 0, "Ptr", 0)
    if IsObject(feedback.Window)
        try feedback.Window.Destroy()
    for bitmap in [feedback.ResetBitmap, feedback.ReloadBitmap]
        if bitmap
            DllCall("DeleteObject", "Ptr", bitmap)
    feedback.ResetBitmap := 0, feedback.ReloadBitmap := 0
}

ReportLoadingFailure(err)
{
    static reported := false
    ; Keep diagnostics free of credentials and personal file paths.
    detail := "Error type: " Type(err)
    try
    {
        DirCreate(AppDataDirectory)
        path := AppDataDirectory "\render-errors.log"
        FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") " Loading overlay: " detail "`n", path, "UTF-8")
        TrimDiagnosticLog(path)
    }
    if !reported
    {
        reported := true
        TrayTip("The loading overlay could not be displayed. Details were written to render-errors.log.", "tes3np")
    }
}

; Protect only the native cancel button's pixels from progress blits.
; The panel and the button remain themed AHK sibling controls in one GUI,
; but the panel renderer never overwrites the clickable button rectangle.
ProtectExpansionLoadingCancel(frame, cancelButton)
{
    global ButtonFaces
    if !IsObject(frame) || !IsObject(frame.Panel) || !IsObject(cancelButton)
        return false
    panelHwnd := frame.Panel.Hwnd
    if !ButtonFaces.Has(panelHwnd) || !DllCall("IsWindow", "Ptr", cancelButton.Hwnd)
        return false
    ButtonFaces[panelHwnd].ProtectedButtonHwnd := cancelButton.Hwnd
    ButtonFaces[panelHwnd].ProgressText := frame.Panel.Text
    ; Paint both surfaces once in z-order after the registration, without
    ; forcing the button to reappear after each progress update.
    PaintButtonNow(panelHwnd)
    PaintButtonNow(cancelButton.Hwnd)
    return true
}

; Update the auto-download's native loading card through the same
; renderer and ButtonFaces map used by the transactional import UI.
; Keep presentation state in the UI module, not the early game include.
UpdateExpansionLoadingProgress(frame, label, percent)
{
    global ButtonFaces
    if !IsObject(frame) || !IsObject(frame.Panel)
        return false
    hwnd := frame.Panel.Hwnd
    if !ButtonFaces.Has(hwnd)
        return false
    face := ButtonFaces[hwnd]
    progress := Max(0, Min(1, percent / 100))
    if face.HasOwnProp("ProgressText") && face.ProgressText == label && face.Progress = progress
        return false
    ; WM_SETTEXT can briefly expose the default Static background. Keep
    ; updates in the paint state so the caption and bar draw in one blit.
    face.ProgressText := label
    face.Progress := progress
    face.ProgressHeaderOnly := face.HasOwnProp("ProtectedButtonHwnd")
    try PaintButtonNow(hwnd)
    finally face.ProgressHeaderOnly := false
    return true
}

SetInterfaceLoadingText(message)
{
    global InterfaceLoadingText, InterfaceFrameCover, InterfaceUpdating, InterfaceCompletedSteps, InterfaceTotalSteps
    InterfaceLoadingText := message
    if InterfaceUpdating && !InStr(message, "Waiting for Jiub")
        InterfaceCompletedSteps += 1
    if IsObject(InterfaceFrameCover) && IsObject(InterfaceFrameCover.Panel)
    {
        progress := message = "Waiting for Jiub" ? 1 : Min(0.99, InterfaceCompletedSteps / InterfaceTotalSteps)
        SetLoadingCardProgress(InterfaceFrameCover.Panel, message, progress)
    }
}

LoadingMessageForButton(face)
{
    if face.HasOwnProp("LoadingText")
        return face.LoadingText
    text := face.Control.Text
    messages := Map("Add character", "Opening new character form...",
        "Edit", "Loading character settings...", "Remove", "Removing character...",
        "Save changes", "Saving character...", "Browse", "Choosing game executable...",
        "Manage Characters", "Opening character menu...", "Returning Fetcher", "Opening character menu...",
        "Start New Adventure", "Launching a new adventure...", "Macros", "Opening macros...",
        "Our Wiki", "Opening the NP wiki...", "Quit Launcher", "Closing launcher...",
        "Close", "Closing character menu...", "X", "Closing character editor...")
    return messages.Has(text) ? messages[text] : InStr(text, "Launch ") = 1 ? "Launching game..." : "Waiting for Jiub..."
}

EnsureInterfaceLoading()
{
    global InterfaceFrameCover
    if IsObject(InterfaceFrameCover.Panel)
        return
    frame := InterfaceFrameCover
    SetInterfaceLoadingText("Waiting for Jiub...")
    try loading := CreateLoadingCard(frame.Gui, frame.SourceX, frame.SourceY, frame.SourceWidth, frame.SourceHeight)
    catch Error as err
    {
        try ReportLoadingFailure(err)
        return
    }
    frame.Dim := loading.Dim
    frame.Card := loading.Card
    frame.Panel := loading.Panel
}

ButtonNeedsRenderCover(face)
{
    ; Settings owns its display preview and plain-save confirmation. Do not
    ; route it through the character editor cover by matching a shared caption.
    if face.Gui.HasOwnProp("SettingsAction") && face.Control = face.Gui.SettingsAction
        return false
    if face.HasOwnProp("CharacterName")
        return false
    text := face.Control.Text
    return text = "Manage Characters" || text = "Returning Fetcher" || text = "Edit"
        || text = "Add character" || text = "Save changes"
}

; Reveal a loading card only when real work is still running after 120 ms.
; Fast transitions stay covered only by the captured frame and complete immediately;
; there is no minimum display duration or artificial wait.

ShowSlowInterfaceLoading()
{
    global InterfaceUpdating, InterfaceFrameCover, InterfaceLoadingText
    if !InterfaceUpdating || !IsObject(InterfaceFrameCover) || IsObject(InterfaceFrameCover.Panel)
        return
    message := InterfaceLoadingText
    EnsureInterfaceLoading()
    SetInterfaceLoadingText(message)
}

CountLoadingDrawObjects(window)
{
    global ButtonFaces
    count := 0
    for handle, face in ButtonFaces
        if face.Window = window && DllCall("IsWindow", "Ptr", handle)
            count += 1
    return count
}

DefaultLoadingSteps(sourceWindow, message)
{
    draws := CountLoadingDrawObjects(sourceWindow.Hwnd)
    ; Account for the message, setting fields and the subsequent control paints.
    return draws + (message = "Loading character settings..." ? 6 : message = "Loading more settings..." ? 5 : 1)
}

LoadingStepsForButton(face)
{
    global Profiles, CharacterPage
    draws := CountLoadingDrawObjects(face.Window)
    text := face.Control.Text
    if text = "Manage Characters" || text = "Returning Fetcher"
        return draws + (IsObject(CharacterPage) ? 1 : 58 + Profiles.Length)
    if face.HasOwnProp("LoadingText") && face.LoadingText = "Saving character..."
        return draws + 3 + 3 * (Profiles.Length + (text = "Add character" ? 1 : 0))
    if text = "Save changes"
        return draws + 3 + 3 * Profiles.Length
    if text = "Remove"
        return draws + 3 + 3 * Max(0, Profiles.Length - 1)
    if text = "Edit" || text = "Add character"
        return draws + 7
    return draws + 1
}

