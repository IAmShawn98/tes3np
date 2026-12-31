; Live character-book and launcher-settings presentation.

global V016CharacterLayoutApplied := false
global V016SettingsGuiHwnd := 0
global V016SettingsScale := 1.0
global V016ReadabilityState := 0
global V016FollowWindowsState := 0

; Shared book/settings visibility helper. Both the native control and
; themed painted face must be hidden/shown together to prevent ghost buttons.
SetBookControlVisible(control, visible)
{
    global ButtonFaces
    try control.Visible := visible
    try if ButtonFaces.Has(control.Hwnd)
    {
        face := ButtonFaces[control.Hwnd]
        if face.HasOwnProp("Control") && IsObject(face.Control)
            face.Control.Visible := visible
        if face.HasOwnProp("Label") && IsObject(face.Label)
            face.Label.Visible := visible
    }
    ; Avoid forcing one parent repaint per control; the page update handles it.
}

InitializeV016UiRefinements()
{
    ; Character layout is applied explicitly when the Character Book is built or
    ; refreshed. Do not wake the launcher four times per second just to discover
    ; that the layout has already been applied.
    OnMessage(0x84, HandleV016SettingsHitTest)
    OnMessage(0x115, HandleV016SettingsScroll)
}

V016S(value)
{
    global V016SettingsScale
    return Round(value * V016SettingsScale)
}

V016Font(value)
{
    global V016SettingsScale
    return Max(7, Round(value * V016SettingsScale))
}

AddV016SettingsCopy(settings, x, y, width, reservedHeight, text)
{
    ; The Settings and Launcher Data pages are already built from a shared
    ; copyExtra stack. Measure the COMPLETE text in the font actually attached
    ; to the new native control and grow that control *before* subsequent
    ; sections and their buttons are positioned. Never downfit the font.
    label := settings.Add("Text", "x" V016S(x) " y" y " w" V016S(width) " BackgroundTrans +Wrap", text)
    label.GetPos(, , , &measuredHeight)
    reserved := V016S(reservedHeight)
    ; DT_CALCRECT can expose overflow that the default AHK Static height
    ; misses at Large/Extra Large or on high-DPI native font rendering.
    measuredHeight := Max(measuredHeight,
        MeasureAccessibleWrappedText(label, text, Max(1, V016S(width) - V016S(4)))
            + V016S(4))
    label.Move(, , , Max(reserved, measuredHeight))
    return Max(0, measuredHeight - reserved)
}

; Reflow existing controls in ordered rows after building the measured
; explanatory copy. Normal retains its original positions and dimensions.
IsV016SettingsSelector(control)
{
    return control.Type = "DDL" || control.Type = "DropDownList"
}

