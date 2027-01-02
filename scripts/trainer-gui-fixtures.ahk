; Desktop-only native Trainer regression. All files belong to the disposable
; launcher check profile. A typed fake worker exercises the book/controller
; without opening any game, starting a process, registering a game hotkey or
; importing an extension. Actual themed HWND messages drive visible controls.

CTGuiFixtureWait(predicate, message)
{
    began := A_TickCount
    while !predicate.Call()
    {
        if A_TickCount - began >= 3000
            throw Error(message)
        Sleep(15)
    }
}

CTGuiFixtureAssert(condition, message)
{
    if !condition
        throw Error(message)
}

CTGuiFixtureButton(panel, caption)
{
    global ButtonFaces
    found := 0
    for _, face in ButtonFaces
        if face.Gui = panel && !face.HasOwnProp("IsLabel") && face.Control.Text = caption
        {
            if IsObject(found)
                throw Error("Ambiguous Trainer fixture button.")
            found := face.Control
        }
    if !IsObject(found)
        throw Error("Missing Trainer fixture button: " caption)
    return found
}

CTGuiFixtureActivate(control, predicate, mouse := false, step := "themed control")
{
    global PressedButton, ButtonFaces
    WriteMenuSmokeProgress("STEP | Trainer | " step " | START")
    handle := control.Hwnd
    CTGuiFixtureAssert(ButtonFaces.Has(handle) && control.Enabled && control.Visible
        && DllCall("IsWindowVisible", "Ptr", handle)
        && DllCall("IsWindowEnabled", "Ptr", ButtonFaces[handle].Window),
        "Native Trainer control was not ready for input: " step)
    if mouse
    {
        CTGuiFixtureAssert(!PressedButton && !DllCall("GetCapture", "Ptr"), "Trainer input inherited capture.")
        point := 5 | (5 << 16)
        CTGuiFixtureAssert(DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0201, "Ptr", 1, "Ptr", point, "Int"),
            "Trainer button press could not be posted.")
        CTGuiFixtureWait(() => PressedButton = handle && DllCall("GetCapture", "Ptr") = handle,
            "Trainer button did not acquire capture.")
        CTGuiFixtureAssert(DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0202, "Ptr", 0, "Ptr", point, "Int"),
            "Trainer button release could not be posted.")
    }
    else
        CTGuiFixtureAssert(DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0100, "Ptr", 0x0D, "Ptr", 0, "Int"),
            "Trainer button key could not be posted.")
    CTGuiFixtureWait(predicate, "Native Trainer control did not complete its action: " step)
    CTGuiFixtureAssert(!PressedButton && !DllCall("GetCapture", "Ptr"), "Trainer action retained capture: " step)
    WriteMenuSmokeProgress("STEP | Trainer | " step " | PASS")
}

; Only the exact same-process, same-thread, owner-bound standard Windows
; dialog can be answered. The native activation hook is required because a
; deferred themed action can enter a blocking MsgBox before the fixture's
; ordinary AHK polling timer is scheduled. Never post desktop-wide keys.
CTGuiFixtureWindowText(handle, className := false)
{
    if className
        capacity := 64
    else
        capacity := DllCall("user32\GetWindowTextLengthW", "Ptr", handle, "Int") + 1
    if capacity < 1 || capacity > 512
        return ""
    chars := Buffer(capacity * 2, 0)
    length := className
        ? DllCall("user32\GetClassNameW", "Ptr", handle, "Ptr", chars, "Int", capacity, "Int")
        : DllCall("user32\GetWindowTextW", "Ptr", handle, "Ptr", chars, "Int", capacity, "Int")
    return length > 0 ? StrGet(chars, length, "UTF-16") : ""
}

CTGuiFixtureMatchPrompt(state, handle, activating := false)
{
    if !state.Armed || state.Posted || !handle || !DllCall("IsWindow", "Ptr", handle)
        return false
    pid := 0
    threadId := DllCall("GetWindowThreadProcessId", "Ptr", handle, "UInt*", &pid, "UInt")
    if pid != state.Pid || threadId != state.ThreadId
        || CTGuiFixtureWindowText(handle, true) != "#32770"
        || !(CTGuiFixtureWindowText(handle) == state.Title)
        return false
    if DllCall("GetWindow", "Ptr", handle, "UInt", 4, "Ptr") != state.Owner
    {
        state.Result := "expected title but wrong owner"
        return false
    }
    ; At HCBT_ACTIVATE the dialog is about to become active. Its child
    ; controls already exist even if visibility has not yet been applied.
    if !activating && !DllCall("IsWindowVisible", "Ptr", handle)
        return false
    child := DllCall("GetWindow", "Ptr", handle, "UInt", 5, "Ptr")
    expectedCopy := false
    while child
    {
        if CTGuiFixtureWindowText(child, true) = "Static" && CTGuiFixtureWindowText(child) == state.Copy
        {
            expectedCopy := true
            break
        }
        child := DllCall("GetWindow", "Ptr", child, "UInt", 2, "Ptr")
    }
    if !expectedCopy
    {
        state.Result := "expected title and owner but wrong confirmation copy"
        return false
    }
    button := DllCall("GetDlgItem", "Ptr", handle, "Int", state.Button, "Ptr")
    if !button || CTGuiFixtureWindowText(button, true) != "Button"
        || !DllCall("IsWindowEnabled", "Ptr", button)
    {
        state.Result := "expected confirmation button unavailable"
        return false
    }
    ; BM_CLICK is posted to the actual, exact standard button. The activation
    ; has completed when the queued message is delivered. Do not send Enter
    ; to the foreground or acknowledge an error with merely the same title.
    if !DllCall("PostMessageW", "Ptr", button, "UInt", 0x00F5, "Ptr", 0, "Ptr", 0, "Int")
    {
        state.Result := "confirmation button message could not be posted"
        return false
    }
    state.Posted := true, state.Hwnd := handle, state.Result := activating ? "native activation" : "same-thread polling"
    return true
}

CTGuiFixtureReply(state)
{
    if !state.Armed || state.Posted
        return
    ; Fallback for a dialog that was already visible when activation was
    ; observed. Raw identity checks in the matcher are still mandatory.
    for handle in WinGetList("ahk_class #32770 ahk_pid " state.Pid)
        if CTGuiFixtureMatchPrompt(state, handle)
            return
}

CTGuiFixturePromptHook(state, code, wParam, lParam)
{
    ; WH_CBT is attached only to this script's native GUI thread. Do not
    ; block activation, throw across the callback boundary, or install a
    ; system-wide hook. The fallback may still observe an initialized dialog.
    if code = 5 ; HCBT_ACTIVATE
    {
        try CTGuiFixtureMatchPrompt(state, wParam, true)
        catch
            state.Result := "native confirmation observer failed"
    }
    return DllCall("user32\CallNextHookEx", "Ptr", 0, "Int", code,
        "UPtr", wParam, "Ptr", lParam, "Ptr")
}

CTGuiFixturePromptAction(owner, control, title, copy, button, predicate, step)
{
    global AppDataDirectory
    CTGuiFixtureAssert(A_Args.Length && A_Args[1] = "--check-trainer-gui"
        && InStr(AppDataDirectory, A_Temp "\tes3np-launcher-check-") = 1,
        "Automatic confirmation is restricted to the disposable Trainer GUI fixture.")
    CTGuiFixtureAssert(control.Gui.Hwnd = owner.Hwnd && DllCall("IsWindowEnabled", "Ptr", owner.Hwnd)
        && control.Enabled && control.Visible, "Confirmation fixture owner must start enabled and ready.")
    state := {Owner: owner.Hwnd, Title: title, Copy: copy, Button: button,
        ThreadId: DllCall("GetCurrentThreadId", "UInt"), Pid: DllCall("GetCurrentProcessId", "UInt"),
        Armed: true, Posted: false, Hwnd: 0, Result: "expected native confirmation not observed"}
    ; Callback is fast only because the hook is installed on the known
    ; current OS thread, and it performs bounded native reads and posting.
    callback := CallbackCreate(CTGuiFixturePromptHook.Bind(state), "F", 3)
    hook := 0, reply := CTGuiFixtureReply.Bind(state)
    try
    {
        hook := DllCall("user32\SetWindowsHookExW", "Int", 5, "Ptr", callback, "Ptr", 0,
            "UInt", state.ThreadId, "Ptr")
        CTGuiFixtureAssert(hook, "Could not install fixture-only native confirmation observer.")
        SetTimer(reply, 25)
        CTGuiFixtureActivate(control, () => state.Posted && predicate.Call(), false, step)
        CTGuiFixtureAssert(state.Posted && state.Hwnd && !DllCall("IsWindow", "Ptr", state.Hwnd),
            "Expected native Windows confirmation was not automatically closed: " step)
        WriteMenuSmokeProgress("STEP | Trainer | " step " | automatic reply via " state.Result)
    }
    catch Error as err
    {
        throw Error(err.Message " (confirmation: " state.Result ")")
    }
    finally
    {
        state.Armed := false
        SetTimer(reply, 0)
        ; The hook's callback stays alive if unhooking unexpectedly fails;
        ; this disposable test process will terminate rather than expose
        ; Windows to a freed callback pointer.
        if hook && !DllCall("user32\UnhookWindowsHookEx", "Ptr", hook, "Int")
            throw Error("Could not remove fixture-only native confirmation observer.")
        CallbackFree(callback)
    }
}

