; Themed control builders, pointer state and event routing.

global KeyboardFocusButton := 0

DragLauncher(wParam, lParam, msg, hwnd)
{
    global LauncherGui, DragStrip
    if hwnd != DragStrip.Hwnd
        return
    DllCall("ReleaseCapture")
    SendMessage(0xA1, 2, 0, , "ahk_id " LauncherGui.Hwnd)
    return 0
}

AddLauncherButton(y, name, action, topPadding := 0)
{
    global LauncherGui, ButtonFaces
    InitButtonPainter()
    SetAccessibleTextFont(LauncherGui, "s10 Bold", LauncherThemeFont())
    ; Only the first row needs its transparent top padding removed to clear the heading.
    button := LauncherGui.Add("Custom", "ClassButton x370 y" (y - 11 + topPadding)
        " w220 h" (48 - topPadding) " +0xB +Tabstop", name)
    DllCall("uxtheme\SetWindowTheme", "Ptr", button.Hwnd, "WStr", "", "WStr", "")
    face := {Control: button, Label: button, Action: action, Y: y, Gui: LauncherGui, Window: LauncherGui.Hwnd, Book: false, State: "normal", BaseX: 370, BaseWidth: 220, BaseHeight: 48, TopPadding: topPadding}
    ButtonFaces[button.Hwnd] := face
    AttachButtonPainter(button.Hwnd)
    return button
}

AddStyledButton(gui, x, y, width, height, text, action)
{
    global ButtonFaces
    InitButtonPainter()
    ; Settings parchment controls are sized by V016S. Its button fonts must
    ; use that same scale instead of remaining 10pt at 50/60 percent.
    ; Other books are scaled together later by ScaleOwnedMenuContent.
    buttonScale := gui.HasOwnProp("MenuButtonScale") ? gui.MenuButtonScale : 1.0
    SetAccessibleTextFont(gui, "s" Max(7, Round(10 * buttonScale)) " Bold", LauncherThemeFont())
    button := gui.Add("Custom", "ClassButton x" x " y" y " w" width " h" height " +0xB +Tabstop", text)
    DllCall("uxtheme\SetWindowTheme", "Ptr", button.Hwnd, "WStr", "", "WStr", "")
    ButtonFaces[button.Hwnd] := {Control: button, Label: button, Action: action, Y: y, X: x, Gui: gui, Window: gui.Hwnd, Book: true, State: "normal", BaseX: x, BaseWidth: width, BaseHeight: height}
    if gui.HasOwnProp("ThemedButtonBackground")
        ButtonFaces[button.Hwnd].SolidBackground := gui.ThemedButtonBackground
    AttachButtonPainter(button.Hwnd)
    return button
}

; Style a real Windows dialog button without replacing its default-button
; style, BN_CLICKED handler, tab order or keyboard behavior.
StyleNativeDialogButton(gui, button, background)
{
    global ButtonFaces
    InitButtonPainter()
    button.GetPos(&x, &y, &width, &height)
    ButtonFaces[button.Hwnd] := {Control: button, Label: button, Action: 0, X: x, Y: y,
        Gui: gui, Window: gui.Hwnd, Book: true, State: "normal", BaseX: x, BaseWidth: width,
        BaseHeight: height, NativeDialogButton: true, SolidBackground: background}
    DllCall("uxtheme\SetWindowTheme", "Ptr", button.Hwnd, "WStr", "", "WStr", "")
    AttachButtonPainter(button.Hwnd)
    return button
}

FocusBookInlineEdit(field)
{
    field.Focus()
    DllCall("SendMessageW", "Ptr", field.Hwnd, "UInt", 0x00B1, "Ptr", 0, "Ptr", -1)
}

AddBookLabel(gui, x, y, width, height, text)
{
    global ButtonFaces
    label := gui.Add("Text", "x" x " y" y " w" width " h" height, text)
    ButtonFaces[label.Hwnd] := {Control: label, Label: label, Action: 0, IsLabel: true, Y: y, X: x, Gui: gui, Window: gui.Hwnd, Book: true, State: "normal"}
    AttachButtonPainter(label.Hwnd)
    return label
}