PlanV016MeasuredRows(groups)
{
    global ButtonFaces
    placements := [], offset := 0, previousBottom := 0
    for group in groups
    {
        entries := [], originalTop := 100000, originalBottom := 0
        actionHeight := 0
        for control in group
        {
            control.GetPos(&x, &y, &w, &h)
            combo := IsV016SettingsSelector(control)
            if combo
            {
                rect := Buffer(16, 0)
                if DllCall("GetWindowRect", "Ptr", control.Hwnd, "Ptr", rect)
                    h := Ceil((NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")) / AccessibleLayoutDpi(control))
            }
            height := h, action := ButtonFaces.Has(control.Hwnd)
            if !combo
            {
                ; Paired buttons stay paired; wrap the full caption inside
                ; its measured taller face rather than shrinking its font.
                padding := action ? V016S(8) : V016S(4)
                height := Max(h, MeasureAccessibleWrappedText(control,
                    control.Text, Max(1, w - padding)) + Max(2, V016S(action ? 6 : 4)))
                if action
                {
                    if control.Gui.HasOwnProp("SettingsAction") && control = control.Gui.SettingsAction
                        height := Max(height, MeasureAccessibleWrappedText(control,
                            "Save Changes", Max(1, w - padding)) + Max(2, V016S(6)))
                    actionHeight := Max(actionHeight, height)
                }
            }
            originalTop := Min(originalTop, y)
            originalBottom := Max(originalBottom, y + h)
            entries.Push({Control: control, X: x, Y: y, Width: w,
                Height: height, Combo: combo, Action: action})
        }
        if previousBottom
            offset := Max(offset, previousBottom + V016S(4) - originalTop)
        bottom := originalBottom + offset
        for entry in entries
        {
            entry.Y += offset
            if entry.Action
                entry.Height := actionHeight
            placements.Push(entry)
            bottom := Max(bottom, entry.Y + entry.Height)
        }
        previousBottom := bottom
        offset := Max(offset, bottom - originalBottom)
    }
    return {Entries: placements, Extra: Max(0, offset)}
}

ApplyV016MeasuredRows(groups, measureNormal := false)
{
    global AccessibilityTextSize, ButtonFaces
    if AccessibilityTextSize = "Normal" && !measureNormal
        return 0
    plan := PlanV016MeasuredRows(groups)
    for entry in plan.Entries
    {
        control := entry.Control
        if entry.Combo
            control.Move(entry.X, entry.Y)
        else if entry.Action
        {
            face := ButtonFaces[control.Hwnd]
            face.NoAccessibleDownfit := true
            face.AccessibleWrappedButton := true
            MoveStyledButton(control, entry.X, entry.Y, entry.Width, entry.Height)
        }
        else
            control.Move(entry.X, entry.Y, entry.Width, entry.Height)
    }
    return plan.Extra
}

; The visible view owns its measured footer, not the tallest visited page.
; Keep the existing baseline roll clearance (590 - 513 design units).
; Signed extra allows compact views as well as accessible wrapped content.
V016ParchmentExtraFromFooter(control)
{
    control.GetPos(, &y, , &height)
    return y + height - V016S(513)
}

SetV016SettingsParchment(settings, extra)
{
    if extra = settings.ParchmentExtra
        return false
    settings.Parchment.Move(, , , V016S(650) + extra)
    settings.Parchment.Value := A_ScriptDir "\\assets\\controls\\scroll-panel.png"
    settings.ParchmentExtra := extra
    return true
}

; Call under the existing resize-capable interface frame cover. Reconcile
; both directions, remove stale scroll ranges and center at the actual owner.
ResizeV016SettingsView(settings, extra, restoreScroll := 0, center := true)
{
    global LauncherGui
    SetV016SettingsScroll(settings)
    changed := SetV016SettingsParchment(settings, extra)
    available := V016SettingsWorkHeight()
    viewport := PlanV016SettingsViewport(V016S(590) + extra, available)
    if changed || !settings.HasOwnProp("V016ViewportHeight")
        || settings.V016ViewportHeight != viewport.Height
        || settings.V016ScrollLimit != viewport.Limit
    {
        ShowV016SettingsViewport(settings, "Resize", available)
        center := true
    }
    if center
        PositionOwnedMenuAtParent(settings, LauncherGui)
    if restoreScroll
        SetV016SettingsScroll(settings, restoreScroll)
}

GetV016SettingsFitScale(requiredHeight := 626)
{
    global LauncherGui
    ; Match the active launcher percentage, bounded by owner work-area fit.
    ; The old independent "readability" fit left Settings at 100% even for
    ; a 50% launcher. Keep the same proportional sizes for every page.
    WinGetPos(&x, &y, &w, &h, "ahk_id " LauncherGui.Hwnd)
    monitor := MonitorFromPoint(x + w // 2, y + h // 2)
    MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
    dpi := A_ScreenDPI / 96
    fit := Min(1.0, (right - left - 24) / (512 * dpi),
        (bottom - top - 24) / (requiredHeight * dpi))
    ; Reserve space for the native scrollbar. Prefer a readable half-size
    ; layout to indefinite shrinking solely to fit the available height.
    scrollWidth := DllCall("GetSystemMetrics", "Int", 2, "Int")
    widthFit := Min(1.0, (right - left - 24 - scrollWidth) / (512 * dpi))
    fit := Min(widthFit, Max(fit, Min(0.5, widthFit)))
    return Max(0.1, Min(GetOwnedMenuScale(), fit))
}

V016SettingsWorkHeight()
{
    global LauncherGui
    WinGetPos(&x, &y, &w, &h, "ahk_id " LauncherGui.Hwnd)
    monitor := MonitorFromPoint(x + w // 2, y + h // 2)
    MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
    return Max(1, Floor((bottom - top - 24) / (A_ScreenDPI / 96)))
}

PlanV016SettingsViewport(contentHeight, availableHeight)
{
    height := Max(1, Min(contentHeight, availableHeight))
    return {Height: height, Limit: Max(0, contentHeight - height)}
}

UpdateV016SettingsScrollInfo(settings)
{
    if !settings.HasOwnProp("V016ScrollLimit") || !settings.V016ScrollLimit
        return
    info := Buffer(28, 0) ; SCROLLINFO
    NumPut("UInt", info.Size, "UInt", 7, "Int", 0,
        "Int", settings.V016ContentHeight - 1, "UInt", settings.V016ViewportHeight,
        "Int", settings.V016ScrollOffset, info)
    DllCall("SetScrollInfo", "Ptr", settings.Hwnd, "Int", 1, "Ptr", info, "Int", 1)
}

SetV016SettingsScroll(settings, position := 0)
{
    global ButtonFaces
    if !settings.HasOwnProp("V016ScrollLimit")
        return
    target := Max(0, Min(settings.V016ScrollLimit, position))
    delta := settings.V016ScrollOffset - target
    if !delta
        return
    ; Keep the layered parent visible. Store absolute logical origins so
    ; repeated scrolling at fractional DPI never accumulates rounding drift.
    global InterfaceUpdating
    previous := Critical("On")
    try
    {
        if !settings.V016ScrollOffset
        {
            settings.V016ScrollOrigins := Map()
            for control in settings
            {
                control.GetPos(, &y)
                settings.V016ScrollOrigins[control.Hwnd] := y
            }
        }
        for control in settings
        {
            y := settings.V016ScrollOrigins[control.Hwnd] - target
            control.Move(, y)
            if ButtonFaces.Has(control.Hwnd)
                ButtonFaces[control.Hwnd].Y := y
        }
        settings.V016ScrollOffset := target
        if !target
            settings.V016ScrollOrigins := Map()
        UpdateV016SettingsScrollInfo(settings)
        if !InterfaceUpdating && DllCall("IsWindowVisible", "Ptr", settings.Hwnd)
            DllCall("RedrawWindow", "Ptr", settings.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0185)
    }
    finally Critical(previous)
}

ShowV016SettingsViewport(settings, options, availableHeight := unset)
{
    SetV016SettingsScroll(settings)
    if !IsSet(availableHeight)
        availableHeight := V016SettingsWorkHeight()
    contentHeight := V016S(590) + settings.ParchmentExtra
    viewport := PlanV016SettingsViewport(contentHeight, availableHeight)
    settings.V016ContentHeight := contentHeight
    settings.V016ViewportHeight := viewport.Height
    settings.V016ScrollLimit := viewport.Limit
    settings.V016ScrollOffset := 0
    if viewport.Limit
        settings.Opt("+0x200000") ; WS_VSCROLL
    else
        settings.Opt("-0x200000")
    if options = "Resize"
        ResizeV016SettingsNativeWindow(settings, V016S(512), viewport.Height, !!viewport.Limit)
    else
        settings.Show(options " w" V016S(512) " h" viewport.Height)
    UpdateV016SettingsScrollInfo(settings)
}

; Resize existing HWND without Show/Hide/activation. A report completion can
; arrive while the launcher is minimized or its owned group is hidden.
; Retain the same AHK DPI units and explicitly include the native scrollbar.
ResizeV016SettingsNativeWindow(settings, width, height, scroll)
{
    dpi := A_ScreenDPI, hwnd := settings.Hwnd
    style := DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -16, "UInt")
    exStyle := DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -20, "UInt")
    rect := Buffer(16, 0)
    clientW := Round(width * dpi / 96), clientH := Round(height * dpi / 96)
    if scroll
    {
        bar := 0
        try bar := DllCall("user32\GetSystemMetricsForDpi", "Int", 2, "UInt", dpi, "Int")
        if !bar
            bar := DllCall("GetSystemMetrics", "Int", 2, "Int")
        clientW += bar
    }
    NumPut("Int", clientW, "Int", clientH, rect, 8)
    ; AdjustWindowRectEx excludes native scrollbars; the explicit width
    ; above includes it exactly once, regardless of API version.
    style &= ~0x200000
    adjusted := false
    try adjusted := DllCall("user32\AdjustWindowRectExForDpi", "Ptr", rect,
        "UInt", style, "Int", 0, "UInt", exStyle, "UInt", dpi, "Int")
    if !adjusted
    {
        NumPut("Int", 0, "Int", 0, "Int", clientW, "Int", clientH, rect)
        if !DllCall("AdjustWindowRectEx", "Ptr", rect, "UInt", style,
            "Int", 0, "UInt", exStyle, "Int")
            throw OSError()
    }
    ; NOMOVE | NOZORDER | NOACTIVATE | FRAMECHANGED. Never reveal a dormant GUI.
    if !DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", 0, "Int", 0,
        "Int", NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int"),
        "Int", NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int"), "UInt", 0x0036, "Int")
        throw OSError()
}

HandleV016SettingsScroll(wParam, lParam, msg, hwnd)
{
    global V016SettingsGuiHwnd
    if lParam || hwnd != V016SettingsGuiHwnd || !hwnd
        return
    settings := GuiFromHwnd(hwnd)
    if !IsObject(settings) || !settings.HasOwnProp("V016ScrollLimit") || !settings.V016ScrollLimit
        return
    request := wParam & 0xFFFF
    position := settings.V016ScrollOffset
    step := Max(12, V016S(28))
    if request = 0
        position -= step
    else if request = 1
        position += step
    else if request = 2
        position -= settings.V016ViewportHeight
    else if request = 3
        position += settings.V016ViewportHeight
    else if request = 4
        position := (wParam >> 16) & 0xFFFF
    else if request = 5
    {
        info := Buffer(28, 0)
        NumPut("UInt", info.Size, "UInt", 0x10, info) ; SIF_TRACKPOS
        if !DllCall("GetScrollInfo", "Ptr", hwnd, "Int", 1, "Ptr", info, "Int")
            return 0
        position := NumGet(info, 24, "Int")
    }
    else if request = 6
        position := 0
    else if request = 7
        position := settings.V016ScrollLimit
    else
        return 0
    SetV016SettingsScroll(settings, position)
    return 0
}

HandleV016SettingsHitTest(wParam, lParam, msg, hwnd)
{
    global V016SettingsGuiHwnd
    if !V016SettingsGuiHwnd || hwnd != V016SettingsGuiHwnd || !DllCall("IsWindow", "Ptr", V016SettingsGuiHwnd, "Int")
        return
    settings := GuiFromHwnd(hwnd)
    if IsObject(settings) && settings.HasOwnProp("V016ScrollOffset") && settings.V016ScrollOffset
        return
    pt := Buffer(8, 0)
    NumPut("Int", (lParam & 0xFFFF) << 48 >> 48, pt, 0)
    NumPut("Int", ((lParam >> 16) & 0xFFFF) << 48 >> 48, pt, 4)
    DllCall("ScreenToClient", "Ptr", V016SettingsGuiHwnd, "Ptr", pt)
    localY := NumGet(pt, 4, "Int")
    if localY >= 0 && localY <= V016S(96)
        return 2
}

ApplyV016CharacterLayout(*)
{
    global CharacterPage, V016CharacterLayoutApplied
    global Profiles, MaxCharacters, AddCharacterButton, WipeCharacterButton, DataTransferButton
    if V016CharacterLayoutApplied || !IsObject(CharacterPage)
        return


    ; Seed Add below the current list; RefreshProfiles applies measured reflow.
    MoveStyledButton(AddCharacterButton, 70,
        NormalCharacterAddY(Profiles.Length, Profiles.Length >= MaxCharacters),
        NormalCharacterAddWidth(Profiles.Length), 30)
    MoveStyledButton(DataTransferButton, 70, Profiles.Length ? 540 : 237, 370, 30)
    UpdateCharacterBookImportVisibility()
    MoveStyledButton(WipeCharacterButton, 70, 575, 370, 30)
    V016CharacterLayoutApplied := true
}

global LauncherMorrowindFont := "Georgia"
global LauncherMorrowindFontPath := ""
global LauncherMorrowindFontLoaded := false

InitializeLauncherMorrowindFont()
{
    global LauncherMorrowindFont, LauncherMorrowindFontPath, LauncherMorrowindFontLoaded

    ; Windows controls use the bundled Mystic Cards TrueType face where
    ; available, falling back to Georgia without probing proprietary bitmap assets.
    LauncherMorrowindFont := "Georgia"
    LauncherMorrowindFontPath := ""
    LauncherMorrowindFontLoaded := false

    ; Standard Windows controls cannot use Morrowind's .fnt/.tex bitmap face.
    ; Load the bundled OpenMW-compatible TrueType face for native controls so
    ; the settings page uses one font instead of mixing bitmap, Georgia and Segoe UI.
    nativeFontPath := A_ScriptDir "\\assets\\fonts\\MysticCards.ttf"
    LauncherMorrowindFontPath := nativeFontPath
    if FileExist(nativeFontPath)
    {
        try
        {
            if DllCall("Gdi32.dll\AddFontResourceExW", "Str", nativeFontPath, "UInt", 0x10, "Ptr", 0, "Int") > 0
            {
                LauncherMorrowindFont := "Mystic Cards"
                LauncherMorrowindFontLoaded := true
            }
        }
    }
}

; Shared resolved theme face, including the existing Georgia fallback.
LauncherThemeFont()
{
    global LauncherMorrowindFont
    return LauncherMorrowindFont
}

ReleaseLauncherMorrowindFont()
{
    global LauncherMorrowindFontLoaded, LauncherMorrowindFontPath
    if LauncherMorrowindFontLoaded && LauncherMorrowindFontPath != ""
    {
        try
        {
            if !DllCall("Gdi32.dll\RemoveFontResourceExW", "Str", LauncherMorrowindFontPath, "UInt", 0x10, "Ptr", 0, "Int")
                return false
        }
        catch
            return false
    }
    LauncherMorrowindFontLoaded := false
    return true
}

; Measure the selectors with the installed native font. When the two-column
; form is too narrow, use a full-width label and selector in the same row.
FitV016SettingsSelector(label, combo, choices)
{
    label.GetPos(&x, &y, &width, &height)
    combo.GetPos(, &comboY, &comboWidth)
    labelNeeded := MeasureAccessibleSingleLineText(label, label.Text).Width + V016S(4)
    arrow := Ceil(DllCall("GetSystemMetrics", "Int", 2, "Int") / AccessibleLayoutDpi(combo))
    comboNeeded := 0
    for caption in choices
        comboNeeded := Max(comboNeeded, MeasureAccessibleSingleLineText(combo, caption).Width + arrow + V016S(8))
    if labelNeeded <= width && comboNeeded <= comboWidth
        return
    top := Min(y, comboY), fullWidth := V016S(448)
    height := Max(height, MeasureAccessibleWrappedText(label, label.Text, Max(1, fullWidth - V016S(4))) + Max(2, V016S(4)))
    label.Move(x, top, fullWidth, height)
    combo.Move(x, top + height + Max(2, V016S(4)), fullWidth)
    ; The recommendation is already explained in the help copy. Keep its
    ; selection index and avoid truncation on especially narrow displays.
    if comboNeeded > fullWidth && choices[1] = "Automatic (Recommended)"
    {
        selected := combo.Value
        choices[1] := "Automatic"
        combo.Delete()
        combo.Add(choices)
        combo.Choose(selected)
    }
}

BuildV016MainSettingsRows(settings)
{
    global LauncherRequestedScale, LauncherScaleMode, AccessibilityTextSize, FollowWindowsAccessibility, LauncherMorrowindFont
    global V016ReadabilityState, V016FollowWindowsState
    SetAccessibleTextFont(settings, "s" V016Font(19) " Norm c241408", LauncherMorrowindFont)
    settings.Add("Text", "x" V016S(70) " y" V016S(121) " w" V016S(370) " h" V016S(34) " Center BackgroundTrans", "Launcher Settings")

    SetAccessibleTextFont(settings, "s" V016Font(13) " Norm c241408", LauncherMorrowindFont)
    scaleLabel := settings.Add("Text", "x" V016S(32) " y" V016S(169) " w" V016S(145) " h" V016S(24) " BackgroundTrans +Wrap", "Launcher size")
    ; Native dropdowns cannot display the proprietary bitmap face directly.
    ; Keep their interactive chrome native, but use a neutral system font so
    ; they no longer inherit the old Georgia/MysticCards approximation.
    SetAccessibleTextFont(settings, "s" V016Font(12) " Norm c241408", LauncherMorrowindFont)
    choices := ["Automatic (Recommended)", "50%", "60%", "70%", "80%", "90%", "100%"]
    choice := LauncherScaleMode = "Auto" ? 1 : ScaleChoiceIndex(LauncherRequestedScale) + 1
    scaleList := settings.Add("DropDownList", "x" V016S(184) " y" V016S(164) " w" V016S(296) " Choose" choice, choices)
    FitV016SettingsSelector(scaleLabel, scaleList, choices)
    SetAccessibleTextFont(settings, "s" V016Font(11) " Norm c382314", LauncherMorrowindFont)
    copyExtra := AddV016SettingsCopy(settings, 32, V016S(196), 448, 40,
        "Automatic scaling is recommended. tes3np stays at full size when possible and shrinks only when needed.")

    SetAccessibleTextFont(settings, "s" V016Font(13) " Norm c241408", LauncherMorrowindFont)
    textLabel := settings.Add("Text", "x" V016S(32) " y" (V016S(242) + copyExtra) " w" V016S(145) " h" V016S(24) " BackgroundTrans +Wrap", "Interface text")
    SetAccessibleTextFont(settings, "s" V016Font(12) " Norm c241408", LauncherMorrowindFont)
    textChoices := ["Normal", "Large", "Extra Large"]
    textChoice := AccessibilityTextSize = "Large" ? 2 : AccessibilityTextSize = "Extra Large" ? 3 : 1
    textList := settings.Add("DropDownList", "x" V016S(184) " y" (V016S(237) + copyExtra) " w" V016S(296) " Choose" textChoice, textChoices)
    FitV016SettingsSelector(textLabel, textList, textChoices)
    SetAccessibleTextFont(settings, "s" V016Font(11) " Norm c382314", LauncherMorrowindFont)
    copyExtra += AddV016SettingsCopy(settings, 32, V016S(269) + copyExtra, 448, 30,
        "Choose how big or small the launcher interface is for you.")

    ; Stage game launch preferences alongside the display settings.
    copyExtra += AddV016AutoMaximizeOption(settings, V016S(305) + copyExtra, GameAutoMaximizeEnabled())

    SetAccessibleTextFont(settings, "s" V016Font(13) " Norm c241408", LauncherMorrowindFont)
    readabilityPrefix := V016ReadabilityState ? "☑" : "■"
    readability := settings.Add("Text", "x" V016S(32) " y" (V016S(305) + copyExtra) " w" V016S(448) " h" V016S(32) " +0x100 +Wrap BackgroundTrans", readabilityPrefix "  Enhanced readability")
    readability.OnEvent("Click", ToggleV016ReadabilityControl.Bind(readability))
    settings.ReadabilityControl := readability
    SetAccessibleTextFont(settings, "s" V016Font(11) " Norm c382314", LauncherMorrowindFont)
    copyExtra += AddV016SettingsCopy(settings, 70, V016S(341) + copyExtra, 410, 42,
        "Improves readability by providing stronger contrast and brighter button text.")
    readabilityValue := {Value: V016ReadabilityState}
    followWindowsValue := {Value: FollowWindowsAccessibility ? 1 : 0}
    reduceMotionBox := {Value: settings.SavedReduceMotion}

    settings.SettingsAction := AddStyledButton(settings, V016S(32), V016S(387) + copyExtra, V016S(214), V016S(30), "Preview Changes", ApplyV016LauncherSettings.Bind(settings, scaleList, textList, readabilityValue, reduceMotionBox, followWindowsValue))
    settings.SettingsScaleList := scaleList
    settings.SettingsTextList := textList
    settings.SettingsMotion := reduceMotionBox
    settings.SavedPreferences := ReadV016SettingsDraft(settings)
    scaleList.OnEvent("Change", UpdateV016SettingsAction.Bind(settings))
    textList.OnEvent("Change", UpdateV016SettingsAction.Bind(settings))
    AddStyledButton(settings, V016S(266), V016S(387) + copyExtra, V016S(214), V016S(30), "Reset Default Settings", ResetLauncherSettingsV016.Bind(settings, scaleList, textList, readability, readabilityValue, reduceMotionBox, followWindowsValue))
    AddStyledButton(settings, V016S(32), V016S(435) + copyExtra, V016S(214), V016S(30), "Launcher Data", OpenAppDataSettingsV016.Bind(settings))
    AddStyledButton(settings, V016S(266), V016S(435) + copyExtra, V016S(214), V016S(30), "TES3MP Setup", OpenClientSelectionSettings)
    ; Restore the original full-width Close Settings button exactly as it
    ; appeared before the desktop-shortcut button divided this row.
    AddStyledButton(settings, V016S(32), V016S(483) + copyExtra, V016S(448), V016S(30),
        "Close Settings", CloseLauncherSettingsV016.Bind(settings))

    ; Group the existing native controls in construction order. The only
    ; non-content control is the shared parchment Picture.
    mainRows := []
    for control in settings
        if control != settings.Parchment
            mainRows.Push(control)
    copyExtra += ApplyV016MeasuredRows([[mainRows[1]], [mainRows[2], mainRows[3]],
        [mainRows[4]], [mainRows[5], mainRows[6]], [mainRows[7]],
        [mainRows[8]], [mainRows[9]], [mainRows[10]],
        [mainRows[11], mainRows[12]], [mainRows[13], mainRows[14]], [mainRows[15]]], true)
    UpdateV016SettingsAction(settings)
    return {Rows: mainRows, Extra: V016ParchmentExtraFromFooter(mainRows[15])}
}

; Settings shares the Character Book's native dimmer and owner chain.
CreateLauncherSettingsWindow(owner)
{
    backdrop := CreateGoldPromptBackdrop(owner)
    try
    {
        settings := CreateAccessibleLayoutGui("+Owner" backdrop.Hwnd " -Caption -Border -MinimizeBox -MaximizeBox +ToolWindow", "tes3np — Launcher Settings")
        settings.SettingsBackdrop := backdrop
        return settings
    }
    catch
    {
        backdrop.Destroy()
        throw
    }
}

DestroyLauncherSettingsWindow(settings)
{
    backdrop := settings.SettingsBackdrop
    try
    {
        if LiveInterfaceWindowHwnd(settings)
            settings.Destroy()
    }
    finally
    {
        if LiveInterfaceWindowHwnd(backdrop)
            backdrop.Destroy()
    }
}

OpenLauncherSettingsV016(*)
{
    global LauncherGui, LauncherRequestedScale, LauncherScaleMode, AccessibilityTextSize, FollowWindowsAccessibility, LauncherMorrowindFont, DataFile
    global V016SettingsGuiHwnd, V016SettingsScale, V016ReadabilityState, V016FollowWindowsState

    ; Launcher Settings is a single modal-style window. If it is already open,
    ; bring that instance forward instead of creating duplicates.
    if V016SettingsGuiHwnd && DllCall("IsWindow", "Ptr", V016SettingsGuiHwnd, "Int")
    {
        WinActivate("ahk_id " V016SettingsGuiHwnd)
        return
    }
    V016SettingsGuiHwnd := 0

    ; Match the existing launcher scale, with the monitor as an upper bound.
    V016SettingsScale := GetV016SettingsFitScale()

    settings := 0
    try
    {
        Loop 5
        {
            settings := CreateLauncherSettingsWindow(LauncherGui)
            settings.MarginX := 0, settings.MarginY := 0
            settings.BackColor := "010101"
            settings.MenuButtonScale := V016SettingsScale
            settings.SavedReadability := IniRead(DataFile, "Accessibility", "EnhancedReadability", "0") = "1" ? 1 : 0
            settings.SavedReduceMotion := IniRead(DataFile, "Accessibility", "ReduceMotion", "0") = "1" ? 1 : 0
            V016ReadabilityState := settings.SavedReadability
            V016FollowWindowsState := FollowWindowsAccessibility ? 1 : 0

            settings.Parchment := settings.Add("Picture", "x" V016S(-12) " y" V016S(-20) " w" V016S(544) " h" V016S(650), A_ScriptDir "\\assets\\controls\\scroll-panel.png")
            settings.ParchmentExtra := 0

            layout := BuildV016MainSettingsRows(settings)
            settings.MainParchmentExtra := layout.Extra
            SetV016SettingsParchment(settings, settings.MainParchmentExtra)
            ; Use the measured height, including wrapped text and accessibility
            ; reflow, before showing the parchment on a smaller monitor.
            requiredHeight := (V016S(590) + settings.ParchmentExtra + 4) / V016SettingsScale
            fittedScale := GetV016SettingsFitScale(requiredHeight)
            if A_Index = 5 || fittedScale >= V016SettingsScale - 0.001
                break
            for control in settings
                UnregisterThemedControl(control)
            DestroyLauncherSettingsWindow(settings)
            settings := 0
            V016SettingsScale := fittedScale
        }
    }
    catch
    {
        if IsObject(settings)
            DestroyLauncherSettingsWindow(settings)
        throw
    }

    ; Keep both parchment views in the same GUI. The common backdrop is never
    ; destroyed, and all data controls are created only once per settings window.
    global V016SettingsMainControls, V016SettingsDataControls, V016SettingsDataActive
    V016SettingsMainControls := []
    for control in settings
        V016SettingsMainControls.Push(control)
    V016SettingsDataControls := []
    V016SettingsDataActive := false

    settings.OnEvent("Escape", HandleLauncherSettingsEscapeV016)
    settings.OnEvent("Close", CloseLauncherSettingsV016.Bind(settings))
    V016SettingsGuiHwnd := settings.Hwnd
    ; The transparency key must be applied to the hidden Settings GUI, but
    ; that alone does not prevent DWM from presenting its unpainted native
    ; controls on the first visible frame. Cloak before Show and uncloak only
    ; after the completed parchment and themed controls have been painted.
    backdropStage := false, staged := false
    try
    {
        ResizeGoldPromptBackdrop(settings.SettingsBackdrop, LauncherGui)
        backdropStage := AcquireNativePresentation(settings.SettingsBackdrop)
        staged := SetPageCompositorCloak(settings, true)
        AttachSettingsParchmentPainter(settings)
        if V016S(590) + settings.ParchmentExtra > V016SettingsWorkHeight()
            ShowV016SettingsViewport(settings, "Hide")
        else
            settings.Show("Hide w" V016S(512) " h" (V016S(590) + settings.ParchmentExtra))
        ; Anchor after sizing, while still DWM-cloaked, to the actual current
        ; launcher HWND instead of Windows' stale/default page position.
        PositionOwnedMenuAtParent(settings, LauncherGui)
        ; AHK's WinSetTransColor looks up visible/eligible windows even for
        ; ahk_id; it cannot find our intentionally DWM-cloaked Settings HWND.
        ; Apply the unchanged 010101 key directly to the live native handle.
        if !SetPageColorKey(settings, 0x010101)
            throw Error("Could not prepare Launcher Settings transparency.")
        PresentPreparedWindow(settings, "", settings.SettingsBackdrop)
        DllCall("EnableWindow", "Ptr", LauncherGui.Hwnd, "Int", 0)
        if !staged
            FinishButtonDisplay()
    }
    catch as err
    {
        CloseLauncherSettingsV016(settings)
        throw err
    }
    finally
    {
        ReleaseNativePresentation(settings, staged)
        ReleaseNativePresentation(settings.SettingsBackdrop, backdropStage)
    }
}

HandleLauncherSettingsEscapeV016(settings)
{
    if IsBugReportPageVisible(settings)
        CloseBugReportPage(settings)
    else
        CloseLauncherSettingsV016(settings)
}

CloseLauncherSettingsV016(settings, *)
{
    global LauncherGui, V016SettingsGuiHwnd
    if settings.HasOwnProp("ReportControls")
    {
        if settings.ReportBusy
            return true
        StopBugReportRequest(settings)
    }
    hwnd := 0
    try hwnd := settings.Hwnd
    if hwnd && V016SettingsGuiHwnd = hwnd
        V016SettingsGuiHwnd := 0
    global V016SettingsMainControls, V016SettingsDataControls, V016SettingsDataActive
    V016SettingsDataActive := false
    V016SettingsMainControls := []
    V016SettingsDataControls := []
    ; Hand foreground ownership back to the launcher BEFORE destroying the
    ; owned Settings window. Otherwise Windows can activate whichever third-
    ; party window was behind TES3NP (OBS in the recorded reproduction).
    launcherValid := IsObject(LauncherGui) && DllCall("IsWindow", "Ptr", LauncherGui.Hwnd, "Int")
    if launcherValid
    {
        DllCall("EnableWindow", "Ptr", LauncherGui.Hwnd, "Int", 1)
        try LauncherGui.Show("NA")
        try WinActivate("ahk_id " LauncherGui.Hwnd)
    }
    try DestroyLauncherSettingsWindow(settings)
}

V016CheckLabel(state, label)
{
    return (state ? "☑" : "■") "  " label
}

AddV016AutoMaximizeOption(settings, y, enabled)
{
    SetAccessibleTextFont(settings, "s" V016Font(13) " Norm c241408", LauncherThemeFont())
    caption := V016CheckLabel(enabled, "Auto-maximize game on launch")
    width := V016S(448)
    control := settings.Add("Text", "x" V016S(32) " y" y " w" width " +0x100 +Wrap BackgroundTrans", caption)
    availableWidth := Max(1, width - V016S(4))
    height := Max(V016S(32),
        MeasureAccessibleWrappedText(control, V016CheckLabel(true, "Auto-maximize game on launch"), availableWidth) + V016S(4),
        MeasureAccessibleWrappedText(control, V016CheckLabel(false, "Auto-maximize game on launch"), availableWidth) + V016S(4))
    control.Move(, , , height)
    settings.AutoMaximizeControl := control
    settings.PendingAutoMaximize := !!enabled
    control.OnEvent("Click", ToggleV016AutoMaximizeControl)
    return height + V016S(4)
}

ReadV016SettingsDraft(settings)
{
    global V016ReadabilityState, V016FollowWindowsState
    scale := settings.SettingsScaleList.Value = 1 ? "Auto"
        : Integer(StrReplace(settings.SettingsScaleList.Text, "%"))
    return {Scale: scale, Text: settings.SettingsTextList.Text,
        Readability: !!V016ReadabilityState, ReduceMotion: !!settings.SettingsMotion.Value,
        FollowWindows: !!V016FollowWindowsState, AutoMaximize: !!settings.PendingAutoMaximize}
}

PlanV016SettingsChange(saved, draft)
{
    visual := saved.Scale != draft.Scale || saved.Text != draft.Text
        || saved.Readability != draft.Readability || saved.FollowWindows != draft.FollowWindows
    changed := visual || saved.ReduceMotion != draft.ReduceMotion || saved.AutoMaximize != draft.AutoMaximize
    return {Visual: visual, Changed: changed, Caption: visual ? "Preview Changes" : "Save Changes"}
}

UpdateV016SettingsAction(settings, *)
{
    if !settings.HasOwnProp("SettingsAction")
        return
    plan := PlanV016SettingsChange(settings.SavedPreferences, ReadV016SettingsDraft(settings))
    if settings.SettingsAction.Text != plan.Caption
        SetPaintedLabelText(settings.SettingsAction, plan.Caption)
}

SetV016AutoMaximizeDraft(settings, enabled)
{
    settings.PendingAutoMaximize := !!enabled
    settings.AutoMaximizeControl.Text := V016CheckLabel(enabled, "Auto-maximize game on launch")
    UpdateV016SettingsAction(settings)
}

ToggleV016AutoMaximizeControl(control, *)
{
    SetV016AutoMaximizeDraft(control.Gui, !control.Gui.PendingAutoMaximize)
}

ToggleV016ReadabilityControl(control, *)
{
    global V016ReadabilityState
    V016ReadabilityState := !V016ReadabilityState
    UpdateV016ReadabilityLabel(control, V016ReadabilityState)
    UpdateV016SettingsAction(control.Gui)
}

UpdateV016ReadabilityLabel(control, state)
{
    if !IsObject(control) || !DllCall("IsWindow", "Ptr", control.Hwnd, "Int")
        return
    try control.Text := V016CheckLabel(state, "Enhanced readability")
}

ApplyV016LauncherSettings(settings, scaleList, textList, readabilityValue, reduceMotionBox, followWindowsValue, *)
{
    global V016ReadabilityState, V016FollowWindowsState
    readabilityValue.Value := V016ReadabilityState
    followWindowsValue.Value := V016FollowWindowsState
    PreviewLauncherSettings(settings, scaleList, textList, readabilityValue, reduceMotionBox, followWindowsValue)
}

ResetLauncherSettingsV016(settings, scaleList, textList, readability, readabilityValue, reduceMotionBox, followWindowsValue, *)
{
    global V016ReadabilityState, V016FollowWindowsState
    if MsgBox("Reset launcher settings to their defaults?", "tes3np — Reset Launcher Settings", "YesNo Icon?") != "Yes"
        return
    ; Reset is still a reversible preview: the No path restores both saved
    ; values and every displayed selector/checkbox from the prior state.
    scaleList.Choose(1), textList.Choose(1)
    V016ReadabilityState := 0, V016FollowWindowsState := 1
    readability.Text := V016CheckLabel(0, "Enhanced readability")
    readabilityValue.Value := 0, reduceMotionBox.Value := 0, followWindowsValue.Value := 1
    SetV016AutoMaximizeDraft(settings, true)
    PreviewLauncherSettings(settings, scaleList, textList, readabilityValue, reduceMotionBox, followWindowsValue, true)
}

; The production builder is also used by the disposable layout smoke test.
; Keep the shared parchment and all actions unchanged; tighten only this page.
BuildV016LauncherDataRows(settings)
{
    global LauncherMorrowindFont, ButtonFaces
    before := Map()
    for control in settings
        before[control.Hwnd] := true
    SetAccessibleTextFont(settings, "s" V016Font(17) " Norm c241408", LauncherMorrowindFont)
    settings.Add("Text", "x" V016S(32) " y" V016S(110) " w" V016S(448) " h" V016S(32) " Center BackgroundTrans", "Launcher Data")
    ; Measure the complete owner-approved warning, including its second paragraph.
    SetAccessibleTextFont(settings, "s" V016Font(12) " Norm c382314", LauncherMorrowindFont)
    description := "The launcher stores most of its important data, including your saved characters, personal settings, extension data, and game logs, within %AppData%\TES3NP. Before modifying or deleting these files, use 'Export Launcher Data' to create a backup and store it somewhere safe."
        . Chr(10) Chr(10) "Your backup contains sensitive personal and character information. Do not share it or upload it anywhere that could compromise your data."
    copyHeight := AddV016SettingsCopy(settings, 32, V016S(150), 448, 0, description)
    AddStyledButton(settings, V016S(32), V016S(162) + copyHeight, V016S(448), V016S(30), "Open Launcher AppData Folder", OpenLauncherDataFolder)
    AddStyledButton(settings, V016S(32), V016S(203) + copyHeight, V016S(448), V016S(30), "Reset Launcher AppData", ShowResetAppDataActions)
    exportButton := AddStyledButton(settings, V016S(32), V016S(244) + copyHeight, V016S(214), V016S(30), "Export Launcher Data", PortableLauncherDataAction.Bind("export", settings))
    importButton := AddStyledButton(settings, V016S(266), V016S(244) + copyHeight, V016S(214), V016S(30), "Import Launcher Data", PortableLauncherDataAction.Bind("import", settings))
    ButtonFaces[exportButton.Hwnd].DeferredAction := true
    ButtonFaces[importButton.Hwnd].DeferredAction := true
    SetAccessibleTextFont(settings, "s" V016Font(13) " Norm c241408", LauncherMorrowindFont)
    settings.Add("Text", "x" V016S(32) " y" (V016S(286) + copyHeight) " w" V016S(448) " h" V016S(24) " BackgroundTrans", "Diagnostic Logs")
    AddStyledButton(settings, V016S(32), V016S(320) + copyHeight, V016S(448), V016S(30), "Copy All Diagnostic Logs", CopySelectedDiagnosticLogs.Bind("All"))
    AddStyledButton(settings, V016S(32), V016S(361) + copyHeight, V016S(448), V016S(30), "Copy Launcher Logs", CopySelectedDiagnosticLogs.Bind("Launcher"))
    AddStyledButton(settings, V016S(32), V016S(402) + copyHeight, V016S(214), V016S(30), "Copy Expansion Pack Logs", CopySelectedDiagnosticLogs.Bind("Expansion"))
    AddStyledButton(settings, V016S(266), V016S(402) + copyHeight, V016S(214), V016S(30), "Copy Rendering Logs", CopySelectedDiagnosticLogs.Bind("Rendering"))
    AddStyledButton(settings, V016S(32), V016S(452) + copyHeight, V016S(448), V016S(30), "Go Back", CloseLauncherDataV016.Bind(settings))
    settings.ReportPageButton := AddStyledButton(settings, V016S(32), V016S(502) + copyHeight, V016S(150), V016S(30),
        "Report A Bug", OpenBugReportPage.Bind(settings))
    rows := []
    for control in settings
        if !before.Has(control.Hwnd)
            rows.Push(control)
    ApplyV016MeasuredRows([[rows[1]], [rows[2]], [rows[3]], [rows[4]],
        [rows[5], rows[6]], [rows[7]], [rows[8]], [rows[9]], [rows[10], rows[11]], [rows[12]], [rows[13]]])
    return {Rows: rows, Extra: V016ParchmentExtraFromFooter(rows[13])}
}

OpenAppDataSettingsV016(settings, *)
{
    global V016SettingsMainControls, V016SettingsDataControls, V016SettingsDataActive
    global LauncherMorrowindFont
    if !IsObject(settings) || !DllCall("IsWindow", "Ptr", settings.Hwnd)
        return
    if V016SettingsDataActive
        return
    ; Both first and cached visits can resize and recenter the parchment.
    BeginInterfaceUpdate(settings, "Opening Launcher Data...", false, 0, false, true)
    try
    {
    SetV016SettingsScroll(settings)
    ; Create the second view once. A return visit simply toggles visibility.
    if V016SettingsDataControls.Length = 0
    {
        layout := BuildV016LauncherDataRows(settings)
        V016SettingsDataControls := layout.Rows
        AttachSettingsParchmentPainter(settings)
        settings.DataParchmentExtra := layout.Extra
    }
    ; Hide only the main view; keep the shared parchment picture visible.
    V016SettingsDataActive := true
    for index, control in V016SettingsMainControls
        if index > 1
            SetBookControlVisible(control, false)
    for control in V016SettingsDataControls
        SetBookControlVisible(control, true)
    ResizeV016SettingsView(settings, settings.DataParchmentExtra)
    ; EndInterfaceUpdate performs the single final redraw under the frame cover.
    }
    finally EndInterfaceUpdate()
}

CloseLauncherDataV016(settings, *)
{
    global V016SettingsMainControls, V016SettingsDataControls, V016SettingsDataActive
    if !V016SettingsDataActive || !DllCall("IsWindow", "Ptr", settings.Hwnd)
        return
    BeginInterfaceUpdate(settings, "Returning to Launcher Settings...", false, 0, false, true)
    try
    {
    SetV016SettingsScroll(settings)
    for control in V016SettingsDataControls
        SetBookControlVisible(control, false)
    for index, control in V016SettingsMainControls
        if index > 1
            SetBookControlVisible(control, true)
    V016SettingsDataActive := false
    ResizeV016SettingsView(settings, settings.MainParchmentExtra)
    ; EndInterfaceUpdate performs the single final redraw under the frame cover.
    }
    finally EndInterfaceUpdate()
}

; Use the same bounded, identity-checked reader as Report A Bug.
ReadClipboardDiagnostic(filename)
{
    global AppDataDirectory
    if !HasClipboardDiagnosticName(filename)
        throw Error("Unknown diagnostic log.")
    snapshot := DiagnosticSnapshot(AppDataDirectory "\" filename, 2 * 1024 * 1024, true)
    return snapshot.Absent ? "" : SanitizeDiagnosticText(snapshot.Text)
}

HasClipboardDiagnosticName(filename)
{
    for name in GetDiagnosticLogNames()
        if name = filename
            return true
    return false
}

FilterClipboardDiagnostic(text, category)
{
    result := ""
    for line in StrSplit(text, "`n", "`r")
        if RegExMatch(line, "i)^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} \| " category " \|")
            result .= line "`r`n"
    return result
}

BuildClipboardDiagnostic(kind)
{
    files := kind = "All" ? GetDiagnosticLogNames()
        : kind = "Launcher" ? ["launcher.log", "chat-host.log"]
        : kind = "Expansion" ? ["patch-all.log", "patch-errors.log", "launcher.log"]
        : kind = "Rendering" ? ["render-errors.log", "launcher.log"] : []
    report := "", found := false
    for filename in files
    {
        label := filename
        try
        {
            content := ReadClipboardDiagnostic(filename)
            if filename = "launcher.log" && (kind = "Expansion" || kind = "Rendering")
            {
                category := kind = "Expansion" ? "EXPANSION" : "UI"
                label .= " (" category " events)"
                content := FilterClipboardDiagnostic(content, category)
            }
            if Trim(content) = ""
                content := "(No entries available)"
            else
            {
                found := true
                if filename = "launcher.log" && (kind = "All" || kind = "Launcher")
                {
                    recentExit := ""
                    for line in StrSplit(content, "`n", "`r")
                        if InStr(line, "GAME | EXIT |")
                            recentExit := line
                    if recentExit != ""
                        content := "===== MOST RECENT TES3MP EXIT =====`r`n" recentExit
                            . "`r`n`r`n===== WINDOWS TES3MP CRASH DETAILS =====`r`n" SanitizeDiagnosticText(FindTes3mpWindowsCrash(recentExit))
                            . "`r`n`r`n===== RETAINED LAUNCHER LOG =====`r`n" content
                }
            }
        }
        catch
            content := "(Diagnostic unavailable or changed while reading.)"
        report .= "===== " label " =====`r`n" content "`r`n`r`n"
    }
    return {Found: found, Text: SanitizeDiagnosticText(report)}
}

CopySelectedDiagnosticLogs(kind, *)
{
    report := BuildClipboardDiagnostic(kind)
    if !report.Found
    {
        MsgBox("No readable diagnostic log entries are available yet.", "tes3np — Diagnostics")
        return
    }
    A_Clipboard := SanitizeDiagnosticText(report.Text)
    MsgBox("Diagnostic logs copied to your clipboard. Review before sharing.", "tes3np — Diagnostics")
}

FindTes3mpWindowsCrash(exitLine)
{
    ; Windows writes Event ID 1000 asynchronously. This query is performed
    ; only on Copy Launcher Logs, not on the UI watchdog's timing-critical path.
    if StrLen(exitLine) < 19
        return "Crash event unavailable: missing exit timestamp."
    timestamp := SubStr(exitLine, 1, 19)
    query := A_Temp "\tes3np-crash-query-" ProcessExist() "-" A_TickCount
    scriptPath := query ".ps1"
    resultPath := query ".txt"
    script := "
    (
param([string]$Stamp, [string]$OutputFile)
try {
    $target = [datetime]::ParseExact($Stamp, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
    $events = Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000; StartTime=$target.AddMinutes(-1); EndTime=$target.AddMinutes(2)} -ErrorAction Stop
    $match = $events | Where-Object { $_.Message -match '(?i)(^|[^a-z0-9_-])tes3mp[.]exe([^a-z0-9_-]|$)' } | Sort-Object TimeCreated -Descending | Select-Object -First 1
    if ($match) {
        $lines = @('Windows Application Error (Event ID 1000)', 'Recorded: ' + $match.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss'), 'Source: ' + $match.ProviderName, 'TES3MP crash event detected.')
        [IO.File]::WriteAllText($OutputFile, ($lines -join [Environment]::NewLine), [Text.Encoding]::UTF8)
    } else {
        [IO.File]::WriteAllText($OutputFile, 'No matching Windows Application Error (Event ID 1000) was found for this TES3MP exit. A normal exit or an exception handled by the process may not create one.', [Text.Encoding]::UTF8)
    }
} catch {
    [IO.File]::WriteAllText($OutputFile, 'Windows crash details unavailable (Windows event query failed).', [Text.Encoding]::UTF8)
}
    )"
    try
    {
        FileAppend(script, scriptPath, "UTF-8")
        ; No shell interpolation: quote the time and paths as separate arguments.
        command := '"' A_WinDir '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' scriptPath '" "' timestamp '" "' resultPath '"'
        RunWait(command, , "Hide")
        if FileExist(resultPath)
            return Trim(FileRead(resultPath, "UTF-8"))
        return "Windows crash diagnostics could not be retrieved."
    }
    catch Error as err
        return "Windows crash diagnostics unavailable (" Type(err) ")."
    finally
    {
        try FileDelete(scriptPath)
        try FileDelete(resultPath)
    }
}

ShowResetAppDataActions(*)
{
    global AppDataDirectory, LauncherDataResetting, DataFile, LauncherResetSettingsLease
    global V016SettingsGuiHwnd, LauncherGui, InterfaceFrameCover
    choice := MsgBox("Yes: Open the AppData folder`nNo: Reset AppData`nCancel: Return", "tes3np — Reset AppData", "YesNoCancel Icon?")
    if choice = "Yes"
        return OpenLauncherDataFolder()
    if choice != "No" || !CanResetLauncherAppData()
        return
    warning := "This will delete all information inside tes3np AppData, including your saved characters and launcher settings.`n`nYou should use Export Launcher Data before doing this.`n`nTES3NP will restart automatically after a successful reset.`n`nAre you sure you want to continue?"
    if MsgBox(warning, "tes3np — Reset AppData", "YesNo Icon!") != "Yes"
        return
    if MsgBox("This cannot be undone. Permanently reset tes3np AppData and restart now?", "tes3np — Final Confirmation", "YesNo Icon!") != "Yes"
        return
    if !CanResetLauncherAppData()
        return
    previousCritical := Critical("On")
    errorMessage := "", deleteStarted := false, presentationStarted := false, completed := false
    loadingStarted := false, resetFeedback := 0
    try
    {
        if !CanResetLauncherAppData(false)
            throw Error("A launcher operation is still active.")
        LauncherResetSettingsLease := TryLauncherSettingsLease(DataFile)
        if !LauncherResetSettingsLease
            throw Error("Launcher settings are busy.")
        ; Block new writer admission before stopping the existing owners.
        ; Hold both the session and settings leases until process exit.
        LauncherDataResetting := true
        owner := V016SettingsGuiHwnd ? GuiFromHwnd(V016SettingsGuiHwnd) : LauncherGui
        loadingStarted := true
        BeginInterfaceUpdate(owner, "Preparing to reset launcher data...", true, 5)
        if !IsObject(InterfaceFrameCover) || !IsObject(InterfaceFrameCover.Panel)
            throw Error("The reset loading presentation is unavailable.")
        StopGameRecovery()
        SetInterfaceLoadingText("Closing launcher services...")
        if !DisposeLauncherMapPanel() || !StopEmbeddedInGameChat(true)
            throw Error("Game Chat or Server Map has not confirmed its exit.")
        if !WaitLauncherProfileWritersStopped(AppDataDirectory)
            throw Error("A Chat Host or browser profile writer is still running or cannot be inspected.")
        if !CanResetLauncherAppData(false)
            throw Error("A launcher operation is still active.")
        if !LauncherResetTreePlain(AppDataDirectory)
            throw Error("The launcher data path or its contents cannot be safely verified.")
        if !LauncherProfileWritersStopped(AppDataDirectory) || !CanResetLauncherAppData(false)
            throw Error("A launcher writer appeared during reset verification.")
        SetInterfaceLoadingText("Resetting AppData...")
        resetFeedback := CreateResetLoadingHandoff()
        presentationStarted := true
        Thread("NoTimers", true)
        DisposeLauncherResetPresentation(resetFeedback.Window.Hwnd)
        ; Resource readers have now been released. Repeat the existing
        ; guards, then probe delete-sharing before removing any data.
        if !LauncherResetTreePlain(AppDataDirectory)
            || !LauncherProfileWritersStopped(AppDataDirectory) || !CanResetLauncherAppData(false)
            throw Error("Launcher data changed during shutdown verification.")
        if DirExist(AppDataDirectory) && !LauncherResetTreeDeletable(AppDataDirectory)
            throw Error("A launcher data file or folder is still in use or cannot be deleted.")
        if !LauncherResetTreePlain(AppDataDirectory)
            || !LauncherProfileWritersStopped(AppDataDirectory) || !CanResetLauncherAppData(false)
            throw Error("Launcher data changed during final deletion verification.")
        if DirExist(AppDataDirectory)
        {
            deleteStarted := true
            DirDelete(AppDataDirectory, true)
        }
        remaining := DllCall("GetFileAttributesW", "Str", AppDataDirectory, "UInt")
        failure := A_LastError
        if remaining != 0xFFFFFFFF || (failure != 2 && failure != 3)
            throw Error("The launcher data directory is not confirmed absent.")
        completed := true
    }
    catch as err
    {
        errorMessage := err.Message
    }
    ; No ordinary writer cleanup or new timer work after deletion. The
    ; replacement must wait until this process and its leases have exited.
    if completed
    {
        try
        {
            ShowResetReloadFeedback(resetFeedback)
            StartLauncherResetRestart(AppDataDirectory)
            ; The last real phase must be visible before the original window exits.
            Sleep(350)
        }
        catch
        {
            DestroyResetLoadingHandoff(resetFeedback)
            MsgBox("AppData was reset, but TES3NP could not prepare the automatic restart. Please reopen TES3NP manually.",
                "tes3np — Reset AppData", "Icon!")
        }
        DestroyResetLoadingHandoff(resetFeedback)
        ExitApp()
    }
    DestroyResetLoadingHandoff(resetFeedback)
    if deleteStarted
    {
        MsgBox("AppData reset could not complete: " errorMessage
            "`n`nSome launcher data may already have been removed. TES3NP will close.",
            "tes3np — Reset AppData", "Icon!")
        ExitApp()
    }
    if presentationStarted
    {
        ; The launcher may already have destroyed its native UI. Never
        ; resume normal work or release the leases before process exit.
        MsgBox(errorMessage "`n`nNo launcher data was deleted. TES3NP will close.",
            "tes3np — Reset AppData", "Icon!")
        ExitApp()
    }
    LauncherDataResetting := false
    if LauncherResetSettingsLease
    {
        DllCall("CloseHandle", "Ptr", LauncherResetSettingsLease)
        LauncherResetSettingsLease := 0
    }
    if loadingStarted
        EndInterfaceUpdate()
    Critical(previousCritical)
    MsgBox(errorMessage "`n`nNo launcher data was deleted. Restart TES3NP before retrying.",
        "tes3np — Reset AppData", "Icon!")
}

; A DELETE-access probe is not a transaction or exclusion lock. It detects
; already-open files that deny deletion before recursive removal starts.
; The production caller separately validates the exact canonical tree.
LauncherResetTreeDeletable(path, depth := 0)
{
    attributes := ResourceAttributes(path)
    if depth > 32 || attributes = 0xFFFFFFFF || (attributes & 0x400)
        return false
    if !(attributes & 0x10) && (attributes & 1)
        return false
    handle := DllCall("CreateFileW", "Str", path, "UInt", 0x10000, "UInt", 7,
        "Ptr", 0, "UInt", 3, "UInt", 0x02200000, "Ptr", 0, "Ptr")
    if handle = -1 || !handle
        return false
    DllCall("CloseHandle", "Ptr", handle)
    if attributes & 0x10
        Loop Files path "\*", "FD"
            if !LauncherResetTreeDeletable(A_LoopFileFullPath, depth + 1)
                return false
    return true
}

; Only proceed on the expected ordinary user-owned root. The lexical check
; and ancestry walk do not claim protection against uncooperative writers.
LauncherResetCanonicalDirectory(path)
{
    if !ResourcePlainDirectory(path)
        return false
    ; Resolve the ordinary folder through its handle, rejecting abbreviated
    ; aliases and alternate volume paths without restricting Unicode names.
    handle := DllCall("CreateFileW", "Str", path, "UInt", 0, "UInt", 7, "Ptr", 0,
        "UInt", 3, "UInt", 0x02200000, "Ptr", 0, "Ptr")
    if handle = -1 || !handle
        return false
    try
    {
        pathBuffer := Buffer(65536, 0)
        count := DllCall("GetFinalPathNameByHandleW", "Ptr", handle, "Ptr", pathBuffer.Ptr,
            "UInt", 32768, "UInt", 0, "UInt")
        return count && count < 32768
            && StrLower(StrGet(pathBuffer, count, "UTF-16")) = StrLower("\\?\" path)
    }
    finally DllCall("CloseHandle", "Ptr", handle)
}

LauncherResetTreePlain(root)
{
    try
    {
        if StrLower(GetFullPath(root)) != StrLower(GetFullPath(A_AppData "\tes3np"))
            return false
        if !ResourcePlainDirectory(A_AppData)
            return false
        attributes := DllCall("GetFileAttributesW", "Str", root, "UInt")
        failure := A_LastError
        if attributes = 0xFFFFFFFF
            return failure = 2 || failure = 3
        if !LauncherResetCanonicalDirectory(root)
            return false
        ExtensionCheckRemovalTree(root)
        return true
    }
    catch
        return false
}

; Parse Windows argument quoting, not a substring match against a profile
; name. An absent/unreadable profile argument is unknown, not clearance.
LauncherBrowserProfileOutsideRoot(command, root)
{
    if command = ""
        return false
    argc := 0
    argv := DllCall("Shell32\CommandLineToArgvW", "Str", command, "Int*", &argc, "Ptr")
    if !argv
        return false
    try
    {
        profile := "", found := false
        index := 1
        while index < argc
        {
            arg := StrGet(NumGet(argv, index * A_PtrSize, "Ptr"), "UTF-16")
            if arg = "--user-data-dir" || InStr(arg, "--user-data-dir=") = 1
            {
                if found
                    return false
                found := true
                if arg = "--user-data-dir"
                {
                    index += 1
                    if index >= argc
                        return false
                    profile := StrGet(NumGet(argv, index * A_PtrSize, "Ptr"), "UTF-16")
                }
                else
                    profile := SubStr(arg, StrLen("--user-data-dir=") + 1)
            }
            index += 1
        }
        rootKey := ExtensionPathKey(root), profileKey := ExtensionPathKey(profile)
        return found && rootKey != "" && profileKey != ""
            && LauncherResetCanonicalDirectory(profile)
            && !ExtensionPathsOverlap(rootKey, profileKey)
    }
    finally DllCall("LocalFree", "Ptr", argv, "Ptr")
}

LauncherProfileWritersStopped(root)
{
    try
    {
        processes := ComObjGet("winmgmts:\\.\root\cimv2").ExecQuery(
            "SELECT Name, CommandLine FROM Win32_Process WHERE Name='tes3np.ChatHost.exe' OR Name='msedgewebview2.exe'")
        for process in processes
        {
            ; All Chat Host modes, including an independently running
            ; reaction picker, share or can access this AppData root.
            if process.Name = "tes3np.ChatHost.exe"
                return false
            if process.Name != "msedgewebview2.exe"
                return false
            if !LauncherBrowserProfileOutsideRoot(process.CommandLine, root)
                return false
        }
        return true
    }
    catch
        return false
}

WaitLauncherProfileWritersStopped(root)
{
    ; Never terminate a WebView2 process or a host from another instance.
    ; Bounded wait lets profile descendants exit after their owner closes.
    deadline := A_TickCount + 5000
    loop
    {
        if LauncherProfileWritersStopped(root)
            return true
        if A_TickCount >= deadline
            return false
        Sleep(200)
    }
}

CanResetLauncherAppData(showMessage := true)
{
    if !CTLauncherIdleForData()
    {
        if showMessage
            MsgBox("Stop the Character Trainer before resetting launcher data.", "tes3np — Reset AppData", "Icon!")
        return false
    }
    global ExpansionRecoveryPending, MacroImport, OfficialExtensionCatalog, GameSessionJournalLease
    global ExpansionAutoDownloadActive, ExpansionAutoInstallLocked, ExpansionAutoImportStarting
    global TrackedLauncherWorkers, UpdateBusy, ClientCacheBusy
    if !GameSessionJournalLease
        message := "Another launcher may own session data. Close other launcher instances and restart TES3NP before resetting."
    else if PatchInProgress() || ExpansionAutoDownloadActive || ExpansionAutoInstallLocked || ExpansionAutoImportStarting
        message := "Finish the current Expansion Pack operation before resetting launcher data."
    else if ExpansionRecoveryPending
        message := "An interrupted Expansion Pack import still needs its backups. Close any TES3MP/OpenMW clients and restart TES3NP to retry recovery before resetting launcher data."
    else if IsObject(MacroImport) || IsObject(OfficialExtensionCatalog.Job)
        message := "Finish the current extension operation before resetting launcher data."
    else if OfficialExtensionCatalog.RecoveryPending
        message := "An interrupted extension update still needs its backup. Restart TES3NP to retry recovery before resetting launcher data."
    else if TrackedLauncherWorkers.Count || UpdateBusy || ClientCacheBusy
        message := "Wait for launcher background operations to finish before resetting launcher data."
    else if !LauncherResetExtensionWritersStopped()
        message := "Stop running extensions and resolve pending extension data recovery before resetting launcher data."
    else
        return true
    if showMessage
        MsgBox(message, "tes3np — Reset AppData", "Icon!")
    return false
}

LauncherResetExtensionWritersStopped()
{
    global MacroItems, MacroSessionLinks, MacroRoot, DetachedMacroProcesses
    if DetachedMacroProcesses.Count || ExtensionWriterRecordsPending()
        return false
    for item in MacroItems
        if (item.HasOwnProp("Launching") && item.Launching)
            || MacroProcessMayBeLive(item)
            return false
    for _, link in MacroSessionLinks
        if GameProcessWaitState(link.Handle) != "exited"
            return false
    if !FileExist(MacroRoot)
        return true
    if !ResourcePlainDirectory(MacroRoot)
        return false
    Loop Files MacroRoot "\*", "D"
    {
        if InStr(A_LoopFileAttrib, "L")
            return false
        if ExtensionDataImportPending(A_LoopFileFullPath)
            return false
    }
    return true
}

OpenClientSelectionSettings(*)
{
    global LauncherGui, DataFile, V016SettingsGuiHwnd
    mode := IniRead(DataFile, "Launch", "ClientMode", "Bundled")
    saved := FileExist(GetCustomOverrideFolder() "\tes3mp.exe") ? true : false
    ; The Settings page owns this borderless native card, not the disabled
    ; launcher. A compact card is sized from its actual visible actions.
    ownerHwnd := V016SettingsGuiHwnd && DllCall("IsWindow", "Ptr", V016SettingsGuiHwnd) ? V016SettingsGuiHwnd : LauncherGui.Hwnd
    initialHeight := saved ? 460 : 412
    menu := CreateGoldNativePrompt(ownerHwnd, "tes3np — TES3MP Setup", 680, initialHeight)
    SetAccessibleTextFont(menu, "s17 Bold cC5A45C", LauncherThemeFont())
    heading := menu.Add("Text", "x30 y25 w620 BackgroundTrans +Wrap", "TES3MP Setup")
    heading.GetPos(, , , &headingHeight)
    activeY := Max(78, 25 + headingHeight + 8)
    display := mode = "Bundled" ? "Using the included TES3MP setup" : "Using your custom TES3MP setup"
    SetAccessibleTextFont(menu, "s11 Bold cE7BE70", LauncherThemeFont())
    activeLabel := menu.Add("Text", "x30 y" activeY " w620 BackgroundTrans +Wrap", display)
    activeLabel.GetPos(, , , &activeHeight)
    detailsY := Max(115, activeY + activeHeight + 8)
    SetAccessibleTextFont(menu, "s10 Norm cEDE1C9", LauncherThemeFont())
    details := menu.Add("Text", "x30 y" detailsY " w620 BackgroundTrans +Wrap",
        "Choose which copy of TES3MP opens when you launch the game. "
        . "TES3NP comes with a setup that's ready to play.")
    textOffset := FitGameClientPromptCopyV016(menu, details, detailsY, 190)
    customize := AddStyledButton(menu, 30, 190 + textOffset, 620, 40, "Choose a Custom EXE", (*) => ConfigureCustomClientV016(menu))
    reactivate := AddStyledButton(menu, 30, 238 + textOffset, 620, 40, "Use Custom Setup", (*) => ActivateSavedCustomClientV016(menu))
    reactivate.Visible := saved
    reactivate.Enabled := saved
    restoreY := (saved ? 286 : 238) + textOffset
    restore := AddStyledButton(menu, 30, restoreY, 620, 40, "Use Included TES3MP", (*) => RestoreBundledClientV016(menu))
    SetAccessibleTextFont(menu, "s10 Norm cEDE1C9", LauncherThemeFont())
    statusY := (saved ? 339 : 291) + textOffset
    statusLabel := menu.Add("Text", "x30 y" statusY " w620 h48 BackgroundTrans +Wrap", "")
    closeY := (saved ? 399 : 351) + textOffset
    close := AddStyledButton(menu, 231, closeY, 218, 38, "Close", CloseGameClientSettingsV016.Bind(menu))
    menu.ClientFeedback := {Active: activeLabel, Status: statusLabel, Reactivate: reactivate,
        Restore: restore, Close: close, SavedVisible: saved, TextOffset: textOffset}
    menu.OnEvent("Escape", CloseGameClientSettingsV016.Bind(menu))
    menu.OnEvent("Close", CloseGameClientSettingsV016.Bind(menu))
    ShowGoldNativePrompt(menu)
}

FitGameClientPromptCopyV016(panel, details, detailsY, buttonY)
{
    details.GetPos(, , , &textHeight)
    ; Allow an extra line because scaled fonts and control widths round separately.
    paddedHeight := textHeight + Ceil(24 * A_ScreenDPI / 96)
    details.Move(, , , paddedHeight)
    offset := Max(0, detailsY + paddedHeight + 12 - buttonY)
    if offset
    {
        panel.NativePromptHeight += offset
        panel.NativePromptBackground.Move(, , , panel.NativePromptHeight - 4)
    }
    return offset
}

; Reflow the card when a new saved client makes its extra action available.
RefreshGameClientSettingsLayoutV016(menu)
{
    if !IsObject(menu) || !DllCall("IsWindow", "Ptr", menu.Hwnd)
        return
    saved := FileExist(GetCustomOverrideFolder() "\tes3mp.exe") ? true : false
    state := menu.ClientFeedback
    state.Reactivate.Enabled := saved
    state.Reactivate.Visible := saved
    if state.SavedVisible = saved
        return
    scale := menu.HasOwnProp("OwnedContentScale") ? menu.OwnedContentScale : 1.0
    state.SavedVisible := saved
    offset := state.TextOffset
    moveY := (saved ? 286 : 238) + offset
    MoveStyledButton(state.Restore, Round(30 * scale), Round(moveY * scale),
        Round(620 * scale), Round(40 * scale))
    state.Status.Move(Round(30 * scale), Round(((saved ? 339 : 291) + offset) * scale),
        Round(620 * scale), Round(48 * scale))
    MoveStyledButton(state.Close, Round(231 * scale), Round(((saved ? 399 : 351) + offset) * scale),
        Round(218 * scale), Round(38 * scale))
    menu.NativePromptHeight := (saved ? 460 : 412) + offset
    menu.NativePromptBackground.Move(Round(2 * scale), Round(2 * scale),
        Round(676 * scale), Round((menu.NativePromptHeight - 4) * scale))
    ShowCenteredGoldPrompt(menu, menu.NativePromptBackdrop,
        Round(680 * scale), Round(menu.NativePromptHeight * scale))
    DllCall("RedrawWindow", "Ptr", menu.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0185)
}

RestoreBundledClientV016(menu, *)
{
    global DataFile
    InvalidateGameLaunchApproval()
    WriteLauncherSetting("Bundled", "Launch", "ClientMode")
    LogLauncherEvent("GAME | Original bundled runtime restored as active client.")
    UpdateGameClientFeedbackV016(menu, "Using the included TES3MP setup", "The included setup is ready to play.")
}

ActivateSavedCustomClientV016(menu, *)
{
    global DataFile
    if !FileExist(GetCustomOverrideFolder() "\tes3mp.exe")
        return
    InvalidateGameLaunchApproval()
    WriteLauncherSetting("CustomOverrides", "Launch", "ClientMode")
    LogLauncherEvent("GAME | Saved custom runtime overrides reactivated.")
    UpdateGameClientFeedbackV016(menu, "Using your custom TES3MP setup", "Your custom setup is ready to play.")
}

ConfigureCustomClientV016(menu, *)
{
    menu.Opt("+OwnDialogs")
    source := FileSelect(1, , "Choose your custom tes3mp.exe", "Executable (*.exe)")
    if source = ""
        return
    SplitPath(source, &name)
    if StrLower(name) != "tes3mp.exe" || !FileExist(source)
    {
        MsgBox("Select a file named tes3mp.exe.", "TES3MP Setup", "Icon!")
        return
    }
    ; Preserve the dependency workflow inside the same borderless,
    ; changelog-style native card system as its parent TES3MP Setup.
    options := CreateGoldNativePrompt(menu, "Set Up Your Custom EXE", 640, 382)
    SetAccessibleTextFont(options, "s15 Bold cC5A45C", LauncherThemeFont())
    heading := options.Add("Text", "x30 y22 w580 BackgroundTrans +Wrap", "Set Up Your Custom EXE")
    heading.GetPos(, , , &headingHeight)
    detailsY := Max(72, 22 + headingHeight + 8)
    SetAccessibleTextFont(options, "s10 Norm cEDE1C9", LauncherThemeFont())
    details := options.Add("Text", "x30 y" detailsY " w580 BackgroundTrans +Wrap",
        "TES3NP will use the tes3mp.exe you selected. If it came with its own DLLs or other files, "
        . "choose the folder that contains them. If you're only swapping the EXE, use the files that come with TES3NP.")
    textOffset := FitGameClientPromptCopyV016(options, details, detailsY, 198)
    add := AddStyledButton(options, 30, 198 + textOffset, 580, 38, "Choose Folder With Extra Files",
        (*) => ChooseCustomDependencyFolderV016(menu, options, source))
    skip := AddStyledButton(options, 30, 246 + textOffset, 580, 38, "Use My Custom Exe",
        (*) => SaveCustomClientV016(menu, options, source, ""))
    cancel := AddStyledButton(options, 188, 317 + textOffset, 264, 38, "Cancel",
        (*) => CloseGoldNativePrompt(options))
    options.OnEvent("Escape", (*) => CloseGoldNativePrompt(options))
    options.OnEvent("Close", (*) => CloseGoldNativePrompt(options))
    ShowGoldNativePrompt(options)
}

ChooseCustomDependencyFolderV016(menu, options, source, *)
{
    ; Use the modern Explorer-style picker, but select a folder rather than a file.
    options.Opt("+OwnDialogs")
    folder := FileSelect("D", , "Choose the folder with your custom EXE's extra files")
    if folder != ""
        SaveCustomClientV016(menu, options, source, folder)
}

SaveCustomClientV016(menu, options, source, folder, *)
{
    global DataFile, AppDataDirectory
    InvalidateGameLaunchApproval()
    if !PrepareMarkerlessClientRuntime() || !InstallCustomClientOverrides(source, folder)
        return
    DirCreate(AppDataDirectory)
    WriteLauncherSetting("CustomOverrides", "Launch", "ClientMode")
    LogLauncherEvent("GAME | Custom client configured | Additional dependencies: " (folder = "" ? "none" : "selected") ".")
    CloseGoldNativePrompt(options)
    UpdateGameClientFeedbackV016(menu, "Using your custom TES3MP setup", folder = ""
        ? "Custom EXE saved with included files."
        : "Custom EXE and extra files saved.")
}

UpdateGameClientFeedbackV016(menu, active, message)
{
    if !IsObject(menu) || !DllCall("IsWindow", "Ptr", menu.Hwnd)
        return
    menu.ClientFeedback.Active.Text := active
    menu.ClientFeedback.Status.Text := message
    RefreshGameClientSettingsLayoutV016(menu)
    menu.Show()
    WinActivate("ahk_id " menu.Hwnd)
}

CloseGameClientSettingsV016(menu, *)
{
    global V016SettingsGuiHwnd, LauncherGui
    CloseGoldNativePrompt(menu)
    if V016SettingsGuiHwnd && DllCall("IsWindow", "Ptr", V016SettingsGuiHwnd)
    {
        WinShow("ahk_id " V016SettingsGuiHwnd)
        WinActivate("ahk_id " V016SettingsGuiHwnd)
    }
    else if IsObject(LauncherGui) && DllCall("IsWindow", "Ptr", LauncherGui.Hwnd)
    {
        WinShow("ahk_id " LauncherGui.Hwnd)
        WinActivate("ahk_id " LauncherGui.Hwnd)
    }
}