CTGuiFixtureParchmentPicture(panel, frame, width, height)
{
    ; Check the actual visible child and the STATIC-owned bitmap separately,
    ; then borrow its pixels exactly as the Book painter does. Diagnostics
    ; disclose only native dimensions and artwork colors, never owner data.
    picture := panel.TrainerParchment.Hwnd
    rect := Buffer(16, 0), origin := Buffer(8, 0)
    CTGuiFixtureAssert(DllCall("GetClientRect", "Ptr", picture, "Ptr", rect),
        "Could not read Trainer parchment picture client dimensions.")
    DllCall("MapWindowPoints", "Ptr", picture, "Ptr", panel.Hwnd, "Ptr", origin, "UInt", 1)
    pw := NumGet(rect, 8, "Int"), ph := NumGet(rect, 12, "Int")
    px := NumGet(origin, 0, "Int"), py := NumGet(origin, 4, "Int")
    dimensions := "client=" width "x" height " picture=" pw "x" ph " at " px "," py
    CTGuiFixtureAssert(px = 0 && py = 0 && pw = width && ph = height,
        "Trainer parchment picture geometry mismatch: " dimensions)
    nativeBitmap := DllCall("SendMessageW", "Ptr", picture, "UInt", 0x0173,
        "Ptr", 0, "Ptr", 0, "Ptr")
    info := Buffer(A_PtrSize = 8 ? 32 : 24, 0)
    CTGuiFixtureAssert(nativeBitmap && DllCall("gdi32\GetObjectW", "Ptr", nativeBitmap,
        "Int", info.Size, "Ptr", info, "Int"),
        "Visible Trainer parchment STATIC has no readable bitmap: " dimensions)
    bw := NumGet(info, 4, "Int"), bh := Abs(NumGet(info, 8, "Int"))
    dimensions .= " bitmap=" bw "x" bh " bpp=" NumGet(info, 18, "UShort") " frame=" frame.Key
    CTGuiFixtureAssert(bw = pw && bh = ph,
        "Visible Trainer parchment bitmap geometry mismatch: " dimensions)
    windowDC := DllCall("GetDC", "Ptr", panel.Hwnd, "Ptr"), dc := 0
    bitmap := 0, previous := 0
    CTGuiFixtureAssert(windowDC, "Could not inspect Trainer parchment picture.")
    try
    {
        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", windowDC, "Ptr")
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", windowDC, "Int", 1, "Int", 1, "Ptr")
        CTGuiFixtureAssert(dc && bitmap, "Could not prepare a Trainer parchment pixel probe.")
        previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        CTGuiFixtureAssert(previous && previous != -1, "Could not select the Trainer parchment pixel probe.")
        for point in [[0,0], [width//2,height//2]]
        {
            bounds := {Picture: picture, X: point[1], Y: point[2], Width: pw, Height: ph}
            detail := dimensions " sample=" point[1] "," point[2]
            CTGuiFixtureAssert(CopyNativeBookPictureSlice(bounds, dc, 1, 1),
                "Could not copy visible Trainer parchment bitmap sample: " detail)
            actual := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 0, "Int", 0, "UInt")
            expected := DllCall("gdi32\GetPixel", "Ptr", frame.DC, "Int", point[1], "Int", point[2], "UInt")
            CTGuiFixtureAssert(actual != 0xFFFFFFFF && expected != 0xFFFFFFFF && actual = expected,
                "Visible Trainer parchment picture does not match its shared raster: " detail
                    " actual=" Format("0x{:08X}", actual) " expected=" Format("0x{:08X}", expected))
        }
    }
    finally
    {
        if previous && previous != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
        if dc
            DllCall("gdi32\DeleteDC", "Ptr", dc)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        DllCall("ReleaseDC", "Ptr", panel.Hwnd, "Ptr", windowDC)
    }
}

CTGuiFixtureCaption(panel, label, kind, parchment := false)
{
    global NativeGoldCaptionCallback, SettingsParchmentFrames
    hwnd := label.Hwnd, reference := 0
    style := DllCall("user32\GetWindowLongW", "Ptr", hwnd, "Int", -20, "UInt")
    detail := kind " style=" Format("0x{:08X}", style)
    CTGuiFixtureAssert((!parchment || (style & 0x20)) && DllCall("IsWindowVisible", "Ptr", hwnd),
        "Trainer Action List inherited an opaque focus or feedback caption: " detail)
    CTGuiFixtureAssert(IsSet(NativeGoldCaptionCallback)
        && DllCall("comctl32\GetWindowSubclass", "Ptr", hwnd,
            "Ptr", NativeGoldCaptionCallback, "UPtr", 1, "UPtr*", &reference, "Int")
        && reference = (parchment ? panel.Hwnd : 0),
        "Trainer caption is not bound to its expected native surface: " detail)
    rect := Buffer(16, 0), origin := Buffer(8, 0)
    CTGuiFixtureAssert(DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rect),
        "Could not read native Trainer caption rectangle: " detail)
    DllCall("MapWindowPoints", "Ptr", hwnd, "Ptr", panel.Hwnd, "Ptr", origin, "UInt", 1)
    x := NumGet(origin, 0, "Int"), y := NumGet(origin, 4, "Int")
    w := NumGet(rect, 8, "Int"), h := NumGet(rect, 12, "Int")
    CTGuiFixtureAssert(w >= 3 && h >= 3 && x >= 0 && y >= 0 && (!parchment || SettingsParchmentFrames.Has(panel.Hwnd)),
        "Missing Trainer caption geometry: " detail)
    frame := parchment ? SettingsParchmentFrames[panel.Hwnd] : 0
    screen := DllCall("GetDC", "Ptr", panel.Hwnd, "Ptr"), dc := 0
    bitmap := 0, previous := 0, brush := 0
    CTGuiFixtureAssert(screen, "Could not inspect native Trainer parchment caption: " detail)
    try
    {
        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", screen, "Ptr")
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", screen, "Int", w, "Int", h, "Ptr")
        CTGuiFixtureAssert(dc && bitmap, "Could not allocate caption pixel probe: " detail)
        previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        brush := DllCall("gdi32\CreateSolidBrush", "UInt", 0xFF00FF, "Ptr")
        CTGuiFixtureAssert(previous && previous != -1 && brush
            && DllCall("FillRect", "Ptr", dc, "Ptr", rect, "Ptr", brush),
            "Could not initialize caption pixel probe: " detail)
        ; Use the installed native callback (not a direct call to the painter).
        ; Its print path shares the same buffer/renderer as normal WM_PAINT.
        DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x0318,
            "Ptr", dc, "Ptr", 4, "Ptr")
        for point in [[0,0], [w-1,0], [0,h-1], [w-1,h-1]]
        {
            actual := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", point[1], "Int", point[2], "UInt")
            expected := parchment ? DllCall("gdi32\GetPixel", "Ptr", frame.DC,
                "Int", x + point[1], "Int", y + point[2], "UInt") : 0x081017
            CTGuiFixtureAssert(actual != 0xFFFFFFFF && expected != 0xFFFFFFFF && actual = expected,
                "Trainer caption background differs from its expected native surface: " detail
                    " corner=" point[1] "," point[2] " actual=" Format("0x{:08X}", actual)
                    " expected=" Format("0x{:08X}", expected))
        }
        ; Sample through the body too. Empty captions must restore the paper
        ; (including the previously occupied text area). Nonempty captions
        ; must actually draw glyphs rather than merely hiding every label.
        hasText := label.Text != "", foundGlyph := false
        Loop Ceil(h / 2)
        {
            yy := (A_Index - 1) * 2
            Loop Ceil(w / 2)
            {
                xx := (A_Index - 1) * 2
                actual := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", xx, "Int", yy, "UInt")
                expected := parchment ? DllCall("gdi32\GetPixel", "Ptr", frame.DC, "Int", x + xx, "Int", y + yy, "UInt") : 0x081017
                CTGuiFixtureAssert(actual != 0xFFFFFFFF && expected != 0xFFFFFFFF,
                    "Could not read Trainer caption sample: " detail)
                if actual != expected
                {
                    CTGuiFixtureAssert(hasText, "Cleared Trainer caption left pixels: " detail
                        " sample=" xx "," yy " actual=" Format("0x{:08X}", actual)
                        " expected=" Format("0x{:08X}", expected))
                    foundGlyph := true
                    break
                }
            }
            if foundGlyph
                break
        }
        CTGuiFixtureAssert(!hasText || foundGlyph, "Trainer caption text did not paint: " detail)
    }
    finally
    {
        if brush
            DllCall("gdi32\DeleteObject", "Ptr", brush)
        if previous && previous != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
        if dc
            DllCall("gdi32\DeleteDC", "Ptr", dc)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        DllCall("ReleaseDC", "Ptr", panel.Hwnd, "Ptr", screen)
    }
}

CTGuiFixtureActionListCaptions(editor)
{
    panel := editor.Gui, focused := editor.Spec.Content.FocusCaption
    original := editor.Index, oldFeedback := editor.Feedback.Text
    CTGuiFixtureAssert(editor.ListFocus.Length = 2, "Trainer Action List lost its two focus labels.")
    try
    {
        for index in [1,2]
        {
            CTGuiFixtureAssert(NativeListV2SelectList(editor, index),
                "Trainer Action List fixture could not switch focus.")
            for number, label in editor.ListFocus
            {
                CTGuiFixtureAssert(label.Text = (number = index ? focused : ""),
                    "Trainer Action List focus caption did not follow the selected list.")
                CTGuiFixtureCaption(panel, label, "focus " number " selected " index)
            }
        }
        SetNativeGoldCaption(editor.Feedback, "Fixture feedback")
        CTGuiFixtureAssert(editor.Feedback.Text = "Fixture feedback", "Trainer feedback caption did not update.")
        CTGuiFixtureCaption(panel, editor.Feedback, "feedback populated")
        SetNativeGoldCaption(editor.Feedback, "")
        CTGuiFixtureAssert(editor.Feedback.Text = "", "Trainer feedback caption did not clear.")
        CTGuiFixtureCaption(panel, editor.Feedback, "feedback cleared")
    }
    finally
    {
        NativeListV2SelectList(editor, original)
        SetNativeGoldCaption(editor.Feedback, oldFeedback)
    }
}