AddBookTick(gui, x, y, action)
{
    global ButtonFaces
    tick := AddBookLabel(gui, x, y, 18, 18, "")
    tick.Opt("+0x100")
    ButtonFaces[tick.Hwnd].IsTick := true
    ButtonFaces[tick.Hwnd].Checked := false
    tick.OnEvent("Click", action)
    return tick
}

SetBookTick(tick, checked)
{
    global ButtonFaces
    ButtonFaces[tick.Hwnd].Checked := checked
    DllCall("InvalidateRect", "Ptr", tick.Hwnd, "Ptr", 0, "Int", 0)
}

UnregisterThemedControl(control)
{
    global ButtonFaces, ButtonPaintCallback, HoverButton, PressedButton, KeyboardFocusButton
    if !IsObject(control)
        return
    handle := 0
    try handle := control.Hwnd
    if !handle || !ButtonFaces.Has(handle)
        return
    if PressedButton = handle
    {
        PressedButton := 0
        DllCall("ReleaseCapture")
    }
    if HoverButton = handle
        HoverButton := 0
    if KeyboardFocusButton = handle
        KeyboardFocusButton := 0
    if IsSet(ButtonPaintCallback) && DllCall("IsWindow", "Ptr", handle)
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", handle, "Ptr", ButtonPaintCallback, "UPtr", 1)
    ForgetThemedFace(handle)
}

DestroyBookControl(control)
{
    ; Dynamic book controls may participate in custom painting. Unregister their
    ; HWND before Destroy() so no queued paint/input message can see stale state.
    UnregisterThemedControl(control)
    try control.Destroy()
}

ShowButtonFace(handle)
{
    global ButtonFaces, HoverButton, PressedButton, KeyboardFocusButton
    if !ButtonFaces.Has(handle) || !DllCall("IsWindow", "Ptr", handle)
    {
        if ButtonFaces.Has(handle)
            ForgetThemedFace(handle)
        return
    }
    face := ButtonFaces[handle]
    state := PressedButton = handle ? "down" : (HoverButton = handle || KeyboardFocusButton = handle) ? "hover" : "normal"
    if face.State = state
        return
    face.State := state
    DllCall("RedrawWindow", "Ptr", handle, "Ptr", 0, "Ptr", 0, "UInt", 0x0121)
}

SyncKeyboardFocus(*)
{
    global ButtonFaces, KeyboardFocusButton
    if !IsSet(ButtonFaces)
        return
    focused := DllCall("GetFocus", "Ptr")
    nextFocus := ButtonFaces.Has(focused) && DllCall("IsWindow", "Ptr", focused) && !ButtonFaces[focused].HasOwnProp("IsLabel") ? focused : 0
    previous := KeyboardFocusButton
    KeyboardFocusButton := nextFocus
    if previous && previous != nextFocus
        ShowButtonFace(previous)
    if nextFocus
        ShowButtonFace(nextFocus)
}

RepaintMenuButtons(*)
{
    global ButtonFaces
    stale := []
    for handle, face in ButtonFaces
    {
        if !DllCall("IsWindow", "Ptr", handle)
        {
            stale.Push(handle)
            continue
        }
        PaintButtonNow(handle)
    }
    for handle in stale
        ForgetThemedFace(handle)
}

SyncDynamicButtonGeometry()
{
    global ButtonFaces, LauncherGui
    stale := []
    for handle, face in ButtonFaces
    {
        if !DllCall("IsWindow", "Ptr", handle)
        {
            stale.Push(handle)
            continue
        }
        if face.HasOwnProp("IsLabel")
            continue
        ; Launcher controls keep their original base geometry for display scaling.
        ; Other windows can intentionally resize/move controls while refreshing,
        ; so make that live geometry the new themed-button baseline.
        if IsObject(LauncherGui) && face.Window = LauncherGui.Hwnd
            continue
        face.Control.GetPos(&x, &y, &width, &height)
        face.X := x
        face.Y := y
        face.BaseX := x
        face.BaseWidth := width
        face.BaseHeight := height
    }
    for handle in stale
        ForgetThemedFace(handle)
}

FinishButtonDisplay()
{
    global InterfaceUpdating
    if IsSet(InterfaceUpdating) && InterfaceUpdating
        return
    SyncDynamicButtonGeometry()
    RepaintMenuButtons()
}