CTGuiFixturePrompt(panel, owner, parchment)
{
    global ButtonFaces, SettingsParchmentFrames
    dim := panel.NativePromptBackdrop
    CTGuiFixtureAssert(DllCall("IsWindowVisible", "Ptr", panel.Hwnd)
        && DllCall("IsWindowVisible", "Ptr", dim.Hwnd)
        && DllCall("GetWindow", "Ptr", panel.Hwnd, "UInt", 4, "Ptr") = dim.Hwnd
        && DllCall("GetWindow", "Ptr", dim.Hwnd, "UInt", 4, "Ptr") = owner.Hwnd
        && !DllCall("IsWindowEnabled", "Ptr", owner.Hwnd),
        "Trainer modal lost its visible backdrop or immediate owner lock.")
    CTGuiFixtureAssert(panel.HasOwnProp("TrainerParchment") = parchment, "Trainer modal used the wrong visual surface.")
    WinGetClientPos(, , &width, &height, "ahk_id " panel.Hwnd)
    if parchment
    {
        CTGuiFixtureAssert(DllCall("IsWindowVisible", "Ptr", panel.TrainerParchment.Hwnd)
            && !panel.NativePromptBackground.Visible && panel.Parchment = panel.TrainerParchment,
            "Trainer parchment retained a visible dark frame or was not displayed.")
        key := 0, alpha := 0, flags := 0
        CTGuiFixtureAssert(DllCall("GetLayeredWindowAttributes", "Ptr", panel.Hwnd, "UInt*", &key,
            "UChar*", &alpha, "UInt*", &flags) && key = 0x010101 && (flags & 1),
            "Trainer parchment lacks the prepared transparent color key.")
        CTGuiFixtureAssert(SettingsParchmentFrames.Has(panel.Hwnd), "Trainer parchment raster was not retained.")
        frame := SettingsParchmentFrames[panel.Hwnd]
        CTGuiFixtureAssert(DllCall("gdi32\GetPixel", "Ptr", frame.DC, "Int", 0, "Int", 0, "UInt") = 0x010101
            && DllCall("gdi32\GetPixel", "Ptr", frame.DC, "Int", width // 2, "Int", height // 2, "UInt") != 0x010101,
            "Trainer parchment outside contour is not keyed or the paper body is transparent.")
        CTGuiFixtureParchmentPicture(panel, frame, width, height)
        scale := width / panel.NativePromptWidth
        inset := Round(panel.TrainerPaper.Inset * scale)
        top := Round(panel.TrainerPaper.BodyTop * scale)
        bottom := height - Round(panel.TrainerPaper.Bottom * scale)
    }
    if !parchment
        CTGuiFixtureAssert(panel.NativePromptBackground.Visible && !SettingsParchmentFrames.Has(panel.Hwnd),
            "Dark Trainer modal retained a parchment surface or lost its gold frame.")
    for control in panel
    {
        if !control.Visible
            continue
        control.GetPos(&x, &y, &w, &h)
        CTGuiFixtureAssert(x >= 0 && y >= 0 && x + w <= width + 2 && y + h <= height + 2,
            "A visible Trainer modal control exceeded its client bounds.")
        if parchment && control != panel.TrainerParchment
        {
            CTGuiFixtureAssert(x >= inset - 2 && x + w <= width - inset + 2
                && y >= top - 2 && y + h <= bottom + 2,
                "Trainer content overlaps the paper roll or transparent margin.")
            if ButtonFaces.Has(control.Hwnd)
            {
                face := ButtonFaces[control.Hwnd]
                CTGuiFixtureAssert(face.HasOwnProp("NoAccessibleDownfit") && face.NoAccessibleDownfit,
                    "Trainer caption used the old per-button font downfit.")
                if control.Text != "" && !face.HasOwnProp("SquareSlot")
                    CTGuiFixtureAssert(MeasureAccessibleWrappedText(control, control.Text, Max(1, w - 4)) <= h + 2,
                        "Measured Trainer button caption did not fit: " control.Text)
            }
        }
    }
    return [panel.Hwnd, dim.Hwnd]
}

CTGuiFixtureAssertGone(handles)
{
    global SettingsParchmentFrames
    for handle in handles
        CTGuiFixtureAssert(!DllCall("IsWindow", "Ptr", handle)
            && (!IsSet(SettingsParchmentFrames) || !SettingsParchmentFrames.Has(handle)),
            "A closed Trainer modal retained its panel, backdrop or parchment raster.")
}

CTGuiFixtureWorkerStart(state, record, toggle, restart)
{
    CTGuiFixtureAssert(state.Idle && record.Id = 6 && toggle = "F8" && restart = "F9",
        "Book dispatched a wrong Trainer record or hotkey pair.")
    state.Idle := false, state.ActiveId := record.Id, state.Starts += 1
}

CTGuiFixtureWorkerStop(state, id)
{
    CTGuiFixtureAssert(!state.Idle && id = state.ActiveId, "Book dispatched a stale Trainer stop.")
    state.Idle := true, state.ActiveId := 0, state.Stops += 1
}

CTGuiFixtureBook(controller, state)
{
    global ButtonFaces
    panel := controller.Panel
    CTGuiFixtureAssert(panel.PageLabel.Text = "Page 1 / 2" && panel.Next.Enabled && !panel.Previous.Enabled
        && panel.Rows.Length = 5 && !panel.Empty.Visible, "Trainer five-row pagination changed.")
    for control in controller.Page
        CTGuiFixtureAssert(control.Type != "ListView" && control.Type != "ListBox", "Trainer book acquired a scrolling list.")
    for row in panel.Rows
        CTGuiFixtureAssert(row.Name.Visible && !row.Run.Visible && !row.Edit.Visible && !row.Delete.Visible,
            "Unselected Trainer showed inline actions.")
    CTGuiFixtureActivate(panel.Rows[2].Name, () => controller.Selected = 2, true)
    CTGuiFixtureAssert(panel.Rows[2].Run.Visible && panel.Rows[2].Edit.Visible && panel.Rows[2].Delete.Visible
        && !panel.Rows[1].Run.Visible && !panel.Rows[3].Run.Visible, "Selection did not expose only its inline actions.")
    panel.Rows[2].Name.GetPos(&x, , &w)
    panel.Rows[2].Run.GetPos(&runX)
    CTGuiFixtureAssert(x + w <= runX && ButtonFaces[panel.Rows[2].Name.Hwnd].CharacterNameOverflow > 0,
        "Long Trainer name overlapped its inline buttons or lacked native overflow handling.")
    CTGuiFixtureActivate(panel.Next, () => controller.PageNumber = 2)
    CTGuiFixtureAssert(controller.Selected = 0 && panel.PageLabel.Text = "Page 2 / 2"
        && panel.Rows[1].Name.Visible && !panel.Rows[2].Name.Visible && !panel.Next.Enabled && panel.Previous.Enabled,
        "Trainer second page retained a stale row or selection.")
    CTGuiFixtureActivate(panel.Rows[1].Name, () => controller.Selected = 6)
    CTGuiFixtureActivate(panel.Rows[1].Run, () => state.Starts = 1 && !panel.Create.Enabled)
    CTGuiFixtureAssert(panel.Rows[1].Run.Text = "Stop" && panel.Rows[1].Run.Enabled && !panel.Rows[1].Edit.Enabled
        && !panel.Rows[1].Delete.Enabled && !panel.Settings.Enabled && !panel.Previous.Enabled
        && !panel.Rows[1].Name.Enabled, "Active Trainer did not lock unsafe book actions.")
    CTGuiFixtureActivate(panel.Rows[1].Run, () => state.Stops = 1 && panel.Create.Enabled, true)
    CTGuiFixtureAssert(panel.Rows[1].Run.Text = "Run" && panel.Rows[1].Edit.Enabled && panel.Settings.Enabled,
        "Trainer Stop did not restore idle controls.")
}

CTGuiFixtureOpenName(context)
{
    state := context.NameEditor
    CTGuiFixtureAssert(state.Save.Visible && state.Save.Text = "Edit", "Trainer name has no visible Edit affordance.")
    CTGuiFixtureActivate(state.Save, () => state.Editing && state.Edit.Visible, false, "Edit Trainer name")
    CTGuiFixtureAssert(!state.Label.Visible && state.Save.Visible && state.Save.Text = "Save",
        "Trainer name did not retain its adjacent Save control.")
}

CTGuiFixtureTypeName(context, value)
{
    edit := context.NameEditor.Edit
    ; EM_REPLACESEL operates only on the selected text of the disposable edit.
    DllCall("SendMessageW", "Ptr", edit.Hwnd, "UInt", 0x00B1, "Ptr", 0, "Ptr", -1)
    DllCall("SendMessageW", "Ptr", edit.Hwnd, "UInt", 0x00C2, "Ptr", 1, "Str", value)
    CTGuiFixtureWait(() => context.NameEditor.Save.Visible, "Changed name did not reveal contextual Save.")
    CTGuiFixtureAssert(context.Draft.Name != value, "Typing adopted the name before confirmation.")
}

CTGuiFixtureEditorGeometry(context)
{
    grid := context.Grid
    grid.Slots[1].GetPos(&x, &y, &w, &h)
    grid.Slots[5].GetPos(&rightX, , &rightW)
    grid.Slots[6].GetPos(, &bottomY)
    grid.Left.GetPos(&lx, &ly, &lw, &lh)
    grid.Right.GetPos(&rx, &ry, &rw, &rh)
    CTGuiFixtureAssert(Abs(w - h) <= 1 && lx + lw < x && rx > rightX + rightW
        && Abs((ly + lh / 2) - (y + bottomY + h) / 2) <= 2
        && Abs((ry + rh / 2) - (y + bottomY + h) / 2) <= 2,
        "Trainer Quick Keys lost its square cells or arrow clearance.")
    for _, slot in grid.Slots
    {
        slot.GetPos(, , &sw, &sh)
        CTGuiFixtureAssert(Abs(sw - w) <= 1 && Abs(sh - h) <= 1, "Trainer Quick Key cell dimensions differ.")
    }
    first := 0
    for key in ["interval", "first", "gap", "reboot"]
    {
        edit := context.Edits[key], suffix := edit.NativeMacroSuffixControl
        edit.GetPos(&ex, &ey, &ew, &eh)
        suffix.GetPos(&sx, &sy, &sw, &sh)
        CTGuiFixtureAssert(suffix.Visible && ((Abs(ex + ew - sx) <= 1 && Abs(ey - sy) <= 1 && Abs(eh - sh) <= 1)
            || (Abs(ex - sx) <= 1 && Abs(ey + eh - sy) <= 1 && Abs(ew - sw) <= 1)),
            "Trainer timing suffix is not attached to its input.")
        if IsObject(first)
            CTGuiFixtureAssert(Abs(sw - first.W) <= 1 && Abs(sh - first.H) <= 1 && Abs(sx - first.X) <= 1
                && Abs(ew - first.EditW) <= 1 && Abs(eh - first.EditH) <= 1 && Abs(ex - first.EditX) <= 1,
                "Trainer timing suffix dimensions differ.")
        else
            first := {X: sx, W: sw, H: sh, EditX: ex, EditW: ew, EditH: eh}
    }
}

; Observe the native menu loop's owner, not an arbitrary popup window.
; GUITHREADINFO reports the current menu owner on the exact fixture thread.
CTGuiFixtureMenuOwned(state)
{
    info := Buffer(8 + 6 * A_PtrSize + 16, 0)
    NumPut("UInt", info.Size, info)
    return DllCall("GetGUIThreadInfo", "UInt", state.Thread, "Ptr", info, "Int")
        && (NumGet(info, 4, "UInt") & 0x14)
        && NumGet(info, 8 + 3 * A_PtrSize, "Ptr") = state.Owner
}

CTGuiFixtureMenuFail(state, reason)
{
    state.Failure := reason
    ; End only this exact fixture's tracked popup, never a different menu.
    if IsObject(state.Context.SlotMenu) && CTGuiFixtureMenuOwned(state)
        DllCall("EndMenu")
}

; Actual MSAA native menu item default action. The selected item rectangle
; comes from the live HMENU; verify the native menu window at that point,
; its thread/process, the owner and the accessible role/name/state.
CTGuiFixtureInvokeNativeMenuItem(state, menu, position)
{
    rect := Buffer(16, 0), point := Buffer(8, 0)
    if !DllCall("GetMenuItemRect", "Ptr", 0, "Ptr", menu, "UInt", position, "Ptr", rect, "Int")
        return false
    NumPut("Int", (NumGet(rect, 0, "Int") + NumGet(rect, 8, "Int")) // 2,
        "Int", (NumGet(rect, 4, "Int") + NumGet(rect, 12, "Int")) // 2, point)
    physicalPoint := NumGet(point, 0, "Int64")
    window := DllCall("WindowFromPoint", "Int64", physicalPoint, "Ptr"), pid := 0
    if !window || DllCall("GetWindowThreadProcessId", "Ptr", window, "UInt*", &pid, "UInt") != state.Thread
        || pid != state.Pid || !DllCall("IsWindowVisible", "Ptr", window)
        || CTGuiFixtureWindowText(window, true) != "#32768" || !CTGuiFixtureMenuOwned(state)
        return false
    state.Popup := true
    variant := Buffer(A_PtrSize = 8 ? 24 : 16, 0), accPtr := 0, accessible := 0
    try
    {
        if DllCall("oleacc\AccessibleObjectFromPoint", "Int64", physicalPoint, "Ptr*", &accPtr, "Ptr", variant, "Int") != 0
            || !accPtr || NumGet(variant, 0, "UShort") != 3
            return false
        accessible := ComValue(9, accPtr, 1), accPtr := 0
        child := NumGet(variant, 8, "Int")
        if accessible.accRole(child) != 0xC || accessible.accName(child) != state.Caption
            || (accessible.accState(child) & 0x8001)
            return false
        state.Accessible := true
        if !CTGuiFixtureMenuOwned(state)
            return false
        state.ExpectedId := DllCall("GetMenuItemID", "Ptr", menu, "Int", position, "UInt")
        if !state.Context.SlotMenu.Commands.Has(state.ExpectedId)
            || state.Context.SlotMenu.Commands[state.ExpectedId].Caption != state.Caption
            || !state.Context.SlotMenu.Commands[state.ExpectedId].Enabled
            throw Error("Native menu item identity mismatch.")
        if state.Cancel
        {
            ; Exercise native popup cancellation only after proving the exact
            ; same owner/menu/item. No selected command must be returned.
            state.ExpectedId := 0, state.Cancelled := true
            DllCall("EndMenu")
            WriteMenuSmokeProgress("STEP | Trainer | native menu cancellation | PASS")
            return true
        }
        WriteMenuSmokeProgress("STEP | Trainer | native menu item verified | id=" state.ExpectedId)
        ; Microsoft Active Accessibility executes the selected native menu
        ; item; no WM_COMMAND fabrication, app callback, global Send or cursor movement.
        accessible.accDoDefaultAction(child)
        state.Invoked := true
        WriteMenuSmokeProgress("STEP | Trainer | native menu item activation | PASS")
        return true
    }
    finally
    {
        accessible := 0
        if accPtr
            ObjRelease(accPtr)
        DllCall("oleaut32\VariantClear", "Ptr", variant, "Int")
    }
}

CTGuiFixtureMenuTick(state, hwnd, message, id, elapsed)
{
    if state.Failure != "" || state.Busy || !IsObject(state.Context.SlotMenu)
        return
    state.Busy := true
    try
    {
        state.Tracking := true
        if !CTGuiFixtureMenuOwned(state)
            return
        if A_TickCount - state.Start > 2200
        {
            CTGuiFixtureMenuFail(state, "native popup selection timed out")
            return
        }
        if state.Invoked || state.Cancelled
            return
        menu := state.Context.SlotMenu.Handle
        count := DllCall("GetMenuItemCount", "Ptr", menu, "Int")
        Loop count
        {
            position := A_Index - 1, caption := Buffer(256, 0)
            DllCall("GetMenuStringW", "Ptr", menu, "UInt", position, "Ptr", caption, "Int", 128, "UInt", 0x400)
            if StrGet(caption, "UTF-16") != state.Caption
                continue
            if DllCall("GetMenuState", "Ptr", menu, "UInt", position, "UInt", 0x400, "UInt") & 3
            {
                CTGuiFixtureMenuFail(state, "expected menu item disabled")
                return
            }
            CTGuiFixtureInvokeNativeMenuItem(state, menu, position)
            return
        }
        CTGuiFixtureMenuFail(state, "expected menu item absent")
    }
    catch
    {
        CTGuiFixtureMenuFail(state, "native accessibility activation failed")
    }
    finally
        state.Busy := false
}

CTGuiFixtureMenuEvidence(state)
{
    trace := state.Context.MenuTrace
    return "request=" (trace.Serial > state.BeforeSerial) " tracking=" state.Tracking
        " popup=" state.Popup " accessible=" state.Accessible " invoked=" state.Invoked
        " expected=" state.ExpectedId " returned=" trace.ReturnedId " stage=" trace.Stage
        . (state.Failure != "" ? " reason=" state.Failure : "")
}

CTGuiFixtureSelectSlotMenu(context, slot, caption, predicate, keyboard := false, cancel := false)
{
    global AppDataDirectory
    CTGuiFixtureAssert(A_Args.Length && A_Args[1] = "--check-trainer-gui"
        && InStr(AppDataDirectory, A_Temp "\tes3np-launcher-check-") = 1,
        "Native menu automation requires the disposable Trainer GUI fixture.")
    handle := context.Grid.Slots[slot].Hwnd
    CTGuiFixtureAssert(DllCall("IsWindowEnabled", "Ptr", context.Gui.Hwnd)
        && DllCall("IsWindowVisible", "Ptr", handle) && !IsObject(context.SlotMenu)
        && !IsObject(context.SlotContext.Request), "Quick Key native menu owner not ready.")
    state := {Context: context, Caption: caption, Owner: context.Gui.Hwnd,
        BeforeSerial: context.MenuTrace.Serial, Thread: DllCall("GetCurrentThreadId", "UInt"),
        Pid: DllCall("GetCurrentProcessId", "UInt"), Tracking: false, Popup: false, Accessible: false,
        Invoked: false, Cancel: cancel, Cancelled: false, Busy: false, ExpectedId: 0, Failure: "", Start: A_TickCount}
    callback := CallbackCreate(CTGuiFixtureMenuTick.Bind(state), "Fast", 4), timer := 0
    step := caption (cancel ? " (cancel)" : "")
    WriteMenuSmokeProgress("STEP | Trainer | native slot menu: " step " | START")
    try
    {
        timer := DllCall("SetTimer", "Ptr", 0, "UPtr", 0, "UInt", 30, "Ptr", callback, "UPtr")
        CTGuiFixtureAssert(timer, "Could not install scoped native popup observer.")
        if keyboard
            posted := DllCall("PostMessageW", "Ptr", context.Gui.Hwnd, "UInt", 0x007B, "Ptr", handle, "Ptr", -1, "Int")
        else
        {
            ; Actual slot right-button route, not a direct command or
            ; constructed app callback. Client coordinates are within this square.
            xy := 5 | (5 << 16)
            posted := DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0204, "Ptr", 2, "Ptr", xy, "Int")
                && DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0205, "Ptr", 0, "Ptr", xy, "Int")
        }
        CTGuiFixtureAssert(posted, "Could not post native slot context input.")
        began := A_TickCount
        Loop
        {
            trace := context.MenuTrace
            if state.Failure != ""
                throw Error("Native slot menu failed: " caption " | " CTGuiFixtureMenuEvidence(state))
            if (cancel ? state.Cancelled : state.Invoked) && trace.Serial > state.BeforeSerial
                && trace.ReturnedId = state.ExpectedId && trace.Stage = (cancel ? "cancelled" : "dispatched") && predicate.Call()
                break
            if A_TickCount - began >= 3000
                throw Error("Native slot menu did not execute: " caption " | " CTGuiFixtureMenuEvidence(state))
            Sleep(15)
        }
        CTGuiFixtureAssert(!IsObject(context.SlotMenu) && !IsObject(context.SlotContext.Request),
            "Native menu retained its lifecycle after selection.")
        WriteMenuSmokeProgress("STEP | Trainer | native slot menu: " step " | " CTGuiFixtureMenuEvidence(state))
    }
    finally
    {
        if timer
            DllCall("KillTimer", "Ptr", 0, "UPtr", timer)
        CallbackFree(callback)
    }
    WriteMenuSmokeProgress("STEP | Trainer | native slot menu: " step " | PASS")
}

CTGuiFixtureChooseIconRow(picker, index)
{
    h := DllCall("SendMessageW", "Ptr", picker.Rows.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int")
    xy := 8 | (((index - 1) * h + h // 2) << 16)
    CTGuiFixtureAssert(h > 4 && DllCall("PostMessageW", "Ptr", picker.Rows.Hwnd, "UInt", 0x0201, "Ptr", 1, "Ptr", xy)
        && DllCall("PostMessageW", "Ptr", picker.Rows.Hwnd, "UInt", 0x0202, "Ptr", 0, "Ptr", xy),
        "Native icon row input failed.")
    CTGuiFixtureWait(() => picker.SelectedIcon = picker.Choices[index].Id, "Native icon selection did not transfer.")
}

CTGuiFixtureEditor(controller)
{
    global AppDataDirectory, ButtonFaces
    panel := controller.Panel, before := CTStorageLoad(), hash := SHA256File(CTStoragePath(AppDataDirectory))
    CTGuiFixtureActivate(panel.Create, () => IsObject(controller.Modal) && !controller.Busy, false, "Create draft")
    context := controller.Modal
    contextHandles := CTGuiFixturePrompt(context.Gui, controller.Page, true)
    CTGuiFixtureAssert(context.Draft.Creating && context.Draft.Name = "My Awesome Macro"
        && context.NameEditor.Label.Text = context.Draft.Name && context.NameEditor.Label.Visible
        && !context.NameEditor.Edit.Visible && context.NameEditor.Save.Visible && context.NameEditor.Save.Text = "Edit"
        && context.Grid.Slots.Length = 10, "Create Trainer did not open a named, empty ten-slot draft.")
    CTGuiFixtureEditorGeometry(context)
    CTGuiFixtureAssert(context.Images.Count = 4, "Local icon fixture did not decode four square PNGs.")
    CTGuiFixtureCaption(context.Gui, context.NameEditor.Label, "default name", true)
    CTGuiFixtureOpenName(context)
    CTGuiFixtureTypeName(context, "Cancelled draft name")
    CTGuiFixtureAssert(DllCall("GetFocus", "Ptr") = context.NameEditor.Edit.Hwnd
        && DllCall("PostMessageW", "Ptr", context.NameEditor.Edit.Hwnd, "UInt", 0x0100, "Ptr", 0x0D, "Ptr", 0, "Int"),
        "Trainer name Enter could not be posted to the focused edit.")
    CTGuiFixtureWait(() => !context.NameEditor.Editing, "Trainer name Enter did not confirm the draft.")
    CTGuiFixtureAssert(context.Draft.Name = "Cancelled draft name" && SHA256File(CTStoragePath(AppDataDirectory)) = hash,
        "Confirming an inline name wrote the library early.")
    CTGuiFixtureAssert(!context.Grid.Left.Enabled && !context.Grid.Previous.Enabled,
        "Page 1 allowed previous controls.")
    slotMenu := CTDialogBuildSlotMenu(context, 1)
    try CTGuiFixtureAssert((DllCall("GetMenuState", "Ptr", slotMenu.Handle, "UInt", 102, "UInt", 0, "UInt") & 3)
        && !(DllCall("GetMenuState", "Ptr", slotMenu.Handle, "UInt", 103, "UInt", 0, "UInt") & 3),
        "Native slot menu did not disable only Previous on Page 1.")
    finally CTDialogDestroySlotMenu(slotMenu)
    CTGuiFixtureSelectSlotMenu(context, 3, "Choose Icon", () => IsObject(context.IconPicker))
    picker := context.IconPicker
    pickerHandles := CTGuiFixturePrompt(picker.Gui, context.Gui, false)
    CTGuiFixtureChooseIconRow(picker, 1)
    picker.Edit.Value := "Fish Pot XP"
    CTGuiFixtureActivate(picker.Buttons["Apply"], () => picker.Closed, false, "Apply selected icon and custom name")
    CTGuiFixtureAssertGone(pickerHandles)
    info := CTDraftGridState(context.Draft).Slots[3]
    CTGuiFixtureAssert(info.Icon = "potion" && info.Label = "Fish Pot XP"
        && ButtonFaces[context.Grid.Slots[3].Hwnd].TrainerSlotIcon = "potion"
        && SHA256File(CTStoragePath(AppDataDirectory)) = hash,
        "Icon chooser failed to stage both fields without writing the library.")
    CTGuiFixtureSelectSlotMenu(context, 3, "Choose Icon", () => IsObject(context.IconPicker), true)
    picker := context.IconPicker
    CTGuiFixtureChooseIconRow(picker, 2)
    picker.Edit.Value := "Cancelled custom label"
    CTGuiFixtureActivate(picker.Buttons["Cancel"], () => picker.Closed, false, "Cancel icon chooser")
    CTGuiFixtureAssert(CTDraftGridState(context.Draft).Slots[3].Icon = "potion"
        && CTDraftGridState(context.Draft).Slots[3].Label = "Fish Pot XP", "Chooser Cancel changed appearance.")
    CTGuiFixtureSelectSlotMenu(context, 3, "Clear label", () => CTDraftGridState(context.Draft).Slots[3].Label = "")
    CTGuiFixtureAssert(CTDraftGridState(context.Draft).Slots[3].Icon = "potion", "Clear label removed icon.")
    CTGuiFixtureSelectSlotMenu(context, 3, "Choose Icon", () => IsObject(context.IconPicker))
    picker := context.IconPicker
    picker.Edit.Value := "Fish Pot XP"
    CTGuiFixtureActivate(picker.Buttons["Apply"], () => picker.Closed, false, "Apply only a custom name")
    CTGuiFixtureSelectSlotMenu(context, 3, "Clear icon", () => CTDraftGridState(context.Draft).Slots[3].Icon = "")
    CTGuiFixtureAssert(CTDraftGridState(context.Draft).Slots[3].Label = "Fish Pot XP", "Clear icon removed label.")
    CTGuiFixtureSelectSlotMenu(context, 3, "Clear label", () => CTDraftGridState(context.Draft).Slots[3].Label = "")
    planBeforeMenuCancel := FormatMacroQuickKeyPlan(context.Draft.Plan)
    CTGuiFixtureSelectSlotMenu(context, 3, "Choose Icon", () => !IsObject(context.IconPicker)
        && CTDraftGridState(context.Draft).Slots[3].Icon = "" && CTDraftGridState(context.Draft).Slots[3].Label = ""
        && FormatMacroQuickKeyPlan(context.Draft.Plan) = planBeforeMenuCancel, false, true)
    CTGuiFixtureSelectSlotMenu(context, 9, "Assign Next", () => CTDraftGridState(context.Draft).Slots[9].Link = 1)
    CTGuiFixtureAssert(context.Draft.Page = 1 && InStr(context.Grid.Slots[9].Text, ">"),
        "Direct next assignment did not show its marker on the originating page.")
    CTGuiFixtureActivate(context.Grid.Right, () => context.Draft.Page = 2, false, "Browse to Page 2")
    CTGuiFixtureSelectSlotMenu(context, 10, "Assign Previous", () => CTDraftGridState(context.Draft).Slots[10].Link = -1)
    CTGuiFixtureAssert(context.Draft.Page = 2
        && ButtonFaces[context.Grid.Slots[10].Hwnd].TrainerSlotIcon = "previous-page", "Previous link changed the originating page.")
    CTGuiFixtureSelectSlotMenu(context, 10, "Remove page key", () => !CTDraftGridState(context.Draft).Slots[10].Link)
    CTGuiFixtureActivate(context.Grid.Left, () => context.Draft.Page = 1, false, "Return to Page 1")
    CTGuiFixtureSelectSlotMenu(context, 4, "Toggle Quick Key action", () => CTDraftGridState(context.Draft).Slots[4].Marker = "#1")
    CTGuiFixtureSelectSlotMenu(context, 4, "Remove Quick Key action", () => CTDraftGridState(context.Draft).Slots[4].Marker = "")
    CTGuiFixtureActivate(context.Grid.Slots[2], () => InStr(context.Grid.Slots[2].Text, "#1"), false, "Assign first quick key")
    CTGuiFixtureActivate(context.Grid.Slots[1], () => InStr(context.Grid.Slots[1].Text, "#2"), true, "Assign second quick key")
    CTGuiFixtureActivate(context.Grid.Next, () => context.Draft.Direction = 1, false, "Start page-key assignment")
    CTGuiFixtureAssert(!context.Grid.Left.Enabled && !context.Grid.Right.Enabled,
        "Quick Key assignment allowed normal browsing.")
    CTGuiFixtureActivate(context.Grid.Previous, () => !context.Draft.Direction, false, "Cancel page-key assignment")
    CTGuiFixtureActivate(CTGuiFixtureButton(context.Gui, "Cancel"), () => context.Closed, false, "Cancel draft")
    CTGuiFixtureAssertGone(contextHandles)
    CTGuiFixtureAssert(DllCall("IsWindowEnabled", "Ptr", controller.Page.Hwnd)
        && CTStorageSame(before, CTStorageLoad()) && SHA256File(CTStoragePath(AppDataDirectory)) = hash,
        "Cancel Create Trainer changed the library or left its owner locked.")

    CTGuiFixtureActivate(panel.Rows[1].Edit, () => IsObject(controller.Modal) && !controller.Modal.Closed && !controller.Busy, false, "Open existing draft")
    context := controller.Modal
    contextHandles := CTGuiFixturePrompt(context.Gui, controller.Page, true)
    CTGuiFixtureAssert(!context.Draft.Creating && context.Draft.Id = 6 && context.Edits["name"].Value = before.Profiles[6].Name,
        "Edit opened the wrong saved Trainer.")
    CTGuiFixtureOpenName(context)
    CTGuiFixtureTypeName(context, "Edited native fixture")
    CTGuiFixtureActivate(context.NameEditor.Save, () => !context.NameEditor.Editing, false, "Confirm edited name")
    CTGuiFixtureAssert(context.NameEditor.Label.Visible && !context.NameEditor.Edit.Visible
        && context.NameEditor.Save.Visible && context.NameEditor.Save.Text = "Edit" && context.NameEditor.Label.Text = "Edited native fixture"
        && SHA256File(CTStoragePath(AppDataDirectory)) = hash, "Inline name did not return to display-only draft.")
    launchList := CTGuiFixtureButton(context.Gui, "Action List")
    CTGuiFixtureActivate(launchList, () => IsObject(context.ListEditor), false, "Open Action List")
    editor := context.ListEditor
    editorHandles := CTGuiFixturePrompt(editor.Gui, context.Gui, false)
    CTGuiFixtureAssert(editor.Lists.Length = 2 && editor.Spec.Names[1] = "Run Once At Start"
        && editor.Spec.Names[2] = "Repeat Until Stopped" && editor.BoundEdit.Value = before.Profiles[6].Interval,
        "Trainer Action List lost its two lists or interval.")
    ; Double-click the first list row through its production subclass. Both
    ; layouts (wide and stacked) begin on preparation; no direct edit callback.
    row := editor.Rows
    height := DllCall("SendMessageW", "Ptr", row.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int")
    CTGuiFixtureAssert(height > 4 && DllCall("PostMessageW", "Ptr", row.Hwnd, "UInt", 0x0203,
        "Ptr", 1, "Ptr", 5 | ((height // 2) << 16), "Int"), "Trainer property row input failed.")
    CTGuiFixtureWait(() => IsObject(editor.Child), "Trainer property dialog did not open from its row: Open property row.")
    child := editor.Child
    childHandles := CTGuiFixturePrompt(child.Gui, editor.Gui, false)
    originalName := child.DraftName
    CTGuiFixtureActivate(child.Buttons["edit-property"], () => IsObject(child.Detail), false, "Open property detail")
    detail := child.Detail
    detailHandles := CTGuiFixturePrompt(detail.Gui, child.Gui, false)
    detail.Edit.Value := "Cancelled property value"
    CTGuiFixtureActivate(detail.Buttons["cancel"], () => detail.Closed && !IsObject(child.Detail), false, "Cancel property detail")
    CTGuiFixtureAssertGone(detailHandles)
    CTGuiFixtureAssert(child.DraftName = originalName && DllCall("IsWindowEnabled", "Ptr", child.Gui.Hwnd)
        && !DllCall("IsWindowEnabled", "Ptr", editor.Gui.Hwnd), "Detail Cancel changed the property draft or unlocked the grandparent.")
    CTGuiFixtureActivate(child.Buttons["cancel"], () => child.Closed && !IsObject(editor.Child), false, "Cancel property")
    CTGuiFixtureAssertGone(childHandles)
    CTGuiFixtureAssert(DllCall("IsWindowEnabled", "Ptr", editor.Gui.Hwnd)
        && !DllCall("IsWindowEnabled", "Ptr", context.Gui.Hwnd), "Property cancel did not restore only its immediate owner.")
    CTGuiFixtureActivate(editor.Buttons["duplicate"], () => editor.Lists[1].Length = 2, false, "Duplicate action")
    CTGuiFixtureAssert(editor.Lists[1][1].Id != editor.Lists[1][2].Id, "Duplicate action reused its source instance ID.")
    editor.BoundEdit.Value := 11
    CTGuiFixtureActivate(editor.Buttons["cancel"], () => editor.Closed && !IsObject(context.ListEditor), false, "Cancel Action List")
    CTGuiFixtureAssertGone(editorHandles)
    CTGuiFixtureAssert(context.Edits["interval"].Value = before.Profiles[6].Interval
        && DllCall("IsWindowEnabled", "Ptr", context.Gui.Hwnd), "List Cancel staged changes or left its editor locked.")

    CTGuiFixtureActivate(launchList, () => IsObject(context.ListEditor), false, "Open Action List")
    editor := context.ListEditor
    editorHandles := CTGuiFixturePrompt(editor.Gui, context.Gui, false)
    CTGuiFixtureAssert(editor.Lists[1].Length = 1 && editor.BoundEdit.Value = before.Profiles[6].Interval,
        "Cancelled Action List changed its reopened draft.")
    editor.BoundEdit.Value := 9
    CTGuiFixtureActivate(editor.Buttons["apply"], () => editor.Closed && !IsObject(context.ListEditor), false, "Apply staged Action List")
    CTGuiFixtureAssertGone(editorHandles)
    CTGuiFixtureAssert(context.Edits["interval"].Value = 9 && context.Draft.Timings["FishingSeconds"] = 9
        && SHA256File(CTStoragePath(AppDataDirectory)) = hash, "Apply failed to stage the interval or wrote the library early.")
    save := CTGuiFixtureButton(context.Gui, "Save Trainer")
    CTGuiFixturePromptAction(context.Gui, save, "Character Trainer", "Trainer saved.", 1,
        () => context.Closed && !IsObject(controller.Modal), "Save Trainer confirmation")
    CTGuiFixtureAssertGone(contextHandles)
    saved := CTStorageLoad()
    CTGuiFixtureAssert(saved.Profiles.Length = 6 && saved.Profiles[6].Id = 6
        && saved.Profiles[6].Name = "Edited native fixture" && saved.Profiles[6].Interval = 9
        && saved.Profiles[6].Prep = before.Profiles[6].Prep && saved.Profiles[6].LoopText = before.Profiles[6].LoopText
        && CTStorageSame(saved, controller.Snapshot) && DllCall("IsWindowEnabled", "Ptr", controller.Page.Hwnd),
        "Trainer Save did not persist only the staged edits or restore its owner.")
    Loop 5
        CTGuiFixtureAssert(CTLibraryFormat([saved.Profiles[A_Index]], saved.Toggle, saved.Restart)
            = CTLibraryFormat([before.Profiles[A_Index]], before.Toggle, before.Restart), "Save changed another Trainer.")
}

CTGuiFixtureSettingsGeometry(context)
{
    global ButtonFaces
    CTGuiFixtureAssert(context.Gui.NativePromptWidth = CTParchmentWidth(context.Owner, 540, 560)
        && context.Gui.NativePromptWidth <= CTParchmentWidth(context.Owner, 680, 680),
        "Trainer Settings retained its former stretched width.")
    buttons := []
    for _, face in ButtonFaces
        if face.Gui = context.Gui && !face.HasOwnProp("IsLabel") && face.Control.Text = "Set Key" && face.Control.Visible
            buttons.Push(face.Control)
    CTGuiFixtureAssert(buttons.Length = 2 && CTGuiFixtureButton(context.Gui, "Open Logs").Visible,
        "Trainer Settings lost a Set Key or Open Logs button.")
    first := 0
    for key in ["toggle", "restart"]
    {
        edit := context.Edits[key]
        edit.GetPos(&x, &y, &w, &h)
        matched := false
        for button in buttons
        {
            button.GetPos(&bx, &by, &bw, &bh)
            if Abs(by - y) <= 1 && bx > x + w
            {
                CTGuiFixtureAssert(Abs(h - bh) <= 1, "Set Key and its field differ in height.")
                if IsObject(first)
                    CTGuiFixtureAssert(Abs(bw - first.ButtonW) <= 1 && Abs(bh - first.ButtonH) <= 1
                        && Abs(w - first.EditW) <= 1 && Abs(x - first.EditX) <= 1,
                        "Trainer Settings hotkey rows do not align.")
                else
                    first := {ButtonW: bw, ButtonH: bh, EditW: w, EditX: x}
                matched := true
                break
            }
        }
        CTGuiFixtureAssert(matched, "Trainer Settings Set Key did not align with its field.")
    }
}

CTGuiFixtureSettings(controller)
{
    global AppDataDirectory, ButtonFaces
    before := CTStorageLoad(), hash := SHA256File(CTStoragePath(AppDataDirectory))
    folder := CTLogFolder(AppDataDirectory, true)
    nativeLog := folder "\Trainer-All-2026-01-01.log", otherLog := folder "\AutoFish-All-2026-01-01.log"
    FileAppend("native fixture", nativeLog, "UTF-8-RAW")
    FileAppend("other fixture", otherLog, "UTF-8-RAW")
    CTGuiFixtureActivate(controller.Panel.Settings, () => IsObject(controller.Modal) && !controller.Busy, false, "Open Trainer Settings")
    context := controller.Modal
    contextHandles := CTGuiFixturePrompt(context.Gui, controller.Page, true)
    CTGuiFixtureAssert(context.Edits["toggle"].Value = before.Toggle && context.Edits["restart"].Value = before.Restart,
        "Trainer Settings lost the saved hotkeys.")
    for _, edit in context.Edits
        CTGuiFixtureAssert(DllCall("GetWindowLongW", "Ptr", edit.Hwnd, "Int", -16, "UInt") & 0x800,
            "Trainer hotkey field bypassed the Set prompt.")
    CTGuiFixtureSettingsGeometry(context)
    clear := CTGuiFixtureButton(context.Gui, "Clear Logs")
    CTGuiFixturePromptAction(context.Gui, clear, "Clear Trainer Logs", "Delete the Character Trainer's own activity and error logs?", 7,
        () => DllCall("IsWindowEnabled", "Ptr", context.Gui.Hwnd), "Decline Clear Logs confirmation")
    CTGuiFixtureAssert(FileRead(nativeLog, "UTF-8") = "native fixture" && FileRead(otherLog, "UTF-8") = "other fixture",
        "Declining Clear Logs changed a file.")
    CTGuiFixtureActivate(CTGuiFixtureButton(context.Gui, "Cancel"), () => context.Closed, false, "Cancel draft")
    CTGuiFixtureAssertGone(contextHandles)
    CTGuiFixtureAssert(CTStorageSame(before, CTStorageLoad()) && SHA256File(CTStoragePath(AppDataDirectory)) = hash
        && DllCall("IsWindowEnabled", "Ptr", controller.Page.Hwnd), "Settings Cancel changed data or left the book locked.")
    CTGuiFixtureActivate(controller.Panel.Settings, () => IsObject(controller.Modal) && !controller.Modal.Closed && !controller.Busy)
    context := controller.Modal
    contextHandles := CTGuiFixturePrompt(context.Gui, controller.Page, true)
    CTGuiFixturePromptAction(context.Gui, CTGuiFixtureButton(context.Gui, "Save Settings"), "Character Trainer", "Trainer settings saved.", 1,
        () => context.Closed && !IsObject(controller.Modal), "Save Settings confirmation")
    CTGuiFixtureAssertGone(contextHandles)
    CTGuiFixtureAssert(CTStorageSame(before, CTStorageLoad()) && SHA256File(CTStoragePath(AppDataDirectory)) = hash
        && DllCall("IsWindowEnabled", "Ptr", controller.Page.Hwnd), "Unchanged Settings Save rewrote data or left the book locked.")
}

CTGuiFixtureOverlay()
{
    game := Gui("-Caption +ToolWindow -DPIScale", "Trainer overlay synthetic owner")
    overlay := 0, holder := {Overlay: 0}
    try
    {
        game.Show("NA x20 y20 w700 h540")
        pid := DllCall("GetCurrentProcessId", "UInt")
        gameRecord := {PID: pid, Birth: 3000, HWND: game.Hwnd, CharacterLabel: "Fixture",
            CharacterSpecies: "Nord", CharacterPortrait: ""}
        profile := CTRecord(1, "Fixture", "LCtrl", ParseMacroQuickKeyPlan("1|-,-,-"),
            AFSequenceParse("camera,pole"), AFSequenceParse("fish"), CTTimingDefaults())
        snapshot := CTWorkerSnapshot(CTLibraryFormat([profile], "F8", "F9"))
        fakeLauncherPid := pid = 123 ? 124 : 123
        fakeWorkerPid := pid = 456 ? 457 : 456
        host := {Identity: CTWorkerIdentity("0123456789ABCDEF0123456789ABCDEF", fakeLauncherPid, 1000, fakeWorkerPid, 2000, pid, 3000, game.Hwnd),
            ActiveId: 1, Record: gameRecord, Snapshot: snapshot, Phase: "preparing", ChatPending: false,
            OverlayLabels: Map("camera", "C", "pole", "R"),
            Progress: {Mode: "prep", Index: 2, Done: 1, WaitMs: 500, RebootMs: 0}}
        spec := CTLauncherOverlaySpec(), view := CTLauncherOverlayView(host), scale := 1.0
        Loop 5
        {
            overlay := CreateNativeMacroOverlay(spec, view, gameRecord, scale, 516, "tes3np Character Trainer Overlay")
            if overlay.Fits
                break
            scale *= Min(0.92, 516 / overlay.Height * 0.96)
        }
        CTGuiFixtureAssert(overlay.Fits && CTLauncherOverlayTag(overlay, host, gameRecord)
            && CTLauncherOverlayOwnerMatches(overlay, host), "Native Trainer overlay did not fit or bind its synthetic owner.")
        holder.Overlay := overlay
        foreground := DllCall("GetForegroundWindow", "Ptr")
        CTGuiFixtureAssert(PositionNativeMacroOverlay(overlay, game.Hwnd)
            && DllCall("IsWindowVisible", "Ptr", overlay.Window.Hwnd)
            && DllCall("GetWindow", "Ptr", game.Hwnd, "UInt", 3, "Ptr") = overlay.Window.Hwnd
            && DllCall("GetForegroundWindow", "Ptr") = foreground, "Trainer overlay stole focus or lost its z-order.")
        CTGuiFixtureAssert((DllCall("GetWindowLongW", "Ptr", overlay.Window.Hwnd, "Int", -20, "UInt") & 0x08080020) = 0x08080020,
            "Trainer overlay was not layered, passive and input transparent.")
        cells := Map()
        for item in overlay.Cells
            if item.Cell.Bind != ""
                cells[item.Cell.Bind] := item
        CTGuiFixtureAssert(cells["status"].Control.Text = "Preparing trainer..." && cells["character_name"].Control.Text = "Fixture"
            && cells["toggle"].Copy = "F8" && cells["restart"].Copy = "F9", "Native overlay lost its visible status, portrait label or hotkeys.")
        host.Progress.WaitMs := 0
        CTGuiFixtureAssert(UpdateNativeMacroOverlayCells(overlay, CTLauncherOverlayView(host), gameRecord)
            && !InStr(cells["detail"].Control.Text, "1s"), "Trainer overlay did not update its live countdown cell.")
        DllCall("ShowWindow", "Ptr", game.Hwnd, "Int", 7)
        CTGuiFixtureAssert(!NativeMacroOverlayWindowVisible(game.Hwnd) && !PositionNativeMacroOverlay(overlay, game.Hwnd),
            "Trainer overlay accepted a minimized synthetic owner.")
        HideNativeMacroOverlay(holder)
        CTGuiFixtureAssert(!overlay.Shown && !DllCall("IsWindowVisible", "Ptr", overlay.Window.Hwnd),
            "Trainer overlay stayed visible while its owner was minimized.")
        WinRestore("ahk_id " game.Hwnd)
        foreground := DllCall("GetForegroundWindow", "Ptr")
        CTGuiFixtureAssert(PositionNativeMacroOverlay(overlay, game.Hwnd) && overlay.Shown
            && DllCall("GetForegroundWindow", "Ptr") = foreground, "Restoring the owner failed to restore its passive overlay.")
        game.Hide()
        CTGuiFixtureAssert(!PositionNativeMacroOverlay(overlay, game.Hwnd), "Trainer overlay accepted a hidden synthetic owner.")
        HideNativeMacroOverlay(holder)
        CTGuiFixtureAssert(!overlay.Shown && !DllCall("IsWindowVisible", "Ptr", overlay.Window.Hwnd),
            "Trainer overlay did not hide with its owner.")
    }
    finally
    {
        DestroyNativeMacroOverlay(holder)
        if IsObject(overlay) && overlay.HasOwnProp("Window") && LiveInterfaceWindowHwnd(overlay.Window)
            overlay.Window.Destroy()
        game.Destroy()
    }
}

CTGuiFixtureBookRules(panel, expectVisible := true)
{
    title := panel.ListHeading
    title.GetPos(&x, &y, &w, &h)
    textW := MeasureAccessibleSingleLineText(title, title.Text).Width
    center := x + w / 2
    scale := CTBookScale(panel)
    lane := CTDecorativeRuleLayout(355, Ceil(textW / scale))
    for side, laneControls in [panel.ListRules.Left, panel.ListRules.Right]
    {
        previous := 0
        for control in laneControls
        {
            CTGuiFixtureAssert(control.Visible = (expectVisible && lane >= 26),
                "Trainer decorative rule visibility did not follow the book or measured heading.")
            if control.Visible
            {
                control.GetPos(&rx, &ry, &rw, &rh)
                CTGuiFixtureAssert(rx >= x - 2 && rx + rw <= x + w + 2
                    && ry >= y && ry + rh <= y + h && rh >= Max(1, Round(3 * scale))
                    && (rx + rw <= center - textW / 2 + 2 || rx >= center + textW / 2 - 2),
                    "Trainer decorative rule overlapped the measured heading.")
                if IsObject(previous)
                    CTGuiFixtureAssert(Abs(side = 1 ? rx - previous.End : rx + rw - previous.Start) <= 1,
                        "Trainer decorative rule has a gap between segments.")
                previous := {Start: rx, End: rx + rw}
            }
        }
    }
}

CTGuiFixtureNativeNavigation()
{
    global CharacterPage, NativeTrainerBook, NativeTrainerOwner, LauncherScale, AccessibilityTextSize
    global MacroList, MacroRoot, LaunchSettingsHeading, AppDataDirectory
    metrics := {Heading: 30, Copy: 57, ListHeading: 28, Help: 24, Detail: 24,
        EmptyTitle: 28, EmptyCopy: 48, Row: 26, RunW: 52, EditW: 53, DeleteW: 64,
        Nav: 30, Create: 31, Settings: 31}
    plan := CTBookLayoutPlan(metrics)
    CTGuiFixtureAssert(plan.RowTop = 231 && plan.RowH = 34 && plan.Pitch = 35
        && plan.NavY = 419 && plan.CreateY = 466 && plan.SettingsY = 511 && plan.Extra = 0
        && plan.RunX = 697 && plan.NameW = 141, "Normal Trainer layout anchors changed.")
    metrics.Copy := 100, metrics.Row := 42, metrics.EmptyCopy := 88, metrics.Settings := 46
    enlarged := CTBookLayoutPlan(metrics)
    CTGuiFixtureAssert(enlarged.RowTop > plan.RowTop && enlarged.RowH > plan.RowH
        && enlarged.RowTop + 4 * enlarged.Pitch + enlarged.RowH < enlarged.NavY
        && enlarged.SettingsY + metrics.Settings + 14 <= 575 + enlarged.Extra,
        "Measured Trainer plan did not reserve five rows and shared footer clearance.")
    oldScale := LauncherScale, oldText := AccessibilityTextSize
    book := 0, handles := []
    try
    {
        LauncherScale := 60, AccessibilityTextSize := "Normal"
        OpenCharacterPage()
        book := CharacterPage, controller := NativeTrainerBook, panel := controller.Panel
        handles := [book.Hwnd, book.BookBackdrop.Hwnd]
        CTGuiFixtureAssert(book.HasOwnProp("NativeTrainerPage") && controller.Page = book
            && panel.EmptyFrame.Visible && panel.EmptyIcon.Visible && panel.EmptyTitle.Visible
            && panel.Empty.Visible && !panel.Help.Visible && !panel.Detail.Visible && !panel.Rows[1].Name.Visible
            && panel.PageLabel.Text = "Page 1 / 1" && !panel.Previous.Enabled && !panel.Next.Enabled
            && panel.Create.Enabled && panel.Settings.Enabled && !IsObject(MacroList),
            "Actual Character Book did not mount the native empty Trainer.")
        CTGuiFixtureAssert(!FileExist(CTStoragePath(AppDataDirectory)) && !FileExist(MacroRoot),
            "Opening the native book created a Trainer library or legacy directory.")
        CTGuiFixtureAssert(panel.HasOwnProp("FrameKey") && panel.HasOwnProp("Layout"), "Native book art and geometry were not applied.")
        CTGuiFixtureBookRules(panel)
        headingHandle := panel.Heading.Hwnd
        EditProfile(0)
        CTGuiFixtureAssert(LaunchSettingsHeading.Visible && !panel.Heading.Visible && !panel.EmptyFrame.Visible,
            "Opening the existing character editor did not hide the Trainer.")
        CTGuiFixtureBookRules(panel, false)
        HideProfileEditor()
        CTGuiFixtureAssert(!LaunchSettingsHeading.Visible && panel.Heading.Visible && panel.EmptyIcon.Visible,
            "Returning from character editing did not restore the native Trainer.")
        HideCharacterBookPresentation(book)
        CTLauncherHideBook(book)
        LauncherScale := 60, AccessibilityTextSize := "Large"
        OpenCharacterPage()
        CTGuiFixtureAssert(CharacterPage = book && NativeTrainerBook = controller
            && book.InterfaceFontMode = "Large" && Abs(GetCharacterBookScale() - 0.6) < 0.001,
            "Large Interface Text lost the cached Trainer book.")
        CTGuiFixtureBookRules(panel)
        CTGuiFixtureActivate(panel.Settings, () => IsObject(controller.Modal) && !controller.Modal.Closed && !controller.Busy)
        responsive := controller.Modal
        responsiveHandles := CTGuiFixturePrompt(responsive.Gui, book, true)
        CTGuiFixtureSettingsGeometry(responsive)
        CTGuiFixtureActivate(CTGuiFixtureButton(responsive.Gui, "Cancel"), () => responsive.Closed)
        CTGuiFixtureAssertGone(responsiveHandles)
        HideCharacterBookPresentation(book)
        CTLauncherHideBook(book)
        LauncherScale := 50, AccessibilityTextSize := "Extra Large"
        OpenCharacterPage()
        CTGuiFixtureAssert(CharacterPage = book && NativeTrainerBook = controller && panel.Heading.Hwnd = headingHandle
            && book.InterfaceFontMode = "Extra Large" && Abs(GetCharacterBookScale() - 0.5) < 0.001
            && panel.EmptyFrame.Visible && panel.EmptyIcon.Visible,
            "Cached navigation rebuilt or lost the scaled accessible Trainer.")
        CTGuiFixtureBookRules(panel)
        ; Real Extra Large dialog paths at the cached book's current scale.
        ; No persistence, game input, or real worker. Entirely disposable.
        CTGuiFixtureActivate(panel.Create, () => IsObject(controller.Modal) && !controller.Modal.Closed && !controller.Busy)
        responsive := controller.Modal
        responsiveHandles := CTGuiFixturePrompt(responsive.Gui, book, true)
        CTGuiFixtureEditorGeometry(responsive)
        CTGuiFixtureActivate(CTGuiFixtureButton(responsive.Gui, "Action List"), () => IsObject(responsive.ListEditor))
        responsiveList := responsive.ListEditor
        responsiveListHandles := CTGuiFixturePrompt(responsiveList.Gui, responsive.Gui, false)
        CTGuiFixtureActionListCaptions(responsiveList)
        CTGuiFixtureActivate(CTGuiFixtureButton(responsiveList.Gui, "Cancel"), () => !IsObject(responsive.ListEditor))
        CTGuiFixtureAssertGone(responsiveListHandles)
        CTGuiFixtureActivate(CTGuiFixtureButton(responsive.Gui, "Cancel"), () => responsive.Closed)
        CTGuiFixtureAssertGone(responsiveHandles)
        CTGuiFixtureActivate(panel.Settings, () => IsObject(controller.Modal) && !controller.Modal.Closed && !controller.Busy)
        responsive := controller.Modal
        responsiveHandles := CTGuiFixturePrompt(responsive.Gui, book, true)
        CTGuiFixtureSettingsGeometry(responsive)
        CTGuiFixtureActivate(CTGuiFixtureButton(responsive.Gui, "Cancel"), () => responsive.Closed)
        CTGuiFixtureAssertGone(responsiveHandles)
        panel.EmptyFrame.GetPos(&x, &y, &w, &h)
        panel.Empty.GetPos(&tx, &ty, &tw, &th)
        panel.Previous.GetPos(, &navY)
        panel.Settings.GetPos(, &settingsY, , &settingsH)
        book.BookCloseButton.GetPos(, &closeY)
        CTGuiFixtureAssert(tx >= x && ty >= y && tx + tw <= x + w && ty + th <= y + h
            && y + h < navY && settingsY + settingsH < closeY,
            "Measured Trainer empty, pagination, settings or shared footer geometry overlapped.")
        CTGuiFixtureAssert(!IsObject(NativeTrainerOwner.Host) && !IsObject(NativeTrainerOwner.Pending)
            && !FileExist(CTStoragePath(AppDataDirectory)) && !FileExist(MacroRoot),
            "Native navigation invoked a worker or wrote storage.")
    }
    finally
    {
        if IsObject(CharacterPage)
        {
            CTLauncherHideBook(CharacterPage)
            DestroyCharacterBookWindow(CharacterPage)
            CharacterPage := 0
        }
        if IsObject(NativeTrainerOwner) && !IsObject(NativeTrainerOwner.Host) && !IsObject(NativeTrainerOwner.Pending)
            NativeTrainerOwner := 0
        LauncherScale := oldScale, AccessibilityTextSize := oldText
        CTGuiFixtureAssertGone(handles)
    }
}

CTGuiFixtureStageIconSample()
{
    global AppDataDirectory
    CTGuiFixtureAssert(A_Args.Length && A_Args[1] = "--check-trainer-gui"
        && InStr(AppDataDirectory, A_Temp "\tes3np-launcher-check-") = 1, "Icon sample requires disposable fixture.")
    folder := AppDataDirectory "\trainer\icons"
    CTGuiFixtureAssert(!FileExist(folder), "Unexpected icon fixture folder.")
    DirCreate(folder)
    encoded := "iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAJElEQVR4nGOQkxSBowUpCIRLnGEQaiBGEbL4YNQwCIN1JMYDACoAsYGpGECMAAAAAElFTkSuQmCC", size := 0
    CTGuiFixtureAssert(DllCall("crypt32\CryptStringToBinaryW", "WStr", encoded, "UInt", 0, "UInt", 1,
        "Ptr", 0, "UInt*", &size, "Ptr", 0, "Ptr", 0), "Could not size synthetic fixture PNG.")
    sample := Buffer(size)
    CTGuiFixtureAssert(DllCall("crypt32\CryptStringToBinaryW", "WStr", encoded, "UInt", 0, "UInt", 1,
        "Ptr", sample, "UInt*", &size, "Ptr", 0, "Ptr", 0), "Could not decode synthetic fixture PNG.")
    for choice in CTSlotChoices()
    {
        file := FileOpen(folder "\" choice.Id ".png", "w", "CP0")
        try CTGuiFixtureAssert(file.RawWrite(sample, size) = size, "Could not write disposable icon sample.")
        finally file.Close()
    }
}

CheckNativeTrainerGuiSmoke()
{
    global LauncherGui, LauncherScale, LauncherHeading, AppDataDirectory, MacroRoot, MacroItems, MacroSessionLinks
    global NativeTrainerOwner, NativeMacroPanel, LauncherRestoreModalDepth
    LauncherScale := 100, LauncherHeading := 0
    LauncherGui := Gui("-Caption -Border -DPIScale", "Native Trainer smoke owner")
    controller := 0, restoreDepth := LauncherRestoreModalDepth, failed := false
    try
    {
        CTGuiFixtureAssert(InStr(AppDataDirectory, A_Temp "\tes3np-launcher-check-") = 1
            && MacroRoot = AppDataDirectory "\macros" && !FileExist(MacroRoot),
            "Trainer desktop fixture does not own a fresh disposable profile.")
        InitButtonPainter()
        OnMessage(0x0201, PressButton)
        OnMessage(0x0202, ReleaseButton)
        OnMessage(0x0215, HandleCaptureLost)
        OnMessage(0x0100, HandleThemedButtonKey)
        LauncherGui.Show("w930 h590")
        RunMenuSmokeCase("Themed input isolation", () => CheckThemedReleaseIsolation(LauncherGui))
        RunMenuSmokeCase("Trainer native book navigation", () => CTGuiFixtureNativeNavigation())
        profiles := []
        Loop 6
            profiles.Push(CTRecord(A_Index, A_Index = 2 ? "WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW" : "Native fixture " A_Index,
                "LCtrl", ParseMacroQuickKeyPlan("1|-,-,-"), AFSequenceParse("camera"), AFSequenceParse("fish"), CTTimingDefaults()))
        CTStorageCommit(CTStorageEmpty(), profiles, "F8", "F9")
        CTGuiFixtureStageIconSample()
        state := {Idle: true, ActiveId: 0, Starts: 0, Stops: 0}
        worker := {State: () => state, Start: CTGuiFixtureWorkerStart.Bind(state), Stop: CTGuiFixtureWorkerStop.Bind(state),
            Labels: () => Map("camera", "C", "pole", "R")}
        controller := CTCreateBookController(LauncherGui, worker)
        RunMenuSmokeCase("Trainer book inline controls", () => CTGuiFixtureBook(controller, state))
        RunMenuSmokeCase("Trainer editor and nested dialogs", () => CTGuiFixtureEditor(controller))
        RunMenuSmokeCase("Trainer settings and logs", () => CTGuiFixtureSettings(controller))
        CTHideBookController(controller)
        CTGuiFixtureAssert(!controller.Panel.Heading.Visible && !controller.Panel.Rows[1].Name.Visible,
            "Hiding the Trainer book left visible controls.")
        LauncherGui.Hide()
        RunMenuSmokeCase("Trainer overlay presentation", () => CTGuiFixtureOverlay())
        CTGuiFixtureAssert(!MacroItems.Length && !MacroSessionLinks.Count && !IsObject(NativeMacroPanel)
            && !IsObject(NativeTrainerOwner) && !FileExist(MacroRoot) && state.Starts = 1 && state.Stops = 1
            && LauncherRestoreModalDepth = restoreDepth, "Trainer GUI fixture crossed the legacy or live worker boundary or leaked a restore scope.")
    }
    catch Error as err
    {
        WriteMenuSmokeProgress("FAIL: Trainer GUI - " SanitizeDiagnosticText(err.Message))
        failed := true
    }
    finally
    {
        if IsObject(controller)
            CTHideBookController(controller)
        ResetThemedPointerState()
        DestroyScaledMenu(LauncherGui)
    }
    if failed
        ExitApp(217)
    WriteMenuSmokeProgress("COMPLETE | Native Trainer GUI smoke test | 6")
    ExitApp(0)
}