ResetThemedPointerState()
{
    global ButtonFaces, HoverButton, PressedButton, KeyboardFocusButton
    ; Controls can be destroyed/recreated under a loading cover. Never carry a
    ; press, hover, capture, or keyboard-focus handle across that transition.
    oldHover := HoverButton
    UpdateCharacterNameHover(oldHover, 0)
    UpdateTrainerSlotHover(oldHover, 0)
    oldPress := PressedButton
    oldFocus := KeyboardFocusButton
    PressedButton := 0
    HoverButton := 0
    KeyboardFocusButton := 0
    DllCall("ReleaseCapture")
    for handle in [oldHover, oldPress, oldFocus]
        if handle && ButtonFaces.Has(handle) && DllCall("IsWindow", "Ptr", handle)
            ShowButtonFace(handle)
}

UpdateButtonHover()
{
    global ButtonFaces, HoverButton, PressedButton, KeyboardFocusButton
    if !IsSet(ButtonFaces)
        return
    MouseGetPos(&x, &y, &window)
    nextHover := 0
    stale := []
    if window
    {
        rect := Buffer(16, 0)
        for handle, face in ButtonFaces
        {
            if !DllCall("IsWindow", "Ptr", handle)
            {
                stale.Push(handle)
                continue
            }
            button := face.Control
            if face.HasOwnProp("IsLabel") || window != face.Window || !button.Visible || !button.Enabled
                continue
            DllCall("GetWindowRect", "Ptr", handle, "Ptr", rect)
            if x >= NumGet(rect, 0, "Int") && x < NumGet(rect, 8, "Int") && y >= NumGet(rect, 4, "Int") && y < NumGet(rect, 12, "Int")
            {
                nextHover := handle
                break
            }
        }
    }
    for handle in stale
        ForgetThemedFace(handle)
    previous := HoverButton
    previousPress := PressedButton
    HoverButton := nextHover
    ; Do not let the hover timer clear a real button press. WM_LBUTTONUP owns
    ; PressedButton/capture lifetime; polling GetKeyState here could race the release
    ; message and swallow the activation, causing the intermittent "click twice" bug.
    if PressedButton && (!ButtonFaces.Has(PressedButton) || !DllCall("IsWindow", "Ptr", PressedButton))
    {
        PressedButton := 0
        DllCall("ReleaseCapture")
    }
    for handle in [previous, nextHover, previousPress, KeyboardFocusButton]
        if handle
            ShowButtonFace(handle)
    UpdateCharacterNameHover(previous, nextHover)
    UpdateTrainerSlotHover(previous, nextHover)
}

; The existing 30 ms pointer poll drives only the currently hovered
; overflowing character name; no separate timer or moving HWND is needed.
UpdateCharacterNameHover(previous, nextHover)
{
    global ButtonFaces
    if previous != nextHover && ButtonFaces.Has(previous)
    {
        face := ButtonFaces[previous]
        if face.HasOwnProp("CharacterName")
        {
            face.CharacterNameStart := 0
            face.CharacterNameOffset := 0
            DllCall("InvalidateRect", "Ptr", previous, "Ptr", 0, "Int", 0)
        }
    }
    if !ButtonFaces.Has(nextHover)
        return
    face := ButtonFaces[nextHover]
    if !face.HasOwnProp("CharacterName") || !face.CharacterNameOverflow
        return
    if !face.CharacterNameStart
        face.CharacterNameStart := A_TickCount
    elapsed := Max(0, A_TickCount - face.CharacterNameStart - 350)
    offset := Min(face.CharacterNameOverflow, Floor(elapsed * 0.045))
    if offset != face.CharacterNameOffset
    {
        face.CharacterNameOffset := offset
        DllCall("InvalidateRect", "Ptr", nextHover, "Ptr", 0, "Int", 0)
    }
}

UpdateTrainerSlotHover(previous, nextHover)
{
    global ButtonFaces
    ; One existing pointer poll; no timer or moving HWND per slot.
    if ButtonFaces.Has(previous) && previous != nextHover
    {
        old := ButtonFaces[previous]
        if old.HasOwnProp("TrainerHoverLabel")
            SetTrainerSlotHoverText(old.TrainerHoverLabel, "")
    }
    if !ButtonFaces.Has(nextHover)
        return
    face := ButtonFaces[nextHover]
    if !face.HasOwnProp("TrainerHoverLabel")
        return
    label := face.TrainerHoverLabel
    if !DllCall("IsWindowEnabled", "Ptr", face.Window) || !face.Control.Enabled
    {
        SetTrainerSlotHoverText(label, "")
        return
    }
    SetTrainerSlotHoverText(label, face.HasOwnProp("TrainerHoverText") ? face.TrainerHoverText : "")
    UpdateCharacterNameHover(label.Hwnd, label.Hwnd)
}

SetTrainerSlotHoverText(label, value)
{
    global ButtonFaces
    if !ButtonFaces.Has(label.Hwnd) || !DllCall("IsWindow", "Ptr", label.Hwnd)
        return
    if label.Text = value
        return
    label.Text := value
    face := ButtonFaces[label.Hwnd]
    label.GetPos(, , &width)
    face.CharacterNameOverflow := Max(0, MeasureAccessibleSingleLineText(label, value).Width - width + 4)
    face.CharacterNameStart := 0, face.CharacterNameOffset := 0
    DllCall("InvalidateRect", "Ptr", label.Hwnd, "Ptr", 0, "Int", 0)
}

PressButton(wParam, lParam, msg, hwnd)
{
    global ButtonFaces, PressedButton, HoverButton
    ; Recover a parent-routed press only at mouse-down, never from a release.
    if !ButtonFaces.Has(hwnd)
    {
        if !hwnd || DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") != hwnd
            return
        MouseGetPos(, , &pointerWindow, &pointerControl, 2)
        if !ButtonFaces.Has(pointerControl) || pointerWindow != ButtonFaces[pointerControl].Window
            || hwnd != pointerWindow
            return
        hwnd := pointerControl
    }
    if !DllCall("IsWindow", "Ptr", hwnd) || ButtonFaces[hwnd].HasOwnProp("IsLabel")
        || ButtonFaces[hwnd].HasOwnProp("NativeDialogButton") || !ButtonFaces[hwnd].Control.Enabled
        || !DllCall("IsWindowEnabled", "Ptr", ButtonFaces[hwnd].Window)
        || !DllCall("IsWindowVisible", "Ptr", hwnd)
        return
    ; The side panel toggle stays reachable by Tab, but a mouse click should
    ; leave focus where it was so the toggle stops looking hovered on exit.
    if !ButtonFaces[hwnd].HasOwnProp("IsChatTab")
    {
        DllCall("SetFocus", "Ptr", hwnd)
        SetTimer(SyncKeyboardFocus, -1)
    }
    PressedButton := hwnd
    HoverButton := hwnd
    DllCall("SetCapture", "Ptr", hwnd)
    ShowButtonFace(hwnd)
    return 0
}

ReleaseButton(wParam, lParam, msg, hwnd)
{
    global ButtonFaces, PressedButton, HoverButton
    ; Standard dialog buttons must receive their own native mouse-up.
    if ButtonFaces.Has(hwnd) && ButtonFaces[hwnd].HasOwnProp("NativeDialogButton")
        return
    if ReleaseMenuScroll()
        return 0
    ; A mouse-up without a recorded themed press is not an activation.
    ; Native file dialogs and other windows can finish a click over our UI.
    if !PressedButton
        return
    handle := PressedButton
    if !ButtonFaces.Has(handle) || !DllCall("IsWindow", "Ptr", handle)
    {
        if ButtonFaces.Has(handle)
            ForgetThemedFace(handle)
        PressedButton := 0
        HoverButton := 0
        DllCall("ReleaseCapture")
        return 0
    }
    face := ButtonFaces[handle]
    captured := DllCall("GetCapture", "Ptr") = handle
    rect := Buffer(16, 0)
    ; Captured WM_LBUTTONUP coordinates are signed client coordinates.
    x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
    x := x >= 0x8000 ? x - 0x10000 : x
    y := y >= 0x8000 ? y - 0x10000 : y
    inside := captured && hwnd = handle && DllCall("IsWindowEnabled", "Ptr", face.Window)
        && DllCall("IsWindowVisible", "Ptr", handle)
        && DllCall("GetClientRect", "Ptr", handle, "Ptr", rect)
        && x >= 0 && x < NumGet(rect, 8, "Int") && y >= 0 && y < NumGet(rect, 12, "Int")
    PressedButton := 0
    if captured
        DllCall("ReleaseCapture")
    HoverButton := inside ? handle : 0
    ShowButtonFace(handle)
    if inside
        ActivateThemedButton(handle)
    return 0
}

ActivateThemedButton(handle)
{
    global ButtonFaces
    if !ButtonFaces.Has(handle) || !DllCall("IsWindow", "Ptr", handle)
    {
        if ButtonFaces.Has(handle)
            ForgetThemedFace(handle)
        return
    }
    face := ButtonFaces[handle]
    if face.HasOwnProp("IsLabel") || face.HasOwnProp("NativeDialogButton") || !face.Control.Enabled || !face.Control.Visible
        || !DllCall("IsWindowEnabled", "Ptr", face.Window) || !DllCall("IsWindowVisible", "Ptr", handle)
        return
    ; A blocking choice dialog cannot run inside the same non-reentrant
    ; mouse/key message monitor that must dispatch its own buttons.
    if face.HasOwnProp("DeferredAction") && face.DeferredAction
    {
        if face.HasOwnProp("ActionPending") && face.ActionPending
            return
        face.ActionPending := true
        identity := face.HasOwnProp("DeferredIdentity") ? face.DeferredIdentity : 0
        SetTimer(DispatchDeferredThemedAction.Bind(handle, face, identity), -10)
        return
    }
    InvokeThemedButtonAction(face)
}

DispatchDeferredThemedAction(handle, face, identity := 0)
{
    global ButtonFaces, LauncherDataResetting
    try
    {
        if LauncherDataResetting || !IsSet(ButtonFaces)
            return
        if !ButtonFaces.Has(handle) || ButtonFaces[handle] != face
            || (face.HasOwnProp("DeferredIdentity") && face.DeferredIdentity != identity)
            || !DllCall("IsWindow", "Ptr", handle)
            || !DllCall("IsWindowEnabled", "Ptr", face.Window)
            || !face.Control.Enabled || !face.Control.Visible
            || !DllCall("IsWindowVisible", "Ptr", handle)
            return
        InvokeThemedButtonAction(face)
    }
    finally face.ActionPending := false
}

InvokeThemedButtonAction(face)
{
    global CharacterPage
    if ButtonNeedsRenderCover(face)
    {
        reserveResize := IsObject(CharacterPage) && face.Gui = CharacterPage
        BeginInterfaceUpdate(face.Gui, LoadingMessageForButton(face), true, LoadingStepsForButton(face), false, reserveResize)
        try face.Action.Call()
        finally EndInterfaceUpdate()
    }
    else
        face.Action.Call()
}

HandleThemedButtonKey(wParam, lParam, msg, hwnd)
{
    global ButtonFaces
    if wParam = 0x09 ; Tab: let Windows/AHK move focus, then read the final focused control.
    {
        SetTimer(SyncKeyboardFocus, -1)
        return
    }
    if !ButtonFaces.Has(hwnd) || !DllCall("IsWindow", "Ptr", hwnd) || ButtonFaces[hwnd].HasOwnProp("IsLabel")
        || ButtonFaces[hwnd].HasOwnProp("NativeDialogButton")
        return
    if wParam = 0x0D || wParam = 0x20
    {
        ActivateThemedButton(hwnd)
        return 0
    }
}

HandleThemedButtonFocus(wParam, lParam, msg, hwnd)
{
    ; Focus notifications happen during Windows' focus transition. Defer reading
    ; GetFocus until the transition has completed so visual state always matches reality.
    SetTimer(SyncKeyboardFocus, -1)
}

HandleMouseDown(wParam, lParam, msg, hwnd)
{
    global DragStrip, BookDragStrip, CharacterPage
    if IsSet(BookDragStrip) && hwnd = BookDragStrip.Hwnd
    {
        DllCall("ReleaseCapture")
        SendMessage(0xA1, 2, 0, , "ahk_id " CharacterPage.Hwnd)
        return 0
    }
    if PressMenuScroll(hwnd)
        return 0
    if hwnd = DragStrip.Hwnd
        return DragLauncher(wParam, lParam, msg, hwnd)
    return PressButton(wParam, lParam, msg, hwnd)
}

HandleCaptureLost(wParam, lParam, msg, hwnd)
{
    global PressedButton
    if !PressedButton || hwnd != PressedButton
        return
    previous := PressedButton
    PressedButton := 0
    ShowButtonFace(previous)
}
