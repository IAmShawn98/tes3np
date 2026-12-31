; Build and CI probes use the launcher's real modules and process exit codes.
; Every recognized check exits before normal startup.

LauncherCheckUsesThemeFont(args)
{
    if !args.Length
        return false
    ; Keep the compiled --check and --check-expansion-ui probes resource-free.
    ; Source checks can use the source assets; compiled UI checks need extraction.
    return (!A_IsCompiled && args[1] = "--check")
        || args[1] ~= "^--check(?:-expansion-window|-page-compositor|-cached-character-return|-owned-menu-scaling|-trainer-gui|-extension-review-input|-game-login-card)$"
}

RunLauncherChecks(args)
{
    if !A_IsCompiled && args.Length = 4 && args[4] = "--check-update-state"
        CheckUpdateStateHandshake()
    if !args.Length
        return

    ; Native build probes may invoke production log and settings helpers.
    ; Give each recognized check a unique disposable root before any of those
    ; helpers run. Do not redirect normal startup or the updater handshake.
    if args[1] ~= "^--check(?:-trainer-regressions|-macro-regressions|-reset-restart-handoff|-expansion-ui|-expansion-window|-page-compositor|-cached-character-return|-owned-menu-scaling|-trainer-gui|-extension-review-input|-game-login-card)?$"
        InitializeLauncherCheckProfile()

    if LauncherCheckUsesThemeFont(args)
    {
        InitializeLauncherMorrowindFont()
        OnExit(ReleaseLauncherCheckFontOnExit)
    }

    switch args[1]
    {
        case "--check-trainer-regressions":
            CheckNativeTrainerRegressionFixtures()
            ExitApp(0)
        case "--check-macro-regressions":
            CheckMacroRegressionFixtures()
            ExitApp(0)
        case "--check-reset-restart-handoff":
            ExitApp(CheckResetRestartHandoffFixture() ? 0 : 238)
        case "--check":
            if !CheckBackupExecutablePaths()
                ExitApp(225)
            if !CheckPortableLauncherSnapshot()
                ExitApp(256)
            if !CheckExpansionRecoveryLaunchGate()
                ExitApp(226)
            if !CheckFirstRunOpenMWConfiguration()
                ExitApp(228)
            if !CheckGameVideoModePlanning()
                ExitApp(235)
            if !CheckExpansionPackToggleState()
                ExitApp(229)
            if !CheckGameLoginProgressFit()
                ExitApp(230)
            if !CheckCategorizedUpdateNotes()
                ExitApp(234)
            if !CheckTrackedGameDispatch()
                ExitApp(236)
            if !CheckLauncherSettingsIntegrity()
                ExitApp(227)
            if !CheckResetTreeDeleteSharingFixture()
                ExitApp(237)
            if !CheckResetRestartHandoffFixture()
                ExitApp(238)
            if !CheckLauncherFullPageEventState()
                ExitApp(239)
            CheckCrashRecoveryProfiles()
        case "--check-expansion-ui":
            CheckExpansionProgressBindings()
        case "--check-expansion-window":
            CheckExpansionProgressWindow()
        case "--check-page-compositor":
            CheckPageCompositor()
        case "--check-cached-character-return":
            CheckCachedCharacterReturn()
        case "--check-owned-menu-scaling":
            CheckOwnedMenuScaling()
        case "--check-trainer-gui":
            CheckNativeTrainerGuiSmoke()
        case "--check-extension-review-input":
            CheckExtensionReviewSmoke()
        case "--check-game-login-card":
            ExitApp(CheckGameLoginCardStacking() && CheckNativeMacroOverlayStacking() ? 0 : 231)
    }
}

; Build-only owned root. OnExit discards only the synthetic fixture tree;
; the real profile and log paths are never assigned to this check process.
InitializeLauncherCheckProfile()
{
    global AppDataDirectory, DataFile, MacroRoot, LauncherLogFile
    root := A_Temp "\tes3np-launcher-check-" NewLauncherFileId()
    try
        ResourceEnsureDirectory(root, true)
    catch
        ExitApp(257)
    AppDataDirectory := root, DataFile := root "\settings.ini"
    MacroRoot := root "\macros", LauncherLogFile := root "\launcher.log"
    OnExit(CleanupLauncherCheckProfile.Bind(root))
}

CleanupLauncherCheckProfile(root, *)
{
    try DeleteLauncherStagingTree(root)
    return 0
}

; A successful resource release is true, but OnExit interprets nonzero
; as a veto. Never forward the release result to the interpreter.
ReleaseLauncherCheckFontOnExit(*)
{
    ReleaseLauncherMorrowindFont()
    return 0
}


; Pure month/transition assertions do not change the Windows clock, read
; user data or activate a fake Happy Hour.
CheckLauncherFullPageEventState()
{
    for month in ["01", "02", "03", "04", "05", "06", "07", "08", "09", "10", "11", "12"]
        if SelectLauncherFullPageEvent(month) != (month = "12" ? "christmas" : "")
            return false
    if SelectLauncherArtworkTrack() != "default"
        return false
    p := StepLauncherFullPageEvent(0, true, 600)
    if p != 0.5 || LauncherFullPageEventOpacity(p) != 0.5
        return false
    if StepLauncherFullPageEvent(p, true, 10000) != 1
        || StepLauncherFullPageEvent(p, false, 10000) != 0
        || StepLauncherFullPageEvent(p, false, 300) != 0.25
        || StepLauncherFullPageEvent(p, true, -1) != p
        return false
    return LauncherFullPageEventOpacity(0) = 0 && LauncherFullPageEventOpacity(1) = 1
}

; Native GDI memory fixture: actual extracted artwork, both face variants,
; scale changes, separate cache ownership and explicit cleanup. No visible
; window, live event or production timer is created by this check.
CheckLauncherFullPageEventArtwork()
{
    InitButtonPainter()
    state := {EventKey: "christmas", EventFrame: 0, EventWidth: 0, EventHeight: 0,
        EventFrameHappy: false, Width: 480, Height: 360}
    try
    {
        EnsureLauncherFullPageEventFrame(state, false)
        if !state.EventFrame || state.EventFrameHappy
            throw Error("Seasonal normal face frame missing.")
        first := state.EventFrame
        EnsureLauncherFullPageEventFrame(state, false)
        if first != state.EventFrame
            throw Error("Seasonal stable frame was unnecessarily replaced.")
        EnsureLauncherFullPageEventFrame(state, true)
        if !state.EventFrame || !state.EventFrameHappy
            throw Error("Seasonal Happy Hour face frame missing.")
        state.Width := 600, state.Height := 450
        EnsureLauncherFullPageEventFrame(state, true)
        if state.EventWidth != 600 || state.EventHeight != 450
            throw Error("Seasonal frame did not follow dimensions.")
        EnsureLauncherFullPageEventFrame(state, false)
        if state.EventFrameHappy
            throw Error("Seasonal face did not restore.")
    }
    finally ReleaseLauncherFullPageEventFrame(state)
    if state.EventFrame || state.EventWidth || state.EventHeight
        throw Error("Seasonal frame was not released.")
}

CheckGameVideoModePlanning()
{
    desired := Map("fullscreen", "false", "window border", "true")
    source := "# comment" . Chr(10) . "[Video]" . Chr(10)
        . "fullscreen = true" . Chr(10) . "resolution x = 1920" . Chr(10)
        . "[Other]" . Chr(10) . "fullscreen = true" . Chr(10)
    if !(PlanGameVideoSettings(source, Map()).Text == source)
        return false
    plan := PlanGameVideoSettings(source, desired)
    if plan.Values["fullscreen"] != "true" || plan.Values["window border"] != "missing"
        return false
    expected := StrReplace(source, "[Video]" Chr(10), "[Video]" Chr(10) "window border = true" Chr(10))
    expected := StrReplace(expected, "fullscreen = true" Chr(10) "resolution", "fullscreen = false" Chr(10) "resolution")
    if !(plan.Text == expected) || !(PlanGameVideoSettings(plan.Text, desired).Text == plan.Text)
        return false
    restored := PlanGameVideoSettings(plan.Text, Map("fullscreen", "true", "window border", "missing"))
    if !(restored.Text == StrReplace(source, "[Video]" Chr(10), "[Video]" Chr(10) Chr(10)))
        return false
    empty := PlanGameVideoSettings("", desired)
    if !(empty.Text == "[Video]" Chr(10) "fullscreen = false" Chr(10) "window border = true" Chr(10))
        return false
    crlf := "[Video]" Chr(13) Chr(10) "fullscreen = true" Chr(13) Chr(10)
    result := PlanGameVideoSettings(crlf, desired)
    if !(result.Text == "[Video]" Chr(13) Chr(10) "window border = true" Chr(13) Chr(10) "fullscreen = false" Chr(13) Chr(10))
        return false
    unrelated := "[Audio]" Chr(10) "volume = 0.5"
    added := PlanGameVideoSettings(unrelated, desired)
    if !(added.Text == unrelated Chr(10) empty.Text)
        return false
    try
    {
        PlanGameVideoSettings("[Video]" Chr(10) "fullscreen = true" Chr(10) "fullscreen = false", desired)
        return false
    }
    catch
        return true
}

; Pure data check: verify release and hotfix notes appear in the correct
; categories and retain source versions without opening a test-only UI.
CheckCategorizedUpdateNotes()
{
    base := {Version: "0.1.21-alpha", Label: "v0.1.21-alpha", Hotfix: false,
        Notes: "### New Features`n- **Chat:** Original feature.`n### Bug Fixes`n- **Login:** Original fix."}
    patch := {Version: "0.1.21-alpha.1", Label: "v0.1.21-alpha.1",
        Hotfix: true, Notes: "### New Features`n- **Alerts:** New indicator."
            . "`n### Improvements`n- **Pack:** Better verification."
            . "`n### Bug Fixes`n- **Pack:** Fixed disabling."}
    result := BuildCategorizedUpdateNotes([base, patch])
    if !InStr(result, "### New Features`n`n#### v0.1.21-alpha")
        || !InStr(result, "#### v0.1.21-alpha.1`n- **Alerts:** New indicator.")
        || !InStr(result, "### Improvements`n`n#### v0.1.21-alpha.1")
        || !InStr(result, "### Bug Fixes`n`n#### v0.1.21-alpha")
        || !InStr(result, "#### v0.1.21-alpha.1`n- **Pack:** Fixed disabling.")
        || InStr(result, "### Hotfixes")
        return false

    ; Installed history is grouped by version newest-first. The published
    ; update preview above must retain its category-first formatting.
    single := BuildInstalledVersionNotes([base])
    if InStr(single, "## Base Release — v0.1.21-alpha`n`n### New Features") != 1
        return false
    ; A future named feature section needs no new renderer category or test.
    future := {Version: "0.1.23-alpha", Label: "v0.1.23-alpha", Hotfix: false,
        Notes: "### Bug Fixes`n- Last fix.`n### Introducing Example`nExample introduction.`n- Example feature.`n### New Features`n- First feature."}
    custom := BuildInstalledVersionNotes([future])
    if !InStr(custom, "### Introducing Example`n`nExample introduction.`n- Example feature.")
        || InStr(custom, "### New Features") > InStr(custom, "### Introducing Example")
        || InStr(custom, "### Introducing Example") > InStr(custom, "### Bug Fixes")
        return false
    installed := BuildInstalledVersionNotes([base, patch])
    latest := InStr(installed, "## Latest Patch — v0.1.21-alpha.1")
    original := InStr(installed, "## Base Release — v0.1.21-alpha")
    if !latest || !original || latest >= original
        || !InStr(installed, "### New Features`n`n- **Alerts:** New indicator.")
        || !InStr(installed, "### Improvements`n`n- **Pack:** Better verification.")
        || !InStr(installed, "### Bug Fixes`n`n- **Pack:** Fixed disabling.")
        || !InStr(installed, "### Bug Fixes`n`n- **Login:** Original fix.")
        || InStr(installed, "### Hotfixes")
        || InStr(installed, "#### v0.1.21")
        return false

    ; Historical notes containing a Hotfixes heading must remain readable.
    newerPatch := {Version: "0.1.21-alpha.2", Label: "v0.1.21-alpha.2",
        Hotfix: true, Notes: "### Hotfixes`n- **Updater:** Newest fix."}
    stacked := BuildInstalledVersionNotes([base, patch, newerPatch])
    newest := InStr(stacked, "## Latest Patch — v0.1.21-alpha.2")
    earlier := InStr(stacked, "## Earlier Patch — v0.1.21-alpha.1")
    baseStart := InStr(stacked, "## Base Release — v0.1.21-alpha")
    if !newest || !earlier || !baseStart || newest >= earlier
        || earlier >= baseStart
        || !InStr(stacked, "### Bug Fixes`n`n- **Updater:** Newest fix.")
        || InStr(stacked, "### Hotfixes")
        return false

    ; Preview prominently shows only the latest missed version. The two
    ; earlier published versions are complete after expanding, not discarded.
    newestMissed := {Version: "0.1.21-alpha.3",
        Label: "v0.1.21-alpha.3 — November 23, 2026", Hotfix: true,
        Notes: "### Bug Fixes`n- **Updater:** Latest repair."}
    previousMissed := {Version: "0.1.21-alpha.2",
        Label: "v0.1.21-alpha.2 — November 22, 2026", Hotfix: true,
        Notes: "### Improvements`n- **Launcher:** Previous improvement."}
    previewSections := BuildPublishedPreviewSections([newestMissed, previousMissed, patch])
    if previewSections.EarlierCount != 2
        || !previewSections.HistoryVerified
        || previewSections.MissedVersions.Length != 2
        || previewSections.MissedVersions[1].Version != "0.1.21-alpha.2"
        || previewSections.MissedVersions[2].Version != "0.1.21-alpha.1"
        || !InStr(previewSections.Title, "Latest Patch — v0.1.21-alpha.3")
        || !InStr(previewSections.Compact, "**Updater:** Latest repair.")
        || !InStr(previewSections.Compact, "You also missed 2 earlier updates.")
        || InStr(previewSections.Compact, "**Launcher:** Previous improvement.")
        || !InStr(previewSections.Expanded, "**Launcher:** Previous improvement.")
        || !InStr(previewSections.Expanded, "**Pack:** Fixed disabling.")
        return false
    previewOnly := BuildPublishedPreviewSections([newestMissed])
    if previewOnly.EarlierCount != 0 || previewOnly.MissedVersions.Length != 0
        || !previewOnly.HistoryVerified
        || previewOnly.Compact != previewOnly.Expanded
        return false
    unavailablePreview := EmptyPublishedPreviewSections("Published release history is unavailable.")
    if unavailablePreview.Title != "" || unavailablePreview.EarlierCount
        || unavailablePreview.HistoryVerified
        return false

    published := []
    AddPublishedNoteRecords("### v0.1.21-alpha.1 — November 21, 2026"
        . "`n`n### Improvements`n- **Launcher:** Updated.", published)
    if published.Length != 1 || published[1].Version != "0.1.21-alpha.1"
        || !published[1].Hotfix || !InStr(published[1].Label, "November 21, 2026")
        || CompareUpdateNoteVersions("0.1.21-alpha.1", "0.1.21-alpha") <= 0
        return false
    return true
}

CheckGameLoginProgressFit()
{
    game := {X: -1300, Y: 20, Width: 1100, Height: 902}
    client := {X: -1292, Y: 51, Width: 1084, Height: 863}
    normal := FitGameLoginProgress(client, game, 1.5)
    if !IsObject(normal) || normal.X < client.X || normal.Y < client.Y
        || normal.X + normal.Width > client.X + client.Width
        || normal.Y + normal.Height != client.Y + client.Height - (normal.X - client.X)
        || normal.Width <= normal.Height
        return false
    normal.GameWindow := game
    dragged := {X: 240, Y: -123, Width: game.Width, Height: game.Height}
    moved := TranslateGameLoginProgress(normal, dragged)
    returned := TranslateGameLoginProgress(moved, game)
    if moved.X != normal.X + 1540 || moved.Y != normal.Y - 143 || moved.Scale != normal.Scale
        || moved.Width != normal.Width || moved.Height != normal.Height
        || returned.X != normal.X || returned.Y != normal.Y
        || IsObject(TranslateGameLoginProgress(moved, {X: 240, Y: -123, Width: 320, Height: game.Height}))
        return false
    for area in [{X: 30, Y: 50, Width: 640, Height: 360},
        {X: -320, Y: 40, Width: 275, Height: 500},
        {X: 1, Y: 7, Width: 320, Height: 240}]
    {
        fitted := FitGameLoginProgress(area, game, 1.5)
        if !IsObject(fitted) || fitted.Scale >= 1.5
            || fitted.X < area.X || fitted.Y < area.Y
            || fitted.X + fitted.Width > area.X + area.Width
            || fitted.Y + fitted.Height != area.Y + area.Height - (fitted.X - area.X)
            || fitted.Width <= fitted.Height
            return false
    }
    Loop 4
    {
        stage := A_Index
        Loop 4
        {
            index := A_Index
            expected := index < stage ? 100 : index = stage ? 50 : 0
            if GameLoginProgressFill(index, stage, false, 500, 1000) != expected
                || GameLoginProgressFill(index, stage, true, 0, 1000) != 100
                return false
        }
        if GameLoginProgressFill(stage, stage, false, 2000, 1000) != 95
            return false
    }
    if GameLoginProgressFinished("complete", 1999) || !GameLoginProgressFinished("complete", 2000)
        || GameLoginProgressFinished("login", 9999)
        || GameLoginProgressCaption(1, "Waiting For Game Client...", 1, false, 350) != "Waiting For Game Client."
        || GameLoginProgressCaption(1, "Waiting For Game Client...", 2, false, 350) != "Waiting For Game Client..."
        || GameLoginProgressVisualStage(1) != 2 || GameLoginProgressVisualStage(2) != 2
        || GameLoginProgressVisualStage(3) != 3 || GameLoginProgressVisualStage(4) != 3
        || GameLoginProgressFill(4, 4, false, 1000, 2000) != 50
        || GameLoginProgressFill(4, 4, false, 1999, 2000) != 95
        || GameLoginProgressFill(4, 4, true, 2000, 2000) != 100
        return false
    captions := GameLoginProgressCaptions()
    if captions.Length != 3 || captions[2] != "Waiting For Username..." || captions[3] != "Waiting For Password..."
        return false
    for index, caption in captions
    {
        base := SubStr(caption, 1, StrLen(caption) - 3)
        Loop 5
        {
            elapsed := (A_Index - 1) * 350
            expected := base SubStr("...", 1, Mod(A_Index - 1, 4))
            if GameLoginProgressCaption(index, caption, index, false, elapsed) != expected
                || GameLoginProgressCaption(index, caption, index, true, elapsed) != caption
                || GameLoginProgressCaption(index, caption, index = 1 ? 2 : 1, false, elapsed) != caption
                return false
        }
    }
    return !IsObject(FitGameLoginProgress({X: 0, Y: 0, Width: 0, Height: 100}, game, 1))
}

ReportLoginCardSmokeFailure(stage)
{
    FileAppend("FAIL: login card Z-order smoke | " stage "`n", "*")
    return false
}

CheckGameLoginCardStacking()
{
    ; Disposable windows test the production placement against real Windows
    ; Z-order without launching a game or activating the card.
    game := Gui("-Caption +ToolWindow -DPIScale", "Game window fixture")
    cover := Gui("-Caption +ToolWindow -DPIScale", "Overlapping window fixture")
    card := Gui("-Caption +ToolWindow -DPIScale +E0x08000020", "Login card fixture")
    try
    {
        game.Show("NA x60 y60 w320 h320")
        cover.Show("NA x45 y45 w180 h180")
        card.Show("Hide x80 y80 w100 h120")
        for topOfBand in [0, -1, -2] ; Normal, topmost, then normal again.
        {
            if !DllCall("SetWindowPos", "Ptr", game.Hwnd, "Ptr", topOfBand,
                "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13, "Int")
                return ReportLoginCardSmokeFailure("stage " A_Index ": raise game window")
            layout := {X: 75 + A_Index * 5, Y: 80, Width: 100, Height: 120}
            foreground := DllCall("GetForegroundWindow", "Ptr")
            if !PositionGameLoginProgress(card.Hwnd, game.Hwnd, layout, A_Index = 1, true)
                || DllCall("GetWindow", "Ptr", game.Hwnd, "UInt", 3, "Ptr") != card.Hwnd
                || !DllCall("IsWindowVisible", "Ptr", card.Hwnd)
                || DllCall("GetForegroundWindow", "Ptr") != foreground
                return ReportLoginCardSmokeFailure("stage " A_Index ": position initial card and preserve focus")
            ; Raise the covering window in the same band. The card should
            ; stay above the game and below the covering window.
            if !DllCall("SetWindowPos", "Ptr", cover.Hwnd, "Ptr", topOfBand,
                "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13, "Int")
                return ReportLoginCardSmokeFailure("stage " A_Index ": raise cover window")
            if !PositionGameLoginProgress(card.Hwnd, game.Hwnd, layout, false, false)
                || DllCall("GetWindow", "Ptr", game.Hwnd, "UInt", 3, "Ptr") != card.Hwnd
                || DllCall("GetWindow", "Ptr", card.Hwnd, "UInt", 3, "Ptr") != cover.Hwnd
                || ((WinGetExStyle("ahk_id " card.Hwnd) & 0x8) != 0) != (topOfBand = -1)
                || DllCall("GetForegroundWindow", "Ptr") != foreground
                return ReportLoginCardSmokeFailure("stage " A_Index ": reposition card and verify z-order")
            WinGetPos(&x, &y, &width, &height, "ahk_id " card.Hwnd)
            if x != layout.X || y != layout.Y || width != layout.Width || height != layout.Height
                return ReportLoginCardSmokeFailure("stage " A_Index ": verify card bounds")
        }
        if !CheckGameLoginCardMoveTracking(game, card, layout)
            return ReportLoginCardSmokeFailure("stage " A_Index ": track game-window movement")
    }
    finally
    {
        card.Destroy()
        cover.Destroy()
        game.Destroy()
    }
    FileAppend("PASS: login card stays with the game during focus and position changes`n", "*")
    return true
}


; Exercise the actual extension positioning path while a covering window
; is above the game, and when the game is minimized, restored or hidden.
CheckNativeMacroOverlayStacking()
{
    game := Gui("-Caption +ToolWindow -DPIScale", "Extension game fixture")
    cover := Gui("-Caption +ToolWindow -DPIScale", "Extension cover fixture")
    card := Gui("-Caption +ToolWindow -DPIScale +E0x08080020", "Extension card fixture")
    overlay := {Window: card, Width: 100, Height: 120, Shown: false, X: 0, Y: 0}
    link := {Overlay: overlay}
    try
    {
        game.Show("NA x60 y60 w480 h400")
        cover.Show("NA x280 y180 w240 h240")
        card.Show("Hide x80 y80 w100 h120")
        if !DllCall("SetLayeredWindowAttributes", "Ptr", card.Hwnd, "UInt", 0, "UChar", 255, "UInt", 2)
            return false
        for topOfBand in [0, -1, -2]
        {
            if !DllCall("SetWindowPos", "Ptr", game.Hwnd, "Ptr", topOfBand,
                "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13, "Int")
                return false
            if !DllCall("SetWindowPos", "Ptr", cover.Hwnd, "Ptr", topOfBand,
                "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13, "Int")
                return false
            foreground := DllCall("GetForegroundWindow", "Ptr")
            if !NativeMacroOverlayWindowVisible(game.Hwnd)
                || !PositionNativeMacroOverlay(overlay, game.Hwnd)
                || !DllCall("IsWindowVisible", "Ptr", card.Hwnd)
                || DllCall("GetWindow", "Ptr", game.Hwnd, "UInt", 3, "Ptr") != card.Hwnd
                || DllCall("GetWindow", "Ptr", card.Hwnd, "UInt", 3, "Ptr") != cover.Hwnd
                || DllCall("GetForegroundWindow", "Ptr") != foreground
                return false
        }
        ; SW_SHOWMINNOACTIVE: the visibility predicate, not focus, must hide
        ; the card when the game is minimized.
        DllCall("ShowWindow", "Ptr", game.Hwnd, "Int", 7)
        if NativeMacroOverlayWindowVisible(game.Hwnd) || PositionNativeMacroOverlay(overlay, game.Hwnd)
            return false
        HideNativeMacroOverlay(link)
        if overlay.Shown || DllCall("IsWindowVisible", "Ptr", card.Hwnd)
            return false
        WinRestore("ahk_id " game.Hwnd)
        foreground := DllCall("GetForegroundWindow", "Ptr")
        if !NativeMacroOverlayWindowVisible(game.Hwnd) || !PositionNativeMacroOverlay(overlay, game.Hwnd)
            || !overlay.Shown || !DllCall("IsWindowVisible", "Ptr", card.Hwnd)
            || DllCall("GetForegroundWindow", "Ptr") != foreground
            return false
        game.Hide()
        if NativeMacroOverlayWindowVisible(game.Hwnd) || PositionNativeMacroOverlay(overlay, game.Hwnd)
            return false
        HideNativeMacroOverlay(link)
        return !overlay.Shown && !DllCall("IsWindowVisible", "Ptr", card.Hwnd)
    }
    finally
    {
        card.Destroy()
        cover.Destroy()
        game.Destroy()
    }
}

CheckGameLoginCardMoveTracking(game, card, layout)
{
    global LoginProgressGui, LoginProgressShown, LoginProgressTracking
    original := GetGameLoginProgressWindow(game.Hwnd)
    layout.GameWindow := original
    layout.Scale := 1
    card.ProgressLayout := layout
    LoginProgressGui := card
    LoginProgressShown := true
    try
    {
        TrackGameLoginProgressWindow(game.Hwnd)
        if !IsObject(LoginProgressTracking) || !LoginProgressTracking.Hook
            return ReportLoginCardSmokeFailure("tracking: install movement hook")
        for offset in [28, -11, 43]
        {
            ; Move the fixture without running the login timer. Only the
            ; queued native window event can move the card to the new spot.
            if !DllCall("SetWindowPos", "Ptr", game.Hwnd, "Ptr", 0,
                "Int", original.X + offset, "Int", original.Y + offset, "Int", 0, "Int", 0, "UInt", 0x15, "Int")
                return ReportLoginCardSmokeFailure("tracking: move fixture game window")
            deadline := A_TickCount + 1000
            while card.ProgressLayout.GameWindow.X != original.X + offset && A_TickCount < deadline
                Sleep(10)
            if card.ProgressLayout.GameWindow.X != original.X + offset
            {
                ; Some hosted CI desktops suppress location-change events for
                ; their synthetic same-process tool windows. Exercise the real
                ; Windows event pipeline rather than calling our handler directly.
                FileAppend("DIAGNOSTIC: fixture produced no automatic location event; "
                    . "requiring native NotifyWinEvent hook delivery" Chr(10), "*")
                DllCall("user32\NotifyWinEvent", "UInt", 0x800B, "Ptr", game.Hwnd,
                    "Int", 0, "Int", 0)
                deadline := A_TickCount + 1000
                while card.ProgressLayout.GameWindow.X != original.X + offset && A_TickCount < deadline
                    Sleep(10)
            }
            WinGetPos(&x, &y, &width, &height, "ahk_id " card.Hwnd)
            if x != layout.X + offset || y != layout.Y + offset || width != layout.Width || height != layout.Height
            {
                ; Diagnostic only: a direct event can distinguish callback logic
                ; from hosted-runner WinEvent delivery. Never count this as pass.
                tracking := LoginProgressTracking
                OnGameLoginProgressLocationChange(tracking.Hook, 0x800B, game.Hwnd,
                    0, 0, tracking.ThreadId, A_TickCount)
                WinGetPos(&directX, &directY, , , "ahk_id " card.Hwnd)
                FileAppend("DIAGNOSTIC: direct WinEvent callback | cardX=" directX
                    " cardY=" directY " trackedGameX=" card.ProgressLayout.GameWindow.X "`n", "*")
                return ReportLoginCardSmokeFailure("tracking: follow moved game window | offset=" offset " actualGameX=" GetGameLoginProgressWindow(game.Hwnd).X " expectedCardX=" (layout.X + offset) " actualCardX=" x " expectedCardY=" (layout.Y + offset) " actualCardY=" y)
            }
        }
    }
    finally
    {
        StopGameLoginProgressTracking()
        LoginProgressShown := false
        LoginProgressGui := 0
    }
    return !IsObject(LoginProgressTracking)
}

CheckExpansionRecoveryLaunchGate()
{
    global ExpansionRecoveryRunning, ExpansionRecoveryPending, ExpansionToggleRunning, GameSessionJournalLease
    global ExpansionAutoDownloadActive, ExpansionAutoInstallLocked, ExpansionAutoImportStarting
    global MacroRoot, MacroItems, TrackedLauncherWorkers
    oldMacroRoot := MacroRoot, oldMacroItems := MacroItems
    saved := [ExpansionRecoveryRunning, ExpansionRecoveryPending, ExpansionToggleRunning, GameSessionJournalLease,
        ExpansionAutoDownloadActive, ExpansionAutoInstallLocked, ExpansionAutoImportStarting]
    lease := 0
    try
    {
        ExpansionRecoveryRunning := false, ExpansionRecoveryPending := false, ExpansionToggleRunning := false
        ExpansionAutoDownloadActive := false, ExpansionAutoInstallLocked := false, ExpansionAutoImportStarting := false
        GameSessionJournalLease := 0
        if !CanUseNPLauncher(false) || CanResetLauncherAppData(false)
            return false
        ; --check runs before startup. Exercise the real lease under a unique
        ; disposable identity, without opening or touching normal AppData.
        lease := TryGameJournalLease(A_Temp "\tes3np-expansion-gate-" NewLauncherFileId())
        if !lease
            return false
        GameSessionJournalLease := lease
        MacroRoot := A_Temp "\tes3np-reset-gate-" NewLauncherFileId()
        MacroItems := [{Launching: true, ProcessHandle: 0}]
        macroBlocksReset := !CanResetLauncherAppData(false)
        MacroItems := []
        TrackedLauncherWorkers[-1] := {ProcessHandle: 0}
        try workerBlocksReset := !CanResetLauncherAppData(false)
        finally TrackedLauncherWorkers.Delete(-1)
        ExpansionRecoveryRunning := true
        activeBlocksUse := PatchInProgress() && !CanUseNPLauncher(false) && !CanResetLauncherAppData(false)
        ExpansionRecoveryRunning := false
        ExpansionRecoveryPending := true
        pendingBlocksUse := !PatchInProgress() && !CanUseNPLauncher(false) && !CanResetLauncherAppData(false)
        ExpansionRecoveryPending := false
        ExpansionToggleRunning := true
        toggleBlocksUse := PatchInProgress() && !CanUseNPLauncher(false) && !CanResetLauncherAppData(false)
        ExpansionToggleRunning := false
        ExpansionAutoDownloadActive := true
        transferBlocksReset := !CanResetLauncherAppData(false)
        ExpansionAutoDownloadActive := false
        ExpansionAutoInstallLocked := true
        handoffBlocksReset := !CanResetLauncherAppData(false)
        ExpansionAutoInstallLocked := false
        ExpansionAutoImportStarting := true
        importStartBlocksReset := !CanResetLauncherAppData(false)
        ExpansionAutoImportStarting := false
        ; Pure prompt ownership test: no actual picker, window or user ZIP.
        approval := {Package: "fixture.zip", Checksum: "ABCDEF01", ZipSHA256: "fixture-only",
            Version: "v1.2", Attachment: "/attachments/fixture.zip"}
        pending := {Package: approval.Package, Approved: true, OfficialPack: approval}
        fixturePrompt := {}
        if ClaimPendingExpansionPackage(fixturePrompt, pending) != 1
            || fixturePrompt.PendingExpansionOfficialPack != approval
            || !fixturePrompt.PendingExpansionApproved
            || ClaimPendingExpansionPackage(fixturePrompt, pending) != 1
            || ClaimPendingExpansionPackage(fixturePrompt, {Package: "other.zip", Approved: true, OfficialPack: {}}) != -1
            || fixturePrompt.PendingExpansionPackage != approval.Package
            || fixturePrompt.PendingExpansionOfficialPack != approval
            return false
        return macroBlocksReset && workerBlocksReset
            && transferBlocksReset && handoffBlocksReset && importStartBlocksReset
            && activeBlocksUse && pendingBlocksUse && toggleBlocksUse
            && CanUseNPLauncher(false) && CanResetLauncherAppData(false)
    }
    finally
    {
        MacroRoot := oldMacroRoot, MacroItems := oldMacroItems
        ExpansionRecoveryRunning := saved[1], ExpansionRecoveryPending := saved[2], ExpansionToggleRunning := saved[3]
        GameSessionJournalLease := saved[4]
        ExpansionAutoDownloadActive := saved[5], ExpansionAutoInstallLocked := saved[6], ExpansionAutoImportStarting := saved[7]
        if lease
            DllCall("CloseHandle", "Ptr", lease)
    }
}


; Synthetic snapshot verifies only portable data enters staging. All paths
; redirect to a disposable root; never read or change actual player settings.
CheckPortableLauncherSnapshot()
{
    global AppDataDirectory, DataFile, MacroRoot
    oldRoot := AppDataDirectory, oldData := DataFile, oldMacros := MacroRoot
    root := A_Temp "\tes3np-portable-fixture-" NewLauncherFileId()
    try
    {
        if PortableBackupImportKind("fixture.zip", true, 6) != "portable"
            || PortableBackupImportKind("fixture.TES3NPBACKUP", true, 6) != "portable"
            || PortableBackupImportKind("fixture.tes3npbackup", false, 0) != "portable"
            || PortableBackupImportKind("fixture.ini", true, 0) != "legacy"
            || PortableBackupImportKind("fixture.ini", true, 1) != ""
            || PortableBackupImportKind("fixture.ini", false, 0) != ""
            || PortableBackupImportKind("fixture.exe", true, 0) != ""
            throw Error("Portable backup picker dispatch contract failed.")
        ResourceEnsureDirectory(root, true)
        AppDataDirectory := root, DataFile := root "\settings.ini", MacroRoot := root "\macros"
        PortableBackupIni(DataFile)
        IniWrite("1", DataFile, "Profiles", "Count")
        IniWrite("1", DataFile, "Profiles", "Selected")
        IniWrite("Fixture Character", DataFile, "Character1", "Name")
        IniWrite("Dunmer", DataFile, "Ignored", "Unrelated")
        IniWrite("Dark Elf", DataFile, "Character1", "Species")
        secret := "synthetic secret " Chr(0x2603)
        encrypted := ProtectPassword(secret)
        IniWrite(encrypted, DataFile, "Character1", "Password")
        IniWrite("Large", DataFile, "Accessibility", "TextSize")
        FileAppend("Always Hidden", root "\chat-display-mode.txt", "UTF-8-RAW")
        FileAppend("private fixture log", root "\launcher.log", "UTF-8-RAW")
        stage := CreatePortableBackupStage()
        result := CapturePortableLauncherSnapshot(stage)
        data := stage "\payload\settings.ini"
        if result.Count != 0 || result.Unsupported != 0
            || IniRead(data, "Profiles", "Count", "") != "1"
            || IniRead(data, "Character1", "Name", "") != "Fixture Character"
            || IniRead(data, "Character1", "Password", "") != encrypted
            || IniRead(data, "Accessibility", "TextSize", "") != "Large"
            || IniRead(data, "Ignored", "Unrelated", "missing") != "missing"
            || FileExist(stage "\payload\launcher.log")
            || FileRead(stage "\payload\preferences\chat-display-mode.txt") != "Always Hidden"
            throw Error("Portable launcher snapshot contract failed.")
        ; Synthetic source is already local DPAPI, like the archive helper's
        ; post-decryption staging output on this Windows account.
        before := LauncherSettingsIdentity(DataFile)
        restored := NormalizePortableLauncherRestore(stage)
        proposed := stage "\normalized\settings.ini"
        if restored.Count != 1 || restored.Expected != before
            || IniRead(proposed, "Character1", "Name", "") != "Fixture Character"
            || ProtectPassword(IniRead(proposed, "Character1", "Password", ""), false) != secret
            || IniRead(proposed, "Ignored", "Unrelated", "") != "Dunmer"
            || LauncherSettingsIdentity(DataFile) != before
            || !FileExist(stage "\normalized\portable-local-intent.ini")
            || FileRead(stage "\normalized\chat-display-mode.txt") != "Always Hidden"
            throw Error("Portable restore semantic normalization failed.")
        return true
    }
    catch
        return false
    finally
    {
        AppDataDirectory := oldRoot, DataFile := oldData, MacroRoot := oldMacros
        if DirExist(root)
            try DeleteLauncherStagingTree(root)
    }
}

CheckBackupExecutablePaths()
{
    settings := A_Temp "\tes3np-backup-check-" NewLauncherFileId() ".ini"
    bundled := A_ScriptDir "\client\tes3mp.exe"
    custom := A_Temp "\Custom TES3MP\tes3mp.exe"
    try
    {
        if GetBackupExecutable(settings) != bundled || FileExist(settings)
            throw Error("Backup lookup failed for default client settings.")
        IniWrite("CustomExe", settings, "Launch", "ClientMode")
        if GetBackupExecutable(settings) != ""
            throw Error("Backup lookup should allow a missing custom path.")
        IniWrite(custom, settings, "Launch", "CustomExecutable")
        for mode, expected in Map("Bundled", bundled, "CustomExe", custom,
            "CustomRuntime", custom, "Custom", custom, "CustomOverrides", "")
        {
            IniWrite(mode, settings, "Launch", "ClientMode")
            before := FileRead(settings)
            if GetBackupExecutable(settings) != expected || FileRead(settings) != before
                throw Error("Backup executable lookup failed for " mode ".")
        }
    }
    catch Error as err
    {
        try FileAppend(err.Message "`n", "**")
        return false
    }
    finally
        try FileDelete(settings)
    return true
}

CheckFirstRunOpenMWConfiguration()
{
    root := A_Temp "\tes3np-openmw-check-" NewLauncherFileId()
    config := root "\OpenMW\openmw.cfg"
    morrowind := root "\Morrowind GOTY"
    try
    {
        CreateVanillaOpenMWConfiguration(config, morrowind)
        before := FileRead(config, "UTF-8")
        expectedPath := StrReplace(StrReplace(StrReplace(morrowind, "\", "/"), "@", "@a"), "#", "@h")
        expected := 'data="' expectedPath '/Data Files"'
        for master in ["Morrowind", "Tribunal", "Bloodmoon"]
            expected .= "`r`nfallback-archive=" master ".bsa`r`ncontent=" master ".esm"
        if RTrim(before, "`r`n") != expected || ExpansionPackInLoadOrder(config)
            throw Error("First-run OpenMW configuration must load only Morrowind GOTY.")

        FileAppend("content=NP Expansion Pack.esp`r`n", config, "UTF-8-RAW")
        before := FileRead(config, "UTF-8")
        CreateVanillaOpenMWConfiguration(config, root "\Another Installation")
        if FileRead(config, "UTF-8") != before || !ExpansionPackInLoadOrder(config)
            throw Error("First-run setup must preserve an existing OpenMW configuration.")
    }
    catch Error as err
    {
        try FileAppend(err.Message "`n", "**")
        return false
    }
    finally
        try DirDelete(root, true)
    return true
}

CheckExpansionPackToggleState()
{
    global DataFile, LauncherExpansionToggle
    previousSettings := DataFile
    previousToggle := IsSet(LauncherExpansionToggle) ? LauncherExpansionToggle : 0
    root := A_Temp "\tes3np-expansion-check-" NewLauncherFileId()
    game := root "\Morrowind Caf" Chr(0xE9)
    data := game "\Data Files"
    config := root "\openmw.cfg"
    esp := data "\NP Expansion Pack.esp"
    panel := Gui()
    try
    {
        DirCreate(data)
        DataFile := root "\settings.ini"
        FileOpen(DataFile, "w", "UTF-16").Close()
        LauncherExpansionToggle := panel.AddButton(, "Expansion Pack")
        IniWrite(config, DataFile, "Patch", "ConfigFile")
        IniWrite(game "\", DataFile, "Patch", "MorrowindFolder")
        for master in ["Morrowind.esm", "Tribunal.esm", "Bloodmoon.esm"]
            FileAppend("fixture", data "\" master, "UTF-8-RAW")

        if IsObject(ReadVerifiedExpansionToggleState(config))
            throw Error("Missing configuration must not count as verified disabled.")
        FileAppend("content=NP Expansion Pack.esp`r`n", config, "UTF-8-RAW")
        observed := ReadVerifiedExpansionToggleState(config)
        if !IsObject(observed) || !observed.Enabled
            throw Error("Readable enabled configuration must be verifiable.")
        held := DllCall("Kernel32\CreateFileW", "WStr", config, "UInt", 0x80000000,
            "UInt", 0, "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
        if held = -1
            throw Error("Could not prepare busy configuration fixture.")
        try
        {
            if IsObject(ReadVerifiedExpansionToggleState(config))
                throw Error("Busy configuration must not count as verified disabled.")
        }
        finally DllCall("Kernel32\CloseHandle", "Ptr", held)
        RefreshExpansionPackToggle()
        if LauncherExpansionToggle.Text != "Expansion Pack: Unverified" || ExpansionPackIsEnabled()
            throw Error("A load-order entry alone cannot enable the pack.")

        FileAppend("abc", esp, "UTF-8-RAW")
        expectedHash := "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        if SHA256File(esp) != expectedHash
            throw Error("Raw SHA-256 did not match for a file in a spaced Unicode path.")
        IniWrite(game "\.\Data Files\NP Expansion Pack.esp", DataFile, "ExpansionPack", "VerifiedEspPath")
        IniWrite(expectedHash, DataFile, "ExpansionPack", "VerifiedEspSHA256")
        RefreshExpansionPackToggle()
        if LauncherExpansionToggle.Text != "Expansion Pack: Enabled" || !ExpansionPackIsEnabled()
            throw Error("A verified ESP in the load order must show as enabled.")

        FileDelete(config)
        FileAppend("content=Morrowind.esm`r`n", config, "UTF-8-RAW")
        observed := ReadVerifiedExpansionToggleState(config)
        if !IsObject(observed) || observed.Enabled
            throw Error("Readable disabled configuration must be verifiable.")
        RefreshExpansionPackToggle()
        if LauncherExpansionToggle.Text != "Expansion Pack: Disabled"
            || !ExpansionPackInstalled(game "\", config)
            throw Error("Disabling the load order must leave the already verified, installed pack available.")

        FileAppend("changed", esp, "UTF-8-RAW")
        FileAppend("content=NP Expansion Pack.esp`r`n", config, "UTF-8-RAW")
        RefreshExpansionPackToggle()
        if ExpansionPackInstalled(game, config) || ExpansionPackIsEnabled()
            || LauncherExpansionToggle.Text != "Expansion Pack: Unverified"
            throw Error("A changed ESP must not pass the installed pack verification.")


        ; A fresh launcher has no local import record. Simulate the official
        ; ZIP comparison at the trust-restoration boundary.
        IniDelete(DataFile, "ExpansionPack", "VerifiedEspPath")
        IniDelete(DataFile, "ExpansionPack", "VerifiedEspSHA256")
        crc := ExpansionPackEspChecksum(esp)
        if !ExpansionPackNeedsOfficialVerification(config)
            throw Error("A missing verified record must be eligible for official recheck.")
        if RestoreExistingExpansionPackVerification(config, "", "v0.2c")
            || RestoreExistingExpansionPackVerification(config, "00000000", "v0.2c")
            || RestoreExistingExpansionPackVerification(config, crc, "unknown")
            throw Error("Unverified or mismatched official metadata must not establish trust.")
        if IniRead(DataFile, "ExpansionPack", "VerifiedEspPath", "") != ""
            throw Error("Failed official comparisons must not create an installation record.")
        if !RestoreExistingExpansionPackVerification(config, crc, "v0.2c")
            || !ExpansionPackInstalled(game, config) || !ExpansionPackIsEnabled(config)
            throw Error("Matching official ZIP evidence must restore the installed SHA-256 record.")
        if ExpansionPackNeedsOfficialVerification(config)
            || IniRead(DataFile, "ExpansionPack", "VerifiedEspSHA256", "") != SHA256File(esp)
            throw Error("Recovered trust must be persisted against the actual installed ESP.")
        FileAppend("modified again", esp, "UTF-8-RAW")
        if ExpansionPackInstalled(game, config) || ExpansionPackIsEnabled(config)
            || RestoreExistingExpansionPackVerification(config, crc, "v0.2c")
            throw Error("A modified ESP must invalidate the recovered trust and official comparison.")

        ; A descriptive header can lag the published ZIP release name.
        ; The current official checksum covers that header as well as the
        ; rest of the ESP; an unrelated checksum still cannot restore trust.
        FileDelete(esp)
        header := Buffer(336, 0)
        NumPut("UInt", 0x33534554, "UInt", 320, header, 0) ; TES3 record
        NumPut("UInt", 0x4D524F46, "UInt", 4, header, 16) ; FORM
        NumPut("UInt", 0x52444548, "UInt", 300, header, 28) ; HEDR
        StrPut("NP Expansion Pack v0.2a", header.Ptr + 76, 256, "CP0")
        headerFile := FileOpen(esp, "w")
        try headerFile.RawWrite(header)
        finally headerFile.Close()
        IniDelete(DataFile, "ExpansionPack", "VerifiedEspPath")
        IniDelete(DataFile, "ExpansionPack", "VerifiedEspSHA256")
        headerCrc := ExpansionPackEspChecksum(esp)
        if TES3MPReadExpansionHeaderVersion(esp) != "v0.2a"
            throw Error("The test ESP must expose its declared version.")
        if !RestoreExistingExpansionPackVerification(config, headerCrc, "v0.2c")
            || !ExpansionPackInstalled(game, config)
            || InstalledExpansionPackVersion(headerCrc) != "v0.2c"
            throw Error("An official checksum match must recover a stale descriptive header.")

        ; Fresh AppData: no saved Morrowind/config location or verification
        ; record. The active config discovers the GOTY game and an arbitrary
        ; separately configured Unicode data directory without a content entry.
        alternate := root "\Mods Caf" Chr(0xE9) "\Custom Pack"
        DirCreate(alternate)
        alternateEsp := alternate "\NP Expansion Pack.esp"
        FileMove(esp, alternateEsp)
        IniDelete(DataFile, "Patch")
        IniDelete(DataFile, "ExpansionPack")
        FileDelete(config)
        FileAppend('data="' data '"`r`ndata="' alternate '"`r`ndata="' alternate '\."'
            . "`r`ncontent=Morrowind.esm`r`n", config, "UTF-8-RAW")
        originalConfig := FileRead(config, "UTF-8")
        paths := ExpansionPackEspPaths(FindMorrowindFolder(config), config)
        if paths.Length != 1 || !ExpansionPackContainsPath(paths, alternateEsp)
            throw Error("Configured arbitrary data path discovery or deduplication failed.")
        if !ExpansionPackNeedsOfficialVerification(config)
            || !RestoreExistingExpansionPackVerification(config, headerCrc, "v0.2c")
            || !ExpansionPackInstalled(game, config) || ExpansionPackInLoadOrder(config)
            || FileRead(config, "UTF-8") != originalConfig
            throw Error("Automatic fresh-profile recovery must preserve a disabled load order.")
        IniDelete(DataFile, "ExpansionPack")
        outside := root "\NP Expansion Pack.esp"
        FileCopy(alternateEsp, outside)
        reason := ""
        if !ExpansionPackIsEspSelection(alternateEsp)
            || RestoreExistingExpansionPackVerification(config, headerCrc, "v0.2c", "", outside, &reason)
            || reason = "" || IniRead(DataFile, "ExpansionPack", "VerifiedEspPath", "") != ""
            throw Error("An ESP outside the discovered data folders must not establish trust.")
        FileCopy(alternateEsp, esp)
        FileAppend("different bytes", esp, "UTF-8-RAW")
        if RestoreExistingExpansionPackVerification(config, headerCrc, "v0.2c", "", alternateEsp, &reason)
            || reason = "" || IniRead(DataFile, "ExpansionPack", "VerifiedEspPath", "") != ""
            throw Error("A conflicting configured ESP must block recovery.")
        FileDelete(esp)
        FileCopy(alternateEsp, esp)
        if !RestoreExistingExpansionPackVerification(config, headerCrc, "v0.2c", "", alternateEsp, &reason)
            || reason != "" || IniRead(DataFile, "ExpansionPack", "VerifiedEspPath", "") != alternateEsp
            || !ExpansionPackInstalled(game, config) || FileRead(config, "UTF-8") != originalConfig
            || SHA256File(alternateEsp) != SHA256File(outside)
            throw Error("Manual ESP recovery must save the chosen discovered path without copying or enabling.")
        FileDelete(alternateEsp)
        IniDelete(DataFile, "ExpansionPack")
        if RestoreExistingExpansionPackVerification(config, headerCrc, "v0.2c", "", alternateEsp, &reason)
            || reason = ""
            throw Error("A removed selected ESP must not be silently replaced by another copy.")
    }
    catch Error as err
    {
        try FileAppend(err.Message "`n", "**")
        return false
    }
    finally
    {
        DataFile := previousSettings
        LauncherExpansionToggle := previousToggle
        panel.Destroy()
        try DirDelete(root, true)
    }
    return true
}

; Dedicated resource-free native and shared control gate. The full historical
; --check suite remains mandatory separately, including migration/recovery.
CheckNativeTrainerRegressionFixtures()
{
    CheckNativeTrainerSourceFixtures()
    if !CheckNativeListV2Data()
        ExitApp(245)
    if !CheckNativeMacroCopyAlignment()
        ExitApp(252)
    if !CheckNativeMacroStatusSpacing()
        ExitApp(243)
    FileAppend("COMPLETE | Native Trainer regressions | 10" Chr(10), "*")
}

CheckMacroRegressionFixtures()
{
    for fixture in [CheckOfficialExtensionCatalogContracts, CheckExtensionEnvironmentFixture,
        CheckTrackedLauncherWorkerFixture, CheckDurableWriterAndResetProfileFixture]
    {
        if !fixture.Call()
        {
            try FileAppend("FAIL | " fixture.Name Chr(10), "**")
            ExitApp(240)
        }
        try FileAppend("PASS | " fixture.Name Chr(10), "*")
    }
    if !NativeMacroPanelText("Ready", 120)
        || NativeMacroPanelText("bad" Chr(10) "value", 120)
        || NativeMacroPanelText("too long", 4)
        ExitApp(241)
    if !CheckNativeMacroPanelProtocol()
        ExitApp(242)
    if !CheckNativeMacroPanelLayouts()
        ExitApp(242)
    if !CheckNativeMacroCopyAlignment()
        ExitApp(252)
    if !CheckNativeMacroStatusSpacing()
        ExitApp(243)
    if !CheckNativeMacroEventGrid() || !CheckNativeMacroRowActionProtocol()
        ExitApp(244)
    if !CheckNativeMacroCustomActions() || !CheckNativeMacroListProtocol()
        ExitApp(245)
    if !CheckNativeListV2Data()
        ExitApp(245)
    if !CheckMacroSourceRefresh() || !CheckMacroOpenFolderPath()
        ExitApp(246)
    if !CheckNativeMacroBody() || !CheckNativeFieldFreeContainer()
        ExitApp(247)
    if !CheckNativeMacroExistingChoices()
        ExitApp(253)
    if !CheckNativeMacroOverlayProtocol()
        ExitApp(254)
    if !CheckNativeMacroMaintenanceProtocol() || !CheckActiveRunRecoveryProtocol()
        ExitApp(255)
}

CheckTrackedLauncherWorkerFixture()
{
    global TrackedLauncherWorkers, DataFile
    if TrackedLauncherWorkers.Count
        return false
    executable := A_WinDir "\System32\cmd.exe"
    job := 0, restricted := 0
    previousData := DataFile
    DataFile := A_Temp "\tes3np-worker-fixture-" NewLauncherFileId() ".ini"
    try
    {
        job := StartTrackedLauncherWorker(executable, '"' executable '" /d /c exit 0')
        if !job.ProcessHandle || !job.PID || !TrackedLauncherWorkers.Has(job.ProcessHandle)
            return false
        if DllCall("WaitForSingleObject", "Ptr", job.ProcessHandle, "UInt", 10000, "UInt") != 0
            || !StopMacroImportWorker(job) || job.ProcessHandle || TrackedLauncherWorkers.Count
            return false
        self := DllCall("GetCurrentProcess", "Ptr")
        if !DllCall("DuplicateHandle", "Ptr", self, "Ptr", self, "Ptr", self,
            "Ptr*", &restricted, "UInt", 0x1000, "Int", false, "UInt", 0)
            return false
        denied := {PID: DllCall("GetCurrentProcessId", "UInt"), ProcessHandle: restricted}
        TrackedLauncherWorkers[restricted] := denied
        ; A real wait-denied handle must not be terminated, released or
        ; treated as an exited worker. The fixture owns this duplicate only.
        return !StopMacroImportWorker(denied) && denied.ProcessHandle = restricted
            && TrackedLauncherWorkers.Has(restricted)
    }
    catch
        return false
    finally
    {
        if restricted
        {
            if TrackedLauncherWorkers.Has(restricted)
                TrackedLauncherWorkers.Delete(restricted)
            DllCall("CloseHandle", "Ptr", restricted)
        }
        if IsObject(job) && job.ProcessHandle
            StopMacroImportWorker(job)
        DataFile := previousData
    }
}


CheckDurableWriterAndResetProfileFixture()
{
    global MacroRoot, DataFile
    previousRoot := MacroRoot, previousData := DataFile
    root := A_Temp "\tes3np-writer-check-" NewLauncherFileId()
    folder := root "\package-fixture", outside := root "\other-profile", inside := folder "\profile"
    job := 0
    try
    {
        DirCreate(inside), DirCreate(outside)
        MacroRoot := root, DataFile := root "\settings.ini"
        marker := PrepareExtensionWriterMarker(folder)
        if !ExtensionWriterPending(folder) || !ExtensionWriterRecordsPending()
            return false
        try
        {
            PrepareExtensionWriterMarker(folder)
            return false
        }
        catch
        {
        }
        if FileRead(marker, "UTF-8") != "tes3np-writer-v1|pending"
            return false
        self := DllCall("GetCurrentProcess", "Ptr")
        pid := DllCall("GetCurrentProcessId", "UInt"), birth := ProcessCreationStamp(self)
        if !PublishExtensionWriterMarker(marker, {ProcessHandle: self, PID: pid})
            || !ExtensionWriterPending(folder, true) || !FileExist(marker)
            return false
        ; A mismatched creation stamp must not adopt or stop the observed PID.
        FileDelete(marker)
        FileAppend("tes3np-writer-v1|" pid "|" (birth + 1), marker, "UTF-8-RAW")
        if ExtensionWriterPending(folder, true) || FileExist(marker)
            return false
        exe := A_WinDir "\System32\cmd.exe"
        job := StartTrackedLauncherWorker(exe, '"' exe '" /d /c exit 0', root, folder)
        if DllCall("WaitForSingleObject", "Ptr", job.ProcessHandle, "UInt", 10000, "UInt") != 0
            || !StopMacroImportWorker(job) || FileExist(marker)
            return false
        ; Missing, duplicated, linked/ambiguous or matching profiles are not
        ; proof of clearance. No real browser or user profile is inspected.
        command := '"C:\fixture\msedgewebview2.exe" --user-data-dir="'
        if LauncherBrowserProfileOutsideRoot("", folder)
            || LauncherBrowserProfileOutsideRoot(command inside '"', folder)
            || LauncherBrowserProfileOutsideRoot(command outside '" --user-data-dir="' outside '"', folder)
            || LauncherBrowserProfileOutsideRoot('"C:\fixture\msedgewebview2.exe" --type=renderer', folder)
            || !LauncherBrowserProfileOutsideRoot(command outside '"', folder)
            return false
        return true
    }
    catch
        return false
    finally
    {
        if IsObject(job) && job.ProcessHandle
            StopMacroImportWorker(job)
        MacroRoot := previousRoot, DataFile := previousData
        try DeleteLauncherStagingTree(root)
    }
}

; Resource-free native preflight: an existing delete-denying handle must
; refuse reset without removing even an unrelated disposable sibling.
CheckResetTreeDeleteSharingFixture()
{
    root := A_Temp "\tes3np-reset-sharing-" NewLauncherFileId()
    lock := 0
    try
    {
        DirCreate(root "\resources-v2")
        locked := root "\resources-v2\locked.bin"
        sentinel := root "\sentinel.txt"
        FileAppend("fixture", locked, "UTF-8-RAW")
        FileAppend("keep", sentinel, "UTF-8-RAW")
        if !LauncherResetTreeDeletable(root)
            return false
        lock := DllCall("CreateFileW", "Str", locked, "UInt", 0x80000000,
            "UInt", 3, "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
        if lock = -1 || !lock
            return false
        if LauncherResetTreeDeletable(root) || FileRead(sentinel, "UTF-8") != "keep"
            return false
        DllCall("CloseHandle", "Ptr", lock)
        lock := 0
        if !LauncherResetTreeDeletable(root)
            return false
        FileSetAttrib("+R", locked)
        try
        {
            if LauncherResetTreeDeletable(root)
                return false
        }
        finally FileSetAttrib("-R", locked)
        return LauncherResetTreeDeletable(root)
    }
    finally
    {
        if lock && lock != -1
            DllCall("CloseHandle", "Ptr", lock)
        try DirDelete(root, true)
    }
}

; Last native menu fixture only: exercise the actual irreversible UI
; teardown with a disposable GDI+ file and owned styled native controls.
; This never calls the production reset or deletes real launcher data.
CheckResetPresentationRelease()
{
    global LauncherGui, ButtonPaint, LauncherDataResetting, LauncherMorrowindFontLoaded
    global BundledResourceRoot
    root := A_Temp "\tes3np-reset-renderer-" NewLauncherFileId()
    image := 0, feedback := 0
    DirCreate(root)
    try
    {
        path := root "\cache-image.png"
        ; Smoke fixtures live outside src/ and are not rewritten by the
        ; packager. Match the other compiled UI fixtures' asset resolution.
        assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir
        source := assetRoot "\assets\controls\scroll-panel.png"
        if !FileExist(source)
            throw Error("Reset fixture bundled artwork is unavailable.")
        FileCopy(source, path)
        InitButtonPainter()
        if DllCall("gdiplus\GdipLoadImageFromFile", "WStr", path, "Ptr*", &image) || !image
            throw Error("Reset fixture failed to load a disposable image.")
        ButtonPaint.Headings["reset-fixture"] := image
        image := 0 ; renderer now owns the disposable image
        LauncherGui := Gui(, "Reset presentation fixture")
        owner := LauncherGui.Hwnd
        child := Gui("+Owner" owner, "Reset owned fixture")
        childHwnd := child.Hwnd
        AddStyledButton(child, 10, 10, 100, 25, "Fixture", (*) => 0)
        LauncherGui.Show("NA w480 h360")
        child.Show("Hide w130 h75")
        BeginInterfaceUpdate(LauncherGui, "Preparing to reset launcher data...", true, 5)
        SetInterfaceLoadingText("Closing launcher services...")
        feedback := CreateResetLoadingHandoff()
        feedbackHwnd := feedback.Window.Hwnd
        LauncherDataResetting := true
        DisposeLauncherResetPresentation(feedbackHwnd)
        if DllCall("IsWindow", "Ptr", owner) || DllCall("IsWindow", "Ptr", childHwnd)
            || !ButtonPaint.Disposed || LauncherMorrowindFontLoaded
            || !DllCall("IsWindow", "Ptr", feedbackHwnd)
            || !LauncherResetTreeDeletable(root)
            throw Error("Reset teardown did not release the disposable resource or native windows.")
        DirDelete(root, true)
        if DirExist(root)
            throw Error("Reset fixture resource directory survived cleanup.")
        ShowResetReloadFeedback(feedback)
        DestroyResetLoadingHandoff(feedback)
        if DllCall("IsWindow", "Ptr", feedbackHwnd)
            throw Error("Reset loading handoff survived cleanup.")
    }
    finally
    {
        DestroyResetLoadingHandoff(feedback)
        if image
            DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
        try DirDelete(root, true)
    }
}

; Verify the exact restart worker with disposable native processes, not the
; real launcher/profile. A replacement may start only after commit AND exit.
CheckResetRestartHandoffFixture()
{
    root := A_Temp "\tes3np-reset-restart-" NewLauncherFileId()
    DirCreate(root)
    try
    {
        for mode in ["success", "uncommitted", "root-present", "parent-failure",
            "restore-success", "restore-changed", "restore-missing"]
            if !CheckResetRestartHandoffCase(root, mode)
                return false
        return true
    }
    finally
    {
        try DirDelete(root, true)
    }
}

CheckResetRestartHandoffCase(root, mode)
{
    folder := root "\" mode, profile := folder "\profile", marker := folder "\replacement.txt"
    DirCreate(folder)
    if mode = "root-present"
        DirCreate(profile)
    restoreHash := ""
    if InStr(mode, "restore-") = 1
    {
        DirCreate(profile)
        FileAppend("synthetic restored settings", profile "\settings.ini", "UTF-8-RAW")
        restoreHash := LauncherSettingsIdentity(profile "\settings.ini")
    }
    eventName := "Local\TES3NP.Reset.Fixture." NewLauncherFileId()
    release := 0, parent := 0, waiter := 0
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    try
    {
        release := NewResetRestartEvent(eventName)
        parentScript := "$e=[Threading.EventWaitHandle]::OpenExisting('" PsQuote(eventName) "'); if (!$e.WaitOne(30000)) { exit 3 }; exit " (mode = "parent-failure" ? 5 : 0)
        parentCommand := '"' powershell '" -NoProfile -NonInteractive -EncodedCommand ' ResetRestartEncodedCommand(parentScript)
        parent := StartLauncherOwnedProcess(powershell, parentCommand, folder, true)
        birth := ProcessCreationStamp(parent.ProcessHandle)
        replacementScript := "[IO.File]::WriteAllText('" PsQuote(marker) "','fresh')"
        replacementArgs := "-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " ResetRestartEncodedCommand(replacementScript)
        waiter := StartResetRestartWorker(parent.PID, birth, powershell, replacementArgs, folder, profile, false,
            mode = "uncommitted" ? 3000 : 15000, restoreHash)
        if mode != "uncommitted"
            CommitResetRestartWorker(waiter)
        if FileExist(marker) || GameProcessWaitState(parent.ProcessHandle) != "running"
            return false
        if mode = "restore-changed"
            FileAppend("changed", profile "\settings.ini", "UTF-8-RAW")
        else if mode = "restore-missing"
            FileDelete(profile "\settings.ini")
        DllCall("SetEvent", "Ptr", release)
        if DllCall("WaitForSingleObject", "Ptr", parent.ProcessHandle, "UInt", 7000, "UInt") != 0
            || DllCall("WaitForSingleObject", "Ptr", waiter.ProcessHandle, "UInt", 10000, "UInt") != 0
            return false
        code := 0
        if !DllCall("GetExitCodeProcess", "Ptr", waiter.ProcessHandle, "UInt*", &code)
            return false
        if mode != "success" && mode != "restore-success"
            return code = (mode = "uncommitted" ? 2 : 1) && !FileExist(marker)
        if code != 0
            return false
        deadline := A_TickCount + 5000
        while A_TickCount < deadline
        {
            if FileExist(marker)
            {
                try
                    if FileRead(marker, "UTF-8") = "fresh"
                        return true
            }
            Sleep(50)
        }
        return false
    }
    finally
    {
        if release
        {
            DllCall("SetEvent", "Ptr", release)
            DllCall("CloseHandle", "Ptr", release)
        }
        if IsObject(waiter)
        {
            if waiter.ProcessHandle && GameProcessWaitState(waiter.ProcessHandle) = "running"
                DllCall("TerminateProcess", "Ptr", waiter.ProcessHandle, "UInt", 1)
            CloseResetRestartWorker(waiter)
        }
        if IsObject(parent) && parent.ProcessHandle
        {
            if DllCall("WaitForSingleObject", "Ptr", parent.ProcessHandle, "UInt", 2000, "UInt") != 0
                DllCall("TerminateProcess", "Ptr", parent.ProcessHandle, "UInt", 1)
            DllCall("CloseHandle", "Ptr", parent.ProcessHandle)
        }
    }
}

; Native F053 regression: no game, credentials, network or real user profile.
; The only child processes are bounded local Windows utilities created by
; the production dispatch helper, and cleanup uses their retained handles.
CheckTrackedGameDispatch()
{
    global Client, TES3NPActiveGameHandles, TES3NPCrashRecovery, TES3NPRecoveryQueue
    global AppDataDirectory, DataFile, LauncherLogFile
    if TES3NPActiveGameHandles.Length || TES3NPCrashRecovery.Count || TES3NPRecoveryQueue.Count || Client.Enabled
        return false
    savedClient := Client, savedRoot := AppDataDirectory, savedData := DataFile, savedLog := LauncherLogFile
    root := A_Temp "\tes3np F053 " NewLauncherFileId()
    previous := Critical("On")
    try
    {
        DirCreate(root)
        AppDataDirectory := root, DataFile := root "\settings.ini", LauncherLogFile := root "\launcher.log"
        ; A real creation failure must leave no handle, PID or occupied slot.
        Client := {Enabled: true, Phase: "launch", Executable: root "\missing.exe", PID: 0, ProcessHandle: 0}
        failed := false
        try DispatchTrackedGameProcess(Client, "", root)
        catch
            failed := true
        if !failed || Client.PID || Client.ProcessHandle || CountTES3NPGameClients()
            throw Error("F053 failed creation registered a process.")
        ; A successful short-lived executable whose path includes spaces
        ; returns its original handle even if it exits before the next probe.
        quick := root "\fixture command.exe"
        FileCopy(A_WinDir "\System32\cmd.exe", quick)
        Client.Executable := quick
        if DispatchTrackedGameProcess(Client, "/d /c exit 0", root) != "started"
            || !Client.PID || !Client.ProcessHandle
            throw Error("F053 immediate process dispatch failed.")
        if DllCall("WaitForSingleObject", "Ptr", Client.ProcessHandle, "UInt", 10000, "UInt") != 0
            || ReadTES3MPExitCode(Client.ProcessHandle) != 0
            throw Error("F053 immediate child did not exit successfully.")
        Client.Enabled := false, Client.ProcessHandle := 0
        if CountTES3NPGameClients() || TES3NPActiveGameHandles.Length
            throw Error("F053 signaled exit did not release its slot.")
        ; A real query-only duplicate of this fixture's own process lacks
        ; SYNCHRONIZE, so WaitForSingleObject must fail. Never terminate it.
        self := DllCall("GetCurrentProcess", "Ptr"), restricted := 0
        if !DllCall("DuplicateHandle", "Ptr", self, "Ptr", self, "Ptr", self,
            "Ptr*", &restricted, "UInt", 0x1000, "Int", false, "UInt", 0)
            throw Error("F053 could not create restricted observation fixture.")
        try
        {
            TES3NPActiveGameHandles.Push(restricted)
            try
            {
                if GameProcessWaitState(0) != "unknown" || GameProcessWaitState(restricted) != "unknown"
                    || CountTES3NPGameClients() != 1
                    throw Error("F053 denied wait incorrectly freed capacity.")
            }
            finally TES3NPActiveGameHandles.Pop()
        }
        finally DllCall("CloseHandle", "Ptr", restricted)
        executable := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        args := '-NoLogo -NoProfile -NonInteractive -Command "Start-Sleep -Seconds 30"'
        Loop 4
        {
            Client := {Enabled: true, Phase: "launch", Executable: executable, PID: 0, ProcessHandle: 0, Profile: 0}
            if DispatchTrackedGameProcess(Client, args, root) != "started" || !GameSessionProcessIsLive(Client)
                throw Error("F053 live fixture process not tracked.")
            handle := Client.ProcessHandle, pid := Client.PID
            Client.PID := 0
            if GameSessionProcessIsLive(Client)
                throw Error("F053 mismatched identity accepted.")
            Client.PID := pid
            ; The real Stop controller must not terminate or release a slot.
            StopClient()
            if Client.ProcessHandle || Client.Enabled || GameProcessWaitState(handle) != "running"
                || CountTES3NPGameClients() != A_Index
                throw Error("F053 Stop did not preserve the live slot.")
        }
        stale := Client
        Client := {Enabled: true, Phase: "launch", Executable: executable, PID: 0, ProcessHandle: 0, Profile: 0}
        if DispatchTrackedGameProcess(stale, args, root) != "stale"
            || DispatchTrackedGameProcess(Client, args, root) != "limit"
            || Client.PID || Client.ProcessHandle || CountTES3NPGameClients() != 4
            throw Error("F053 stale or fifth dispatch bypassed the cap.")
        ; Close just one fixture process by its exact retained handle, wait
        ; for actual exit, then verify the newly available slot is reusable.
        handle := TES3NPActiveGameHandles[1]
        if !DllCall("TerminateProcess", "Ptr", handle, "UInt", 0)
            || DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 5000, "UInt") != 0
            || CountTES3NPGameClients() != 3
            throw Error("F053 observed exit did not free one slot.")
        if DispatchTrackedGameProcess(Client, args, root) != "started" || CountTES3NPGameClients() != 4
            throw Error("F053 replacement dispatch did not occupy the freed slot.")
        try FileAppend("PASS | F053 native process dispatch, identity, Stop, capacity and exit" Chr(10), "*")
        return true
    }
    catch Error as err
    {
        try FileAppend("FAIL | " err.Message Chr(10), "**")
        return false
    }
    finally
    {
        ; Only handles returned by the fixture's own dispatch are present.
        for handle in TES3NPActiveGameHandles
        {
            if handle && GameProcessWaitState(handle) = "running"
            {
                DllCall("TerminateProcess", "Ptr", handle, "UInt", 0)
                DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 5000, "UInt")
            }
        }
        ReleaseTES3NPGameClients()
        Client := savedClient, AppDataDirectory := savedRoot, DataFile := savedData, LauncherLogFile := savedLog
        try DirDelete(root, true)
        Critical(previous)
    }
}

CheckGameLaunchApproval()
{
    global Profiles, DataFile, GameLaunchIntent, GameRecoveryGeneration
    global LauncherServerStatus, LauncherServerStatusSeen, EmbeddedChatPid
    saved := [Profiles, DataFile, GameLaunchIntent, GameRecoveryGeneration,
        LauncherServerStatus, LauncherServerStatusSeen, EmbeddedChatPid]
    root := A_Temp "\tes3np-approval-check-" NewLauncherFileId()
    previous := Critical("On")
    try
    {
        DirCreate(root)
        DataFile := root "\settings.ini"
        profile := NewCharacterProfile(), profile.Name := "Synthetic approval", profile.Password := "fixture"
        profile.AutoReconnect := true
        Profiles := [profile]
        approval := NewGameLaunchApproval(profile, true)
        Profiles := [profile.Clone()]
        if !GameLaunchApprovalCurrent(approval)
            return false
        session := {Approval: approval, Recovering: false, SessionRecord: 0, RecoveryGeneration: GameRecoveryGeneration}
        LauncherServerStatus := 0
        if GameLaunchDispatchApproval(session) != "allow"
            return false
        for prop in ["Password", "Name", "UsernameDelay", "PasswordDelay", "LoadDelay", "AutoReconnect"]
        {
            changed := profile.Clone()
            changed.%prop% := prop = "AutoReconnect" ? false : "changed"
            Profiles := [changed]
            if GameLaunchApprovalCurrent(approval)
                return false
        }
        Profiles := []
        if GameLaunchApprovalCurrent(approval)
            return false
        Profiles := [profile.Clone(), profile.Clone()]
        if GameLaunchApprovalCurrent(approval)
            return false
        Profiles := [profile.Clone()]
        IniWrite("CustomRuntime", DataFile, "Launch", "ClientMode")
        if GameLaunchApprovalCurrent(approval)
            return false
        IniWrite("Bundled", DataFile, "Launch", "ClientMode")
        session.Approval := NewGameLaunchApproval(profile, true)
        if GameLaunchApprovalCurrent(approval)
            return false
        session.Recovering := true, session.SessionRecord := NewTrackedGameSession(profile)
        EmbeddedChatPid := DllCall("GetCurrentProcessId", "UInt")
        LauncherServerStatus := 1, LauncherServerStatusSeen := A_TickCount
        if GameLaunchDispatchApproval(session) != "allow"
            return false
        LauncherServerStatus := 2
        if GameLaunchDispatchApproval(session) != "park"
            return false
        LauncherServerStatus := 1, LauncherServerStatusSeen := A_TickCount - 45001
        if GameLaunchDispatchApproval(session) != "park"
            return false
        LauncherServerStatusSeen := A_TickCount
        session.SessionRecord.AllowRecovery := false
        if GameLaunchDispatchApproval(session) != "cancel"
            return false
        session.SessionRecord.AllowRecovery := true
        GameRecoveryGeneration += 1
        if GameLaunchDispatchApproval(session) != "cancel"
            return false
        noCharacter := NewGameLaunchApproval(0, true)
        if !GameLaunchApprovalCurrent(noCharacter) || GameLaunchApprovalCurrent(session.Approval)
            return false
        try FileAppend("PASS | F054 profile, client, intent, fresh status and recovery approval" Chr(10), "*")
        return true
    }
    finally
    {
        Profiles := saved[1], DataFile := saved[2], GameLaunchIntent := saved[3], GameRecoveryGeneration := saved[4]
        LauncherServerStatus := saved[5], LauncherServerStatusSeen := saved[6], EmbeddedChatPid := saved[7]
        try DirDelete(root, true)
        Critical(previous)
    }
}


; Exercise the actual journal lifecycle under a disposable root. The only
; cross-process check uses a short-lived PowerShell mutex probe, not TES3MP.
CheckGameJournalPreservation()
{
    global AppDataDirectory, LauncherLogFile, GameSessionJournalEnabled, GameSessionJournalLease
    global GameSessionJournalPending, GameSessionJournalDirty, GameSessionJournalStopRequested, GameSessionJournalRetryMs
    global TES3NPCrashRecovery, TES3NPActiveGameHandles
    if GameSessionJournalEnabled || GameSessionJournalLease || TES3NPCrashRecovery.Count || TES3NPActiveGameHandles.Length
        return false
    saved := [AppDataDirectory, LauncherLogFile, GameSessionJournalPending, GameSessionJournalDirty,
        GameSessionJournalStopRequested, GameSessionJournalRetryMs]
    root := A_Temp "\tes3np-journal-check-" NewLauncherFileId()
    path := root "\game-sessions.v1"
    previous := Critical("On"), lock := 0, fileLock := 0
    try
    {
        DirCreate(root)
        AppDataDirectory := root, LauncherLogFile := root "\launcher.log"
        GameSessionJournalPending := [], GameSessionJournalDirty := false, GameSessionJournalStopRequested := false
        GameSessionJournalRetryMs := 1000
        lock := TryGameJournalLease(root)
        if !lock
            return false
        second := TryGameJournalLease(root)
        if second
        {
            DllCall("CloseHandle", "Ptr", second)
            return false
        }
        ; Verify exclusion with another OS process, not just the current thread.
        executable := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        name := StrReplace(GameJournalLeaseName(root), "'", "''")
        script := "$created=$false; $m=[System.Threading.Mutex]::new($false,'" name "',[ref]$created); $m.Dispose(); if($created){exit 1}; exit 0"
        if RunWait('"' executable '" -NoLogo -NoProfile -NonInteractive -Command "' script '"', root, "Hide")
            return false
        DllCall("CloseHandle", "Ptr", lock), lock := 0
        if ReadGameSessionJournal(path).Entries.Length
            return false
        ; Invalid encrypted bytes must remain verbatim, including at shutdown.
        FileAppend("not-a-protected-journal", path, "UTF-8-RAW")
        RestoreTrackedGameJournal()
        if GameSessionJournalEnabled || FileRead(path, "UTF-8") != "not-a-protected-journal"
            return false
        StopTrackedGameJournal()
        if GameSessionJournalLease || FileRead(path, "UTF-8") != "not-a-protected-journal"
            return false
        FileDelete(path)
        self := DllCall("GetCurrentProcess", "Ptr"), pid := DllCall("GetCurrentProcessId", "UInt")
        stamp := ProcessCreationStamp(self)
        protected := ProtectPassword(GameJournalText(pid, stamp, []))
        FileAppend(protected, path, "UTF-8-RAW")
        RestoreTrackedGameJournal()
        if GameSessionJournalEnabled || FileRead(path, "UTF-8") != protected
            return false
        StopTrackedGameJournal()
        FileDelete(path)
        ; Same PID with a different creation stamp represents a departed owner.
        protected := ProtectPassword(GameJournalText(pid, stamp - 1, []))
        FileAppend(protected, path, "UTF-8-RAW")
        fileLock := DllCall("CreateFileW", "Str", path, "UInt", 0x80000000, "UInt", 0,
            "Ptr", 0, "UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")
        if fileLock = -1 || !fileLock
            return false
        RestoreTrackedGameJournal()
        if GameSessionJournalEnabled
            return false
        DllCall("CloseHandle", "Ptr", fileLock), fileLock := 0
        if FileRead(path, "UTF-8") != protected
            return false
        RestoreTrackedGameJournal()
        if !GameSessionJournalEnabled || !GameSessionJournalLease
            return false
        parsed := ReadGameSessionJournal(path)
        if parsed.OwnerPID != pid || parsed.OwnerBirth != stamp || parsed.Entries.Length
            return false
        before := FileRead(path, "UTF-8")
        ; A full pending list must not be silently truncated on a future write.
        Loop 5
            GameSessionJournalPending.Push({PID: A_Index + 100, Birth: stamp,
                CharacterKey: "Synthetic " A_Index, Executable: "C:\Fixture\tes3mp.exe", AllowRecovery: false})
        SaveTrackedGameJournal()
        if !GameSessionJournalDirty || FileRead(path, "UTF-8") != before
            return false
        GameSessionJournalPending.Pop()
        SaveTrackedGameJournal()
        if GameSessionJournalDirty || ReadGameSessionJournal(path).Entries.Length != 4
            return false
        ; An unrelated process with a valid PID/birth but wrong path is never
        ; a launcher-owned game. No input, termination or adoption is attempted.
        if GameJournalProcessMatches(GameSessionJournalPending[1], pid, stamp, TrackedGameProcessImage(self))
            return false
        GameSessionJournalPending := []
        SaveTrackedGameJournal()
        StopTrackedGameJournal()
        lock := TryGameJournalLease(root)
        if !lock
            return false
        try FileAppend("PASS | F055 cross-process journal lease, unreadable preservation, capacity and owner identity" Chr(10), "*")
        return true
    }
    finally
    {
        if fileLock && fileLock != -1
            DllCall("CloseHandle", "Ptr", fileLock)
        if lock
            DllCall("CloseHandle", "Ptr", lock)
        StopTrackedGameJournal()
        GameSessionJournalPending := saved[3], GameSessionJournalDirty := saved[4]
        GameSessionJournalStopRequested := saved[5], GameSessionJournalRetryMs := saved[6]
        AppDataDirectory := saved[1], LauncherLogFile := saved[2]
        try DirDelete(root, true)
        Critical(previous)
    }
}


CheckGameJournalExactRestore()
{
    global Client, Profiles, TES3NPCrashRecovery, TES3NPActiveGameHandles
    if Client.Enabled || TES3NPCrashRecovery.Count || TES3NPActiveGameHandles.Length
        return false
    savedClient := Client, savedProfiles := Profiles
    root := A_Temp "\tes3np-journal-identity-" NewLauncherFileId()
    original := 0, retained := 0, previous := Critical("On")
    try
    {
        DirCreate(root)
        ; Copy a harmless Windows command utility under the required basename.
        ; It has no game files and only runs a bounded localhost delay.
        executable := root "\tes3mp.exe"
        FileCopy(A_WinDir "\System32\cmd.exe", executable)
        profile := NewCharacterProfile(), profile.Name := "Synthetic identity", profile.AutoReconnect := true
        Profiles := [profile]
        Client := {Enabled: true, Phase: "launch", Executable: executable, PID: 0, ProcessHandle: 0, Profile: 0}
        if DispatchTrackedGameProcess(Client, '/d /c "ping -n 25 127.0.0.1 >nul"', root) != "started"
            return false
        original := Client.ProcessHandle
        stamp := ProcessCreationStamp(original), image := TrackedGameProcessImage(original)
        entry := {PID: Client.PID, Birth: stamp, CharacterKey: profile.Name, Executable: image, AllowRecovery: false}
        if !stamp || !GameJournalEntryValid(entry) || RestoreJournalGame(entry) != "retry"
            return false
        ; Keep the fixture's original handle privately for exact cleanup, but
        ; simulate a fresh launcher registry for the restoration operation.
        TES3NPActiveGameHandles.Pop()
        Client.Enabled := false, Client.ProcessHandle := 0
        wrong := entry.Clone(), wrong.Birth := stamp - 1
        if RestoreJournalGame(wrong) != "discard"
            return false
        wrong := entry.Clone(), wrong.Executable := "C:\Other\tes3mp.exe"
        if RestoreJournalGame(wrong) != "discard"
            return false
        if RestoreJournalGame(entry) != "restored" || TES3NPCrashRecovery.Count != 1
            || TES3NPActiveGameHandles.Length != 1
            return false
        retained := TES3NPActiveGameHandles[1], record := TES3NPCrashRecovery[retained]
        if retained = original || record.PID != entry.PID || record.Birth != stamp
            || !record.RestoredPending || record.AllowRecovery || IsObject(record.Profile)
            || RestoreJournalGame(entry) != "discard"
            return false
        try FileAppend("PASS | F055 exact retained-process restoration and duplicate/foreign rejection" Chr(10), "*")
        return true
    }
    finally
    {
        if original
        {
            if GameProcessWaitState(original) = "running"
            {
                DllCall("TerminateProcess", "Ptr", original, "UInt", 0)
                DllCall("WaitForSingleObject", "Ptr", original, "UInt", 5000, "UInt")
            }
            ; If an early failure left the original in the registry, let the
            ; registry release it once rather than closing the same handle twice.
            found := false
            for handle in TES3NPActiveGameHandles
                if handle = original
                    found := true
            if !found
                DllCall("CloseHandle", "Ptr", original)
        }
        TES3NPCrashRecovery.Clear()
        ReleaseTES3NPGameClients()
        Client := savedClient, Profiles := savedProfiles
        try DirDelete(root, true)
        Critical(previous)
    }
}


CheckTrackedGameJournal()
{
    ownerBirth := 134092800000000000
    one := {PID: 42, Birth: ownerBirth + 10, CharacterKey: "Example",
        Executable: "C:\Games\TES3MP\tes3mp.exe", AllowRecovery: true}
    two := {PID: 43, Birth: ownerBirth + 20, CharacterKey: "Other",
        Executable: "C:\Games\TES3MP\tes3mp.exe", AllowRecovery: false}
    payload := GameJournalText(12, ownerBirth, [one, two])
    journal := ParseGameJournal(payload)
    if !IsObject(journal) || journal.OwnerPID != 12 || journal.OwnerBirth != ownerBirth
        || journal.Entries.Length != 2 || journal.Entries[1].Birth != one.Birth
        || !journal.Entries[1].AllowRecovery || journal.Entries[2].AllowRecovery
        || journal.Entries[1].Executable != one.Executable
        || GameJournalText(journal.OwnerPID, journal.OwnerBirth, journal.Entries) != payload
        return false
    if !IsObject(ParseGameJournal(GameJournalText(12, ownerBirth, [])))
        || IsObject(ParseGameJournal(payload Chr(10) "42|" one.Birth "|0|Other|" two.Executable))
        || IsObject(ParseGameJournal(StrReplace(payload, "|1|Example|", "|2|Example|")))
        || IsObject(ParseGameJournal(StrReplace(payload, "tes3mp.exe", "other.exe")))
        || IsObject(ParseGameJournal(StrReplace(payload, "|Example|", "||")))
        || IsObject(ParseGameJournal(StrReplace(payload, String(one.Birth), "0")))
        return false
    if !GameJournalProcessMatches(one, one.PID, one.Birth, StrUpper(one.Executable))
        || GameJournalProcessMatches(one, one.PID + 1, one.Birth, one.Executable)
        || GameJournalProcessMatches(one, one.PID, one.Birth + 1, one.Executable)
        || GameJournalProcessMatches(one, one.PID, one.Birth, "C:\Other\tes3mp.exe")
        || GameJournalProcessMatches(one, one.PID, one.Birth, "")
        return false
    profile := NewCharacterProfile(), profile.Name := "Example"
    if GameJournalProfile("Example", [profile]) != profile
        || IsObject(GameJournalProfile("Example", [profile, profile.Clone()]))
        || IsObject(GameJournalProfile("example", [profile]))
        return false
    ; Use the current process as a non-game identity only: never send input,
    ; open a game window or modify the live journal from a fixture.
    handle := DllCall("GetCurrentProcess", "Ptr"), pid := DllCall("GetCurrentProcessId", "UInt")
    stamp := ProcessCreationStamp(handle)
    if !stamp || TrackedGameProcessImage(handle) = "" || GameJournalOwnerExited(pid, stamp)
        || !GameJournalOwnerExited(pid, stamp - 1)
        return false
    return ProtectPassword(ProtectPassword(payload), false) == payload
}


; F004/F006 use only a unique synthetic profile/settings directory.
CheckLauncherSettingsIntegrity()
{
    global Profiles, SelectedProfile, AppDataDirectory, DataFile
    global LoadedProfilePath, LoadedProfileRevision, MaxCharacters
    saved := [Profiles, SelectedProfile, AppDataDirectory, DataFile, LoadedProfilePath, LoadedProfileRevision]
    root := A_Temp "\tes3np-settings-integrity-" NewLauncherFileId()
    lease := 0
    try
    {
        DirCreate(root)
        AppDataDirectory := root, DataFile := root "\settings.ini"
        LoadedProfilePath := "", LoadedProfileRevision := ""
        first := NewCharacterProfile(), first.Name := "Synthetic unreadable", first.Password := "fixture-one"
        first.AutoReconnect := true
        second := NewCharacterProfile(), second.Name := "Synthetic valid", second.Password := "fixture-two"
        Profiles := [first, second], SelectedProfile := 2
        SaveProfiles()
        opaque := "not-valid-dpapi-hex"
        IniWrite(opaque, DataFile, "Character1", "Password")
        LoadProfiles()
        if !ProfileHasUnreadablePassword(Profiles[1]) || Profiles[1].Password != ""
            || PortableBackupCredentialsAvailable(Profiles)
            || IsObject(FindCrashRecoveryProfile(Profiles[1]))
            || IsObject(ApprovedGameLaunchProfile(Profiles[1], Profiles))
            throw Error("Unreadable credential was not guarded.")
        ; Unrelated setting and profile edit must preserve original opaque bytes.
        WriteLauncherSettings([["preserved", "Patch", "Fixture"], ["1", "Updates", "Fixture"]])
        Profiles[2].Name := "Synthetic edited"
        SaveProfiles()
        if !(IniRead(DataFile, "Character1", "Password") == opaque)
            || IniRead(DataFile, "Patch", "Fixture") != "preserved"
            || IniRead(DataFile, "Updates", "Fixture") != "1"
            throw Error("Unrelated save did not preserve data.")
        ; PR03 row actions use the same transaction and must leave the
        ; original object (possibly referenced by an active session) unchanged.
        original := Profiles[2]
        renamed := original.Clone()
        renamed.Name := "Synthetic inline username"
        SaveCharacterRowReplacement(original, renamed)
        if Profiles[2] != renamed || original.Name != "Synthetic edited"
            || IniRead(DataFile, "Character2", "Name") != renamed.Name
            || SelectedProfile != 2 || Profiles[2].Password != original.Password
            || Profiles[2].UsernameDelay != original.UsernameDelay
            || Profiles[2].PasswordDelay != original.PasswordDelay
            || Profiles[2].LoadDelay != original.LoadDelay
            || Profiles[2].AutoReconnect != original.AutoReconnect
            || IniRead(DataFile, "Character1", "Password") != opaque
            throw Error("Inline username replacement lost profile state.")
        original := Profiles[2]
        replacement := original.Clone()
        replacement.Name := "Synthetic refused"
        ; A changed external profile generation must not be overwritten.
        IniWrite("Synthetic outside edit", DataFile, "Character2", "Name")
        refused := false
        try SaveCharacterRowReplacement(original, replacement)
        catch
            refused := true
        if !refused || Profiles[2] != original
            || IniRead(DataFile, "Character2", "Name") != "Synthetic outside edit"
            throw Error("Inline username save did not roll back on stale data.")
        refused := false
        try SaveProfiles()
        catch
            refused := true
        if !refused || IniRead(DataFile, "Character2", "Name") != "Synthetic outside edit"
            throw Error("Stale profile save was not refused.")
        LoadProfiles()
        Profiles := [Profiles[2], Profiles[1]], SelectedProfile := 2
        SaveProfiles()
        if !(IniRead(DataFile, "Character2", "Password") == opaque)
            throw Error("Reordering profiles lost opaque credential.")
        Profiles.RemoveAt(1), SelectedProfile := 1
        SaveProfiles()
        if !(IniRead(DataFile, "Character1", "Password") == opaque)
            throw Error("Removing another profile lost opaque credential.")
        Profiles[1].Password := "fixture-replacement", Profiles[1].UnreadablePassword := ""
        SaveProfiles()
        LoadProfiles()
        if ProfileHasUnreadablePassword(Profiles[1]) || !PortableBackupCredentialsAvailable(Profiles)
            || Profiles[1].Password != "fixture-replacement"
            throw Error("Explicit credential replacement failed.")
        ; A separate Windows process sees the same exclusive lease.
        lease := TryLauncherSettingsLease(DataFile)
        if !lease
            throw Error("Settings lease not acquired.")
        name := LauncherSettingsLeaseName(DataFile)
        executable := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        script := "$created=$false; $m=[System.Threading.Mutex]::new($false,'" name "',[ref]$created); $m.Dispose(); if($created){exit 1}; exit 0"
        if RunWait('"' executable '" -NoLogo -NoProfile -NonInteractive -Command "' script '"', root, "Hide")
            throw Error("Settings lease was not visible to an independent process.")
        baseline := SHA256File(DataFile)
        refused := false
        try WriteLauncherSetting("bad", "Other", "Busy")
        catch
            refused := true
        if !refused || SHA256File(DataFile) != baseline
            throw Error("Busy settings write was not refused.")
        DllCall("CloseHandle", "Ptr", lease), lease := 0
        refused := false
        try MutateLauncherSettings(SettingsFixtureStageFailure)
        catch
            refused := true
        if !refused || SHA256File(DataFile) != baseline
            throw Error("Failed staging changed the original.")
        refused := false
        try MutateLauncherSettings(SettingsFixtureExternalMutation)
        catch
            refused := true
        if !refused || IniRead(DataFile, "Other", "External", "") != "kept"
            || IniRead(DataFile, "Other", "Candidate", "") != ""
            throw Error("Stale settings staging overwrote another writer.")
        MutateLauncherSettings(SettingsFixtureNestedWrite)
        if IniRead(DataFile, "Other", "Nested", "") != "" || IniRead(DataFile, "Other", "Committed", "") != "yes"
            throw Error("Nested settings write escaped transaction ownership.")
        refused := false
        try MutateLauncherSettings(StageImportedProfiles.Bind([second], 1, "0", MaxCharacters))
        catch
            refused := true
        if !refused || IniRead(DataFile, "Profiles", "Count") != "1"
            throw Error("Portable import overwrote an existing profile.")
        Loop Files DataFile ".write-*.tmp", "F"
            throw Error("Settings staging was not removed.")
        try FileAppend("PASS: F004/F006 opaque credential, stale profiles, lease, rollback, competing writer and import guards." Chr(10), "*")
        return true
    }
    catch
    {
        ; Never include fixture credentials or raw exceptions in diagnostics.
        try FileAppend("FAIL: F004/F006 settings integrity fixture." Chr(10), "**")
        return false
    }
    finally
    {
        if lease
            DllCall("CloseHandle", "Ptr", lease)
        Profiles := saved[1], SelectedProfile := saved[2], AppDataDirectory := saved[3], DataFile := saved[4]
        LoadedProfilePath := saved[5], LoadedProfileRevision := saved[6]
        try DirDelete(root, true)
    }
}

SettingsFixtureStageFailure(path)
{
    IniWrite("not-published", path, "Other", "Candidate")
    throw Error("Synthetic staged failure.")
}

SettingsFixtureExternalMutation(path)
{
    global DataFile
    IniWrite("not-published", path, "Other", "Candidate")
    ; Simulate an uncooperative external writer between snapshot and publish.
    IniWrite("kept", DataFile, "Other", "External")
    return true
}

SettingsFixtureNestedWrite(path)
{
    refused := false
    try WriteLauncherSetting("bad", "Other", "Nested")
    catch
        refused := true
    if !refused
        throw Error("Nested write was not refused.")
    IniWrite("yes", path, "Other", "Committed")
    return true
}

CheckCrashRecoveryProfiles()
{
    global Profiles, SelectedProfile, AppDataDirectory, DataFile
    if !IsTES3MPCrashExit(0xC0000005) || !IsTES3MPCrashExit(0xE06D7363)
        || IsTES3MPCrashExit(0) || IsTES3MPCrashExit(1)
        || IsTES3MPCrashExit(0xC000013A) || IsTES3MPCrashExit(0xC0000135)
        || NewCharacterProfile().AutoReconnect
        ExitApp(248)
    if !GameRecoveryStatusAllowsLaunch(1, 100, 45100)
        || GameRecoveryStatusAllowsLaunch(1, 100, 45101)
        || GameRecoveryStatusAllowsLaunch(2, 100, 100)
        || GameRecoveryStatusAllowsLaunch(0, 100, 100)
        || GameRecoveryStatusAllowsLaunch(3, 100, 100)
        || GameRecoveryStatusAllowsLaunch(1, 0, 100)
        || GameRecoveryBackoff(1) != 5000 || GameRecoveryBackoff(2) != 10000
        || GameRecoveryBackoff(10) != 60000
        || GameRecoveryErrorKind("Connection lost") != "Connection"
        || GameRecoveryErrorKind("Connection error: wrong password") != "Permanent"
        || GameRecoveryErrorKind("Plugin mismatch: disconnected") != "Permanent"
        || GameRecoveryErrorKind("Application has stopped working") != "Crash"
        ExitApp(249)
    request := ParseMacroSessionRequest("2|stop")
    if !IsObject(request) || request.Serial != 2 || request.Action != "stop"
        || IsObject(ParseMacroSessionRequest("0|arm"))
        || IsObject(ParseMacroSessionRequest("2|restart"))
        || MacroSessionPayload({Record: 0, State: "Waiting", Serial: 1}) != "1|1|Waiting|0|0|0"
        ExitApp(250)
    CheckMacroRegressionFixtures()
    try FileAppend("CHECK | F054 launch approval" Chr(10), "*")
    if !CheckGameLaunchApproval()
        ExitApp(251)
    try FileAppend("CHECK | F055 journal format" Chr(10), "*")
    if !CheckTrackedGameJournal()
        ExitApp(251)
    try FileAppend("CHECK | F055 journal preservation" Chr(10), "*")
    if !CheckGameJournalPreservation()
        ExitApp(251)
    try FileAppend("CHECK | F055 exact process restoration" Chr(10), "*")
    if !CheckGameJournalExactRestore()
        ExitApp(251)
    disabled := NewCharacterProfile()
    record := NewTrackedGameSession(disabled)
    if record.AllowRecovery || IsObject(record.Profile) || IsObject(RecoveryProfileForRecord(record))
        ExitApp(251)
    oldProfile := NewCharacterProfile()
    oldProfile.Name := "Recovery fixture"
    oldProfile.AutoReconnect := true
    Profiles := [oldProfile.Clone()]
    if FindCrashRecoveryProfile(oldProfile) != Profiles[1]
        ExitApp(223)
    Profiles[1].AutoReconnect := false
    if IsObject(FindCrashRecoveryProfile(oldProfile))
        ExitApp(224)
    AppDataDirectory := A_Temp "\tes3np-reconnect-check-" NewLauncherFileId()
    DataFile := AppDataDirectory "\settings.ini"
    first := NewCharacterProfile()
    first.Name := "Reconnect enabled"
    first.Password := "synthetic first password"
    first.AutoReconnect := true
    second := NewCharacterProfile()
    second.Name := "Reconnect disabled"
    second.Password := "synthetic second password"
    Profiles := [first, second]
    SelectedProfile := 2
    failure := ""
    try
    {
        SaveProfiles()
        Profiles := []
        SelectedProfile := 0
        LoadProfiles()
        if Profiles.Length != 2 || SelectedProfile != 2
            || IniRead(DataFile, "Character1", "AutoReconnect", "") != "1"
            || IniRead(DataFile, "Character2", "AutoReconnect", "") != "0"
            || FindCrashRecoveryProfile(first) != Profiles[1] || IsObject(FindCrashRecoveryProfile(second))
            throw Error("Reload did not preserve the initial per-character reconnect settings.")
        Profiles[1].AutoReconnect := false
        Profiles[2].AutoReconnect := true
        SaveProfiles()
        LoadProfiles()
        if Profiles.Length != 2 || SelectedProfile != 2
            || IniRead(DataFile, "Character1", "AutoReconnect", "") != "0"
            || IniRead(DataFile, "Character2", "AutoReconnect", "") != "1"
            || IsObject(FindCrashRecoveryProfile(first)) || FindCrashRecoveryProfile(second) != Profiles[2]
            throw Error("Reload did not preserve the updated per-character reconnect settings.")
        IniDelete(DataFile, "Character2", "AutoReconnect")
        LoadProfiles()
        if Profiles[2].AutoReconnect
            throw Error("A legacy profile without AutoReconnect should default to off.")
    }
    catch Error as err
        failure := err.Message
    finally
        try DirDelete(AppDataDirectory, true)
    if failure != ""
    {
        try FileAppend("FAIL: " failure "`n", "**")
        ExitApp(227)
    }
    ; The compiled GUI may have no console. The exit code carries the result.
    try FileAppend("PASS: per-character AutoReconnect survives saving and reloading in both directions.`n", "*")
    ExitApp(0)
}

; Noninteractive compiled-host probe. Verify native expansion progress can
; resolve its actual UI functions without starting any window or game.
CheckExpansionProgressBindings()
{
    global ButtonFaces, PatchFrame
    for index, name in ["CaptureInterfaceFrame", "AddStyledButton",
        "DestroyBookControl", "ReleaseCapturedInterfaceFrame",
        "PaintButtonNow", "UpdateExpansionLoadingProgress",
        "UploadExpansionFromFile"]
    {
        try callback := %name%
        catch
            ExitApp(100 + index)
        if !HasMethod(callback, "Call")
            ExitApp(120 + index)
    }
    ; The real installer callback must leave the Static window caption
    ; alone and ignore duplicate worker polls. The probe needs no window.
    try
    {
        probePanel := {Hwnd: 0, Text: "Initial caption"}
        PatchFrame := {Panel: probePanel}
        ButtonFaces[0] := {Progress: 0}
        if !UpdatePatchProgress("Installing", 37)
            || UpdatePatchProgress("Installing", 37)
            || !UpdatePatchProgress("Verifying", 37)
            || !UpdatePatchProgress("Verifying", 45)
            || Abs(ButtonFaces[0].Progress - 0.45) > 0.0001
            || ButtonFaces[0].ProgressText != "Verifying (45%)"
            || probePanel.Text != "Initial caption"
            ExitApp(93)
    }
    catch
        ExitApp(94)
    finally
    {
        ButtonFaces.Delete(0)
        PatchFrame := 0
    }
    ExitApp(0)
}

; CI-only Windows GUI smoke test: exercise the same real screenshot cover,
; native card, custom Cancel button and protected renderer as first enable.
; No Discord, user game files or installer are started.
CheckExpansionProgressWindow()
{
    global LauncherGui, ExpansionAutoProgressFrame, ExpansionAutoCancelButton, LauncherLogFile
    LauncherGui := Gui("-Caption -Border", "Native Expansion download smoke")
    LauncherGui.BackColor := "1B140B"
    LauncherGui.Add("Text", "x20 y20 w500 h50", "Disposable launcher window")
    LauncherGui.Show("w960 h720")
    ; Real launcher buttons initialize this painter before first enable.
    ; Without it a synthetic window correctly raises UnsetError, which is
    ; a test-harness setup fault rather than the download-window defect.
    InitButtonPainter()
    ; Match the real flow: a cloaked owned Discord discovery window exists
    ; before the native download progress overlay is constructed.
    probeDialog := Gui("+Owner" LauncherGui.Hwnd " -MaximizeBox -MinimizeBox", "tes3np")
    probeDialog.BackColor := "1B140B"
    probeDialog.ThemedButtonBackground := 0xFF1B140B
    probeButton := AddStyledButton(probeDialog, 10, 10, 180, 38, "Repair / Install ZIP", (*) => 0)
    TES3MPExpansionCloakDialog(probeDialog, true)
    probeDialog.Show("w660 h627")
    try
    {
        CheckSolidButtonBackdrop(probeButton, 0x0B141B)
        DestroyBookControl(probeButton)
        if !TES3MPExpansionBeginNativeProgress()
            throw Error("Native progress card creation returned false.")
        if !IsObject(ExpansionAutoProgressFrame)
            || !IsObject(ExpansionAutoCancelButton)
            || !DllCall("IsWindowVisible", "Ptr", ExpansionAutoCancelButton.Hwnd)
            throw Error("Native Cancel button or card is not visible.")
        CheckSolidButtonBackdrop(ExpansionAutoCancelButton, 0x071016)
        TES3MPExpansionUpdateNativeProgress("Downloading Expansion Pack... 27%", 27)
        TES3MPExpansionUpdateNativeProgress("Downloading Expansion Pack... 65%", 65)
        CheckSolidButtonBackdrop(ExpansionAutoCancelButton, 0x071016)
        TES3MPExpansionEndNativeProgress()
        FileAppend("PASS: native Expansion progress card and cancel UI" Chr(10), "*")
        CheckGameRecoveryNoticeWindow()
    }
    catch Error as err
    {
        ; Print only the type and first-party stage, never a path or secret.
        FileAppend("FAIL: native Expansion progress - " Type(err) Chr(10), "*")
        try
        {
            if FileExist(LauncherLogFile)
            {
                lines := StrSplit(FileRead(LauncherLogFile, "UTF-8"), Chr(10))
                count := 0
                for index, item in lines
                {
                    if InStr(item, "EXPANSION | Native")
                    {
                        FileAppend("DIAGNOSTIC: " Trim(item) Chr(10), "*")
                        count += 1
                        if count > 8
                            break
                    }
                }
            }
        }
        try TES3MPExpansionEndNativeProgress()
        ExitApp(181)
    }
    ExitApp(0)
}

CheckSolidSurfaceButtonFixtures()
{
    ; Resource-aware menu smoke also checks these surfaces without a live download.
    for colors in [[0xFF161007, 0x071016], [0xFF1B140B, 0x0B141B]]
    {
        fixtureGui := Gui("-Caption -Border -DPIScale")
        try
        {
            fixtureGui.ThemedButtonBackground := colors[1]
            button := AddStyledButton(fixtureGui, 10, 10, 160, 38, "Cancel", (*) => 0)
            fixtureGui.Show("Hide w180 h58")
            CheckSolidButtonBackdrop(button, colors[2])
            button.Enabled := false
            CheckSolidButtonBackdrop(button, colors[2])
            button.Enabled := true
            CheckSolidButtonBackdrop(button, colors[2])
        }
        finally fixtureGui.Destroy()
    }
}

CheckSolidButtonBackdrop(button, expected)
{
    rect := Buffer(16, 0)
    if !DllCall("GetClientRect", "Ptr", button.Hwnd, "Ptr", rect)
        throw Error("Could not measure solid-surface button.")
    width := NumGet(rect, 8, "Int"), height := NumGet(rect, 12, "Int")
    screen := 0, dc := 0, bitmap := 0, previous := 0
    try
    {
        screen := DllCall("GetDC", "Ptr", 0, "Ptr")
        dc := DllCall("CreateCompatibleDC", "Ptr", screen, "Ptr")
        bitmap := DllCall("CreateCompatibleBitmap", "Ptr", screen, "Int", width, "Int", height, "Ptr")
        if !screen || !dc || !bitmap
            throw Error("Could not allocate solid-surface button fixture.")
        previous := DllCall("SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !previous || previous = -1
            throw Error("Could not select solid-surface button fixture.")
        PaintButtonToDC(button.Hwnd, dc)
        for point in [[0, 0], [width - 1, 0], [0, height - 1], [width - 1, height - 1]]
        {
            actual := DllCall("GetPixel", "Ptr", dc, "Int", point[1], "Int", point[2], "UInt")
            if !ButtonArtworkPixelNear(actual, expected)
                throw Error("Solid-surface button corner mismatch: " Format("{:06X} / {:06X}", actual, expected))
        }
    }
    finally
    {
        if previous && previous != -1
            DllCall("SelectObject", "Ptr", dc, "Ptr", previous)
        if bitmap
            DllCall("DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("DeleteDC", "Ptr", dc)
        if screen
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
    }
}

; Exercise the real notice and targeted cancellation without a game, network,
; saved credentials or a launcher rebuild of the running user profile.
CheckGameRecoveryNoticeWindow()
{
    global TES3NPRecoveryQueue, GameRecoveryNotice, ButtonFaces, Client
    original := TES3NPRecoveryQueue
    first := {State: "Recovering", Link: 0, Profile: 0, AllowRecovery: true,
        CharacterLabel: "Recovery fixture one", Due: 15000}
    second := {State: "Recovering", Link: 0, Profile: 0, AllowRecovery: true,
        CharacterLabel: "Recovery fixture two", Due: 15000}
    TES3NPRecoveryQueue := Map(first, first, second, second)
    try
    {
        if GameRecoveryNoticeStatus() != "Waiting for game client..."
            throw Error("Recovery notice status copy is incorrect.")
        target := GameRecoveryNoticeTarget()
        other := target == first ? second : first
        UpdateGameRecoveryNotice(target, "Waiting for game client...")
        if !IsObject(GameRecoveryNotice) || !DllCall("IsWindowVisible", "Ptr", GameRecoveryNotice.Panel.Hwnd)
            || !DllCall("IsWindowVisible", "Ptr", GameRecoveryNotice.Button.Hwnd)
            || !ButtonFaces.Has(GameRecoveryNotice.Button.Hwnd)
            throw Error("Recovery notice or Cancel button is missing.")
        handle := GameRecoveryNotice.Panel.Hwnd
        buttonHandle := GameRecoveryNotice.Button.Hwnd
        GameRecoveryNotice.Track.GetPos(&tx, &ty, &tw, &th)
        GameRecoveryNotice.Bar.GetPos(&bx, &by, &bw, &bh)
        if bx < tx || bx + bw > tx + tw || by != ty || bh != th || bw >= tw
            throw Error("Recovery wait segment is outside its track.")
        UpdateGameRecoveryNotice(target, "Waiting for game client...")
        if GameRecoveryNotice.Panel.Hwnd != handle || GameRecoveryNotice.Status.Text != "Waiting for game client..."
            throw Error("Recovery notice did not update in place.")
        target.RecoveryNoticeHandedOff := true
        RefreshGameRecoveryNotice()
        if IsObject(GameRecoveryNoticeTarget()) || IsObject(GameRecoveryNotice)
            || DllCall("IsWindow", "Ptr", handle) || ButtonFaces.Has(buttonHandle)
            throw Error("Recovery notice survived preflight handoff.")
        CancelGameRecoveryNotice(target)
        if !TES3NPRecoveryQueue.Has(target) || !target.AllowRecovery
            throw Error("Stale cancel interrupted preflight handoff.")
        target.RecoveryNoticeHandedOff := false
        UpdateGameRecoveryNotice(target, "Waiting for game client...")
        handle := GameRecoveryNotice.Panel.Hwnd
        buttonHandle := GameRecoveryNotice.Button.Hwnd
        Client.Enabled := true
        try
        {
            RefreshGameRecoveryNotice()
            if IsObject(GameRecoveryNoticeTarget()) || IsObject(GameRecoveryNotice)
                throw Error("Recovery notice survived login handoff.")
        }
        finally Client.Enabled := false
        UpdateGameRecoveryNotice(target, "Waiting for game client...")
        handle := GameRecoveryNotice.Panel.Hwnd
        buttonHandle := GameRecoveryNotice.Button.Hwnd
        CancelGameRecoveryNotice(target)
        if TES3NPRecoveryQueue.Has(target) || target.State != "Ended" || target.AllowRecovery
            || !TES3NPRecoveryQueue.Has(other) || !other.AllowRecovery || ButtonFaces.Has(buttonHandle)
            || DllCall("IsWindow", "Ptr", handle)
            throw Error("Targeted cancellation affected the wrong record or leaked the card.")
        CancelGameRecoveryNotice(target)
        if !TES3NPRecoveryQueue.Has(other)
            throw Error("Stale cancel affected another recovery.")
        CancelGameRecoveryNotice(other)
        if TES3NPRecoveryQueue.Count || IsObject(GameRecoveryNotice)
            throw Error("Recovery notice did not clean up after final cancellation.")
        FileAppend("PASS: native recovery notice and targeted cancel" Chr(10), "*")
    }
    finally
    {
        SetTimer(RefreshGameRecoveryNotice, 0)
        DisposeGameRecoveryNotice()
        TES3NPRecoveryQueue := original
    }
}

; Windows-only page presentation smoke: verify DWM really retains a
; staged native GUI out of desktop composition until its paint is complete.
; This uses a disposable window, not launcher profiles, Discord or files.
CheckPageCompositor()
{
    testWindow := Gui("-Caption -Border", "TES3NP staged page smoke")
    testWindow.Add("Text", "x12 y12 w255 h35", "Paint-ready test page")
    if !SetPageCompositorCloak(testWindow, true)
        ExitApp(191)
    ; Reproduce Settings' exact hidden + DWM-cloaked color-key setup. AHK
    ; WinSetTransColor by window title failed in this state; by-HWND must work.
    testWindow.Show("Hide w280 h90")
    if !SetPageColorKey(testWindow, 0x010101)
        ExitApp(195)
    colorKey := Buffer(4, 0), colorAlpha := Buffer(1, 0), colorFlags := Buffer(4, 0)
    if !DllCall("GetLayeredWindowAttributes", "Ptr", testWindow.Hwnd,
        "Ptr", colorKey, "Ptr", colorAlpha, "Ptr", colorFlags, "Int")
        || NumGet(colorKey, 0, "UInt") != 0x010101
        || NumGet(colorFlags, 0, "UInt") != 1
        ExitApp(196)
    testWindow.Show()
    before := Buffer(4, 0)
    if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", testWindow.Hwnd,
        "UInt", 14, "Ptr", before, "UInt", 4, "Int") != 0
        || NumGet(before, 0, "Int") = 0
        ExitApp(192)
    RevealPaintedPage(testWindow)
    after := Buffer(4, 0)
    if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", testWindow.Hwnd,
        "UInt", 14, "Ptr", after, "UInt", 4, "Int") != 0
        || NumGet(after, 0, "Int") != 0
        ExitApp(193)
    if !DllCall("IsWindowVisible", "Ptr", testWindow.Hwnd)
        ExitApp(194)
    FileAppend("PASS: staged page hidden until native paint and then revealed" Chr(10), "*")
    testWindow.Destroy()
    ExitApp(0)
}

; CI-only fast return check: the full launcher is already visible beneath
; its owned Character Book. Closing the book must not repaint all registered
; themed controls or synchronously rebuild the parent menu.
CheckCachedCharacterReturn()
{
    global LauncherGui, LauncherScale, LauncherScaleMode, LauncherRequestedScale
    global LauncherCachedScale, LauncherControlLayout, LauncherCachedLayoutCount, ButtonFaces
    LauncherGui := Gui("-Caption -Border", "Cached return smoke")
    LauncherGui.Show("w560 h350")
    LauncherRequestedScale := 100
    LauncherScaleMode := "Manual"
    LauncherCachedScale := 100
    LauncherScale := LauncherCachedScale := GetLauncherPlacement().Scale
    LauncherControlLayout := Map()
    LauncherCachedLayoutCount := 0
    ; If ShowLauncherWindow accidentally invokes RepaintMenuButtons, its
    ; stale-handle sweep deletes this marker. The fast branch must not do so.
    probeHandle := 0x7E5A01
    ButtonFaces[probeHandle] := {State: "probe"}
    probeBook := Gui("+Owner" LauncherGui.Hwnd " -Caption -Border", "Book")
    probeBook.Show("w220 h160")
    began := A_TickCount
    ShowLauncherWindow(true)
    probeBook.Hide()
    elapsed := A_TickCount - began
    if !ButtonFaces.Has(probeHandle)
        ExitApp(201)
    if !DllCall("IsWindowVisible", "Ptr", LauncherGui.Hwnd)
        || DllCall("IsWindowVisible", "Ptr", probeBook.Hwnd)
        ExitApp(202)
    if elapsed >= 750
        ExitApp(203)
    ButtonFaces.Delete(probeHandle)
    FileAppend("PASS: cached Character Book return avoids global repaint" Chr(10), "*")
    ExitApp(0)
}

; Exercise owner-relative positioning, monitor bounds, and scaled font cleanup.
; This runner measures named fixture groups without changing any assertion.
; Keep its receipt local to the caller; never record window contents or paths.
WriteMenuSmokeProgress(line)
{
    try FileAppend(line Chr(10), "*")
    if A_Args.Length >= 2 && (A_Args[1] = "--check-owned-menu-scaling" || A_Args[1] = "--check-trainer-gui" || A_Args[1] = "--check-extension-review-input")
        try FileAppend(line Chr(10), A_Args[2], "UTF-8-RAW")
}

RunMenuSmokeCase(name, action, failure := "")
{
    WriteMenuSmokeProgress("TEST | " name " | START")
    began := A_TickCount
    try
    {
        if failure != ""
        {
            if !action.Call()
                throw Error(failure)
        }
        else
        {
            action.Call()
        }
        WriteMenuSmokeProgress("TEST | " name " | PASS | " (A_TickCount - began) " ms")
    }
    catch as err
    {
        WriteMenuSmokeProgress("TEST | " name " | FAIL | " (A_TickCount - began) " ms")
        throw err
    }
}

CheckOwnedMenuScaling()
{
    global LauncherScale, LauncherGui
    LauncherScale := 60
    LauncherGui := Gui("-Caption -Border", "Owned menu placement smoke")
    primary := MonitorGetPrimary()
    MonitorGetWorkArea(primary, &ml, &mt, &mr, &mb)
    ox := ml + 100, oy := mt + 90
    LauncherGui.Show("Hide x" ox " y" oy " w560 h425")
    child := Gui("+Owner" LauncherGui.Hwnd " -Caption -Border", "Child menu")
    child.SetFont("s12", LauncherThemeFont())
    label := child.Add("Text", "x20 y25 w210 h30", "Scaled menu")
    button := child.Add("Button", "x30 y95 w160 h40", "Test")
    try
    {
        ; These fixtures measure actual controls or private GDI pixels, not
        ; the composed desktop. Do not keep a blank launcher on screen.
        WriteMenuSmokeProgress("PHASE | Hidden native controls and memory rendering")
        LauncherScale := 100
        RunMenuSmokeCase("Launcher face reuse", () => CheckLauncherFaceReuse())
        RunMenuSmokeCase("Launcher button state rendering", () => CheckLauncherButtonStateRendering())
        RunMenuSmokeCase("Character Book face reuse", () => CheckCharacterBookFaceReuse())
        RunMenuSmokeCase("Information card fit", () => CheckPlayTogetherInfoCardFit())
        RunMenuSmokeCase("Full-page event artwork", () => CheckLauncherFullPageEventArtwork())
        RunMenuSmokeCase("Accessibility and measured layout", () => CheckInterfaceTextAccessibility())
        RunMenuSmokeCase("Official extension catalog layout", () => CheckOfficialCatalogBookLayout())
        RunMenuSmokeCase("Parchment and feedback pixels", () => CheckLiveControlPresentation())
        RunMenuSmokeCase("Native panel change detection", () => CheckNativePanelPresentationChanges())
        RunMenuSmokeCase("Disposed update callbacks", () => CheckUpdateNoteCallbackLifetime())
        RunMenuSmokeCase("Ordered list geometry and actions", () => CheckNativeMacroListWindow(),
            "Native ordered-list editor geometry or actions failed.")
        if DllCall("IsWindowVisible", "Ptr", LauncherGui.Hwnd)
            || DllCall("IsWindowVisible", "Ptr", child.Hwnd)
            throw Error("Hidden menu fixture phase exposed the placement windows.")

        ; Placement assertions need HWND geometry, not an activated owner.
        ; Only show the pair for the existing visibility assertion.
        LauncherScale := 60
        WriteMenuSmokeProgress("PHASE | Native window geometry")
        WriteMenuSmokeProgress("TEST | Owned menu placement and font lifetime | START")
        placementBegan := A_TickCount
        for percent in [50, 60, 70, 80, 90, 100]
        {
            LauncherScale := percent
            scale := GetOwnedMenuScale()
            ScaleOwnedMenuContent(child, scale)
            child.Show("Hide w" Round(400 * scale) " h" Round(250 * scale))
            if !PositionOwnedMenuAtParent(child, LauncherGui)
                ExitApp(211)
            label.GetPos(&lx, &ly, &lw, &lh)
            button.GetPos(&bx, &by, &bw, &bh)
            if Abs(lx - Round(20 * scale)) > 1
                || Abs(lw - Round(210 * scale)) > 1
                || Abs(bx - Round(30 * scale)) > 1
                || Abs(bw - Round(160 * scale)) > 1
                ExitApp(212)
            parentRect := Buffer(16, 0), childRect := Buffer(16, 0)
            DllCall("GetWindowRect", "Ptr", LauncherGui.Hwnd, "Ptr", parentRect)
            DllCall("GetWindowRect", "Ptr", child.Hwnd, "Ptr", childRect)
            parentCenterX := (NumGet(parentRect, 0, "Int") + NumGet(parentRect, 8, "Int")) / 2
            parentCenterY := (NumGet(parentRect, 4, "Int") + NumGet(parentRect, 12, "Int")) / 2
            childCenterX := (NumGet(childRect, 0, "Int") + NumGet(childRect, 8, "Int")) / 2
            childCenterY := (NumGet(childRect, 4, "Int") + NumGet(childRect, 12, "Int")) / 2
            if Abs(parentCenterX - childCenterX) > 2
                || Abs(parentCenterY - childCenterY) > 2
                ExitApp(213)
        }
        ; Move the parent AFTER constructing the child. Reposition must use
        ; the new owner rectangle and never its original desktop coordinates.
        DllCall("SetWindowPos", "Ptr", LauncherGui.Hwnd, "Ptr", 0,
            "Int", ox + 70, "Int", oy + 55,
            "Int", 0, "Int", 0, "UInt", 0x0015)
        if !PositionOwnedMenuAtParent(child, LauncherGui)
            ExitApp(214)
        movedRect := Buffer(16, 0)
        DllCall("GetWindowRect", "Ptr", child.Hwnd, "Ptr", movedRect)
        if Abs(NumGet(movedRect, 0, "Int") - NumGet(childRect, 0, "Int") - 70) > 2
            || Abs(NumGet(movedRect, 4, "Int") - NumGet(childRect, 4, "Int") - 55) > 2
            ExitApp(215)
        ; Test an owner moved to the visible right/bottom edge. Child must
        ; remain inside the OWNER monitor work area rather than opening in
        ; an unrelated desktop coordinate space.
        DllCall("SetWindowPos", "Ptr", LauncherGui.Hwnd, "Ptr", 0,
            "Int", mr - 280, "Int", mb - 280,
            "Int", 0, "Int", 0, "UInt", 0x0015)
        if !PositionOwnedMenuAtParent(child, LauncherGui)
            ExitApp(218)
        edgeRect := Buffer(16, 0)
        DllCall("GetWindowRect", "Ptr", child.Hwnd, "Ptr", edgeRect)
        if NumGet(edgeRect, 0, "Int") < ml
            || NumGet(edgeRect, 4, "Int") < mt
            || NumGet(edgeRect, 8, "Int") > mr
            || NumGet(edgeRect, 12, "Int") > mb
            ExitApp(219)
        LauncherGui.Show("NA")
        child.Show("NA")
        if !DllCall("IsWindowVisible", "Ptr", child.Hwnd)
            ExitApp(216)
        fonts := child.OwnedGeneratedFonts.Clone()
        if !fonts.Length
            ExitApp(220)
        fontDefinition := Buffer(92, 0) ; LOGFONTW
        for font in fonts
            if DllCall("gdi32\GetObjectW", "Ptr", font,
                "Int", fontDefinition.Size, "Ptr", fontDefinition, "Int") != fontDefinition.Size
                ExitApp(220)
        DestroyScaledMenu(child)
        ; GDI can batch deletions. Check handle lifetime after the batch has completed.
        if !DllCall("gdi32\GdiFlush", "Int")
        {
            try FileAppend("FAIL: GDI batch failed while releasing generated menu fonts." Chr(10), "**")
            ExitApp(221)
        }
        for font in fonts
        {
            ; Query the font's data so a stale type alone cannot report a leak.
            if DllCall("gdi32\GetObjectW", "Ptr", font,
                "Int", fontDefinition.Size, "Ptr", fontDefinition, "Int")
            {
                try FileAppend("FAIL: generated menu font data is still readable after destruction and GDI flush." Chr(10), "**")
                ExitApp(221)
            }
        }
        WriteMenuSmokeProgress("TEST | Owned menu placement and font lifetime | PASS | " (A_TickCount - placementBegan) " ms")
        ; Real presentation, capture and modal action tests keep their normal
        ; Windows behavior. Group them here; never cloak or hide a surface
        ; whose visibility/desktop pixels are part of the assertion.
        WriteMenuSmokeProgress("PHASE | Real desktop and modal regression")
        RunMenuSmokeCase("Map shell ownership and movement", () => CheckLauncherMapShell())
        RunMenuSmokeCase("Display refresh and Release Notes", () => CheckDisplaySettingsAndReleaseNotes())
        LauncherGui.Hide()
        RunMenuSmokeCase("Native list instance editor", () => CheckNativeListV2Window(),
            "Native list instance editor geometry or actions failed.")
        RunMenuSmokeCase("Reset native resource release", () => CheckResetPresentationRelease())
        ; A compiled GUI launch can lack console streams. Preserve the real result.
        try FileAppend("PASS: menus follow moved owner, stay onscreen, scale 50-100 percent and release generated fonts" Chr(10), "*")
    }
    catch Error as err
    {
        detail := Format("FAIL: owned menu scale/position - {} in {} at line {}: {}`n", Type(err), err.What, err.Line, SanitizeDiagnosticText(err.Message))
        try FileAppend(detail, "**")
        ; The GUI-subsystem executable may lack usable stderr. The build owns
        ; this disposable receipt and prints it before reporting code 217.
        if A_Args.Length >= 2 && A_Args[1] = "--check-owned-menu-scaling"
            try FileAppend(detail, A_Args[2], "UTF-8-RAW")
        ExitApp(217)
    }
    ; Exit code alone does not prove all native callbacks completed.
    WriteMenuSmokeProgress("COMPLETE | Compiled menu smoke test")
    ExitApp(0)
}

; All launcher-owned native copy must observe Normal / Large / Extra Large,
; including nonbutton labels and the cached character book. Compare actual
; LOGFONT handles and keep the UI geometry unchanged.
NativeInterfaceFontHeight(control)
{
    font := DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x0031,
        "Ptr", 0, "Ptr", 0, "Ptr")
    definition := Buffer(92, 0)
    if !font || DllCall("gdi32\GetObjectW", "Ptr", font, "Int",
        definition.Size, "Ptr", definition, "Int") < 92
        throw Error("Native control font was not readable.")
    return Abs(NumGet(definition, 0, "Int"))
}


; Native, pure layout preflight: verify the exact baseline and overflow
; condition that the previous partial Character Book reflow got wrong.
CheckAccessibleLayoutPreflight()
{
    rows := {Id: "character-rows", Height: 257, GapAfter: 8}
    add := {Id: "add-character", Height: 30, GapAfter: 8}
    export := {Id: "export-character-list", Height: 30, MinimumTop: 540, GapAfter: 5}
    reset := {Id: "reset-character-list", Height: 30}
    baseline := PlanAccessibleVerticalStack([
        {Id: "full-description", Height: 81, GapAfter: 3}, rows, add, export, reset], 80, 605)
    if !baseline.Feasible || baseline.Items[1].Top != 80
        || baseline.Items[2].Top != 164 || baseline.Items[3].Top != 429
        || baseline.Items[4].Top != 540 || baseline.Items[5].Top != 575
        throw Error("Baseline Character Book layout planning changed.")
    Loop 10
    {
        count := A_Index
        if NormalCharacterAddY(count, false) != 164 + Min(count, 6) * 56
            throw Error("Add character did not follow the visible row count.")
    }
    if NormalCharacterAddY(0, false) != 202 || NormalCharacterAddY(10, true) != 500
        throw Error("Empty or full character list Add anchor changed.")
    for count in [0, 1, 6, 10, 1, 0]
        if NormalCharacterAddWidth(count) != (count ? 120 : 370)
            throw Error("Add character width did not follow the empty/populated state.")
    enlarged := PlanAccessibleVerticalStack([
        {Id: "full-description", Height: 220, GapAfter: 3}, rows, add, export, reset], 80, 605)
    if enlarged.Feasible || enlarged.Overflow <= 0
        throw Error("Infeasible enlarged Character Book geometry was accepted.")
    restored := PlanAccessibleVerticalStack([
        {Id: "full-description", Height: 81, GapAfter: 3}, rows, add, export, reset], 80, 605)
    if !restored.Feasible || restored.Items[2].Top != baseline.Items[2].Top
        throw Error("Normal layout did not restore its original geometry.")
    completeButtons := [
        {Id: "Play", TextWidth: 28, TextHeight: 16,
            MinimumWidth: 55, MinimumHeight: 22, PaddingX: 6},
        {Id: "Edit", TextWidth: 25, TextHeight: 16,
            MinimumWidth: 60, MinimumHeight: 22, PaddingX: 6},
        {Id: "Remove", TextWidth: 53, TextHeight: 16,
            MinimumWidth: 75, MinimumHeight: 22, PaddingX: 6}]
    normalFlow := PlanAccessibleMeasuredControlFlow(
        completeButtons, 240, 164, 200, 5, 8)
    if !normalFlow.Feasible || normalFlow.NeededBottom != 186
        || normalFlow.Items[3].Y != 164
        throw Error("Normal controls did not preserve one-row layout.")
    largeFlow := PlanAccessibleMeasuredControlFlow([
        {Id: "Play", TextWidth: 49, TextHeight: 25,
            MinimumWidth: 55, MinimumHeight: 22, PaddingX: 6},
        {Id: "Edit", TextWidth: 48, TextHeight: 25,
            MinimumWidth: 60, MinimumHeight: 22, PaddingX: 6},
        {Id: "Remove", TextWidth: 96, TextHeight: 25,
            MinimumWidth: 75, MinimumHeight: 22, PaddingX: 6}
    ], 240, 164, 200, 5, 8)
    if !largeFlow.Feasible || largeFlow.Items[3].Y <= 164
        || largeFlow.Items[3].Width < 108
        throw Error("Complete large-font button text did not flow into a second row.")
    noHorizontalRoom := PlanAccessibleMeasuredControlFlow([
        {Id: "Expansion Pack: Enabled", TextWidth: 480, TextHeight: 26,
            MinimumWidth: 120, MinimumHeight: 30, PaddingX: 12}
    ], 45, 60, 264)
    if noHorizontalRoom.Feasible || noHorizontalRoom.Items.Length
        throw Error("Oversized main-launcher label was clipped rather than rejected.")
    alignedControls := ValidateAccessibleControlRectangles([
        {Id: "name", X: 95, Y: 164, Width: 140, Height: 23},
        {Id: "play", X: 240, Y: 164, Width: 55, Height: 22},
        {Id: "edit", X: 300, Y: 164, Width: 60, Height: 22},
        {Id: "remove", X: 365, Y: 164, Width: 75, Height: 22}], 960, 650)
    if !alignedControls.Feasible
        throw Error("Approved Normal Character Book controls were considered overlapping.")
    collision := ValidateAccessibleControlRectangles([
        {Id: "play", X: 240, Y: 164, Width: 55, Height: 22},
        {Id: "edit", X: 250, Y: 164, Width: 60, Height: 22}], 960, 650)
    if collision.Feasible
        throw Error("Dynamic hit-target collision was not detected.")
    tooWide := ValidateAccessibleControlRectangles([
        {Id: "name", X: 900, Y: 164, Width: 140, Height: 23}], 960, 650)
    if tooWide.Feasible
        throw Error("Text-aware layout accepted an off-parent control.")
    ; Disposable native controls prove a rejected plan never partially moves
    ; hit targets, a valid plan moves together, and Normal restores exactly.
    sandbox := Gui("-DPIScale")
    try
    {
        first := sandbox.Add("Text", "x10 y10 w65 h22", "One")
        second := sandbox.Add("Text", "x100 y10 w65 h22", "Two")
        incompletePlan := ApplyAccessibleControlLayout(sandbox, [
            {Id: "first", Control: first, X: 20, Y: 48, Width: 65, Height: 22}
        ], 300, 200)
        if incompletePlan.Applied
            throw Error("Unvalidated layout transaction moved a native control.")
        collisionPlan := ApplyAccessibleControlLayout(sandbox, [
            {Id: "first", Control: first, X: 30, Y: 40, Width: 65, Height: 22},
            {Id: "second", Control: second, X: 45, Y: 40, Width: 65, Height: 22}
        ], 300, 200, true)
        if collisionPlan.Applied
            throw Error("Rejected dynamic layout unexpectedly moved native controls.")
        first.GetPos(&bx, &by, &bw, &bh)
        if bx != 10 || by != 10 || bw != 65 || bh != 22
            throw Error("Rejected layout did not preserve its original native controls.")
        movePlan := ApplyAccessibleControlLayout(sandbox, [
            {Id: "first", Control: first, X: 20, Y: 48, Width: 65, Height: 22},
            {Id: "second", Control: second, X: 100, Y: 48, Width: 65, Height: 22}
        ], 300, 200, true)
        if !movePlan.Applied
            throw Error("Feasible native control layout did not apply.")
        second.GetPos(&mx, &my, &mw, &mh)
        if mx != 100 || my != 48
            throw Error("Native controls did not move as one validated group.")
        resetPlan := ApplyAccessibleControlLayout(sandbox, [
            {Id: "first", Control: first, X: 10, Y: 10, Width: 65, Height: 22},
            {Id: "second", Control: second, X: 100, Y: 10, Width: 65, Height: 22}
        ], 300, 200, true)
        if !resetPlan.Applied
            throw Error("Returning to Normal did not restore layout targets.")
        first.GetPos(&rx, &ry, &rw, &rh)
        if rx != 10 || ry != 10 || rw != 65 || rh != 22
            throw Error("Normal did not restore the exact original control rectangle.")
    }
    finally sandbox.Destroy()

    normalBook := PlanAccessibleBookGeometry(70, 40, 23, 62, 1920, 1080)
    if !normalBook.Feasible || normalBook.Height != 650
        || normalBook.CharacterTop != 164 || normalBook.MacroTop != 145
        || normalBook.FooterTop != 575
        throw Error("Complete normal two-column Book baseline changed.")
    largeBook := PlanAccessibleBookGeometry(220, 72, 23, 62, 1920, 1080)
    if !largeBook.Feasible || largeBook.Height <= 650
        || !largeBook.RequiresArtworkExtension
        || normalBook.RequiresArtworkExtension
        || largeBook.CharacterTop <= normalBook.CharacterTop
        || largeBook.FooterTop <= normalBook.FooterTop
        throw Error("Whole-book Large reflow did not reserve enough parent/artwork space.")
    noSpace := PlanAccessibleBookGeometry(220, 72, 23, 62, 960, 650)
    if noSpace.Feasible || noSpace.Height != 0
        throw Error("Oversized Character Book produced a partial screen layout.")
    biggerRows := PlanAccessibleBookGeometry(70, 40, 38, 130, 1920, 1080)
    if !biggerRows.Feasible || biggerRows.CharacterPitch <= normalBook.CharacterPitch
        || biggerRows.MacroPitch <= normalBook.MacroPitch
        throw Error("Measured larger row fonts were not given extra spacing.")
    emptyState := PlanAccessibleBookGeometry(70, 40, 23, 62, 1920, 1080, 0, 0)
    if !emptyState.Feasible || emptyState.AddTop != 164
        || emptyState.ImportTop != 199 || emptyState.WipeTop != 0
        throw Error("Empty Book Add/Import layout does not match the approved baseline.")
    fullState := PlanAccessibleBookGeometry(70, 40, 23, 62,
        1920, 1080, 10, 4, true)
    if !fullState.Feasible || fullState.NoticeTop != 429
        || fullState.WipeTop != 577
        throw Error("Full Character Book warning/Wipe layout changed.")
    enlargedFull := PlanAccessibleBookGeometry(220, 72, 38, 130,
        1920, 1080, 10, 4, true)
    if !enlargedFull.Feasible
        || enlargedFull.NoticeTop < enlargedFull.CharacterBottom + 8
        || enlargedFull.AddTop < enlargedFull.NoticeBottom + 10
        || enlargedFull.FooterTop < enlargedFull.AddTop + 35
        throw Error("Enlarged character warning intersects rows or Add/Close actions.")
    halfScale := PlanAccessibleBookGeometry(220, 72, 38, 130,
        520, 490, 10, 4, false, 0.5, 1.0)
    if !halfScale.Feasible || halfScale.Height <= 650
        throw Error("Half-scale launcher failed to preserve full logical text layout.")
    dpiBalanced := PlanAccessibleBookGeometry(70, 40, 23, 62,
        960, 650, 10, 4, false, 0.5, 2.0)
    if !dpiBalanced.Feasible || dpiBalanced.CharacterTop != normalBook.CharacterTop
        throw Error("DPI and independent launcher zoom produced different layout anchors.")
    dpiTooBig := PlanAccessibleBookGeometry(70, 40, 23, 62,
        960, 650, 10, 4, false, 1.0, 1.5)
    if dpiTooBig.Feasible || dpiTooBig.Height != 0
        throw Error("Physically oversized book incorrectly accepted by the monitor planner.")
    knownShortNames := PlanAccessibleBookGeometry(70, 40, 23, 62,
        1920, 1080, 10, 4, false, 1.0, 1.0, 110, 100)
    if !knownShortNames.Feasible || knownShortNames.LiveApplicationReady
        throw Error("Unmeasured button metrics were accepted as live-ready.")
    fullyValidated := PlanAccessibleBookGeometry(70, 40, 23, 62,
        1920, 1080, 10, 4, false, 1.0, 1.0, 110, 100, true, true)
    if !fullyValidated.Feasible || !fullyValidated.LiveApplicationReady
        throw Error("Complete synthetic native validation could not pass preflight.")
    missingArtwork := PlanAccessibleBookGeometry(70, 40, 23, 62,
        1920, 1080, 10, 4, false, 1.0, 1.0, 110, 100, true, false)
    if missingArtwork.LiveApplicationReady
        throw Error("Unapproved parchment artwork passed live readiness gate.")
    unknownNames := PlanAccessibleBookGeometry(70, 40, 23, 62, 1920, 1080)
    if unknownNames.LiveApplicationReady
        throw Error("Unmeasured Book names were incorrectly approved for live layout.")
    clippedNames := PlanAccessibleBookGeometry(70, 40, 23, 62,
        1920, 1080, 10, 4, false, 1.0, 1.0, 215, 165)
    if clippedNames.LiveApplicationReady || !clippedNames.RequiresHorizontalReflow
        throw Error("Native Book silently accepted truncated character/macro names.")
    enlargedNames := PlanAccessibleBookGeometry(220, 72, 38, 130,
        1920, 1080, 10, 4, false, 1.0, 1.0, 110, 100)
    if enlargedNames.LiveApplicationReady || !enlargedNames.RequiresArtworkExtension
        throw Error("Native Book approved vertically stretched parchment artwork.")
    normalAgain := PlanAccessibleBookGeometry(70, 40, 23, 62, 1920, 1080)
    if normalAgain.Height != normalBook.Height
        || normalAgain.CharacterTop != normalBook.CharacterTop
        || normalAgain.MacroTop != normalBook.MacroTop
        throw Error("Whole-book layout did not restore its normal anchors.")
}


; Measure real, unchanged Character/Macro copy using the chosen Windows font.
; This is a disposable GUI: it cannot move the actual cached Character Book.
; Never claim a full-view pass merely because a text string was measurable.
CheckMeasuredAccessibleBookPreflight()
{
    global AccessibilityTextSize
    previousMode := AccessibilityTextSize
    fullDescription := "This is a list of all your characters. You can add, edit, or delete your character details at any time. Please note that adding, editing, and deleting characters on this list does not impact them in-game!"
    macroCopy := "Extensions are small programs that enhance the launcher's functionality and improve your productivity in-game. Visit the Extension Browser to browse and install officially supported extensions directly from the launcher."
    heights := [], plans := [], nameWidths := [], macroNameWidths := []
    try
    {
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            probe := CreateAccessibleLayoutGui()
            try
            {
                SetAccessibleTextFont(probe, "s11 Norm c241408", LauncherThemeFont())
                description := probe.Add("Text", "x8 y8 w390 h81", fullDescription)
                if MeasureAccessibleWrappedText(description, "", 382) != 0
                    throw Error("Empty native status text should have zero text height.")
                descriptionHeight := MeasureAccessibleWrappedText(description,
                    fullDescription, 382)
                SetAccessibleTextFont(probe, "s11 Norm c241408", LauncherThemeFont())
                macro := probe.Add("Text", "x8 y100 w355 h48", macroCopy)
                macroHeight := MeasureAccessibleWrappedText(macro, macroCopy, 347)
                SetAccessibleTextFont(probe, "s12 Norm c241408", LauncherThemeFont())
                characterName := probe.Add("Text", "x8 y160 w140 h23", "Character Name")
                characterHeight := MeasureAccessibleWrappedText(characterName,
                    "Character Name", 136)
                longNameMetrics := MeasureAccessibleSingleLineText(characterName,
                    "A character name that should not ever be cut off or replaced")
                if longNameMetrics.Width <= 140
                    throw Error("Long-name fixture did not exceed the original fixed name column.")
                nameWidths.Push(longNameMetrics.Width)
                SetAccessibleTextFont(probe, "s12 Norm c241408", LauncherThemeFont())
                macroName := probe.Add("Text", "x8 y205 w125 h22", "Macro Name")
                macroNameHeight := MeasureAccessibleWrappedText(macroName,
                    "Macro Name", 121)
                longMacroMetrics := MeasureAccessibleSingleLineText(macroName,
                    "A long macro name that must retain its complete original text")
                if longMacroMetrics.Width <= 125
                    throw Error("Long Macro Book fixture failed to expose fixed-width truncation.")
                macroNameWidths.Push(longMacroMetrics.Width)
                heights.Push({Description: descriptionHeight, Macro: macroHeight,
                    Character: characterHeight, MacroRow: Max(62, macroNameHeight + 40)})
                plan := PlanAccessibleBookGeometry(descriptionHeight, macroHeight,
                    Max(23, characterHeight), Max(62, macroNameHeight + 40),
                    1920, 1200)
                if !plan.Feasible
                    throw Error(Format("Measured Book preflight rejected {}: logical copy={} macro={} name={} macro name={} required={} DPI={}.",
                        mode, descriptionHeight, macroHeight, characterHeight, macroNameHeight, plan.RequiredHeight, A_ScreenDPI))
                if plan.CharacterTop < 80 + Max(81, descriptionHeight) + 3
                    || plan.MacroTop < 87 + Max(48, macroHeight) + 5
                    throw Error("Measured text overlaps a neighboring row at " mode ".")
                plans.Push(plan)
            }
            finally probe.Destroy()
        }
        if nameWidths[1] >= nameWidths[2] || nameWidths[2] >= nameWidths[3]
            || macroNameWidths[1] >= macroNameWidths[2]
            || macroNameWidths[2] >= macroNameWidths[3]
            throw Error("Large Interface Text failed to increase complete Character/Macro name widths.")
        if heights[1].Description > heights[2].Description
            || heights[2].Description > heights[3].Description
            throw Error("The original Character Book description got smaller at a larger text preference.")
        if plans[3].RequiredHeight < plans[1].RequiredHeight
            throw Error("Larger text reduced the required whole-book height.")
        constrained := PlanAccessibleBookGeometry(heights[3].Description,
            heights[3].Macro, Max(23, heights[3].Character),
            heights[3].MacroRow, 800, 650)
        if constrained.Feasible || constrained.Height != 0
            throw Error("Infeasible measured two-column layout was accepted.")
        try FileAppend("PASS: measured unchanged Character/Macro text feeds reversible whole-book layout preflight" Chr(10), "*")
    }
    finally AccessibilityTextSize := previousMode
}

; Verify the ACTUAL Settings copy builder, not a parallel synthetic layout.
; The new measured height must push subsequent controls out of the way.
CheckMeasuredV016ActionRows()
{
    global AccessibilityTextSize, V016SettingsScale, ButtonFaces
    savedMode := AccessibilityTextSize, savedScale := V016SettingsScale
    try
    {
        V016SettingsScale := 1.0
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            panel := CreateAccessibleLayoutGui()
            buttons := []
            try
            {
                SetAccessibleTextFont(panel, "s19 Norm", LauncherThemeFont())
                heading := panel.Add("Text", "x32 y20 w448 h24", "Launcher Data & Diagnostics")
                SetAccessibleTextFont(panel, "s13 Norm", LauncherThemeFont())
                label := panel.Add("Text", "x32 y50 w145 h24", "Interface text")
                combo := panel.Add("DropDownList", "x184 y45 w296 h200", ["Normal", "Large", "Extra Large"])
                left := AddStyledButton(panel, 32, 80, 120, 30, "Copy Expansion Pack Logs", (*) => 0)
                right := AddStyledButton(panel, 166, 80, 120, 30, "Copy Render Errors", (*) => 0)
                back := AddStyledButton(panel, 32, 120, 448, 30, "Go Back", (*) => 0)
                buttons := [left, right, back]
                extra := ApplyV016MeasuredRows([[heading], [label, combo], [left, right], [back]])
                left.GetPos(, &ly, &lw, &lh)
                right.GetPos(, &ry, , &rh)
                back.GetPos(, &by)
                if mode = "Normal"
                {
                    if extra || ly != 80 || lh != 30 || by != 120
                        throw Error("Normal Settings action positions changed.")
                }
                else
                {
                    if lh < MeasureAccessibleWrappedText(left, left.Text, lw - 8)
                        || ly != ry || lh != rh || by < ly + lh + 4
                        || !ButtonFaces[left.Hwnd].NoAccessibleDownfit
                        || !ButtonFaces[left.Hwnd].AccessibleWrappedButton
                        throw Error("Measured Settings action row clips or overlaps.")
                    heading.GetPos(, &hy, , &hh)
                    label.GetPos(, &labelY, , &labelH)
                    if labelY < hy + hh || ly < labelY + labelH
                        throw Error("Measured Settings heading or label overlaps.")
                }
            }
            finally
            {
                for button in buttons
                    UnregisterThemedControl(button)
                panel.Destroy()
            }
        }
    }
    finally
    {
        AccessibilityTextSize := savedMode
        V016SettingsScale := savedScale
    }
}

CheckClipboardDiagnosticSources()
{
    global AppDataDirectory, Profiles
    originalRoot := AppDataDirectory, originalProfiles := Profiles
    temporary := A_Temp "\tes3np-clipboard-fixture-" NewLauncherFileId()
    DirCreate(temporary)
    try
    {
        AppDataDirectory := temporary
        Profiles := [{Name: "Fixture", Password: "fixture-only-private-password"}]
        FileAppend("2026-12-28 10:00:00 | EXPANSION | Fixture expansion event.`n"
            . "2026-12-28 10:01:00 | UI | Fixture paint event.`n"
            . "2026-12-28 10:02:00 | GAME | Fixture game event.`n", temporary "\launcher.log", "UTF-8")
        FileAppend("CHAT HOST | Fixture | Password: fixture-only-private-password`n", temporary "\chat-host.log", "UTF-8")
        FileAppend("Expansion fixture error.`n", temporary "\patch-errors.log", "UTF-8")
        FileAppend("Render fixture error.`n", temporary "\render-errors.log", "UTF-8")
        FileAppend("PRIVATE ARCHIVE FIXTURE", temporary "\game-chat.log", "UTF-8")
        for kind in ["All", "Launcher", "Expansion", "Rendering"]
        {
            report := BuildClipboardDiagnostic(kind)
            if !report.Found || InStr(report.Text, "fixture-only-private-password")
                || InStr(report.Text, "PRIVATE ARCHIVE FIXTURE")
                throw Error("Clipboard diagnostic privacy or source selection failed.")
            if (kind = "All" || kind = "Launcher") && !InStr(report.Text, "CHAT HOST")
                throw Error("Clipboard omitted Chat Host diagnostics.")
            if kind = "Expansion" && (!InStr(report.Text, "Fixture expansion event")
                || !InStr(report.Text, "Expansion fixture error") || InStr(report.Text, "Fixture game event"))
                throw Error("Expansion diagnostics did not select current events.")
            if kind = "Rendering" && (!InStr(report.Text, "Fixture paint event")
                || !InStr(report.Text, "Render fixture error") || InStr(report.Text, "Fixture game event"))
                throw Error("Rendering diagnostics did not select current events.")
        }
    }
    finally
    {
        AppDataDirectory := originalRoot
        Profiles := originalProfiles
        DirDelete(temporary, true)
    }
}

CheckV016DiagnosticsSpacing()
{
    global AccessibilityTextSize, V016SettingsScale, ButtonFaces
    savedMode := AccessibilityTextSize, savedScale := V016SettingsScale
    try
    {
        for scale in [0.5, 0.7, 1.0]
        {
            V016SettingsScale := scale
            for mode in ["Normal", "Large", "Extra Large"]
            {
                AccessibilityTextSize := mode
                panel := CreateAccessibleLayoutGui()
                panel.MenuButtonScale := scale
                try
                {
                    layout := BuildV016LauncherDataRows(panel)
                    rows := layout.Rows
                    if rows.Length != 13
                        throw Error("Diagnostics layout lost a control.")
                    if rows[1].Text != "Launcher Data" || rows[7].Text != "Diagnostic Logs"
                        || rows[3].Text != "Open Launcher AppData Folder"
                        || rows[4].Text != "Reset Launcher AppData" || rows[5].Text != "Export Launcher Data"
                        || rows[6].Text != "Import Launcher Data" || rows[13].Text != "Report A Bug"
                        || rows[8].Text != "Copy All Diagnostic Logs" || rows[9].Text != "Copy Launcher Logs"
                        || rows[10].Text != "Copy Expansion Pack Logs" || rows[11].Text != "Copy Rendering Logs"
                        || rows[12].Text != "Go Back"
                        throw Error("Diagnostics labels or reading order changed.")
                    if rows[2].Text != ("The launcher stores most of its important data, including your saved characters, personal settings, Trainer data, and game logs, within %AppData%\TES3NP. Before modifying or deleting these files, use 'Export Launcher Data' to create a backup and store it somewhere safe."
                        . Chr(10) Chr(10) "Your backup contains sensitive personal and character information. Do not share it or upload it anywhere that could compromise your data.")
                        throw Error("Diagnostics backup warning text changed.")
                    previousBottom := 0
                    for group in [[rows[1]], [rows[2]], [rows[3]], [rows[4]], [rows[5], rows[6]],
                        [rows[7]], [rows[8]], [rows[9]], [rows[10], rows[11]], [rows[12]], [rows[13]]]
                    {
                        rowBottom := 0, previousRight := 0, top := -1
                        for control in group
                        {
                            control.GetPos(&x, &y, &w, &h)
                            if y < previousBottom || x < previousRight || x + w > V016S(480)
                                throw Error("Diagnostics controls overlap or exceed the page.")
                            if top != -1 && y != top
                                throw Error("Diagnostics paired buttons are not aligned.")
                            top := y
                            previousRight := x + w
                            rowBottom := Max(rowBottom, y + h)
                            if !ButtonFaces.Has(control.Hwnd) && control = rows[2]
                                && h < MeasureAccessibleWrappedText(control, control.Text, Max(1, w - V016S(4)))
                                throw Error("Diagnostics explanation clips.")
                        }
                        previousBottom := rowBottom
                    }
                    rows[1].GetPos(, &titleY)
                    rows[12].GetPos(, &backY)
                    rows[2].GetPos(, &copyY, , &copyH)
                    rows[3].GetPos(, &openY)
                    rows[4].GetPos(, &resetY)
                    rows[7].GetPos(, &logsY)
                    if titleY != V016S(110) || layout.Extra != previousBottom - V016S(513)
                        throw Error("Diagnostics parchment growth must follow actual content bounds.")
                    if mode = "Normal" && (copyY != V016S(150)
                        || openY != V016S(162) + copyH || resetY != V016S(203) + copyH
                        || logsY != V016S(286) + copyH || backY != V016S(452) + copyH)
                        throw Error("Diagnostics log and Go Back spacing must follow the measured warning.")
                    ; Use the actual report layout at each existing scale/text
                    ; combination; no picker, file access or live report send.
                    BuildBugReportPage(panel)
                    CheckMeasuredBugReportContext(panel)
                }
                finally
                {
                    for control in panel
                        if ButtonFaces.Has(control.Hwnd)
                            UnregisterThemedControl(control)
                    panel.Destroy()
                }
            }
        }
    }
    finally
    {
        AccessibilityTextSize := savedMode
        V016SettingsScale := savedScale
    }
    try FileAppend("PASS: compact diagnostics production layout at 50/70/100 percent and all text sizes" Chr(10), "*")
}

CheckMeasuredBugReportContext(panel)
{
    heights := []
    for count in [0, 1, 5, 0]
    {
        panel.ReportScreenshots := []
        Loop count
            panel.ReportScreenshots.Push({Name: "fixture-" A_Index ".png"})
        panel.ReportEmpty.Visible := !count
        for index, row in panel.ReportRows
        {
            row.Name.Text := index <= count ? panel.ReportScreenshots[index].Name : ""
            SetBookControlVisible(row.Name, index <= count)
            SetBookControlVisible(row.Remove, index <= count)
        }
        panel.ReportStatus.Text := count = 5 ? "A longer fixture status confirms the full message remains readable." : ""
        extra := LayoutBugReportPage(panel)
        panel.ReportBox.GetPos(&boxX, &boxY, &boxW, &boxH)
        panel.ReportNote.GetPos(, &noteY, , &noteH)
        panel.ReportSend.GetPos(&sendX, &sendY, &sendW, &sendH)
        panel.ReportCancel.GetPos(&cancelX, &cancelY, &cancelW, &cancelH)
        if boxY + boxH > noteY || noteY + noteH > sendY
            || sendX + sendW > cancelX || sendY != cancelY || sendH != cancelH
            || sendY + sendH + V016S(590) - V016S(513) != V016S(590) + extra
            throw Error("Measured report content or footer clearance is incorrect.")
        if !count
        {
            panel.ReportEmpty.GetPos(, &emptyY, , &emptyH)
            if emptyY < boxY || emptyY + emptyH > boxY + boxH || panel.ReportStatus.Visible
                throw Error("Empty report guidance or status is not compact.")
        }
        else
        {
            previous := boxY
            Loop count
            {
                row := panel.ReportRows[A_Index]
                row.Name.GetPos(&nx, &ny, &nw, &nh)
                row.Remove.GetPos(&rx, &ry, &rw, &rh)
                if ny < previous || ny != ry || nh != rh || nx + nw > rx
                    || rx + rw > boxX + boxW || ny + nh > boxY + boxH
                    throw Error("Screenshot rows exceed the measured attachment box.")
                previous := ny + nh
            }
            if panel.ReportStatus.Text != ""
            {
                panel.ReportStatus.GetPos(, &statusY, &statusW, &statusH)
                if statusY < noteY + noteH || statusY + statusH > sendY
                    || statusH < MeasureAccessibleWrappedText(panel.ReportStatus, panel.ReportStatus.Text, Max(1, statusW - V016S(4)))
                    throw Error("Report status overlaps action row or clips.")
            }
        }
        heights.Push({Box: boxH, Footer: sendY + sendH})
    }
    if heights[3].Box <= heights[1].Box || heights[3].Box <= heights[2].Box
        || heights[3].Footer <= heights[1].Footer
        || heights[1].Box != heights[4].Box || heights[1].Footer != heights[4].Footer
        throw Error("Report attachment layout failed to grow and return to its compact initial bounds.")
}

CheckMeasuredV016SettingsCopy()
{
    global AccessibilityTextSize, V016SettingsScale
    previousMode := AccessibilityTextSize, previousScale := V016SettingsScale
    fullCopy := "Automatic scaling is recommended. tes3np stays at full size when possible and shrinks only when needed."
    try
    {
        V016SettingsScale := 1.0
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            panel := CreateAccessibleLayoutGui()
            try
            {
                SetAccessibleTextFont(panel, "s11 Norm c382314", LauncherThemeFont())
                extra := AddV016SettingsCopy(panel, 20, 35, 180, 30, fullCopy)
                label := 0
                for ctrl in panel
                    label := ctrl
                if !IsObject(label)
                    throw Error("Settings help text was not created.")
                label.GetPos(&x, &y, &w, &h)
                needed := MeasureAccessibleWrappedText(label, fullCopy, w - 4) + 4
                if x != 20 || y != 35 || w != 180
                    || h < needed || h < 30 || h != 30 + extra
                    throw Error("Settings text did not occupy its measured full height at " mode ".")
                nextY := 35 + 30 + extra + 8
                if nextY < y + h + 8
                    throw Error("Settings button would overlap enlarged copy at " mode ".")
            }
            finally panel.Destroy()
        }
    }
    finally
    {
        AccessibilityTextSize := previousMode
        V016SettingsScale := previousScale
    }
}

CheckV016AutoMaximizeOption()
{
    global AccessibilityTextSize, V016SettingsScale
    previousMode := AccessibilityTextSize, previousScale := V016SettingsScale
    try
    {
        for scale in [0.5, 0.7, 1.0]
        {
            V016SettingsScale := scale
            for mode in ["Normal", "Large", "Extra Large"]
            {
                AccessibilityTextSize := mode
                for enabled in [false, true]
                {
                    panel := CreateAccessibleLayoutGui()
                    try
                    {
                        y := V016S(305)
                        occupied := AddV016AutoMaximizeOption(panel, y, enabled)
                        control := 0
                        for item in panel
                            control := item
                        if !IsObject(control) || control.Text != V016CheckLabel(enabled, "Auto-maximize game on launch")
                            throw Error("Game maximize option lost its saved state.")
                        control.GetPos(&x, &top, &width, &height)
                        needed := MeasureAccessibleWrappedText(control, control.Text, Max(1, width - V016S(4))) + V016S(4)
                        if x != V016S(32) || top != y || width != V016S(448)
                            || height < needed || occupied != height + V016S(4)
                            throw Error("Game maximize option does not fit its measured row.")
                    }
                    finally panel.Destroy()
                }
            }
        }
    }
    finally
    {
        AccessibilityTextSize := previousMode
        V016SettingsScale := previousScale
    }
}

; Exercise live draft callbacks without applying display changes or opening dialogs.
CheckV016SettingsActionState(panel)
{
    global V016ReadabilityState, DataFile
    global ButtonFaces
    saved := panel.SavedPreferences
    if ButtonNeedsRenderCover(ButtonFaces[panel.SettingsAction.Hwnd])
        throw Error("Settings Save Changes must not use the character editor render cover.")
    if panel.SettingsAction.Text != "Save Changes" || PlanV016SettingsChange(saved, ReadV016SettingsDraft(panel)).Changed
        throw Error("Clean settings must not request a preview.")
    original := IniRead(DataFile, "Launch", "AutoMaximizeGame", "missing")
    ToggleV016AutoMaximizeControl(panel.AutoMaximizeControl)
    plan := PlanV016SettingsChange(saved, ReadV016SettingsDraft(panel))
    if !plan.Changed || plan.Visual || panel.SettingsAction.Text != "Save Changes"
        || IniRead(DataFile, "Launch", "AutoMaximizeGame", "missing") != original
        throw Error("Nonvisual settings must stay staged until Save.")
    ToggleV016ReadabilityControl(panel.ReadabilityControl)
    if panel.SettingsAction.Text != "Preview Changes"
        throw Error("Mixed settings must require visual preview.")
    panel.SettingsAction.GetPos(, , &w, &h)
    if h < MeasureAccessibleWrappedText(panel.SettingsAction, "Preview Changes", Max(1, w - V016S(8)))
        throw Error("Preview action caption clips.")
    ToggleV016ReadabilityControl(panel.ReadabilityControl)
    if panel.SettingsAction.Text != "Save Changes"
        throw Error("Reverting a visual change must restore Save Changes.")
    ToggleV016AutoMaximizeControl(panel.AutoMaximizeControl)
    if PlanV016SettingsChange(saved, ReadV016SettingsDraft(panel)).Changed
        throw Error("Reverting all changes must leave a clean draft.")
    for selector in [panel.SettingsScaleList, panel.SettingsTextList]
    {
        selected := selector.Value
        selector.Choose(selected = 1 ? 2 : 1)
        UpdateV016SettingsAction(panel)
        if panel.SettingsAction.Text != "Preview Changes"
            throw Error("Visual selector did not request preview.")
        selector.Choose(selected)
        UpdateV016SettingsAction(panel)
    }
    if panel.SettingsAction.Text != "Save Changes"
        throw Error("Reverting selectors must restore Save Changes.")
}

; The same decision helper and staged INI writer used by the live page.
; Never write the user's real settings or change the desktop in this fixture.
CheckV016SettingsSavePlanning()
{
    global DataFile, AppDataDirectory
    saved := {Scale: "Auto", Text: "Normal", Readability: false,
        ReduceMotion: false, FollowWindows: true, AutoMaximize: true}
    Loop 64
    {
        mask := A_Index - 1
        draft := {Scale: mask & 1 ? 80 : "Auto", Text: mask & 2 ? "Large" : "Normal",
            Readability: !!(mask & 4), ReduceMotion: !!(mask & 8),
            FollowWindows: !(mask & 16), AutoMaximize: !(mask & 32)}
        plan := PlanV016SettingsChange(saved, draft)
        visual := !!(mask & 23)
        if plan.Changed != !!mask || plan.Visual != visual
            || plan.Caption != (visual ? "Preview Changes" : "Save Changes")
            throw Error("Incorrect Settings save/preview classification: " mask)
    }
    oldDataFile := DataFile, oldAppData := AppDataDirectory
    folder := A_Temp "\tes3np-settings-save-" NewLauncherFileId()
    if FileExist(folder) || DirExist(folder)
        throw Error("Settings save fixture already exists.")
    DirCreate(folder)
    try
    {
        AppDataDirectory := folder
        DataFile := folder "\settings.ini"
        IniWrite("preserve", DataFile, "Launch", "PreviousGameVideoMode")
        IniWrite("preserve", DataFile, "Other", "Unrelated")
        SaveLauncherDisplaySettings(80, "Large", true, true, false, false)
        if IniRead(DataFile, "Launcher", "Scale") != "80"
            || IniRead(DataFile, "Accessibility", "TextSize") != "Large"
            || IniRead(DataFile, "Accessibility", "EnhancedReadability") != "1"
            || IniRead(DataFile, "Accessibility", "ReduceMotion") != "1"
            || IniRead(DataFile, "Accessibility", "FollowWindows") != "0"
            || IniRead(DataFile, "Launch", "AutoMaximizeGame") != "0"
            || IniRead(DataFile, "Launch", "PreviousGameVideoMode") != "preserve"
            || IniRead(DataFile, "Other", "Unrelated") != "preserve"
            throw Error("Settings save did not preserve the complete staged transaction.")
        SaveLauncherDisplaySettings("Auto", "Normal", false, false, true, true)
        if IniRead(DataFile, "Launcher", "Scale") != "Auto"
            || IniRead(DataFile, "Accessibility", "TextSize") != "Normal"
            || IniRead(DataFile, "Accessibility", "EnhancedReadability") != "0"
            || IniRead(DataFile, "Accessibility", "ReduceMotion") != "0"
            || IniRead(DataFile, "Accessibility", "FollowWindows") != "1"
            || IniRead(DataFile, "Launch", "AutoMaximizeGame") != "1"
            || IniRead(DataFile, "Launch", "PreviousGameVideoMode") != "preserve"
            || IniRead(DataFile, "Other", "Unrelated") != "preserve"
            throw Error("Settings defaults transaction did not preserve unrelated values.")
        Loop Files folder "\*.tmp", "F"
            throw Error("Settings save left a temporary file.")
    }
    finally
    {
        DataFile := oldDataFile, AppDataDirectory := oldAppData
        DirDelete(folder, true)
    }
    try FileAppend("PASS: Settings save/preview decisions and isolated six-value INI transactions" Chr(10), "*")
}

; Measure the production page without changing the user's display settings.
CheckV016MainSettingsCompatibility()
{
    global AccessibilityTextSize, V016SettingsScale, V016ReadabilityState, V016FollowWindowsState
    global DataFile, ButtonFaces, V016SettingsGuiHwnd
    oldSettingsHwnd := V016SettingsGuiHwnd
    oldMode := AccessibilityTextSize, oldScale := V016SettingsScale
    oldReadability := V016ReadabilityState, oldFollow := V016FollowWindowsState
    oldDataFile := DataFile
    DataFile := A_Temp "\tes3np-settings-layout-" NewLauncherFileId() ".ini"
    try
    {
        for scale in [0.5, 0.6, 0.7, 0.8, 0.9, 1.0]
        {
            V016SettingsScale := scale
            for mode in ["Normal", "Large", "Extra Large"]
            {
                AccessibilityTextSize := mode
                V016ReadabilityState := 0
                panel := CreateAccessibleLayoutGui("-Caption -Border")
                panel.MenuButtonScale := scale
                panel.Parchment := panel.Add("Text", "x0 y0 w1 h1", "")
                panel.ParchmentExtra := 0
                panel.SavedReadability := 0, panel.SavedReduceMotion := 0
                try
                {
                    layout := BuildV016MainSettingsRows(panel)
                    if layout.Rows.Length != 15
                        throw Error("Settings compatibility fixture lost a control.")
                    CheckV016SettingsActionState(panel)
                    panel.ParchmentExtra := layout.Extra
                    rects := [], selectors := 0
                    for control in layout.Rows
                    {
                        control.GetPos(&x, &y, &w, &h)
                        if IsV016SettingsSelector(control)
                        {
                            selectors += 1
                            rect := Buffer(16, 0)
                            if !DllCall("GetWindowRect", "Ptr", control.Hwnd, "Ptr", rect)
                                throw Error("Could not measure native Settings selector.")
                            h := Ceil((NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")) / AccessibleLayoutDpi(control))
                            arrow := Ceil(DllCall("GetSystemMetrics", "Int", 2, "Int") / AccessibleLayoutDpi(control))
                            selected := control.Value
                            count := DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x146, "Ptr", 0, "Ptr", 0, "Ptr") ; CB_GETCOUNT
                            Loop count
                            {
                                control.Choose(A_Index)
                                if MeasureAccessibleSingleLineText(control, control.Text).Width + arrow > w
                                    throw Error("Settings selector text clips at " scale " / " mode ".")
                            }
                            control.Choose(selected)
                        }
                        else if h < MeasureAccessibleWrappedText(control, control.Text, Max(1, w - V016S(4)))
                            throw Error("Settings text clips at " scale " / " mode ": " control.Text)
                        if x < 0 || y < 0 || w < 1 || h < 1 || x + w > V016S(512)
                            || y + h > V016S(590) + layout.Extra
                            throw Error("Settings control exceeds measured page bounds.")
                        for prior in rects
                            if x < prior.X + prior.W && prior.X < x + w
                                && y < prior.Y + prior.H && prior.Y < y + h
                                throw Error("Settings controls overlap at " scale " / " mode ".")
                        rects.Push({X: x, Y: y, W: w, H: h})
                    }
                    if selectors != 2
                        throw Error("Settings dropdowns were not recognized as native selectors.")
                    fullHeight := V016S(590) + layout.Extra
                    available := Max(1, Floor(fullHeight * 0.65))
                    ShowV016SettingsViewport(panel, "Hide", available)
                    if panel.V016ViewportHeight != available || panel.V016ScrollLimit != fullHeight - available
                        throw Error("Settings viewport did not honor constrained height.")
                    last := layout.Rows[layout.Rows.Length]
                    last.GetPos(, &before, , &lastHeight)
                    V016SettingsGuiHwnd := panel.Hwnd
                    info := Buffer(28, 0)
                    NumPut("UInt", info.Size, "UInt", 7, info)
                    if !DllCall("GetScrollInfo", "Ptr", panel.Hwnd, "Int", 1, "Ptr", info, "Int")
                        || NumGet(info, 12, "Int") != fullHeight - 1 || NumGet(info, 16, "UInt") != available
                        throw Error("Native Settings scrollbar range is incorrect.")
                    HandleV016SettingsScroll(7, 0, 0x115, panel.Hwnd)
                    last.GetPos(, &after)
                    if after != before - panel.V016ScrollLimit || after + lastHeight > available
                        throw Error("Settings footer is not reachable in constrained viewport.")
                    HandleV016SettingsScroll(6, 0, 0x115, panel.Hwnd)
                    last.GetPos(, &restored)
                    if restored != before || DllCall("IsWindowVisible", "Ptr", panel.Hwnd)
                        throw Error("Settings scroll origin/hidden fixture was not restored.")
                    for index, control in layout.Rows
                    {
                        control.GetPos(&rx, &ry)
                        if rx != rects[index].X || ry != rects[index].Y
                            throw Error("Settings scroll displaced a cached control.")
                    }
                }
                finally
                {
                    for control in panel
                        UnregisterThemedControl(control)
                    panel.Destroy()
                }
            }
        }
    }
    finally
    {
        DataFile := oldDataFile
        V016SettingsGuiHwnd := oldSettingsHwnd
        AccessibilityTextSize := oldMode, V016SettingsScale := oldScale
        V016ReadabilityState := oldReadability, V016FollowWindowsState := oldFollow
    }
    try FileAppend("PASS: complete Settings native layout, 18 scale/text combinations and constrained viewport" Chr(10), "*")
}

; Check the ACTUAL Macro Book empty-state mover with real GDI fonts.
; This fixture never creates/imports/runs a macro or changes launcher data.
CheckMeasuredEmptyMacroBook()
{
    global CharacterPage, MacroBookControls, MacroEmptyNotice, MacroItems
    global AccessibilityTextSize, LauncherMorrowindFont
    oldPage := IsSet(CharacterPage) ? CharacterPage : 0
    oldControls := IsSet(MacroBookControls) ? MacroBookControls : []
    oldNotice := IsSet(MacroEmptyNotice) ? MacroEmptyNotice : 0
    oldItems := IsSet(MacroItems) ? MacroItems : []
    oldMode := AccessibilityTextSize
    try
    {
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            testPage := CreateAccessibleLayoutGui()
            try
            {
                SetAccessibleTextFont(testPage, "s19 Norm c241408", LauncherMorrowindFont)
                heading := testPage.Add("Text", "x525 y45 w355 h30", "Extensions")
                SetAccessibleTextFont(testPage, "s11 Norm c241408", LauncherMorrowindFont)
                copy := testPage.Add("Text", "x525 y80 w355 h48 +Wrap",
                    "Extensions are small programs that enhance the launcher's functionality and improve your productivity in-game. Visit the Extension Browser to browse and install officially supported extensions directly from the launcher.")
                notice := testPage.Add("Text", "x525 y150 w355 h28 +Wrap",
                    "No extensions were found.")
                CharacterPage := testPage
                MacroBookControls := [heading, copy]
                MacroEmptyNotice := notice
                MacroItems := []
                uploadY := ReflowEmptyMacroBook()
                copy.GetPos(, &copyY, , &copyH)
                notice.GetPos(, &noticeY, , &noticeH)
                heading.GetPos(, &headingY, , &headingH)
                requiredH := MeasureAccessibleWrappedText(copy, copy.Text, 351) + 4
                if headingH < MeasureAccessibleWrappedText(heading, heading.Text, 351)
                    || copyY + 1 < headingY + headingH + BookS(5)
                    || (mode = "Normal" && copyY != BookS(80))
                    || copyH < requiredH || noticeY < copyY + copyH + 15
                    || noticeH < MeasureAccessibleWrappedText(notice, notice.Text, 351)
                    || uploadY < noticeY + noticeH + 10
                    throw Error("Empty Macro Book explanation/notice/Upload overlapped or clipped.")
            }
            finally testPage.Destroy()
        }
    }
    finally
    {
        CharacterPage := oldPage
        MacroBookControls := oldControls
        MacroEmptyNotice := oldNotice
        MacroItems := oldItems
        AccessibilityTextSize := oldMode
    }
}

; Test the populated Macro Book against real native font extents without
; importing a file, editing a macro, launching a process, or touching AppData.
GetBookSmokeArtworkPath()
{
    global BundledResourceRoot
    ; Standalone EXE tests must use the extracted asset, just like production.
    ; scripts/ is deliberately outside the staged src/ resource path rewriter.
    assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir
    path := assetRoot "\assets\backgrounds\character-book.png"
    if !FileExist(path)
        throw Error("Book smoke fixture cannot load character-book.png from its resource root.")
    return path
}

CheckMacroPageRanges()
{
    for slots in [1, 2, 3, 4]
        for count in [0, 1, 3, 4, 5, 8, 9, 23]
        {
            pages := PlanFixedBookPages(count, slots)
            reached := 0
            for number, page in pages
            {
                plan := GetMacroPagePlan(count, slots, page.First - 1)
                if plan.Number != number || plan.Total != pages.Length
                    || plan.Offset != reached || plan.Count != page.Count
                    || plan.Count > slots
                    throw Error("Macro page omitted or repeated an item.")
                reached += plan.Count
            }
            last := GetMacroPagePlan(count, slots, count + 100)
            if reached != count || last.Offset + last.Count != count || last.Number != last.Total
                throw Error("Macro last page did not clamp after removal.")
        }
}

CheckMeasuredPopulatedMacroBook()
{
    global CharacterPage, MacroBookControls, MacroBookRows, MacroItems
    global AccessibilityTextSize
    global LauncherMorrowindFont, MacroScrollOffset, MacroNameEdit
    global LauncherGui, Profiles, ButtonPaint, ButtonFaces, MacroImportButton, MacroStatus
    CheckMacroPageRanges()
    indices := FilterInstalledMacroIndices([{Name: "First"}, {Name: "Character Trainer"},
        {Name: "Third", Description: "Trainer tool"}, {Name: "Fourth"}], "TRAINER")
    if indices.Length != 2 || indices[1] != 2 || indices[2] != 3
        || FilterInstalledMacroIndices([{Name: "One"}], "missing").Length
        || FilterInstalledMacroIndices([{Name: "One"}, {Name: "Two"}], "").Length != 2
        throw Error("Installed search failed to retain actual registry indices.")
    savedOwner := IsSet(LauncherGui) ? LauncherGui : 0
    savedProfiles := IsSet(Profiles) ? Profiles : []
    savedUpload := IsSet(MacroImportButton) ? MacroImportButton : 0
    savedStatus := IsSet(MacroStatus) ? MacroStatus : 0
    InitButtonPainter()
    savedImage := ButtonPaint.BookExtended
    ButtonPaint.BookExtended := 0
    savedOffset := IsSet(MacroScrollOffset) ? MacroScrollOffset : 0
    savedEdit := IsSet(MacroNameEdit) ? MacroNameEdit : 0
    savedPage := IsSet(CharacterPage) ? CharacterPage : 0
    savedControls := IsSet(MacroBookControls) ? MacroBookControls : []
    savedRows := IsSet(MacroBookRows) ? MacroBookRows : []
    savedItems := IsSet(MacroItems) ? MacroItems : []
    savedMode := AccessibilityTextSize
    try
    {
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            owner := CreateAccessibleLayoutGui("-Caption -Border")
            page := CreateAccessibleLayoutGui("-Caption -Border +Owner" owner.Hwnd)
            try
            {
                LauncherGui := owner, CharacterPage := page, Profiles := []
                owner.Show("Hide x0 y0 w480 h360")
                page.BookExtra := 0, page.BookCharacterExtra := 0, page.BookMacroExtra := 0
                page.BookLayoutFixtureWorkArea := {Width: Round(1920 * A_ScreenDPI / 96), Height: Round(1200 * A_ScreenDPI / 96)}
                page.BookBackground := page.Add("Picture", "x0 y0 w960 h650", GetBookSmokeArtworkPath())
                SetAccessibleTextFont(page, "s19 Norm", LauncherMorrowindFont)
                heading := page.Add("Text", "x525 y45 w355 h30", "Extensions")
                SetAccessibleTextFont(page, "s11 Norm", LauncherMorrowindFont)
                copy := page.Add("Text", "x525 y80 w355 h48 +Wrap",
                    "Extensions are small programs that enhance the launcher's functionality and improve your productivity in-game. Visit the Extension Browser to browse and install officially supported extensions directly from the launcher.")
                MacroBookControls := [heading, copy]
                MacroBookRows := []
                MacroItems := [{Name: "Character Trainer"}, {Name: "Macro two"},
                    {Name: "Macro three"}, {Name: "Macro four"},
                    {Name: "A very long extension name that should remain on one line even on later pages"}]
                MacroScrollOffset := 0
                SetAccessibleTextFont(page, "s10 Norm", LauncherThemeFont())
                MacroNameEdit := page.Add("Edit", "x551 y159 w125 h22 Hidden")
                Loop 4
                {
                    y := 140 + (A_Index - 1) * 70
                    SetAccessibleTextFont(page, "s9 Norm", LauncherMorrowindFont)
                    status := page.Add("Text", "x682 y" (y + 2) " w128 h22", "(Ready)")
                    SetAccessibleTextFont(page, "s12 Norm", LauncherMorrowindFont)
                    tick := page.Add("Text", "x525 y" (y + 2) " w18 h18", "")
                    name := AddBookLabel(page, 551, y, 125, 22, "Macro")
                    ButtonFaces[name.Hwnd].UseControlPosition := true
                    SetAccessibleTextFont(page, "s10 Bold", LauncherThemeFont())
                    run := page.Add("Text", "x525 y" (y + 29) " w111 h24", "Run")
                    stop := page.Add("Text", "x646 y" (y + 29) " w112 h24", "Stop")
                    openFolder := page.Add("Text", "x768 y" (y + 29) " w112 h24", "Open Folder")
                    SetAccessibleTextFont(page, "s10 Bold", "Segoe UI Symbol")
                    rename := page.Add("Text", "x818 y" y " w21 h22", Chr(0x270E))
                    remove := page.Add("Text", "x847 y" y " w26 h22", Chr(0x1F5D1) Chr(0xFE0E))
                    MacroBookRows.Push({Tick: tick, Status: status, Rename: rename,
                        Name: name, NameWidth: 104, NameScale: 0,
                        Y: y, Run: run, Stop: stop, Folder: openFolder, Remove: remove})
                }
                page.MacroPreviousPage := AddStyledButton(page, 525, 424, 105, 30, "Previous", (*) => 0)
                page.MacroNextPage := AddStyledButton(page, 775, 424, 105, 30, "Next", (*) => 0)
                SetAccessibleTextFont(page, "s12 Norm", LauncherMorrowindFont)
                page.MacroPageLabel := page.Add("Text", "x632 y424 w141 h30 Center", "")
                SetAccessibleTextFont(page, "s10 Bold", LauncherThemeFont())
                MacroImportButton := page.Add("Text", "x525 y188 w150 h29", "Upload Extension")
                page.BookCloseButton := page.Add("Text", "x795 y575 w90 h30", "Close")
                SetAccessibleTextFont(page, "s9 Norm", LauncherMorrowindFont)
                MacroStatus := page.Add("Text", "x525 y224 w355 h30 +Wrap", "Import failed: A long diagnostic message describing the rejected archive and the existing supported import format.")
                ScaleOwnedMenuContent(page, 0.5)
                page.BookBackground.Value := GetBookSmokeArtworkPath()
                page.Show("Hide w480 h325")
                offset := ReflowPopulatedMacroBook()
                copy.GetPos(, &copyY, , &copyH)
                MacroBookRows[1].Name.GetPos(, &rowY)
                slots := GetMacroVisibleSlots()
                if slots < 1 || slots > MacroBookRows.Length
                    throw Error("Macro viewport capacity is outside the reusable row count.")
                MacroBookRows[slots].Folder.GetPos(, &lastActionY, , &lastActionH)
                pitch := page.MacroRowPitch
                navY := 144 + slots * pitch + offset
                upload := page.MacroUploadMetrics
                plan := GetMacroPagePlan(MacroItems.Length, slots, MacroScrollOffset)
                if !PositionMacroBookNavigation(page, plan, navY, upload.NavigationHeight)
                    throw Error("Overflowing macros need page navigation.")
                uploadY := navY + upload.NavigationHeight + 8
                page.MacroPreviousPage.GetPos(, &navActualY, , &navActualH)
                if rowY != BookS(140 + offset)
                    || lastActionY + lastActionH + BookS(16) > BookS(navY) + 1
                    || navActualY != BookS(navY) || navActualH != BookS(upload.NavigationHeight)
                    || page.MacroPreviousPage.Enabled || !page.MacroNextPage.Enabled
                    || upload.UploadWidth >= 355
                    || uploadY + upload.FeedbackOffset + upload.FeedbackHeight > 490 + GetCharacterBookExtra()
                    throw Error("Populated Macro Book page navigation/Upload offsets diverged.")
                ; Check both pencil and Save widths on every interface size,
                ; including native color-only state transitions.
                for position, row in MacroBookRows
                {
                    if position > slots
                        break
                    RefreshMacroNameRow(row, MacroItems[position].Name, false)
                    row.Name.GetPos(&nx, &ny, &nw, &nh)
                    face := ButtonFaces[row.Name.Hwnd]
                    extent := MeasureAccessibleSingleLineText(row.Name, MacroItems[position].Name)
                    if face.AccessibleWrappedName || face.HasOwnProp("AccessibleNameText")
                        || row.Name.Text != MacroItems[position].Name || nh < extent.Height
                        || nw + 1 < Min(BookS(row.MaxNameWidth), extent.Width + BookS(8))
                        throw Error("Extension name must retain full text and single-line fitting.")
                    if mode = "Normal" && position = 1 && nw < extent.Width
                        throw Error("Character Trainer must fit on one line at Normal text size.")
                    ordinaryNameWidth := row.NameWidth
                    row.Run.GetPos(&ax, &ay, &aw, &ah)
                    row.Stop.GetPos(&tx, &ty, &tw, &th)
                    row.Folder.GetPos(&rx, &ry, &rw, &rh)
                    if ax != BookS(525) || Abs(rx + rw - BookS(880)) > 1
                        || ay != ty || ay != ry || ah != th || ah != rh
                        || tx + 1 < ax + aw + BookS(10) || rx + 1 < tx + tw + BookS(10)
                        throw Error("Macro action lane does not retain equal-height separated buttons.")
                    if rw + 1 < MeasureAccessibleSingleLineText(row.Folder, "Open Folder").Width + BookS(8)
                        throw Error("Open Folder caption clips.")
                    for caption in ["(Ready)", "(Running)", "Process tracking unavailable", "Could not save the extension name."]
                    {
                        row.Status.Text := caption
                        for editing in [false, true]
                        {
                            LayoutMacroRowStatus(row, editing)
                            row.Name.GetPos(&nx, &ny, &nw, &nh)
                            if (caption = "(Ready)" || caption = "(Running)") && row.NameWidth != ordinaryNameWidth
                                throw Error("Ordinary extension status changed its name width.")
                            if row.NameWidth > ordinaryNameWidth
                                throw Error("Diagnostic name lane exceeded its original width.")
                            row.Rename.GetPos(&px, &py, &pw, &ph)
                            row.Remove.GetPos(&dx, &dy, &dw, &dh)
                            row.Status.GetPos(&sx, &sy, &sw, &sh)
                            if sx + 1 < nx + nw + BookS(6) || px + 1 < sx + sw + BookS(8)
                                throw Error("Macro state must precede the rename button.")
                            if py != ny || ph != nh || Abs(sy - ny - BookS(2)) > 1
                                || dx + 1 < px + pw + BookS(8) || dx + dw > BookS(880) + 1
                                || dy != ny || dh != nh
                                || dw + 1 < MeasureAccessibleSingleLineText(row.Remove, row.Remove.Text).Width + BookS(8)
                                || ay + 1 < Max(ny + nh, sy + sh) + BookS(7)
                                || sh < MeasureAccessibleWrappedText(row.Status, caption, Max(1, sw - BookS(4)))
                                throw Error("Inline macro state overlaps name, rename or actions.")
                        }
                    }
                    row.Status.Text := "(Ready)"
                    LayoutMacroRowStatus(row, false)
                    oldFontHeight := NativeInterfaceFontHeight(row.Status)
                    SetAccessibleTextFont(row.Status, "cB22222")
                    SetAccessibleTextFont(row.Status, "c241408")
                    if NativeInterfaceFontHeight(row.Status) != oldFontHeight
                        throw Error("Macro state color change altered the measured font.")
                }
                if copyH < MeasureAccessibleWrappedText(copy, copy.Text, BookS(351)) + BookS(4)
                    || rowY + 1 < copyY + copyH + BookS(10) || pitch < 70
                    throw Error("Populated Macro Book introduction clips or overlaps.")
                if mode = "Normal"
                {
                    if copyY != BookS(80)
                        throw Error("Normal populated Macro Book introduction moved off the original anchor.")
                }
                else
                {
                    if !page.MacroRowsMeasured
                        throw Error("Measured Macro Book fallback rejected the full fixture.")
                    if BookS(upload.UploadHeight) < MeasureAccessibleSingleLineText(MacroImportButton, "Upload Extension").Height
                        || BookS(upload.FeedbackHeight) < MeasureAccessibleWrappedText(MacroStatus, MacroStatus.Text, BookS(351))
                        throw Error("Macro Upload or complete feedback clips.")
                    before := MeasureMacroNameCollection(MacroBookRows[1].Name, MacroItems, 138)
                    if before.Items[5].Height > before.Height || before.Items.Length != 5
                        || before.Items[5].Width != 138
                        throw Error("Macro collection ignored an offscreen name.")
                    for position, row in MacroBookRows
                    {
                        if position > slots
                            break
                        row.Status.GetPos(&sx, &sy, &sw, &sh)
                        row.Name.GetPos(&nx, &ny, &nw, &nh)
                        row.Run.GetPos(&ax, &ay, , &ah)
                        row.Folder.GetPos(&rx, , &rw)
                        if sh < MeasureAccessibleWrappedText(row.Status, row.Status.Text, Max(1, sw - BookS(4)))
                            || nh < MeasureAccessibleSingleLineText(row.Name, MacroItems[position].Name).Height
                            || ButtonFaces[row.Name.Hwnd].AccessibleWrappedName
                            || ah < MeasureAccessibleSingleLineText(row.Run, "Run").Height
                            || Abs(sy - ny - BookS(2)) > 1 || sx + 1 < nx + nw + BookS(6)
                            || sx + sw > BookS(880) + 1 || ay + 1 < Max(ny + nh, sy + sh) + BookS(7)
                            || ax != BookS(525) || rx + rw > BookS(880) + 1
                            throw Error("Measured macro controls overlap or clip.")
                    }
                    required := MeasureAccessibleWrappedText(copy, copy.Text, BookS(351)) + BookS(4)
                    if copyH < required || rowY + 1 < copyY + copyH + BookS(10)
                        throw Error("Populated macro rows overlap the larger explanation.")
                    MacroScrollOffset := slots
                    nextOffset := ReflowPopulatedMacroBook()
                    if !page.MacroRowsMeasured || page.MacroRowPitch != pitch
                        || nextOffset != offset || MacroScrollOffset != slots
                        throw Error("Paging changed measured Macro Book viewport geometry.")
                }
                ; Clamp to the last non-overlapping page, including its partial row count.
                MacroScrollOffset := MacroItems.Length
                endOffset := ReflowPopulatedMacroBook()
                last := GetMacroPagePlan(MacroItems.Length, slots, MacroScrollOffset)
                PositionMacroBookNavigation(page, last, navY, upload.NavigationHeight)
                if MacroScrollOffset != Floor((MacroItems.Length - 1) / slots) * slots
                    || last.Offset + last.Count != MacroItems.Length
                    || page.MacroNextPage.Enabled || !page.MacroPreviousPage.Enabled
                    || GetMacroVisibleSlots() != slots || page.MacroRowPitch != pitch
                    || endOffset != offset
                    throw Error("Macro page clamp changed geometry or hid the last item.")
                lastRow := MacroBookRows[last.Count]
                fullName := MacroItems[MacroItems.Length].Name
                RefreshMacroNameRow(lastRow, fullName, false)
                lastRow.Name.GetPos(, , &longWidth, &longHeight)
                longExtent := MeasureAccessibleSingleLineText(lastRow.Name, fullName)
                if lastRow.Name.Text != fullName || ButtonFaces[lastRow.Name.Hwnd].AccessibleWrappedName
                    || longWidth >= longExtent.Width || longHeight < longExtent.Height
                    throw Error("Long paged extension names must remain single-line without losing stored text.")
                single := GetMacroPagePlan(1, slots, 0)
                if PositionMacroBookNavigation(page, single, navY, upload.NavigationHeight)
                    || page.MacroPreviousPage.Visible || page.MacroNextPage.Visible || page.MacroPageLabel.Visible
                    throw Error("A single macro page must not reserve visible navigation.")
            }
            finally
            {
                if ButtonPaint.BookExtended
                    DllCall("gdiplus\GdipDisposeImage", "Ptr", ButtonPaint.BookExtended)
                ButtonPaint.BookExtended := 0
                DestroyScaledMenu(page)
                owner.Destroy()
            }
        }
    }
    finally
    {
        CharacterPage := savedPage
        MacroBookControls := savedControls
        MacroBookRows := savedRows
        MacroItems := savedItems
        AccessibilityTextSize := savedMode
        MacroScrollOffset := savedOffset
        MacroNameEdit := savedEdit
        LauncherGui := savedOwner, Profiles := savedProfiles
        MacroImportButton := savedUpload, MacroStatus := savedStatus
        ButtonPaint.BookExtended := savedImage
    }
}

; Exercise the actual shipped PNG, not an imagined parchment rectangle.
; Confirm the native image is taller, original width is unchanged, and
; sampled top/footer pixels are not scaled by the inserted mirrored band.
; Test edge conversion separately from normal Picture loading; then exercise
; the actual scaled Picture and existing themed label painter without hooks.
CheckReducedBookPicture()
{
    global ButtonPaint
    InitButtonPainter()
    source := 0, image := 0, threshold := 0, page := 0, dc := 0, bitmap := 0, oldBitmap := 0
    try
    {
        if DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 4, "Int", 1,
            "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &threshold)
            throw Error("Could not create Book alpha boundary fixture.")
        for index, pixel in [0x00996633, 0x7F996633, 0x80996633, 0xFF996633]
            if DllCall("gdiplus\GdipBitmapSetPixel", "Ptr", threshold,
                "Int", index - 1, "Int", 0, "UInt", pixel)
                throw Error("Could not initialize Book alpha boundary fixture.")
        KeyReducedBookPixels(threshold, 4, 1)
        for index, expected in [0xFFFF00FF, 0xFFFF00FF, 0xFF996633, 0xFF996633]
        {
            actual := 0
            if DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", threshold,
                "Int", index - 1, "Int", 0, "UInt*", &actual) || actual != expected
                throw Error(Format("Book alpha boundary pixel {}: expected 0x{:08X}, got 0x{:08X}.",
                    index, expected, actual))
        }
        ; Keep an interior plateau wider than the high-quality bicubic
        ; sampling footprint. The 2:1 reduction still crosses both hard
        ; magenta and partial-alpha edges; the center must remain exact.
        if DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", 64, "Int", 64,
            "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &source)
            throw Error("Could not create Book edge fixture.")
        Loop 64
        {
            y := A_Index - 1
            Loop 64
            {
                x := A_Index - 1
                color := x >= 16 && x <= 47 && y >= 16 && y <= 47
                    ? 0xFF996633 : (x >= 14 && x <= 49 && y >= 14 && y <= 49
                        ? 0x60996633 : 0xFFFF00FF)
                if DllCall("gdiplus\GdipBitmapSetPixel", "Ptr", source,
                    "Int", x, "Int", y, "UInt", color)
                    throw Error("Could not initialize Book edge fixture.")
            }
        }
        image := CreateKeyedReducedBookImage(source, 32, 32)
        outer := 0, inner := 0
        if DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", image, "Int", 0, "Int", 0, "UInt*", &outer)
            || DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", image, "Int", 16, "Int", 16, "UInt*", &inner)
            || outer != 0xFFFF00FF || inner != 0xFF996633
            throw Error(Format("Reduced Book key or solid center did not survive downsampling: edge=0x{:08X}, center=0x{:08X}.",
                outer, inner))
        Loop 32
        {
            y := A_Index - 1
            Loop 32
            {
                color := 0
                if DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", image,
                    "Int", A_Index - 1, "Int", y, "UInt*", &color)
                    || (color >> 24) != 255
                    || (color != 0xFFFF00FF && (color & 0xFF) > 150
                        && ((color >> 8) & 0xFF) < 100 && ((color >> 16) & 0xFF) > 180)
                    throw Error(Format("Reduced Book contains a non-key pink edge at {},{}: 0x{:08X}.",
                        A_Index - 1, y, color))
            }
        }
        page := CreateAccessibleLayoutGui("-Caption -Border")
        page.OwnedContentScale := 0.5
        page.BookExtra := 0
        page.BookBackground := page.Add("Picture", "x0 y0 w480 h325", GetBookSmokeArtworkPath())
        name := AddBookLabel(page, 47, 91, 171, 17, "")
        tick := AddBookTick(page, 35, 92, (*) => 0)
        page.Show("Hide w480 h325")
        if !TryLoadBookPicture(page, ButtonPaint.Book)
            throw Error("Reduced Book native Picture load failed.")
        bounds := BookPictureBounds(page, name.Hwnd)
        tickBounds := BookPictureBounds(page, tick.Hwnd)
        if !IsObject(bounds) || !IsObject(tickBounds) || bounds.Width != tickBounds.Width
            || bounds.Height != tickBounds.Height || bounds.X <= tickBounds.X
            throw Error("Reduced Book controls disagree on physical artwork bounds.")
        rect := Buffer(16, 0)
        DllCall("GetClientRect", "Ptr", name.Hwnd, "Ptr", rect)
        w := NumGet(rect, 8, "Int"), h := NumGet(rect, 12, "Int")
        dc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr")
        screen := DllCall("GetDC", "Ptr", 0, "Ptr")
        try bitmap := DllCall("CreateCompatibleBitmap", "Ptr", screen, "Int", w, "Int", h, "Ptr")
        finally DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
        if !dc || !bitmap
            throw Error("Could not allocate reduced Book paint probe.")
        oldBitmap := DllCall("SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !CopyNativeBookPictureSlice(bounds, dc, w, h)
            throw Error("Native reduced Book Picture is not a device-sized bitmap.")
        points := [[0, 0], [w // 2, h // 2], [w - 1, h - 1]]
        expected := []
        for point in points
            expected.Push(DllCall("GetPixel", "Ptr", dc, "Int", point[1], "Int", point[2], "UInt"))
        PaintButtonToDC(name.Hwnd, dc)
        for index, point in points
            if expected[index] = 0xFFFFFFFF || expected[index] != DllCall("GetPixel",
                "Ptr", dc, "Int", point[1], "Int", point[2], "UInt")
                throw Error("Reduced Book name face differs from native Picture.")
        ; Full-size extended page: use the same physical native slice for every label.
        page.OwnedContentScale := 1.0
        page.BookBackground.Move(0, 0, 960, 758)
        name.Move(525, 236, 355, 24)
        extendedProbe := CreateExtendedBookArtwork(ButtonPaint.Book, 108)
        try
        {
            if !TryLoadBookPicture(page, extendedProbe)
                throw Error("Full-size extended Book native Picture load failed.")
            bounds := BookPictureBounds(page, name.Hwnd)
            ; Reuse a small sample DC; full-size face painting copies the same top-left pixels.
            if !IsObject(bounds) || !CopyNativeBookPictureSlice(bounds, dc, w, h)
                throw Error("Full-size extended Book has no exact native slice.")
            expected := []
            for point in points
                expected.Push(DllCall("GetPixel", "Ptr", dc, "Int", point[1], "Int", point[2], "UInt"))
            PaintButtonToDC(name.Hwnd, dc)
            for index, point in points
                if expected[index] = 0xFFFFFFFF || expected[index] != DllCall("GetPixel",
                    "Ptr", dc, "Int", point[1], "Int", point[2], "UInt")
                    throw Error("Full-size extended Book face differs from native Picture.")
        }
        finally DllCall("gdiplus\GdipDisposeImage", "Ptr", extendedProbe)
    }
    finally
    {
        if dc && oldBitmap && oldBitmap != -1
            DllCall("SelectObject", "Ptr", dc, "Ptr", oldBitmap)
        if bitmap
            DllCall("DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("DeleteDC", "Ptr", dc)
        if IsObject(page)
            page.Destroy()
        if image
            DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
        if threshold
            DllCall("gdiplus\GdipDisposeImage", "Ptr", threshold)
        if source
            DllCall("gdiplus\GdipDisposeImage", "Ptr", source)
    }
}

CheckExtendedBookArtwork()
{
    global ButtonPaint
    InitButtonPainter()
    source := ButtonPaint.Book
    image := CreateExtendedBookArtwork(source, 160)
    try
    {
        sw := 0, sh := 0, dw := 0, dh := 0
        DllCall("gdiplus\GdipGetImageWidth", "Ptr", source, "UInt*", &sw)
        DllCall("gdiplus\GdipGetImageHeight", "Ptr", source, "UInt*", &sh)
        DllCall("gdiplus\GdipGetImageWidth", "Ptr", image, "UInt*", &dw)
        DllCall("gdiplus\GdipGetImageHeight", "Ptr", image, "UInt*", &dh)
        if dw != sw || dh - sh != 2 * Ceil(160 * sh / 1300)
            throw Error("Extended Book artwork dimensions are incorrect.")
        for fraction in [0.15, 0.5, 0.85]
        {
            x := Floor(sw * fraction)
            for vertical in [0.12, 0.25, 0.75, 0.9]
            {
                y := Floor(sh * vertical)
                targetY := y + (vertical > 0.5 ? dh - sh : 0)
                before := 0, after := 0
                if DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", source,
                    "Int", x, "Int", y, "UInt*", &before)
                    || DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", image,
                        "Int", x, "Int", targetY, "UInt*", &after)
                    || before != after
                    throw Error("Original Book corner/footer pixels changed.")
            }
        }
    }
    finally DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
}

; Test the live parent transaction, including the invisible state induced
; by WM_SETREDRAW(FALSE), with independent requests from both columns.
CheckBookEditorArtworkAndCursors()
{
    global CharacterPage, CharacterRows, ButtonPaint
    savedPage := CharacterPage, savedRows := CharacterRows
    InitButtonPainter()
    savedImage := ButtonPaint.BookExtended
    ButtonPaint.BookExtended := 0
    page := CreateAccessibleLayoutGui()
    try
    {
        CharacterPage := page
        page.OwnedContentScale := 0.5
        page.BookExtra := 0
        page.BookFaceArtworkRevision := 0
        page.BookBackground := page.Add("Picture", "x0 y0 w480 h325", GetBookSmokeArtworkPath())
        avatar := page.Add("Text", "x10 y10 w30 h30 +0x100", "Avatar")
        details := page.Add("Text", "x100 y10 w60 h30 +0x100", "Show more")
        unrelated := page.Add("Text", "x100 y50 w60 h30", "Static")
        CharacterRows := [{Portrait: avatar}]
        page.CatalogView := {Rows: [{Details: details, Entry: {Id: "fixture"}}]}
        page.ExtensionBrowseActive := true
        if !IsCharacterBookCursorTarget(avatar.Hwnd) || !IsCharacterBookCursorTarget(details.Hwnd)
            || IsCharacterBookCursorTarget(unrelated.Hwnd)
            throw Error("Native clickable targets diverged.")
        page.ExtensionBrowseActive := false
        if IsCharacterBookCursorTarget(details.Hwnd)
            throw Error("Hidden catalog cursor target remained active.")
        if !ButtonPaint.BookEditor || BookArtworkSource(page) != ButtonPaint.Book
            throw Error("Book editor artwork missing or active prematurely.")
        for extra in [0, 96]
        {
            ApplyExtendedBookArtwork(page, extra)
            SetCharacterBookEditorArtwork(page, true)
            if BookArtworkSource(page) != ButtonPaint.BookEditor || page.BookExtra != extra
                throw Error("Editor artwork selection or height changed.")
            SetCharacterBookEditorArtwork(page, false)
            if BookArtworkSource(page) != ButtonPaint.Book || page.BookExtra != extra
                throw Error("Shield remained after leaving character editor.")
        }
    }
    finally
    {
        if ButtonPaint.BookExtended
            DllCall("gdiplus\GdipDisposeImage", "Ptr", ButtonPaint.BookExtended)
        ButtonPaint.BookExtended := savedImage
        page.Destroy()
        CharacterPage := savedPage
        CharacterRows := savedRows
    }
}

CheckSharedBookExpansion()
{
    global CharacterPage, LauncherGui, Profiles, ButtonPaint
    savedPage := IsSet(CharacterPage) ? CharacterPage : 0
    savedOwner := IsSet(LauncherGui) ? LauncherGui : 0
    savedProfiles := IsSet(Profiles) ? Profiles : []
    InitButtonPainter()
    ; The fixture owns only its temporary artwork, never a live Book image.
    savedImage := ButtonPaint.BookExtended
    ButtonPaint.BookExtended := 0
    owner := CreateAccessibleLayoutGui("-Caption -Border")
    page := CreateAccessibleLayoutGui("-Caption -Border +Owner" owner.Hwnd)
    try
    {
        LauncherGui := owner
        CharacterPage := page
        Profiles := []
        owner.Show("Hide x0 y0 w480 h360")
        page.OwnedContentScale := 0.5
        page.BookExtra := 0
        page.BookCharacterExtra := 0
        page.BookMacroExtra := 0
        page.BookBackground := page.Add("Picture", "x0 y0 w480 h325",
            GetBookSmokeArtworkPath())
        page.BookCloseButton := page.Add("Text", "x398 y288 w45 h15", "Close")
        page.Show("Hide w480 h325")
        if SetCharacterBookLayoutExtra("Characters", 100000) || GetCharacterBookExtra()
            throw Error("Actual-monitor capacity accepted an impossible Book height.")
        if !SetCharacterBookLayoutExtra("Characters", 64)
            || !SetCharacterBookLayoutExtra("Macros", 96)
            throw Error("Shared Book expansion refused a fitting fixture.")
        if GetCharacterBookExtra() != 96 || !ButtonPaint.BookExtended
            throw Error("Shared Book did not choose its larger request.")
        page.BookBackground.GetPos(, , &pictureW, &pictureH)
        page.BookCloseButton.GetPos(&footerX, &footerY, &footerW)
        rect := Buffer(16, 0)
        if !DllCall("GetWindowRect", "Ptr", page.Hwnd, "Ptr", rect)
            throw Error("Could not inspect the expanded hidden Book HWND.")
        windowW := NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int")
        windowH := NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")
        if pictureW != 480 || pictureH != BookS(746)
            || footerY != BookS(671) || footerX != BookS(795) || footerW != BookS(90)
            || windowW != Round(480 * A_ScreenDPI / 96)
            || windowH != Round(BookS(746) * A_ScreenDPI / 96)
            || DllCall("IsWindowVisible", "Ptr", page.Hwnd)
            throw Error("Expanded hidden Book parent/Picture/footer diverged.")
        ; An odd-sized request must retain exact logical geometry rather
        ; than rounding up to an artificial eight-pixel boundary.
        if !SetCharacterBookLayoutExtra("Macros", 97)
            || GetCharacterBookExtra() != 97
            throw Error("Book extension inflated an exact logical request.")
        page.BookBackground.GetPos(, , , &pictureH)
        if pictureH != BookS(747)
            throw Error("Exact Book extension and Picture height diverged.")
        if !SetCharacterBookLayoutExtra("Macros", 0)
            || GetCharacterBookExtra() != 64
            || !SetCharacterBookLayoutExtra("Characters", 0)
            || GetCharacterBookExtra() || ButtonPaint.BookExtended
            throw Error("Shared Book did not restore its independent requests.")
        page.BookBackground.GetPos(, , &pictureW, &pictureH)
        page.BookCloseButton.GetPos(&footerX, &footerY, &footerW)
        if pictureW != 480 || pictureH != 325 || footerY != BookS(575)
            || footerX != BookS(795) || footerW != BookS(90)
            throw Error("Shared Book did not restore Normal geometry.")
    }
    finally
    {
        if ButtonPaint.BookExtended
            DllCall("gdiplus\GdipDisposeImage", "Ptr", ButtonPaint.BookExtended)
        ButtonPaint.BookExtended := savedImage
        page.Destroy()
        owner.Destroy()
        CharacterPage := savedPage
        LauncherGui := savedOwner
        Profiles := savedProfiles
    }
}

; Run the actual ten-profile row reflow, not just the offline planner.
; Use disposable controls and real accessible Windows fonts; no profile
; files or user data are loaded or changed.
CheckCharacterCardFrameSurface()
{
    global BundledResourceRoot
    assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir
    for scale in [0.19, 0.38, 0.57]
    {
        width := Round(370 * scale / 0.38), height := Round(52 * scale / 0.38)
        rim := Max(3, Round(13 * scale))
        bitmap := 0, dc := 0, previous := 0
        try
        {
            bitmap := RenderLauncherMapFrame(assetRoot "\assets\controls\map-frame.png",
                width, height, scale, 13, 0xFF211A12, true)
            dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
            if !dc
                throw Error("Could not inspect compact card frame.")
            previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
            if !previous || previous = -1
                throw Error("Could not select compact card frame.")
            for band in [{Inset: 0, Color: 0x2E5776}, {Inset: 1, Color: 0x75B6D6},
                {Inset: rim - 1, Color: 0x518FB4}]
            {
                i := band.Inset
                Loop width - 2 * i
                {
                    x := i + A_Index - 1
                    if DllCall("gdi32\GetPixel", "Ptr", dc, "Int", x, "Int", i, "UInt") != band.Color
                        || DllCall("gdi32\GetPixel", "Ptr", dc, "Int", x, "Int", height - 1 - i, "UInt") != band.Color
                        throw Error("Compact character frame horizontal rail has a break.")
                }
                Loop height - 2 * i
                {
                    y := i + A_Index - 1
                    if DllCall("gdi32\GetPixel", "Ptr", dc, "Int", i, "Int", y, "UInt") != band.Color
                        || DllCall("gdi32\GetPixel", "Ptr", dc, "Int", width - 1 - i, "Int", y, "UInt") != band.Color
                        throw Error("Compact character frame vertical rail has a break.")
                }
            }
            if DllCall("gdi32\GetPixel", "Ptr", dc, "Int", width // 2, "Int", height // 2, "UInt") != 0x121A21
                throw Error("Compact card background is not the approved row color.")
        }
        finally
        {
            if previous && previous != -1
                DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
            if dc
                DllCall("gdi32\DeleteDC", "Ptr", dc)
            if bitmap
                DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        }
    }
}

CheckCharacterCardPortraitSurface()
{
    global BundledResourceRoot
    assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir
    sources := [GetCharacterLoginIconPath("Dark Elf", ""),
        assetRoot "\assets\controls\update-unread-circle.png"]
    for path in sources
    {
        for size in [40, 60]
        {
            bitmap := 0, dc := 0, previous := 0
            try
            {
                bitmap := RenderCharacterCardPortrait(path, size)
                definition := Buffer(A_PtrSize = 8 ? 32 : 24, 0)
                if !DllCall("gdi32\GetObjectW", "Ptr", bitmap, "Int", definition.Size, "Ptr", definition)
                    || NumGet(definition, 18, "UShort") != 24
                    || NumGet(definition, 4, "Int") != size
                    || NumGet(definition, 8, "Int") != size
                    throw Error("Character portrait is not an opaque, correctly sized 24-bit surface.")
                dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", 0, "Ptr")
                if !dc
                    throw Error("Could not inspect character portrait pixels.")
                previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
                if !previous || previous = -1
                    throw Error("Could not select character portrait for inspection.")
                if DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 0, "Int", 0, "UInt") != 0x121A21
                    throw Error("Transparent portrait corner did not composite to the row backdrop.")
                artworkPixels := 0
                Loop size
                {
                    y := A_Index - 1
                    Loop size
                    {
                        pixel := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", A_Index - 1, "Int", y, "UInt")
                        if pixel = 0x00FF00FF || pixel = 0xFFFFFFFF
                            throw Error("Character portrait contains a color-key pixel or unreadable pixel.")
                        if pixel != 0x121A21
                        {
                            artworkPixels += 1
                            if RegExMatch(path, "i)\.png$")
                            {
                                inset := Max(1, Round(size * 0.05))
                                x := A_Index - 1
                                if x < inset || x >= size - inset || y < inset || y >= size - inset
                                    throw Error("Custom portrait artwork exceeds the stock-size inset.")
                            }
                        }
                    }
                }
                if artworkPixels < 10
                    throw Error("Character portrait composited without visible artwork.")
            }
            finally
            {
                if previous && previous != -1
                    DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
                if dc
                    DllCall("gdi32\DeleteDC", "Ptr", dc)
                if bitmap
                    DllCall("gdi32\DeleteObject", "Ptr", bitmap)
            }
        }
    }
}

CheckTenCharacterBookExpansion()
{
    global CharacterPage, LauncherGui, Profiles, ButtonPaint, CharacterRows, ButtonFaces
    global CharacterDescription, AddCharacterButton, WipeCharacterButton
    global DataTransferButton, CharacterLimitNotice, MaxCharacters
    global CharacterListPage, AccessibilityTextSize, LauncherMorrowindFont
    savedPage := IsSet(CharacterPage) ? CharacterPage : 0
    savedOwner := IsSet(LauncherGui) ? LauncherGui : 0
    savedProfiles := IsSet(Profiles) ? Profiles : []
    savedRows := IsSet(CharacterRows) ? CharacterRows : []
    savedDescription := IsSet(CharacterDescription) ? CharacterDescription : 0
    savedAdd := IsSet(AddCharacterButton) ? AddCharacterButton : 0
    savedWipe := IsSet(WipeCharacterButton) ? WipeCharacterButton : 0
    savedTransfer := IsSet(DataTransferButton) ? DataTransferButton : 0
    savedNotice := IsSet(CharacterLimitNotice) ? CharacterLimitNotice : 0
    savedMax := MaxCharacters, savedListPage := CharacterListPage
    savedMode := AccessibilityTextSize
    savedImage := ButtonPaint.BookExtended
    ButtonPaint.BookExtended := 0
    owner := CreateAccessibleLayoutGui("-Caption -Border")
    page := CreateAccessibleLayoutGui("-Caption -Border +Owner" owner.Hwnd)
    try
    {
        LauncherGui := owner, CharacterPage := page
        Profiles := [], CharacterRows := [], MaxCharacters := 10, CharacterListPage := 1
        AccessibilityTextSize := "Extra Large"
        owner.Show("Hide x0 y0 w480 h360")
        page.BookExtra := 0, page.BookCharacterExtra := 0, page.BookMacroExtra := 0
        page.BookLayoutFixtureWorkArea := {Width: Round(1920 * A_ScreenDPI / 96), Height: Round(1200 * A_ScreenDPI / 96)}
        page.BookBackground := page.Add("Picture", "x0 y0 w960 h650",
            GetBookSmokeArtworkPath())
        SetAccessibleTextFont(page, "s11 Norm", LauncherMorrowindFont)
        CharacterDescription := page.Add("Text", "x70 y80 w390 h81 +Wrap",
            "This is a list of all your characters. You can add, edit, or delete your character details at any time. Please note that adding, editing, and deleting characters on this list does not impact them in-game!")
        page.BookCharacterDescription := CharacterDescription
        SetAccessibleTextFont(page, "s19 Norm", LauncherMorrowindFont)
        page.BookCharacterHeading := page.Add("Text", "x70 y45 w380 h30 Center", "Manage Characters")
        page.BookExtensionHeading := page.Add("Text", "x525 y45 w355 h30 Center", "Extensions")
        SetAccessibleTextFont(page, "s11 Norm", LauncherMorrowindFont)
        page.BookExtensionDescription := page.Add("Text", "x525 y80 w355 h48 +Wrap",
            "Extensions are small programs that enhance the launcher's functionality and improve your productivity in-game. Visit the Extension Browser to browse and install officially supported extensions directly from the launcher.")
        page.ExtensionTabs := [AddStyledButton(page, 525, 144, 175, 29, "Installed Extensions", (*) => 0),
            AddStyledButton(page, 705, 144, 175, 29, "Extension Browser", (*) => 0)]
        Loop 10
        {
            name := A_Index = 1 ? "UnbrokenBalmoraCharacterNameWithoutAnySpaces" : "A Long Character Name From Balmora " A_Index
            Profiles.Push({Name: name, Species: "Dark Elf", PortraitFile: ""})
            CharacterRows.Push(CreateCharacterBookRow(page, A_Index))
        }
        page.BookPreviousPage := AddStyledButton(page, 70, 490, 112, 30, "Previous", (*) => 0)
        page.BookNextPage := AddStyledButton(page, 328, 490, 112, 30, "Next", (*) => 0)
        page.BookPageLabel := page.Add("Text", "x184 y490 w142 h30", "")
        SetAccessibleTextFont(page, "s12 Norm", LauncherMorrowindFont)
        CharacterLimitNotice := AddBookLabel(page, 70, 429, 370, 25,
            "* You have reached the server character limit.")
        SetAccessibleTextFont(page, "s10 Bold", LauncherThemeFont())
        AddCharacterButton := page.Add("Text", "x70 y462 w120 h30", "Add character")
        WipeCharacterButton := page.Add("Text", "x70 y575 w370 h30", "Reset Character List")
        DataTransferButton := AddStyledButton(page, 70, 540, 370, 30, "Import Data", (*) => 0)
        page.BookCloseButton := page.Add("Text", "x795 y575 w90 h30", "Close")
        ScaleOwnedMenuContent(page, 0.5)
        page.BookBackground.Value := GetBookSmokeArtworkPath()
        page.Show("Hide w480 h325")
        ; Real measured rows must partition all ten profiles, not enlarge
        ; the Book until all ten stacked rows happen to fit simultaneously.
        if !ReflowAccessiblePopulatedCharacters()
            throw Error("Measured stacked character pages rejected.")
        if page.BookPages.Length < 2
            throw Error("Ten enlarged names did not create additional pages.")
        expectedIndex := 1, sharedActions := []
        for pageNumber, range in page.BookPages
        {
            CharacterListPage := pageNumber
            if !ReflowAccessiblePopulatedCharacters()
                throw Error("Could not reflow a measured character page.")
            importFace := ButtonFaces[DataTransferButton.Hwnd]
            if DataTransferButton.Visible || DataTransferButton.Enabled
                || importFace.Control.Visible || (importFace.HasOwnProp("Label") && IsObject(importFace.Label) && importFace.Label.Visible)
                throw Error("Populated book exposes Import Data.")
            rightY := BookHeadingCopyY(page.BookExtensionHeading, 525, 355, 30, 80)
            rightH := Max(BookS(48), MeasureAccessibleWrappedText(page.BookExtensionDescription,
                page.BookExtensionDescription.Text, BookS(351)) + BookS(4))
            PositionOfficialCatalogTabs(page, rightY, rightH)
            page.ExtensionTabs[1].GetPos(, &tabY)
            CharacterRows[1].Frame.GetPos(, &firstY)
            if tabY != firstY || tabY + 1 < BookS(rightY) + rightH + BookS(10)
                throw Error("Character frames and Extension tabs do not share the top anchor below the full extension description.")
            CharacterDescription.GetPos(, &copyY, , &copyH)
            previousBottom := copyY + copyH
            Loop range.Count
            {
                position := A_Index
                row := CharacterRows[position]
                if VisibleCharacterProfileIndex(position) != expectedIndex
                    || row.Name.Text != Profiles[expectedIndex].Name
                    throw Error("Character page action mapping is incorrect.")
                row.Frame.GetPos(&fx, &fy, &fw, &fh)
                row.Portrait.GetPos(&px, &py, &pw, &ph)
                row.Name.GetPos(&nx, &ny, &nw, &nh)
                if fy < previousBottom || Abs(pw - BookS(40)) > 1 || Abs(ph - BookS(40)) > 1
                    || py < fy || py + ph > fy + fh || nx < px + pw || ny < fy
                    || nx + nw > fx + fw || ny + nh > fy + fh
                    throw Error("Framed name or portrait leaves its row.")
                if row.PortraitPath != GetCharacterLoginIconPath("Dark Elf", "")
                    throw Error("The race image was not resolved through the login portrait system.")
                if !ButtonFaces[row.Name.Hwnd].CharacterNameOverflow
                    throw Error("Long name has no scrollable overflow.")
                previousRight := 0
                for actionIndex, action in [row.Play, row.Edit, row.Remove]
                {
                    action.GetPos(&bx, &by, &bw, &bh)
                    extent := MeasureAccessibleSingleLineText(action, action.Text)
                    if bw < extent.Width || bh < extent.Height || bx < previousRight
                        || bx + bw > fx + fw || by < fy || by + bh > fy + fh
                        || (by < ny + nh && bx < nx + nw)
                        throw Error("Fixed character actions clip or overlap.")
                    if expectedIndex = 1
                        sharedActions.Push({X: bx, W: bw, RelativeY: by - fy})
                    else if bx != sharedActions[actionIndex].X || bw != sharedActions[actionIndex].W
                        || by - fy != sharedActions[actionIndex].RelativeY
                        throw Error("Action geometry changes with name or page.")
                    previousRight := bx + bw
                }
                previousBottom := fy + fh
                expectedIndex += 1
            }
            if VisibleCharacterProfileIndex(range.Count + 1)
                throw Error("Hidden character row still has an active profile index.")
            CharacterLimitNotice.GetPos(, &noticeY, , &noticeH)
            AddCharacterButton.GetPos(&addX, &addY, &addW, &addH)
            DataTransferButton.GetPos(&exportX, &exportY, &exportW, &exportH)
            WipeCharacterButton.GetPos(&resetX, &resetY, &resetW, &resetH)
            if addX != exportX || exportX != resetX || exportW != resetW
                || addW > exportW || exportY < addY + addH || resetY < exportY + exportH
                throw Error("Character actions overlap or leave the left lane.")
            if Abs(noticeY - previousBottom - BookS(4)) > 2
                || Abs(addY - noticeY - noticeH - BookS(8)) > 2
                throw Error("Add character no longer follows the measured rows and notice.")
            for action in [AddCharacterButton, DataTransferButton, WipeCharacterButton]
            {
                action.GetPos(, , &actionW, &actionH)
                extent := MeasureAccessibleSingleLineText(action, action.Text)
                if actionW < extent.Width || actionH < extent.Height
                    throw Error("Character footer caption clips.")
            }
            page.BookCloseButton.GetPos(&closeX, &closeY, &closeW)
            if Abs(closeX + closeW - BookS(885)) > 1 || closeY != resetY
                throw Error("Close lost its right-aligned footer position.")
            if noticeY < previousBottom || addY < noticeY + noticeH
                throw Error("Character pagination overlaps limit notice or footer.")
        }
        if expectedIndex != Profiles.Length + 1
            throw Error("Measured pages skipped or duplicated characters.")
        page.InterfaceFontMode := AccessibilityTextSize
        AccessibilityTextSize := "Normal"
        RefreshCachedBookTextPreference(page)
        CharacterListPage := 1
        if !ReflowAccessiblePopulatedCharacters() || GetCharacterBookExtra()
            throw Error("Normal card layout did not restore the base Book.")
        if page.BookPages.Length < 2 || page.BookVisibleCount >= 10
            throw Error("Normal framed rows failed to paginate.")
        rightY := BookHeadingCopyY(page.BookExtensionHeading, 525, 355, 30, 80)
        rightH := Max(BookS(48), MeasureAccessibleWrappedText(page.BookExtensionDescription,
            page.BookExtensionDescription.Text, BookS(351)) + BookS(4))
        PositionOfficialCatalogTabs(page, rightY, rightH)
        page.ExtensionTabs[1].GetPos(, &tabY)
        CharacterRows[1].Frame.GetPos(, &firstY)
        if tabY != firstY || tabY + 1 < BookS(rightY) + rightH + BookS(10)
            throw Error("Normal character frames and Extension tabs do not align below the full extension description.")
        DataTransferButton.GetPos(&exportX, &exportY, &exportW)
        WipeCharacterButton.GetPos(&resetX, &resetY, &resetW)
        page.BookCloseButton.GetPos(&closeX, &closeY, &closeW)
        if closeX != BookS(795) || closeY != BookS(575) || closeW != BookS(90)
            || exportX != BookS(70) || exportY != BookS(540) || exportW != BookS(370)
            || resetX != BookS(70) || resetY != BookS(575) || resetW != BookS(370)
            throw Error("Normal footer anchors were not restored.")
        ; Exercise the actual empty/populated visibility contract without
        ; invoking the import picker or mutating any real character data.
        populatedProfiles := Profiles
        Profiles := []
        UpdateCharacterBookImportVisibility()
        if !DataTransferButton.Visible || !DataTransferButton.Enabled || !importFace.Control.Visible
            || (importFace.HasOwnProp("Label") && IsObject(importFace.Label) && !importFace.Label.Visible)
            throw Error("Empty book failed to retain Import Data.")
        Profiles := populatedProfiles
        UpdateCharacterBookImportVisibility()
        if DataTransferButton.Visible || DataTransferButton.Enabled || importFace.Control.Visible
            || (importFace.HasOwnProp("Label") && IsObject(importFace.Label) && importFace.Label.Visible)
            throw Error("Repopulated book exposes Import Data.")

    }
    finally
    {
        if ButtonPaint.BookExtended
            DllCall("gdiplus\GdipDisposeImage", "Ptr", ButtonPaint.BookExtended)
        ButtonPaint.BookExtended := savedImage
        DestroyScaledMenu(page)
        owner.Destroy()
        CharacterPage := savedPage, LauncherGui := savedOwner, Profiles := savedProfiles
        CharacterRows := savedRows, CharacterDescription := savedDescription
        AddCharacterButton := savedAdd, WipeCharacterButton := savedWipe
        DataTransferButton := savedTransfer, CharacterLimitNotice := savedNotice
        MaxCharacters := savedMax, CharacterListPage := savedListPage
        AccessibilityTextSize := savedMode
    }
}

CheckAccessibleBookNameWrapping()
{
    global AccessibilityTextSize
    savedMode := AccessibilityTextSize
    page := CreateAccessibleLayoutGui()
    try
    {
        AccessibilityTextSize := "Extra Large"
        SetAccessibleTextFont(page, "s12 Norm", LauncherThemeFont())
        original := "LongTokenWithoutSpacesLongTokenWithoutSpaces" Chr(0x1F600) "e" Chr(0x0301)
        control := page.Add("Text", "x0 y0 w100 h20", original)
        wrapped := PrepareAccessibleBookName(control, original, 100)
        if !InStr(wrapped, "`n") || !(StrReplace(wrapped, "`n") == original)
            || !(control.Text == original)
            throw Error("Long Book names must wrap without editing their source.")
        for line in StrSplit(wrapped, "`n")
            if MeasureAccessibleSingleLineText(control, line).Width > 100
                throw Error("A wrapped name line exceeds its measured width.")
        if InStr(wrapped, "e`n" Chr(0x0301))
            throw Error("A combining grapheme was split.")
        if !(PrepareAccessibleBookName(control, original, 100) == wrapped)
            throw Error("Cached name wrapping changed its output.")
    }
    finally
    {
        page.Destroy()
        AccessibilityTextSize := savedMode
    }
}

CheckMeasuredBookEditorGeometry()
{
    global CharacterPage, AccessibilityTextSize
    savedPage := IsSet(CharacterPage) ? CharacterPage : 0
    savedMode := AccessibilityTextSize
    try
    {
        for mode in ["Normal", "Large", "Extra Large"]
        {
            page := CreateAccessibleLayoutGui()
            try
            {
                CharacterPage := page
                AccessibilityTextSize := mode
                SetAccessibleTextFont(page, "s19 Norm", LauncherThemeFont())
                title := "Editing UnbrokenBalmoraCharacterNameWithoutSpaces"
                heading := page.Add("Text", "x525 y45 w360 h30 Center", title)
                SetAccessibleTextFont(page, "s10 Bold", LauncherThemeFont())
                rows := []
                for caption in ["Username", "Password", "Username screen delay (sec)",
                    "Password screen delay (sec)", "Character loading delay (sec)"]
                {
                    label := page.Add("Text", "x525 y100 w355 h22", caption)
                    input := page.Add("Edit", "x525 y123 w355 h25", "")
                    rows.Push({Label: label, Input: input})
                }
                SetAccessibleTextFont(page, "s13 Bold c241408", LauncherThemeFont())
                accountHeading := page.Add("Text", "x525 y82 w355 h24", GetBookEditorAccountHeading(1))
                autoLoginHeading := page.Add("Text", "x525 y228 w355 h24", "Auto Login")
                race := page.Add("Text", "x525 y424 w355 h24", "Race Info")
                SetAccessibleTextFont(page, "s10 Bold", LauncherThemeFont())
                combo := page.Add("DropDownList", "x525 y376 w355 h240", ["Select race...", "Original Character"])
                SetAccessibleTextFont(page, "s9 Norm", LauncherThemeFont())
                hint := page.Add("Text", "x525 y407 w355 h19", "Race: Dark Elf  |  Change portrait")
                SetAccessibleTextFont(page, "s10 Bold", LauncherThemeFont())
                reconnect := page.Add("Text", "x551 y432 w329 h24", "Auto reconnect on crash")
                SetAccessibleTextFont(page, "s10 Norm", LauncherThemeFont())
                save := page.Add("Text", "x635 y465 w140 h30", "Save changes")
                dismiss := page.Add("Text", "x685 y507 w30 h24", "X")
                controls := {Rows: rows, AccountHeading: accountHeading, AutoLoginHeading: autoLoginHeading,
                    SpeciesLabel: race, Species: combo, Hint: hint,
                    Reconnect: reconnect, Save: save, Dismiss: dismiss}
                for row in rows
                {
                    AssertBookEditorBold(row.Label)
                    AssertBookEditorBold(row.Input)
                }
                AssertBookEditorBold(combo)
                AssertBookEditorBold(reconnect)
                plan := PlanBookEditorGeometry(heading, title, controls, mode != "Normal")
                if mode = "Normal"
                {
                    if plan.TitleHeight != 30 || plan.AccountY != 82 || plan.AccountHeight != 24
                        || plan.Rows[1].Y != 118 || plan.Rows[2].Y != 176
                        || plan.SectionY != 236 || plan.SectionHeight != 24
                        || plan.Rows[3].Y != 272 || plan.Rows[5].Y != 372 || plan.RaceY != 432
                        || plan.DropdownY != 468 || plan.HintY != 499
                        || plan.ReconnectY != 524 || plan.SaveY != 557
                        || plan.DismissY != 599 || plan.Extra != 108
                        throw Error("Normal editor anchors changed.")
                }
                else
                {
                    if plan.TitleHeight < MeasureAccessibleWrappedText(heading, plan.Title, 352)
                        || !(StrReplace(plan.Title, "`n") == title) || !plan.FitsWidth
                        throw Error("Editor title clips or loses its original name.")
                    if plan.AccountY < 45 + plan.TitleHeight
                        || plan.AccountHeight < MeasureAccessibleWrappedText(accountHeading, accountHeading.Text, 351)
                        || plan.Rows[1].Y < plan.AccountY + plan.AccountHeight + 12
                        throw Error("Account heading clips or overlaps credentials.")
                    previous := plan.AccountY + plan.AccountHeight
                    for index, row in rows
                    {
                        metrics := plan.Rows[index]
                        if metrics.Y < previous
                            || metrics.LabelHeight < MeasureAccessibleWrappedText(row.Label, row.Label.Text, 351)
                            || metrics.InputHeight < MeasureAccessibleSingleLineText(row.Input, "Ag").Height
                            throw Error("Editor field clips or overlaps preceding content.")
                        previous := metrics.Y + metrics.LabelHeight + 1 + metrics.InputHeight
                    }
                    if plan.SectionY < plan.Rows[2].Y + plan.Rows[2].LabelHeight + 1 + plan.Rows[2].InputHeight + 12
                        || plan.SectionHeight < MeasureAccessibleWrappedText(autoLoginHeading, autoLoginHeading.Text, 351)
                        || plan.Rows[3].Y < plan.SectionY + plan.SectionHeight + 12
                        throw Error("Auto Login heading clips or overlaps credentials/delays.")
                    if plan.RaceY < previous + 12
                        || plan.RaceHeight < MeasureAccessibleWrappedText(race, race.Text, 351)
                        || plan.DropdownY < plan.RaceY + plan.RaceHeight + 12
                        || plan.HintY < plan.DropdownY
                        || plan.ReconnectY < plan.HintY + plan.HintHeight
                        || plan.SaveY < plan.ReconnectY + plan.ReconnectHeight
                        || plan.DismissY < plan.SaveY + plan.SaveHeight
                        throw Error("Measured editor stack or footer overlaps.")
                }
                if plan.Rows[2].Y - (plan.Rows[1].InputY + plan.Rows[1].InputHeight) < 10
                    throw Error("Username and password lack clear separation.")
                AssertBookEditorParchmentFit(plan)
                if GetBookEditorAccountHeading(0) != "Register Existing Character"
                    || GetBookEditorAccountHeading(1) != "Registered Character"
                    throw Error("Editor account caption does not match Add/Edit mode.")
                accountHeading.Text := GetBookEditorAccountHeading(0)
                newPlan := PlanBookEditorGeometry(heading, "Add New Character", controls, mode != "Normal")
                if newPlan.Rows[1].Y < newPlan.AccountY + newPlan.AccountHeight + 12
                    || (mode != "Normal" && newPlan.AccountHeight < MeasureAccessibleWrappedText(accountHeading, accountHeading.Text, 351))
                    throw Error("New account heading clips or overlaps fields.")
                AssertBookEditorParchmentFit(newPlan)
                accountHeading.Text := GetBookEditorAccountHeading(1)
                tight := PlanBookEditorGeometry(heading, title, controls, false, true)
                if tight.Rows[2].Y - Max(tight.Rows[1].Y + tight.Rows[1].LabelHeight,
                    tight.Rows[1].InputY + tight.Rows[1].InputHeight) < 9
                    throw Error("Compact credential rows lack clear separation.")
                if tight.Extra || tight.DismissY != tight.SaveY
                    || tight.DismissX < tight.SaveX + tight.SaveWidth + 12
                    || tight.Rows[1].Y < tight.AccountY + tight.AccountHeight + 8
                    || tight.Rows[3].Y < tight.SectionY + tight.SectionHeight + 8
                    || tight.DropdownY < tight.RaceY + tight.RaceHeight + 8
                    throw Error("Compact editor does not fit base book with separated headings.")
                AssertBookEditorParchmentFit(tight)
                tightMeasured := PlanBookEditorGeometry(heading, title, controls, true, true)
                AssertBookEditorParchmentFit(tightMeasured)
                previous := tightMeasured.AccountY + tightMeasured.AccountHeight
                for index, row in rows
                {
                    metrics := tightMeasured.Rows[index]
                    if metrics.Y < previous || metrics.InputY != metrics.Y
                        || metrics.InputX < 525 + metrics.LabelWidth + 8
                        || metrics.InputX + metrics.InputWidth > 880
                        || metrics.LabelHeight < MeasureAccessibleWrappedText(row.Label, row.Label.Text, metrics.LabelWidth - 4)
                        || metrics.InputHeight < MeasureAccessibleSingleLineText(row.Input, "Ag").Height
                        throw Error("Measured compact editor clips or overlaps fields.")
                    previous := Max(metrics.Y + metrics.LabelHeight, metrics.InputY + metrics.InputHeight)
                }
                hint.Text := ""
                compact := PlanBookEditorGeometry(heading, title, controls, mode != "Normal")
                if compact.SectionY != plan.SectionY || compact.Rows[3].Y != plan.Rows[3].Y
                    || compact.ReconnectY != compact.HintY + 7
                    || compact.ReconnectY >= plan.ReconnectY
                    || compact.SaveY < compact.ReconnectY + compact.ReconnectHeight
                    || compact.Extra > plan.Extra
                    throw Error("Hidden portrait hint reserves excess editor space.")
                AssertBookEditorParchmentFit(compact)
            }
            finally page.Destroy()
        }
    }
    finally
    {
        CharacterPage := savedPage
        AccessibilityTextSize := savedMode
    }
}

AssertBookEditorBold(control)
{
    font := DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
    definition := Buffer(92, 0) ; LOGFONTW
    if !font || DllCall("gdi32\GetObjectW", "Ptr", font, "Int", definition.Size,
        "Ptr", definition, "Int") != definition.Size || NumGet(definition, 16, "Int") < 700
        throw Error("Character editor field did not receive the bold font.")
}

AssertBookEditorParchmentFit(plan)
{
    if !plan.FitsWidth
        throw Error("Editor action exceeds the available parchment width.")
    if plan.ReconnectY + plan.ReconnectHeight + 5 > BookEditorSafeBottom(525, 355) + plan.Extra
        || plan.SaveY + plan.SaveHeight + 5 > BookEditorSafeBottom(plan.SaveX, plan.SaveWidth) + plan.Extra
        || plan.DismissY + plan.DismissHeight + 5 > BookEditorSafeBottom(plan.DismissX, plan.DismissWidth) + plan.Extra
        throw Error("Editor content crosses the tapered parchment boundary.")
}

CheckMeasuredLauncherEdgeControls()
{
    global AccessibilityTextSize, LauncherGui, LauncherControlLayout, ButtonFaces
    global LauncherExpansionToggle, LauncherChatToggle, DragStrip, LauncherMapToggle
    savedMode := AccessibilityTextSize
    savedMap := LauncherMapToggle
    savedGui := IsSet(LauncherGui) ? LauncherGui : 0
    savedLayout := LauncherControlLayout
    savedExpansion := IsSet(LauncherExpansionToggle) ? LauncherExpansionToggle : 0
    savedChat := IsSet(LauncherChatToggle) ? LauncherChatToggle : 0
    savedDrag := IsSet(DragStrip) ? DragStrip : 0
    panel := CreateAccessibleLayoutGui("-Caption -Border")
    buttons := []
    try
    {
        AccessibilityTextSize := "Normal"
        LauncherGui := panel
        LauncherExpansionToggle := AddStyledButton(panel, 0, 0, 190, 27,
            "Expansion Pack: Enabled", (*) => 0)
        LauncherChatToggle := AddStyledButton(panel, 0, 294, 45, 112, "Game Chat", (*) => 0)
        CreateLauncherMapToggle()
        buttons := [LauncherExpansionToggle, LauncherChatToggle, LauncherMapToggle]
        ButtonFaces[LauncherChatToggle.Hwnd].IsChatTab := true
        DragStrip := panel.Add("Text", "x205 y0 w589 h48 Center BackgroundTrans +0x100 +0x200", "Verifying Server Status...")
        CaptureLauncherControlLayout()
        for scale in [0.5, 1.0]
        {
            for mode in ["Normal", "Large", "Extra Large", "Normal"]
            {
                AccessibilityTextSize := mode
                for button in buttons
                    ApplyLauncherButtonFont(ButtonFaces[button.Hwnd], scale)
                ApplyLauncherStatusFont(scale)
                ReflowLauncherAccessibleEdgeControls(scale)
                CheckLauncherStatusCaptionAlignment(DragStrip, scale)
                LauncherExpansionToggle.GetPos(, , &ew, &eh)
                LauncherChatToggle.GetPos(, &ty, &tw, &th)
                DragStrip.GetPos(&dx, &dy, &dw, &dh)
                LauncherMapToggle.GetPos(&mx, &my, &mw, &mh)
                if mx + mw != Round(960 * scale) || my != ty || mw != tw || mh != th
                    throw Error("Map tab does not mirror the measured Game Chat tab.")
                if dy != 0 || dh != Round(48 * scale)
                    throw Error("Server status alignment changed the drag hit area.")
                if mode = "Normal"
                {
                    if ew != Round(190 * scale) || eh != Round(27 * scale)
                        || ty != Round(294 * scale) || tw != Round(45 * scale)
                        || th != Round(112 * scale) || dx != Round(205 * scale)
                        throw Error("Normal launcher edge geometry changed.")
                }
                else
                {
                    for caption in ["Expansion Pack: Enabled", "Expansion Pack: Disabled", "Expansion Pack: Unverified"]
                    {
                        extent := MeasureAccessibleSingleLineText(LauncherExpansionToggle, caption)
                        if ew < extent.Width + 4 || eh < extent.Height + 2
                            throw Error("Expansion state caption clips.")
                    }
                    for sideTab in [LauncherChatToggle, LauncherMapToggle]
                    {
                        metrics := MeasureLauncherChatCaption(sideTab, scale)
                        if Round(tw * A_ScreenDPI / 96) < metrics.RequiredWidth
                            || Round(th * A_ScreenDPI / 96) < metrics.RequiredHeight
                            throw Error("Measured side-tab caption clips.")
                    }
                    if dx < ew || dx + dw != Round(794 * scale)
                        throw Error("Measured launcher edge controls clip or overlap.")
                }
            }
        }
    }
    finally
    {
        for button in buttons
            UnregisterThemedControl(button)
        panel.Destroy()
        LauncherGui := savedGui, LauncherControlLayout := savedLayout
        LauncherExpansionToggle := savedExpansion, LauncherChatToggle := savedChat, DragStrip := savedDrag
        LauncherMapToggle := savedMap
        AccessibilityTextSize := savedMode
    }
}

; Use the real scaled status font, native extents and shared painter helper.
; Test all four captions without contacting Discord or changing live state.
CheckLauncherStatusCaptionAlignment(control, scale)
{
    client := Buffer(16, 0)
    if !DllCall("GetClientRect", "Ptr", control.Hwnd, "Ptr", client)
        throw OSError()
    height := NumGet(client, 12, "Int")
    dc := DllCall("GetDC", "Ptr", control.Hwnd, "Ptr")
    if !dc
        throw OSError()
    saved := 0
    try
    {
        saved := DllCall("SaveDC", "Ptr", dc, "Int")
        font := DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
        if !saved || !font
            throw Error("Status alignment fixture cannot select the native font.")
        DllCall("SelectObject", "Ptr", dc, "Ptr", font)
        radius := Max(1, Round(height / 32))
        for caption in ["Verifying Server Status...", "Server Online!", "Server Offline", "Server Status Unknown"]
        {
            extent := Buffer(8, 0)
            if !DllCall("GetTextExtentPoint32W", "Ptr", dc, "WStr", caption,
                "Int", StrLen(caption), "Ptr", extent)
                throw Error("Status alignment fixture cannot measure the caption.")
            needed := NumGet(extent, 4, "Int") + 2 * radius
            rowHeight := GetLauncherStatusCaptionHeight(dc, caption, height, radius)
            target := Round(height * 3 / 4)
            if rowHeight < target || rowHeight > height || rowHeight < Min(height, needed)
                throw Error("Status caption row clips or exceeds the drag strip.")
            if needed <= target && rowHeight != target
                throw Error("Status caption is not aligned with the upper header row.")
        }
    }
    finally
    {
        if saved
            DllCall("RestoreDC", "Ptr", dc, "Int", saved)
        DllCall("ReleaseDC", "Ptr", control.Hwnd, "Ptr", dc)
    }
}

CheckMeasuredFooterVersionAndLoginCard()
{
    global AccessibilityTextSize, LoginProgressGui, LoginProgressRows
    global LoginProgressCompletion, LoginProgressCharacterName
    global LoginProgressName, LoginProgressMode, LoginProgressStage, LoginProgressStageStarted
    savedMode := AccessibilityTextSize
    savedGui := LoginProgressGui, savedRows := LoginProgressRows, savedFooter := LoginProgressCompletion
    savedCharacter := LoginProgressCharacterName
    savedName := LoginProgressName, savedLoginMode := LoginProgressMode
    savedStage := LoginProgressStage, savedStarted := LoginProgressStageStarted
    panel := CreateAccessibleLayoutGui()
    try
    {
        label := panel.Add("Text", "x12 y685 w240 h24 +0x200", "v0.1.21-alpha.1")
        for scale in [0.5, 1.0]
        {
            for mode in ["Normal", "Large", "Extra Large", "Normal"]
            {
                AccessibilityTextSize := mode
                label.SetFont("s" Max(5, Round(AccessibilityFontSize(12) * scale)), LauncherThemeFont())
                rect := GetLauncherVersionLabelRect(label, scale, Round(240 * scale))
                label.Move(Round(12 * scale), rect.Y, rect.W, rect.H)
                if rect.Y + rect.H != Round(709 * scale)
                    || rect.H < Ceil(ReleaseNoteLineHeight(label) / GetLauncherBadgeDpiScale()) + 2
                    || rect.W < LauncherVersionLabelRequiredWidth(label)
                    throw Error("Enlarged footer text clips or sinks.")
                for count in [1, 24, 100]
                {
                    diameter := LauncherUnreadBadgeDiameter(count, scale)
                    badgeY := GetLauncherUnreadBadgeY(label, diameter, scale)
                    badgeX := GetLauncherUnreadBadgeX(label, scale)
                    if badgeY < 0 || badgeY + diameter > Round(714 * scale)
                        || badgeX + diameter >= Round(820 * scale)
                        throw Error("Enlarged footer badge exceeds the available launcher footer.")
                    if badgeY != Min(Round(rect.Y + (rect.H - diameter) / 2), Round(714 * scale) - diameter)
                        throw Error("Footer badge is not aligned to the measured label.")
                }
            }
        }
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            for area in [{X: 0, Y: 0, Width: 1920, Height: 1080},
                {X: 10, Y: 20, Width: 640, Height: 360}]
            {
                LoginProgressName := "Long Character Name Without Clipping"
                layout := FitAccessibleGameLoginProgress(area, area, A_ScreenDPI / 96, LoginProgressName)
                if !IsObject(layout) || layout.Height > area.Height || layout.Width > area.Width
                    || layout.Y + layout.Height != area.Y + area.Height - (layout.X - area.X)
                    throw Error("Measured login strip exceeds game client or loses bottom anchor.")
                LoginProgressGui := 0
                CreateGameLoginProgress(layout)
                try
                {
                    plan := layout.Plan
                    LoginProgressGui.ProgressFrame.GetPos(&fx, &fy, &fw, &fh)
                    if fx != 0 || fy != 0 || fw != layout.Width || fh != layout.Height
                        throw Error("Login strip frame bitmap does not cover the planned window.")
                    LoginProgressCharacterName.GetPos(&nx, &ny, &nw, &nh)
                    LoginProgressGui.ProgressPortrait.GetPos(&px, &py, &pw, &ph)
                    if nx < px + pw || nh < MeasureAccessibleWrappedText(LoginProgressCharacterName, plan.NameDisplay, nw)
                        || ny < plan.Rim || ny + nh > plan.Rim + plan.BodyH
                        throw Error("Login profile clips or overlaps portrait.")
                    if LoginProgressRows.Length != 3 || pw != plan.Portrait
                        throw Error("Login strip must contain three stages and the measured portrait.")
                    for stage in [1, 2, 3, 4, 5]
                    {
                        LoginProgressStage := Min(stage, 4)
                        LoginProgressMode := stage >= 4 ? "complete" : "login"
                        LoginProgressStageStarted := A_TickCount - (stage = 5 ? 2000 : stage = 4 ? 1000 : 0)
                        RenderGameLoginProgress()
                        previousRight := plan.Rim + plan.ProfileW
                        for index, row in LoginProgressRows
                        {
                            row.Picture.GetPos(&x, &y, &w, &h)
                            if x < previousRight + plan.Divider || y != plan.Rim || h != plan.BodyH
                                || h < MeasureAccessibleWrappedText(LoginProgressGui.ProgressStageFont, row.Caption, w - 2 * plan.Pad)
                                || (index < stage && row.Fill != 100) || (index > stage && row.Fill != 0)
                                || (index = stage && row.Fill >= 100)
                                throw Error("Login stage fill, text or geometry invalid.")
                            previousRight := x + w
                        }
                        LoginProgressCompletion.GetPos(&x, &y, &w, &h)
                        if x < previousRight + plan.Divider || x + w > layout.Width - plan.Rim
                            || y != plan.Rim || h != plan.BodyH || LoginProgressGui.ProgressComplete != (stage = 5)
                            || (stage < 4 && LoginProgressGui.ProgressFinishFill != 0)
                            || (stage = 4 && (LoginProgressGui.ProgressFinishFill < 50 || LoginProgressGui.ProgressFinishFill >= 100))
                            || (stage = 5 && LoginProgressGui.ProgressFinishFill != 100)
                            throw Error("Login completion cell clips, has invalid fill or completes prematurely.")
                    }
                }
                finally
                {
                    LoginProgressGui.Destroy()
                    LoginProgressGui := 0
                }
            }
        }
    }
    finally
    {
        if IsObject(LoginProgressGui) && LoginProgressGui != savedGui
            try LoginProgressGui.Destroy()
        panel.Destroy()
        LoginProgressGui := savedGui, LoginProgressRows := savedRows, LoginProgressCompletion := savedFooter
        LoginProgressCharacterName := savedCharacter
        LoginProgressName := savedName, LoginProgressMode := savedLoginMode
        LoginProgressStage := savedStage, LoginProgressStageStarted := savedStarted
        AccessibilityTextSize := savedMode
    }
}

CheckMeasuredVersionStatusHeader()
{
    global AccessibilityTextSize
    for channel in ["alpha", "beta", "live"]
    {
        if GetUpdatePreviewHeading(channel, "hotfix") != "A New Patch Is Available, S'wit!"
            throw Error("Hotfix heading must not repeat installed version.")
    }
    if GetUpdatePreviewHeading("alpha", "update") != "A New Alpha Is Available, S'wit!"
        || GetUpdatePreviewHeading("beta", "update") != "A New Beta Is Available, S'wit!"
        || GetUpdatePreviewHeading("live", "update") != "A New Stable Release Is Available, Fetcher!"
        throw Error("Incorrect feature release heading.")
    titles := Map("current", "You're All Caught Up, Fetcher!", "disabled", "Automatic Updates Are Unavailable",
        "error", "Unable to Check for Updates", "download", "Unable to Download Update",
        "verification", "Update Verification Failed", "prepare", "Unable to Prepare Update")
    saved := AccessibilityTextSize
    try
    {
        for mode in ["Normal", "Large", "Extra Large"]
        for state, expected in titles
        {
            AccessibilityTextSize := mode
            copy := GetUpdateStatusCopy(state)
            if copy.Title != expected
                throw Error("Incorrect update status heading: " state)
            expectedMessage := state = "current" ? "You're running the latest version of tes3np."
                : state = "disabled" ? "Visit GitHub Releases to download updates manually."
                : "Please try again later. Your installed version has not been changed."
            if copy.Message != expectedMessage
                throw Error("Incorrect update status description: " state)
            panel := Gui("-DPIScale")
            try
            {
                SetAccessibleTextFont(panel, "s14 Bold", LauncherThemeFont())
                title := panel.Add("Text", "x30 y20 w740 h38", copy.Title)
                SetAccessibleTextFont(panel, "s10", LauncherThemeFont())
                message := panel.Add("Text", "x30 y65 w740 h30", copy.Message)
                SetAccessibleTextFont(panel, "s12 Bold", LauncherThemeFont())
                heading := panel.Add("Text", "x30 y123 w430 h30", "Release Notes")
                SetAccessibleTextFont(panel, "s9", LauncherThemeFont())
                build := panel.Add("Text", "x482 y129 w288 h22", "Build: v0.1.21-alpha.1")
                extra := ReflowVersionStatusHeader(title, message, heading, build)
                heading.GetPos(, &hy, , &hh)
                build.GetPos(, &by, , &bh)
                if mode = "Normal"
                {
                    if extra || hy != 123 || by != 129 || bh != 22
                        throw Error("Normal Version Status header changed.")
                }
                else if 158 + extra < Max(hy + hh, by + bh) + 5
                    || bh < MeasureAccessibleWrappedText(build, build.Text, 280)
                    throw Error("Enlarged Version Status Build label overlaps notes frame.")
            }
            finally panel.Destroy()
        }
    }
    finally AccessibilityTextSize := saved
}

CheckInterfaceTextAccessibility()
{
    global AccessibilityTextSize, V016SettingsScale
    oldMode := AccessibilityTextSize, oldScale := V016SettingsScale
    try FileAppend("CHECK: CheckAccessibleLayoutPreflight (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckAccessibleLayoutPreflight()
    try FileAppend("CHECK: CheckMeasuredAccessibleBookPreflight (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckMeasuredAccessibleBookPreflight()
    try FileAppend("CHECK: CheckMeasuredV016SettingsCopy (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckMeasuredV016SettingsCopy()
    CheckV016AutoMaximizeOption()
    CheckV016MainSettingsCompatibility()
    CheckV016SettingsSavePlanning()
    try FileAppend("CHECK: CheckMeasuredV016ActionRows (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckMeasuredV016ActionRows()
    CheckV016DiagnosticsSpacing()
    CheckClipboardDiagnosticSources()
    try FileAppend("CHECK: CheckMeasuredEmptyMacroBook (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckMeasuredEmptyMacroBook()
    try FileAppend("CHECK: CheckMeasuredPopulatedMacroBook (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckMeasuredPopulatedMacroBook()
    try FileAppend("CHECK: CheckExtendedBookArtwork (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckExtendedBookArtwork()
    CheckBookEditorArtworkAndCursors()
    try FileAppend("CHECK: CheckReducedBookPicture (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckReducedBookPicture()
    try FileAppend("CHECK: CheckSharedBookExpansion (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckSharedBookExpansion()
    try FileAppend("CHECK: CheckTenCharacterBookExpansion (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckCharacterCardFrameSurface()
    CheckCharacterCardPortraitSurface()
    CheckTenCharacterBookExpansion()
    try FileAppend("CHECK: CheckAccessibleBookNameWrapping (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckAccessibleBookNameWrapping()
    try FileAppend("CHECK: CheckMeasuredBookEditorGeometry (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckMeasuredBookEditorGeometry()
    if !CheckNativeMacroInputReadability()
        throw Error("Native extension input text sizing or scaled field geometry failed.")
    if !CheckNativeMacroRowActionLayout()
        throw Error("Native selected-row action layout failed.")
    try FileAppend("PASS: native extension input text and measured geometry at all text sizes and 50/70/100 percent" Chr(10), "*")
    CheckMeasuredVersionStatusHeader()
    CheckMeasuredLauncherEdgeControls()
    try FileAppend("CHECK: CheckMeasuredFooterVersionAndLoginCard (DPI=" A_ScreenDPI ")" Chr(10), "*")
    CheckMeasuredFooterVersionAndLoginCard()
    try
    {
        bodyHeights := [], settingsHeights := []
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            V016SettingsScale := 1.0
            panel := Gui("-DPIScale")
            try
            {
                SetAccessibleTextFont(panel, "s11 Norm c382314", LauncherThemeFont())
                body := panel.Add("Text", "x4 y4 w330 h40", "Character and settings copy")
                bodyHeights.Push(NativeInterfaceFontHeight(body))
                SetAccessibleTextFont(body, "c241408")
                if NativeInterfaceFontHeight(body) != bodyHeights[bodyHeights.Length]
                    throw Error("Changing a font color incorrectly resized its text.")
                SetAccessibleTextFont(panel, "s" V016Font(13) " Norm c241408", LauncherThemeFont())
                settingsLabel := panel.Add("Text", "x4 y48 w330 h40", "Settings section label")
                settingsHeights.Push(NativeInterfaceFontHeight(settingsLabel))
            }
            finally panel.Destroy()
        }
        if bodyHeights[1] >= bodyHeights[2] || bodyHeights[2] >= bodyHeights[3]
            || settingsHeights[1] >= settingsHeights[2]
            || settingsHeights[2] >= settingsHeights[3]
            throw Error("Interface Text choice does not enlarge native body and settings labels.")
        AccessibilityTextSize := "Normal"
        book := Gui("-DPIScale")
        try
        {
            SetAccessibleTextFont(book, "s11 Norm", LauncherThemeFont())
            label := book.Add("Text", "x20 y20 w300 h30", "Cached character menu")
            book.InterfaceFontMode := "Normal"
            label.GetPos(&x, &y, &width, &height)
            before := NativeInterfaceFontHeight(label)
            AccessibilityTextSize := "Extra Large"
            RefreshCachedBookTextPreference(book)
            if NativeInterfaceFontHeight(label) <= before
                throw Error("Cached Character Book kept its old font size.")
            label.GetPos(&ax, &ay, &aw, &ah)
            if ax != x || ay != y || aw != width || ah != height
                throw Error("Cached font refresh moved a character control.")
            if !book.HasOwnProp("OwnedGeneratedFonts") || !book.OwnedGeneratedFonts.Length
                throw Error("Cached Character Book did not own its generated fonts.")
        }
        finally DestroyScaledMenu(book)
        try FileAppend("PASS: Interface Text scales native copy and cached books without changing hit targets" Chr(10), "*")
    }
    finally
    {
        AccessibilityTextSize := oldMode
        V016SettingsScale := oldScale
    }
}

; A closed update GUI must not crash a still-dispatching native mouse callback.
; This reproduces WM_LBUTTONDOWN arriving after the modal is destroyed but
; before its OnMessage callback has been removed from the global dispatcher.
CheckUpdateNoteCallbackLifetime()
{
    dialog := Gui("-DPIScale", "Disposed update callback check")
    viewport := dialog.Add("Text", "x0 y0 w40 h40", "")
    track := dialog.Add("Text", "x40 y0 w12 h40", "")
    thumb := dialog.Add("Text", "x40 y0 w12 h12", "")
    dialogHwnd := dialog.Hwnd
    viewportHwnd := viewport.Hwnd
    trackHwnd := track.Hwnd
    thumbHwnd := thumb.Hwnd
    page := {MaxOffset: 2, Offset: 1, Closed: false}
    drag := {Active: false, Timer: 0, PanelHwnd: dialogHwnd}
    refresh := (*) => 0
    dialog.Destroy()
    if DllCall("user32\IsWindow", "Ptr", dialogHwnd, "Int")
        throw Error("Disposed update test dialog was not destroyed.")
    StartUpdateNotesDrag(dialogHwnd, thumbHwnd, trackHwnd, drag, page, refresh,
        0, 0, 0, dialogHwnd)
    UpdateNotesMouseWheel(viewportHwnd, page, refresh, 0, 0, 0, dialogHwnd)
    page.Closed := true
    StartUpdateNotesDrag(dialogHwnd, thumbHwnd, trackHwnd, drag, page, refresh,
        0, 0, 0, dialogHwnd)
    UpdateNotesMouseWheel(viewportHwnd, page, refresh, 0, 0, 0, dialogHwnd)
    try FileAppend("PASS: native update mouse callbacks ignore destroyed modal HWNDs" Chr(10), "*")
}

; Exercise the actual composited native note row, rather than assuming that
; static layout checks can detect a one-frame gold-background erase.
CheckBufferedReleaseNoteRow(row)
{
    global UpdateNoteRowPaintState
    if !IsSet(UpdateNoteRowPaintState) || !UpdateNoteRowPaintState.Has(row.Hwnd)
        throw Error("Visible release-note row has no dedicated buffered painter.")
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", row.Hwnd, "Ptr", bounds, "Int")
        throw OSError()
    width := NumGet(bounds, 8, "Int"), height := NumGet(bounds, 12, "Int")
    sourceDC := DllCall("user32\GetDC", "Ptr", row.Hwnd, "Ptr")
    memoryDC := 0, bitmap := 0, oldBitmap := 0
    try
    {
        memoryDC := DllCall("gdi32\CreateCompatibleDC", "Ptr", sourceDC, "Ptr")
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", sourceDC, "Int", width, "Int", height, "Ptr")
        if !memoryDC || !bitmap
            throw OSError()
        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", bitmap, "Ptr")
        ; Send WM_PRINTCLIENT through the installed native Static subclass.
        DllCall("user32\SendMessageW", "Ptr", row.Hwnd, "UInt", 0x0318,
            "Ptr", memoryDC, "Ptr", 4)
        pixel := DllCall("gdi32\GetPixel", "Ptr", memoryDC, "Int", width - 3,
            "Int", height - 3, "UInt")
        if pixel != 0x081017 ; COLORREF of exact #171008 background
            throw Error("A painted release-note row exposed a non-dark background.")
        ; A solid dark bitmap would also pass the background check while
        ; silently dropping all lettering. Require at least one glyph pixel.
        hasTextPixel := false
        Loop Min(width - 3, 200)
        {
            sampleX := A_Index
            Loop Min(height - 2, 32)
            {
                sampleY := A_Index
                sample := DllCall("gdi32\GetPixel", "Ptr", memoryDC, "Int", sampleX,
                    "Int", sampleY, "UInt")
                if sample != 0x081017 && sample != 0xFFFFFFFF
                {
                    hasTextPixel := true
                    break
                }
            }
            if hasTextPixel
                break
        }
        if !hasTextPixel
            throw Error("A buffered release-note row painted its background but not its lettering.")
    }
    finally
    {
        if oldBitmap
            DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", oldBitmap, "Ptr")
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        if memoryDC
            DllCall("gdi32\DeleteDC", "Ptr", memoryDC)
        if sourceDC
            DllCall("user32\ReleaseDC", "Ptr", row.Hwnd, "Ptr", sourceDC)
    }
}

; The owned-menu probe already runs on Windows in CI. Use its disposable owner
; to exercise the real display refresh and release-note rows at both extremes.
; Exercise the real union screenshot, not just a black window enlarged
; over a small old-size bitmap. Use native Gui backdrops with known pixels so
; the Windows smoke fails if the new outer area is blank/black/misplaced.
CheckExtremeDisplayFrameCoverage()
{
    cases := [
        {X: 160, Y: 150, Width: 240, Height: 180,
            Target: {X: 70, Y: 60, Width: 480, Height: 360}, Expanded: true},
        {X: 70, Y: 60, Width: 480, Height: 360,
            Target: {X: 160, Y: 150, Width: 240, Height: 180}, Expanded: false}
    ]
    for testcase in cases
    {
        left := Min(testcase.X, testcase.Target.X)
        top := Min(testcase.Y, testcase.Target.Y)
        right := Max(testcase.X + testcase.Width, testcase.Target.X + testcase.Target.Width)
        bottom := Max(testcase.Y + testcase.Height, testcase.Target.Y + testcase.Target.Height)
        width := right - left, height := bottom - top
        ; These disposable fixtures must be unobstructed for a real desktop
        ; BitBlt test. Keep their z-order isolated from other desktop windows
        ; without activating either fixture or modifying production windows.
        backdrop := Gui("-Caption -Border -DPIScale +ToolWindow +AlwaysOnTop +E0x08000000")
        backdrop.BackColor := "426B93" ; distinct nonblack real-screen area
        source := Gui("-Caption -Border -DPIScale +ToolWindow +AlwaysOnTop +E0x08000000 +Owner" backdrop.Hwnd)
        source.BackColor := "946734"
        frame := 0
        memoryDC := 0, sourceDC := 0, oldBitmap := 0
        try
        {
            backdrop.Show("NA x" left " y" top " w" width " h" height)
            source.Show("NA x" testcase.X " y" testcase.Y
                " w" testcase.Width " h" testcase.Height)
            DllCall("RedrawWindow", "Ptr", backdrop.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0181)
            DllCall("RedrawWindow", "Ptr", source.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0181)
            ; A brand-new synthetic source can be WS_VISIBLE and repainted
            ; while the desktop compositor still presents its prior pixels.
            ; Wait briefly in this TEST ONLY until the fixture itself appears
            ; in the screen DC, then let the desktop composition settle.
            readyPixel := 0xFFFFFFFF, backdropPixel := 0xFFFFFFFF
            Loop 80
            {
                probeDC := DllCall("GetDC", "Ptr", 0, "Ptr")
                if !probeDC
                    throw OSError()
                try
                {
                    readyPixel := DllCall("GetPixel", "Ptr", probeDC,
                        "Int", testcase.X + 15, "Int", testcase.Y + 15, "UInt")
                    if testcase.Expanded
                        backdropPixel := DllCall("GetPixel", "Ptr", probeDC,
                            "Int", left + 15, "Int", top + 15, "UInt")
                }
                finally DllCall("ReleaseDC", "Ptr", 0, "Ptr", probeDC)
                if readyPixel = 0x346794 && (!testcase.Expanded || backdropPixel = 0x936B42)
                    break
                Sleep(25)
            }
            if readyPixel != 0x346794 || (testcase.Expanded && backdropPixel != 0x936B42)
                throw Error("Synthetic desktop fixture not visible. Source="
                    Format("0x{:06X}", readyPixel)
                    (testcase.Expanded ? " backdrop=" Format("0x{:06X}", backdropPixel) : "")
                    ". Keep the desktop unlocked and unobstructed.")
            Sleep(80) ; compositor readiness of synthetic fixture only
            frame := CaptureInterfaceFrame(source, false, testcase.Target)
            if !IsObject(frame) || !IsObject(frame.Gui) || !frame.Bitmap
                throw Error("The full desktop-union screenshot could not be captured.")
            if frame.Expanded != testcase.Expanded
                throw Error("The capture did not recognize an extreme-size transition.")
            if frame.SourceX != testcase.X || frame.SourceY != testcase.Y
                || frame.SourceWidth != testcase.Width || frame.SourceHeight != testcase.Height
                throw Error("Expanded frame lost its original loading-card anchor.")
            bounds := Buffer(16, 0)
            if !DllCall("GetWindowRect", "Ptr", frame.Gui.Hwnd, "Ptr", bounds, "Int")
                throw OSError()
            if NumGet(bounds, 0, "Int") != left || NumGet(bounds, 4, "Int") != top
                || NumGet(bounds, 8, "Int") != right || NumGet(bounds, 12, "Int") != bottom
                throw Error("Captured union does not cover both launcher rectangles.")
            frame.Face.GetPos(&fx, &fy, &fw, &fh)
            if fx != 0 || fy != 0 || fw != width || fh != height
                throw Error("The full-union image does not fill the full cover or was stretched.")
            sourceDC := DllCall("GetDC", "Ptr", 0, "Ptr")
            memoryDC := DllCall("CreateCompatibleDC", "Ptr", sourceDC, "Ptr")
            if !sourceDC || !memoryDC
                throw OSError()
            oldBitmap := DllCall("SelectObject", "Ptr", memoryDC, "Ptr", frame.Bitmap, "Ptr")
            ; Read a pixel safely within the old launcher and require the
            ; snapshot to reproduce its native background, not a fake matte.
            innerX := testcase.X - left + 15
            innerY := testcase.Y - top + 15
            inner := DllCall("GetPixel", "Ptr", memoryDC, "Int", innerX, "Int", innerY, "UInt")
            if inner != 0x346794 ; old launcher RGB #946734, COLORREF #346794
            {
                ; Print only fixture RGB values; no desktop content or paths.
                sourceWindowDC := DllCall("GetDC", "Ptr", source.Hwnd, "Ptr")
                actualWindowColor := DllCall("GetPixel", "Ptr", sourceWindowDC,
                    "Int", 15, "Int", 15, "UInt")
                DllCall("ReleaseDC", "Ptr", source.Hwnd, "Ptr", sourceWindowDC)
                directScreenColor := DllCall("GetPixel", "Ptr", sourceDC,
                    "Int", testcase.X + 15, "Int", testcase.Y + 15, "UInt")
                throw Error("The original launcher pixels were not preserved. "
                    "Bitmap=" Format("0x{:06X}", inner)
                    " sourceDC=" Format("0x{:06X}", actualWindowColor)
                    " desktopDC=" Format("0x{:06X}", directScreenColor) ".")
            }
            if testcase.Expanded
            {
                ; This point is outside the small source but inside the 100%
                ; target. It MUST contain the actual colored desktop behind
                ; the source, not a synthesized opaque black rectangle.
                outer := DllCall("GetPixel", "Ptr", memoryDC, "Int", 15, "Int", 15, "UInt")
                if outer != 0x936B42 ; desktop RGB #426B93, COLORREF #936B42
                    throw Error("The expanded screenshot contains a blank/black outer region.")
            }
        }
        finally
        {
            if oldBitmap
                DllCall("SelectObject", "Ptr", memoryDC, "Ptr", oldBitmap, "Ptr")
            if memoryDC
                DllCall("DeleteDC", "Ptr", memoryDC)
            if sourceDC
                DllCall("ReleaseDC", "Ptr", 0, "Ptr", sourceDC)
            if IsObject(frame)
                ReleaseCapturedInterfaceFrame(frame)
            source.Destroy()
            backdrop.Destroy()
        }
    }
}

AssertLauncherFaceBitmapReleased(entry)
{
    if !entry.HasOwnProp("DeleteResult")
        throw Error("Cache entry did not reach native bitmap retirement.")
    if !entry.DeleteResult || !entry.ReleaseFlushBefore || !entry.ReleaseFlushAfter
        || entry.ReleaseDataBytes
        throw Error("Native bitmap retirement failed: handle=" Format("0x{:X}", entry.Bitmap)
            " DeleteObject=" entry.DeleteResult " flushBefore=" entry.ReleaseFlushBefore
            " flushAfter=" entry.ReleaseFlushAfter " GetObjectW bytes=" entry.ReleaseDataBytes
            " GetObjectType=" entry.ReleaseType)
}

CheckLauncherFaceReuse()
{
    global LauncherGui, LauncherScale, AccessibilityTextSize, EnhancedReadability
    global ButtonFaces, LauncherFaceCache, LauncherChatOpen, LauncherMapOpen
    savedGui := LauncherGui, savedScale := LauncherScale, savedText := AccessibilityTextSize
    savedContrast := EnhancedReadability, savedChat := LauncherChatOpen, savedMap := LauncherMapOpen
    panel := Gui("-DPIScale")
    dc := 0, bitmap := 0, oldBitmap := 0, screen := 0
    controls := []
    try
    {
        LauncherGui := panel
        LauncherScale := 100, AccessibilityTextSize := "Normal", EnhancedReadability := false
        action := AddLauncherButton(447, "Start New Adventure", (*) => 0)
        controls.Push(action)
        card := AddInfoCard(82, 75, 280, 220, "Quest", "Native cached card test", 151)
        controls.Push(card)
        chat := AddStyledButton(panel, 0, 294, 45, 112, "Game Chat", (*) => 0)
        controls.Push(chat)
        ButtonFaces[chat.Hwnd].IsChatTab := true
        mapTab := AddStyledButton(panel, 915, 294, 45, 112, "Server Map", (*) => 0)
        controls.Push(mapTab)
        ButtonFaces[mapTab.Hwnd].IsChatTab := true
        ButtonFaces[mapTab.Hwnd].IsMapTab := true
        settingsEdge := AddStyledButton(panel, 820, 684, 140, 32, "Launcher Settings", (*) => 0)
        expansionEdge := AddStyledButton(panel, 0, 0, 190, 27, "Expansion Pack: Disabled", (*) => 0)
        for edge in [settingsEdge, expansionEdge]
        {
            controls.Push(edge)
            ButtonFaces[edge.Hwnd].LauncherEdgeButton := true
        }
        if LauncherFaceCacheEligible({Window: savedGui.Hwnd})
            throw Error("Face cache included an unrelated owner.")
        screen := DllCall("GetDC", "Ptr", 0, "Ptr")
        dc := DllCall("CreateCompatibleDC", "Ptr", screen, "Ptr")
        bitmap := DllCall("CreateCompatibleBitmap", "Ptr", screen, "Int", 512, "Int", 512, "Ptr")
        oldBitmap := DllCall("SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !screen || !dc || !bitmap || !oldBitmap || oldBitmap = -1
            throw Error("Could not create face reuse test surface.")
        for percent in [100, 50]
        {
            LauncherScale := percent
            ratio := percent / 100
            previousFaces := Map()
            for control in controls
                if LauncherFaceCache.Has(control.Hwnd) && LauncherFaceCache[control.Hwnd].Has("normal")
                    previousFaces[control.Hwnd] := LauncherFaceCache[control.Hwnd]["normal"]
            action.Move(0, 0, Round(220 * ratio), Round(48 * ratio))
            card.Move(0, 0, Round(280 * ratio), Round(220 * ratio))
            chat.Move(0, 0, Round(45 * ratio), Round(112 * ratio))
            mapTab.Move(0, 0, Round(45 * ratio), Round(112 * ratio))
            settingsEdge.Move(Round(820 * ratio), Round(684 * ratio), Round(140 * ratio), Round(32 * ratio))
            expansionEdge.Move(0, 0, Round(190 * ratio), Round(27 * ratio))
            if DllCall("IsWindowVisible", "Ptr", panel.Hwnd)
                throw Error("Initial face preparation fixture must start hidden.")
            if !PrepareInitialLauncherFaces() || DllCall("IsWindowVisible", "Ptr", panel.Hwnd)
                throw Error("Initial face preparation failed or exposed the hidden window.")
            for control in controls
            {
                handle := control.Hwnd
                previous := previousFaces.Has(handle) ? previousFaces[handle] : 0
                if !LauncherFaceCache.Has(handle) || !LauncherFaceCache[handle].Has("normal")
                    throw Error("Initial face was not prepared while hidden.")
                cached := LauncherFaceCache[handle]["normal"]
                PaintButtonToDC(handle, dc)
                if LauncherFaceCache[handle]["normal"] != cached
                    throw Error("First paint reconstructed a prepared face.")
                if percent = 50 && IsObject(previous)
                {
                    if previous = cached
                        throw Error("Changed geometry retained old bitmap.")
                    AssertLauncherFaceBitmapReleased(previous)
                }
                PaintButtonToDC(handle, dc)
                if LauncherFaceCache[handle]["normal"] != cached
                    throw Error("Unchanged face was rendered again.")
                ; Compare native output with the same original painter, not a mock.
                item := Buffer(A_PtrSize = 8 ? 64 : 48, 0)
                rect := A_PtrSize = 8 ? 40 : 28
                NumPut("Ptr", handle, item, A_PtrSize = 8 ? 24 : 20)
                NumPut("Ptr", dc, item, A_PtrSize = 8 ? 32 : 24)
                DllCall("GetClientRect", "Ptr", handle, "Ptr", item.Ptr + rect)
                w := NumGet(item, rect + 8, "Int"), h := NumGet(item, rect + 12, "Int")
                samples := []
                Loop 5
                {
                    sy := (A_Index * h) // 6
                    Loop 5
                    {
                        sx := (A_Index * w) // 6
                        samples.Push({X: sx, Y: sy,
                            Color: DllCall("GetPixel", "Ptr", dc, "Int", sx, "Int", sy, "UInt")})
                    }
                }
                if !RenderButtonFace(0, item.Ptr)
                    throw Error("Original renderer failed.")
                for sample in samples
                    if sample.Color = 0xFFFFFFFF || sample.Color != DllCall("GetPixel", "Ptr", dc,
                        "Int", sample.X, "Int", sample.Y, "UInt")
                        throw Error("Reused face differed from original pixels.")
            }
            ; Compare actual edge-button corners with the launcher slice,
            ; independently of the button renderer and without live toggles.
            for edge in [settingsEdge, expansionEdge]
            {
                origin := Buffer(8, 0), rect := Buffer(16, 0)
                DllCall("MapWindowPoints", "Ptr", edge.Hwnd, "Ptr", panel.Hwnd, "Ptr", origin, "UInt", 1)
                DllCall("GetClientRect", "Ptr", edge.Hwnd, "Ptr", rect)
                ew := NumGet(rect, 8, "Int"), eh := NumGet(rect, 12, "Int")
                backdropScale := (A_ScreenDPI / 96) * ratio
                graphics := 0
                if DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
                    throw Error("Could not create launcher edge test graphics.")
                try
                {
                    DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 7)
                    DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0xFFC6A369)
                    PaintLauncherBackgroundSlice(graphics, NumGet(origin, 0, "Int") / backdropScale,
                        NumGet(origin, 4, "Int") / backdropScale, backdropScale)
                }
                finally DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
                corners := []
                for px in [0, ew - 1]
                    for py in [0, eh - 1]
                        corners.Push({X: px, Y: py, Color: DllCall("GetPixel", "Ptr", dc, "Int", px, "Int", py, "UInt")})
                PaintButtonToDC(edge.Hwnd, dc)
                for corner in corners
                    if !ButtonArtworkPixelNear(DllCall("GetPixel", "Ptr", dc, "Int", corner.X, "Int", corner.Y, "UInt"), corner.Color)
                        throw Error("Launcher edge button corner does not match the stone background.")
            }
            before := LauncherFaceCache[action.Hwnd]["normal"]
            action.Text := "Returning Fetcher " percent
            PaintButtonToDC(action.Hwnd, dc)
            if LauncherFaceCache[action.Hwnd]["normal"] = before
                throw Error("Changed action caption retained stale bitmap.")
            AssertLauncherFaceBitmapReleased(before)
            before := LauncherFaceCache[action.Hwnd]["normal"]
            action.SetFont("s" (percent = 100 ? 14 : 15) " Bold", LauncherThemeFont())
            PaintButtonToDC(action.Hwnd, dc)
            if LauncherFaceCache[action.Hwnd]["normal"] = before
                throw Error("Changed native font retained stale bitmap.")
            AssertLauncherFaceBitmapReleased(before)
            for state in ["hover", "down", "normal"]
            {
                ButtonFaces[action.Hwnd].State := state
                PaintButtonToDC(action.Hwnd, dc)
            }
            if LauncherFaceCache[action.Hwnd].Count != 3
                throw Error("Face state cache was not bounded to three entries.")
            before := LauncherFaceCache[action.Hwnd]["normal"]
            EnhancedReadability := !EnhancedReadability
            PaintButtonToDC(action.Hwnd, dc)
            if LauncherFaceCache[action.Hwnd]["normal"] = before
                throw Error("Contrast change retained stale bitmap.")
            AssertLauncherFaceBitmapReleased(before)
            ; Preserve the two-pixel native white frame on both tabs.
            for sideTab in [chat, mapTab]
            {
                bounds := Buffer(16, 0)
                DllCall("GetClientRect", "Ptr", sideTab.Hwnd, "Ptr", bounds)
                cw := NumGet(bounds, 8, "Int"), ch := NumGet(bounds, 12, "Int")
                for enabled in [true, false]
                {
                    sideTab.Enabled := enabled
                    for state in ["normal", "hover", "down"]
                    {
                        ButtonFaces[sideTab.Hwnd].State := state
                        PaintButtonToDC(sideTab.Hwnd, dc)
                        for px in [cw // 4, cw // 2, 3 * cw // 4]
                            for py in [0, 1, ch - 2, ch - 1]
                                if DllCall("GetPixel", "Ptr", dc, "Int", px, "Int", py, "UInt") != 0xFFFFFF
                                    throw Error("Game Chat rim must have no exposed gap.")
                        for py in [ch // 4, ch // 2, 3 * ch // 4]
                            for px in [0, 1, cw - 2, cw - 1]
                                if DllCall("GetPixel", "Ptr", dc, "Int", px, "Int", py, "UInt") != 0xFFFFFF
                                    throw Error("Side-tab vertical frame has a gap.")
                    }
                }
                sideTab.Enabled := true
                ButtonFaces[sideTab.Hwnd].State := "normal"
                PaintButtonToDC(sideTab.Hwnd, dc)
                before := LauncherFaceCache[sideTab.Hwnd]["normal"]
                if sideTab = chat
                    LauncherChatOpen := !LauncherChatOpen
                else
                    LauncherMapOpen := !LauncherMapOpen
                PaintButtonToDC(sideTab.Hwnd, dc)
                if LauncherFaceCache[sideTab.Hwnd]["normal"] = before
                    throw Error("Side-tab direction retained stale bitmap.")
                AssertLauncherFaceBitmapReleased(before)
                ; Use the actual face painter without overlaid rotated glyphs.
                ; Both orientations must share the bronze gradient, with an
                ; opaque face over contrasting background colors.
                face := ButtonFaces[sideTab.Hwnd], previousContrast := EnhancedReadability
                EnhancedReadability := false
                try
                {
                    for enabled in [true, false]
                    {
                        sideTab.Enabled := enabled
                        disabledPixel := -1, normalPixel := -1
                        for state in ["normal", "hover", "down"]
                        {
                            face.State := state, samples := []
                            for backdrop in [0xFFBE1834, 0xFFE8D4A3]
                            {
                                graphics := 0
                                if DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
                                    throw Error("Could not create side-tab test graphics.")
                                try
                                {
                                    DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", backdrop)
                                    PaintButtonArtwork(graphics, face, cw, ch, 0)
                                }
                                finally DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
                                upper := DllCall("GetPixel", "Ptr", dc, "Int", cw // 2, "Int", Round(ch * 0.25), "UInt")
                                lower := DllCall("GetPixel", "Ptr", dc, "Int", cw // 2, "Int", Round(ch * 0.80), "UInt")
                                if upper = 0xFFFFFFFF || lower = 0xFFFFFFFF || upper = lower
                                    throw Error("Side-tab gradient is missing.")
                                if samples.Length && (upper != samples[1] || lower != samples[2])
                                    throw Error("Side-tab face is not opaque.")
                                if !samples.Length
                                    samples := [upper, lower]
                            }
                            if enabled && state = "normal"
                            {
                                normalPixel := upper
                                if !ButtonArtworkPixelNear(upper, 0x60849F, 14)
                                    || !ButtonArtworkPixelNear(lower, 0x3A5C77, 14)
                                    throw Error("Side-tab face differs from shared bronze gradient.")
                            }
                            else if enabled && upper = normalPixel
                                throw Error("Side-tab interaction feedback is missing.")
                            if !enabled
                            {
                                if state = "normal"
                                    disabledPixel := upper
                                else if upper != disabledPixel
                                    throw Error("Disabled side tab responds to pointer state.")
                            }
                        }
                    }
                }
                finally
                {
                    sideTab.Enabled := true
                    face.State := "normal"
                    EnhancedReadability := previousContrast
                }
                PaintButtonToDC(sideTab.Hwnd, dc)
            }
        }
        for control in controls
        {
            handle := control.Hwnd
            released := []
            for state, entry in LauncherFaceCache[handle]
                released.Push(entry)
            UnregisterThemedControl(control)
            ; Check the actual deletion and immediate BITMAP query for every entry,
            ; not a later type lookup after unrelated native calls can reuse a handle.
            for entry in released
                AssertLauncherFaceBitmapReleased(entry)
            if LauncherFaceCache.Has(handle)
                throw Error("Unregistered control retained face cache.")
        }
        try FileAppend("PASS: hidden initial face preparation, reuse, original pixels, input invalidation and GDI cleanup at 50 and 100 percent" Chr(10), "*")
    }
    finally
    {
        for control in controls
            UnregisterThemedControl(control)
        panel.Destroy()
        if oldBitmap && oldBitmap != -1
            DllCall("SelectObject", "Ptr", dc, "Ptr", oldBitmap)
        if bitmap
            DllCall("DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("DeleteDC", "Ptr", dc)
        if screen
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
        LauncherGui := savedGui, LauncherScale := savedScale, AccessibilityTextSize := savedText
        EnhancedReadability := savedContrast, LauncherChatOpen := savedChat, LauncherMapOpen := savedMap
    }
}

; Use the production painter and cache on a disposable, hidden Character Book.
; Repeated paints simulate restoration without overriding native window state.
CheckCharacterBookFaceReuse()
{
    global CharacterPage, ButtonFaces, ButtonPaint, LauncherFaceCache, AccessibilityTextSize
    global EnhancedReadability
    savedPage := IsSet(CharacterPage) ? CharacterPage : 0
    savedMode := AccessibilityTextSize, savedContrast := EnhancedReadability
    InitButtonPainter()
    savedImage := ButtonPaint.BookExtended
    ButtonPaint.BookExtended := 0
    page := CreateAccessibleLayoutGui("-Caption -Border")
    dc := 0, bitmap := 0, oldBitmap := 0, screen := 0
    controls := []
    try
    {
        CharacterPage := page, AccessibilityTextSize := "Normal", EnhancedReadability := false
        page.BookExtra := 0, page.BookFaceArtworkRevision := 0
        page.BookBackground := page.Add("Picture", "x0 y0 w960 h650", GetBookSmokeArtworkPath())
        name := AddBookLabel(page, 95, 164, 140, 23, "Test Character")
        action := AddStyledButton(page, 240, 164, 55, 22, "Play", (*) => 0)
        tick := AddBookTick(page, 70, 166, (*) => 0)
        controls := [name, action, tick]
        page.Show("Hide w960 h650")
        screen := DllCall("GetDC", "Ptr", 0, "Ptr")
        dc := DllCall("CreateCompatibleDC", "Ptr", screen, "Ptr")
        bitmap := DllCall("CreateCompatibleBitmap", "Ptr", screen, "Int", 1024, "Int", 512, "Ptr")
        oldBitmap := DllCall("SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !screen || !dc || !bitmap || !oldBitmap || oldBitmap = -1
            throw Error("Could not create Book face cache test surface.")
        for scale in [1.0, 0.5]
        {
            previousFaces := Map()
            for control in controls
                if LauncherFaceCache.Has(control.Hwnd) && LauncherFaceCache[control.Hwnd].Has("normal")
                    previousFaces[control.Hwnd] := LauncherFaceCache[control.Hwnd]["normal"]
            ApplyCharacterBookScale(scale)
            for control in controls
            {
                handle := control.Hwnd
                if !CharacterBookFaceCacheEligible(ButtonFaces[handle])
                    throw Error("Character Book face was not cache eligible.")
                PaintButtonToDC(handle, dc)
                cached := LauncherFaceCache[handle]["normal"]
                if previousFaces.Has(handle)
                {
                    if previousFaces[handle] = cached
                        throw Error("Changed Book scale retained old bitmap.")
                    AssertLauncherFaceBitmapReleased(previousFaces[handle])
                }
                PaintButtonToDC(handle, dc)
                if LauncherFaceCache[handle]["normal"] != cached
                    throw Error("Unchanged Book face was rendered again.")
                item := Buffer(A_PtrSize = 8 ? 64 : 48, 0)
                rect := A_PtrSize = 8 ? 40 : 28
                NumPut("Ptr", handle, item, A_PtrSize = 8 ? 24 : 20)
                NumPut("Ptr", dc, item, A_PtrSize = 8 ? 32 : 24)
                DllCall("GetClientRect", "Ptr", handle, "Ptr", item.Ptr + rect)
                w := NumGet(item, rect + 8, "Int"), h := NumGet(item, rect + 12, "Int")
                samples := []
                for sy in [h // 4, h // 2, 3 * h // 4]
                    for sx in [w // 4, w // 2, 3 * w // 4]
                        samples.Push({X: sx, Y: sy, Color: DllCall("GetPixel", "Ptr", dc,
                            "Int", sx, "Int", sy, "UInt")})
                if !RenderButtonFace(0, item.Ptr)
                    throw Error("Original Book renderer failed.")
                for sample in samples
                    if sample.Color = 0xFFFFFFFF || sample.Color != DllCall("GetPixel", "Ptr", dc,
                        "Int", sample.X, "Int", sample.Y, "UInt")
                        throw Error("Reused Book face differed from original pixels.")
            }
            before := LauncherFaceCache[tick.Hwnd]["normal"]
            SetBookTick(tick, !ButtonFaces[tick.Hwnd].Checked)
            AssertBookFaceCacheReplacement(tick, dc, before)
            before := LauncherFaceCache[name.Hwnd]["normal"]
            name.Text := "Renamed Character " scale
            AssertBookFaceCacheReplacement(name, dc, before)
            before := LauncherFaceCache[name.Hwnd]["normal"]
            ButtonFaces[name.Hwnd].AccessibleWrappedName := true
            ButtonFaces[name.Hwnd].AccessibleNameText := "Wrapped name " scale
            AssertBookFaceCacheReplacement(name, dc, before)
            before := LauncherFaceCache[action.Hwnd]["normal"]
            ButtonFaces[action.Hwnd].MacroSelected := scale = 1.0
            AssertBookFaceCacheReplacement(action, dc, before)
            before := LauncherFaceCache[action.Hwnd]["normal"]
            ButtonFaces[action.Hwnd].AccessibleWrappedButton := scale = 1.0
            AssertBookFaceCacheReplacement(action, dc, before)
            before := LauncherFaceCache[action.Hwnd]["normal"]
            action.GetPos(&x, &y, &w, &h)
            action.Move(x + 3, y + 2)
            AssertBookFaceCacheReplacement(action, dc, before)
            before := LauncherFaceCache[action.Hwnd]["normal"]
            ApplyExtendedBookArtwork(page, 80)
            AssertBookFaceCacheReplacement(action, dc, before)
            before := LauncherFaceCache[action.Hwnd]["normal"]
            ApplyExtendedBookArtwork(page, 0)
            AssertBookFaceCacheReplacement(action, dc, before)
            for state in ["hover", "down", "normal"]
            {
                ButtonFaces[action.Hwnd].State := state
                PaintButtonToDC(action.Hwnd, dc)
            }
            if LauncherFaceCache[action.Hwnd].Count != 3
                throw Error("Book cache exceeded three interaction states.")
        }
        for control in controls
        {
            handle := control.Hwnd
            released := []
            for state, entry in LauncherFaceCache[handle]
                released.Push(entry)
            UnregisterThemedControl(control)
            for entry in released
                AssertLauncherFaceBitmapReleased(entry)
            if LauncherFaceCache.Has(handle)
                throw Error("Unregistered Book control retained face cache.")
        }
        try FileAppend("PASS: Character Book native face reuse, original pixels, state/artwork invalidation and GDI cleanup" Chr(10), "*")
    }
    finally
    {
        for control in controls
            UnregisterThemedControl(control)
        DestroyScaledMenu(page)
        if ButtonPaint.BookExtended
            DllCall("gdiplus\GdipDisposeImage", "Ptr", ButtonPaint.BookExtended)
        ButtonPaint.BookExtended := savedImage
        CharacterPage := savedPage, AccessibilityTextSize := savedMode, EnhancedReadability := savedContrast
        if oldBitmap && oldBitmap != -1
            DllCall("SelectObject", "Ptr", dc, "Ptr", oldBitmap)
        if bitmap
            DllCall("DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("DeleteDC", "Ptr", dc)
        if screen
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
    }
}

AssertBookFaceCacheReplacement(control, dc, previous)
{
    global LauncherFaceCache
    PaintButtonToDC(control.Hwnd, dc)
    if LauncherFaceCache[control.Hwnd]["normal"] = previous
        throw Error("Changed Book face input retained stale bitmap.")
    AssertLauncherFaceBitmapReleased(previous)
}

CheckLauncherMapShell()
{
    global LauncherGui, LauncherMapToggle, LauncherMapPanel, LauncherMapOpen, LauncherScale, AccessibilityTextSize
    savedGui := LauncherGui, savedToggle := LauncherMapToggle, savedPanel := LauncherMapPanel
    savedOpen := LauncherMapOpen, savedScale := LauncherScale, savedText := AccessibilityTextSize
    owner := Gui("-Caption -Border -DPIScale")
    try
    {
        LauncherGui := owner, LauncherMapToggle := 0, LauncherMapPanel := 0, LauncherMapOpen := false
        LauncherScale := 50, AccessibilityTextSize := "Normal"
        CreateLauncherMapToggle()
        LauncherMapToggle.Move(458, 147, 22, 56)
        owner.Show("NA x40 y40 w480 h358")
        if LauncherMapToggle.Text != "Server Map" || LauncherSideTabDirection(false) != 1
            || LauncherSideTabDirection(true) != -1 || LauncherSideTabDirection(false, true) != -1
            || LauncherSideTabDirection(true, true) != 1
            throw Error("Map arrow states must reverse without changing Game Chat.")
        for percent in [30, 40, 50, 60, 70, 80, 90, 100]
        {
            scale := percent / 100
            tabWidth := Round(45 * scale)
            tabHeight := Round(112 * scale)
            ; Cover longer Server Map advances as well as short captions.
            for mapAdvance in [Round(46 * scale), Round(75 * scale), Round(95 * scale)]
            {
                for shift in [0, 1]
                {
                    baseline := GetLauncherMapCaptionBaseline(tabHeight, mapAdvance, shift)
                    if Abs(2 * (baseline - shift) - mapAdvance - tabHeight) > 1
                        throw Error("Map caption must remain vertically centered.")
                }
            }
            for fontHeight in [Round(16 * scale), Round(23 * scale), Round(30 * scale)]
            {
                widthLimit := GetLauncherMapTabLanes(tabWidth, 1, scale).AvailableCaptionWidth
                fittedHeight := Min(fontHeight, widthLimit)
                lanes := GetLauncherMapTabLanes(tabWidth, fittedHeight, scale)
                if lanes.ArrowX - lanes.ArrowHalf <= lanes.CaptionX + fittedHeight
                    || lanes.ArrowHalf < Max(1, Round(4 * scale))
                    || lanes.ArrowX + lanes.ArrowHalf > tabWidth - Max(1, Round(2 * scale))
                    throw Error("Map arrow must follow the caption without overlap.")
                if lanes.CaptionX != lanes.CaptionPad
                    || lanes.CaptionPad <= Max(1, Round(2 * scale))
                    throw Error("Map caption must retain its inward left-edge inset.")
            }
        }
        manual := ParseLauncherMapBounds("-100,50,480,405")
        if !IsObject(manual) || manual.X != -100 || manual.W != 480
            || IsObject(ParseLauncherMapBounds("auto")) || IsObject(ParseLauncherMapBounds("0,0,-1,20"))
            throw Error("Map saved bounds must validate.")
        moved := ResizeLauncherMapBounds(manual, 16, 20, 30)
        grown := ResizeLauncherMapBounds(manual, 10, 100, 80)
        clamped := ClampLauncherMapBounds(manual, {L: -1280, T: 0, R: 0, B: 720})
        if moved.X != -80 || moved.Y != 80 || grown.W != 580 || grown.H != 485 || clamped.X != -480
            || ClampLauncherMapBounds({X: -700, Y: 50, W: 144, H: 122}, {L: -1280, T: 0, R: 0, B: 720}).W != 144
            || LauncherMapFrameHit(2, 2, 480, 405, 7, 51) != 5
            || LauncherMapFrameHit(100, 25, 480, 405, 7, 51) != 16
            || LauncherMapFrameHit(100, 100, 480, 405, 7, 51)
            throw Error("Map manual placement geometry failed.")
        work := {L: 0, T: 0, R: 1920, B: 1080}
        leftEdge := GetLauncherMapPlacement({L: 0, T: 0, R: 960, B: 716}, work)
        rightEdge := GetLauncherMapPlacement({L: 960, T: 0, R: 1920, B: 716}, work)
        if !leftEdge.Available || !rightEdge.Available || leftEdge.X != 964
            || rightEdge.X + rightEdge.W != 956 || leftEdge.W != 480 || rightEdge.W != 480
            throw Error("Map must prefer the right and switch sides without shrinking when space permits.")
        ; A launcher filling its monitor must not collapse or close the panel.
        tight := {L: 0, T: 0, R: 960, B: 716}
        constrained := GetLauncherMapPlacement(tight, tight)
        if !constrained.Available || constrained.W != 480 || constrained.H != 405
            || constrained.X + constrained.W != tight.R
            throw Error("Map must stay open and clamp to the work area when neither side fits.")
        for work in [{L: 0, T: 0, R: 1280, B: 716}, {L: -1280, T: -100, R: 0, B: 616}]
        {
            Loop 17
            {
                x := work.L - 160 + (A_Index - 1) * 50
                placement := GetLauncherMapPlacement({L: x, T: work.T - 40, R: x + 960, B: work.T + 676}, work)
                if !placement.Available || placement.W <= 0 || placement.H <= 0
                    || placement.X < work.L || placement.Y < work.T
                    || placement.X + placement.W > work.R || placement.Y + placement.H > work.B
                    throw Error("Map edge movement must retain a usable on-screen placement.")
            }
        }
        if GetLauncherMapPlacement(tight, {L: 0, T: 0, R: 0, B: 716}).Available
            throw Error("Map must reject invalid work-area bounds.")
        Loop 2
        {
            SetLauncherMapOpen(!LauncherMapOpen, false)
            if !LauncherMapOpen || !IsObject(LauncherMapPanel)
                || !DllCall("IsWindowVisible", "Ptr", LauncherMapPanel.Hwnd)
                || DllCall("GetWindow", "Ptr", LauncherMapPanel.Hwnd, "UInt", 4, "Ptr") != owner.Hwnd
                || LauncherMapPanel.MapTitle.Text != "Drak's Server Map" || LauncherMapPanel.MapViewport.Text != ""
                || LauncherMapPanel.MapBrowserStarted || LauncherMapPanel.MapBrowserPid
                throw Error("Map shell did not open as an empty owned panel.")
            ownerRect := Buffer(16, 0), mapRect := Buffer(16, 0)
            if !DllCall("GetWindowRect", "Ptr", owner.Hwnd, "Ptr", ownerRect)
                || !DllCall("GetWindowRect", "Ptr", LauncherMapPanel.Hwnd, "Ptr", mapRect)
                throw Error("Could not read Map docking bounds.")
            monitor := MonitorFromPoint((NumGet(ownerRect, 0, "Int") + NumGet(ownerRect, 8, "Int")) // 2,
                (NumGet(ownerRect, 4, "Int") + NumGet(ownerRect, 12, "Int")) // 2)
            MonitorGetWorkArea(monitor, &wl, &wt, &wr, &wb)
            if NumGet(mapRect, 0, "Int") < wl || NumGet(mapRect, 4, "Int") < wt
                || NumGet(mapRect, 8, "Int") > wr || NumGet(mapRect, 12, "Int") > wb
                throw Error("Visible Map must remain inside its monitor work area.")
            ; Disable asynchronous layout while inspecting synthetic dimensions.
            SetTimer(SyncLauncherMapPanel, 0)
            ; Exercise the same movement handler without relying on watchdog ticks.
            if !DllCall("SetWindowPos", "Ptr", owner.Hwnd, "Ptr", 0,
                "Int", NumGet(ownerRect, 0, "Int") - 5, "Int", NumGet(ownerRect, 4, "Int"),
                "Int", 0, "Int", 0, "UInt", 0x15)
                throw Error("Could not move the Map test owner.")
            LauncherMapOwnerMoved(0, 0, 0x0003, owner.Hwnd)
            movedOwner := Buffer(16, 0), movedMap := Buffer(16, 0)
            if !DllCall("GetWindowRect", "Ptr", owner.Hwnd, "Ptr", movedOwner)
                || !DllCall("GetWindowRect", "Ptr", LauncherMapPanel.Hwnd, "Ptr", movedMap)
                || NumGet(movedOwner, 0, "Int") != NumGet(ownerRect, 0, "Int") - 5
                throw Error("Map movement must not relocate the launcher.")
            target := GetLauncherMapPlacement({L: NumGet(movedOwner, 0, "Int"), T: NumGet(movedOwner, 4, "Int"),
                R: NumGet(movedOwner, 8, "Int"), B: NumGet(movedOwner, 12, "Int")}, {L: wl, T: wt, R: wr, B: wb})
            if !LauncherMapOpen || !target.Available || NumGet(movedMap, 0, "Int") != target.X
                || NumGet(movedMap, 4, "Int") != target.Y
                || NumGet(movedMap, 8, "Int") != target.X + target.W
                || NumGet(movedMap, 12, "Int") != target.Y + target.H
                throw Error("Map movement notification did not translate the panel.")
            for mode in ["Normal", "Large", "Extra Large"]
            {
                AccessibilityTextSize := mode
                LayoutLauncherMapPanel(LauncherMapPanel, 240, 202)
                LauncherMapPanel.MapTitle.GetPos(, &ty, &tw, &th)
                LauncherMapPanel.MapViewport.GetPos(, &vy, , &vh)
                extent := MeasureAccessibleSingleLineText(LauncherMapPanel.MapTitle, LauncherMapPanel.MapTitle.Text)
                if vy <= ty + th || vh <= 0 || extent.Width > tw || extent.Height > th
                    throw Error("Map title clips or overlaps its empty viewport.")
                SetLauncherMapViewportStatus(LauncherMapPanel, "Loading map...")
                LauncherMapPanel.MapViewport.GetPos(, , &vw, &vh)
                loadingExtent := MeasureAccessibleSingleLineText(LauncherMapPanel.MapViewport, LauncherMapPanel.MapViewport.Text)
                if loadingExtent.Width > vw || loadingExtent.Height > vh
                    throw Error("Map loading text must fit its viewport.")
                SetLauncherMapViewportStatus(LauncherMapPanel, "")
                frame := DllCall("SendMessageW", "Ptr", LauncherMapPanel.MapFrame.Hwnd,
                    "UInt", 0x173, "Ptr", 0, "Ptr", 0, "Ptr")
                info := Buffer(A_PtrSize = 8 ? 32 : 24, 0)
                if !frame || !DllCall("gdi32\GetObjectW", "Ptr", frame, "Int", info.Size, "Ptr", info)
                    || NumGet(info, 4, "Int") != 240 || Abs(NumGet(info, 8, "Int")) != 202
                    throw Error("Map frame is not a native-size composed bitmap.")
                LayoutLauncherMapPanel(LauncherMapPanel, 240, 202)
                if frame != DllCall("SendMessageW", "Ptr", LauncherMapPanel.MapFrame.Hwnd,
                    "UInt", 0x173, "Ptr", 0, "Ptr", 0, "Ptr")
                    throw Error("Unchanged map layout recreated its frame bitmap.")
            }
            SetLauncherMapOpen(!LauncherMapOpen, false)
            if LauncherMapOpen || DllCall("IsWindowVisible", "Ptr", LauncherMapPanel.Hwnd)
                throw Error("Map shell did not hide.")
        }
    }
    finally
    {
        DisposeLauncherMapPanel()
        if IsObject(LauncherMapToggle)
            UnregisterThemedControl(LauncherMapToggle)
        owner.Destroy()
        LauncherGui := savedGui, LauncherMapToggle := savedToggle, LauncherMapPanel := savedPanel
        LauncherMapOpen := savedOpen, LauncherScale := savedScale, AccessibilityTextSize := savedText
    }
}

CheckPlayTogetherInfoCardFit()
{
    CheckLauncherInfoCardFit(true)
    CheckLauncherInfoCardFit(false)
}

CheckTogetherShadeRaster(width, shadeHeight, scale, textBottom)
{
    global LauncherCarousel
    ; Compare the measured Together layer against the exact Quest painter,
    ; with identical bounds, then exercise the real transparent cache path.
    savedCarousel := LauncherCarousel
    state := {Active: true, Failed: false, Snapshot: 0, Shade: 0,
        ShadeWidth: 0, ShadeHeight: 0, ShadeScale: 0, ShadeFailed: false}
    images := [], graphics := 0
    try
    {
        Loop 3
        {
            image := 0
            CheckLauncherCarouselGdi(DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", width, "Int", shadeHeight + 1,
                "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &image))
            images.Push(image)
            CheckLauncherCarouselGdi(DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", image, "Ptr*", &graphics))
            CheckLauncherCarouselGdi(DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0))
            CheckLauncherCarouselGdi(DllCall("gdiplus\GdipSetCompositingMode", "Ptr", graphics, "Int", 1))
            if A_Index = 1
                PaintLauncherFeatheredShade(graphics, width, shadeHeight, scale)
            else if A_Index = 2
                PaintLauncherTogetherInfoShade(graphics, width, shadeHeight, scale, true)
            else
            {
                state.Snapshot := images[1]
                LauncherCarousel := state
                if !PaintLauncherCarouselInfoShade(graphics, width, shadeHeight, scale) || !state.Shade
                    throw Error("Play Together shade cache unavailable in raster fixture.")
            }
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
            graphics := 0
        }
        center := Floor(width / 2), previous := 255, levels := Map()
        tile := Max(1, Round(4 * scale))
        fadeStart := Max(0, shadeHeight - Round(38 * scale) - tile)
        for x in [Max(0, Round(12 * scale)), center, width - 1]
        {
            Loop shadeHeight + 1
            {
                y := A_Index - 1, reference := 0, direct := 0, cached := 0
                CheckLauncherCarouselGdi(DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", images[1], "Int", x, "Int", y, "UInt*", &reference))
                CheckLauncherCarouselGdi(DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", images[2], "Int", x, "Int", y, "UInt*", &direct))
                if reference != direct
                    throw Error("Play Together shade differs from Quest softness or opacity.")
                if y < shadeHeight
                {
                    CheckLauncherCarouselGdi(DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", state.Shade, "Int", x, "Int", y, "UInt*", &cached))
                    if cached != direct
                        throw Error("Play Together cached shade differs from fallback raster.")
                }
                else
                {
                    CheckLauncherCarouselGdi(DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", images[3], "Int", x, "Int", y, "UInt*", &cached))
                    if (direct >> 24) || (cached >> 24)
                        throw Error("Play Together shade exceeds the measured copy bounds.")
                }
                if x = center && y >= fadeStart && y < shadeHeight
                {
                    alpha := direct >> 24
                    if alpha > previous
                        throw Error("Play Together lower feather must taper monotonically.")
                    previous := alpha
                    levels[alpha] := true
                }
            }
        }
        if levels.Count < 5 || previous > 24
            throw Error("Play Together lower feather must approach transparency gradually.")
        if shadeHeight - textBottom >= Round(20 * scale)
        {
            lastLine := 0
            CheckLauncherCarouselGdi(DllCall("gdiplus\GdipBitmapGetPixel", "Ptr", images[2], "Int", center, "Int", textBottom - 1, "UInt*", &lastLine))
            if (lastLine >> 24) < 80
                throw Error("Play Together shade fades prematurely at the final text line.")
        }
    }
    finally
    {
        LauncherCarousel := savedCarousel
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        ReleaseLauncherCarouselShade(state)
        for image in images
            DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
    }
}

CheckLauncherInfoCardFit(together)
{
    global LauncherGui, LauncherScale, AccessibilityTextSize, ButtonFaces
    savedGui := LauncherGui, savedScale := LauncherScale, savedText := AccessibilityTextSize
    panel := Gui()
    card := 0, dc := 0
    try
    {
        LauncherGui := panel
        LauncherScale := 100, AccessibilityTextSize := "Normal"
        SetAccessibleTextFont(panel, "s10 Norm", LauncherThemeFont())
        card := together ? AddPlayTogetherInfoCard() : AddQuestInfoCard()
        expected := together ? "Experience Morrowind like never before! Join dozens of fetchers in the most popular, feature-rich Morrowind multiplayer experience ever crafted. Shape your character build with class masteries, take on enemy camps, face unique bosses, and enjoy fishing, crafting, housing, and events.`nThe road to godhood is never a lonely one!"
            : "Experience Morrowind’s legendary main questline and epic DLC stories—the classic adventure you know and love, fully integrated into multiplayer!"
        normalized := StrReplace(StrReplace(card.Text, "`r`n", "`n"), Chr(0xA0), " ")
        if normalized != expected
            throw Error("Play Together copy or final sentence break changed.")
        ; Preserve both paragraph endings as indivisible phrases.
        nbsp := Chr(0xA0)
        phrases := together ? ["and" nbsp "events.", "a" nbsp "lonely" nbsp "one!"] : []
        for phrase in phrases
            if !InStr(card.Text, phrase)
                throw Error("Play Together paragraph ending can leave a lone word.")
        face := ButtonFaces[card.Hwnd]
        for percent in [30, 40, 50, 60, 70, 80, 90, 100]
        {
            LauncherScale := percent, scale := percent / 100
            card.Move(Round(face.X * scale), Round(face.Y * scale),
                Round(face.BaseWidth * scale), Round(face.BaseHeight * scale))
            for mode in ["Normal", "Large", "Extra Large"]
            {
                AccessibilityTextSize := mode
                card.SetFont("s" Max(5, Round(AccessibilityFontSize(10) * scale))
                    " Norm", LauncherThemeFont())
                client := Buffer(16, 0)
                DllCall("GetClientRect", "Ptr", card.Hwnd, "Ptr", client)
                w := NumGet(client, 8, "Int"), h := NumGet(client, 12, "Int")
                rect := GetInfoCardBodyRect(face, w, h)
                measured := Buffer(16, 0)
                Loop 4
                    NumPut("Int", NumGet(rect, (A_Index - 1) * 4, "Int"), measured, (A_Index - 1) * 4)
                dc := DllCall("GetDC", "Ptr", card.Hwnd, "Ptr")
                font := DllCall("SendMessageW", "Ptr", card.Hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
                if !dc || !font
                    throw Error("Play Together native text measurement unavailable.")
                original := DllCall("SelectObject", "Ptr", dc, "Ptr", font, "Ptr")
                fitted := 0
                try
                {
                    fitted := FitWrappedLabelFont(dc, font, card.Text, rect)
                    if fitted
                        DllCall("SelectObject", "Ptr", dc, "Ptr", fitted, "Ptr")
                    ; The protected endings must each fit on one native line
                    ; with the actual font selected by the production fitter.
                    for phrase in phrases
                    {
                        extent := Buffer(8, 0)
                        if !DllCall("GetTextExtentPoint32W", "Ptr", dc, "WStr", phrase,
                            "Int", StrLen(phrase), "Ptr", extent)
                            || NumGet(extent, 0, "Int") > NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int")
                            throw Error("Play Together protected phrase exceeds card width at " percent "% / " mode ".")
                    }
                    DllCall("DrawTextW", "Ptr", dc, "WStr", card.Text, "Int", -1, "Ptr", measured, "UInt", 0xC10)
                    if NumGet(measured, 8, "Int") > NumGet(rect, 8, "Int")
                        || NumGet(measured, 12, "Int") > NumGet(rect, 12, "Int")
                        throw Error(face.Heading " copy clips at " percent "% / " mode ".")
                    shadeScale := w / face.BaseWidth
                    textBottom := NumGet(measured, 12, "Int")
                    expectedShade := together ? Min(h, Max(1, textBottom + Max(1, Round(20 * shadeScale)))) : h
                    if GetInfoCardShadeHeight(face, dc, card.Text, rect, h, shadeScale) != expectedShade
                        throw Error(face.Heading " shade exceeds fitted copy bounds at " percent "% / " mode ".")
                    if together && mode = "Normal" && (percent = 30 || percent = 70 || percent = 100)
                        CheckTogetherShadeRaster(w, expectedShade, shadeScale, textBottom)
                }
                finally
                {
                    DllCall("SelectObject", "Ptr", dc, "Ptr", original, "Ptr")
                    if fitted
                        DllCall("DeleteObject", "Ptr", fitted)
                    DllCall("ReleaseDC", "Ptr", card.Hwnd, "Ptr", dc)
                    dc := 0
                }
            }
        }
        try FileAppend("PASS: " face.Heading " complete copy fits native card bounds" Chr(10), "*")
    }
    finally
    {
        if dc && IsObject(card)
            DllCall("ReleaseDC", "Ptr", card.Hwnd, "Ptr", dc)
        if IsObject(card)
            UnregisterThemedControl(card)
        panel.Destroy()
        LauncherGui := savedGui, LauncherScale := savedScale, AccessibilityTextSize := savedText
    }
}


CheckDestroyedInterfaceUpdateTarget()
{
    global InterfaceUpdateDepth, InterfaceUpdateGui, InterfaceFrameCover
    global InterfaceUpdating, InterfaceParentRedrawSuppressed, ButtonFaces
    if InterfaceUpdateDepth || IsObject(InterfaceFrameCover)
        throw Error("Interface cleanup fixture requires an idle transition.")
    panel := Gui("-Caption -Border")
    try
    {
        ; Exercise the original shared save-cover path, including a callback
        ; which destroys the source GUI before ActivateThemedButton unwinds.
        action := AddStyledButton(panel, 10, 10, 150, 30, "Save changes", (*) => panel.Destroy())
        panel.Show("NA w180 h65")
        if !ButtonNeedsRenderCover(ButtonFaces[action.Hwnd])
            throw Error("Character editor save cover was removed.")
        handle := action.Hwnd
        ActivateThemedButton(handle)
        if LiveInterfaceWindowHwnd(panel) || InterfaceUpdateDepth || InterfaceUpdating
            || InterfaceParentRedrawSuppressed || IsObject(InterfaceFrameCover) || IsObject(InterfaceUpdateGui)
            throw Error("Destroyed interface owner left stale transition state.")
    }
    finally
    {
        try panel.Destroy()
        while InterfaceUpdateDepth > 0
            EndInterfaceUpdate()
    }
    ; A subsequent real transition must work normally after the destroyed owner.
    next := Gui("-Caption -Border")
    try
    {
        next.Show("NA w180 h65")
        BeginInterfaceUpdate(next, "Interface cleanup smoke", false)
        try
        {
            if InterfaceUpdateDepth != 1 || !InterfaceUpdating
                throw Error("Interface cleanup did not permit the next transition.")
            if !DllCall("IsWindowVisible", "Ptr", next.Hwnd)
                throw Error("Covered native owner unexpectedly lost WS_VISIBLE.")
        }
        finally EndInterfaceUpdate()
        if InterfaceUpdateDepth || InterfaceUpdating || InterfaceParentRedrawSuppressed
            || IsObject(InterfaceFrameCover) || IsObject(InterfaceUpdateGui)
            throw Error("Subsequent interface transition did not unwind.")
    }
    finally next.Destroy()
    try FileAppend("PASS: themed save callback may destroy its GUI without stale interface cleanup" Chr(10), "*")
}

CheckPreparedNativePromptPresentation()
{
    owner := Gui("-Caption -Border", "Native presentation smoke")
    panel := 0, replacement := 0, backdropHwnd := 0, panelHwnd := 0
    try
    {
        owner.Add("Text", "x10 y10 w200 h30", "Complete owner")
        hidden := owner.Add("Text", "x10 y50 w200 h30 Hidden", "Hidden caption")
        owner.Show("NA w320 h240")
        SetPaintedLabelText(hidden, "Updated hidden caption")
        if DllCall("IsWindowVisible", "Ptr", hidden.Hwnd)
            || hidden.Text != "Updated hidden caption"
            throw Error("Updating a hidden caption changed its visibility.")
        panel := CreateGoldNativePrompt(owner, "Prepared prompt", 220, 120)
        panel.Add("Text", "x12 y12 w196 h45 BackgroundTrans", "Complete prompt")
        backdropHwnd := panel.NativePromptBackdrop.Hwnd, panelHwnd := panel.Hwnd
        if DllCall("IsWindowVisible", "Ptr", backdropHwnd)
            || DllCall("IsWindowVisible", "Ptr", panelHwnd)
            throw Error("Native prompt exposed a construction surface.")
        key := Buffer(4, 0), alpha := Buffer(1, 0), flags := Buffer(4, 0)
        if !DllCall("GetLayeredWindowAttributes", "Ptr", backdropHwnd,
            "Ptr", key, "Ptr", alpha, "Ptr", flags, "Int")
            || NumGet(alpha, 0, "UChar") != 165 || NumGet(flags, 0, "UInt") != 2
            throw Error("Native prompt backdrop was not prepared at its final opacity.")
        ShowGoldNativePrompt(panel, 1.0)
        for hwnd in [backdropHwnd, panelHwnd]
        {
            state := Buffer(4, 0)
            if !DllCall("IsWindowVisible", "Ptr", hwnd)
                || DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd,
                    "UInt", 14, "Ptr", state, "UInt", 4, "Int") != 0
                || (NumGet(state, 0, "UInt") & 1)
                throw Error("Prepared native prompt did not reveal its complete group.")
        }
        replacement := CreateGoldNativePrompt(owner, "Replacement prompt", 220, 120,
            panel.NativePromptBackdrop)
        replacement.Add("Text", "x12 y12 w196 h45 BackgroundTrans", "Replacement")
        replacementHwnd := replacement.Hwnd
        if replacement.NativePromptBackdrop.Hwnd != backdropHwnd
            || DllCall("IsWindowVisible", "Ptr", replacementHwnd)
            || !DllCall("IsWindowVisible", "Ptr", panelHwnd)
            throw Error("Replacement did not retain the completed prompt and dimmer.")
        ShowGoldNativePrompt(replacement, 1.0)
        DestroyScaledMenu(panel)
        panel := 0
        if DllCall("IsWindow", "Ptr", panelHwnd)
            || !DllCall("IsWindowVisible", "Ptr", backdropHwnd)
            || !DllCall("IsWindowVisible", "Ptr", replacementHwnd)
            throw Error("Retiring a replaced prompt removed its shared dimmer.")
        CloseGoldNativePrompt(replacement)
        replacement := 0
        if DllCall("IsWindow", "Ptr", backdropHwnd)
            || DllCall("IsWindow", "Ptr", replacementHwnd)
            || !DllCall("IsWindowVisible", "Ptr", owner.Hwnd)
            throw Error("Native prompt cleanup changed its owner or leaked a surface.")
    }
    finally
    {
        if IsObject(replacement)
            try CloseGoldNativePrompt(replacement)
        if IsObject(panel)
            try CloseGoldNativePrompt(panel)
        owner.Destroy()
    }
    FileAppend("PASS: prepared prompt and retained replacement presentation" Chr(10), "*")
    CheckGoldPromptBackdropCoverage()
    CheckCharacterBookBackdropPresentation()
}

AssertGoldPromptWindowRect(hwnd, left, top, width, height)
{
    rect := Buffer(16, 0)
    if !DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rect)
        || NumGet(rect, 0, "Int") != left || NumGet(rect, 4, "Int") != top
        || NumGet(rect, 8, "Int") != left + width || NumGet(rect, 12, "Int") != top + height
        throw Error("Native gold prompt coverage or centering did not match physical bounds.")
}

CheckGoldPromptBackdropCoverage()
{
    global LauncherGui, CharacterPage
    previousLauncher := LauncherGui, previousBook := CharacterPage
    root := Gui("-Caption -Border -DPIScale +ToolWindow", "Backdrop launcher fixture")
    book := Gui("-Caption -Border -DPIScale +ToolWindow +Owner" root.Hwnd, "Backdrop book fixture")
    panel := 0, nested := 0
    try
    {
        LauncherGui := root, CharacterPage := book
        MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
        x := left + 40, y := top + 50
        ; Ordinary book at three scales, plus a book extended beyond the
        ; launcher. Compare the actual shared constructor's native rectangle.
        for percent in [50, 70, 100, 100]
        {
            scale := percent / 100
            rw := Round(480 * scale), rh := Round(360 * scale)
            bx := x + Round(30 * scale), by := y + Round(20 * scale)
            bw := Round(440 * scale), bh := Round(320 * scale)
            extended := A_Index = 4
            if extended
                by := y - 20, bh := 390
            root.Show("NA x" x " y" y " w" rw " h" rh)
            book.Show("NA x" bx " y" by " w" bw " h" bh)
            panel := CreateGoldNativePrompt(book, "Book prompt fixture", 220, 120)
            dim := panel.NativePromptBackdrop
            AssertGoldPromptWindowRect(dim.Hwnd, x, extended ? y - 20 : y, rw, extended ? 390 : rh)
            if DllCall("GetWindow", "Ptr", dim.Hwnd, "UInt", 4, "Ptr") != book.Hwnd
                || DllCall("IsWindowVisible", "Ptr", dim.Hwnd)
                || DllCall("IsWindowVisible", "Ptr", panel.Hwnd)
                throw Error("Book backdrop changed ownership or exposed construction.")
            if extended
            {
                ShowGoldNativePrompt(panel, 1.0)
                px := bx + Round((bw - 220) / 2), py := by + Round((bh - 120) / 2)
                AssertGoldPromptWindowRect(panel.Hwnd, px, py, 220, 120)
                nested := CreateGoldNativePrompt(panel, "Nested prompt fixture", 180, 100)
                AssertGoldPromptWindowRect(nested.NativePromptBackdrop.Hwnd, px, py, 220, 120)
                if DllCall("GetWindow", "Ptr", nested.NativePromptBackdrop.Hwnd, "UInt", 4, "Ptr") != panel.Hwnd
                    throw Error("Nested prompt did not retain its immediate owner.")
                CloseGoldNativePrompt(nested)
                nested := 0
            }
            CloseGoldNativePrompt(panel)
            panel := 0
        }
    }
    finally
    {
        if IsObject(nested)
            try CloseGoldNativePrompt(nested)
        if IsObject(panel)
            try CloseGoldNativePrompt(panel)
        CharacterPage := previousBook, LauncherGui := previousLauncher
        book.Destroy()
        root.Destroy()
    }
    FileAppend("PASS: full launcher and extended book backdrop coverage, preserved prompt centering and nested ownership" Chr(10), "*")
}

CheckCharacterBookBackdropPresentation()
{
    global LauncherGui, CharacterPage
    previousLauncher := LauncherGui, previousBook := CharacterPage
    root := Gui("-Caption -Border -DPIScale +ToolWindow", "Book backdrop fixture")
    page := 0, prompt := 0
    try
    {
        MonitorGetWorkArea(MonitorGetPrimary(), &left, &top, &right, &bottom)
        x := left + 30, y := top + 40
        root.Show("NA x" x " y" y " w400 h300")
        LauncherGui := root
        page := CreateCharacterBookWindow(root)
        CharacterPage := page
        dim := page.BookBackdrop, dimHwnd := dim.Hwnd, pageHwnd := page.Hwnd
        if DllCall("GetWindow", "Ptr", pageHwnd, "UInt", 4, "Ptr") != dimHwnd
            || DllCall("GetWindow", "Ptr", dimHwnd, "UInt", 4, "Ptr") != root.Hwnd
            || DllCall("IsWindowVisible", "Ptr", dimHwnd)
            || DllCall("IsWindowVisible", "Ptr", pageHwnd)
            throw Error("Character Book backdrop was not prepared as a hidden owned group.")
        key := Buffer(4, 0), alpha := Buffer(1, 0), flags := Buffer(4, 0)
        if !DllCall("GetLayeredWindowAttributes", "Ptr", dimHwnd,
            "Ptr", key, "Ptr", alpha, "Ptr", flags, "Int")
            || NumGet(alpha, 0, "UChar") != 165 || NumGet(flags, 0, "UInt") != 2
            throw Error("Character Book backdrop opacity differs from native prompts.")
        for pass in [1, 2]
        {
            if pass = 2
                root.Show("NA x" (x + 10) " y" (y + 12) " w420 h320")
            stage := PrepareCharacterBookBackdrop(page, root)
            staged := SetPageCompositorCloak(page, true)
            try
            {
                page.Show("Hide w" Round(220 * 96 / A_ScreenDPI) " h" Round(160 * 96 / A_ScreenDPI))
                PositionOwnedMenuAtParent(page, root)
                PresentPreparedWindow(page, "NA", dim)
            }
            finally
            {
                if staged
                    SetPageCompositorCloak(page, false)
                ReleaseNativePresentation(dim, stage)
            }
            rx := pass = 1 ? x : x + 10, ry := pass = 1 ? y : y + 12
            rw := pass = 1 ? 400 : 420, rh := pass = 1 ? 300 : 320
            AssertGoldPromptWindowRect(dimHwnd, rx, ry, rw, rh)
            if page.Hwnd != pageHwnd || dim.Hwnd != dimHwnd
                || LauncherRestoreGui(pageHwnd) != page || LauncherRestoreGui(dimHwnd) != dim
                || !DllCall("IsWindowVisible", "Ptr", pageHwnd)
                || !DllCall("IsWindowVisible", "Ptr", dimHwnd)
                || !DllCall("IsWindowVisible", "Ptr", root.Hwnd)
                || ReadNativeCloakState(pageHwnd) != 0 || ReadNativeCloakState(dimHwnd) != 0
                throw Error("Character Book and retained backdrop did not present together.")
            prompt := CreateGoldNativePrompt(page, "Nested Book prompt fixture", 120, 80)
            AssertGoldPromptWindowRect(prompt.NativePromptBackdrop.Hwnd, rx, ry, rw, rh)
            if DllCall("GetWindow", "Ptr", prompt.NativePromptBackdrop.Hwnd, "UInt", 4, "Ptr") != pageHwnd
                throw Error("Book child prompt changed its immediate owner.")
            CloseGoldNativePrompt(prompt)
            prompt := 0
            HideCharacterBookPresentation(page)
            if DllCall("IsWindowVisible", "Ptr", pageHwnd)
                || DllCall("IsWindowVisible", "Ptr", dimHwnd)
                || !DllCall("IsWindowVisible", "Ptr", root.Hwnd)
                throw Error("Closing Character Book left a visible backdrop or hid the launcher.")
        }
        DestroyCharacterBookWindow(page)
        page := 0
        if DllCall("IsWindow", "Ptr", pageHwnd) || DllCall("IsWindow", "Ptr", dimHwnd)
            throw Error("Character Book shutdown leaked its retained backdrop.")
    }
    finally
    {
        if IsObject(prompt)
            try CloseGoldNativePrompt(prompt)
        if IsObject(page)
            try DestroyCharacterBookWindow(page)
        CharacterPage := previousBook, LauncherGui := previousLauncher
        root.Destroy()
    }
    FileAppend("PASS: Character Book backdrop presentation, cached reopen, nested coverage and cleanup" Chr(10), "*")
}

CheckLauncherRestorePresentation()
{
    global LauncherGui, LauncherRestoreStages, LauncherRestoreModalDepth
    previous := LauncherGui
    previousDepth := LauncherRestoreModalDepth
    modal := 0
    root := Gui("-Caption -Border", "Restore presentation smoke")
    owned := Gui("+Owner" root.Hwnd " -Caption -Border", "Visible owned page")
    dormant := Gui("+Owner" root.Hwnd " -Caption -Border", "Dormant owned page")
    unrelated := Gui("-Caption -Border", "Unrelated window")
    LauncherGui := root
    try
    {
        root.Add("Text", "x10 y10 w200 h30", "Root")
        owned.Add("Text", "x10 y10 w150 h30", "Owned")
        root.Show("NA w320 h240")
        owned.Show("NA w180 h100")
        dormant.Show("Hide w180 h100")
        unrelated.Show("NA w160 h80")
        StageLauncherRestoreWindow(root.Hwnd)
        StageLauncherRestoreWindow(owned.Hwnd)
        StageLauncherRestoreWindow(unrelated.Hwnd)
        if !LauncherRestoreStages.Has(root.Hwnd) || LauncherRestoreStages.Has(unrelated.Hwnd)
            throw Error("Restore presentation did not isolate the launcher-owned group.")
        FinishLauncherRestorePresentation()
        if LauncherRestoreStages.Count || !DllCall("IsWindowVisible", "Ptr", root.Hwnd)
            || !DllCall("IsWindowVisible", "Ptr", owned.Hwnd)
            || DllCall("IsWindowVisible", "Ptr", dormant.Hwnd)
            || !DllCall("IsWindowVisible", "Ptr", unrelated.Hwnd)
            throw Error("Restore presentation changed native window visibility.")
        for hwnd in [root.Hwnd, owned.Hwnd]
        {
            state := Buffer(4, 0)
            if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd,
                "UInt", 14, "Ptr", state, "UInt", 4, "Int") != 0
                || (NumGet(state, 0, "UInt") & 1)
                throw Error("Restore presentation leaked an application cloak.")
        }
        ; An independently held cloak must not be released by group cleanup.
        if !SetPageCompositorCloak(owned, true)
            throw Error("Could not stage independent native cloak.")
        try
        {
            StageLauncherRestoreWindow(root.Hwnd)
            StageLauncherRestoreWindow(owned.Hwnd)
            if LauncherRestoreStages.Has(root.Hwnd)
                throw Error("Restore presentation staged an ancestor of an independent cloak.")
            if LauncherRestoreStages.Has(owned.Hwnd)
                throw Error("Restore presentation adopted an independent cloak.")
            cloakState := ReadNativeCloakState(owned.Hwnd)
            if cloakState < 0 || !(cloakState & 1)
                throw Error("Restore staging altered an independent cloak before cleanup.")
            ; Exercise actual cleanup of a different eligible owned window,
            ; not just a no-op transaction containing no acquired stages.
            dormant.Show("NA")
            StageLauncherRestoreWindow(dormant.Hwnd)
            if !LauncherRestoreStages.Has(dormant.Hwnd)
                throw Error("Restore presentation blocked an unrelated sibling stage.")
            FinishLauncherRestorePresentation()
            if LauncherRestoreStages.Count || ReadNativeCloakState(dormant.Hwnd) != 0
                throw Error("Restore presentation did not release the sibling stage.")
            state := Buffer(4, 0)
            if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", owned.Hwnd,
                "UInt", 14, "Ptr", state, "UInt", 4, "Int") != 0
                || !(NumGet(state, 0, "UInt") & 1)
                throw Error("Restore presentation released an independent cloak.")
        }
        finally SetPageCompositorCloak(owned, false)
        ; A live nested modal has already been painted. Exercise native
        ; minimize/restore and both restore notification entry points without
        ; depending on a deferred timer to make the dialog visible again.
        modal := CreateGoldNativePrompt(owned.Hwnd, "Restore modal fixture", 260, 100)
        ShowGoldNativePrompt(modal, 1.0)
        DllCall("EnableWindow", "Ptr", owned.Hwnd, "Int", 0)
        LauncherRestoreModalDepth += 1
        DllCall("ShowWindow", "Ptr", root.Hwnd, "Int", 6)
        if !DllCall("IsIconic", "Ptr", root.Hwnd)
            throw Error("Native modal restore fixture did not minimize its root.")
        HandleLauncherRestoreQuery(0, 0, 0x0013, root.Hwnd)
        DllCall("ShowWindow", "Ptr", root.Hwnd, "Int", 9)
        HandleLauncherOwnedVisibility(1, 3, 0x0018, modal.Hwnd)
        if LauncherRestoreStages.Count || DllCall("IsIconic", "Ptr", root.Hwnd)
            throw Error("Native modal restore acquired deferred stages or remained minimized.")
        for hwnd in [root.Hwnd, owned.Hwnd, modal.NativePromptBackdrop.Hwnd, modal.Hwnd]
            if !DllCall("IsWindowVisible", "Ptr", hwnd) || ReadNativeCloakState(hwnd) != 0
                throw Error("Native modal restore left a visible window hidden or cloaked.")
        if DllCall("IsWindowEnabled", "Ptr", owned.Hwnd)
            throw Error("Native modal restore released the modal owner lock.")
    }
    finally
    {
        LauncherRestoreModalDepth := previousDepth
        if IsObject(modal)
            try CloseGoldNativePrompt(modal)
        DllCall("EnableWindow", "Ptr", owned.Hwnd, "Int", 1)
        FinishLauncherRestorePresentation()
        unrelated.Destroy()
        dormant.Destroy()
        owned.Destroy()
        root.Destroy()
        LauncherGui := previous
    }
    FileAppend("PASS: restore group isolation and cloak ownership" Chr(10), "*")
    FileAppend("PASS: nested native modal minimize and restore without deferred cloaks" Chr(10), "*")
}

CheckNativeDialogButtonFace(dc)
{
    global ButtonFaces
    dialog := Gui("-Caption -Border -DPIScale")
    dialog.BackColor := "E2CEA2"
    try
    {
        button := dialog.Add("Button", "x10 y10 w160 h40 Default", "")
        StyleNativeDialogButton(dialog, button, 0xFFE2CEA2)
        dialog.Show("Hide w180 h60")
        handle := button.Hwnd
        if (DllCall("GetWindowLongW", "Ptr", handle, "Int", -16, "UInt") & 0xF) != 1
            throw Error("Themed native button lost its default pushbutton style.")
        if LauncherFaceCacheEligible(ButtonFaces[handle])
            throw Error("Native default button incorrectly caches native press state.")
        PaintButtonToDC(handle, dc)
        if !ButtonArtworkPixelNear(DllCall("GetPixel", "Ptr", dc, "Int", 0, "Int", 0, "UInt"), 0xA2CEE2)
            throw Error("Native dialog button corner does not match its background.")
        normal := DllCall("GetPixel", "Ptr", dc, "Int", 80, "Int", 20, "UInt")
        DllCall("SendMessageW", "Ptr", handle, "UInt", 0x00F3, "Ptr", 1, "Ptr", 0)
        PaintButtonToDC(handle, dc)
        pressed := DllCall("GetPixel", "Ptr", dc, "Int", 80, "Int", 20, "UInt")
        if normal = pressed || pressed = 0xFFFFFFFF
            throw Error("Native dialog button lost its native pressed feedback.")
        DllCall("SendMessageW", "Ptr", handle, "UInt", 0x00F3, "Ptr", 0, "Ptr", 0)
        PaintButtonToDC(handle, dc)
        if DllCall("GetPixel", "Ptr", dc, "Int", 80, "Int", 20, "UInt") != normal
            throw Error("Native dialog button did not restore its normal face.")
        if PressButton(0, 0, 0x0201, handle) != ""
            || ReleaseButton(0, 0, 0x0202, handle) != ""
            || HandleThemedButtonKey(0x0D, 0, 0x0100, handle) != ""
            throw Error("Native dialog button input was intercepted by themed dispatch.")
        button.Enabled := false
        PaintButtonToDC(handle, dc)
        if DllCall("GetPixel", "Ptr", dc, "Int", 80, "Int", 20, "UInt") = normal
            throw Error("Native dialog button lost its disabled appearance.")
    }
    finally dialog.Destroy()
}

CheckLiveControlPresentation()
{
    global SettingsParchmentFrames, BundledResourceRoot
    ; Compiled smoke tests live outside the src/ resource path rewriter.
    ; Use the same extracted artwork as the production parchment renderer.
    assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir
    parchmentAsset := assetRoot "\assets\controls\scroll-panel.png"
    if !FileExist(parchmentAsset)
        throw Error("Parchment smoke fixture cannot load its bundled artwork.")
    FileAppend("CHECK: Live-control parchment erase and cache" Chr(10), "*")
    InitButtonPainter()
    settings := Gui("-Caption -Border -DPIScale", "Parchment erase fixture")
    settings.BackColor := "010101"
    panel := 0, settingsButton := 0, promptButton := 0
    dc := 0, bitmap := 0, previous := 0, screen := 0
    settingsHwnd := settings.Hwnd
    try
    {
        settings.Parchment := settings.Add("Picture", "x10 y10 w200 h200", parchmentAsset)
        label := settings.Add("Text", "x50 y80 w120 h40 BackgroundTrans", "Parchment text")
        settings.Show("Hide w220 h220")
        AttachSettingsParchmentPainter(settings)
        screen := DllCall("GetDC", "Ptr", 0, "Ptr")
        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", screen, "Ptr")
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", screen, "Int", 220, "Int", 220, "Ptr")
        if !screen || !dc || !bitmap
            throw Error("Could not allocate live-control paint fixture.")
        previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !previous || previous = -1
            throw Error("Could not select live-control paint fixture.")
        ; Exercise the same native erase message used during page changes.
        DllCall("SendMessageW", "Ptr", settingsHwnd, "UInt", 0x0014, "Ptr", dc, "Ptr", 0)
        center := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 110, "Int", 100, "UInt")
        edge := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 2, "Int", 2, "UInt")
        if center = 0x010101 || center = 0xFFFFFFFF || edge != 0x010101
            throw Error("Parchment erase exposed its keyed interior or changed its outer key.")
        if !IsSet(SettingsParchmentFrames) || !SettingsParchmentFrames.Has(settingsHwnd)
            throw Error("Parchment erase did not retain its prepared raster.")
        oldFrame := SettingsParchmentFrames[settingsHwnd]
        if !PaintSettingsParchmentBackground(settings, label.Hwnd, dc)
            throw Error("Could not paint the transparent child's parchment slice.")
        pixel := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 60, "Int", 20, "UInt")
        if pixel != center || SettingsParchmentFrames[settingsHwnd] != oldFrame
            throw Error("Transparent child did not reuse its matching parchment pixels.")
        settingsButton := AddStyledButton(settings, 30, 80, 160, 48, "", (*) => 0)
        if !PaintSettingsParchmentBackground(settings, settingsButton.Hwnd, dc)
            throw Error("Could not obtain actual Settings button background.")
        expectedCorner := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 0, "Int", 0, "UInt")
        PaintButtonToDC(settingsButton.Hwnd, dc)
        if expectedCorner = 0xFFFFFFFF || !ButtonArtworkPixelNear(
            DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 0, "Int", 0, "UInt"), expectedCorner)
            throw Error("Settings button corner does not match its parchment.")
        DestroyBookControl(settingsButton)
        settingsButton := 0
        settings.Parchment.Move(, 20)
        if !PaintSettingsParchmentBackground(settings, settingsHwnd, dc)
            || SettingsParchmentFrames[settingsHwnd].Key = oldFrame.Key
            throw Error("Parchment erase cache did not follow changed picture geometry.")
        settings.Destroy()
        if SettingsParchmentFrames.Has(settingsHwnd)
            throw Error("Destroyed Settings window retained its parchment raster.")

        ; Native prompt feedback must render the dark fill and glyphs in the
        ; same transfer without changing the native caption or visibility.
        FileAppend("CHECK: Live-control buffered native feedback" Chr(10), "*")
        panel := Gui("-Caption -Border -DPIScale")
        panel.BackColor := "C5A45C"
        panel.NativePromptBackground := panel.Add("Text", "x2 y2 w176 h76 Background171008")
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        feedback := AddGoldPromptText(panel, "x10 y10 w160 h60 Background171008 +Wrap", "", true)
        PrepareNativeGoldCaption(feedback)
        panel.Show("Hide w180 h80")
        SetNativeGoldCaption(feedback, "Applying...")
        if feedback.Text != "Applying..." || DllCall("IsWindowVisible", "Ptr", feedback.Hwnd)
            throw Error("Buffered feedback changed native caption or visibility.")
        DllCall("SendMessageW", "Ptr", feedback.Hwnd, "UInt", 0x0318, "Ptr", dc, "Ptr", 4)
        if DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 159, "Int", 59, "UInt") != 0x081017
            throw Error("Buffered feedback did not use the dark prompt interior.")
        foundGlyph := false
        Loop 30
        {
            yy := (A_Index - 1) * 2
            Loop 80
            {
                xx := (A_Index - 1) * 2
                if DllCall("gdi32\GetPixel", "Ptr", dc, "Int", xx, "Int", yy, "UInt") != 0x081017
                {
                    foundGlyph := true
                    break
                }
            }
            if foundGlyph
                break
        }
        if !foundGlyph
            throw Error("Buffered feedback did not draw its native text.")
        promptButton := AddStyledButton(panel, 10, 10, 160, 60, "", (*) => 0)
        PaintButtonToDC(promptButton.Hwnd, dc)
        if !ButtonArtworkPixelNear(DllCall("gdi32\GetPixel", "Ptr", dc, "Int", 0, "Int", 0, "UInt"), 0x081017)
            throw Error("Gold prompt button corner does not match its dark interior.")
        DestroyBookControl(promptButton)
        promptButton := 0
        CheckNativeDialogButtonFace(dc)
        CheckSolidSurfaceButtonFixtures()
    }
    finally
    {
        if IsObject(settingsButton)
            try DestroyBookControl(settingsButton)
        if IsObject(promptButton)
            try DestroyBookControl(promptButton)
        try settings.Destroy()
        if IsObject(panel)
            try panel.Destroy()
        if previous && previous != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("gdi32\DeleteDC", "Ptr", dc)
        if screen
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
    }
    FileAppend("PASS: parchment erase raster, matching child slice, geometry invalidation and buffered feedback" Chr(10), "*")
    FileAppend("PASS: Settings and gold prompt button corners match their actual backgrounds." Chr(10), "*")
}

CheckNativePanelPresentationChanges()
{
    oldButton := {Caption: "Ready", Detail: "", Selected: false, Enabled: true, Visible: true}
    newButton := {Caption: "Ready", Detail: "", Selected: false, Enabled: true, Visible: true}
    oldGrid := {Heading: "Heading", Help: "Help", Detail: "", Buttons: Map("slot1", oldButton)}
    newGrid := {Heading: "Heading", Help: "Help", Detail: "", Buttons: Map("slot1", newButton)}
    panel := {Status: {Text: "Ready"}, Loaded: true, Waiting: 2, PendingAction: "",
        Layout: "main", Pickers: Map("grid", {State: oldGrid})}
    view := {Status: "Ready", Ack: 2, Layout: "main", Grids: Map("grid", newGrid)}
    if NativeMacroPanelViewChanged(panel, view)
        throw Error("An unchanged panel poll requested a presentation cover.")
    panel.Loaded := false
    if !NativeMacroPanelViewChanged(panel, view)
        throw Error("Initial acknowledged data did not request batched presentation.")
    view.Ack := 1
    if NativeMacroPanelViewChanged(panel, view)
        throw Error("An unacknowledged view requested a population cover.")
    view.Ack := 2, panel.Loaded := true
    newButton.Visible := false
    if !NativeMacroPanelViewChanged(panel, view)
        throw Error("A changed event grid did not request batched presentation.")
    newButton.Visible := true, panel.PendingAction := "save"
    if !NativeMacroPanelViewChanged(panel, view)
        throw Error("An acknowledged action did not request batched presentation.")
    view.Layout := "edit"
    if NativeMacroPanelViewChanged(panel, view)
        throw Error("A layout replacement incorrectly requested a live-data cover.")
    FileAppend("PASS: native panel paint gate ignores stable polls and stages real changes" Chr(10), "*")
}

CheckPR01PendingLoadingPresentation()
{
    global ButtonFaces, InterfaceUpdateDepth, InterfaceFrameCover
    panel := {Loaded: false, PendingAction: "", Waiting: 1, PendingSince: A_TickCount, ListEditor: 0}
    if NativeMacroPendingLoadingEligible(panel, true, 119)
        || !NativeMacroPendingLoadingEligible(panel, true, 120)
        || NativeMacroPendingLoadingEligible(panel, false, 120)
        || NativeMacroPendingLoadingEligible(panel, true, 10000)
        throw Error("PR01 pending loading timing or acknowledgment gate is incorrect.")
    panel.Loaded := true
    if NativeMacroPendingLoadingEligible(panel, true, 500)
        throw Error("PR01 idle panel requested a loading card.")
    for action in ["save", "list-save", "list-save-v2", "extra", "button", "event"]
    {
        panel.PendingAction := action
        if !NativeMacroPendingLoadingEligible(panel, true, 500)
            || NativeMacroPendingLoadingText(panel) = ""
            throw Error("PR01 pending action did not request truthful feedback.")
    }
    initialDepth := InterfaceUpdateDepth, initialCover := InterfaceFrameCover
    owner := Gui("-Caption -Border -DPIScale", "PR01 pending loading fixture")
    panel.Gui := owner
    loading := 0
    try
    {
        owner.Show("Hide x100 y100 w560 h300")
        panel.PendingSince := A_TickCount - 500
        SyncNativeMacroPendingLoading(panel, true)
        if panel.HasOwnProp("PendingLoading") && IsObject(panel.PendingLoading)
            throw Error("PR01 hidden owner displayed a pending card.")
        owner.Show("NA")
        loading := CreateLoadingCard(owner, 100, 100, 560, 300, "Saving extension settings...", true)
        panel.PendingLoading := {Key: "fixture", Loading: loading}
        dim := loading.Dim.Hwnd, card := loading.Card.Hwnd, face := loading.Panel.Hwnd
        for hwnd in [dim, card]
        {
            exStyle := DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -20, "UInt")
            if (exStyle & 0x08080020) != 0x08080020
                throw Error("PR01 passive loader is not layered/no-activate/input-transparent.")
        }
        alpha := 255, flags := 0, color := 0
        if !DllCall("GetLayeredWindowAttributes", "Ptr", dim, "UInt*", &color,
            "UChar*", &alpha, "UInt*", &flags) || alpha != 0 || !(flags & 2)
            throw Error("PR01 passive loader unexpectedly dimmed the owner.")
        if DllCall("GetWindow", "Ptr", dim, "UInt", 4, "Ptr") != owner.Hwnd
            || DllCall("GetWindow", "Ptr", card, "UInt", 4, "Ptr") != dim
            || !DllCall("IsWindowEnabled", "Ptr", owner.Hwnd)
            || !DllCall("IsWindowVisible", "Ptr", owner.Hwnd)
            || DllCall("IsIconic", "Ptr", owner.Hwnd)
            || DllCall("GetForegroundWindow", "Ptr") = card
            || !ButtonFaces.Has(face) || ButtonFaces[face].Progress != 0
            throw Error("PR01 passive loading ownership, input or progress changed unexpectedly.")
        SyncNativeMacroPendingLoading(panel, false)
        ReleaseNativeMacroPendingLoading(panel)
        if IsObject(panel.PendingLoading) || DllCall("IsWindow", "Ptr", dim)
            || DllCall("IsWindow", "Ptr", card) || ButtonFaces.Has(face)
            throw Error("PR01 acknowledgment did not dispose the passive loading card.")
        if InterfaceUpdateDepth != initialDepth || InterfaceFrameCover != initialCover
            throw Error("PR01 asynchronous loading changed the global interface transaction.")
    }
    finally
    {
        ReleaseNativeMacroPendingLoading(panel)
        if IsObject(loading) && LiveInterfaceWindowHwnd(loading.Card)
            DestroyLoadingCard(loading)
        owner.Destroy()
    }
    FileAppend("PASS: PR01 passive loading gates, input styles, owner visibility and ack cleanup" Chr(10), "*")
}

CheckDisplaySettingsAndReleaseNotes()
{
    global LauncherGui, LauncherHeading, LauncherScale, LauncherScaleMode, LauncherRequestedScale, ButtonFaces
    global V016SettingsGuiHwnd, InterfaceFrameCover, V016SettingsScale, BundledResourceRoot
    RunMenuSmokeCase("Destroyed owner cleanup", () => CheckDestroyedInterfaceUpdateTarget())
    RunMenuSmokeCase("PR01 passive loading presentation", () => CheckPR01PendingLoadingPresentation())
    RunMenuSmokeCase("Prepared and replacement prompts", () => CheckPreparedNativePromptPresentation())
    ; Native Trainer GUI/input acceptance runs in its own required process
    ; in both the Windows build and source CI. The retired extension upload
    ; review is available only via the explicit historical probe.
    RunMenuSmokeCase("Restore group and cloak ownership", () => CheckLauncherRestorePresentation())
    RunMenuSmokeCase("Real desktop frame capture", () => CheckExtremeDisplayFrameCoverage())
    if GetLauncherScaleForWorkArea(1920, 1040, 1.0) != 100
        || GetLauncherScaleForWorkArea(1280, 680, 1.5) != 60
        || GetLauncherScaleForWorkArea(1280, 680, 1.5, 100) != 63
        || GetLauncherScaleForWorkArea(640, 440, 2.0, 50) != 30
        throw Error("Launcher scale did not fit the work area at the requested DPI.")
    LauncherHeading := 0
    control := LauncherGui.Add("Text", "x20 y30 w200 h50", "Display layout smoke")
    CaptureLauncherControlLayout()
    settings := CreateLauncherSettingsWindow(LauncherGui)
    dim := settings.SettingsBackdrop, dimHwnd := dim.Hwnd, settingsHwnd := settings.Hwnd
    InitButtonPainter()
    try
    {
        if DllCall("GetWindow", "Ptr", settingsHwnd, "UInt", 4, "Ptr") != dimHwnd
            || DllCall("GetWindow", "Ptr", dimHwnd, "UInt", 4, "Ptr") != LauncherGui.Hwnd
            || DllCall("IsWindowVisible", "Ptr", dimHwnd)
            throw Error("Launcher Settings backdrop was not created as a hidden owned group.")
        key := Buffer(4, 0), alpha := Buffer(1, 0), flags := Buffer(4, 0)
        if !DllCall("GetLayeredWindowAttributes", "Ptr", dimHwnd,
            "Ptr", key, "Ptr", alpha, "Ptr", flags, "Int")
            || NumGet(alpha, 0, "UChar") != 165 || NumGet(flags, 0, "UInt") != 2
            throw Error("Launcher Settings backdrop differs from the Character Book opacity.")
        for step, percent in [50, 100, 0, 0]
        {
            LauncherScaleMode := percent ? "Manual" : "Auto"
            if percent
                LauncherRequestedScale := percent
            if step != 2
            {
                settings.Show("Hide w280 h170")
                PositionOwnedMenuAtParent(settings, LauncherGui)
                ResizeGoldPromptBackdrop(dim, LauncherGui)
                PresentPreparedWindow(settings, "", dim)
                DllCall("EnableWindow", "Ptr", LauncherGui.Hwnd, "Int", 0)
                bounds := Buffer(16, 0)
                if !DllCall("GetWindowRect", "Ptr", LauncherGui.Hwnd, "Ptr", bounds)
                    throw OSError()
                rx := NumGet(bounds, 0, "Int"), ry := NumGet(bounds, 4, "Int")
                AssertGoldPromptWindowRect(dimHwnd, rx, ry,
                    NumGet(bounds, 8, "Int") - rx, NumGet(bounds, 12, "Int") - ry)
                if !DllCall("IsWindowVisible", "Ptr", dimHwnd)
                    || !DllCall("IsWindowVisible", "Ptr", settingsHwnd)
                    || DllCall("IsWindowEnabled", "Ptr", LauncherGui.Hwnd)
                    || !DllCall("IsWindowEnabled", "Ptr", settingsHwnd)
                    || ReadNativeCloakState(dimHwnd) != 0
                    throw Error("Launcher Settings failed to present a modal backdrop.")
            }
            faceCount := ButtonFaces.Count
            message := step = 2 ? "Restoring display settings..."
                : percent ? "Applying display settings..." : "Resetting display settings..."
            RefreshLauncherDisplay(message, settings)
            control.GetPos(&x, &y, &width, &height)
            if Abs(width - Round(200 * LauncherScale / 100)) > 1 || Abs(y - Round(30 * LauncherScale / 100)) > 1
                throw Error("Display refresh did not resize the launcher controls.")
            if !DllCall("IsWindowVisible", "Ptr", LauncherGui.Hwnd, "Int")
                || !DllCall("IsWindowEnabled", "Ptr", LauncherGui.Hwnd, "Int")
                || DllCall("IsIconic", "Ptr", LauncherGui.Hwnd, "Int")
                || DllCall("IsWindowVisible", "Ptr", settings.Hwnd, "Int")
                || DllCall("IsWindowVisible", "Ptr", dimHwnd, "Int") || ButtonFaces.Count != faceCount
                throw Error("Display refresh did not restore the live launcher or release its loading card.")
        }
        ; This was invisible to prior tests: WM_SETREDRAW(FALSE) can strip
        ; WS_VISIBLE off the top-level Settings GUI underneath its cover.
        ResizeGoldPromptBackdrop(dim, LauncherGui)
        PresentPreparedWindow(settings, "w280 h170", dim)
        settings.Add("Text", "x15 y20 w220 h30", "Settings transition visibility smoke")
        previousSettingsHwnd := V016SettingsGuiHwnd
        V016SettingsGuiHwnd := settings.Hwnd
        try
        {
            plannedCover := InterfaceResizeDestination(settings)
            BeginInterfaceUpdate(settings, "Settings transition", false, 0, false, true)
            try
            {
                if !IsObject(plannedCover) || !IsObject(InterfaceFrameCover)
                    throw Error("Settings resize cover is unavailable.")
                if InterfaceFrameCover.X > plannedCover.X || InterfaceFrameCover.Y > plannedCover.Y
                    || InterfaceFrameCover.X + InterfaceFrameCover.Width < plannedCover.X + plannedCover.Width
                    || InterfaceFrameCover.Y + InterfaceFrameCover.Height < plannedCover.Y + plannedCover.Height
                    throw Error("Settings resize cover does not contain its destination lane.")
                if IsObject(InterfaceFrameCover)
                    && !DllCall("user32\IsWindowVisible", "Ptr", settings.Hwnd, "Int")
                    throw Error("Covered Settings unexpectedly lost WS_VISIBLE.")
                savedSettingsScale := V016SettingsScale
                try
                {
                    V016SettingsScale := 0.5
                    assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir
                    settings.Parchment := settings.Add("Picture", "x0 y0 w" V016S(544) " h" V016S(650),
                        assetRoot "\assets\controls\scroll-panel.png")
                    settings.ParchmentExtra := 0
                    overflow := V016SettingsWorkHeight() - V016S(590) + V016S(30)
                    for index, extra in [overflow, V016S(-60), V016S(100)]
                    {
                        ResizeV016SettingsView(settings, extra)
                        settings.Parchment.GetPos(, , , &pictureH)
                        viewport := PlanV016SettingsViewport(V016S(590) + extra, V016SettingsWorkHeight())
                        if settings.ParchmentExtra != extra || pictureH != V016S(650) + extra
                            || settings.V016ContentHeight != V016S(590) + extra
                            || settings.V016ViewportHeight != viewport.Height
                            || settings.V016ScrollLimit != viewport.Limit || settings.V016ScrollOffset
                            throw Error("Live Settings parchment did not follow active content height.")
                        client := Buffer(16, 0)
                        if !DllCall("GetClientRect", "Ptr", settings.Hwnd, "Ptr", client)
                            || Abs(NumGet(client, 8, "Int") - Round(V016S(512) * A_ScreenDPI / 96)) > 1
                            || Abs(NumGet(client, 12, "Int") - Round(viewport.Height * A_ScreenDPI / 96)) > 1
                            throw Error("Live Settings client viewport has incorrect DPI or scrollbar sizing.")
                        hasScroll := !!(DllCall("GetWindowLongW", "Ptr", settings.Hwnd, "Int", -16, "UInt") & 0x200000)
                        if hasScroll != !!viewport.Limit
                            throw Error("Live Settings retained the wrong native scroll style.")
                        if index = 1
                            SetV016SettingsScroll(settings, viewport.Limit)
                        ownerRect := Buffer(16, 0), viewRect := Buffer(16, 0)
                        if !DllCall("GetWindowRect", "Ptr", LauncherGui.Hwnd, "Ptr", ownerRect)
                            || !DllCall("GetWindowRect", "Ptr", settings.Hwnd, "Ptr", viewRect)
                            throw OSError()
                        ox := NumGet(ownerRect, 0, "Int"), oy := NumGet(ownerRect, 4, "Int")
                        ow := NumGet(ownerRect, 8, "Int") - ox, oh := NumGet(ownerRect, 12, "Int") - oy
                        vw := NumGet(viewRect, 8, "Int") - NumGet(viewRect, 0, "Int")
                        vh := NumGet(viewRect, 12, "Int") - NumGet(viewRect, 4, "Int")
                        monitor := MonitorFromPoint(ox + ow // 2, oy + oh // 2)
                        MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
                        expectedX := Max(left, Min(right - vw, ox + (ow - vw) // 2))
                        expectedY := Max(top, Min(bottom - vh, oy + (oh - vh) // 2))
                        if NumGet(viewRect, 0, "Int") != expectedX || NumGet(viewRect, 4, "Int") != expectedY
                            throw Error("Resized Settings did not remain centered at its owner.")
                    }
                }
                finally V016SettingsScale := savedSettingsScale
            }
            finally EndInterfaceUpdate()
            if !DllCall("user32\IsWindowVisible", "Ptr", settings.Hwnd, "Int")
                throw Error("Settings did not remain visible after the native transition.")
            ; Background report completion may occur while this owned view
            ; is hidden. A resize must not turn it into a live desktop window.
            settings.Hide()
            savedSettingsScale := V016SettingsScale
            try
            {
                V016SettingsScale := 0.5
                ResizeV016SettingsView(settings, V016S(-60), 0, false)
                if DllCall("IsWindowVisible", "Ptr", settings.Hwnd)
                    throw Error("A dormant Settings content resize revealed its HWND.")
            }
            finally V016SettingsScale := savedSettingsScale
        }
        finally V016SettingsGuiHwnd := previousSettingsHwnd
    }
    finally
    {
        DllCall("EnableWindow", "Ptr", LauncherGui.Hwnd, "Int", 1)
        DestroyLauncherSettingsWindow(settings)
    }
    if DllCall("IsWindow", "Ptr", settingsHwnd) || DllCall("IsWindow", "Ptr", dimHwnd)
        throw Error("Launcher Settings close leaked its native backdrop.")
    longWord := ""
    Loop 180
        longWord .= "M"
    notes := "First paragraph.`n`n`n### Section heading`n`n- First bullet.`n- Second bullet.`n" longWord
    for percent in [50, 100]
    {
        LauncherScale := percent
        scale := GetOwnedMenuScale()
        panel := CreateGoldNativePrompt(LauncherGui, "Release notes smoke", 800, 600)
        ; Exercise the native themed tab and footer controls at both scales.
        tab := AddStyledButton(panel, 30, 123, 199, 30, "Release Notes", (*) => 0)
        footer := AddStyledButton(panel, 410, 544, 212, 34, "Close", (*) => 0)
        unregister := 0
        switcher := {}
        try
        {
            ScaleOwnedMenuContent(panel, scale)
            unregister := AddUpdateNotesViewport(panel, "Short note.", scale, switcher)
            if !switcher.HasOwnProp("Update")
                throw Error("Release-note tab switch handler was not installed.")
            ; Verify the switch from a single row back to a long, scrollable page.
            switcher.Update.Call(notes)
            ShowGoldNativePrompt(panel)
            PaintGoldUpdateDialogButtons(panel)
            if !DllCall("user32\IsWindowVisible", "Ptr", tab.Hwnd, "Int")
                || !DllCall("user32\IsWindowVisible", "Ptr", footer.Hwnd, "Int")
                throw Error("Release note tabs or footer buttons did not become visible.")
            paragraphY := 0, headingY := 0, bulletY := 0, secondBulletY := 0, rowHeight := 0
            for row in panel
            {
                if !row.Visible || row.Text = ""
                    continue
                row.GetPos(, &top, &width, &height)
                if row.Text = "First paragraph."
                {
                    paragraphY := top, rowHeight := height
                    CheckBufferedReleaseNoteRow(row)
                }
                else if row.Text = "Section heading"
                    headingY := top
                else if row.Text = "• First bullet."
                    bulletY := top
                else if row.Text = "• Second bullet."
                    secondBulletY := top
                if top >= Round(170 * scale) && top < Round(516 * scale) && width = Round(686 * scale)
                {
                    if height < ReleaseNoteLineHeight(row) || top + height > Round(516 * scale)
                        || !ReleaseNoteFits(row, row.Text, width)
                        throw Error("A release note does not fit inside its row.")
                }
            }
            ; Independently verify the approved spacing in the actual native rows.
            ; Section, paragraph and bullet gaps intentionally differ now.
            lineGap := Max(1, Round(2 * scale))
            sectionSpacing := lineGap + Max(2, Round(16 * scale))
            headingSpacing := lineGap + Max(1, Round(10 * scale))
            bulletSpacing := lineGap + Max(1, Round(3 * scale))
            if !paragraphY || !headingY || !bulletY || !secondBulletY
                || headingY - paragraphY != rowHeight + sectionSpacing
                || bulletY - headingY != rowHeight + headingSpacing
                || secondBulletY - bulletY != rowHeight + bulletSpacing
                throw Error("Release-note native spacing differs from the approved section, paragraph or bullet gap: scale=" scale
                    . ", section=" (headingY - paragraphY - rowHeight) "/" sectionSpacing
                    . ", heading-body=" (bulletY - headingY - rowHeight) "/" headingSpacing
                    . ", bullet=" (secondBulletY - bulletY - rowHeight) "/" bulletSpacing ".")
        }
        finally
        {
            if IsObject(unregister)
                unregister()
            CloseGoldNativePrompt(panel)
        }
    }
    CheckUpdatePreviewMetadataLayout()
    CheckCenteredCompactUpdateMetadata()
    CheckCircularUpdateBadgeRendering()
    CheckUnreadPublishedReleaseCounts()
    CheckExpandablePublishedPreviewViewport()
    CheckCompactPublishedPreviewViewport()
    CheckMissedUpdateLinkViewport()
    try FileAppend("PASS: live display refresh and reset, loading cleanup, readable release-note rows, and version metadata layout at 50 and 100 percent" Chr(10), "*")
}

; Offline count contract: newly published versions increase the count,
; opening the preview advances the last-viewed baseline, and older releases
; never reappear as unread on the next launcher start.
CheckUnreadPublishedReleaseCounts()
{
    records := [
        {Version: "0.1.21-alpha.4"},
        {Version: "0.1.21-alpha.3"},
        {Version: "0.1.21-alpha.2"},
        {Version: "0.1.21-alpha.1"}
    ]
    seen := Map()
    expected := 4
    if CountUnseenPublishedUpdateRecords(records, "0.1.21-alpha", seen).Count != expected
        throw Error("Four published releases must start as four separate unread receipts.")
    ; Reading the offered newest version must NOT clear the three older ones.
    for version in ["0.1.21-alpha.4", "0.1.21-alpha.2",
        "0.1.21-alpha.1", "0.1.21-alpha.3"]
    {
        seen[version] := true
        expected -= 1
        if CountUnseenPublishedUpdateRecords(records, "0.1.21-alpha", seen).Count != expected
            throw Error("Reading " version " cleared another version's notification.")
    }
    ; Installed and duplicate published versions cannot double-count.
    records.Push({Version: "0.1.21-alpha"}, {Version: "0.1.21-alpha.4"})
    if CountUnseenPublishedUpdateRecords(records, "0.1.21-alpha", Map()).Count != 4
        throw Error("Installed or duplicated releases incorrectly inflated the unread count.")
    seen := Map("0.1.21-alpha.4", true, "0.1.21-alpha.2", true)
    if CountLauncherOfferUnread(records, "0.1.21-alpha", "0.1.21-alpha.5", seen).Count != 3
        || CountLauncherOfferUnread(records, "0.1.21-alpha", "0.1.21-alpha.4", seen).Count != 2
        || CountLauncherOfferUnread(records, "0.1.21-alpha", "0.1.21-alpha.3", seen).Count != 2
        throw Error("Live offers lost earlier unread receipts or duplicated a release.")
    seen["0.1.21-alpha.5"] := true
    if CountLauncherOfferUnread(records, "0.1.21-alpha", "0.1.21-alpha.5", seen).Count != 2
        throw Error("Live polling resurrected a read release.")
    ; The only persistent-state smoke uses a disposable INI: it must never
    ; modify the user's live update receipts or installed launcher settings.
    fixture := A_Temp "\tes3np-read-receipts-" DllCall("GetCurrentProcessId", "UInt")
        . "-" A_TickCount ".ini"
    try
    {
        MarkPublishedVersionRead("0.1.21-alpha.4", true, fixture)
        if !IsPublishedVersionRead("0.1.21-alpha.4", fixture)
            || IsPublishedVersionRead("0.1.21-alpha.3", fixture)
            throw Error("Preview read receipt accidentally cleared an older version.")
        MarkPublishedVersionRead("0.1.21-alpha.2", false, fixture)
        if !IsPublishedVersionRead("0.1.21-alpha.2", fixture)
            || IsPublishedVersionRead("0.1.21-alpha.1", fixture)
            throw Error("Link read receipt did not persist independently.")
        if IniRead(fixture, "Updates", "LastAutoPreviewVersion", "") != "0.1.21-alpha.4"
            throw Error("Clicking older GitHub releases changed automatic popup dedup.")
    }
    finally
        try FileDelete(fixture)
    CheckUnreadBadgeTextAdjacency()
    CheckLauncherFooterStartup()
    ; The actual launcher uses a PNG Picture control. An earlier Text-only
    ; test passed while Windows painted the native 48px PNG as a 52px circle.
    ; This compiled probe must read the same extracted asset as production:
    ; the bundled-resource preflight runs before --check-owned-menu-scaling.
    ; Scripts in scripts/ are not covered by the staged src/ path rewriter.
    global BundledResourceRoot
    assetRoot := A_IsCompiled ? BundledResourceRoot : A_ScriptDir
    badgeAsset := assetRoot "\assets\controls\update-unread-circle.png"
    if !FileExist(badgeAsset)
        throw Error("Numeric unread badge smoke cannot load bundled PNG: " badgeAsset)
    ; Exercise the real image load order, DPI scaling and Win32 dimensions.
    for percent in [50, 100]
    {
        scale := percent / 100
        dpiScale := GetLauncherBadgeDpiScale()
        diameter := LauncherUnreadBadgeDiameter(24, scale)
        oneDigit := LauncherUnreadBadgeDiameter(1, scale)
        expectedPixels := Max(24, Round(AccessibilityFontSize(33) * scale))
        if diameter < oneDigit || diameter < 1
            throw Error("Two-digit unread badge must fit a readable, circular number.")
        panel := Gui(, "Native numeric unread badge smoke")
        badge := panel.Add("Picture", "x0 y0 w" diameter " h" diameter
            . " +0x40 BackgroundTrans",
            badgeAsset)
        region := 0
        try
        {
            imagePixels := Max(1, Round(diameter * dpiScale))
            badge.Value := "*w" imagePixels " *h" imagePixels " "
                . badgeAsset
            badge.Move(0, 0, diameter, diameter)
            ShapeCircularUpdateBadge(badge)
            rect := Buffer(16, 0)
            if !DllCall("user32\GetClientRect", "Ptr", badge.Hwnd, "Ptr", rect)
                throw Error("Unread picture bounds cannot be measured.")
            width := NumGet(rect, 8, "Int"), height := NumGet(rect, 12, "Int")
            if width != height || Abs(width - expectedPixels) > 2
                throw Error("Unread badge must be " expectedPixels
                    " physical pixels at " percent "% launcher scale, actual "
                    width "x" height " (DPI " dpiScale ").")
            if width > expectedPixels + 2
                throw Error("Footer unread circle is visually oversized: " width " pixels.")
            ; Verify the ACTUAL white two-digit overlay can use a readable
            ; font inside that unchanged circle. Check native text metrics,
            ; not merely the requested point size in source code.
            insetWidth := Max(1, Round(diameter * 0.90))
            insetHeight := insetWidth
            number := panel.Add("Text", "x0 y0 w" insetWidth " h" insetHeight
                . " Center +0x200 BackgroundTrans", "24")
            ApplyLauncherBadgeFont(scale, number)
            ShapeCircularUpdateBadge(number)
            numberRect := Buffer(16, 0)
            if !DllCall("user32\GetClientRect", "Ptr", number.Hwnd,
                "Ptr", numberRect, "Int")
                throw Error("Could not measure unread numeral bounds.")
            usableWidth := Max(1, NumGet(numberRect, 8, "Int") - 1)
            usableHeight := NumGet(numberRect, 12, "Int")
            measuredHeight := ReleaseNoteLineHeight(number)
            if !ReleaseNoteFits(number, number.Text, usableWidth)
                || measuredHeight > usableHeight
                throw Error("Enlarged unread digits clip the unchanged circular badge.")
            if percent = 100 && measuredHeight < 18
                throw Error("Unread numeral is still too small to read at full launcher scale.")
            region := DllCall("gdi32\CreateRectRgn", "Int", 0, "Int", 0,
                "Int", 0, "Int", 0, "Ptr")
            if !region
                throw Error("Unread circle region probe failed.")
            kind := DllCall("user32\GetWindowRgn", "Ptr", badge.Hwnd, "Ptr", region, "Int")
            if kind <= 0
                throw Error("Unread picture does not have its circular clipping region.")
            center := width // 2
            if !DllCall("gdi32\PtInRegion", "Ptr", region,
                "Int", center, "Int", center, "Int")
                || DllCall("gdi32\PtInRegion", "Ptr", region,
                    "Int", 0, "Int", 0, "Int")
                throw Error("Unread picture circle must clip its corners, not its center.")
            ; Confirm the transparent number overlays the circle safely.
            if DllCall("user32\GetWindowRgn", "Ptr", number.Hwnd,
                "Ptr", region, "Int") <= 0
                throw Error("Unread numeral overlay is not clipped to a circle.")
            if !DllCall("gdi32\PtInRegion", "Ptr", region,
                "Int", usableWidth // 2, "Int", usableHeight // 2, "Int")
                || DllCall("gdi32\PtInRegion", "Ptr", region,
                    "Int", 0, "Int", 0, "Int")
                throw Error("Unread numeral overlay region is not circular.")
        }
        finally
        {
            if region
                DllCall("gdi32\DeleteObject", "Ptr", region)
            panel.Destroy()
        }
    }
    try FileAppend("PASS: unread counts 4,3,2,1,0 and enlarged PNG circle with legible fitted numeral" Chr(10), "*")
}

; Exercise the real startup constructors, not just a parallel Picture fixture.
; No update requests, click handlers or persisted read receipts are invoked.
CheckLauncherFooterStartup()
{
    global LauncherGui, LauncherVersionLabel, LauncherUpdateBadge, LauncherUpdateNumber
    global LauncherScale, AccessibilityTextSize, AppConfig
    savedGui := LauncherGui, savedLabel := LauncherVersionLabel
    savedBadge := LauncherUpdateBadge, savedNumber := LauncherUpdateNumber
    global LauncherObservedUpdateVersion
    savedScale := LauncherScale, savedText := AccessibilityTextSize
    savedObserved := LauncherObservedUpdateVersion, savedVersion := AppConfig.Version
    panel := Gui("-Caption -Border", "Launcher footer startup smoke")
    try
    {
        LauncherGui := panel
        LauncherScale := 100
        AccessibilityTextSize := "Normal"
        CreateLauncherVersionLabel()
        CreateLauncherUpdateBadge()
        if LauncherVersionLabel.Text != ("v" AppConfig.Version)
            throw Error("Footer must show only the installed version.")
        for percent in [100, 50, 70, 100]
        {
            LauncherScale := percent
            scale := percent / 100
            for mode in ["Normal", "Large", "Extra Large", "Normal"]
            {
                AccessibilityTextSize := mode
                ScaleLauncherVersionLabel(scale)
                LauncherVersionLabel.GetPos(&lx, &ly, &lw, &lh)
                required := LauncherVersionLabelRequiredWidth(LauncherVersionLabel)
                if lx != Round(12 * scale) || ly + lh != Round(709 * scale)
                    || lw != required || lh < Ceil(ReleaseNoteLineHeight(LauncherVersionLabel) / GetLauncherBadgeDpiScale()) + 2
                    throw Error("Version-only footer must fit its text and retain the corner anchors.")
                for count in [1, 24, 100, 1]
                {
                    SetLauncherUnreadBadgeNumber(count)
                    LauncherUpdateBadge.GetPos(&x, &y, &w, &h)
                    diameter := LauncherUnreadBadgeDiameter(count, scale)
                    if w != diameter || h != diameter || x != GetLauncherUnreadBadgeX(LauncherVersionLabel, scale)
                        || y != GetLauncherUnreadBadgeY(LauncherVersionLabel, diameter, scale)
                        || LauncherUpdateNumber.Text != ("" count)
                        throw Error("Production footer startup or count resize has incorrect geometry.")
                    if x < lx + lw || x + w >= Round(820 * scale) || y < 0 || y + h > Round(714 * scale)
                        throw Error("Version-only footer badge overlaps or leaves the footer.")
                    if LauncherUpdateBadge.Visible || LauncherUpdateNumber.Visible
                        throw Error("Production footer badge must stay hidden until an update is available.")
                    rect := Buffer(16, 0)
                    if !DllCall("user32\GetClientRect", "Ptr", LauncherUpdateBadge.Hwnd, "Ptr", rect, "Int")
                        || Abs(NumGet(rect, 8, "Int") - Round(diameter * GetLauncherBadgeDpiScale())) > 2
                        || NumGet(rect, 8, "Int") != NumGet(rect, 12, "Int")
                        throw Error("Production footer Picture has incorrect native size.")
                }
            }
        }
        AppConfig.Version := "0.1.21-alpha"
        SetLauncherUpdateAvailable(true, "0.1.21-alpha.1", 1)
        if !LauncherUpdateBadge.Visible || !LauncherUpdateNumber.Visible || LauncherUpdateNumber.Text != "1"
            throw Error("New live offer did not reveal the existing badge.")
        SetLauncherUpdateAvailable(true, "0.1.21-alpha.2", 2)
        if !LauncherUpdateBadge.Visible || LauncherUpdateNumber.Text != "2"
            throw Error("Second live offer did not update the existing badge.")
        SetLauncherUpdateAvailable(true, "0.1.21-alpha.2", 0)
        if LauncherUpdateBadge.Visible || LauncherUpdateNumber.Visible
            throw Error("Read live offer did not clear its badge.")
        SetLauncherUpdateAvailable(true, "0.1.21-alpha.3", 1)
        if !LauncherUpdateBadge.Visible || LauncherUpdateNumber.Text != "1"
            throw Error("Later live offer did not restore its badge.")
        SetLauncherUpdateAvailable(false)
        if LauncherUpdateBadge.Visible || LauncherUpdateNumber.Visible
            throw Error("Withdrawn offer retained its badge.")
    }
    finally
    {
        panel.Destroy()
        LauncherObservedUpdateVersion := savedObserved, AppConfig.Version := savedVersion
        LauncherGui := savedGui, LauncherVersionLabel := savedLabel
        LauncherUpdateBadge := savedBadge, LauncherUpdateNumber := savedNumber
        LauncherScale := savedScale, AccessibilityTextSize := savedText
    }
    try FileAppend("PASS: production version-only footer corner reflow and hidden badge count resizing" Chr(10), "*")
}

; Stress-test a deliberately oversized sample Text control. The unread badge
; must follow the rendered last glyph, not the padded fixture rectangle.
CheckUnreadBadgeTextAdjacency()
{
    dpi := GetLauncherBadgeDpiScale()
    panel := Gui(, "Unread badge text adjacency smoke")
    panel.SetFont("s12 cC5A45C", LauncherThemeFont())
    label := panel.Add("Text", "x12 y10 BackgroundTrans",
        "v0.1.21-alpha.1")
    label.GetPos(, , &naturalWidth)
    padded := Ceil(naturalWidth * 1.25) + 4
    try
    {
        for percent in [50, 100]
        {
            scale := percent / 100
            label.Move(Round(12 * scale), Round(10 * scale),
                Round(padded * scale), Round(24 * scale))
            label.SetFont("s" Max(5, Round(12 * scale)), LauncherThemeFont())
            FitLauncherVersionLabelToText(label)
            label.GetPos(&labelX, , &labelWidth)
            badgeX := GetLauncherUnreadBadgeX(label, scale)
            textPixels := MeasureMissedUpdateTextWidth(label, label.Text)
            if labelWidth < Ceil(textPixels / dpi) + 1
                throw Error("Footer version glyphs still clip after native text fitting.")
            label.GetPos(, &labelY, , &labelH)
            diameter := LauncherUnreadBadgeDiameter(1, scale)
            if GetLauncherUnreadBadgeY(label, diameter, scale) != Round(labelY + (labelH - diameter) / 2)
                throw Error("Unread badge must align with the version label center.")
            screenGap := Round((badgeX - labelX) * dpi - textPixels)
            if screenGap < 0 || screenGap > Round(8 * dpi)
                throw Error("Footer badge must follow visible version text, "
                    "not the padded label bounds; gap=" screenGap
                    " device px at " percent "% scale.")
            if badgeX >= labelX + labelWidth + Max(1, Round(2 * scale))
                throw Error("Footer badge still anchors after the oversized padded text box.")
        }
    }
    finally
        panel.Destroy()
    try FileAppend("PASS: unread badge stays beside rendered version glyphs at 50 and 100 percent" Chr(10), "*")
}

; Verify native clipping for the actual circular red badge at the same
; launcher scales used by the compiled menu suite. Disposable controls only:
; no launcher profile, update feed, installed game or release data is changed.
CheckCircularUpdateBadgeRendering()
{
    for percent in [50, 100]
    {
        panel := Gui("-DPIScale", "Circular update badge smoke")
        badge := panel.Add("Text",
            "x0 y0 w22 h22 Center +0x200 BackgroundD63232", "1")
        badge.SetFont("s10 Bold cFFFFFF", LauncherThemeFont())
        region := 0
        try
        {
            ScaleOwnedMenuContent(panel, percent / 100)
            ShapeCircularUpdateBadge(badge)
            rect := Buffer(16, 0)
            if !DllCall("user32\GetClientRect", "Ptr", badge.Hwnd, "Ptr", rect, "Int")
                throw Error("Could not measure the native update badge.")
            width := NumGet(rect, 8, "Int")
            height := NumGet(rect, 12, "Int")
            expected := Round(22 * percent / 100)
            if width != expected || height != expected
                throw Error("Circular update badge did not scale to " percent " percent.")
            region := DllCall("gdi32\CreateRectRgn", "Int", 0, "Int", 0,
                "Int", 0, "Int", 0, "Ptr")
            if !region
                throw Error("Could not allocate update badge region probe.")
            kind := DllCall("user32\GetWindowRgn",
                "Ptr", badge.Hwnd, "Ptr", region, "Int")
            if kind = 0 || kind = -1
                throw Error("Circular update badge has no native clipping region.")
            center := expected // 2
            if !DllCall("gdi32\PtInRegion", "Ptr", region,
                "Int", center, "Int", center, "Int")
                || DllCall("gdi32\PtInRegion", "Ptr", region,
                    "Int", 0, "Int", 0, "Int")
                throw Error("Update badge must clip corners but retain its center.")
        }
        finally
        {
            if region
                DllCall("gdi32\DeleteObject", "Ptr", region)
            DestroyScaledMenu(panel)
        }
    }
    try FileAppend("PASS: circular red update badge has native clipping at 50 and 100 percent" Chr(10), "*")
}

; Inspect the actual painted rows in display order. A valid sentence can wrap
; across native controls, including at reduced launcher scale and high DPI.
ReadVisibleReleaseNotePage(panel, topBound, bottomBound)
{
    global UpdateNoteRowPaintState
    text := "", previousBottom := topBound
    for row in panel
    {
        if !row.Visible || !UpdateNoteRowPaintState.Has(row.Hwnd)
            continue
        row.GetPos(, &top, &width, &height)
        if top < topBound || top < previousBottom || top + height > bottomBound
            throw Error("Visible release-note rows overlap or exceed the viewport.")
        if height < ReleaseNoteLineHeight(row) || !ReleaseNoteFits(row, row.Text, width)
            throw Error("Visible release-note text does not fit its measured row.")
        previousBottom := top + height
        text .= row.Text " "
    }
    ; Ignore only whitespace introduced by wrapping; every non-space
    ; character must still be present, in order, on the visible page.
    return RegExReplace(text, "\s+")
}

ReleaseNotePageContains(pageText, phrase)
{
    return InStr(pageText, RegExReplace(phrase, "\s+")) != 0
}

; Exercise the real expanded-history scroll viewport against a disposable native
; panel. Only these local fixture notes are used; this never calls the updater,
; changes the published feed, or writes installed-version/user data.
CheckExpandablePublishedPreviewViewport()
{
    global ButtonFaces
    records := [
        {Version: "0.1.21-alpha.3", Label: "v0.1.21-alpha.3",
            Hotfix: true, Notes: "### New Features`n- **Update:** Latest update."},
        {Version: "0.1.21-alpha.2", Label: "v0.1.21-alpha.2",
            Hotfix: true, Notes: "### Improvements`n- **Launcher:** Previous improvement."},
        {Version: "0.1.21-alpha.1", Label: "v0.1.21-alpha.1",
            Hotfix: true, Notes: "### Bug Fixes`n- **Pack:** Older correction."}
    ]
    sections := BuildPublishedPreviewSections(records)
    if sections.EarlierCount != 2
        throw Error("Expected two earlier missed updates in preview fixture.")
    for percent in [50, 100]
    {
        scale := percent / 100
        panel := Gui("-DPIScale", "Missed-update history viewport smoke")
        panel.BackColor := "171008"
        switcher := {Update: 0}
        unregister := 0
        try
        {
            ScaleOwnedMenuContent(panel, scale)
            unregister := AddUpdateNotesViewport(panel, sections.Compact, scale,
                switcher, 44, 28, true)
            if !IsObject(switcher.Update)
                throw Error("Update preview has no expandable history viewport.")
            ; No earlier version's details should be in the compact notes.
            if InStr(sections.Compact, "Previous improvement.")
                || InStr(sections.Compact, "Older correction.")
                throw Error("Compact preview leaked an earlier hotfix's change.")
            ; Match the production callback call style: no implicit receiver.
            switcher.Update.Call(sections.Expanded)
            down := 0
            for control in panel
                if control.Text = "↓"
                    down := control
            if !IsObject(down) || !ButtonFaces.Has(down.Hwnd)
                throw Error("Update preview has no scroll-down button.")
            foundPrevious := false, foundOlder := false
            Loop 100
            {
                pageText := ReadVisibleReleaseNotePage(panel, Round(214 * scale), Round(544 * scale))
                foundPrevious := foundPrevious || ReleaseNotePageContains(pageText, "Previous improvement.")
                foundOlder := foundOlder || ReleaseNotePageContains(pageText, "Older correction.")
                if foundPrevious && foundOlder
                    break
                ButtonFaces[down.Hwnd].Action.Call()
            }
            if !foundPrevious || !foundOlder
                throw Error(Format("Earlier missed hotfix details cannot be reached at {} percent: previous={}, older={}.", percent, foundPrevious, foundOlder))
            switcher.Update.Call(sections.Compact)
            pageText := ReadVisibleReleaseNotePage(panel, Round(214 * scale), Round(544 * scale))
            if ReleaseNotePageContains(pageText, "Previous improvement.")
                || ReleaseNotePageContains(pageText, "Older correction.")
                throw Error("Collapsing earlier history did not hide older changes.")
        }
        finally
        {
            if IsObject(unregister)
                unregister()
            DestroyScaledMenu(panel)
        }
    }
    try FileAppend("PASS: expandable missed-update history scrolls and collapses at 50 and 100 percent" Chr(10), "*")
}

; Confirm the real 600px-wide reference composition keeps its notes inside
; the reserved upper section, with earlier history pinned beneath it. All
; controls and release records are disposable and contain no public update.
; Measure actual native font widths at the supported compact scales and
; normal status font. Verify hanging indents and distinct source-entry gaps.
CheckReleaseNoteReadabilityRows()
{
    panel := Gui("-DPIScale", "Release-note readability regression")
    try
    {
        sample := panel.Add("Text", "Hidden w200 h30")
        content := "### New Features`n- A first entry with enough words to wrap at narrow widths."
            . "`n- Second entry.`n`n### Bug Fixes`n- Last fix."
        for compact in [false, true]
        {
            for percent in [41, 50, 82, 100]
            {
                scale := percent / 100
                maxWidth := Max(80, Round(125 * scale))
                rows := BuildStyledReleaseNoteRows(content, sample, maxWidth, false, compact, scale)
                spacing := ReleaseNoteSpacing(scale, compact)
                if spacing.Section != Max(2, Round((compact ? 8 : 16) * scale))
                    || spacing.HeadingBody != Max(1, Round((compact ? 5 : 10) * scale))
                    || spacing.Bullet != Max(1, Round((compact ? 2 : 3) * scale))
                    throw Error("Shared release-note spacing policy changed.")
                ; Blank lines between headings and list items cannot alter layout.
                normalized := BuildStyledReleaseNoteRows(StrReplace(content, "`n", "`n`n`n"), sample, maxWidth, false, compact, scale)
                plain := rows
                if normalized.Length != plain.Length
                    throw Error("Blank lines changed heading layout.")
                for index, row in plain
                    if normalized[index].Text != row.Text || normalized[index].GapBefore != row.GapBefore
                        throw Error("Blank lines changed semantic heading spacing.")
                continued := false, nextBullet := false, nextSection := false, afterHeading := false
                for row in rows
                {
                    SetAccessibleTextFont(sample, UpdateNoteFont(row.Kind, false, compact, scale), UpdateNoteFontFace(row.Kind))
                    if !ReleaseNoteFits(sample, row.Text, maxWidth - row.Indent)
                        throw Error("Release-note readability fixture exceeds measured width.")
                    if row.Indent > 0
                    {
                        continued := true
                        if row.GapBefore != "" || row.Indent != ReleaseNoteTextWidth(sample, "• ")
                            throw Error("Wrapped release-note line lost its measured hanging indent.")
                    }
                    if row.GapBefore = "bullet"
                        nextBullet := true
                    if row.GapBefore = "section"
                        nextSection := true
                    if row.GapBefore = "heading-body"
                        afterHeading := true
                }
                if !continued || !nextBullet || !nextSection || !afterHeading
                    throw Error("Release-note spacing or hanging-indent fixture failed.")
            }
        }
    }
    finally
        DestroyScaledMenu(panel)
}

CheckCompactPublishedPreviewViewport()
{
    global ButtonFaces, AppConfig, UpdateNoteRowPaintState
    CheckReleaseNoteReadabilityRows()
    records := [
        {Version: "0.1.21-alpha.3", Label: "v0.1.21-alpha.3",
            Hotfix: true, Notes: "### New Features`n- Red circular 1 update notification.`n`n### Improvements`n- Cleaner update preview layout.`n- Better readability for grouped changes.`n`n### Bug Fixes`n- Fixed Expansion Pack disable flow when verification fails."},
        {Version: "0.1.21-alpha.2", Label: "v0.1.21-alpha.2",
            Hotfix: true, Notes: "### Improvements`n- Previous sample improvement."},
        {Version: "0.1.21-alpha.1", Label: "v0.1.21-alpha.1",
            Hotfix: true, Notes: "### Bug Fixes`n- Older sample repair."}
    ]
    sections := BuildPublishedPreviewSections(records)
    if sections.Title != "Latest Patch — v0.1.21-alpha.3"
        || sections.EarlierLabels.Length != 2
        || !InStr(sections.Latest, "New Features")
        || InStr(sections.Latest, "Previous sample improvement.")
        throw Error("Compact preview latest/earlier data contract changed.")
    for percent in [41, 50, 82, 100]
    {
        scale := percent / 100
        panel := Gui("-DPIScale", "Compact preview viewport regression")
        panel.BackColor := "171008"
        switcher := {Update: 0}
        unregister := 0
        try
        {
            ScaleOwnedMenuContent(panel, scale)
            unregister := AddUpdateNotesViewport(panel, sections.Latest, scale,
                switcher, 0, 100, true, true, true)
            if !IsObject(switcher.Update)
                throw Error("Compact preview scroll-update callback was not initialized.")
            borderFound := false, up := 0, down := 0, track := 0, thumb := 0
            for control in panel
            {
                control.GetPos(&cx, &cy, &cw, &ch)
                if Abs(cx - Round(23 * scale)) <= 1
                    && Abs(cy - Round(168 * scale)) <= 1
                    && Abs(cw - Round(554 * scale)) <= 1
                    && Abs(ch - Round(241 * scale)) <= 1
                    borderFound := true
                if control.Text = "↑"
                    up := control
                if control.Text = "↓"
                    down := control
                if Abs(cx - Round(561 * scale)) <= 1
                    && Abs(cw - Round(16 * scale)) <= 1
                    && ch > Round(100 * scale)
                    track := control
                if Abs(cx - Round(565 * scale)) <= 1
                    && Abs(cw - Round(8 * scale)) <= 1
                    thumb := control
            }
            if !borderFound
                throw Error("Compact gold viewport does not match the reference card bounds.")
            if !IsObject(up) || !IsObject(down) || !IsObject(track) || !IsObject(thumb)
                throw Error("Compact preview scrollbar controls are missing.")
            if !ButtonFaces.Has(down.Hwnd)
                throw Error("Compact preview scroll-down button lost its themed face.")
            ; Track and thumb must be wholly between the arrows, not painted
            ; beneath the upper button as in the regressed production preview.
            up.GetPos(, &upY, , &upHeight)
            down.GetPos(, &downY)
            track.GetPos(, &trackY, , &trackHeight)
            if trackY < upY + upHeight + Max(1, Round(2 * scale))
                || trackY + trackHeight > downY - Max(1, Round(2 * scale))
                throw Error("Compact scrollbar track overlaps an arrow button.")
            ; The taller missed-version list intentionally shortens the
            ; changelog. Confirm the first heading and the last fix remain
            ; available through its independent arrowed scrollbar.
            if percent = 82 || percent = 100
            {
                seenFirst := false, seenLast := false
                pageText := ReadVisibleReleaseNotePage(panel, Round(178 * scale), Round(409 * scale))
                seenFirst := ReleaseNotePageContains(pageText, "New Features")
                if !seenFirst
                    throw Error("Compact notes lost the first New Features heading.")
                Loop 100
                {
                    pageText := ReadVisibleReleaseNotePage(panel, Round(178 * scale), Round(409 * scale))
                    seenLast := ReleaseNotePageContains(pageText, "Fixed Expansion Pack disable flow when verification fails.")
                    if seenLast
                        break
                    if !down.Visible
                        throw Error("Latest changelog cannot scroll to its last fix.")
                    ButtonFaces[down.Hwnd].Action.Call()
                }
                if !seenLast
                    throw Error("Compact latest notes cannot reach the final Bug Fixes entry.")
            }
            switcher.Update.Call(sections.Expanded)
            if track.Visible != thumb.Visible
                throw Error("Compact scrollbar track and thumb visibility disagree.")
            if track.Visible
            {
                thumb.GetPos(, &thumbY, , &thumbHeight)
                if thumbY < trackY || thumbY + thumbHeight > trackY + trackHeight
                    throw Error("Compact scrollbar thumb extends outside its track.")
            }
            seenOlder := false
            Loop 100
            {
                pageText := ReadVisibleReleaseNotePage(panel, Round(178 * scale), Round(409 * scale))
                seenOlder := ReleaseNotePageContains(pageText, "Older sample repair.")
                if seenOlder
                    break
                ButtonFaces[down.Hwnd].Action.Call()
            }
            if !seenOlder
                throw Error("Earlier note cannot be scrolled into the compact preview.")
            switcher.Update.Call(sections.Latest)
            pageText := ReadVisibleReleaseNotePage(panel, Round(178 * scale), Round(409 * scale))
            if ReleaseNotePageContains(pageText, "Older sample repair.")
                throw Error("Collapsing compact history did not restore latest-only notes.")
        }
        finally
        {
            if IsObject(unregister)
                unregister()
            DestroyScaledMenu(panel)
        }
    }
    ; Exercise whatever notes match the installed build, without hard-coded
    ; release titles, feature names or fix wording. The disposable fixtures
    ; above still cover compact history when no bundled notes are available.
    realVersion := AppConfig.Version
    realNotes := ReadBundledVersionNotes(realVersion)
    if realNotes != ""
    {
        versionInfo := ParseTes3npVersion(realVersion)
        realSection := BuildPublishedPreviewSections([
            {Version: realVersion, Label: "v" realVersion,
                Hotfix: versionInfo.Hotfix > 0, Notes: realNotes}])
        panel := Gui("-DPIScale", "Bundled release-note clipping check")
        unregister := 0
        try
        {
            ; Use a separate measurement control so visible row styles are
            ; never altered by the independent expected-row calculation.
            measure := panel.Add("Text", "Hidden w507 h1")
            expected := BuildStyledReleaseNoteRows(realSection.Latest, measure, 497, true, true, 1.0)
            switcher := {Update: 0}
            unregister := AddUpdateNotesViewport(panel, realSection.Latest, 1.0,
                switcher, 0, 100, true, true, false)
            down := 0
            for control in panel
                if control.Text = Chr(0x2193)
                    down := control
            if !IsObject(down) || !ButtonFaces.Has(down.Hwnd)
                throw Error("Bundled release scrollbar has no native down action.")
            reachedEnd := false
            Loop expected.Length
            {
                offset := A_Index
                ReadVisibleReleaseNotePage(panel, 178, 580)
                visibleCount := 0
                for control in panel
                {
                    if !control.Visible || !UpdateNoteRowPaintState.Has(control.Hwnd)
                        continue
                    index := offset + visibleCount
                    if index > expected.Length || control.Text != expected[index].Text
                        throw Error("Bundled release-note scrolling skipped or changed a row.")
                    visibleCount += 1
                }
                if !visibleCount
                    throw Error("Bundled release-note viewport is empty.")
                if offset + visibleCount - 1 = expected.Length
                {
                    reachedEnd := true
                    break
                }
                if !down.Visible
                    break
                ButtonFaces[down.Hwnd].Action.Call()
            }
            if !reachedEnd
                throw Error("Bundled release-note scrolling cannot reach the final row.")
        }
        finally
        {
            if IsObject(unregister)
                unregister()
            DestroyScaledMenu(panel)
        }
    }
    try FileAppend("PASS: full-height production preview and bundled release clipping at 41, 50, 82 and 100 percent" Chr(10), "*")
}

; Verify one, three, and many published update links at the actual native
; preview scales. These disposable versions never reach GitHub or the updater.
CheckMissedUpdateLinkViewport()
{
    global ButtonFaces
    for count in [1, 3, 7, 24]
    {
        ; Generate one offered version followed by exactly 'count' older
        ; skipped releases; the offered version must NEVER enter this list.
        offered := "0.1.21-alpha." (count + 1)
        records := [{Version: offered, Label: "v" offered,
            Hotfix: true, Notes: "### Bug Fixes`n- Current offered update."}]
        Loop count
        {
            version := "0.1.21-alpha." (count - A_Index + 1)
            records.Push({Version: version, Label: "v" version,
                Hotfix: true, Notes: "### Bug Fixes`n- A verified test note."})
        }
        sections := BuildPublishedPreviewSections(records)
        if sections.MissedVersions.Length != count
            throw Error("Missed-updates list included the current offer or lost earlier releases.")
        if sections.MissedVersions[1].Version != records[2].Version
            || sections.MissedVersions[count].Version != records[count + 1].Version
            throw Error("Missed versions do not preserve newest-first order.")
        for record in sections.MissedVersions
            if record.Url != GetPublishedVersionNotesUrl(record.Version)
                throw Error("Missed update does not link to its exact GitHub release tag.")
        for percent in [41, 50, 82, 100]
        {
            scale := percent / 100
            panel := Gui("-DPIScale", "Missed updates viewport smoke")
            ; Mirror the production heading BEFORE launcher scaling, so its
            ; real scaled HWND bounds can be checked against the opaque list.
            panel.SetFont("s12 Bold cE7BE70", LauncherThemeFont())
            heading := panel.Add("Text", "x40 y424 w520 h28 BackgroundTrans", "Updates You Missed")
            ; Disposable records exercise one, several and many releases.
            ; Their read callbacks never access the user's real INI state.
            items := sections.MissedVersions
            seen := Map()
            state := {Offered: "",
                IsRead: (version) => seen.Has(version),
                MarkRead: (version) => (seen[version] := true),
                RefreshCount: (*) => 0}
            observer := {}
            unregister := 0
            try
            {
                ScaleOwnedMenuContent(panel, scale)
                unregister := AddMissedUpdateLinks(panel, items,
                    scale, 0, 100, heading, observer, state)
                if !IsObject(observer.Refresh) || observer.Rows.Length != 4
                    || observer.Badges.Length != 4 || !IsObject(observer.Clear)
                    throw Error("Missed-updates viewport did not initialize its rows.")
                expectedCaption := count > 1 ? "Mark All Read" : "Mark Read"
                if observer.Clear.Text != expectedCaption
                    throw Error("Unread-count action caption incorrect on initialization.")
                if !IsMissedUpdateCursorTarget(observer.Rows[1].Hwnd)
                    || !IsMissedUpdateCursorTarget(observer.Badges[1].Hwnd)
                    throw Error("Clickable release controls must use the hand cursor.")
                ; Every link begins at the production inset, independent
                ; of how many published versions must be displayed.
                observer.Rows[1].GetPos(&firstLinkX)
                if Abs(firstLinkX - Round(48 * scale)) > 1
                    throw Error("Version links must start at the production row inset.")
                ; This previously passed because the smoke test contained no
                ; heading: the list was drawn five pixels over its last glyphs.
                heading.GetPos(, &headingY, , &headingHeight)
                observer.Viewport.GetPos(, &listY, , &listHeight)
                if listY < headingY + headingHeight + Max(1, Round(8 * scale))
                    throw Error("Opaque missed-updates viewport covers the heading text.")
                if listY + listHeight > Round(622 * scale) + 1
                    throw Error("Missed-updates viewport spills below the gold frame.")
                ; Actual lower heading separator is at y454. The first
                ; release link needs visible air below it at all scales.
                if listY < Round(462 * scale) - 1
                    throw Error("First missed-version entry starts too close to its gold divider.")
                visible := 0
                previousBottom := 0
                for slot, row in observer.Rows
                {
                    badge := observer.Badges[slot]
                    if !row.Visible
                    {
                        if badge.Visible
                            throw Error("An offscreen missed update retains its red (1) badge.")
                        continue
                    }
                    if !badge.Visible
                        throw Error("A visible missed update is missing its red (1) badge.")
                    visible += 1
                    row.GetPos(&x, &y, &width, &height)
                    if previousBottom && y <= previousBottom
                        throw Error("Missed-update Text controls overlap and may erase glyphs.")
                    previousBottom := y + height
                    badge.GetPos(&badgeX, &badgeY, &badgeWidth, &badgeHeight)
                    if badgeX < x || badgeX + badgeWidth > x + width
                        || badgeY < y || badgeY + badgeHeight > y + height
                        || Abs(badgeWidth - Round(20 * scale)) > 1
                        || Abs(badgeHeight - Round(20 * scale)) > 1
                        throw Error("Red (1) must stay directly beside its missed version inside the visible link.")
                    if x < Round(48 * scale) - 1
                        || x + width > Round(544 * scale) + 1
                        || y < Round(462 * scale) - 1
                        || y + height > Round(622 * scale) + 1
                        || !ReleaseNoteFits(row, row.Text, width)
                        || height < ReleaseNoteLineHeight(row) + Round(8 * scale)
                        throw Error("A missed-update hyperlink or its font clips the lower gold frame.")
                }
                if visible != Min(observer.Page.VisibleRows, count)
                    throw Error("Missed-updates list shows the wrong number of visible links.")
                if percent = 100 && count = 24 && observer.Page.VisibleRows < 4
                    throw Error("A normal-sized missed-updates list must display four entries: "
                        observer.Page.VisibleRows " fitted, native row=" observer.RowHeight
                        "px, step=" observer.RowStep "px, list top=" listY
                        "px, bottom=" observer.BottomLimit "px.")
                scrollExpected := count > observer.Page.VisibleRows
                if (observer.Track.Visible || observer.Thumb.Visible
                    || observer.Up.Visible || observer.Down.Visible) != scrollExpected
                    throw Error("Missed-updates arrows and scrollbar must appear together only when scrolling is needed.")
                if !ButtonFaces.Has(observer.Up.Hwnd) || !ButtonFaces.Has(observer.Down.Hwnd)
                    throw Error("Missed-updates arrows do not use the parent changelog's themed buttons.")
                observer.Up.GetPos(, &upY, , &upHeight)
                observer.Down.GetPos(, &downY)
                observer.Track.GetPos(, &trackY, , &trackHeight)
                if trackY < upY + upHeight + Max(1, Round(2 * scale))
                    || trackY + trackHeight > downY - Max(1, Round(2 * scale))
                    throw Error("Missed-update scrollbar track overlaps a themed arrow.")
                if count > observer.Page.VisibleRows
                {
                    observer.Page.Offset := observer.Page.MaxOffset
                    observer.Refresh.Call()
                    foundLast := false
                    for row in observer.Rows
                        if row.Visible && row.Text = sections.MissedVersions[count].Label
                            foundLast := true
                    if !foundLast
                        throw Error("Scrolling missed updates cannot reach the oldest omitted version.")
                    observer.Track.GetPos(, &trackY, , &trackHeight)
                    observer.Thumb.GetPos(, &thumbY, , &thumbHeight)
                    if thumbY < trackY || thumbY + thumbHeight > trackY + trackHeight
                        throw Error("Missed-updates scrollbar thumb escapes the track.")
                }
                ; Mark Read is a fixed footer control, not an item in the
                ; scrollable release list. It must be visible at BOTH ends.
                if !observer.Clear.Visible || observer.Clear.Text != expectedCaption
                    throw Error("Unread-count action must stay visible beneath release links.")
                observer.Clear.GetPos(&clearX, &clearY, &clearWidth, &clearHeight)
                originalClearY := clearY
                if clearX < Round(34 * scale) - 1
                    || clearY < listY + listHeight + Max(1, Round(4 * scale))
                    || clearY + clearHeight > Round(654 * scale) + 1
                    throw Error("Mark Read must fit inside the reserved gold footer area.")
                observer.Page.Offset := observer.Page.MaxOffset
                observer.Refresh.Call()
                observer.Clear.GetPos(, &scrolledClearY)
                if !observer.Clear.Visible || scrolledClearY != originalClearY
                    throw Error("Mark Read moved or disappeared when scrolling releases.")
                if count >= 7
                {
                    ; Only the selected release is marked read first.
                    observer.Page.Offset := 1
                    observer.Refresh.Call()
                    first := items[1]
                    MarkMissedUpdateItemRead(observer.Page, first)
                    observer.Refresh.Call()
                    if !IsMissedUpdateRead(observer.Page, first)
                        || observer.Badges[1].Visible
                        throw Error("Click-to-read hid the entry or left its red notification visible.")
                    ClearMissedUpdateBadges(observer.Page)
                    if !observer.Clear.Visible || observer.Clear.Text != "Mark Read"
                        throw Error("Mark Read must remain visible after clearing.")
                    for item in items
                        if !IsMissedUpdateRead(observer.Page, item)
                            throw Error("Clear failed to mark all missed versions read.")
                    observer.Page.Offset := 1
                    observer.Refresh.Call()
                    if !observer.Rows[1].Visible || observer.Badges[1].Visible
                        throw Error("Clear must preserve visible links while hiding their red badge.")
                }
                if count = 3 && percent = 100
                {
                    MarkMissedUpdateItemRead(observer.Page, items[1])
                    MarkMissedUpdateItemRead(observer.Page, items[2])
                    observer.Refresh.Call()
                    if observer.Clear.Text != "Mark Read"
                        throw Error("One remaining unread release must display Mark Read.")
                    MarkMissedUpdateItemRead(observer.Page, items[3])
                    observer.Refresh.Call()
                    if observer.Clear.Text != "Mark Read"
                        throw Error("Cleared release list must not show Mark All Read.")
                }
            }
            finally
            {
                if IsObject(unregister)
                {
                    unregister()
                    if IsMissedUpdateCursorTarget(observer.Rows[1].Hwnd)
                        throw Error("Closed preview retained stale link-cursor target.")
                }
                panel.Destroy()
            }
        }
    }
    try FileAppend("PASS: missed-update links and red (1) markers fit and scroll for 1, 3, 7 and 24 versions at 41-100 percent" Chr(10), "*")
}

; Exercise actual AutoHotkey Text autosizing and the metadata fallback without
; showing an update or changing any installed profile, game, or release data.
CheckUpdatePreviewMetadataLayout()
{
    scenarios := [
        {Installed: "0.1.20-alpha", Latest: "0.1.22-alpha.2", Channel: "alpha"},
        {Installed: "0.1.22-alpha.1", Latest: "0.1.22-alpha.2", Channel: "alpha"},
        {Installed: "0.1.22-alpha.10", Latest: "0.1.23-alpha.100", Channel: "alpha"},
        {Installed: "1.0.0-live.10", Latest: "1.0.0-live.100", Channel: "live"},
        ; Deliberately long build numbers exercise the second- and third-row
        ; fallback so future hotfix suffixes never paint over Channel.
        {Installed: "0.1.22-alpha.12345678901234567890",
            Latest: "0.1.23-alpha.12345678901234567890", Channel: "alpha"},
        {Installed: "0.1.22-alpha.1234567890123456789012345678901234567890",
            Latest: "0.1.23-alpha.1234567890123456789012345678901234567890", Channel: "alpha"}
    ]
    for scenario in scenarios
    {
        metadataPanel := Gui("-DPIScale")
        try
        {
            extra := AddUpdatePreviewMetadata(metadataPanel,
                scenario.Installed, scenario.Latest, scenario.Channel)
            bounds := [], separators := 0
            for control in metadataPanel
            {
                control.GetPos(&x, &y, &width, &height)
                ; The premium metadata card includes decorative gold rules.
                ; Keep caption validation strict, and separately verify the
                ; dividers rather than treating them as truncated captions.
                if control.Text = ""
                {
                    if width != 1 || height != 18 || y != 83 || x < 30 || x > 770
                        throw Error("Gold metadata separator escaped its measured gap.")
                    separators += 1
                    continue
                }
                fits := ReleaseNoteFits(control, control.Text, width)
                if x < 30 || x + width > 770 || width < 1 || height != 26 || !fits
                    throw Error("Update preview metadata is clipped or offscreen: " control.Text
                        " [x=" x ", y=" y ", width=" width ", height=" height ", textFits=" fits "]")
                bounds.Push({X: x, Y: y, Right: x + width, Bottom: y + height})
            }
            if bounds.Length != 3 || (extra != 0 && extra != 32 && extra != 64)
                throw Error("Update preview metadata layout returned invalid controls or spacing.")
            expectedSeparators := extra = 0 ? 2 : extra = 32 ? 1 : 0
            if separators != expectedSeparators
                throw Error("Gold metadata dividers do not match the wrapped caption rows.")
            bottomRow := Max(bounds[1].Y, bounds[2].Y, bounds[3].Y)
            if bottomRow - 80 != extra
                throw Error("Update preview frame does not follow the bottom metadata row.")
            for i, current in bounds
                for j, later in bounds
                {
                    if j <= i
                        continue
                    if current.X < later.Right && current.Right > later.X
                        && current.Y < later.Bottom && current.Bottom > later.Y
                        throw Error("Update preview metadata overlaps at this version length.")
                }
        }
        finally
            metadataPanel.Destroy()
    }
}

; Use real AHK Text measurement to ensure reference-size update metadata is
; centered as one group with padding and cannot overlap a neighboring field.
CheckCenteredCompactUpdateMetadata()
{
    cases := [
        {Installed: "0.1.21-alpha", Latest: "0.1.21-alpha.3", Channel: "alpha"},
        {Installed: "0.1.22-alpha.10", Latest: "0.1.23-alpha.100", Channel: "alpha"}
    ]
    for item in cases
    {
        panel := Gui("-DPIScale")
        try
        {
            extra := AddUpdatePreviewMetadata(panel, item.Installed, item.Latest,
                item.Channel, true)
            if extra != 0
                throw Error("Compact Installed | Latest | Channel must stay on one line.")
            textParts := [], separators := []
            for control in panel
            {
                control.GetPos(&x, &y, &width, &height)
                if control.Text = ""
                {
                    separators.Push({X: x, Y: y, Width: width, Height: height})
                    continue
                }
                if x < 48 || x + width > 552 || y != 61 || height != 26
                    throw Error("Compact metadata clipped or wrapped onto another line.")
                if !ReleaseNoteFits(control, control.Text, width)
                    throw Error("Compact metadata text was truncated.")
                textParts.Push({Text: control.Text, X: x, Y: y,
                    Right: x + width, Bottom: y + height})
            }
            if textParts.Length != 6 || separators.Length != 2
                throw Error("Compact preview requires three separately colored label/value pairs and two dividers.")
            expectedLabels := ["Installed:", "Latest:", "Channel:"]
            expectedValues := ["v" item.Installed, "v" item.Latest, item.Channel]
            fields := []
            Loop 3
            {
                label := textParts[2 * A_Index - 1]
                value := textParts[2 * A_Index]
                if label.Text != expectedLabels[A_Index] || value.Text != expectedValues[A_Index]
                    throw Error("Compact label/value texts do not match the reference.")
                if label.Y != value.Y || value.X - label.Right != 3
                    throw Error("Gold metadata labels must align directly before their ivory values.")
                fields.Push({X: label.X, Right: value.Right})
            }
            visualCenter := (fields[1].X + fields[3].Right) / 2
            if Abs(visualCenter - 300) > 2
                throw Error("Installed/Latest/Channel are not centered together.")
            if fields[1].X < 48 || fields[3].Right > 552
                throw Error("Compact metadata lost its balanced side padding.")
            if fields[1].Right >= fields[2].X || fields[2].Right >= fields[3].X
                throw Error("Compact metadata fields overlap.")
            for sep in separators
                if sep.Y != 64 || sep.Width != 1 || sep.Height != 18
                    throw Error("Gold column divider not aligned with metadata.")
            if separators[1].X - fields[1].Right < 8
                || fields[2].X - (separators[1].X + 1) < 8
                || separators[2].X - fields[2].Right < 8
                || fields[3].X - (separators[2].X + 1) < 8
                throw Error("Gold separators need visible breathing room on both sides.")
        }
        finally
            panel.Destroy()
    }
    try FileAppend("PASS: gold metadata labels and ivory values, centered with safe dividers" Chr(10), "*")
}

; Exercise the update handshake without launching the UI or writing AppData.
CheckUpdateStateHandshake()
{
    try
    {
        GetPendingUpdateStatePath()
        ExitApp(0)
    }
    catch Error as err
    {
        FileAppend("Update-state probe: " err.Message Chr(10), "*")
        ExitApp(223)
    }
}


CheckNativeMacroPanelProtocol()
{
    folder := A_Temp "\tes3np-panel-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        spec := ReadNativeMacroPanelSpec(folder)
        if IsObject(spec)
            return false
        IniWrite("1", folder "\macro.ini", "Macro", "PanelProtocol")
        IniWrite("2", folder "\panel.ini", "Panel", "Fields")
        IniWrite("Advanced", folder "\panel.ini", "Panel", "ExtraAction")
        IniWrite("key", folder "\panel.ini", "Field1", "Id")
        IniWrite("Input key", folder "\panel.ini", "Field1", "Label")
        IniWrite("slots", folder "\panel.ini", "Field2", "Id")
        IniWrite("Slots", folder "\panel.ini", "Field2", "Label")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Fields.Length != 2 || spec.Fields[1].Id != "key"
            || spec.ExtraAction != "Advanced" || spec.WindowTitle != "Macro" || spec.WindowWidth != 680
            || !spec.LegacyActions || spec.Actions.Length != 3 || spec.Actions[2].Caption != "Advanced"
            return false
        if spec.Intro.Heading != "" || spec.Intro.Paragraphs.Length
            return false
        introPath := folder "\panel.ini"
        if spec.Fields[1].Suffix != ""
            return false
        IniWrite("min / 0 = Off", introPath, "Field1", "Suffix")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Fields[1].Suffix != "min / 0 = Off"
            return false
        IniWrite("1234567890123456789012345", introPath, "Field1", "Suffix")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(introPath, "Field1", "Suffix")
        IniWrite("Instructions", introPath, "Intro", "Heading")
        IniWrite("2", introPath, "Intro", "Paragraphs")
        IniWrite("First paragraph.", introPath, "Intro", "Paragraph1")
        IniWrite("Second paragraph.", introPath, "Intro", "Paragraph2")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Intro.Heading != "Instructions"
            || spec.Intro.Paragraphs.Length != 2 || spec.Intro.Paragraphs[2] != "Second paragraph."
            return false
        IniWrite("5", introPath, "Intro", "Paragraphs")
        Loop 3
            IniWrite("Additional paragraph.", introPath, "Intro", "Paragraph" (A_Index + 2))
        IniWrite("Settings", introPath, "Panel", "FieldsHeading")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Intro.Paragraphs.Length != 5 || spec.FieldsHeading != "Settings"
            return false
        IniWrite("6", introPath, "Intro", "Paragraphs")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("2", introPath, "Intro", "Paragraphs")
        IniDelete(introPath, "Panel", "FieldsHeading")
        IniDelete(introPath, "Intro", "Paragraph2")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("Second paragraph.", introPath, "Intro", "Paragraph2")
        spec := ReadNativeMacroPanelSpec(folder)
        link := {Folder: folder, PanelSpec: spec, PanelSerial: 1}
        path := folder "\panel-view.ini"
        IniWrite("1", path, "Panel", "Ack")
        IniWrite("Waiting", path, "Panel", "Status")
        IniWrite("Saved", path, "Panel", "Message")
        IniWrite("LCtrl", path, "Values", "key")
        IniWrite("", path, "Values", "slots")
        view := ReadNativeMacroPanelView(link)
        if !IsObject(view) || view.Ack != 1 || view.Values["key"] != "LCtrl"
            || view.Values["slots"] != "" || view.Status != "Waiting"
            return false
        IniWrite("2", path, "Panel", "Ack")
        if IsObject(ReadNativeMacroPanelView(link))
            return false
        IniWrite("1", path, "Panel", "Ack")
        IniDelete(path, "Values", "slots")
        if IsObject(ReadNativeMacroPanelView(link))
            return false
        IniWrite("ordered-choice", folder "\panel.ini", "Field2", "Type")
        IniWrite("1,2,3,4,5,6,7,8,9", folder "\panel.ini", "Field2", "Choices")
        IniWrite("3", folder "\panel.ini", "Field2", "MaxSelections")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Fields[1].Kind != "text" || spec.Fields[2].Choices.Length != 9
            return false
        field := spec.Fields[2]
        for minWidth in [72, 110, 170]
        {
            grid := NativeMacroChoiceGridPlan(9, minWidth, 34)
            if grid.Width < minWidth || grid.Columns * grid.Width + (grid.Columns - 1) * 6 > 312
                || grid.Height < Ceil(9 / grid.Columns) * 40
                return false
        }
        if !IsObject(ParseNativeMacroChoices(field, "")) || IsObject(ParseNativeMacroChoices(field, "1, 1"))
            || IsObject(ParseNativeMacroChoices(field, "1, 2, 3, 4")) || IsObject(ParseNativeMacroChoices(field, "0"))
            return false
        value := ToggleNativeMacroChoiceValue(field, "", "3")
        value := ToggleNativeMacroChoiceValue(field, value, "2")
        value := ToggleNativeMacroChoiceValue(field, value, "7")
        if value != "3, 2, 7" || ToggleNativeMacroChoiceValue(field, value, "9") != value
            return false
        value := ToggleNativeMacroChoiceValue(field, value, "2")
        if value != "3, 7" || ToggleNativeMacroChoiceValue(field, value, "2") != "3, 7, 2"
            || ToggleNativeMacroChoiceValue(field, "3", "3") != ""
            return false
        link.PanelSpec := spec
        IniWrite("3, 2, 7", path, "Values", "slots")
        if !IsObject(ReadNativeMacroPanelView(link))
            return false
        IniWrite("3, 3", path, "Values", "slots")
        if IsObject(ReadNativeMacroPanelView(link))
            return false
        ; Older manifests retain their button appearance and allowed choices.
        if field.Style != "buttons"
            return false
        IniWrite("square-grid", folder "\panel.ini", "Field2", "Style")
        IniWrite("1,2,3,4,5,6,7,8,9,0", folder "\panel.ini", "Field2", "Choices")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Fields[2].Style != "square-grid"
            || spec.Fields[2].Choices.Length != 10 || spec.Fields[2].Choices[10] != "0"
            return false
        field := spec.Fields[2]
        grid := NativeMacroSquareGridPlan(10, 40)
        if grid.Columns != 5 || grid.Width != grid.CellHeight
            || grid.Columns * grid.Width + 24 > 312 || grid.Height != 2 * (grid.Width + 6) + 4
            return false
        value := ToggleNativeMacroChoiceValue(field, "", "0")
        if value != "0" || ToggleNativeMacroChoiceValue(field, value, "0") != ""
            return false
        value := ToggleNativeMacroChoiceValue(field, value, "3")
        value := ToggleNativeMacroChoiceValue(field, value, "7")
        if value != "0, 3, 7" || ToggleNativeMacroChoiceValue(field, value, "9") != value
            || ToggleNativeMacroChoiceValue(field, value, "3") != "0, 7"
            || IsObject(ParseNativeMacroChoices(field, "0, 0"))
            return false
        link.PanelSpec := spec
        IniWrite("0", path, "Values", "slots")
        view := ReadNativeMacroPanelView(link)
        if !IsObject(view) || view.Values["slots"] != "0"
            return false
        IniWrite("3, 0, 7", path, "Values", "slots")
        if !IsObject(ReadNativeMacroPanelView(link))
            return false
        IniWrite("3, 7, 0", path, "Values", "slots")
        if !IsObject(ReadNativeMacroPanelView(link))
            return false
        IniDelete(folder "\panel.ini", "Field2", "Style")
        IniWrite("1,1", folder "\panel.ini", "Field2", "Choices")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("1,2,3", folder "\panel.ini", "Field2", "Choices")
        IniWrite("4", folder "\panel.ini", "Field2", "MaxSelections")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("3", folder "\panel.ini", "Field2", "MaxSelections")
        IniWrite("key", folder "\panel.ini", "Field2", "Id")
        return !IsObject(ReadNativeMacroPanelSpec(folder))
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

WriteMacroCopyCheckFailure(detail)
{
    detail := "Native macro copy alignment: " detail Chr(10)
    try FileAppend(detail, "**")
    if A_Args.Length >= 2 && (A_Args[1] = "--check" || A_Args[1] = "--check-macro-regressions")
        try FileAppend(detail, A_Args[2], "UTF-8-RAW")
    return false
}

CheckNativeMacroCopyAlignment()
{
    fixtureGui := Gui("-DPIScale")
    stage := "font"
    try
    {
        SetAccessibleTextFont(fixtureGui, "s10 Norm", LauncherThemeFont())
        stage := "create centered copy"
        centered := AddGoldPromptCopyControl(fixtureGui, 8, 8, 184, 20, "Centered copy", true)
        stage := "create default copy"
        ordinary := AddGoldPromptCopyControl(fixtureGui, 8, 80, 184, 20, "Default copy")
        stage := "read native styles"
        centerStyle := DllCall("user32\GetWindowLongW", "Ptr", centered.Control.Hwnd, "Int", -16, "UInt")
        leftStyle := DllCall("user32\GetWindowLongW", "Ptr", ordinary.Control.Hwnd, "Int", -16, "UInt")
        centerType := centerStyle & 0x1F
        leftType := leftStyle & 0x1F
        stage := "measure actual controls"
        centered.Control.GetPos(, , , &centerHeight)
        ordinary.Control.GetPos(, , , &leftHeight)
        if centerType != 1 || (leftType != 0 && leftType != 12)
            || centerHeight != 20 + centered.ExtraHeight || leftHeight != 20 + ordinary.ExtraHeight
            return WriteMacroCopyCheckFailure("center style=" Format("0x{:08X}", centerStyle)
                ", default style=" Format("0x{:08X}", leftStyle)
                ", centered height=" centerHeight ", default height=" leftHeight
                ", centered extra=" centered.ExtraHeight ", default extra=" ordinary.ExtraHeight
                ", compiled=" A_IsCompiled)
        stage := "read synthetic captions"
        if centered.Control.Text != "Centered copy" || ordinary.Control.Text != "Default copy"
            return WriteMacroCopyCheckFailure("synthetic captions did not match; compiled=" A_IsCompiled)
        stage := "dynamic centered text"
        dynamic := AddGoldPromptText(fixtureGui, "x8 y150 w184 BackgroundTrans +Wrap", "", true)
        dynamic.Text := "Updated text"
        dynamicStyle := DllCall("user32\GetWindowLongW", "Ptr", dynamic.Hwnd, "Int", -16, "UInt")
        if (dynamicStyle & 0x1F) != 1 || dynamic.Text != "Updated text"
            return WriteMacroCopyCheckFailure("dynamic style=" Format("0x{:08X}", dynamicStyle)
                ", compiled=" A_IsCompiled)
        return true
    }
    catch Error as err
        return WriteMacroCopyCheckFailure("stage=" stage ", error type=" Type(err) ", compiled=" A_IsCompiled)
    finally
        fixtureGui.Destroy()
}

; Real native text measurement; hidden fixture leaves no window or data behind.
CheckNativeMacroStatusSpacing()
{
    fixtureGui := Gui("-DPIScale")
    try
    {
        fixtureGui.NativePromptHeight := 200
        fixtureGui.NativePromptBackground := fixtureGui.Add("Text", "x2 y2 w196 h196")
        SetAccessibleTextFont(fixtureGui, "s11 Norm", LauncherThemeFont())
        status := fixtureGui.Add("Text", "x8 y10 w184 BackgroundTrans +Wrap", "Waiting")
        shortHeight := NativeMacroStatusHeight(status, "Waiting")
        status.Move(, , , shortHeight)
        body := fixtureGui.Add("Edit", "x8 y" (10 + shortHeight + 12) " w184 h26", "unsaved")
        body.GetPos(, &startY)
        panel := {Gui: fixtureGui, Status: status, Body: [body]}
        longStatus := "Waiting for the assigned character session to recover after the server restarts."
        longHeight := NativeMacroStatusHeight(status, longStatus)
        if longHeight <= shortHeight
            return false
        UpdateNativeMacroPanelStatus(panel, longStatus)
        body.GetPos(, &expandedY)
        if expandedY != startY + longHeight - shortHeight || body.Value != "unsaved"
            || fixtureGui.NativePromptHeight != 200 + longHeight - shortHeight
            return false
        UpdateNativeMacroPanelStatus(panel, "Waiting")
        body.GetPos(, &restoredY)
        status.GetPos(, , , &restoredHeight)
        fixtureGui.NativePromptBackground.GetPos(, , , &backgroundHeight)
        if restoredY != startY || restoredHeight != shortHeight || backgroundHeight != 196
            || fixtureGui.NativePromptHeight != 200 || body.Value != "unsaved"
            return false
        feedback := fixtureGui.Add("Text", "x8 y100 w184 BackgroundTrans +Wrap", "")
        feedbackHeight := NativeMacroStatusHeight(feedback, "")
        feedback.Move(, , , feedbackHeight)
        actionButton := fixtureGui.Add("Button", "x8 y" (100 + feedbackHeight + 10) " w184 h26", "Save")
        actionButton.GetPos(, &actionY)
        panel.Feedback := feedback, panel.Actions := [actionButton]
        UpdateNativeMacroPanelFeedback(panel, longStatus)
        actionButton.GetPos(, &expandedActionY)
        if expandedActionY <= actionY || body.Value != "unsaved"
            return false
        UpdateNativeMacroPanelFeedback(panel, "")
        actionButton.GetPos(, &restoredActionY)
        feedback.GetPos(, , , &restoredFeedbackHeight)
        if restoredActionY != actionY || restoredFeedbackHeight != feedbackHeight
            || fixtureGui.NativePromptHeight != 200 || body.Value != "unsaved"
            return false
        fixtureGui.NativeMacroMinHeight := 210
        UpdateNativeMacroPanelStatus(panel, longStatus)
        if fixtureGui.NativePromptHeight != Max(210, 200 + longHeight - shortHeight)
            return false
        UpdateNativeMacroPanelStatus(panel, "Waiting")
        fixtureGui.NativePromptBackground.GetPos(, , , &backgroundHeight)
        return fixtureGui.NativePromptHeight = 210 && fixtureGui.NativeMacroContentHeight = 200
            && backgroundHeight = 206
    }
    catch
        return false
    finally
        fixtureGui.Destroy()
}

CheckNativeFieldFreeContainer()
{
    folder := A_Temp "\tes3np-container-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        manifest := folder "\macro.ini", path := folder "\panel.ini", bodyPath := folder "\body.ini"
        IniWrite("1", manifest, "Macro", "PanelProtocol")
        IniWrite("0", path, "Panel", "Fields")
        IniWrite("480", path, "Panel", "WindowWidth")
        IniWrite("420", path, "Panel", "WindowHeight")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("1", bodyPath, "Body", "Controls")
        IniWrite("text", bodyPath, "Control1", "Type")
        IniWrite("Hello, Fetcher.", bodyPath, "Control1", "Text")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("1", path, "Panel", "Buttons")
        IniWrite("left", path, "Panel", "ButtonLayout")
        IniWrite("100", path, "Panel", "ButtonWidth")
        IniWrite("40", path, "Panel", "ButtonHeight")
        IniWrite("close", path, "Button1", "Id")
        IniWrite("Close", path, "Button1", "Caption")
        IniWrite("close", path, "Button1", "Action")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Fields.Length || !spec.BodySpec.Custom
            || spec.WindowWidth != 480 || spec.MinHeight != 420 || spec.ButtonLayout != "left"
            || spec.ButtonWidth != 100 || spec.ButtonHeight != 40 || spec.Actions.Length != 1
            || spec.Actions[1].Action != "close"
            return false
        link := {Folder: folder, PanelSpec: spec, PanelSerial: 0, Serial: 1, State: "Stopped", Record: 0, IdleOnly: true}
        IniWrite("0", folder "\panel-view.ini", "Panel", "Ack")
        view := ReadNativeMacroPanelView(link)
        if !IsObject(view) || view.Values.Count || view.Grids.Count
            return false
        FileAppend("2|arm", folder "\request.txt", "UTF-8-RAW")
        RefreshMacroSessionRequest(link)
        if link.Serial != 2 || link.State != "Stopped" || IsObject(link.Record)
            return false
        for layout in ["left", "center", "right"]
        {
            plan := NativeMacroPanelActionPlan(1, 424, 80, 40, false, layout, 100)
            expected := layout = "left" ? 28 : layout = "center" ? 190 : 352
            if plan.Positions[1].X != expected || plan.Positions[1].Width != 100 || plan.Height != 40
                return false
        }
        plan := NativeMacroPanelActionPlan(0, 424, 80, 40)
        if plan.Positions.Length || plan.Height
            return false
        IniWrite("0", path, "Panel", "Buttons")
        IniWrite("0", bodyPath, "Body", "Controls")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Actions.Length || spec.BodySpec.Controls.Length
            return false
        IniWrite("159", path, "Panel", "WindowHeight")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("auto", path, "Panel", "WindowHeight")
        IniWrite("359", path, "Panel", "WindowWidth")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("680", path, "Panel", "WindowWidth")
        IniWrite("1", manifest, "Macro", "OverlayProtocol")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(manifest, "Macro", "OverlayProtocol")
        IniWrite("1", manifest, "Macro", "ExistingSessionProtocol")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(manifest, "Macro", "ExistingSessionProtocol")
        IniWrite("1", manifest, "Macro", "MaintenanceRestartProtocol")
        return !IsObject(ReadNativeMacroPanelSpec(folder))
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

CheckNativeMacroBody()
{
    folder := A_Temp "\tes3np-body-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        fields := [{Id: "value"}]
        spec := ReadNativeMacroBody(folder, fields)
        if !IsObject(spec) || spec.Custom
            return false
        path := folder "\body.ini"
        IniWrite("3", path, "Body", "Controls")
        IniWrite("text", path, "Control1", "Type")
        IniWrite("Before", path, "Control1", "Text")
        IniWrite("Center", path, "Control1", "Options")
        IniWrite("field", path, "Control2", "Type")
        IniWrite("value", path, "Control2", "Field")
        IniWrite("text", path, "Control3", "Type")
        IniWrite("status", path, "Control3", "Bind")
        spec := ReadNativeMacroBody(folder, fields)
        if !IsObject(spec) || !spec.Custom || spec.Controls.Length != 3
            || !spec.Controls[1].Centered || spec.Controls[2].Field.Id != "value"
            || spec.Controls[3].Binding != "status" || spec.Controls[3].Centered
            return false
        IniWrite("Invalid", path, "Control1", "Options")
        if IsObject(ReadNativeMacroBody(folder, fields))
            return false
        IniWrite("Center", path, "Control1", "Options")
        IniWrite("missing", path, "Control2", "Field")
        if IsObject(ReadNativeMacroBody(folder, fields))
            return false
        IniWrite("value", path, "Control2", "Field")
        IniWrite("4", path, "Body", "Controls")
        IniWrite("field", path, "Control4", "Type")
        IniWrite("value", path, "Control4", "Field")
        return !IsObject(ReadNativeMacroBody(folder, fields))
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

CheckMacroOpenFolderPath()
{
    root := A_Temp "\tes3np-folder-check-" NewLauncherFileId()
    folder := root "\package-fixture"
    try
    {
        DirCreate(folder)
        item := {Kind: "Macro", Folder: folder}
        if MacroOpenFolderPath(item, root) != ""
            return false
        FileAppend("fixture", folder "\.tes3np-package.ini", "UTF-8-RAW")
        if MacroOpenFolderPath(item, root) != folder
            || MacroOpenFolderPath(item, folder) != ""
            return false
        app := {Kind: "App", Target: folder "\missing.exe"}
        if MacroOpenFolderPath(app, root) != ""
            return false
        FileAppend("not executed", app.Target, "UTF-8-RAW")
        return MacroOpenFolderPath(app, root) = folder
    }
    catch
        return false
    finally
        try DirDelete(root, true)
}

CheckMacroSourceRefresh()
{
    folder := A_Temp "\tes3np-source-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        script := folder "\sample.ahk"
        FileAppend("old", script, "UTF-8-RAW")
        item := {Folder: folder, Entry: "sample.ahk", Kind: "Macro"}
        RefreshMacroSourceChange(item, true)
        if item.SourceChanged || !FileExist(folder "\.tes3np-source-state.txt")
            return false
        FileAppend("setting", folder "\settings.ini", "UTF-8-RAW")
        FileAppend("log", folder "\trace.log", "UTF-8-RAW")
        RefreshMacroSourceChange(item)
        if item.SourceChanged
            return false
        FileDelete(script)
        FileAppend("new", script, "UTF-8-RAW")
        RefreshMacroSourceChange(item)
        if !item.SourceChanged
            return false
        snapshot := MacroSourceSnapshot(folder)
        if !IsObject(snapshot) || !SaveMacroSourceSnapshot(folder, snapshot)
            return false
        RefreshMacroSourceChange(item)
        if item.SourceChanged
            return false
        FileAppend("extra", folder "\body.ini", "UTF-8-RAW")
        RefreshMacroSourceChange(item)
        if !item.SourceChanged
            return false
        FileDelete(folder "\body.ini")
        RefreshMacroSourceChange(item)
        if item.SourceChanged
            return false
        FileDelete(script)
        RefreshMacroSourceChange(item)
        return item.SourceChanged
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

NativeMacroListFixture()
{
    spec := {Title: "Order items", Names: ["First list", "Second list"]}
    source := "[ListEditor]" Chr(10) "Ack=7" Chr(10) "Choices=3" Chr(10)
        . "[Choices]" Chr(10) "Id1=one" Chr(10) "Caption1=One" Chr(10) "Expand1=" Chr(10)
        . "Id2=two" Chr(10) "Caption2=Two" Chr(10) "Expand2=" Chr(10)
        . "Id3=group" Chr(10) "Caption3=Group" Chr(10) "Expand3=two,one" Chr(10)
        . "[Lists]" Chr(10) "List1=one,group,two" Chr(10) "List2=-"
    return {Spec: spec, Source: source}
}

; Keep this fixture resource-free: compiled --check runs before extraction.
CheckNativeMacroListProtocol()
{
    fixture := NativeMacroListFixture()
    spec := fixture.Spec, source := fixture.Source
    view := ParseNativeMacroListSnapshot(source, spec, 7)
    if !IsObject(view) || view.Lists.Length != 2 || view.Lists[2].Length
        || IsObject(ParseNativeMacroListSnapshot(source, spec, 6))
        || IsObject(ParseNativeMacroListSnapshot(source Chr(10) "List2=one", spec, 7))
        || IsObject(ParseNativeMacroListSnapshot(StrReplace(source, "List2=-", "List2=unknown"), spec, 7))
        return false
    items := view.Lists[1]
    if !NativeMacroListMove(items, 1, 3) || NativeMacroListTokenText(items) != "group,two,one"
        || !NativeMacroListMove(items, 3, 1) || NativeMacroListTokenText(items) != "one,group,two"
        || NativeMacroListMove(items, 0, 2) || NativeMacroListMove(items, 1, 4)
        return false
    if !IsObject(view.ById["group"].Expansion) || NativeMacroListTokenText(view.ById["group"].Expansion) != "two,one"
        return false
    return true
}

CheckNativeMacroListWindow()
{
    fixture := NativeMacroListFixture()
    spec := fixture.Spec
    view := ParseNativeMacroListSnapshot(fixture.Source, spec, 7)
    if !IsObject(view)
        return false
    InitButtonPainter()
    fixtureGui := Gui("-DPIScale", "Native list editor fixture")
    editor := 0
    try
    {
        editor := AddNativeMacroListEditorContent(fixtureGui, {}, spec, view, 604)
        if !AttachNativeMacroListDrag(editor)
            return false
        ; Exercise the same action handlers as the actual popup without
        ; publishing commands or interacting with a live extension.
        editor.Rows.Choose(1)
        NativeMacroListUpdateActions(editor)
        NativeMacroListAction(editor, "down")
        if NativeMacroListTokenText(view.Lists[1]) != "group,one,two"
            return false
        editor.Rows.Choose(1)
        NativeMacroListUpdateActions(editor)
        NativeMacroListAction(editor, "expand")
        if NativeMacroListTokenText(view.Lists[1]) != "two,one,one,two"
            return false
        editor.Mode.Choose(2)
        NativeMacroListSwitch(editor)
        NativeMacroListAction(editor, "add")
        if NativeMacroListTokenText(view.Lists[2]) != "one"
            return false
        for control in fixtureGui
        {
            control.GetPos(&x, &y, &width, &height)
            if x < 0 || y < 0 || x + width > 660 || y + height > editor.Height
                return false
        }
        return true
    }
    finally
    {
        if IsObject(editor)
        {
            editor.Closed := true
            DetachNativeMacroListDrag(editor)
        }
        DestroyScaledMenu(fixtureGui)
    }
}

CheckNativeMacroCustomActions()
{
    folder := A_Temp "\tes3np-actions-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        IniWrite("1", folder "\macro.ini", "Macro", "PanelProtocol")
        path := folder "\panel.ini"
        IniWrite("1", path, "Panel", "Fields")
        IniWrite("value", path, "Field1", "Id")
        IniWrite("Value", path, "Field1", "Label")
        IniWrite("800", path, "Panel", "WindowWidth")
        IniWrite("Palette tools", path, "Panel", "WindowTitle")
        IniWrite("Choose a color", path, "Panel", "WindowHeading")
        IniWrite("4", path, "Panel", "Buttons")
        for index, entry in [{Id: "preview", Caption: "Preview", Action: "command"},
            {Id: "apply", Caption: "Apply", Action: "save"}, {Id: "clear", Caption: "Clear", Action: "command"},
            {Id: "done", Caption: "Done", Action: "close"}]
        {
            section := "Button" index
            IniWrite(entry.Id, path, section, "Id")
            IniWrite(entry.Caption, path, section, "Caption")
            IniWrite(entry.Action, path, section, "Action")
        }
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.LegacyActions || spec.WindowWidth != 800
            || spec.WindowTitle != "Palette tools" || spec.WindowHeading != "Choose a color"
            || spec.Actions.Length != 4 || spec.Actions[1].Id != "preview" || spec.Actions[4].Action != "close"
            return false
        for width in [544, 624, 744, 844]
            for count in [1, 2, 3, 4, 5, 6]
                for minWidth in [80, 240, 450]
                {
                    plan := NativeMacroPanelActionPlan(count, width, minWidth, 44)
                    if plan.Positions.Length != count
                        return false
                    for index, position in plan.Positions
                    {
                        if position.X < 28 || position.X + position.Width > 28 + width
                            || position.Y < 0 || position.Y + position.Height > plan.Height
                            || position.Width < Min(width, minWidth)
                            return false
                        for otherIndex, other in plan.Positions
                            if otherIndex < index && position.X < other.X + other.Width
                                && position.X + position.Width > other.X && position.Y < other.Y + other.Height
                                && position.Y + position.Height > other.Y
                                return false
                    }
                }
        legacy := NativeMacroPanelActionPlan(2, 624, 80, 44, true)
        if legacy.Positions[1].X != 28 || legacy.Positions[2].X != 456 || legacy.Height != 44
            return false
        IniWrite("599", path, "Panel", "WindowWidth")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("800", path, "Panel", "WindowWidth")
        IniWrite("preview", path, "Button2", "Id")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("apply", path, "Button2", "Id")
        IniWrite("launch", path, "Button2", "Action")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("save", path, "Button2", "Action")
        IniWrite("Old action", path, "Panel", "ExtraAction")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(path, "Panel", "ExtraAction")
        IniWrite("7", path, "Panel", "Buttons")
        return !IsObject(ReadNativeMacroPanelSpec(folder))
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

CheckNativeMacroEventGrid()
{
    folder := A_Temp "\tes3np-grid-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        IniWrite("1", folder "\macro.ini", "Macro", "PanelProtocol")
        specPath := folder "\panel.ini"
        IniWrite("1", specPath, "Panel", "Fields")
        IniWrite("colors", specPath, "Field1", "Id")
        IniWrite("Palette", specPath, "Field1", "Label")
        IniWrite("event-grid", specPath, "Field1", "Type")
        IniWrite("3", specPath, "Field1", "Slots")
        IniWrite("3", specPath, "Field1", "Columns")
        IniWrite("Select a color", specPath, "Field1", "HeadingSample")
        IniWrite("Confirm selection", specPath, "Field1", "FooterSample")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Fields[1].Slots != 3 || spec.Fields[1].Columns != 3
            return false
        grid := NativeMacroEventGridPlan(3, 3, 48, 44)
        if grid.Columns != 3 || grid.Size < 48 || grid.Height != grid.Size
            return false
        grid := NativeMacroEventGridPlan(10, 5, 48, 44)
        if grid.Columns != 5 || grid.Size < 48 || grid.Height != 2 * grid.Size + 6
            return false
        path := folder "\panel-view.ini"
        IniWrite("0", path, "Panel", "Ack")
        IniWrite("Ready", path, "Panel", "Status")
        IniWrite("", path, "Panel", "Message")
        IniWrite("", path, "Values", "colors")
        IniWrite("Choose a color", path, "Grid.colors", "Heading")
        IniWrite("Choose a swatch.", path, "Grid.colors", "Help")
        IniWrite("", path, "Grid.colors", "Detail")
        for id in ["slot1", "slot2", "slot3", "left", "right", "footer1", "footer2"]
        {
            section := "Grid.colors." id
            IniWrite(id = "slot1" ? "Blue" : "Other", path, section, "Caption")
            IniWrite(id = "slot1" ? "A" : "", path, section, "Detail")
            IniWrite(id = "slot1" ? "1" : "0", path, section, "Selected")
            IniWrite("1", path, section, "Enabled")
            IniWrite(id = "footer2" ? "0" : "1", path, section, "Visible")
        }
        link := {Folder: folder, PanelSpec: spec, PanelSerial: 1}
        view := ReadNativeMacroPanelView(link)
        if !IsObject(view) || view.Grids["colors"].Heading != "Choose a color"
            || !view.Grids["colors"].Buttons["slot1"].Selected
            || view.Grids["colors"].Buttons["slot1"].Caption != "Blue"
            || view.Grids["colors"].Buttons["footer2"].Visible
            return false
        if !CheckNativeMacroPanelSnapshotPublication(link, path)
            return false
        IniWrite("2", path, "Grid.colors.slot1", "Enabled")
        if IsObject(ReadNativeMacroPanelView(link))
            return false
        IniWrite("1", path, "Grid.colors.slot1", "Enabled")
        IniDelete(path, "Grid.colors.slot2", "Caption")
        if IsObject(ReadNativeMacroPanelView(link))
            return false
        IniWrite("21", specPath, "Field1", "Slots")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("2", specPath, "Field1", "Slots")
        return !IsObject(ReadNativeMacroPanelSpec(folder))
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

CheckNativeMacroPanelSnapshotPublication(link, path)
{
    ; Capture generation A, publish B atomically, and parse A only afterwards.
    original := FileRead(path)
    captured := ReadNativeMacroPanelSnapshot(path)
    if !IsObject(captured)
        return false
    next := path ".next"
    FileCopy(path, next)
    IniWrite("1", next, "Panel", "Ack")
    IniWrite("New", next, "Panel", "Status")
    IniWrite("Next", next, "Values", "colors")
    IniWrite("New heading", next, "Grid.colors", "Heading")
    IniWrite("Red", next, "Grid.colors.slot1", "Caption")
    IniWrite("0", next, "Grid.colors.slot1", "Selected")
    IniWrite("0", next, "Grid.colors.slot1", "Enabled")
    IniWrite("1", next, "Grid.colors.slot2", "Selected")
    FileMove(next, path, 1)
    old := ParseNativeMacroPanelSnapshot(captured, link)
    fresh := ReadNativeMacroPanelView(link)
    if !IsObject(old) || !IsObject(fresh) || old.Ack != 0 || fresh.Ack != 1
        || old.Status != "Ready" || fresh.Status != "New"
        || old.Values["colors"] != "" || fresh.Values["colors"] != "Next"
        || old.Grids["colors"].Heading != "Choose a color" || fresh.Grids["colors"].Heading != "New heading"
        || old.Grids["colors"].Buttons["slot1"].Caption != "Blue" || fresh.Grids["colors"].Buttons["slot1"].Caption != "Red"
        || !old.Grids["colors"].Buttons["slot1"].Selected || fresh.Grids["colors"].Buttons["slot1"].Selected
        || !old.Grids["colors"].Buttons["slot1"].Enabled || fresh.Grids["colors"].Buttons["slot1"].Enabled
        || old.Grids["colors"].Buttons["slot2"].Selected || !fresh.Grids["colors"].Buttons["slot2"].Selected
        return false

    ; Reject ambiguous sections/keys, malformed lines and over-limit files.
    for suffix in ["`n[panel]`nAck=1`n", "`n[Extra]`nKey=a`nkey=b`n", "`ninvalid`n"]
    {
        FileAppend(original suffix, next, "UTF-16")
        FileMove(next, path, 1)
        if IsObject(ReadNativeMacroPanelView(link))
            return false
    }
    ; Confirm legacy ANSI, Unicode SDK output and quoted/empty values.
    quoted := "[pAnEl]`r`nACK=0`r`nStatus=" Chr(34) " space = ok " Chr(34)
        . "`r`nMessage=''`r`n[Values]`r`ncolors=`r`n"
    parsed := ParseNativeMacroPanelIni(quoted)
    if !IsObject(parsed) || NativeMacroPanelSnapshotValue(parsed, "Panel", "status", "") != " space = ok "
        || NativeMacroPanelSnapshotValue(parsed, "Panel", "Message", Chr(1)) != ""
        || NativeMacroPanelSnapshotValue(parsed, "Values", "colors", Chr(1)) != ""
        return false
    for encoding in ["CP0", "UTF-8", "UTF-16"]
    {
        FileAppend(quoted, next, encoding)
        FileMove(next, path, 1)
        parsed := ReadNativeMacroPanelSnapshot(path)
        if !IsObject(parsed) || NativeMacroPanelSnapshotValue(parsed, "Panel", "status", "") != " space = ok "
            return false
    }
    for encoding in ["UTF-8", "UTF-16"]
    {
        FileAppend("[Panel]`nStatus=" Chr(0x03A9) "`n", next, encoding)
        FileMove(next, path, 1)
        parsed := ReadNativeMacroPanelSnapshot(path)
        if !IsObject(parsed) || NativeMacroPanelSnapshotValue(parsed, "Panel", "Status", "") != Chr(0x03A9)
            return false
    }
    padding := ""
    Loop 8192 - StrLen(quoted) - 1
        padding .= "x"
    FileAppend(quoted ";" padding, next, "CP0")
    FileMove(next, path, 1)
    if FileGetSize(path) != 8192 || !IsObject(ReadNativeMacroPanelSnapshot(path))
        return false
    FileAppend("x", path, "CP0")
    if IsObject(ReadNativeMacroPanelSnapshot(path))
        return false
    ; A NUL must not hide trailing or duplicate content at decoding time.
    for encoding in ["CP0", "UTF-16"]
    {
        FileAppend(quoted, next, encoding)
        raw := FileOpen(next, "a", "CP0")
        try raw.RawWrite(Buffer(encoding = "UTF-16" ? 2 : 1, 0))
        finally raw.Close()
        FileMove(next, path, 1)
        if IsObject(ReadNativeMacroPanelSnapshot(path))
            return false
    }
    ; Restore fixture A for existing missing-field and invalid-flag cases.
    FileAppend(original, next, "UTF-16")
    FileMove(next, path, 1)
    return IsObject(ReadNativeMacroPanelView(link))
}

CheckNativeMacroRowActionProtocol()
{
    folder := A_Temp "\tes3np-row-action-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        path := folder "\spec.ini"
        for name, value in Map("Slots", "3", "Columns", "1", "Style", "rows",
            "RowActions", "3", "RowActionSample", "Remove")
            IniWrite(value, path, "Field", name)
        field := {Id: "items"}
        if !ReadNativeMacroGridSpec(path, "Field", field) || field.RowActions != 3
            return false
        viewPath := folder "\view.ini", root := "Grid.items"
        for name in ["Heading", "Help", "Detail"]
            IniWrite("", viewPath, root, name)
        for id in ["slot1", "slot2", "slot3", "left", "right", "footer1", "footer2", "action1", "action2", "action3"]
        {
            section := root "." id
            for name, value in Map("Caption", "Example", "Detail", "", "Selected", id = "slot2" ? 1 : 0,
                "Enabled", 1, "Visible", 1)
                IniWrite(value, viewPath, section, name)
        }
        view := ParseNativeMacroGridView(ReadNativeMacroPanelSnapshot(viewPath), field)
        if !IsObject(view) || view.ActionRow != 2 || view.PageCaption != ""
            return false
        IniWrite("below", path, "Field", "Pagination")
        if ReadNativeMacroGridSpec(path, "Field", field)
            return false
        IniWrite("Page 1 / 20", path, "Field", "PageSample")
        if !ReadNativeMacroGridSpec(path, "Field", field) || !field.PaginationBelow
            return false
        if IsObject(ParseNativeMacroGridView(ReadNativeMacroPanelSnapshot(viewPath), field))
            return false
        IniWrite("Page 2 / 3", viewPath, root, "PageCaption")
        view := ParseNativeMacroGridView(ReadNativeMacroPanelSnapshot(viewPath), field)
        if !IsObject(view) || view.PageCaption != "Page 2 / 3" || view.ActionRow != 2
            return false
        IniWrite("invalid", path, "Field", "Pagination")
        if ReadNativeMacroGridSpec(path, "Field", field)
            return false
        IniWrite("below", path, "Field", "Pagination")
        if !ReadNativeMacroGridSpec(path, "Field", field)
            return false
        IniWrite("25", path, "Field", "DetailGap")
        if ReadNativeMacroGridSpec(path, "Field", field)
            return false
        IniWrite("12", path, "Field", "DetailGap")
        if !ReadNativeMacroGridSpec(path, "Field", field) || field.DetailGap != 12
            return false
        IniWrite(1, viewPath, root ".slot1", "Selected")
        if IsObject(ParseNativeMacroGridView(ReadNativeMacroPanelSnapshot(viewPath), field))
            return false
        IniWrite(0, viewPath, root ".slot1", "Selected")
        IniWrite(0, viewPath, root ".slot2", "Visible")
        if IsObject(ParseNativeMacroGridView(ReadNativeMacroPanelSnapshot(viewPath), field))
            return false
        Loop 3
            IniWrite(0, viewPath, root ".action" A_Index, "Visible")
        view := ParseNativeMacroGridView(ReadNativeMacroPanelSnapshot(viewPath), field)
        if !IsObject(view) || view.ActionRow != 0
            return false
        IniDelete(viewPath, root ".action3", "Caption")
        if IsObject(ParseNativeMacroGridView(ReadNativeMacroPanelSnapshot(viewPath), field))
            return false
        IniWrite("4", path, "Field", "RowActions")
        if ReadNativeMacroGridSpec(path, "Field", field)
            return false
        IniWrite("3", path, "Field", "RowActions")
        IniWrite("square", path, "Field", "Style")
        return !ReadNativeMacroGridSpec(path, "Field", field)
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

CheckNativeMacroRowActionLayout()
{
    global AccessibilityTextSize
    oldMode := AccessibilityTextSize
    fixtureGui := 0
    try
    {
        for size in [[340, 320], [680, 640], [1020, 960]]
        {
            normal := NativeLoadingCardScale(size[1], size[2])
            enlarged := NativeLoadingCardScale(size[1], size[2], true)
            if normal != size[1] / 960 || enlarged <= normal || enlarged * 320 > size[1] || enlarged * 68 > size[2]
                return false
        }
        for variant in [["Normal", false], ["Large", false], ["Extra Large", false],
            ["Normal", true], ["Large", true], ["Extra Large", true]]
        {
            AccessibilityTextSize := variant[1], centerSingle := variant[2]
            fixtureGui := Gui("-DPIScale")
            field := {Id: "items", Label: "Items", RowStyle: true, Slots: 3, Columns: 1, FooterCenterSingle: centerSingle,
                RowActions: 3, RowActionSample: "Remove", HeadingSample: "Items",
                HelpSample: "Choose a row.", DetailSample: centerSingle ? "Selected: Example" : "",
                DetailGap: centerSingle ? 12 : 0, SlotSample: "Example",
                SideSample: "<", FooterSample: "Create", PaginationBelow: true, PageSample: "Page 1 / 20"}
            y := 20
            picker := AddNativeMacroEventGrid(fixtureGui, field, &y)
            for scale in [1.0, 0.7, 0.5]
            {
                ScaleOwnedMenuContent(fixtureGui, scale)
                picker.Buttons["footer1"].GetPos(, &fixedFooterY)
                for selectedRow in [0, 1, 2, 3, 0]
                {
                    states := Map()
                    for id, button in picker.Buttons
                    {
                        action := SubStr(id, 1, 6) = "action"
                        states[id] := {Caption: action ? "Remove" : "Example", Detail: "",
                            Selected: id = "slot" selectedRow, Enabled: true,
                            Visible: (!action || selectedRow != 0) && (!centerSingle || id != "footer2")}
                    }
                    picker.State := {Heading: "Items", Help: "Choose a row.", Detail: centerSingle ? "Selected: Example" : "",
                        Buttons: states, ActionRow: selectedRow, PageCaption: "Page 2 / 3"}
                    RefreshNativeMacroEventGrid(picker, true)
                    picker.PageLabel.GetPos(&px, &py, &pw, &ph)
                    picker.Buttons["left"].GetPos(&lx, &ly, &lw, &lh)
                    picker.Buttons["right"].GetPos(&rx, &ry, &rw, &rh)
                    picker.Buttons["slot3"].GetPos(, &lastY, , &lastH)
                    picker.Buttons["footer1"].GetPos(, &footerY)
                    if picker.PageLabel.Text != "Page 2 / 3" || lx + lw > px || px + pw > rx
                        || Min(ly, ry, py) <= lastY + lastH
                        || Max(ly + lh, ry + rh, py + ph) >= footerY
                        || ph < MeasureAccessibleWrappedText(picker.PageLabel, picker.PageLabel.Text, Max(1, pw - 4))
                        return false
                    bottom := lastY + lastH
                    if selectedRow = 3
                    {
                        picker.Buttons["action1"].GetPos(, &actionY, , &actionH)
                        bottom := Max(bottom, actionY + actionH)
                    }
                    reserve := selectedRow ? 0 : Max(0, picker.RowActions.Height + picker.RowActions.Gap - 28)
                    expectedGap := Max(1, Round((12 + reserve) * scale))
                    if Abs(Min(ly, ry, py) - bottom - expectedGap) > 2 || footerY != fixedFooterY
                        return false
                    first := picker.Buttons["slot1"]
                    first.GetPos(&fx, &fy, &fw, &fh)
                    if centerSingle
                    {
                        picker.Buttons["footer1"].GetPos(&footerX, , &footerW)
                        if Abs(2 * footerX + footerW - (2 * fx + fw)) > 3 || picker.Buttons["footer2"].Visible
                            return false
                        picker.Help.GetPos(, &helpY, , &helpH)
                        picker.DetailLabel.GetPos(, &detailY, , &detailH)
                        if picker.Help.Text != "Choose a row." || picker.DetailLabel.Text != "Selected: Example"
                            || Abs(detailY - helpY - helpH - Round(12 * scale)) > 2 || detailY + detailH >= fy
                            return false
                    }
                    previousRight := fx
                    Loop 3
                    {
                        control := picker.Buttons["action" A_Index]
                        if control.Visible != (selectedRow != 0)
                            return false
                        if !selectedRow
                            continue
                        control.GetPos(&ax, &ay, &aw, &ah)
                        picker.Buttons["slot" selectedRow].GetPos(, &ry, , &rh)
                        if ay <= ry + rh || ax < previousRight || ax + aw > fx + fw + 1
                            || ah < MeasureAccessibleWrappedText(control, control.Text, Max(1, aw - 4))
                            return false
                        previousRight := ax + aw
                        if selectedRow < field.Slots
                        {
                            picker.Buttons["slot" (selectedRow + 1)].GetPos(, &ny)
                            if ay + ah > ny
                                return false
                        }
                    }
                    if selectedRow
                    {
                        RefreshNativeMacroEventGrid(picker, false)
                        if picker.Buttons["action1"].Enabled || !picker.Buttons["action1"].Visible
                            return false
                    }
                }
            }
            DestroyScaledMenu(fixtureGui)
            fixtureGui := 0
        }
        return true
    }
    catch
        return false
    finally
    {
        AccessibilityTextSize := oldMode
        if IsObject(fixtureGui)
            try DestroyScaledMenu(fixtureGui)
    }
}

; Verify the shared extension edit font, size, and measured geometry rather
; than assuming the native label font is also suitable for input values.
CheckNativeMacroInputReadability()
{
    global AccessibilityTextSize
    oldMode := AccessibilityTextSize
    fixtureGui := 0
    try
    {
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            fixtureGui := Gui("-DPIScale")
            SetAccessibleTextFont(fixtureGui, "s10 Norm", LauncherThemeFont())
            reference := fixtureGui.Add("Edit", "x10 y10 w312 h50", "3000")
            edit := AddNativeMacroPanelEdit(fixtureGui, 70, 34)
            edit.Value := "3000"
            readOnly := AddNativeMacroPanelEdit(fixtureGui, 150, 34, true)
            readOnly.Value := "A, B"
            edits := Map(), pickers := Map()
            nextY := AddNativeMacroBodyField(fixtureGui, {Id: "minutes", Label: "Fishing reboot", Kind: "text", Suffix: "min / 0 = Off"}, 230, 624, edits, pickers)
            timed := edits["minutes"], suffix := timed.NativeMacroSuffixControl
            timed.Value := "1440"
            if nextY <= 230
                return false
            narrow := AddNativeMacroPanelEdit(fixtureGui, nextY, 34, false, 120)
            narrow.Value := "0"
            narrowHeight := AddNativeMacroFieldSuffix(fixtureGui, narrow, "min / 0 = Off")
            narrowSuffix := narrow.NativeMacroSuffixControl
            narrow.GetPos(, &ny, , &nh)
            narrowSuffix.GetPos(, &nsy, , &nsh)
            if nsy != ny + nh || narrowHeight != nh + nsh || narrow.Value != "0"
                return false
            for scale in [1.0, 0.7, 0.5]
            {
                ScaleOwnedMenuContent(fixtureGui, scale)
                oldExtent := MeasureAccessibleSingleLineText(reference, "3000")
                newExtent := MeasureAccessibleSingleLineText(edit, "3000")
                glyph := MeasureAccessibleSingleLineText(edit, "Ag")
                edit.GetPos(, , , &height)
                readOnly.GetPos(, , , &readHeight)
                readGlyph := MeasureAccessibleSingleLineText(readOnly, "Ag")
                if newExtent.Height <= oldExtent.Height || newExtent.Width <= oldExtent.Width
                    || height < glyph.Height + 2 || readHeight < readGlyph.Height + 2
                    || edit.Value != "3000" || readOnly.Value != "A, B"
                    return false
                timed.GetPos(&tx, &ty, &tw, &th)
                suffix.GetPos(&sx, &sy, &sw, &sh)
                if timed.Value != "1440" || suffix.Text != "min / 0 = Off"
                    || tw < MeasureAccessibleSingleLineText(timed, "1440").Width + 2
                    || sh < MeasureAccessibleWrappedText(suffix, suffix.Text, Max(1, sw - 4))
                    || (sx < tx + tw - 1 && sy < ty + th - 1)
                    || sx + sw > Round(652 * scale) + 3 || sy + sh > Round(nextY * scale) + 3
                    return false
            }
            DestroyScaledMenu(fixtureGui)
            fixtureGui := 0
        }
        return true
    }
    catch
        return false
    finally
    {
        AccessibilityTextSize := oldMode
        if IsObject(fixtureGui)
            try DestroyScaledMenu(fixtureGui)
    }
}


CheckNativeMacroExistingChoices()
{
    folder := A_Temp "\tes3np-existing-choice-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        manifest := folder "\macro.ini"
        path := folder "\panel.ini"
        spec := ReadNativeMacroExistingSpec(folder)
        if !IsObject(spec) || spec.Enabled
            return false
        IniWrite("1", manifest, "Macro", "PanelProtocol")
        IniWrite("1", manifest, "Macro", "ExistingSessionProtocol")
        IniWrite("Select an existing session action.", path, "ExistingSession", "Heading")
        IniWrite("2", path, "ExistingSession", "Choices")
        IniWrite("begin", path, "ExistingChoice1", "Id")
        IniWrite("Begin", path, "ExistingChoice1", "Caption")
        IniWrite("Use this session.", path, "ExistingChoice1", "Description")
        IniWrite("attach", path, "ExistingChoice1", "Action")
        IniWrite("defer", path, "ExistingChoice2", "Id")
        IniWrite("Defer", path, "ExistingChoice2", "Caption")
        IniWrite("idle", path, "ExistingChoice2", "Action")
        spec := ReadNativeMacroExistingSpec(folder)
        if !IsObject(spec) || !spec.Enabled || spec.Choices.Length != 2
            || spec.Choices[1].Id != "begin" || spec.Choices[2].Action != "idle"
            return false
        IniWrite("begin", path, "ExistingChoice2", "Id")
        if IsObject(ReadNativeMacroExistingSpec(folder))
            return false
        IniWrite("defer", path, "ExistingChoice2", "Id")
        IniWrite("launch", path, "ExistingChoice2", "Action")
        if IsObject(ReadNativeMacroExistingSpec(folder))
            return false
        IniWrite("idle", path, "ExistingChoice2", "Action")
        IniWrite("idle", path, "ExistingChoice1", "Action")
        if IsObject(ReadNativeMacroExistingSpec(folder))
            return false
        profile := NewCharacterProfile()
        record := NewTrackedGameSession(profile)
        record.State := "Ready", record.Handle := 100, record.PID := 200, record.HWND := 300, record.Birth := 400
        claim := {Record: record, Handle: 100, PID: 200, HWND: 300, Birth: 400}
        if !MacroExistingClaimMatches(record, claim) || record.AllowRecovery || IsObject(record.Profile)
            return false
        record.Birth := 401
        if MacroExistingClaimMatches(record, claim)
            return false
        record.Birth := 400, record.Link := {}
        if MacroExistingClaimMatches(record, claim)
            return false
        record.Link := 0, record.State := "Recovering"
        if MacroExistingClaimMatches(record, claim)
            return false
        record.State := "Ready", record.HWND := 301
        if MacroExistingClaimMatches(record, claim)
            return false
        return MacroSessionPayload({Record: 0, State: "Stopped", Serial: 1}) = "1|1|Stopped|0|0|0"
            && CheckDirectMacroSessionLifecycle()
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}


CheckDirectMacroSessionLifecycle()
{
    profile := NewCharacterProfile()
    profile.Name := "Example"
    for terminal in ["Ended", "Failed"]
    {
        record := NewTrackedGameSession(profile)
        link := {ContinuousAttach: true, IdleOnly: false, FollowCharacter: "Example",
            Serial: 7, State: "Ready", Record: record}
        record.Link := link
        SetTrackedGameState(record, "Recovering")
        if RearmDirectMacroSession(link) || link.Record != record
            return false
        SetTrackedGameState(record, terminal)
        if !RearmDirectMacroSession(link) || IsObject(record.Link) || IsObject(link.Record)
            || link.State != "Waiting" || link.Serial != 7 || record.State != terminal
            || MacroSessionPayload(link) != "1|7|Waiting|0|0|0"
            || !MacroWaitingForCharacter(link, "Example") || MacroWaitingForCharacter(link, "Other")
            || MacroWaitingForCharacter(link, "")
            return false
        link.State := "Stopped"
        if RearmDirectMacroSession(link) || MacroWaitingForCharacter(link, "Example")
            return false
    }
    record := NewTrackedGameSession(profile)
    link := {ContinuousAttach: false, IdleOnly: false, FollowCharacter: "", State: "Ended", Record: record}
    record.Link := link
    record.State := "Ended"
    if RearmDirectMacroSession(link) || link.Record != record
        return false
    link.ContinuousAttach := true, link.IdleOnly := true
    if RearmDirectMacroSession(link) || link.Record != record
        return false
    link.IdleOnly := false, link.Record := 0, link.State := "Waiting"
    return MacroWaitingForCharacter(link, "Example") && MacroWaitingForCharacter(link, "Other")
        && !MacroWaitingForCharacter(link, "")
}


CheckNativeMacroOverlayProtocol()
{
    folder := A_Temp "\tes3np-overlay-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        path := folder "\panel.ini"
        IniWrite("3", path, "Overlay", "Controls")
        IniWrite("460", path, "Overlay", "Width")
        IniWrite("text", path, "OverlayControl1", "Type")
        IniWrite("character_name", path, "OverlayControl1", "Bind")
        IniWrite("portrait", path, "OverlayControl2", "Type")
        IniWrite("72", path, "OverlayControl2", "Size")
        IniWrite("text", path, "OverlayControl3", "Type")
        IniWrite("progress", path, "OverlayControl3", "Bind")
        spec := ReadNativeMacroOverlaySpec(path)
        if !IsObject(spec) || spec.Blocks.Length != 3 || spec.Binds.Count != 1 || !spec.Binds.Has("progress")
            || spec.Binds.Has("character_name") || spec.Blocks[2].Size != 72
            return false
        profile := NewCharacterProfile()
        profile.Name := "Example"
        profile.Species := "Nord"
        profile.PortraitFile := "..\outside.png"
        record := NewTrackedGameSession(profile)
        record.Birth := 400
        if record.CharacterSpecies != "Nord" || record.CharacterPortrait != "" || IsObject(record.Profile)
            return false
        link := {Folder: folder, Serial: 1}
        viewPath := folder "\overlay-view.ini"
        IniWrite("1", viewPath, "Overlay", "Serial")
        IniWrite("400", viewPath, "Overlay", "Birth")
        IniWrite("Working", viewPath, "Text", "progress")
        IniWrite("active", viewPath, "Tone", "progress")
        view := ReadNativeMacroOverlayView(link, spec, record)
        if !IsObject(view) || view["progress"].Copy != "Working" || view["progress"].Color != "E6BD61"
            || ResolveNativeMacroOverlayCell(spec.Blocks[1].Cells[1], view, record, "body").Copy != "Example"
            return false
        malformed := "[Overlay]" Chr(10) "Serial=1" Chr(10) "Birth=400" Chr(10)
            . "[Text]" Chr(10) "progress=Working" Chr(10) "progress=Duplicate" Chr(10) "[Tone]" Chr(10) "progress=active"
        if IsObject(ParseNativeMacroOverlaySnapshot(malformed, spec, 1, 400))
            return false
        IniWrite("401", viewPath, "Overlay", "Birth")
        if IsObject(ReadNativeMacroOverlayView(link, spec, record))
            return false
        IniWrite("400", viewPath, "Overlay", "Birth")
        IniWrite("arbitrary", viewPath, "Tone", "progress")
        if IsObject(ReadNativeMacroOverlayView(link, spec, record))
            return false
        IniWrite("character_name", path, "OverlayControl3", "Bind")
        if IsObject(ReadNativeMacroOverlaySpec(path))
            return false
        IniWrite("progress", path, "OverlayControl3", "Bind")
        IniWrite("129", path, "OverlayControl2", "Size")
        if IsObject(ReadNativeMacroOverlaySpec(path))
            return false
        IniWrite("72", path, "OverlayControl2", "Size")
        IniWrite("keypair", path, "OverlayControl3", "Type")
        IniWrite("Run", path, "OverlayControl3", "Text")
        IniWrite("restart", path, "OverlayControl3", "SecondBind")
        IniWrite("Reset", path, "OverlayControl3", "SecondText")
        keySpec := ReadNativeMacroOverlaySpec(path)
        if !IsObject(keySpec) || keySpec.Blocks[3].Cells.Length != 2 || keySpec.Binds.Count != 2 || keySpec.InitialMode
            return false
        IniWrite("1", path, "Overlay", "InitialView")
        IniWrite("Ready", path, "OverlayControl3", "Initial")
        IniWrite("Waiting", path, "OverlayControl3", "Waiting")
        IniWrite("active", path, "OverlayControl3", "InitialTone")
        IniWrite("F9", path, "OverlayControl3", "SecondInitial")
        initialSpec := ReadNativeMacroOverlaySpec(path)
        if !IsObject(initialSpec) || !initialSpec.InitialMode || initialSpec.Initial.Count != 2
            || initialSpec.Initial["progress"].Copy != "Ready" || initialSpec.Waiting["progress"].Copy != "Waiting"
            || initialSpec.Initial["progress"].Color != "E6BD61" || initialSpec.Initial["restart"].Copy != "F9"
            return false
        IniWrite("invalid", path, "OverlayControl3", "InitialTone")
        if IsObject(ReadNativeMacroOverlaySpec(path))
            return false
        IniWrite("muted", path, "OverlayControl3", "InitialTone")
        IniWrite("1", folder "\macro.ini", "Macro", "PanelProtocol")
        IniWrite("1", folder "\macro.ini", "Macro", "ExistingSessionProtocol")
        IniWrite("direct", path, "ExistingSession", "Mode")
        IniWrite("Choose a session", path, "ExistingSession", "Heading")
        IniWrite("1", path, "ExistingSession", "Choices")
        IniWrite("begin", path, "ExistingChoice1", "Id")
        IniWrite("Begin", path, "ExistingChoice1", "Caption")
        IniWrite("attach", path, "ExistingChoice1", "Action")
        existing := ReadNativeMacroExistingSpec(folder)
        if !IsObject(existing) || existing.Mode != "direct" || existing.Choices.Length != 1
            return false
        IniWrite("idle", path, "ExistingChoice1", "Action")
        return !IsObject(ReadNativeMacroExistingSpec(folder))
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}


CheckActiveRunRecoveryProtocol()
{
    if !MacroActiveRunLeaseValid("1|active|100", 100)
        || !MacroActiveRunLeaseValid("1|active|100", 5100)
        || MacroActiveRunLeaseValid("1|active|100", 5101)
        || MacroActiveRunLeaseValid("1|active|100", 99)
        || MacroActiveRunLeaseValid("1|paused|100", 100)
        || MacroActiveRunLeaseValid("1|active|0", 100)
        || MacroActiveRunLeaseValid("1|active|100|extra", 100)
        || MacroActiveRunLeaseValid("", 100)
        return false
    record := NewTrackedGameSession(NewCharacterProfile())
    record.State := "Ready"
    if !GameObserverRecoveryAllowed(record) || GameObserverExitEligible(record, 0)
        return false
    link := {ActiveRunRecovery: true, ContinuousAttach: true, IdleOnly: false,
        State: "Ready", Record: record, Handle: 0}
    record.Link := link, record.RecoveryObserver := link
    if !MacroActiveRunOptedIn(link) || MacroActiveRunAuthorized(link)
        || GameObserverRecoveryAllowed(record) || GameObserverExitEligible(record, 0)
        return false
    link.ActiveRunRecovery := false
    if MacroActiveRunOptedIn(link)
        return false
    record.RecoveryObserver := 0
    return GameObserverRecoveryAllowed(record) && CheckActiveRunRecoveryLeaseFixture()
}

CheckActiveRunRecoveryLeaseFixture()
{
    global Profiles
    previousProfiles := Profiles
    folder := A_Temp "\tes3np-active-run-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        profile := NewCharacterProfile(), profile.Name := "Observer fixture", profile.AutoReconnect := true
        Profiles := [profile]
        record := NewTrackedGameSession(profile)
        record.State := "Ready"
        link := {ActiveRunRecovery: true, ContinuousAttach: true, IdleOnly: false,
            State: "Ready", Record: record, Handle: DllCall("GetCurrentProcess", "Ptr"), Folder: folder}
        record.Link := link
        path := folder "\active-run.txt"
        if GameObserverExitEligible(record, 0)
            return false
        FileAppend("1|active|" DllCall("GetTickCount64", "UInt64"), path, "UTF-8-RAW")
        if !GameObserverExitEligible(record, 0) || !GameObserverExitEligible(record, 0xC000013A)
            || GameObserverExitEligible(record, 1) || IsTES3MPCrashExit(0xC000013A)
            return false
        record.State := "LoggingIn", link.State := "LoggingIn"
        for phase in ["window", "username", "password", "loading"]
        {
            if !GameObserverLoginExitEligible(record, 0xC0000005, phase)
                || !GameObserverLoginExitEligible(record, 0xC000013A, phase)
                || GameObserverLoginExitEligible(record, 1, phase)
                || GameObserverLoginExitEligible(record, 0xC0000135, phase)
                || GameObserverLoginExitEligible(record, 0, phase) != (phase != "window")
                return false
        }
        if GameObserverLoginExitEligible(record, 0, "launch") || GameObserverLoginExitEligible(record, 0xC000013A, "launch")
            || GameObserverExitEligible(record, 0)
            return false
        link.State := "Waiting"
        if GameObserverLoginExitEligible(record, 0, "loading") || GameObserverLoginExitEligible(record, 0xC000013A, "loading")
            return false
        link.State := "LoggingIn"
        profile.AutoReconnect := false
        if GameObserverLoginExitEligible(record, 0, "loading") || GameObserverLoginExitEligible(record, 0xC000013A, "loading")
            return false
        profile.AutoReconnect := true
        FileDelete(path)
        FileAppend("1|paused|" DllCall("GetTickCount64", "UInt64"), path, "UTF-8-RAW")
        if GameObserverLoginExitEligible(record, 0, "loading") || GameObserverLoginExitEligible(record, 0xC000013A, "loading")
            return false
        FileDelete(path)
        FileAppend("1|active|" DllCall("GetTickCount64", "UInt64"), path, "UTF-8-RAW")
        record.State := "Ready", link.State := "Ready"
        record.RecoveryObserver := link
        if !GameObserverRecoveryAllowed(record)
            return false
        link.State := "Stopping"
        if GameObserverRecoveryAllowed(record)
            return false
        link.State := "Ready"
        record.Link := 0
        if GameObserverRecoveryAllowed(record)
            return false
        record.Link := link
        FileDelete(path)
        FileAppend("1|paused|" DllCall("GetTickCount64", "UInt64"), path, "UTF-8-RAW")
        return !GameObserverRecoveryAllowed(record) && !GameObserverExitEligible(record, 0)
            && !GameObserverExitEligible(record, 0xC000013A)
    }
    finally
    {
        Profiles := previousProfiles
        try DirDelete(folder, true)
    }
}

CheckNativeMacroMaintenanceProtocol()
{
    request := ParseMacroSessionRequest("2|restart|400")
    if !IsObject(request) || request.Serial != 2 || request.Action != "restart" || request.Birth != 400
        || IsObject(ParseMacroSessionRequest("2|restart"))
        || IsObject(ParseMacroSessionRequest("2|restart|0"))
        || IsObject(ParseMacroSessionRequest("2|restart|400|extra"))
        return false
    folder := A_Temp "\tes3np-maintenance-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        record := NewTrackedGameSession(NewCharacterProfile())
        record.State := "Ready", record.Birth := 400
        link := {Folder: folder, Serial: 1, State: "Ready", Record: record, PanelSpec: 0}
        record.Link := link
        FileAppend("2|restart|400", folder "\request.txt", "UTF-8-RAW")
        RefreshMacroSessionRequest(link)
        ; No opt-in: acknowledge without disarming or touching the game.
        if link.Serial != 2 || link.Record != record || record.Link != link || link.State != "Ready"
            return false
        ; Invalid lifetime and disabled recovery must not permit a close.
        return !RequestTrackedGameMaintenanceRestart(link, 401)
            && !record.AllowRecovery && record.RecoveryCause = "" && record.MaintenanceCloseUntil = 0
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

; Resource-free parser fixture. Invoke from the existing data-only regression
; path; native construction belongs exclusively to the resource-aware smoke.
NativeListV2Fixture()
{
    source := ListV2Line("LIST2", 7, 2, 2, 3, 3, 1)
    source .= ListV2Line("G", "main", ListV2Hex("General")) ListV2Line("G", "other", ListV2Hex("Other"))
    source .= ListV2Line("T", "note", "text", 1, ListV2Hex("Text"), ListV2Hex("Note "), "", 80)
    source .= ListV2Line("T", "group", "order", 1, ListV2Hex("Order"), ListV2Hex("Run group"), "", 3000,
        ListV2Hex("delay|Delay (ms)|500|0|3600000;hold|Hold (ms)|75|1|1000;first|First (ms)|3000|0|3600000"))
    source .= ListV2Line("T", "fixed", "none", 1, "", ListV2Hex("Fixed"), "", 0)
    source .= ListV2Line("C", "main", "note", ListV2Hex("Note"), "")
    source .= ListV2Line("C", "main", "group", ListV2Hex("Group"), "")
    source .= ListV2Line("C", "other", "fixed", ListV2Hex("Fixed"), "")
    source .= ListV2Line("O", "group", ListV2Hex("context"), 2)
    source .= ListV2Line("S", "one", ListV2Hex("First"), "delay", "first") ListV2Line("S", "two", ListV2Hex("Second"), "delay", "")
    rows := [{Id: 1, Kind: "note", Value: "a:b, café 雪", Name: "Custom"}, {Id: 2, Kind: "group", Value: "", Name: "", Numeric: "delay=0"}]
    source .= ListV2Line("L", ListV2RowText(rows)) ListV2Line("L", "v2|")
    return {Source: source, Spec: {Version: 2, Title: "Order items", Names: ["First list", "Second list"], ChoiceDefaults: true}}
}

CheckNativeListV2Data()
{
    fixture := NativeListV2Fixture(), source := fixture.Source
    view := ListV2ParseView(source, 7, 2)
    if !IsObject(view) || view.Groups.Length != 2 || view.Choices.Length != 3 || view.Lists[1][1].Value != "a:b, café 雪"
        return false
    if IsObject(ListV2ParseView(source, 6, 2)) || IsObject(ListV2ParseView(source "extra" Chr(10), 7, 2))
        return false
    if ListV2RowCaption(view.Lists[1][1], view) != "Custom" || ListV2RowCaption(view.Lists[1][1], view, false) != "Note a:b, café 雪"
        return false
    clone := ListV2CloneRows(view.Lists[1]), clone[1].Name := "Different"
    if view.Lists[1][1].Name != "Custom"
        return false
    view.Lists[1][2].Value := ListV2OrderValue(["two~0", "one~1250"], view.Routes["group"])
    if !IsObject(ListV2OrderTokens(view.Lists[1][2], view))
        return false
    command := ListV2CommandText(8, view.Lists)
    if !IsObject(ListV2ParseCommand(command, 8, 2)) || IsObject(ListV2ParseCommand(command, 7, 2))
        return false
    decoded := ListV2ParseCommand(command, 8, 2)
    if decoded[1][2].Numeric != "delay=0" || view.Types["group"].NumericFields[1].Default != 500
        || ListV2OrderTokens(decoded[1][2], view)[1] != "two~0"
        || ListV2OrderMatches(["two~3600001", "one"], view.Routes["group"])
        return false
    for invalid in ["delay=-1", "hold=0", "delay=3600001", "delay=1;delay=2", "unknown=1"]
    {
        rejected := false
        try ListV2NumericValues(invalid, view.Types["group"].NumericFields)
        catch
            rejected := true
        if !rejected
            return false
    }
    route := view.Routes["group"]
    if ListV2OrderMatches(["one"], route)
        return false
    subsetView := ListV2ParseView(source, 7, 2, true), route := subsetView.Routes["group"]
    if !ListV2OrderMatches(["one~0"], route) || ListV2OrderMatches([], route)
        || ListV2OrderMatches(["one", "one"], route) || ListV2OrderMatches(["unknown"], route)
        return false
    subsetView.Lists[1][2].Value := ListV2OrderValue(["one~0"], route)
    if ListV2OrderTokens(subsetView.Lists[1][2], subsetView)[1] != "one~0"
        return false
    view.Lists[1][2].Value := "old-context#one,two"
    if IsObject(ListV2OrderTokens(view.Lists[1][2], view))
        return false
    return CheckNativeListV2TransferData()
}

CheckNativeListV2TransferData()
{
    row := {Id: 1, Kind: "group", Name: "Moved", Value: "context#one~0", Numeric: "delay=0"}
    other := {Id: 1, Kind: "fixed", Name: "", Value: "", Numeric: ""}
    editor := {Lists: [[row], [other]], NextIds: [2, 2]}
    before := ListV2CommandText(8, editor.Lists)
    if NativeListV2MoveAcross(editor, 1, 1, 7, 2, 1)
        || NativeListV2MoveAcross(editor, 1, 1, 1, 2, 3)
        || ListV2CommandText(8, editor.Lists) != before
        return false
    if !NativeListV2MoveAcross(editor, 1, 1, 1, 2, 1)
        return false
    moved := editor.Lists[2][1]
    if editor.Lists[1].Length || moved.Id != 2 || moved.Name != row.Name
        || moved.Value != row.Value || moved.Numeric != row.Numeric || editor.Lists[2][2].Id != 1
        return false
    if !NativeListV2MoveAcross(editor, 2, 1, 2, 1, 1)
        || editor.Lists[1][1].Id != 2 || editor.NextIds[1] != 3 || editor.Lists[2].Length != 1
        return false
    Loop 99
        editor.Lists[2].Push({Id: A_Index + 1, Kind: "fixed", Name: "", Value: "", Numeric: ""})
    before := ListV2CommandText(8, editor.Lists)
    return !NativeListV2MoveAcross(editor, 1, 1, 2, 2, 101)
        && ListV2CommandText(8, editor.Lists) = before
}

; Resource-aware only. Construct the actual controls and invoke the same
; action handlers, without publishing an extension command or sending keys.
CheckNativeListV2Window()
{
    fixture := NativeListV2Fixture(), view := ListV2ParseView(fixture.Source, 7, 2, true)
    if !IsObject(view)
        return false
    InitButtonPainter()
    fixtureGui := Gui("-DPIScale", "Native list instance fixture")
    editor := 0
    try
    {
        editor := NativeListV2Content(fixtureGui, {}, fixture.Spec, view, 944)
        if !AttachNativeListV2Drag(editor) || !NativeListV2AttachControls(editor)
            return false
        if editor.ListRows.Length != 2 || editor.HasOwnProp("Mode")
            || editor.Buttons.Has("up") || editor.Buttons.Has("down")
            || editor.Buttons.Has("edit") || editor.Buttons.Has("remove") || editor.Buttons.Has("replace")
            return false
        editor.ListRows[1].GetPos(&leftX, &leftY, &leftW, &leftH)
        editor.ListRows[2].GetPos(&rightX, &rightY, &rightW, &rightH)
        if leftY != rightY || leftX + leftW >= rightX || leftH != rightH || leftW != rightW
            throw Error("Two native lists must have distinct side-by-side geometry.")
        if editor.ListFocus[1].Text != "Focused List" || editor.ListFocus[2].Text != ""
            return false
        editor.ListFocus[1].GetPos(&fx, &fy, &fw, &fh)
        if fx != leftX || fy < leftY + leftH || fw != leftW
            return false
        editor.Buttons["add"].GetPos(&bx, &by, &bw, &bh)
        editor.Buttons["duplicate"].GetPos(&dx, &dy, &dw, &dh)
        if bw != dw || bw >= 944 // 2 || bx != leftX || bx >= dx || by != dy || bh != dh
            return false
        editor.Choice.GetPos(&choiceX, , &choiceW)
        editor.Buttons["apply"].GetPos(&applyX, &applyY, &applyW, &applyH)
        editor.Buttons["cancel"].GetPos(&cancelX, &cancelY, &cancelW, &cancelH)
        if choiceX != leftX || choiceW >= 944 || applyX <= leftX
            || Abs(applyX + cancelX + cancelW - (leftX * 2 + 944)) > 1
            || cancelX - applyX - applyW != 18 || applyW != cancelW || applyH != cancelH || applyY != cancelY
            return false
        if NativeListV2IsChoice(editor, 1) || NativeListV2IsChoice(editor, 4)
            || NativeListV2NextChoice(editor, 3, 1) != 5 || NativeListV2NextChoice(editor, 5, -1) != 3
            return false
        NativeListV2Choose(editor, 1)
        if editor.Choice.Value != 2
            return false
        editor.Choice.Choose(4)
        NativeListV2ChoiceChanged(editor)
        if editor.Choice.Value != 2
            return false
        editor.Rows.Choose(1)
        NativeListV2UpdateActions(editor)
        NativeListV2Action(editor, "duplicate")
        if editor.Lists[1].Length != 3 || editor.Lists[1][2].Id = editor.Lists[1][1].Id
            || editor.Lists[1][2].Name != "Custom"
            return false
        duplicate := editor.Lists[1][2], id := duplicate.Id
        edited := {Id: id, Kind: duplicate.Kind, Value: "Independent", Name: "Renamed"}
        if !NativeListV2CommitRow(editor, "replace", 2, edited) || editor.Lists[1][1].Name != "Custom"
            return false
        NativeListV2Action(editor, "down")
        if editor.Lists[1][3].Id != id || editor.Lists[1][3].Value != "Independent"
            return false
        NativeListV2Action(editor, "remove")
        if editor.Lists[1].Length != 2 || editor.Lists[1][1].Id != 1 || editor.Lists[1][2].Id != 2
            return false
        if !NativeListV2SelectList(editor, 2) || editor.Rows != editor.ListRows[2]
            || editor.ListFocus[2].Text != "Focused List" || editor.ListFocus[1].Text != "" || editor.ListRows[1].Value != 2
            return false
        NativeListV2Choose(editor, 3), NativeListV2Action(editor, "add")
        if IsObject(editor.Child) || editor.Lists[2].Length != 1 || editor.Lists[2][1].Kind != "group"
            || editor.Lists[2][1].Name != "" || editor.Lists[2][1].Value != ""
            return false
        NativeListV2Action(editor, "remove")
        NativeListV2Choose(editor, 5), NativeListV2Action(editor, "add")
        if editor.Lists[2].Length != 1 || editor.Lists[2][1].Kind != "fixed" || editor.Lists[1].Length != 2
            return false
        for scale in [1.0, 0.75, 0.5]
        {
            ScaleOwnedMenuContent(fixtureGui, scale)
            NativeListV2SetItemHeights(editor)
            for rows in editor.ListRows
                if DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int") != Max(12, Round(editor.RowHeight * scale))
                    return false
            for control in fixtureGui
            {
                control.GetPos(&x, &y, &width, &height)
                if x < 0 || y < 0 || x + width > Round(1000 * scale) + 2 || y + height > Round(editor.Height * scale) + 2
                    return false
            }
        }
        ; Verify real owned child controls and cancellation. Parent can be
        ; shown for this isolated smoke; no extension link is present.
        ScaleOwnedMenuContent(fixtureGui, 1.0)
        NativeListV2SetItemHeights(editor)
        fixtureGui.Show("NA w1000 h" editor.Height)
        NativeListV2SelectList(editor, 1)
        ; A row event from the second control must select that list, not
        ; route its action through the first list's identical instance ID.
        NativeListV2SelectionAt(editor, 2)
        if editor.Index != 2 || editor.Rows != editor.ListRows[2]
            return false
        NativeListV2SelectList(editor, 1)
        if !CheckNativeListV2Paint(editor)
            throw Error("Native ordered-list synchronous repaint lost row or heading content.")
        editor.Rows.Choose(2), NativeListV2UpdateActions(editor)
        propertyContent := NativeListV2DefaultPropertyContent()
        propertyContent.Copy["Title"] := "Adjust item"
        propertyContent.Copy["NameLabel"] := "Item name"
        propertyContent.Copy["NameDefault"] := "Original item"
        propertyContent.Copy["DefaultSuffix"] := "(inherited)"
        propertyContent.Copy["EditProperty"] := "Change property"
        propertyContent.Copy["MoveUp"] := "Earlier"
        propertyContent.Copy["MoveDown"] := "Later"
        propertyContent.Copy["Apply"] := "Keep item"
        propertyContent.Copy["Cancel"] := "Back"
        propertyContent.RouteOrder := ["route-down", "route-up", "edit-step"]
        propertyContent.FooterOrder := ["cancel", "ok"]
        editor.Spec.PropertyContent := propertyContent
        composition := NativeListV2DefaultComposition()
        composition.Copy["DetailTitle"] := "Adjust value"
        composition.Copy["DetailApply"] := "Keep value"
        composition.Copy["DetailCancel"] := "Back"
        composition.Copy["RestoreDefault"] := "Reset value"
        composition.Copy["DetailInvalid"] := "Check the value."
        composition.DetailFooter := ["cancel", "ok"]
        composition.DetailOrder := ["title", "label", "context", "input", "default", "restore", "feedback", "footer"]
        composition.PropertyOrder := ["title", "help", "summary", "properties", "property-actions", "route", "feedback", "footer"]
        editor.Spec.Composition := composition
        NativeListV2Action(editor, "edit")
        if !IsObject(editor.Child) || !editor.Child.HasOwnProp("Rows")
            return false
        child := editor.Child
        if child.Gui.Title != "tes3np - Adjust item" || child.PropertyEntries[1].Label != "Item name"
            || child.Properties.Text != "Item name: Original item (inherited)"
            || child.Buttons["edit-property"].Text != "Change property"
            || child.Buttons["route-up"].Text != "Earlier" || child.Buttons["route-down"].Text != "Later"
            || child.Buttons["ok"].Text != "Keep item" || child.Buttons["cancel"].Text != "Back"
            return false
        child.Buttons["route-down"].GetPos(&downX, &downY)
        child.Buttons["route-up"].GetPos(&upX, &upY)
        child.Buttons["cancel"].GetPos(&backX, &backY)
        child.Buttons["ok"].GetPos(&keepX, &keepY)
        if downY > upY || (downY = upY && downX >= upX)
            || backY > keepY || (backY = keepY && backX >= keepX)
            return false
        NativeListV2OpenPropertyAt(child, 3)
        if !IsObject(child.Detail)
            return false
        detail := child.Detail
        if detail.Gui.Title != "tes3np - Adjust value" || detail.Buttons["ok"].Text != "Keep value"
            || detail.Buttons["cancel"].Text != "Back" || detail.Buttons["default"].Text != "Reset value"
            || detail.Edit.Value != "0.075"
            return false
        detail.Buttons["cancel"].GetPos(&detailBackX, &detailBackY)
        detail.Buttons["ok"].GetPos(&detailKeepX, &detailKeepY)
        if detailBackY > detailKeepY || (detailBackY = detailKeepY && detailBackX >= detailKeepX)
            return false
        detail.Edit.Value := "0.0001"
        NativeListV2DetailAction(detail, "ok")
        if !IsObject(child.Detail) || detail.Feedback.Text != "Check the value." || child.Numeric.Has("hold")
            return false
        NativeListV2DetailAction(detail, "default")
        NativeListV2DetailAction(detail, "cancel")
        if IsObject(child.Detail) || child.Numeric.Has("hold")
            return false
        editor.Spec.DeleteProp("Composition")
        editor.Spec.DeleteProp("PropertyContent")
        if DllCall("IsWindowEnabled", "Ptr", fixtureGui.Hwnd) || child.Steps.Length != 2
            return false
        child.Rows.Choose(1), NativeListV2RouteSelection(child)
        NativeListV2PropertyAction(child, "route-down")
        if child.Steps[1] != "two" || child.UseDefault || child.Row.Value != ""
            return false
        NativeListV2PropertyAction(child, "route-remove")
        if child.Steps.Length != 1 || child.Steps[1] != "two" || child.UseDefault
            || child.Buttons["route-remove"].Enabled
            return false
        NativeListV2PropertyAction(child, "reset-route")
        if child.Steps.Length != 2 || child.Steps[1] != "one" || !child.UseDefault
            return false
        NativeListV2PropertyAction(child, "cancel")
        if IsObject(editor.Child) || !DllCall("IsWindowEnabled", "Ptr", fixtureGui.Hwnd) || editor.Lists[1][2].Value != ""
            return false
        ; Dispatch the same native text double-click used by the real list.
        rect := Buffer(16, 0)
        DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x0198, "Ptr", 1, "Ptr", rect)
        point := 8 | ((NumGet(rect, 4, "Int") + 4) << 16)
        DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x0203, "Ptr", 1, "Ptr", point)
        Loop 20
        {
            if IsObject(editor.Child)
                break
            Sleep(25)
        }
        if !IsObject(editor.Child) || editor.Child.Numeric["delay"] != 0
            return false
        child := editor.Child
        if child.Gui.Title != "tes3np - Edit event" || child.PropertyEntries[1].Label != "Display name"
            || child.Buttons["ok"].Text != "Apply event" || child.Buttons["cancel"].Text != "Cancel"
            return false
        NativeListV2OpenPropertyAt(child, 3)
        if !IsObject(child.Detail) || child.Detail.Entry.Field.Id != "hold"
            return false
        detail := child.Detail
        if detail.Edit.Value != "0.075" || ListV2PropertyLabel(detail.Entry) != "Hold (seconds)"
            return false
        NativeListV2DetailAction(detail, "ok")
        if IsObject(child.Detail) || child.Numeric.Has("hold")
            return false
        NativeListV2OpenPropertyAt(child, 3)
        detail := child.Detail
        for invalid in ["", "0", "0.0001", "1.001", "-0.1"]
        {
            detail.Edit.Value := invalid
            NativeListV2DetailAction(detail, "ok")
            if !IsObject(child.Detail) || child.Numeric.Has("hold")
                return false
        }
        detail.Edit.Value := "0.1"
        NativeListV2DetailAction(detail, "ok")
        if IsObject(child.Detail) || child.Numeric["hold"] != 100
            return false
        NativeListV2OpenPropertyAt(child, 2)
        if child.Detail.Edit.Value != "0"
            return false
        NativeListV2DetailAction(child.Detail, "ok")
        if IsObject(child.Detail) || !child.Numeric.Has("delay") || child.Numeric["delay"] != 0
            return false
        NativeListV2OpenPropertyAt(child, 2)
        NativeListV2DetailAction(child.Detail, "default")
        if child.Detail.Edit.Value != "0.5"
            return false
        NativeListV2DetailAction(child.Detail, "ok")
        if IsObject(child.Detail) || child.Numeric.Has("delay")
            return false
        if NativeListV2RouteTiming(child, 1).Default != 3000 || NativeListV2RouteTiming(child, 2).Default != 500
            return false
        DllCall("SendMessageW", "Ptr", child.Rows.Hwnd, "UInt", 0x0198, "Ptr", 0, "Ptr", rect)
        point := 8 | ((NumGet(rect, 4, "Int") + 4) << 16)
        DllCall("SendMessageW", "Ptr", child.Rows.Hwnd, "UInt", 0x0203, "Ptr", 1, "Ptr", point)
        Loop 20
        {
            if IsObject(child.Detail)
                break
            Sleep(25)
        }
        if !IsObject(child.Detail) || child.Detail.Entry.Kind != "step" || child.Detail.Edit.Value != "3"
            return false
        NativeListV2DetailAction(child.Detail, "ok")
        if IsObject(child.Detail) || child.Steps[1] != "one" || !child.UseDefault
            return false
        NativeListV2EditRouteAt(child, 1, "one")
        child.Detail.Edit.Value := "1.25"
        NativeListV2DetailAction(child.Detail, "cancel")
        if IsObject(child.Detail) || child.Steps[1] != "one" || !DllCall("IsWindowEnabled", "Ptr", child.Gui.Hwnd)
            return false
        NativeListV2EditRouteAt(child, 1, "one")
        child.Detail.Edit.Value := "0"
        NativeListV2DetailAction(child.Detail, "ok")
        if child.Steps[1] != "one~0" || NativeListV2RouteTiming(child, 1).Effective != 0
            return false
        NativeListV2EditRouteAt(child, 1, "one~0")
        if child.Detail.Edit.Value != "0"
            return false
        NativeListV2DetailAction(child.Detail, "default")
        if child.Detail.Edit.Value != "3"
            return false
        NativeListV2DetailAction(child.Detail, "ok")
        if IsObject(child.Detail) || child.Steps[1] != "one" || !child.UseDefault
            return false
        NativeListV2EditRouteAt(child, 1, "one")
        child.Detail.Edit.Value := "0"
        NativeListV2DetailAction(child.Detail, "ok")
        if child.Steps[1] != "one~0"
            return false
        child.Rows.Choose(1)
        NativeListV2PropertyAction(child, "route-down")
        if child.Steps[2] != "one~0"
            return false
        NativeListV2PropertyAction(child, "ok")
        if IsObject(editor.Child) || editor.Lists[1][2].Numeric != "hold=100"
            || ListV2OrderTokens(editor.Lists[1][2], view)[2] != "one~0"
            return false
        editor.Rows.Choose(2), NativeListV2UpdateActions(editor)
        NativeListV2Action(editor, "edit")
        child := editor.Child
        if !IsObject(child) || child.Steps.Length != 2
            return false
        child.Rows.Choose(1), NativeListV2PropertyAction(child, "route-remove")
        if child.Steps.Length != 1 || child.Steps[1] != "one~0" || child.UseDefault
            return false
        NativeListV2EditRouteAt(child, 1, "one~0")
        if !IsObject(child.Detail)
            return false
        NativeListV2DetailAction(child.Detail, "default")
        NativeListV2DetailAction(child.Detail, "ok")
        if child.Steps[1] != "one" || child.UseDefault
            return false
        NativeListV2PropertyAction(child, "ok")
        if IsObject(editor.Child) || editor.Lists[1][2].Value != "context#one"
            return false
        if !CheckNativeListV2DragTransfer(editor)
            throw Error("Native cross-list drag/drop notification or cancellation failed.")
        if !CheckNativeListV2GoldScrollbar(editor)
            throw Error("Dedicated native scrollbar geometry, input or paint failed.")
        if !CheckNativeListV2ModalClose(fixtureGui, fixture.Spec, view)
            throw Error("Closing the ordered-list modal did not leave its settings owner visible and enabled.")
        if !CheckNativeListV2LayoutVariants()
            throw Error("Alternative modern/legacy list layouts or bound field drafts failed.")
        if !CheckNativeListV2SharedSizing()
            throw Error("Action List controls do not follow their native owner dimensions.")
        return true
    }
    finally
    {
        if IsObject(editor)
        {
            editor.Closed := true
            if IsObject(editor.Child)
                CloseNativeListV2Property(editor.Child)
            NativeListV2DetachControls(editor)
            DetachNativeMacroListDrag(editor)
        }
        DestroyScaledMenu(fixtureGui)
        if IsObject(editor)
            NativeListV2ReleaseCallback(editor)
    }
}

; Exercise the shared drag notification path using real list HWND geometry.
; No game input or extension command is sent.
NativeListV2FixtureDragInfo(control, index)
{
    rect := Buffer(16, 0), pt := Buffer(8, 0), info := Buffer(A_PtrSize * 2 + 8, 0)
    if index
    {
        if DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x0198, "Ptr", index - 1, "Ptr", rect, "Int") = -1
            return 0
        NumPut("Int", 6, "Int", NumGet(rect, 4, "Int") + 2, pt)
    }
    else
        NumPut("Int", 6, "Int", 6, pt)
    if !DllCall("user32\ClientToScreen", "Ptr", control.Hwnd, "Ptr", pt)
        return 0
    NumPut("Ptr", control.Hwnd, info, A_PtrSize)
    NumPut("Int64", NumGet(pt, 0, "Int64"), info, A_PtrSize * 2)
    return info
}

CheckNativeListV2DragTransfer(editor)
{
    NativeListV2SelectList(editor, 1)
    first := editor.ListRows[1], second := editor.ListRows[2]
    before := ListV2CommandText(8, editor.Lists), row := editor.Lists[1][1]
    start := NativeListV2FixtureDragInfo(first, 1), target := NativeListV2FixtureDragInfo(second, 1)
    if !IsObject(start) || !IsObject(target)
        return false
    if NativeListV2Drag(editor, first.Hwnd, 1157, start.Ptr) != 1
        return false
    NativeListV2Drag(editor, first.Hwnd, 1160, target.Ptr)
    if ListV2CommandText(8, editor.Lists) != before || editor.DragFrom
        return false
    if NativeListV2Drag(editor, first.Hwnd, 1157, start.Ptr) != 1
        return false
    NativeListV2Drag(editor, first.Hwnd, 1159, target.Ptr)
    if editor.Lists[1].Length != 1 || editor.Lists[2].Length != 2 || editor.Index != 2
        || editor.ListFocus[2].Text != "Focused List" || editor.ListFocus[1].Text != ""
        || editor.Lists[2][1].Name != row.Name || editor.Lists[2][1].Value != row.Value
        return false
    ; Restore fixture order via the same transaction helper, not saved data.
    return NativeListV2MoveAcross(editor, 2, 1, editor.Lists[2][1].Id, 1, 1)
}

; Actual native controls, not screenshots of a simulated scrollbar.
CheckNativeListV2GoldScrollbar(editor)
{
    NativeListV2SelectList(editor, 1)
    before := editor.Lists[1].Clone(), oldTop := DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Int")
    bar := editor.ScrollBars[1], other := editor.ScrollBars[2]
    try
    {
        Loop 20
            editor.Lists[1].Push({Id: 100 + A_Index, Kind: "fixed", Name: "", Value: "", Numeric: ""})
        NativeListV2RefreshRows(editor, 1)
        if bar.Page.MaxOffset <= 1 || other.Page.MaxOffset != 1
            return false
        if !bar.Up.Visible || !bar.Track.Visible || !bar.Down.Visible || bar.Thumb.Visible
            || other.Up.Visible || other.Track.Visible || other.Down.Visible || other.Thumb.Visible
            return false
        for scale in [1.0, 0.75, 0.5, 1.0]
        {
            ScaleOwnedMenuContent(editor.Gui, scale)
            NativeListV2SetItemHeights(editor)
            if DllCall("user32\GetWindowLongW", "Ptr", bar.Rows.Hwnd, "Int", -16, "UInt") & 0x200000
                return false
            ; The visible track paints its own thumb. The hit-test HWND
            ; must stay hidden and must never overlap the rendered track.
            if bar.Thumb.Visible || !bar.Track.Visible
                || (DllCall("user32\GetWindowLongW", "Ptr", bar.Track.Hwnd, "Int", -16, "UInt") & 0x04000000)
                return false
            bar.Rows.GetPos(&rx, &ry, &rw, &rh)
            bar.Lane.GetPos(&lx, &ly, &lw, &lh)
            bar.Up.GetPos(&ux, &uy, &uw, &uh)
            bar.Down.GetPos(&dx, &dy, &dw, &dh)
            bar.Track.GetPos(&tx, &ty, &tw, &th)
            bar.Thumb.GetPos(&mx, &my, &mw, &mh)
            if Abs(rx + rw - lx) > 1 || ux != lx || dx != lx || tx != lx || uw != lw || dw != lw || tw != lw
                || Abs(uy - ly) > 1 || Abs(uy + uh - ty) > 1 || Abs(ty + th - dy) > 1
                || Abs(dy + dh - (ly + lh)) > 1 || mx < lx || mx + mw > lx + lw
                || my < ty || my + mh > ty + th
                return false
            bar.Page.Offset := bar.Page.MaxOffset
            NativeListScrollApply(bar)
            top := DllCall("SendMessageW", "Ptr", bar.Rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Int")
            if top != bar.Page.MaxOffset - 1 || bar.Page.Offset != top + 1
                return false
        }
        ; Reuse the actual viewport wheel handler with a physical screen point.
        point := Buffer(8, 0)
        NumPut("Int", 8, "Int", 8, point)
        if !DllCall("user32\ClientToScreen", "Ptr", bar.Rows.Hwnd, "Ptr", point)
            return false
        packed := (NumGet(point, 0, "Int") & 0xFFFF) | ((NumGet(point, 4, "Int") & 0xFFFF) << 16)
        previous := bar.Page.Offset
        result := NativeListV2HandleMessage(bar.Rows.Hwnd, 0x020A, 120 << 16, packed)
        if !IsObject(result) || result.Value != 0 || bar.Page.Offset != Max(1, previous - 3)
            return false
        ; Hover must not reveal a system scrollbar: the control is a sibling,
        ; and the same buffered client painter is used for all states.
        for control in [bar.Up, bar.Track, bar.Down]
            DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x0200, "Ptr", 0, "Ptr", 0)
        if DllCall("user32\GetWindowLongW", "Ptr", bar.Rows.Hwnd, "Int", -16, "UInt") & 0x200000
            return false
        bar.Track.GetPos(&tx, &ty)
        bar.Thumb.GetPos(&mx, &my, &mw, &mh)
        if NativeListScrollPixelColor(bar.Track, mx - tx + mw // 2, my - ty + mh // 2) != 0x6FA6BC
            return false
        return true
    }
    finally
    {
        ScaleOwnedMenuContent(editor.Gui, 1.0)
        NativeListV2SetItemHeights(editor)
        editor.Lists[1] := before
        NativeListV2RefreshRows(editor, 1)
        DllCall("SendMessageW", "Ptr", bar.Rows.Hwnd, "UInt", 0x0197, "Ptr", oldTop, "Ptr", 0)
        NativeListScrollSync(bar)
    }
}

NativeListScrollPixelColor(control, x, y)
{
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", control.Hwnd, "Ptr", bounds)
        return 0xFFFFFFFF
    w := NumGet(bounds, 8, "Int"), h := NumGet(bounds, 12, "Int")
    if w < 4 || h < 4
        return 0xFFFFFFFF
    target := DllCall("user32\GetDC", "Ptr", control.Hwnd, "Ptr")
    if !target
        return 0xFFFFFFFF
    dc := 0, bitmap := 0, oldBitmap := 0
    try
    {
        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", target, "Ptr")
        if !dc
            return 0xFFFFFFFF
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", target, "Int", w, "Int", h, "Ptr")
        if !bitmap
            return 0xFFFFFFFF
        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !oldBitmap || oldBitmap = -1
            return 0xFFFFFFFF
        DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x0318, "Ptr", dc, "Ptr", 4)
        return DllCall("gdi32\GetPixel", "Ptr", dc, "Int", x, "Int", y, "UInt")
    }
    finally
    {
        if oldBitmap && oldBitmap != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldBitmap, "Ptr")
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("gdi32\DeleteDC", "Ptr", dc)
        DllCall("user32\ReleaseDC", "Ptr", control.Hwnd, "Ptr", target)
    }
}

; Compare real desktop pixels with the cap artwork and a known thumb color.
; A WM_PRINTCLIENT-only test cannot detect a background covering the controls.
NativeListScrollVisibleProbe(bar, context := "")
{
    if bar.Thumb.Visible || !bar.Up.Visible || !bar.Track.Visible || !bar.Down.Visible
        return NativeListScrollProbeFailure(context, "overflow " bar.Page.MaxOffset ", thumb " (bar.Thumb.Visible ? 1 : 0)
            ", up " (bar.Up.Visible ? 1 : 0) ", track " (bar.Track.Visible ? 1 : 0) ", down " (bar.Down.Visible ? 1 : 0))
    bar.Track.GetPos(&tx, &ty, &tw, &th)
    bar.Thumb.GetPos(&mx, &my, &mw, &mh)
    samples := []
    for control in [bar.Up, bar.Down]
    {
        control.GetPos(, , &cw, &ch)
        x := cw // 2, y := ch // 2
        expected := NativeListScrollPixelColor(control, x, y)
        if expected = 0xFFFFFFFF || expected = 0x081017
            return NativeListScrollProbeFailure(context, "cap memory pixel " Format("{:08X}", expected))
        samples.Push({Control: control, X: x, Y: y, Color: expected})
    }
    samples.Push({Control: bar.Track, X: mx - tx + mw // 2, Y: my - ty + mh // 2, Color: 0x6FA6BC})
    samples.Push({Control: bar.Track, X: Max(1, Round(tw * 2 / 20)), Y: th // 2, Color: 0x366580})
    for sample in samples
    {
        point := Buffer(8, 0)
        NumPut("Int", sample.X, "Int", sample.Y, point)
        if !DllCall("user32\ClientToScreen", "Ptr", sample.Control.Hwnd, "Ptr", point)
            return NativeListScrollProbeFailure(context, "client coordinate conversion failed")
        sample.ScreenX := NumGet(point, 0, "Int"), sample.ScreenY := NumGet(point, 4, "Int")
    }
    ; Only the desktop fixture waits for composition; production painting
    ; remains synchronous and contains no artificial delays.
    Loop 40
    {
        screen := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
        if !screen
            return NativeListScrollProbeFailure(context, "desktop DC unavailable")
        matches := true
        try
        {
            for sample in samples
            {
                sample.Actual := DllCall("gdi32\GetPixel", "Ptr", screen, "Int", sample.ScreenX, "Int", sample.ScreenY, "UInt")
                if sample.Actual != sample.Color
                    matches := false
            }
        }
        finally DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screen)
        if matches
            return true
        Sleep(25)
    }
    ; Report fixed sample indices and colors only, never a desktop image or
    ; absolute screen coordinates. Distinguish painter and presentation.
    detail := ""
    for index, sample in samples
        if sample.Actual != sample.Color
        {
            memory := NativeListScrollPixelColor(sample.Control, sample.X, sample.Y)
            detail .= " sample " index " expected " Format("{:08X}", sample.Color)
                . " desktop " Format("{:08X}", sample.Actual) " memory " Format("{:08X}", memory)
        }
    root := DllCall("GetAncestor", "Ptr", bar.Track.Hwnd, "UInt", 2, "Ptr")
    foreground := DllCall("GetForegroundWindow", "Ptr") = root
    return NativeListScrollProbeFailure(context, "foreground " (foreground ? 1 : 0)
        ", cloak " ReadNativeCloakState(root) detail)
}

NativeListScrollProbeFailure(context, reason)
{
    if context != ""
        WriteMenuSmokeProgress("FAIL: scrollbar " context ": " reason)
    return false
}

; Use the actual parent controls and field helpers rather than hardcoded
; assertions about a particular extension's configuration.
CheckNativeListV2SharedSizing()
{
    owner := Gui("-DPIScale", "Shared control sizing owner")
    popup := 0, editor := 0
    try
    {
        rowPlan := NativeListV2ControlsRowPlan(944, 350, 230, 300)
        if !IsObject(rowPlan) || rowPlan.First < 230 || rowPlan.Second < 300
            || rowPlan.Choice + rowPlan.First + rowPlan.Second + 2 * rowPlan.Gap != 944 - 32
            || IsObject(NativeListV2ControlsRowPlan(604, 350, 230, 300))
            return false
        ownerSpec := {WindowWidth: 680, ButtonWidth: 250, ButtonHeight: 44, ButtonLayout: "center",
            LegacyActions: false, Actions: [{Id: "save", Caption: "Save Trainer", Action: "save"},
                {Id: "back", Caption: "Cancel", Action: "close"}],
            Fields: [{Id: "reference", Kind: "text", Label: "Reference", Suffix: "ms"},
                {Id: "period", Kind: "text", Label: "Repeat Until Stopped interval", Suffix: "seconds", ListEditorField: true}]}
        edits := Map(), pickers := Map()
        y := 20
        for field in ownerSpec.Fields
            y := AddNativeMacroBodyField(owner, field, y, 624, edits, pickers)
        edits["period"].Value := "6"
        footer := AddNativeMacroPanelActions(owner, ownerSpec, y, 624)
        parent := {Gui: owner, Spec: ownerSpec, Actions: footer.Controls, Edits: edits}
        reference := edits["reference"], suffix := reference.NativeMacroSuffixControl
        reference.GetPos(, , &refW, &refH)
        suffix.GetPos(, , &suffixW, &suffixH)
        footer.Controls[1].GetPos(, , &buttonW, &buttonH)
        metrics := NativeListV2ParentMetrics(parent)
        if metrics.ButtonWidth != buttonW || metrics.ButtonHeight != buttonH
            || metrics.InputWidth != refW + suffixW || metrics.InputHeight != Max(refH, suffixH)
            return false
        ; Measure after the owner is scaled; round-trip logical dimensions
        ; must remain within a pixel rather than being scaled twice.
        ScaleOwnedMenuContent(owner, 0.75)
        scaled := NativeListV2ParentMetrics(parent)
        if Abs(scaled.ButtonWidth - metrics.ButtonWidth) > 1 || Abs(scaled.ButtonHeight - metrics.ButtonHeight) > 1
            || Abs(scaled.InputWidth - metrics.InputWidth) > 2 || Abs(scaled.InputHeight - metrics.InputHeight) > 1
            return false
        ScaleOwnedMenuContent(owner, 1.0)
        for variant in [[944, false, false], [604, false, false], [944, true, false], [604, true, false],
            [944, true, true], [604, true, true]]
        {
            width := variant[1], centered := variant[2], framed := variant[3]
            fixture := NativeListV2Fixture(), view := ListV2ParseView(fixture.Source, 7, 2, true)
            addCaption := centered ? "Insert selected item" : "Insert"
            duplicateCaption := centered ? "Copy highlighted item" : "Copy"
            fixture.Spec.Content := {Actions: [["add", addCaption], ["duplicate", duplicateCaption]], Footer: [["apply", "Keep"], ["cancel", "Back"]],
                FocusCaption: "Selected group", BusyCloseCaption: "Dismiss", CancelCaption: "Back", ActionAlignment: centered ? "center" : "left",
                ContentAlignment: centered ? "center" : "left", ControlsHeading: framed ? "Item Controls" : "",
                FooterAlignment: "center", WideWidth: 1000, NarrowWidth: 660, ColumnThreshold: 800, WideRows: 7, NarrowRows: 4}
            fixture.Spec.Description := "Example overview supplied by the extension."
            fixture.Spec.ShortcutDescription := "Example key instructions supplied by the extension."
            fixture.Spec.ShortcutDescription2 := framed ? "Second shortcut instruction." : ""
            fixture.Spec.ListDescriptions := framed ? ["", ""]
                : ["First list description.", "A longer second list description supplied by the extension to test measured wrapping."]
            fixture.Spec.BoundField := ownerSpec.Fields[2]
            fixture.Spec.BoundField.Description := "Controls how often the repeating list runs."
            popup := Gui("-DPIScale", "Shared control sizing fixture")
            editor := NativeListV2Content(popup, parent, fixture.Spec, view, width)
            if !centered && (editor.Buttons["add"].Text != "Insert" || editor.Buttons["duplicate"].Text != "Copy")
                return false
            if editor.Buttons.Count != 4 || editor.Buttons["add"].Text != addCaption || editor.Buttons["duplicate"].Text != duplicateCaption
                || editor.Buttons["apply"].Text != "Keep" || editor.Buttons["cancel"].Text != "Back"
                return false
            if framed
            {
                if !editor.FramedControls || editor.HasOwnProp("FocusSummary") || editor.ListFocus.Length != 2
                    || editor.ListFocus[1].Text != "Selected group" || editor.ListFocus[2].Text != ""
                    return false
                editor.Index := 2
                NativeListV2FocusLabels(editor)
                if editor.ListFocus[1].Text != "" || editor.ListFocus[2].Text != "Selected group"
                    return false
                editor.Index := 1
                NativeListV2FocusLabels(editor)
                if editor.ListFocus[1].Text != "Selected group" || editor.ListFocus[2].Text != ""
                    return false
            }
            else if editor.ListFocus[1].Text != "Selected group" || editor.ListFocus[2].Text != ""
                return false
            for index, control in editor.ListDescriptionControls
            {
                if framed
                {
                    if IsObject(control)
                        return false
                    editor.ListHeadings[index].GetPos(, &hy, , &hh)
                    editor.ListRows[index].GetPos(, &ry)
                    if ry != hy + hh + 4
                        return false
                    continue
                }
                if !IsObject(control) || StrReplace(control.Text, Chr(10), " ") != fixture.Spec.ListDescriptions[index]
                    return false
                control.GetPos(&dx, &dy, &dw, &dh)
                editor.ListHeadings[index].GetPos(, &hy, , &hh)
                editor.ListRows[index].GetPos(&rx, &ry, &rw)
                if dx != rx || dy < hy + hh || dy + dh > ry || dw < rw
                    return false
            }
            if width = 944
            {
                editor.ListRows[1].GetPos(, &firstY)
                editor.ListRows[2].GetPos(, &secondY)
                if firstY != secondY
                    return false
            }
            editor.Buttons["apply"].GetPos(&ax, &ay, &aw, &ah)
            editor.Buttons["cancel"].GetPos(&cx, &cy, &cw, &ch)
            editor.Buttons["add"].GetPos(&addX, &addY, &addW)
            editor.Buttons["duplicate"].GetPos(&dupX, &dupY, &dupW)
            expectedWidth := framed ? Max(metrics.ButtonWidth, Round(width * 0.25)) : metrics.ButtonWidth
            if Abs(aw - expectedWidth) > 1 || Abs(ah - metrics.ButtonHeight) > 1 || cw != aw || ch != ah
                || ax <= 28 || cx - ax - aw != 18 || ay != cy || Abs(ax + cx + cw - (56 + width)) > 1 || (!centered && addX != 28)
                return false
            if framed
            {
                frame := editor.ControlFrame
                editor.Choice.GetPos(&choiceX, &choiceY, &choiceW, &choiceH)
                for index, focus in editor.ListFocus
                {
                    focus.GetPos(&focusX, &focusY, &focusW, &focusH)
                    editor.ListRows[index].GetPos(&rowX, &rowY, &rowW, &rowH)
                    editor.ListHeadings[index].GetPos(, , &headingW)
                    if focusX != rowX || focusW != headingW || focusY != rowY + rowH + 4
                        || focusY + focusH > frame.HeadingY
                        return false
                }
                if frame.Heading.Text != "Item Controls"
                    || choiceY <= frame.Y || ay <= frame.Y + frame.Height
                    || Min(choiceX, addX, dupX) < frame.X + 16
                    || Max(choiceX + choiceW, addX + addW, dupX + dupW) > frame.X + frame.Width - 16
                    return false
                if editor.ControlsInline
                {
                    if choiceX + choiceW + 18 != addX || addX + addW + 18 != dupX
                        || addY != dupY || Abs(choiceX + dupX + dupW - (56 + width)) > 1
                        return false
                }
                else if Abs(2 * choiceX + choiceW - (56 + width)) > 1 || choiceY + choiceH > addY
                    return false
            }
            else if centered
            {
                editor.Choice.GetPos(&choiceX, , &choiceW)
                if Abs(2 * choiceX + choiceW - (56 + width)) > 1
                    return false
                if addY = dupY
                {
                    if Abs(addX + dupX + dupW - (56 + width)) > 1 || dupX - addX - addW != 18
                        return false
                }
                else if Abs(2 * addX + addW - (56 + width)) > 1 || Abs(2 * dupX + dupW - (56 + width)) > 1
                    return false
            }
            edit := editor.BoundEdit, edit.GetPos(&ex, &ey, &ew, &eh)
            edit.NativeMacroSuffixControl.GetPos(&sx, &sy, &sw, &sh)
            expectedInput := framed ? Min(width - 32, metrics.InputWidth, Max(180, Round((width - 32) * 0.29))) : metrics.InputWidth
            suffixStacked := sy > ey
            if suffixStacked
            {
                if !framed || sx != ex || sw != ew || sy != ey + eh || Abs(ew - expectedInput) > 2
                    return false
            }
            else if Abs(ew + sw - expectedInput) > 2 || Abs(eh - metrics.InputHeight) > 1
                || eh != sh || ey != sy || sx != ex + ew
                return false
            if edit.Value != "6"
                return false
            labelFound := false, descriptionFound := false
            for control in popup
            {
                if control.Type != "Text"
                    continue
                if StrReplace(control.Text, Chr(10), " ") = fixture.Spec.BoundField.Label
                {
                    control.GetPos(&lx, &ly, &lw, &lh)
                    labelFound := (centered ? lx >= 28 : lx = 28) && ((ly + lh <= ey) || (lx + lw < ex && Abs((ly * 2 + lh) - (ey * 2 + eh)) <= 3))
                    if centered && ly + lh > ey && Abs(lx + ex + (suffixStacked ? ew : ew + sw) - (56 + width)) > 1
                        return false
                    if width = 944 && ly + lh <= ey
                        return false
                }
                if StrReplace(control.Text, Chr(10), " ") = fixture.Spec.BoundField.Description
                {
                    control.GetPos(&tx, &ty)
                    descriptionFound := tx = (framed ? 44 : centered ? ex : 28) && ty >= Max(ey + eh, sy + sh)
                    if framed
                    {
                        control.GetPos(, , &tw, &th)
                        if Abs(2 * tx + tw - (56 + width)) > 1 || ty + th >= editor.ControlFrame.Y + editor.ControlFrame.Height
                            return false
                    }
                }
            }
            if !labelFound || !descriptionFound
                return false
            edit.Value := "9"
            if edits["period"].Value != "6"
                return false
            editor.Closed := true
            for bar in editor.ScrollBars
                NativeListScrollClose(bar)
            editor.ScrollBars := []
            DestroyScaledMenu(popup)
            popup := 0, editor := 0
        }
        return true
    }
    finally
    {
        if IsObject(editor)
        {
            editor.Closed := true
            if editor.HasOwnProp("ScrollBars")
                for bar in editor.ScrollBars
                    NativeListScrollClose(bar)
            if editor.HasOwnProp("ScrollBars")
                editor.ScrollBars := []
        }
        if IsObject(popup)
            DestroyScaledMenu(popup)
        DestroyScaledMenu(owner)
    }
}

CheckNativeListV2LayoutVariants()
{
    for count in [1, 2, 3, 4]
    {
        fixture := NativeListV2Fixture(), view := ListV2ParseView(fixture.Source, 7, 2, true)
        spec := fixture.Spec
        spec.Names := [], view.Lists := []
        Loop count
            spec.Names.Push("List " A_Index), view.Lists.Push([])
        variantGui := Gui("-DPIScale", "Generic layout fixture"), editor := 0
        try
        {
            ; A parent bound field remains unchanged until a real extension
            ; acknowledges Apply; construction and cancellation are local.
            parentEdit := variantGui.Add("Edit", "Hidden", "6")
            parent := {Edits: Map("period", parentEdit)}
            if count = 2
            {
                spec.BoundField := {Id: "period", Kind: "text", Label: "Example period", Suffix: "seconds",
                    Description: "Example field description below input."}
                spec.Composition := NativeListV2DefaultComposition()
                spec.Composition.ListOrder := ["title", "overview", "shortcuts", "lists", "choice", "field", "actions", "feedback", "footer"]
                spec.Composition.RowActions := ["remove", "edit"]
            }
            editor := NativeListV2Content(variantGui, parent, spec, view, 604)
            if count <= 2
            {
                if !editor.HasOwnProp("ListRows") || editor.ListRows.Length != count || editor.HasOwnProp("Mode")
                    return false
                if count = 2
                {
                    editor.ListRows[1].GetPos(&x1, &y1, &w1, &h1)
                    editor.ListRows[2].GetPos(&x2, &y2, &w2, &h2)
                    if x1 != x2 || y1 + h1 >= y2 || editor.BoundEdit.Value != "6"
                        return false
                    editor.BoundEdit.GetPos(, &editY, , &editH)
                    editor.Buttons["add"].GetPos(, &addY)
                    if editY + editH > addY || editor.RowActions[1] != "remove" || editor.RowActions[2] != "edit"
                        return false
                    descriptionFound := false
                    for control in variantGui
                        if control.Type = "Text" && StrReplace(control.Text, Chr(10), " ") = spec.BoundField.Description
                        {
                            control.GetPos(&descX, &descY)
                            descriptionFound := descX = x1 && descY >= editY + editH
                        }
                    if !descriptionFound
                        return false
                    editor.BoundEdit.Value := "9"
                    if parentEdit.Value != "6"
                        return false
                }
                NativeListV2SelectList(editor, count)
            }
            else
            {
                if !editor.HasOwnProp("Mode") || editor.HasOwnProp("ListRows")
                    return false
                editor.Mode.Choose(count)
                NativeListV2ModeSwitch(editor)
            }
            NativeListV2Choose(editor, 5), NativeListV2Action(editor, "add")
            if editor.Lists[count].Length != 1 || editor.Lists[count][1].Kind != "fixed"
                return false
            for index, rows in editor.Lists
                if index != count && rows.Length
                    return false
        }
        finally
        {
            if IsObject(editor)
            {
                editor.Closed := true
                if editor.HasOwnProp("ScrollBars")
                    for bar in editor.ScrollBars
                        NativeListScrollClose(bar)
                if editor.HasOwnProp("ScrollBars")
                    editor.ScrollBars := []
            }
            DestroyScaledMenu(variantGui)
        }
    }
    return true
}

CheckNativeListV2ModalClose(owner, spec, view)
{
    parent := {Gui: owner, ListEditor: 0}
    popup := CreateGoldNativePrompt(owner, "Native list close fixture", 660, 620)
    try
    {
        parent.ListEditor := NativeListV2Content(popup, parent, spec, view, 604, 0, CTCloseTrainerActionList.Bind(parent))
        editor := parent.ListEditor
        if !AttachNativeListV2Drag(editor) || !NativeListV2AttachControls(editor)
            return false
        editor.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", owner.Hwnd)
        DllCall("EnableWindow", "Ptr", owner.Hwnd, "Int", 0)
        popup.NativePromptHeight := editor.Height
        popup.NativePromptBackground.Move(, , , editor.Height - 4)
        ; Use the real gold prompt backdrop, not only an isolated memory DC.
        ; Overflow both lists without mutating the caller's view data.
        editor.Lists := [editor.Lists[1].Clone(), editor.Lists[2].Clone()]
        for index, items in editor.Lists
            Loop 18
                items.Push({Id: index * 100 + A_Index, Kind: "fixed", Name: "", Value: "", Numeric: ""})
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(popup.NativePromptBackdrop,
            popup.NativePromptWidth, popup.NativePromptHeight))
        ScaleOwnedMenuContent(popup, scale)
        NativeListV2SetItemHeights(editor)
        NativeListV2RefreshAll(editor)
        ShowGoldNativePrompt(popup, scale)
        for bar in editor.ScrollBars
        {
            if bar.Page.MaxOffset <= 1 || !NativeListScrollVisibleProbe(bar)
                throw Error("Gold prompt scrollbar is not visible on the desktop.")
            bar.Page.Offset := bar.Page.MaxOffset
            NativeListScrollApply(bar)
            if !NativeListScrollVisibleProbe(bar)
                throw Error("Gold prompt scrollbar did not repaint at the final offset.")
        }
        popupHwnd := popup.Hwnd, backdropHwnd := popup.NativePromptBackdrop.Hwnd
        if !NativeListV2InvokeOwner(editor, "cancel")
            return false
        return !IsObject(parent.ListEditor)
            && !DllCall("IsWindow", "Ptr", popupHwnd)
            && !DllCall("IsWindow", "Ptr", backdropHwnd)
            && DllCall("IsWindowEnabled", "Ptr", owner.Hwnd)
            && DllCall("IsWindowVisible", "Ptr", owner.Hwnd)
            && !DllCall("IsIconic", "Ptr", owner.Hwnd)
    }
    finally
    {
        if IsObject(parent.ListEditor)
            CTCloseTrainerActionList(parent)
        else
            try CloseGoldNativePrompt(popup)
    }
}

; Exercise the actual installed parent subclass through synchronous
; WM_DRAWITEM, including when script message monitors cannot interrupt.
CheckNativeListV2Paint(editor)
{
    if DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x018B,
        "Ptr", 0, "Ptr", 0, "Int") != editor.Lists[editor.Index].Length
        return false
    return NativeListV2PaintProbe(editor, editor.Rows, 2, 0, 1, DllCall("GetSysColor", "Int", 13, "UInt"))
        && NativeListV2PaintProbe(editor, editor.Rows, 2, 1, 0, 0x121C24)
        && NativeListV2PaintProbe(editor, editor.Choice, 3, 0, 0, 0x9DC9E0)
}

NativeListV2PaintProbe(editor, control, kind, itemIndex, state, background)
{
    width := 280, height := kind = 2 ? editor.RowHeight : editor.ChoiceHeight
    sourceDC := DllCall("user32\GetDC", "Ptr", control.Hwnd, "Ptr")
    memoryDC := 0, bitmap := 0, oldBitmap := 0
    if !sourceDC
        return false
    try
    {
        memoryDC := DllCall("gdi32\CreateCompatibleDC", "Ptr", sourceDC, "Ptr")
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", sourceDC, "Int", width, "Int", height, "Ptr")
        if !memoryDC || !bitmap
            return false
        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", bitmap, "Ptr")
        if !oldBitmap || oldBitmap = -1
            return false
        if !DllCall("gdi32\PatBlt", "Ptr", memoryDC, "Int", 0, "Int", 0,
            "Int", width, "Int", height, "UInt", 0xFF0062, "Int")
            return false
        item := Buffer(A_PtrSize = 8 ? 64 : 48, 0)
        id := DllCall("user32\GetDlgCtrlID", "Ptr", control.Hwnd, "Int")
        NumPut("UInt", kind, "UInt", id, "UInt", itemIndex, "UInt", 1, "UInt", state, item)
        NumPut("Ptr", control.Hwnd, item, A_PtrSize = 8 ? 24 : 20)
        NumPut("Ptr", memoryDC, item, A_PtrSize = 8 ? 32 : 24)
        NumPut("Int", 0, "Int", 0, "Int", width, "Int", height, item, A_PtrSize = 8 ? 40 : 28)
        previousCritical := A_IsCritical
        Critical("On")
        try result := DllCall("user32\SendMessageW", "Ptr", editor.Gui.Hwnd, "UInt", 0x002B,
            "Ptr", id, "Ptr", item, "Ptr")
        finally Critical(previousCritical)
        if result != 1 || DllCall("gdi32\GetPixel", "Ptr", memoryDC, "Int", 1, "Int", height - 2, "UInt") != background
            return false
        ; Background-only drawing is insufficient: check real caption ink
        ; in the text lane, excluding the inline action icons.
        Loop Min(180, width - height * 2 - 8)
        {
            x := A_Index + 5
            Loop height - 2
            {
                pixel := DllCall("gdi32\GetPixel", "Ptr", memoryDC, "Int", x, "Int", A_Index, "UInt")
                if pixel != background && pixel != 0xFFFFFFFF
                    return true
            }
        }
        return false
    }
    finally
    {
        if oldBitmap && oldBitmap != -1
            DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", oldBitmap)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        if memoryDC
            DllCall("gdi32\DeleteDC", "Ptr", memoryDC)
        DllCall("user32\ReleaseDC", "Ptr", control.Hwnd, "Ptr", sourceDC)
    }
}

CheckNativeMacroPanelLayouts()
{
    folder := A_Temp "\tes3np-layout-check-" NewLauncherFileId()
    try
    {
        DirCreate(folder)
        IniWrite("1", folder "\macro.ini", "Macro", "PanelProtocol")
        basePath := folder "\panel.ini", altPath := folder "\panel-detail.ini"
        for path in [basePath, altPath]
        {
            IniWrite("1", path, "Panel", "Fields")
            IniWrite(path = basePath ? "selection" : "title", path, "Field1", "Id")
            IniWrite("Value", path, "Field1", "Label")
        }
        IniWrite("detail", basePath, "Panel", "Layouts")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || !spec.HasOwnProp("Layouts") || spec.Layouts.Count != 1
            || spec.Fields[1].Id != "selection" || spec.Layouts["detail"].Fields[1].Id != "title"
            return false
        link := {Folder: folder, PanelSpec: spec, PanelSerial: 2}
        path := folder "\panel-view.ini"
        IniWrite("2", path, "Panel", "Ack")
        IniWrite("Ready", path, "Panel", "Status")
        IniWrite("", path, "Panel", "Message")
        IniWrite("detail", path, "Panel", "Layout")
        IniWrite("Edit item", path, "Panel", "Title")
        IniWrite("Item", path, "Values", "title")
        view := ReadNativeMacroPanelView(link)
        if !IsObject(view) || view.Layout != "detail" || view.Title != "Edit item"
            || view.Spec != spec.Layouts["detail"] || view.Values["title"] != "Item"
            return false
        captured := ReadNativeMacroPanelSnapshot(path)
        IniWrite("../detail", path, "Panel", "Layout")
        if IsObject(ReadNativeMacroPanelView(link))
            return false
        next := path ".next"
        FileCopy(path, next)
        IniWrite("main", next, "Panel", "Layout")
        IniWrite("1", next, "Values", "selection")
        FileMove(next, path, 1)
        previous := ParseNativeMacroPanelSnapshot(captured, link)
        view := ReadNativeMacroPanelView(link)
        if !IsObject(previous) || previous.Layout != "detail" || previous.Title != "Edit item"
            || previous.Spec != spec.Layouts["detail"] || previous.Values["title"] != "Item"
            || !IsObject(view) || view.Layout != "main" || view.Spec != spec || view.Values["selection"] != "1"
            return false
        IniWrite("detail,detail", basePath, "Panel", "Layouts")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("detail", basePath, "Panel", "Layouts")
        if NativeMacroListLaunchArguments(spec) != ""
            return false
        IniWrite("1", altPath, "Panel", "Buttons")
        IniWrite("list", altPath, "Button1", "Id")
        IniWrite("List", altPath, "Button1", "Caption")
        IniWrite("2", altPath, "ListEditor", "Protocol")
        IniWrite("list", altPath, "ListEditor", "Button")
        IniWrite("List", altPath, "ListEditor", "Title")
        IniWrite("1", altPath, "ListEditor", "Lists")
        IniWrite("Items", altPath, "ListEditor", "List1")
        IniWrite("1", altPath, "ListEditor", "NumericProperties")
        IniWrite("1", altPath, "ListEditor", "RouteTiming")
        IniWrite("1", altPath, "ListEditor", "RouteSubset")
        spec := ReadNativeMacroPanelSpec(folder)
        expected := " --tes3np-list-numeric-v1 --tes3np-list-route-timing-v1 --tes3np-list-route-subset-v1 --tes3np-list-editor-v2"
        if !IsObject(spec) || NativeMacroListEditorEnabled(spec)
            || NativeMacroListLaunchArguments(spec) != expected
            || NativeMacroListLaunchArguments(spec.Layouts["detail"]) != expected
            return false
        IniWrite("Example overview", altPath, "ListEditor", "Description")
        IniWrite("Example shortcut help", altPath, "ListEditor", "ShortcutDescription")
        IniWrite("Second shortcut help", altPath, "ListEditor", "ShortcutDescription2")
        IniWrite("Example list help", altPath, "ListEditor", "List1Description")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Layouts["detail"].ListEditor.Description != "Example overview"
            || spec.Layouts["detail"].ListEditor.ShortcutDescription != "Example shortcut help"
            || spec.Layouts["detail"].ListEditor.ShortcutDescription2 != "Second shortcut help"
            || spec.Layouts["detail"].ListEditor.ListDescriptions[1] != "Example list help"
            || NativeMacroListLaunchArguments(spec) != expected
            return false
        oversized := ""
        Loop 257
            oversized .= "x"
        IniWrite(oversized, altPath, "ListEditor", "List1Description")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(altPath, "ListEditor", "Description")
        IniDelete(altPath, "ListEditor", "List1Description")
        IniDelete(altPath, "ListEditor", "ShortcutDescription")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(altPath, "ListEditor", "ShortcutDescription2")
        contentFields := Map("ContentVersion", "1", "ActionButtons", "add,duplicate", "FooterButtons", "apply,cancel",
            "Caption_add", "Insert", "Caption_duplicate", "Copy", "Caption_apply", "Keep", "Caption_cancel", "Back",
            "FocusCaption", "Selected group", "BusyCloseCaption", "Dismiss", "ActionAlignment", "left", "FooterAlignment", "center",
            "WideWidth", "1000", "NarrowWidth", "660", "ColumnThreshold", "800", "WideRows", "7", "NarrowRows", "4")
        for key, value in contentFields
            IniWrite(value, altPath, "ListEditor", key)
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Layouts["detail"].ListEditor.Content.Actions[1][2] != "Insert"
            || spec.Layouts["detail"].ListEditor.Content.CancelCaption != "Back"
            || spec.Layouts["detail"].ListEditor.Content.WideRows != 7
            || NativeMacroListLaunchArguments(spec) != expected
            return false
        IniWrite("Item Controls", altPath, "ListEditor", "ControlsHeading")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("center", altPath, "ListEditor", "ContentAlignment")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Layouts["detail"].ListEditor.Content.ControlsHeading != "Item Controls"
            return false
        IniDelete(altPath, "ListEditor", "ControlsHeading")
        IniDelete(altPath, "ListEditor", "ContentAlignment")
        for invalid in ["add,add", "execute", "add,unknown"]
        {
            IniWrite(invalid, altPath, "ListEditor", "ActionButtons")
            if IsObject(ReadNativeMacroPanelSpec(folder))
                return false
        }
        IniWrite("add,duplicate", altPath, "ListEditor", "ActionButtons")
        IniWrite("apply", altPath, "ListEditor", "FooterButtons")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        for key, value in contentFields
            IniDelete(altPath, "ListEditor", key)
        bodyPath := folder "\body-detail.ini"
        IniWrite("1", bodyPath, "Body", "Controls")
        IniWrite("field", bodyPath, "Control1", "Type")
        IniWrite("title", bodyPath, "Control1", "Field")
        section := "ListPropertyEditor"
        propertyContent := NativeListV2DefaultPropertyContent()
        for key, value in propertyContent.Copy
            IniWrite(value, bodyPath, section, key)
        IniWrite("1", bodyPath, section, "Version")
        IniWrite("route-down,route-up,edit-step", bodyPath, section, "RouteOrder")
        IniWrite("cancel,ok", bodyPath, section, "FooterOrder")
        IniWrite("Adjust item", bodyPath, section, "Title")
        IniWrite("Keep item", bodyPath, section, "Apply")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || !spec.Layouts["detail"].ListEditor.HasOwnProp("PropertyContent")
            return false
        declared := spec.Layouts["detail"].ListEditor.PropertyContent
        if declared.Copy["Title"] != "Adjust item" || declared.Copy["Apply"] != "Keep item"
            || declared.RouteOrder[1] != "route-down" || declared.FooterOrder[1] != "cancel"
            || NativeMacroListLaunchArguments(spec) != expected
            return false
        definitions := NativeListV2PropertyButtons(declared, declared.RouteOrder, false)
        if definitions.Length != 2 || definitions[1][1] != "route-down" || definitions[2][1] != "route-up"
            return false
        for invalid in ["route-up,route-up,edit-step", "route-up,route-down,execute", "route-up,route-down"]
        {
            IniWrite(invalid, bodyPath, section, "RouteOrder")
            if IsObject(ReadNativeMacroPanelSpec(folder))
                return false
        }
        IniWrite("route-down,route-up,edit-step", bodyPath, section, "RouteOrder")
        IniWrite("cancel,cancel", bodyPath, section, "FooterOrder")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("cancel,ok", bodyPath, section, "FooterOrder")
        IniWrite("2", bodyPath, section, "Version")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(bodyPath, section, "Version")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("1", bodyPath, section, "Version")
        IniDelete(bodyPath, section, "Apply")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        oversized := ""
        Loop 49
            oversized .= "x"
        IniWrite(oversized, bodyPath, section, "Apply")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("Keep item", bodyPath, section, "Apply")
        composition := NativeListV2DefaultComposition()
        compositionSection := "ListModalComposition"
        IniWrite("1", bodyPath, compositionSection, "Version")
        for key, value in composition.Copy
            IniWrite(value, bodyPath, compositionSection, key)
        for key in ["ListOrder", "PropertyOrder", "DetailOrder", "DetailFooter", "RowActions"]
        {
            orderText := ""
            for item in composition.%key%
                orderText .= (orderText = "" ? "" : ",") item
            IniWrite(orderText, bodyPath, compositionSection, key)
        }
        ; A complete declaration requires both pre-existing content contracts.
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        for key, value in contentFields
            IniWrite(value, altPath, "ListEditor", key)
        IniWrite("Adjust value", bodyPath, compositionSection, "DetailTitle")
        IniWrite("cancel,ok", bodyPath, compositionSection, "DetailFooter")
        IniWrite("remove,edit", bodyPath, compositionSection, "RowActions")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || !spec.Layouts["detail"].ListEditor.HasOwnProp("Composition")
            return false
        declaredComposition := spec.Layouts["detail"].ListEditor.Composition
        if declaredComposition.Copy["DetailTitle"] != "Adjust value"
            || declaredComposition.DetailFooter[1] != "cancel" || declaredComposition.RowActions[1] != "remove"
            || NativeMacroListLaunchArguments(spec) != expected
            return false
        for invalid in ["edit,edit", "edit,execute", "edit"]
        {
            IniWrite(invalid, bodyPath, compositionSection, "RowActions")
            if IsObject(ReadNativeMacroPanelSpec(folder))
                return false
        }
        IniWrite("remove,edit", bodyPath, compositionSection, "RowActions")
        IniWrite("title,overview,shortcuts,choice,lists,actions,field,feedback,footer", bodyPath, compositionSection, "ListOrder")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("title,overview,shortcuts,lists,choice,field,actions,feedback,footer", bodyPath, compositionSection, "ListOrder")
        IniWrite("title,context,label,default,input,restore,feedback,execute", bodyPath, compositionSection, "DetailOrder")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("title,context,label,default,input,restore,feedback,footer", bodyPath, compositionSection, "DetailOrder")
        IniWrite("2", bodyPath, compositionSection, "Version")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("1", bodyPath, compositionSection, "Version")
        IniDelete(bodyPath, compositionSection, "DetailApply")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniWrite("Apply", bodyPath, compositionSection, "DetailApply")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec)
            return false
        IniDelete(bodyPath, compositionSection)
        for key, value in contentFields
            IniDelete(altPath, "ListEditor", key)
        oversized := ""
        Loop 8193
            oversized .= "x"
        FileAppend(oversized, bodyPath, "UTF-16")
        if FileGetSize(bodyPath) <= 16384 || IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        FileDelete(bodyPath)
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Layouts["detail"].ListEditor.HasOwnProp("PropertyContent")
            return false
        IniWrite("title", altPath, "ListEditor", "Field")
        IniWrite("Example help", altPath, "ListEditor", "FieldDescription")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || spec.Layouts["detail"].ListEditor.BoundField.Id != "title"
            || !spec.Layouts["detail"].Fields[1].ListEditorField
            || spec.Layouts["detail"].ListEditor.BoundField.Description != "Example help"
            return false
        IniWrite("missing", altPath, "ListEditor", "Field")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(altPath, "ListEditor", "Field")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(altPath, "ListEditor", "FieldDescription")
        ; Conflicting capabilities across views must fail package parsing.
        IniWrite("1", basePath, "Panel", "Buttons")
        IniWrite("list", basePath, "Button1", "Id")
        IniWrite("List", basePath, "Button1", "Caption")
        IniWrite("1", basePath, "ListEditor", "Protocol")
        IniWrite("list", basePath, "ListEditor", "Button")
        IniWrite("List", basePath, "ListEditor", "Title")
        IniWrite("1", basePath, "ListEditor", "Lists")
        IniWrite("Items", basePath, "ListEditor", "List1")
        if IsObject(ReadNativeMacroPanelSpec(folder))
            return false
        IniDelete(basePath, "ListEditor")
        IniDelete(basePath, "Panel", "Buttons")
        IniDelete(basePath, "Button1")
        IniWrite("event-grid", altPath, "Field1", "Type")
        IniWrite("3", altPath, "Field1", "Slots")
        IniWrite("1", altPath, "Field1", "Columns")
        IniWrite("rows", altPath, "Field1", "Style")
        spec := ReadNativeMacroPanelSpec(folder)
        if !IsObject(spec) || !spec.Layouts["detail"].Fields[1].RowStyle
            return false
        IniWrite("2", altPath, "Field1", "Columns")
        return !IsObject(ReadNativeMacroPanelSpec(folder))
    }
    catch
        return false
    finally
        try DirDelete(folder, true)
}

CheckOfficialExtensionCatalogContracts()
{
    global MacroItems, MacroRoot, OfficialExtensionCatalog
    root := A_Temp "\tes3np-extension-catalog-check-" NewLauncherFileId()
    savedItems := MacroItems, savedRoot := MacroRoot, savedState := OfficialExtensionCatalog
    try
    {
        if !OfficialRevisionNewer(9, 10) || OfficialRevisionNewer(1, 1)
            || OfficialRevisionNewer(2, 1) || OfficialRevisionNewer(1, "01")
            || OfficialRevisionValid(0) || OfficialRevisionValid(-1) || OfficialRevisionValid("1.5")
            || OfficialRevisionValid(2147483648) || !OfficialRevisionValid(2147483647)
            || OfficialExtensionIdValid("../example") || OfficialExtensionFileValid(".tes3np-package.ini")
            || OfficialExtensionFileValid("settings.ini") || OfficialExtensionFileValid("CON.txt")
            return false
        live := {Entries: [], Loaded: false, Snapshot: "", Error: "", Dirty: false, Open: false}
        ApplyOfficialCatalogSnapshot(live, [], "empty")
        if !live.Loaded || !live.Dirty || live.Open || live.Entries.Length
            return false
        first := {Id: "fixture", Revision: 1}
        ApplyOfficialCatalogSnapshot(live, [first], "revision-one")
        live.Dirty := false
        ApplyOfficialCatalogSnapshot(live, [first.Clone()], "revision-one")
        if live.Dirty || live.Entries[1] != first
            return false
        SetOfficialCatalogFailure(live)
        if !live.Dirty || !live.Loaded || live.Entries[1] != first
            return false
        live.Dirty := false
        ApplyOfficialCatalogSnapshot(live, [first.Clone()], "revision-one")
        if !live.Dirty || live.Error != "" || live.Entries[1] != first
            return false
        second := {Id: "fixture", Revision: 2}
        ApplyOfficialCatalogSnapshot(live, [second], "revision-two")
        if live.Entries[1] != second || !live.Dirty || live.Open
            return false
        DirCreate(root)
        MacroRoot := root
        OfficialExtensionCatalog := {Entries: [], Loaded: true, Error: "", Job: 0,
            LastAttempt: 0, Open: false, Queue: [], RecoveryPending: false, BlockedFolders: Map()}
        leaf := "package-20261210000000-" NewLauncherFileId()
        target := root "\" leaf
        manual := root "\manual"
        DirCreate(target), DirCreate(manual)
        FileAppend("old", target "\example.ahk", "UTF-8-RAW")
        FileAppend("[Macro]" Chr(10) "Entry=example.ahk", target "\macro.ini", "UTF-8-RAW")
        FileAppend("saved", target "\settings.ini", "UTF-8-RAW")
        DirCreate(target "\data")
        FileAppend("trainer", target "\data\saved.txt", "UTF-8-RAW")
        files := []
        for name in ["example.ahk", "macro.ini"]
            files.Push({Path: name, Bytes: FileGetSize(target "\" name), Sha256: SHA256File(target "\" name)})
        entry := {Id: "example", Name: "Example Trainer", Description: "Custom training actions.",
            Revision: 1, MinimumLauncher: "0.1.22-alpha", Sha256: Format("{:064x}", 1), Files: files}
        newer := entry.Clone(), newer.Revision := 2, newer.Sha256 := Format("{:064x}", 2)
        IniWrite("Example Trainer", manual "\.tes3np-package.ini", "Macro", "Name")
        IniWrite("example", manual "\macro.ini", "Official", "Id")
        IniWrite("99", manual "\macro.ini", "Official", "Revision")
        IniWrite("developer-label", manual "\macro.ini", "Macro", "Version")
        if IsObject(ReadOfficialPackageIdentity(manual))
            return false
        WriteOfficialPackageRegistration(target, entry, "Renamed Trainer", "example.ahk")
        identity := ReadOfficialPackageIdentity(target)
        if !IsObject(identity) || identity.Id != entry.Id || !OfficialPackageMatches(target, identity)
            || IniRead(target "\.tes3np-package.ini", "Macro", "Name", "") != "Renamed Trainer"
            return false
        MacroItems := [{Name: "Example Trainer", Folder: manual, Official: 0},
            {Name: "Renamed Trainer", Folder: target, Official: identity}]
        OfficialExtensionCatalog.Entries := [newer]
        if FindOfficialExtension("example") != MacroItems[2] || !HasOfficialExtensionUpdates()
            || FilterOfficialCatalog([entry], "trainer custom").Length != 1
            || FilterOfficialCatalog([entry], "missing").Length
            return false
        MacroItems.Push(MacroItems[2].Clone())
        if FindOfficialExtension("example") != -1 || HasOfficialExtensionUpdates()
            return false
        MacroItems.Pop()
        ; A repeated or older revision never becomes an available update.
        OfficialExtensionCatalog.Entries := [entry]
        if HasOfficialExtensionUpdates()
            return false
        older := entry.Clone(), older.Revision := 1, older.Sha256 := Format("{:064x}", 3)
        OfficialExtensionCatalog.Entries := [older]
        if HasOfficialExtensionUpdates()
            return false
        OfficialExtensionCatalog.Entries := [newer]
        ; Prepare a complete replacement while the old folder stays intact.
        stage := root "\import-20261210000000-" NewLauncherFileId()
        replacement := stage "\package"
        DirCreate(replacement)
        FileAppend("new", replacement "\example.ahk", "UTF-8-RAW")
        FileCopy(target "\macro.ini", replacement "\macro.ini")
        newer.Files := []
        for name in ["example.ahk", "macro.ini"]
            newer.Files.Push({Path: name, Bytes: FileGetSize(replacement "\" name), Sha256: SHA256File(replacement "\" name)})
        known := Map("example.ahk", true, "macro.ini", true)
        visited := 0, bytes := 0
        CopyOfficialExtensionExtras(target, replacement, known, &visited, &bytes)
        WriteOfficialPackageRegistration(replacement, newer, "Renamed Trainer", "example.ahk")
        if OfficialExtensionExtrasSnapshot(target, identity) != OfficialExtensionExtrasSnapshot(replacement, newer)
            || !OfficialPackageMatches(target, identity) || !OfficialPackageMatches(replacement, newer)
            return false
        ; Exercise interruption before the new directory has been moved.
        journal := stage "\.tes3np-update-journal.ini"
        IniWrite(leaf, journal, "Update", "Target")
        IniWrite(entry.Id, journal, "Update", "Id")
        IniWrite(entry.Revision, journal, "Update", "OldRevision")
        IniWrite(newer.Revision, journal, "Update", "NewRevision")
        IniWrite(entry.Sha256, journal, "Update", "OldSha")
        IniWrite(newer.Sha256, journal, "Update", "NewSha")
        DirMove(target, stage "\backup")
        IniWrite(Format("{:064x}", 9), journal, "Update", "OldSha")
        if RecoverOfficialExtensionStage(stage) || !DirExist(stage "\backup") || DirExist(target)
            return false
        IniWrite(entry.Sha256, journal, "Update", "OldSha")
        if !RecoverOfficialExtensionStage(stage) || DirExist(stage)
            || !OfficialPackageMatches(target, identity) || FileRead(target "\settings.ini") != "saved"
            return false
        ; Complete swap with unchanged extras, then recover/finish cleanup.
        stage := root "\import-20261210000001-" NewLauncherFileId()
        replacement := stage "\package"
        DirCreate(replacement)
        FileAppend("new", replacement "\example.ahk", "UTF-8-RAW")
        FileCopy(target "\macro.ini", replacement "\macro.ini")
        visited := 0, bytes := 0
        CopyOfficialExtensionExtras(target, replacement, known, &visited, &bytes)
        WriteOfficialPackageRegistration(replacement, newer, "Renamed Trainer", "example.ahk")
        journal := stage "\.tes3np-update-journal.ini"
        IniWrite(leaf, journal, "Update", "Target")
        IniWrite(entry.Id, journal, "Update", "Id")
        IniWrite(entry.Revision, journal, "Update", "OldRevision")
        IniWrite(newer.Revision, journal, "Update", "NewRevision")
        IniWrite(entry.Sha256, journal, "Update", "OldSha")
        IniWrite(newer.Sha256, journal, "Update", "NewSha")
        DirMove(target, stage "\backup")
        DirMove(replacement, target)
        ; A changed user-data file must retain the old folder for recovery.
        FileAppend("changed", target "\settings.ini", "UTF-8-RAW")
        if RecoverOfficialExtensionStage(stage) || !DirExist(stage "\backup")
            return false
        FileDelete(target "\settings.ini")
        FileAppend("saved", target "\settings.ini", "UTF-8-RAW")
        if !RecoverOfficialExtensionStage(stage) || DirExist(stage)
            || !OfficialPackageMatches(target, newer) || FileRead(target "\data\saved.txt") != "trainer"
            return false
        final := ReadOfficialPackageIdentity(target)
        return IsObject(final) && final.Revision = newer.Revision
            && IniRead(target "\.tes3np-package.ini", "Macro", "Name", "") = "Renamed Trainer"
    }
    catch
        return false
    finally
    {
        MacroItems := savedItems, MacroRoot := savedRoot, OfficialExtensionCatalog := savedState
        try DirDelete(root, true)
    }
}

CheckOfficialCatalogBookLayout()
{
    global CharacterPage, MacroBookControls, MacroItems, MacroImport, OfficialExtensionCatalog, MacroBookRows
    global LaunchSettingsHeading, AccessibilityTextSize, LauncherMorrowindFont, LauncherGui, Profiles, ButtonPaint, MacroRoot
    savedRoot := MacroRoot
    root := A_Temp "\tes3np-catalog-layout-data-" NewLauncherFileId()
    savedRows := IsSet(MacroBookRows) ? MacroBookRows : []
    savedPage := CharacterPage, savedControls := MacroBookControls, savedItems := MacroItems
    savedImport := MacroImport, savedState := OfficialExtensionCatalog
    savedEditor := IsSet(LaunchSettingsHeading) ? LaunchSettingsHeading : 0
    savedMode := AccessibilityTextSize, savedOwner := LauncherGui, savedProfiles := Profiles
    InitButtonPainter()
    savedImage := ButtonPaint.BookExtended
    ButtonPaint.BookExtended := 0
    try
    {
        MacroRoot := root
        DirCreate(root "\official")
        FileAppend("[Macro]" Chr(10) "Name=Fixture", root "\official\.tes3np-package.ini", "UTF-8-RAW")
        FileAppend("[Macro]" Chr(10) "DataProtocol=1" Chr(10) "[Data]" Chr(10) "Family=fixture" Chr(10) "Files=settings.ini",
            root "\official\macro.ini", "UTF-8-RAW")
        for mode in ["Normal", "Large", "Extra Large"]
        {
            AccessibilityTextSize := mode
            owner := CreateAccessibleLayoutGui("-Caption -Border")
            page := CreateAccessibleLayoutGui("-Caption -Border +Owner" owner.Hwnd)
            try
            {
                LauncherGui := owner, CharacterPage := page, Profiles := []
                MacroItems := [], MacroImport := 0
                owner.Show("Hide x0 y0 w480 h360")
                page.BookExtra := 0, page.BookCharacterExtra := 0, page.BookMacroExtra := 0
                page.BookFaceArtworkRevision := 0
                page.BookLayoutFixtureWorkArea := {Width: Round(2400 * A_ScreenDPI / 96), Height: Round(1500 * A_ScreenDPI / 96)}
                page.BookBackground := page.Add("Picture", "x0 y0 w960 h650", GetBookSmokeArtworkPath())
                SetAccessibleTextFont(page, "s19 Norm c241408", LauncherMorrowindFont)
                heading := page.Add("Text", "x525 y45 w355 h30 Center BackgroundTrans", "Extensions")
                SetAccessibleTextFont(page, "s11 Norm c241408", LauncherMorrowindFont)
                copy := page.Add("Text", "x525 y80 w355 h48 +Wrap BackgroundTrans",
                    "Extensions are small programs that enhance the launcher's functionality and improve your productivity in-game. Visit the Extension Browser to browse and install officially supported extensions directly from the launcher.")
                LaunchSettingsHeading := page.Add("Text", "Hidden", "")
                MacroBookControls := [heading, copy]
                page.BookCloseButton := AddStyledButton(page, 795, 575, 90, 30, "Close", (*) => 0)
                BuildOfficialCatalogControls(page)
                entry := {Id: "example", Name: "Example Trainer", Description: "Create and run custom training routines with configurable actions, hotkeys, and timing, alongside automatic crash recovery and an in-game activity overlay.",
                    Revision: 1, MinimumLauncher: "0.1.22-alpha"}
                OfficialExtensionCatalog := {Entries: [entry], Loaded: true, Error: "", Job: 0,
                    LastAttempt: 0, Open: false, Queue: [], RecoveryPending: false, BlockedFolders: Map()}
                page.ExtensionBrowseActive := true
                SetOfficialCatalogTabs(page, true)
                for scale in [1.0, 0.5, 1.0]
                {
                    ScaleOwnedMenuContent(page, scale)
                    RefreshOfficialCatalogView()
                    view := page.CatalogView
                    copy.GetPos(, &copyY, , &copyH)
                    page.ExtensionTabs[1].GetPos(, &tabY, , &tabH)
                    page.ExtensionTabs[2].GetPos(, &secondY, , &secondH)
                    view.Search.GetPos(, &searchY, , &searchH)
                    geometry := BookSearchEditGeometry(view.Search.Hwnd)
                    if !IsObject(geometry) || geometry.Left < Round(geometry.Width * 30 / 355)
                        || geometry.Right >= geometry.Width || geometry.Top <= 0 || geometry.Bottom >= geometry.Height
                        throw Error("Search edit is not inset within its non-client frame.")
                    CheckBookSearchFramePixels(page, view.Search)
                    if mode = "Normal" && scale = 0.5
                        CheckBookSearchDesktop(owner, page, view)
                    row := view.Rows[1]
                    row.Name.GetPos(, &nameY, , &nameH)
                    row.Description.GetPos(, &descriptionY, &descriptionW, &descriptionH)
                    row.Action.GetPos(, &installY, , &installH)
                    row.Details.GetPos(&linkX, &linkY, &linkW, &linkH)
                    if linkY + linkH > installY || linkX + linkW > BookS(880)
                        throw Error("Catalog inline description link overlaps the action row.")
                    if row.Tail.Visible
                    {
                        row.Tail.GetPos(&tailX, &tailY, &tailW, &tailH)
                        if tailX + tailW > linkX || tailY != linkY
                            throw Error("Catalog inline link overlaps its text.")
                    }
                    page.BookCloseButton.GetPos(, &footerY)
                    browserTab := page.ExtensionTabs[2]
                    browserTab.GetPos(, , &browserWidth)
                    browserExtent := MeasureAccessibleSingleLineText(browserTab, "Extension Browser")
                    browserFace := ButtonFaces[browserTab.Hwnd]
                    if browserTab.Text != "Extension Browser"
                        || (browserFace.HasOwnProp("Text") && browserFace.Text != "Extension Browser")
                        || browserWidth < browserExtent.Width || secondH < browserExtent.Height
                        throw Error("Extension Browser caption clips or differs from the approved text.")
                    if (mode = "Normal" && copyY != BookS(80))
                        || copyH < MeasureAccessibleWrappedText(copy, copy.Text, BookS(351)) + BookS(4)
                        || tabY < copyY + copyH || searchY < Max(tabY + tabH, secondY + secondH)
                        || nameY < searchY + searchH || descriptionY < nameY + nameH
                        || installY < descriptionY + descriptionH || installY + installH >= footerY
                        || descriptionH < MeasureAccessibleWrappedText(row.Description, row.Description.Text, descriptionW - BookS(4))
                        || !row.Details.Visible || row.Details.Text != "Show more"
                        || !InStr(row.Description.Text (row.Tail.Visible ? row.Tail.Text : ""), "...") || row.ImportData.Visible
                        || !IsObject(row.Entry) || row.Entry.Id != entry.Id
                        || row.Action.Text != "Install" || !row.Action.Visible
                        || page.InstalledExtensionSearch.Visible
                        throw Error("Official extension catalog controls overlapped or clipped.")
                }
                ; The subtle link expands the same row; short descriptions have no disclosure.
                if mode = "Normal"
                {
                    ToggleOfficialCatalogDescription(1)
                    if row.Details.Text != "Show less" || InStr(row.Description.Text (row.Tail.Visible ? row.Tail.Text : ""), "...")
                        throw Error("Catalog description did not expand.")
                    ToggleOfficialCatalogDescription(1)
                    if row.Details.Text != "Show more" || !InStr(row.Description.Text (row.Tail.Visible ? row.Tail.Text : ""), "...")
                        throw Error("Catalog description did not collapse.")
                }
                if OfficialCatalogDescriptionText("Short description.", false).Link != ""
                    throw Error("Short catalog description gained a disclosure link.")
                ; Only a launcher-owned official identity can be uninstalled from Browse.
                manual := {Name: entry.Name, Folder: "manual", ProcessHandle: 0}
                MacroItems := [manual]
                RefreshOfficialCatalogView()
                if row.Action.Text != "Install"
                    throw Error("Manual name match changed catalog install action.")
                official := {Name: "Renamed", Folder: root "\official", ProcessHandle: 0, Official: {Id: entry.Id}}
                MacroItems.Push(official)
                RefreshOfficialCatalogView()
                if row.Action.Text != "Uninstall" || !row.Action.Enabled
                    || OfficialCatalogRowAction(entry).Item != official || !row.ImportData.Visible || !row.ImportData.Enabled
                    throw Error("Official registration did not select its exact uninstall and data import targets.")
                row.Action.GetPos(&unX, &unY, &unW, &unH)
                row.ImportData.GetPos(&imX, &imY, &imW, &imH)
                page.BookCloseButton.GetPos(, &footerY)
                if (imY = unY && imX < unX + unW) || (imY != unY && imY < unY + unH)
                    || imY + imH >= footerY || imX + imW > BookS(880)
                    throw Error("Existing-data action overlaps the uninstall row or footer.")
                official.Launching := true
                RefreshOfficialCatalogView()
                if row.Action.Enabled || row.ImportData.Enabled
                    throw Error("Catalog uninstall or import allowed launching extension.")
                official.Launching := false
                MacroItems.Push({Name: "Duplicate", Folder: "duplicate", ProcessHandle: 0, Official: {Id: entry.Id}})
                RefreshOfficialCatalogView()
                if row.Action.Enabled || row.ImportData.Visible
                    throw Error("Catalog uninstall or import allowed ambiguous official registration.")
                MacroItems := []
                OfficialExtensionCatalog.Entries := [entry]
                Loop 5
                    OfficialExtensionCatalog.Entries.Push({Id: "extra-" A_Index, Name: "Extra " A_Index,
                        Description: "Example extension.", Revision: 1, MinimumLauncher: "0.1.22-alpha"})
                RefreshOfficialCatalogView()
                if view.Slots < 1 || view.Slots > view.Rows.Length || !view.Next.Visible
                    throw Error("Catalog reusable rows did not paginate.")
                ChangeOfficialCatalogPage(1)
                if view.Offset != view.Slots || !IsObject(view.Rows[1].Entry)
                    || view.Rows[1].Entry != OfficialExtensionCatalog.Entries[view.Offset + 1]
                    throw Error("Catalog page targeted the wrong entry.")
                page.CatalogView.Search.Value := "missing"
                OfficialCatalogSearchChanged()
                for row in view.Rows
                    if IsObject(row.Entry) || row.Action.Visible || row.Tail.Visible || row.Details.Visible || row.ImportData.Visible
                        throw Error("Catalog filtering left a stale row target.")
                if page.CatalogView.Feedback.Text != "No extensions found."
                    || !page.CatalogView.Feedback.Visible
                    || MeasureAccessibleSingleLineText(page.CatalogView.Feedback, "No extensions found.").Height
                        < MeasureAccessibleSingleLineText(copy, "No extensions found.").Height
                    throw Error("Catalog empty-state feedback is missing or undersized.")
                ; Both tabs use the same native frame and independent query values.
                page.ExtensionBrowseActive := false
                for control in page.CatalogControls
                    control.Visible := false
                installedSearch := page.InstalledExtensionSearch
                installedSearch.OnEvent("Change", InstalledExtensionSearchChanged, 0)
                installedSearch.Value := "trainer"
                searchY := PositionOfficialCatalogTabs(page, BookHeadingCopyY(heading, 525, 355, 30, 80),
                    Max(BookS(48), MeasureAccessibleWrappedText(copy, copy.Text, BookS(351)) + BookS(4)))
                bottom := PositionInstalledExtensionSearch(page, searchY)
                installedSearch.GetPos(, &actualY, , &actualH)
                if !installedSearch.Visible || actualY != BookS(searchY)
                    || BookS(bottom) < actualY + actualH
                    || page.CatalogView.Search.Value != "missing"
                    throw Error("Installed search frame placement or tab query state failed.")
                CheckBookSearchFramePixels(page, installedSearch)
                first := {Name: "Other"}
                second := {Name: "Trainer two"}
                third := {Name: "Trainer three"}
                MacroItems := [first, second, third]
                MacroBookRows := [{Item: third, Tick: {Visible: true}}, {Item: second, Tick: {Visible: true}}]
                if MacroBookRowIndex(1) != 3 || MacroBookRowIndex(2) != 2
                    throw Error("Filtered row did not resolve the actual installed item.")
                MacroItems.RemoveAt(1)
                if MacroBookRowIndex(1) != 2
                    throw Error("Filtered row did not follow retained item identity.")
                MacroItems.RemoveAt(2)
                if MacroBookRowIndex(1)
                    throw Error("Removed item remained a valid row target.")
                installedSearch.Value := "unmatched"
                if MacroBookRowIndex(2)
                    throw Error("Search change left a stale installed row target.")
            }
            finally
            {
                if ButtonPaint.BookExtended
                    DllCall("gdiplus\GdipDisposeImage", "Ptr", ButtonPaint.BookExtended)
                ButtonPaint.BookExtended := 0
                DestroyScaledMenu(page)
                owner.Destroy()
            }
        }
    }
    finally
    {
        CharacterPage := savedPage, MacroBookControls := savedControls, MacroItems := savedItems, MacroBookRows := savedRows
        MacroImport := savedImport, OfficialExtensionCatalog := savedState, LaunchSettingsHeading := savedEditor
        AccessibilityTextSize := savedMode, LauncherGui := savedOwner, Profiles := savedProfiles
        ButtonPaint.BookExtended := savedImage
        MacroRoot := savedRoot
        try DeleteLauncherStagingTree(root)
    }
}

BookSearchFrameSamples(geometry)
{
    width := geometry.Width, height := geometry.Height
    scale := width / 355
    return [{X: Round(width / 2), Y: Round(height / 2)}, {X: 0, Y: 0},
        {X: Round(16 * scale), Y: Round(height / 2 - 7.5 * scale)},
        {X: Round(width / 2), Y: Max(1, Round(scale * 1.3))},
        {X: Round(16 * scale), Y: Round(height / 2 - 2 * scale)},
        {X: Round(24 * scale), Y: Round(height / 2 + 6 * scale)}]
}

CheckBookSearchFramePixels(page, edit)
{
    geometry := BookSearchEditGeometry(edit.Hwnd)
    if !IsObject(geometry)
        throw Error("Search edit HWND is unavailable.")
    target := DllCall("GetDC", "Ptr", edit.Hwnd, "Ptr")
    if !target
        throw Error("Search artwork device context is unavailable.")
    dc := 0, bitmap := 0, previous := 0
    samples := BookSearchFrameSamples(geometry)
    try
    {
        dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", target, "Ptr")
        if !dc
            throw Error("Search artwork memory context is unavailable.")
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", target, "Int", geometry.Width,
            "Int", geometry.Height, "Ptr")
        if !bitmap
            throw Error("Search artwork bitmap is unavailable.")
        previous := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !previous || previous = -1 || !PaintBookSearchFrame(edit.Hwnd, dc, page.Hwnd)
            throw Error("Could not render native search artwork.")
        for sample in samples
        {
            sample.Color := DllCall("gdi32\GetPixel", "Ptr", dc, "Int", sample.X, "Int", sample.Y, "UInt")
            if sample.Color = 0xFFFFFFFF
                throw Error("Search artwork sample is unavailable.")
        }
        interior := samples[1].Color
        if interior != 0xA2CEE2 || samples[2].Color = interior
            || SearchFramePixelBrightness(samples[3].Color) >= SearchFramePixelBrightness(interior) - 80
            || SearchFramePixelBrightness(samples[4].Color) >= SearchFramePixelBrightness(interior) - 80
            || SearchFramePixelBrightness(samples[6].Color) >= SearchFramePixelBrightness(interior) - 60
            throw Error("Search frame border, rounded corner, lens or handle was not rendered.")
        return samples
    }
    finally
    {
        if previous && previous != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("gdi32\DeleteDC", "Ptr", dc)
        DllCall("ReleaseDC", "Ptr", edit.Hwnd, "Ptr", target)
    }
}

CheckBookSearchDesktop(owner, page, view)
{
    page.BookBackground.GetPos(, , &w, &h)
    page.Opt("+AlwaysOnTop")
    try
    {
        ; Match the real owned-window presentation, including a visible owner.
        PresentPreparedWindow(page, "NA Center w" w " h" h, owner)
        if !DllCall("IsWindowVisible", "Ptr", view.Search.Hwnd) || ReadNativeCloakState(page.Hwnd) > 0
            throw Error("Desktop search fixture did not reveal its native window.")
        geometry := BookSearchEditGeometry(view.Search.Hwnd)
        samples := CheckBookSearchFramePixels(page, view.Search)
        exposed := [samples[3], samples[4], samples[5], samples[6]]
        DllCall("RedrawWindow", "Ptr", view.Search.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x501)
        details := ""
        Loop 40
        {
            screen := DllCall("GetDC", "Ptr", 0, "Ptr")
            if !screen
                throw Error("Could not inspect desktop search artwork.")
            matches := true, details := ""
            try
            {
                for sample in exposed
                {
                    actual := DllCall("gdi32\GetPixel", "Ptr", screen, "Int", geometry.X + sample.X,
                        "Int", geometry.Y + sample.Y, "UInt")
                    if actual != sample.Color
                        matches := false
                    details .= Format(" ({},{}) expected {:06X} actual {:06X}", sample.X, sample.Y, sample.Color, actual)
                }
            }
            finally DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
            if matches
                return
            Sleep(25)
        }
        throw Error("Search magnifier and border were not visible on the desktop:" details)
    }
    finally
    {
        page.Hide()
        owner.Hide()
        page.Opt("-AlwaysOnTop")
    }
}

SearchFramePixelBrightness(color)
{
    return (color & 255) + ((color >> 8) & 255) + ((color >> 16) & 255)
}


CheckExtensionFileEvidenceFixture()
{
    root := 'global TestDataDir := A_AppData "\TES3NP-Conflict-Test-ea77bc0103f04d4db0201ca8031b38e1"'
    a := "#Requires AutoHotkey v2.0" Chr(10) root Chr(10) "DirCreate(TestDataDir)" Chr(10)
        . 'FileAppend("A" Chr(10), TestDataDir "\test.log", "UTF-8-RAW")' Chr(10) "Persistent()"
    b := StrReplace(a, '"A" Chr(10)', '"B" Chr(10)')
    incoming := ExtensionEvidenceScanText(b, "B.ahk", true)
    installed := ExtensionEvidenceScanText(a, "A.ahk", true)
    peers := [{Name: "Different display name", Folder: "peer-a", Scan: installed}]
    review := ExtensionEvidenceConflicts(incoming, peers)
    if incoming.Unknown || review.Files.Length != 1 || !review.Files[1].Eligible || review.Potential.Length
        return false
    if review.Files[1].Key != ExtensionPathKey(A_AppData "\TES3NP-Conflict-Test-ea77bc0103f04d4db0201ca8031b38e1\test.log")
        return false
    other := ExtensionEvidenceScanText(StrReplace(a, "\test.log", "\other.log"), "Other.ahk", true)
    otherReview := ExtensionEvidenceConflicts(incoming, [{Name: "Other", Folder: "peer-b", Scan: other}])
    if otherReview.Files.Length || !otherReview.Potential.Length
        return false
    localCode := 'global TestDataDir := A_ScriptDir "\.tes3np-data"' Chr(10)
        . 'FileAppend("B", TestDataDir "\test.log", "UTF-8-RAW")'
    if ExtensionEvidenceConflicts(ExtensionEvidenceScanText(localCode, "Local.ahk", true), peers).Files.Length
        return false
    readCode := root Chr(10) 'FileRead(TestDataDir "\test.log", "UTF-8")'
    reader := ExtensionEvidenceScanText(readCode, "Read.ahk", true)
    if ExtensionEvidenceConflicts(reader, [{Name: "Reader", Folder: "reader", Scan: reader}]).Files.Length
        return false
    if ExtensionEvidenceConflicts(reader, peers).Files.Length != 1
        return false
    diagnostic := 'safe := StrReplace(safe, appDataParent, "C:\Users\" omitted, true)'
    dynamic := 'root := A_Temp "\tes3np-sequence-check-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount'
    diag := ExtensionEvidenceScanText(diagnostic, "Diagnostic.ahk", false)
    uncertain := ExtensionEvidenceScanText(dynamic, "Dynamic.ahk", false)
    if diag.Records.Length || diag.References.Length || uncertain.Records.Length || !uncertain.Unknown
        return false
    groupedCode := a Chr(10) 'FileAppend("second", TestDataDir "\other.log", "UTF-8-RAW")'
    grouped := ExtensionEvidenceConflicts(ExtensionEvidenceScanText(groupedCode, "B.ahk", true),
        [{Name: "A", Folder: "peer-a", Scan: ExtensionEvidenceScanText(groupedCode, "A.ahk", true)}])
    if grouped.Files.Length != 2 || !grouped.Files[1].Eligible || !grouped.Files[2].Eligible
        return false
    selected := ExtensionEvidenceMap()
    selected[ExtensionReviewGroupId(grouped.Files[1].Groups[1])] := true
    if ExtensionEvidenceSelectedCount(grouped.Files, selected) != 2
        || ExtensionReviewSelectedGroups(grouped, selected).Length != 1
        return false
    plan := ExtensionAmendmentPlan(grouped, selected)
    rows := ExtensionAmendmentRows(grouped, selected)
    if !IsObject(plan) || plan.Count != 1 || rows.Length != 2 || rows[1].Linked != 2 || rows[2].Id != rows[1].Id
        return false
    choice := plan[rows[1].Id]
    choice.Mode := "custom", choice.Folder := "D:\Fixture"
    if ExtensionAmendmentPreview(rows[1].Group, rows[1].Key, choice) != "D:\Fixture\test.log"
        || ExtensionAmendmentPreview(rows[2].Group, rows[2].Key, choice) != "D:\Fixture\other.log"
        return false
    unrelated := ExtensionEvidenceConflicts(ExtensionEvidenceScanText(groupedCode, "B.ahk", true), peers)
    if unrelated.Files.Length != 1 || unrelated.Files[1].Eligible
        return false
    extraDirectory := a Chr(10) 'DirCreate(TestDataDir "\unrelated")'
    directoryReview := ExtensionEvidenceConflicts(ExtensionEvidenceScanText(extraDirectory, "B.ahk", true), peers)
    if directoryReview.Files.Length != 1 || directoryReview.Files[1].Eligible
        return false
    mixedPeer := ExtensionEvidenceConflicts(ExtensionEvidenceScanText(groupedCode, "B.ahk", true), peers)
    if !mixedPeer.Potential.Length
        return false
    multiple := ExtensionEvidenceConflicts(ExtensionEvidenceScanText(a, "B.ahk", true),
        [{Name: "A", Folder: "peer-a", Scan: installed},
            {Name: "Second A", Folder: "peer-b", Scan: installed}])
    if multiple.Files.Length != 1 || multiple.Files[1].Peers.Length != 2 || !multiple.Files[1].Eligible
        return false
    groups := ExtensionReviewInstalledGroups(multiple)
    if groups.Length != 2 || groups[1].Files.Length != 1 || groups[2].Files.Length != 1
        || groups[1].Files[1] != groups[2].Files[1] || ExtensionReviewInstalledLines(groups).Length != 4
        return false
    stale := root Chr(10) 'TestDataDir .= "-different"' Chr(10) 'FileAppend("B", TestDataDir "\test.log")'
    staleScan := ExtensionEvidenceScanText(stale, "Stale.ahk", true)
    if staleScan.Records.Length || !staleScan.Unknown
        return false
    continued := 'value :=' Chr(10) "(" Chr(10) 'FileAppend("not code", A_AppData "\fixture\test.log")' Chr(10) ")" Chr(10)
    continuation := ExtensionEvidenceScanText(continued, "Continuation.ahk", true)
    if continuation.Records.Length || !continuation.Unknown
        return false
    for count in [0, 1, 2, 10, 11, 256]
    {
        expected := "Amend " count (count = 1 ? " Conflict" : " Conflicts") " and Upload"
        if ExtensionReviewActionCaption(count, "Install") != expected
            return false
    }
    return true
}

CheckExtensionSelectedTransactionFixture(root)
{
    global MacroItems
    originalItems := MacroItems
    peer := root "\peer-source-" NewLauncherFileId()
    stage := root "\import-20261211000000-" NewLauncherFileId()
    customStage := root "\import-20261211000000-" NewLauncherFileId()
    customFolder := A_Temp "\tes3np-custom-destination-" NewLauncherFileId()
    customPeer := root "\custom-peer-" NewLauncherFileId()
    source := "#Requires AutoHotkey v2.0" Chr(13) Chr(10)
    token := "tes3np-fixture-" NewLauncherFileId()
    external := A_AppData "\" token
    if FileExist(external)
        return false
    Loop 12
    {
        source .= 'global Data' A_Index ' := A_AppData "\' token '\file-' A_Index '.ini"' Chr(13) Chr(10)
            . 'FileAppend("fixture", Data' A_Index ', "UTF-8-RAW")' Chr(13) Chr(10)
    }
    try
    {
        DirCreate(peer), DirCreate(stage)
        file := stage "\fixture.ahk", other := peer "\fixture.ahk"
        FileAppend(source, file, "UTF-8")
        FileAppend(source, other, "UTF-8")
        original := SHA256File(file), peerHash := SHA256File(other)
        MacroItems := [{Folder: peer, Name: "Peer fixture", Kind: "Macro", ProcessHandle: 0}]
        snapshot := MacroSourceSnapshot(stage)
        review := ExtensionReviewPaths(stage)
        if !IsObject(snapshot) || review.Files.Length != 12 || review.Potential.Length
            return false
        selected := ExtensionEvidenceMap()
        for item in review.Files
        {
            if !item.Eligible
                return false
            selected[ExtensionReviewGroupId(item.Groups[1])] := true
        }
        if ExtensionEvidenceSelectedCount(review.Files, selected) != 12
            || ExtensionReviewActionCaption(12, "Install") != "Amend 12 Conflicts and Upload"
            return false
        ; An invalid selection must not change even the first declaration.
        selected["invalid"] := true
        if ExtensionApplySelectedRedirects(stage, review, selected, snapshot)
            || SHA256File(file) != original || DirExist(stage "\.tes3np-data")
            return false
        selected.Clear()
        selected[ExtensionReviewGroupId(review.Files[1].Groups[1])] := true
        ; A stale original snapshot is rejected before any owned data exists.
        FileAppend("; changed" Chr(13) Chr(10), file, "UTF-8")
        changed := SHA256File(file)
        if ExtensionApplySelectedRedirects(stage, review, selected, snapshot)
            || SHA256File(file) != changed || DirExist(stage "\.tes3np-data")
            return false
        ExtensionWriteText(file, source, "UTF-8")
        if SHA256File(file) != original
            return false
        if !ExtensionApplySelectedRedirects(stage, review, selected, snapshot)
            return false
        after := ExtensionReviewPaths(stage)
        if after.Files.Length != 11 || !DirExist(stage "\.tes3np-data")
            || SHA256File(other) != peerHash || FileExist(external)
            return false
        revised := FileRead(file, "UTF-8")
        if !InStr(revised, 'global Data1 := A_ScriptDir "\.tes3np-data\redirect-')
            || !InStr(revised, 'global Data2 := A_AppData "\' token '\file-2.ini"')
            || SubStr(revised, -2) != Chr(13) Chr(10)
            return false
        raw := FileRead(file, "RAW")
        if raw.Size < 3 || NumGet(raw, 0, "UChar") != 239
            || NumGet(raw, 1, "UChar") != 187 || NumGet(raw, 2, "UChar") != 191
            return false
        ; Mixed automatic/custom plans must still validate every declaration.
        ; The custom folder is a disposable, separate fixture, never real data.
        DirCreate(customStage), DirCreate(customFolder), DirCreate(customPeer)
        customFile := customStage "\fixture.ahk"
        ExtensionWriteText(customFile, source, "UTF-8")
        customSnapshot := MacroSourceSnapshot(customStage)
        customReview := ExtensionReviewPaths(customStage)
        customSelected := ExtensionEvidenceMap()
        Loop 3
            customSelected[ExtensionReviewGroupId(customReview.Files[A_Index].Groups[1])] := true
        plan := ExtensionAmendmentPlan(customReview, customSelected)
        id1 := ExtensionReviewGroupId(customReview.Files[1].Groups[1])
        id2 := ExtensionReviewGroupId(customReview.Files[2].Groups[1])
        plan[id1].Mode := "custom", plan[id1].Folder := customFolder
        plan[id2].Mode := "custom", plan[id2].Folder := customFolder
        if ExtensionAmendmentValidate(customReview, customSelected, plan) != ""
            return false
        originalCustomHash := SHA256File(customFile)
        target := customFolder "\file-1.ini"
        FileAppend("preserve", target, "UTF-8-RAW")
        if ExtensionAmendmentValidate(customReview, customSelected, plan) = ""
            || ExtensionApplySelectedRedirects(customStage, customReview, customSelected, customSnapshot, plan)
            || SHA256File(customFile) != originalCustomHash || FileRead(target, "UTF-8") != "preserve"
            || FileExist(customStage "\.tes3np-data")
            return false
        FileDelete(target)
        ; A peer's known path must be rejected even if the file is absent.
        peerSource := 'global Existing := "' target '"' Chr(10) 'FileAppend("x", Existing)'
        ExtensionWriteText(customPeer "\fixture.ahk", peerSource, "UTF-8-RAW")
        MacroItems.Push({Folder: customPeer, Name: "Custom target fixture", Kind: "Macro", ProcessHandle: 0})
        collision := ExtensionReviewPaths(customStage)
        if ExtensionAmendmentValidate(collision, customSelected, plan) = ""
            || ExtensionApplySelectedRedirects(customStage, collision, customSelected, customSnapshot, plan)
            || SHA256File(customFile) != originalCustomHash || FileExist(target)
            return false
        MacroItems.Pop()
        if !ExtensionApplySelectedRedirects(customStage, customReview, customSelected, customSnapshot, plan)
            return false
        customAfter := ExtensionReviewPaths(customStage)
        revised := FileRead(customFile, "UTF-8")
        if customAfter.Files.Length != 9 || !DirExist(customStage "\.tes3np-data")
            || !InStr(revised, 'global Data1 := "' customFolder '\file-1.ini"')
            || !InStr(revised, 'global Data2 := "' customFolder '\file-2.ini"')
            || !InStr(revised, 'global Data3 := A_ScriptDir "\.tes3np-data\redirect-')
            || FileExist(target) || FileExist(customFolder "\file-2.ini") || SHA256File(other) != peerHash
            || FileExist(external)
            return false
        ; Source in the installed peer must never be eligible for mutation.
        return !ExtensionIsManualReviewStage(peer)
    }
    finally
    {
        MacroItems := originalItems
        try DeleteLauncherStagingTree(stage)
        try DeleteLauncherStagingTree(peer)
        try DeleteLauncherStagingTree(customStage)
        try DeleteLauncherStagingTree(customPeer)
        try DeleteLauncherStagingTree(customFolder)
    }
}

CheckExtensionGroupedWarningFixture()
{
    pathA := "C:\fixture\one.log", pathB := "C:\fixture\logs"
    incoming := {Key: pathA, Operation: "fileappend"}
    installed := {Key: pathB, Operation: "dircreate"}
    peerA := {Name: "Same name", Folder: "peer-a"}
    peerB := {Name: "Same name", Folder: "peer-b"}
    shared := {Incoming: incoming, Installed: installed, Peer: peerA.Name, Identity: peerA.Folder}
    hotkey := {Key: "^a", Peer: peerA.Name, Identity: peerA.Folder}
    noteA := {Incoming: false, Name: peerA.Name, Identity: peerA.Folder, Reason: "Unresolved operation.",
        Source: "nested\sample.ahk", LineNo: 7, Operation: "FileAppend"}
    noteAOther := {Incoming: false, Name: peerA.Name, Identity: peerA.Folder, Reason: noteA.Reason,
        Source: noteA.Source, LineNo: 8, Operation: noteA.Operation}
    noteB := {Incoming: false, Name: peerB.Name, Identity: peerB.Folder, Reason: "Could not read source."}
    review := {External: [{Key: pathA}, {Key: pathA, Kind: "file"}, {Key: pathB, Kind: "directory"}],
        Potential: [shared, shared], Hotkeys: [hotkey, hotkey], Unknown: true,
        Peers: [peerA, peerB, {Name: "Unaffected", Folder: "peer-c"}], AnalysisNotes: [noteA, noteA, noteAOther, noteB,
            {Incoming: true, Name: "", Reason: "Unresolved operation."}]}
    rows := ExtensionReviewWarningRows(review, "Incoming fixture")
    if rows.Length != 6 || rows[1].Entries.Length != 2 || rows[1].Entries[1].PathKind != "file"
        || rows[2].Entries.Length != 1 || rows[3].Entries.Length != 1
        || rows[4].Entries.Length != 1 || rows[5].Entries.Length != 1
        || rows[4].Owner != "Same name (1 of 2)" || rows[5].Owner != "Same name (2 of 2)"
        || rows[6].Owner != "Incoming fixture"
        || rows[1].Owner != "Incoming fixture" || ExtensionReviewWarningHasDetails(rows[5])
        || ExtensionReviewWarningHasDetails(rows[6]) || !ExtensionReviewWarningHasDetails(rows[4])
        return false
    if ExtensionReviewWarningInstalledNames(rows) != "Same name (1 of 2), Same name (2 of 2)"
        return false
    ; Do not strip text that actually belongs to the extension's own name.
    named := [{OwnerIdentity: "peer:literal", Owner: "Example (installed)"}]
    if ExtensionReviewWarningInstalledNames(named) != "Example (installed)"
        || ExtensionReviewWarningPeerLabel({}, "literal", "Example") != "Example"
        return false
    detail := rows[1].Detail, nl := Chr(13) Chr(10)
    if !InStr(detail, "Folders (1)" nl nl "1. logs" nl "    " pathB)
        || !InStr(detail, "Files (1)" nl nl "1. one.log" nl "    " pathA)
        || InStr(detail, "Folders (1)") >= InStr(detail, "Files (1)")
        || !InStr(detail, "no matching file conflict was confirmed")
        return false
    mixed := ExtensionReviewExternalDetails([{Path: "C:\fixture\unclassified", PathKind: ""}])
    if !InStr(mixed, "Other locations (type unverified) (1)") || InStr(mixed, "Files (") || InStr(mixed, "Folders (")
        || !InStr(mixed, "C:\fixture\unclassified")
        return false
    if !InStr(rows[1].Summary, "1 file, 1 directory") || !InStr(rows[1].Detail, pathA)
        || !InStr(rows[1].Detail, pathB) || !InStr(rows[2].Detail, "fileappend")
        || !InStr(rows[2].Detail, "dircreate") || !InStr(rows[3].Detail, "^a")
        || !InStr(rows[4].Diagnostic, noteA.Reason) || !InStr(rows[6].Diagnostic, "Unresolved operation.")
        || !InStr(rows[4].Diagnostic, noteA.Source ", lines 7, 8")
        || !InStr(rows[4].Diagnostic, "Operation: FileAppend")
        return false
    fallback := ExtensionReviewWarningRows({External: [], Potential: [], Hotkeys: [], Unknown: true}, "Incoming fixture")
    return fallback.Length = 1 && fallback[1].Owner = "Extension review"
        && InStr(fallback[1].Diagnostic, "not retained")
        && !ExtensionReviewWarningHasDetails(fallback[1]) && ExtensionReviewWarningInstalledNames(fallback) = ""
}

CheckExtensionConsolidatedDiagnosticsFixture()
{
    ; Identical reason/operation in the same source combines distinct lines,
    ; while different files, arguments and extension identities stay separate.
    reason := "The path could not be resolved to a fixed location."
    operation := "IniRead (path argument 1, variable file)"
    notes := []
    for lineNo in [168, 171, 172, 175, 171]
        notes.Push({Incoming: false, Name: "Fixture", Identity: "peer-a", Reason: reason,
            Source: "AutoFish.ahk", Operation: operation, LineNo: lineNo})
    notes.Push({Incoming: false, Name: "Fixture", Identity: "peer-a", Reason: reason,
        Source: "AutoFish.ahk", Operation: "IniRead (path argument 1, variable source)", LineNo: 197})
    notes.Push({Incoming: false, Name: "Fixture", Identity: "peer-a", Reason: reason,
        Source: "Other.ahk", Operation: operation, LineNo: 168})
    notes.Push({Incoming: false, Name: "Fixture", Identity: "peer-b", Reason: reason,
        Source: "AutoFish.ahk", Operation: operation, LineNo: 168})
    notes.Push({Incoming: true, Name: "", Reason: reason,
        Source: "AutoFish.ahk", Operation: operation, LineNo: 168})
    notes.Push({Incoming: false, Name: "Fixture", Identity: "peer-a", Reason: "More findings were omitted."})
    groups := ExtensionReviewGroupAnalysisNotes(notes)
    if groups.Length != 6 || groups[1].Lines.Length != 4 || groups[2].Lines[1] != 197
        || groups[3].Source != "Other.ahk" || groups[4].Identity != "peer-b" || !groups[5].Incoming
        || groups[6].Lines.Length || notes.Length != 10
        return false
    detail := ExtensionReviewAnalysisNoteText(groups[1])
    if !InStr(detail, "AutoFish.ahk, lines 168, 171, 172, 175") || !InStr(detail, "File Usage: Read Only")
        || InStr(detail, "Access:")
        || ExtensionReviewAnalysisAccessHint("FileAppend (path argument 2)") != "Write / Modify"
        || ExtensionReviewAnalysisAccessHint("FileDelete (path argument 1, variable file)") != "Delete"
        || ExtensionReviewAnalysisAccessHint("DirDelete (path argument 1)") != "Delete"
        || ExtensionReviewAnalysisAccessHint("FileCopy (path argument 1)") != "Read Only"
        || ExtensionReviewAnalysisAccessHint("FileCopy (path argument 2)") != "Write / Modify"
        || ExtensionReviewAnalysisAccessHint("FileOpen (path argument 1)") != "Unknown"
        || ExtensionReviewAnalysisAccessHint("FileOpen (path argument 2)") != ""
        || ExtensionReviewAnalysisAccessHint("AFBindingDefaults") != ""
        || ExtensionReviewAnalysisAccessHint("RegExMatch") != ""
        return false
    review := {External: [], Potential: [], Hotkeys: [], Unknown: true, AnalysisNotes: notes,
        Peers: [{Name: "Fixture", Folder: "peer-a"}, {Name: "Fixture", Folder: "peer-b"}]}
    rows := ExtensionReviewWarningRows(review, "Incoming fixture")
    return rows.Length = 3 && rows[1].Entries.Length = 4 && rows[2].Entries.Length = 1
        && InStr(rows[1].Diagnostic, "lines 168, 171, 172, 175")
        && InStr(rows[1].Diagnostic, "More findings were omitted.")
        && InStr(ExtensionReviewAnalysisText(review, "Incoming fixture"), "lines 168, 171, 172, 175")
}

CheckExtensionTroubleshootingFixture()
{
    sourcePath := "C:\fixture\nested\sample.ahk"
    source := "#Requires AutoHotkey v2.0" Chr(10)
        . 'FileAppend("private-fixture-value", UnknownFixturePath)' Chr(10)
        . 'DirCreate(OtherFixturePath)'
    scan := ExtensionEvidenceScanText(source, sourcePath)
    if !scan.Unknown || scan.Records.Length || scan.Notes.Length != 2
        || scan.Notes[1].LineNo != 2 || scan.Notes[1].File != sourcePath
        || scan.Notes[1].Operation != "FileAppend (path argument 2, variable UnknownFixturePath)"
        || scan.Notes[2].LineNo != 3 || !InStr(scan.Notes[2].Operation, "DirCreate")
        return false
    legacy := {Paths: [], Hotkeys: [], Unknown: false}
    ExtensionScanText("#Include external.ahk" Chr(10) 'Hotkey(ShortcutName, Callback)' Chr(10)
        . 'EnvGet("HOME")' Chr(10) 'RegWrite(Value, Type, KeyName)', sourcePath, false, legacy)
    if !legacy.Unknown || legacy.Notes.Length != 4 || legacy.Notes[1].Operation != "#Include"
        || legacy.Notes[2].LineNo != 2 || legacy.Notes[2].Operation != "Hotkey"
        || legacy.Notes[3].Operation != "EnvGet" || legacy.Notes[4].Operation != "RegWrite"
        return false
    review := {AnalysisNotes: [], External: [], Potential: [], Hotkeys: [], Unknown: true}
    ExtensionReviewAppendScanNotes(review, [scan, scan], "C:\fixture", true, "")
    rows := ExtensionReviewWarningRows(review, "Troubleshooting fixture")
    if rows.Length != 1 || rows[1].Entries.Length != 2 || !ExtensionReviewWarningHasDetails(rows[1])
        || !InStr(rows[1].Diagnostic, "nested\sample.ahk, line 2")
        || !InStr(rows[1].Diagnostic, "UnknownFixturePath")
        || InStr(rows[1].Diagnostic, "private-fixture-value") || InStr(rows[1].Diagnostic, sourcePath)
        return false
    capped := {Unknown: false}
    Loop 40
        ExtensionScanNote(capped, "Fixture reason", sourcePath, A_Index, "FileAppend")
    ExtensionScanNote(capped, "Fixture reason", sourcePath, 1, "FileAppend")
    if capped.Notes.Length != 32 || !capped.NotesTruncated
        return false
    review.AnalysisNotes := []
    ExtensionReviewAppendScanNotes(review, [capped], "C:\fixture", false, "Installed fixture")
    return review.AnalysisNotes.Length = 33 && InStr(review.AnalysisNotes[33].Reason, "More analysis findings")
}

CheckExtensionStructuredEvidenceFixture()
{
    ; Exact non-file expressions should not create path-parser diagnostics.
    clean := 'global Saved := AFBindingDefaults(), Effective := Saved.Clone()' Chr(10)
        . 'count := RegExMatch(saved, "^(10|[0-9])$") ? saved + 0 : ((first != "") ? 3 : 0)' Chr(10)
        . 'flag := EnvGet("TES3NP_EXTENSION_DATA")' Chr(10)
        . 'if !DirExist(A_ScriptDir "\.tes3np-data")' Chr(10)
        . '    return false' Chr(10)
        . 'prefs["Toggle"] := IniRead(A_ScriptDir "\.tes3np-data\settings.ini", "Keys", "Toggle", "F8")' Chr(10)
        . 'setup := Parse(IniRead(A_ScriptDir "\.tes3np-data\settings.ini", "Sequence", "Setup", ""))' Chr(10)
        . 'enabled := IniRead(A_ScriptDir "\.tes3np-data\settings.ini", "Keys", "Enabled", 0) + 0 = 1' Chr(10)
        . 'FileAppend("FileDelete(unknown), [)]", "*")' Chr(10)
        . 'note := "FileDelete(unknown)" ' Chr(59) ' FileDelete(unknown)'
    result := ExtensionEvidenceScanText(clean, "Clean.ahk", false)
    if result.Unknown || result.Records.Length || result.References.Length
        return false
    ; An inner unknown or external operation must not disappear behind a
    ; local outer write, an index assignment, or conditional control flow.
    nested := 'FileAppend(FileRead(unknown), A_ScriptDir "\.tes3np-data\log.txt")' Chr(10)
        . 'value := condition ? FileRead("C:\fixture\external.ini") : ""' Chr(10)
        . 'if ready && FileExist("C:\fixture\external.ini")' Chr(10)
        . '    FileDelete(A_ScriptDir "\.tes3np-data\..\outside.txt")'
    result := ExtensionEvidenceScanText(nested, "Nested.ahk", true)
    if !result.Unknown || result.Records.Length != 2 || result.Groups.Length
        || result.Records[1].Access != "read" || result.Records[2].Kind != "unknown"
        || result.Notes.Length != 2 || result.Notes[1].LineNo != 1 || result.Notes[2].LineNo != 4
        return false
    ; Branches and unknown function calls cannot preserve an earlier alias.
    uncertain := 'target := A_ScriptDir "\.tes3np-data\safe.txt"' Chr(10)
        . 'if condition' Chr(10) '    target := ChoosePath()' Chr(10)
        . 'FileDelete(target)' Chr(10) 'FileDelete("*")' Chr(10)
        . 'FileRead(EnvGet("TES3NP_EXTENSION_DATA"))' Chr(10)
        . 'FileRead(A_ScriptDir "\.tes3np-data\CON.txt")' Chr(10)
        . 'FileRead(A_ScriptDir "\.tes3np-data\file.txt:stream")' Chr(10)
        . 'FileRead([path))' Chr(10) 'receiver.FileDelete(path)'
    result := ExtensionEvidenceScanText(uncertain, "Uncertain.ahk", true)
    if !result.Unknown || result.Records.Length || result.Notes.Length < 7
        return false
    ; Stop a superficially literal prefix from being mistaken for a fixed key;
    ; preserve a genuine literal and every independent call on a line.
    legacy := {Paths: [], Hotkeys: [], Unknown: false}
    ExtensionScanText('Hotkey("F8", Callback), Hotkey("F9" suffix, Callback)' Chr(10)
        . 'Hotkey(selected, Callback)' Chr(10) 'note := "Hotkey(fake, Callback)"' Chr(10)
        . 'value := EnvGet("TES3NP_EXTENSION_DATA"), other := EnvGet("HOME")', "Keys.ahk", false, legacy)
    if !legacy.Unknown || legacy.Hotkeys.Length != 1 || legacy.Hotkeys[1] != "f8"
        || legacy.Notes.Length != 3 || legacy.Notes[1].LineNo != 1 || legacy.Notes[2].LineNo != 2
        || legacy.Notes[3].Operation != "EnvGet"
        return false
    return !IsObject(ExtensionEvidenceArguments('[path)'))
        && IsObject(ExtensionEvidenceArguments('Map("key", [1, 2]), "literal,)"'))
}


CheckExtensionNumericLocalPathFixture()
{
    date := 'A_ScriptDir Format("\.tes3np-data\activity-{:04d}-{:02d}-{:02d}.log", year, month, day)'
    stage := 'A_ScriptDir Format("\.tes3np-data\library.{:d}-{:d}.tmp", pid, tick)'
    if !ExtensionEvidenceLocalNumericPath(date) || !ExtensionEvidenceLocalNumericPath(stage)
        return false
    source := 'if ready && FileExist(' stage ')' Chr(10)
        . 'FileAppend(data, ' date ')' Chr(10)
        . 'FileMove(' stage ', A_ScriptDir "\.tes3np-data\library.txt", true)' Chr(10)
        . 'try FileDelete(' stage ')'
    result := ExtensionEvidenceScanText(source, "NumericLocal.ahk", false)
    if result.Unknown || result.Records.Length || result.References.Length || result.Groups.Length
        return false
    for unsafe in [
        'A_AppData Format("\.tes3np-data\log-{:d}.txt", key)',
        'A_ScriptDir Format("\.tes3np-data\log-{:s}.txt", key)',
        'A_ScriptDir Format("\.tes3np-data\..\log-{:d}.txt", key)',
        'A_ScriptDir Format("\.tes3np-data\folder-{:d}\log.txt", key)',
        'A_ScriptDir Format("\.tes3np-data\log-{:d}.txt:stream", key)',
        'A_ScriptDir Format("\.tes3np-data\log-{:d}*.txt", key)',
        'A_ScriptDir Format("\.tes3np-data\COM{:d}.txt", key)',
        'A_ScriptDir Format("\.tes3np-data\LPT{:02d}.txt", key)',
        'A_ScriptDir Format("\.tes3np-data\log-{:d}.txt", key, extra)',
        'A_ScriptDir Format("\.tes3np-data\log-{:d}.txt", ReadPath())',
        'A_ScriptDir Format("\.tes3np-data\log-{:d}.txt", key) suffix',
        'A_ScriptDir Format(template, key)',
        'A_ScriptDir Format("\.tes3np-data\log-{:99d}.txt", key)']
    {
        if ExtensionEvidenceLocalNumericPath(unsafe)
            return false
        scan := ExtensionEvidenceScanText('FileDelete(' unsafe ')', "NumericUnsafe.ahk", false)
        if !scan.Unknown
            return false
    }
    scan := ExtensionEvidenceScanText('target := ' stage Chr(10) 'FileDelete(target)', "NumericAlias.ahk", false)
    if !scan.Unknown
        return false
    scan := ExtensionEvidenceScanText('DirDelete(' stage ', true)', "NumericDirectory.ahk", false)
    return scan.Unknown
        && Format("activity-{:04d}-{:02d}-{:02d}.log", 2026, 1, 3) = "activity-2026-01-03.log"
        && Format("library.{:d}-{:d}.tmp", 123, 456) = "library.123-456.tmp"
}


CheckExtensionLocalSessionPathFixture()
{
    prefix := '\.tes3np-data\temp\tes3np-macro-session-{:08x}{:08x}{:08x}{:08x}'
    args := ', a, b, c, d)'
    directory := 'A_ScriptDir Format("' prefix '"' args
    state := 'A_ScriptDir Format("' prefix '\state.txt"' args
    stage := 'A_ScriptDir Format("' prefix '\view.tmp"' args
    view := 'A_ScriptDir Format("' prefix '\view.ini"' args
    if !ExtensionEvidenceLocalSessionPath(directory, "DirExist")
        || !ExtensionEvidenceLocalSessionPath(state, "FileRead")
        || ExtensionEvidenceLocalSessionPath(directory, "FileDelete")
        || ExtensionEvidenceLocalSessionPath(state, "DirExist")
        return false
    source := 'if DirExist(' directory ') && FileGetSize(' state ') <= 256' Chr(10)
        . '    value := FileRead(' state ', "UTF-8")' Chr(10)
        . 'FileAppend(payload, ' stage ', "UTF-8")' Chr(10)
        . 'FileMove(' stage ', ' view ', true)' Chr(10)
        . 'try FileDelete(' stage ')'
    scan := ExtensionEvidenceScanText(source, "SessionLocal.ahk", false)
    if scan.Unknown || scan.Records.Length || scan.References.Length || scan.Groups.Length
        return false
    for unsafe in [
        StrReplace(state, "A_ScriptDir", "A_AppData"),
        StrReplace(state, "{:08x}", "{:s}"),
        StrReplace(state, "{:08x}{:08x}", "{:08x}"),
        StrReplace(state, "{:08x}", "{:08X}"),
        StrReplace(state, "\state.txt", "\..\state.txt"),
        StrReplace(state, "\state.txt", "\folder\state.txt"),
        StrReplace(state, "\state.txt", "\state*.txt"),
        StrReplace(state, "\state.txt", "\state.txt:stream"),
        StrReplace(state, "\state.txt", "\COM1.txt"),
        StrReplace(state, "\state.txt", "\state.txt."),
        StrReplace(state, "a, b, c, d)", "a, b, c, GetValue())"),
        StrReplace(state, "a, b, c, d)", "a, b, c, d, e)"),
        StrReplace(state, "a, b, c, d)", "a, b, c)"),
        state ' suffix', 'sessionPath', directory]
    {
        if ExtensionEvidenceLocalSessionPath(unsafe, "FileDelete")
            return false
        scan := ExtensionEvidenceScanText('FileDelete(' unsafe ')', "SessionUnsafe.ahk", false)
        if !scan.Unknown
            return false
    }
    scan := ExtensionEvidenceScanText('DirDelete(' directory ', true)', "SessionDirectory.ahk", false)
    if !scan.Unknown
        return false
    scan := ExtensionEvidenceScanText('target := ' state Chr(10) 'FileRead(target)', "SessionAlias.ahk", false)
    return scan.Unknown
        && Format("{:08x}{:08x}{:08x}{:08x}", 0, 0xffffffff, 0x01234567, 0x89abcdef)
            == "00000000ffffffff0123456789abcdef"
}


CheckExtensionLocalLogEvidenceFixture()
{
    source := 'Loop Files, A_ScriptDir "\.tes3np-data\AutoFish-*.log", "F"' Chr(10)
        . '{' Chr(10)
        . 'try' Chr(10)
        . '{' Chr(10)
        . 'if !DirExist(A_ScriptDir) || !DirExist(A_ScriptDir "\.tes3np-data") || InStr(DirExist(A_ScriptDir), "L") || InStr(DirExist(A_ScriptDir "\.tes3np-data"), "L") || InStr(A_LoopFileAttrib, "L")' Chr(10)
        . 'throw Error("Unsafe log location.")' Chr(10)
        . 'FileDelete(A_LoopFileFullPath)' Chr(10)
        . 'deleted += 1' Chr(10)
        . '}' Chr(10)
        . 'catch' Chr(10)
        . 'failed += 1' Chr(10)
        . '}'
    scan := ExtensionEvidenceScanText(source, "EnumeratedLocal.ahk", false)
    if scan.Unknown || scan.Records.Length || scan.Groups.Length || scan.References.Length
        return false
    for unsafe in [
        StrReplace(source, '", "F"', '", "FR"'),
        StrReplace(source, '", "F"', '", "FD"'),
        StrReplace(source, 'A_ScriptDir "\.tes3np-data\AutoFish-', 'A_AppData "\AutoFish-'),
        StrReplace(source, '\AutoFish-', '\..\AutoFish-'),
        StrReplace(source, '\AutoFish-', '\nested\AutoFish-'),
        StrReplace(source, 'AutoFish-*', '*'),
        StrReplace(source, 'AutoFish-*', 'AutoFish-??*'),
        StrReplace(source, 'FileDelete(A_LoopFileFullPath)', 'FileDelete(A_LoopFileFullPath suffix)'),
        StrReplace(source, 'FileDelete(A_LoopFileFullPath)', 'Loop Files, other, "F"' Chr(10) 'FileDelete(A_LoopFileFullPath)'),
        StrReplace(source, 'throw Error("Unsafe log location.")', 'CheckOtherFiles()'),
        StrReplace(source, 'InStr(A_LoopFileAttrib, "L")', 'false'),
        StrReplace(source, 'FileDelete(A_LoopFileFullPath)', 'FileDelete(target)'),
        source Chr(10) 'FileDelete(A_LoopFileFullPath)',
        'FileDelete(A_LoopFileFullPath)' Chr(10) source]
    {
        result := ExtensionEvidenceScanText(unsafe, "EnumeratedUnsafe.ahk", false)
        if !result.Unknown
            return false
    }
    transform := 'appDataParent := RegExReplace(A_AppData, "i)\\AppData\\Roaming$", "")' Chr(10)
        . 'safe := StrReplace(safe, appDataParent, "C:\Users\" omitted, true)'
    legacy := {Paths: [], Hotkeys: [], Unknown: false}
    ExtensionScanText(transform, "TextOnly.ahk", false, legacy)
    scan := ExtensionEvidenceScanText(transform, "TextOnly.ahk", false)
    if legacy.Unknown || legacy.Paths.Length || scan.Unknown || scan.Records.Length || scan.References.Length || scan.Groups.Length
        return false
    for unsafe in [
        'target := RegExReplace(A_AppData, "fixture", replacement), FileDelete(target)',
        'target := RegExReplace(A_AppData, FileRead(path), replacement)',
        'target := RegExReplace(A_AppData, "fixture", replacement)' Chr(10) 'FileDelete(target)',
        'target := RegExReplace(A_AppData, pattern, replacement)',
        'target := RegExReplace(A_AppData, "(?C1)", replacement)',
        'target := StrReplace(A_AppData, pattern, replacement, GetOption())',
        'target := RegExReplace(A_AppData, "fixture", replacement) suffix',
        'target := RegExReplace(A_AppData, "fixture", replacement)' Chr(10) 'FileRead("C:\fixture\external.ini")']
    {
        result := ExtensionEvidenceScanText(unsafe, "TextUnsafe.ahk", false)
        if !result.Unknown && !result.Records.Length
            return false
    }
    ; Text transformations cannot confer fixed-path or rewrite evidence.
    scan := ExtensionEvidenceScanText('target := RegExReplace(A_AppData, "fixture", replacement)' Chr(10) 'FileDelete(target)', "TextAlias.ahk", true)
    return scan.Unknown && !scan.Groups.Length && !scan.Records.Length
}


CheckExtensionConfigAndHotkeyEvidenceFixture()
{
    legacy := {Paths: [], Hotkeys: [], Unknown: false}
    source := 'Hotkey("!^F8 Up", Callback)' Chr(10)
        . '~$^!F8::' Chr(10) 'Hotkey("^!F8", Callback)' Chr(10)
        . 'Hotkey("F9", "Off")' Chr(10) 'try Hotkey(previousKey, "Off")'
    ExtensionScanText(source, "FixedKeys.ahk", false, legacy)
    if legacy.Unknown || legacy.Hotkeys.Length != 1 || legacy.Hotkeys[1] != "^!f8"
        return false
    for unsafe in [
        'Hotkey(selected, Callback, "On")',
        'Hotkey(GetKey(), "Off")',
        'Hotkey(selected, Callback, "Off")',
        'Hotkey(selected, "Toggle")',
        'Hotkey(selected, "Off"), Hotkey(other, Callback)',
        'receiver.Hotkey(selected, "Off")',
        'register := Hotkey',
        'Hotkey("*F8", Callback)']
    {
        legacy := {Paths: [], Hotkeys: [], Unknown: false}
        ExtensionScanText(unsafe, "UncertainKeys.ahk", false, legacy)
        if !legacy.Unknown || !legacy.HasOwnProp("HotkeyUnverified")
            return false
    }
    ; Distinct ordinary modifier chords are not merged; complex forms retain raw evidence.
    if ExtensionHotkeyKey("F8 Up") != "f8" || ExtensionHotkeyKey("!F8") = ExtensionHotkeyKey("^F8")
        || ExtensionHotkeyKey("<^F8") != "<^f8" || ExtensionHotkeyKey("*F8") != "*f8"
        return false
    user := 'A_MyDocuments "\My Games\OpenMW\input_v3.xml"'
    system := 'A_ProgramFiles "\OpenMW\tes3mp-client-default.cfg"'
    source := 'read := ReadBounded(' user ', 1048576, () => FileOpen(' user ', "r", "UTF-8"))' Chr(10)
        . 'read := ReadBounded(' system ', 262144, () => FileOpen(' system ', "r", "UTF-8"))'
    scan := ExtensionEvidenceScanText(source, "ExternalRead.ahk", true)
    if !scan.Unknown || scan.Records.Length != 2 || scan.Groups.Length
        || scan.Records[1].Key != ExtensionPathKey(A_MyDocuments "\My Games\OpenMW\input_v3.xml")
        || scan.Records[2].Key != ExtensionPathKey(A_ProgramFiles "\OpenMW\tes3mp-client-default.cfg")
        || scan.Records[1].Access != "read" || scan.Records[2].Access != "read"
        || scan.Records[1].Kind != "file" || scan.Records[2].Kind != "file"
        return false
    legacy := {Paths: [], Hotkeys: [], Unknown: false}
    ExtensionScanText('targetDir := A_ProgramFiles "\OpenMW"', "ProgramFiles.ahk", true, legacy)
    scan := ExtensionEvidenceScanText('targetDir := A_ProgramFiles "\OpenMW"' Chr(10)
        . 'FileOpen(targetDir "\tes3mp-client-default.cfg", "r")', "ProgramFiles.ahk", true)
    if legacy.Paths.Length != 1 || legacy.Paths[1].Rewrite || scan.Groups.Length
        || scan.Records.Length != 1 || scan.Records[1].Access != "read"
        return false
    dynamic := ExtensionEvidenceScanText('ReadBounded(clientFolder "\tes3mp-client-default.cfg", 262144, () => FileOpen(clientFolder "\tes3mp-client-default.cfg", "r", "UTF-8"))', "ClientRead.ahk", false)
    return dynamic.Unknown && !dynamic.Records.Length && !dynamic.Groups.Length
        && dynamic.Notes.Length = 1 && dynamic.Notes[1].Operation = "FileOpen (path argument 1, mode read)"
        && ExtensionReviewAnalysisAccessHint(dynamic.Notes[1].Operation) = "Read Only"
        && ExtensionReviewAnalysisAccessHint("FileOpen (path argument 1, variable path, mode write)") = "Write / Modify"
        && CheckExtensionMetadataEvidenceFixture()
}


CheckExtensionMetadataEvidenceFixture()
{
    path := 'A_MyDocuments "\My Games\OpenMW\input_v3.xml"'
    native := 'DllCall("GetFileAttributesW", "WStr", ' path ', "UInt")'
    open := 'FileOpen(' path ', "r", "UTF-8")'
    code := 'attributes := ' native Chr(10) 'attributeError := A_LastError' Chr(10)
        . 'result := ReadBounded(attributes, attributeError, 1048576, () => ' open ')'
    scan := ExtensionEvidenceScanText(code, "Metadata.ahk", true)
    if scan.Unknown || scan.Groups.Length || scan.Records.Length != 2
        || scan.Records[1].Operation != "getfileattributesw" || scan.Records[1].Kind != "unknown"
        || scan.Records[2].Operation != "fileopen" || scan.Records[2].Kind != "file"
        || scan.Records[1].Key != ExtensionPathKey(A_MyDocuments "\My Games\OpenMW\input_v3.xml")
        || scan.Records[1].Key != scan.Records[2].Key
        || scan.Records[1].Access != "read" || scan.Records[2].Access != "read"
        return false
    ; A same-key exact file collision is not duplicated by metadata evidence.
    writer := ExtensionEvidenceScanText('FileAppend("fixture", ' path ')', "Peer.ahk", false)
    peers := [{Name: "Writer fixture", Folder: "writer", Scan: writer}]
    review := ExtensionEvidenceConflicts(scan, peers)
    if review.Files.Length != 1 || review.Potential.Length || review.Files[1].Eligible
        return false
    metadataOnly := ExtensionEvidenceScanText('attributes := ' native, "MetadataOnly.ahk", false)
    review := ExtensionEvidenceConflicts(metadataOnly, peers)
    if review.Files.Length || review.Potential.Length != 1 || metadataOnly.Unknown
        return false
    ; An exact path span does not account for another occurrence on the same
    ; line, another argument, a custom operation or an unresolved expression.
    for unsafe in [
        'ReadBounded(' path ', 1048576, () => ' open ')',
        'ReadBounded(A_AppData "\fixture", () => ' open ')',
        'ReadBounded(' path ', ' native ')',
        'ReadBounded(' native ', A_ProgramFiles "\OpenMW")',
        'if ' open ' && OtherCall(' path ')',
        StrReplace(native, '"WStr"', '"Ptr"'),
        StrReplace(native, '"UInt"', '"Ptr"'),
        StrReplace(native, '"GetFileAttributesW"', '"GetFileAttributesW" suffix'),
        StrReplace(native, '"GetFileAttributesW"', '"GetFileAttributesA"'),
        'receiver.' native,
        'GetFileAttributesW(' path ')',
        'GetFileAttributesW(' native ')',
        'DllCall("GetFileAttributesW", "WStr", ' path ', "UInt", extra)',
        'DllCall("GetFileAttributesW", "WStr", A_MyDocuments "\..\outside.cfg", "UInt")']
    {
        result := ExtensionEvidenceScanText(unsafe, "UncertainMetadata.ahk", false)
        ; Passing the scalar result of a real metadata call is permitted.
        ; The same spelling as a custom function alone never confers evidence.
        if unsafe = 'GetFileAttributesW(' native ')'
        {
            if result.Unknown || result.Records.Length != 1 || result.Records[1].Operation != "getfileattributesw"
                return false
        }
        else if !result.Unknown
            return false
    }
    dynamic := ExtensionEvidenceScanText('attributes := DllCall("GetFileAttributesW", "WStr", clientFolder "\tes3mp-client-default.cfg", "UInt")', "DynamicMetadata.ahk", false)
    if !dynamic.Unknown || dynamic.Records.Length || dynamic.Notes.Length != 1
        || dynamic.Notes[1].Operation != "GetFileAttributesW (path argument 3)"
        || ExtensionReviewAnalysisAccessHint(dynamic.Notes[1].Operation) != "Read Only"
        return false
    ; Spans retain exact 1-based offsets after nested calls and quoted commas.
    spans := []
    args := ExtensionEvidenceArguments(' "a,b", Format("{:d}", 1), A_MyDocuments "\fixture" ', spans)
    if !IsObject(args) || args.Length != 3 || spans.Length != 3
        return false
    input := ' "a,b", Format("{:d}", 1), A_MyDocuments "\fixture" '
    for index, span in spans
        if Trim(SubStr(input, span.Start, span.Length)) != args[index]
            return false
    return true
}


CheckExtensionEnvironmentFixture()
{
    global MacroRoot, MacroItems
    if !CheckExtensionFileEvidenceFixture() || !CheckExtensionGroupedWarningFixture()
        || !CheckExtensionTroubleshootingFixture() || !CheckExtensionConsolidatedDiagnosticsFixture()
        || !CheckExtensionStructuredEvidenceFixture() || !CheckExtensionNumericLocalPathFixture()
        || !CheckExtensionLocalSessionPathFixture() || !CheckExtensionLocalLogEvidenceFixture()
        || !CheckExtensionConfigAndHotkeyEvidenceFixture()
        return false
    original := MacroRoot, originalItems := MacroItems
    root := A_Temp "\tes3np-environment-check-" NewLauncherFileId()
    first := root "\package-20261211000000-" NewLauncherFileId()
    second := root "\package-20261211000001-" NewLauncherFileId()
    try
    {
        MacroRoot := root
        DirCreate(first), DirCreate(second)
        if !CheckExtensionSelectedTransactionFixture(root)
            return false
        for folder in [first, second]
            FileAppend("[Macro]" Chr(10) "Name=Fixture", folder "\.tes3np-package.ini", "UTF-8-RAW")
        firstData := ExtensionDataDirectory(first, true)
        secondData := ExtensionDataDirectory(second, true)
        if firstData = secondData || !DirExist(firstData "\logs") || !DirExist(secondData "\temp")
            return false
        FileAppend("one", firstData "\settings.ini", "UTF-8-RAW")
        FileAppend("two", secondData "\settings.ini", "UTF-8-RAW")
        code := 'global ExampleDataDir := A_AppData "\TES3NP-fixture"' Chr(13) Chr(10)
            . 'FileAppend("test", ExampleDataDir "\test.log", "UTF-8-RAW")' Chr(13) Chr(10) "^!j::return" Chr(13) Chr(10)
        path := second "\sample.ahk"
        FileAppend(code, path, "UTF-8-RAW")
        scan := ExtensionScanPaths(second)
        if scan.Paths.Length != 1 || !scan.Paths[1].Rewrite
            return false
        key := scan.Paths[1].Key
        if !ExtensionPathsOverlap(key, key "\settings.ini") || ExtensionPathsOverlap(key, key "-other")
            return false
        ; External references alone are informational on Run, not consent
        ; and not an excuse to suppress the staged import review.
        MacroItems := []
        alone := ExtensionReviewPaths(second, second)
        if !alone.External.Length || ExtensionReviewNeedsPrompt(alone, "Run")
            || !ExtensionReviewNeedsPrompt(alone, "Install")
            || CheckExtensionPathReview(second, "Fixture", false, second, "Run") != "informational"
            || !EnsureExtensionPathReviewed({Folder: second, Name: "Fixture"})
            || IniRead(second "\.tes3np-package.ini", "PathReview", "Status", "") != ""
            return false
        unknown := {Files: [], Potential: [], Hotkeys: [], External: [], Unknown: true}
        if ExtensionReviewNeedsPrompt(unknown, "Run") || !ExtensionReviewNeedsPrompt(unknown, "Update")
            return false
        for kind in ["Files", "Potential", "Hotkeys"]
        {
            unknown.%kind%.Push(1)
            if !ExtensionReviewNeedsPrompt(unknown, "Run")
                return false
            unknown.%kind%.Pop()
        }
        FileAppend(code, first "\sample.ahk", "UTF-8-RAW")
        MacroItems := [{Folder: first, Name: "First fixture", Kind: "Macro", ProcessHandle: 0}]
        hotkeyIncoming := root "\hotkey-incoming", hotkeyPeer := root "\hotkey-peer"
        DirCreate(hotkeyIncoming), DirCreate(hotkeyPeer)
        FileAppend('Hotkey("^!F8 Up", Callback)', hotkeyIncoming "\keys.ahk", "UTF-8-RAW")
        FileAppend('Hotkey("!^F8", Callback)' Chr(10) 'Hotkey(selected, Callback)' Chr(10)
            . 'Hotkey("F9", "Off")', hotkeyPeer "\keys.ahk", "UTF-8-RAW")
        MacroItems := [{Folder: hotkeyPeer, Name: "Hotkey peer", Kind: "Macro", ProcessHandle: 0}]
        hotkeyReview := ExtensionReviewPaths(hotkeyIncoming)
        if !hotkeyReview.Unknown || hotkeyReview.Hotkeys.Length != 1 || hotkeyReview.Hotkeys[1].Key != "^!f8"
            || !InStr(ExtensionReviewAnalysisText(hotkeyReview, "Incoming fixture"), "Hotkey peer:")
            || !InStr(ExtensionReviewAnalysisText(hotkeyReview, "Incoming fixture"), "Operation: Hotkey")
            || hotkeyReview.Files.Length || hotkeyReview.Potential.Length || hotkeyReview.External.Length
            return false
        MacroItems := [{Folder: first, Name: "First fixture", Kind: "Macro", ProcessHandle: 0}]
        review := ExtensionReviewPaths(second)
        if review.Files.Length != 1 || review.Files[1].Peers[1].Name != "First fixture" || review.Hotkeys.Length != 1
            || !ExtensionReviewNeedsPrompt(review, "Run")
            return false
        FileAppend(Chr(10) 'FileAppend("x", A_AppData "\fixture\" runtimeName)', first "\sample.ahk", "UTF-8-RAW")
        incomplete := ExtensionReviewPaths(second)
        if !incomplete.Unknown || !InStr(ExtensionReviewAnalysisText(incomplete, "Incoming fixture"), "First fixture:")
            || !InStr(ExtensionReviewAnalysisText(incomplete, "Incoming fixture"), "sample.ahk, line ")
            || !InStr(ExtensionReviewAnalysisText(incomplete, "Incoming fixture"), "Operation: FileAppend")
            return false
        ExtensionWriteText(first "\sample.ahk", code, "UTF-8-RAW")
        if !ExtensionRedirectPath(second, scan.Paths[1], "redirect-" NewLauncherFileId())
            return false
        if ExtensionScanPaths(second).Paths.Length || !(FileRead(first "\sample.ahk", "UTF-8") == code)
            return false
        snapshot := MacroSourceSnapshot(first)
        if !IsObject(snapshot) || !SaveMacroSourceSnapshot(first, snapshot)
            || !MarkExtensionPathReviewed(first, "accepted") || !ExtensionPathReviewCurrent(first)
            return false
        FileAppend("local", firstData "\trace.log", "UTF-8-RAW")
        if !ExtensionPathReviewCurrent(first)
            return false
        FileAppend(Chr(10) "; source changed", first "\sample.ahk", "UTF-8-RAW")
        if ExtensionPathReviewCurrent(first)
            return false
        RemoveOwnedExtensionPackage(second)
        if DirExist(second) || FileRead(firstData "\settings.ini", "UTF-8") != "one"
            return false
        third := root "\package-20261211000002-" NewLauncherFileId()
        DirCreate(third)
        FileAppend("[Macro]" Chr(10) "Name=Fixture", third "\.tes3np-package.ini", "UTF-8-RAW")
        data := ExtensionDataDirectory(third)
        if !ExtensionCopyLegacyData(third, data, firstData, ["settings.ini"])
            || FileRead(data "\settings.ini", "UTF-8") != "one"
            || ExtensionCopyLegacyData(third, data, firstData, ["settings.ini"])
            return false
        ; Declared compatibility is independent of the displayed name.
        for folder in [first, third]
            FileAppend("[Macro]" Chr(10) "DataProtocol=1" Chr(10) "[Data]" Chr(10) "Family=fixture" Chr(10) "Files=settings.ini",
                folder "\macro.ini", "UTF-8-RAW")
        spec := ExtensionDataTransferSpec(third)
        sourceItem := {Folder: first, Name: "Other name", Kind: "Macro", Entry: "sample.ahk", ProcessHandle: 0}
        targetItem := {Folder: third, Name: "Fixture", Kind: "Macro", ProcessHandle: 0}
        MacroItems := [sourceItem, targetItem]
        ; A descriptor without Entry must not adopt pending portable data,
        ; and must still discover the existing compatible peer.
        if IsObject(PortablePendingExtensionSource(targetItem, spec))
            return false
        candidates := ExtensionTransferSources(targetItem, spec)
        if candidates.Length != 1 || candidates[1].Item != sourceItem || candidates[1].Root != firstData
            return false
        IniWrite("different", first "\macro.ini", "Data", "Family")
        if ExtensionTransferSources(targetItem, spec).Length
            return false
        IniWrite("fixture", first "\macro.ini", "Data", "Family")
        sourceItem.Launching := true
        if ExtensionTransferWritersStopped(targetItem)
            return false
        sourceItem.Launching := false
        ; Explicit re-import retains unrelated data and the original destination.
        FileAppend("previous", data "\settings.ini", "UTF-8-RAW")
        FileAppend("keep", data "\unlisted.txt", "UTF-8-RAW")
        expected := ExtensionTransferFileHashes(firstData, ["settings.ini"])
        backup := CopyCompatibleExtensionData(third, firstData, ["settings.ini"], expected)
        if !IsPlainLauncherFolder(backup) || FileRead(backup "\settings.ini", "UTF-8") != "oneprevious"
            || FileRead(data "\settings.ini", "UTF-8") != "one"
            || FileRead(data "\unlisted.txt", "UTF-8") != "keep"
            || FileRead(firstData "\settings.ini", "UTF-8") != "one"
            return false
        ; Simulate interruption after moving the original out of the way.
        stage := third "\.tes3np-data-import-" NewLauncherFileId()
        DirCreate(stage "\replacement")
        FileAppend("tes3np-data-import-v1", stage "\pending", "UTF-8-RAW")
        DirMove(data, stage "\backup")
        if !ExtensionDataImportPending(third) || !RecoverExtensionDataImports(third)
            || ExtensionDataImportPending(third) || FileRead(data "\unlisted.txt", "UTF-8") != "keep"
            return false
        if !CheckManagedDataRecoveryFixture(root)
            return false
        RemoveOwnedExtensionPackage(third)
        return !DirExist(third) && FileRead(firstData "\settings.ini", "UTF-8") = "one"
    }
    catch
        return false
    finally
    {
        MacroRoot := original, MacroItems := originalItems
        try DeleteLauncherStagingTree(root)
    }
}


CheckManagedDataRecoveryFixture(root)
{
    sentinel := root "\managed-data-sentinel.txt"
    FileAppend("outside", sentinel, "UTF-8-RAW")
    for mode in ["prepared", "rollback", "committed", "changed", "damaged-backup",
        "first-run", "first-run-installed", "corrupt", "legacy-ambiguous", "multiple"]
    {
        folder := root "\package-20261211000003-" NewLauncherFileId()
        stage := folder "\.tes3np-data-import-" NewLauncherFileId()
        data := folder "\.tes3np-data", replacement := stage "\replacement", backup := stage "\backup"
        marker := stage "\pending"
        DirCreate(replacement)
        FileAppend("[Macro]" Chr(10) "Name=Fixture", folder "\.tes3np-package.ini", "UTF-8-RAW")
        FileAppend("new", replacement "\settings.ini", "UTF-8-RAW")
        firstRun := mode = "first-run" || mode = "first-run-installed"
        if !firstRun
        {
            DirCreate(data)
            FileAppend("old", data "\settings.ini", "UTF-8-RAW")
        }
        original := ExtensionDataTreeSnapshot(data)
        proposed := ExtensionDataTreeSnapshot(replacement)
        record := ExtensionDataImportJournal(original, proposed)
        FileAppend(mode = "corrupt" ? "tes3np-data-import-v2" : mode = "legacy-ambiguous"
            ? "tes3np-data-import-v1" : record, marker, "UTF-8-RAW")
        if mode = "multiple"
        {
            other := folder "\.tes3np-data-import-" NewLauncherFileId()
            DirCreate(other)
            FileAppend(record, other "\pending", "UTF-8-RAW")
        }
        if mode = "rollback" || mode = "committed" || mode = "changed"
            || mode = "damaged-backup" || mode = "legacy-ambiguous"
            DirMove(data, backup)
        if mode = "committed" || mode = "changed" || mode = "damaged-backup"
            || mode = "legacy-ambiguous" || mode = "first-run-installed"
            DirMove(replacement, data)
        if mode = "changed"
            FileAppend("changed", data "\settings.ini", "UTF-8-RAW")
        if mode = "damaged-backup"
            FileAppend("changed", backup "\settings.ini", "UTF-8-RAW")
        beforeData := ExtensionDataTreeSnapshot(data)
        beforeBackup := ExtensionDataTreeSnapshot(backup)
        beforeReplacement := ExtensionDataTreeSnapshot(replacement)
        blocked := mode = "changed" || mode = "damaged-backup" || mode = "corrupt"
            || mode = "legacy-ambiguous" || mode = "multiple"
        if !ExtensionDataImportPending(folder) || RecoverExtensionDataImports(folder) = blocked
            return false
        if blocked
        {
            if !ExtensionDataImportPending(folder)
                || !(ExtensionDataTreeSnapshot(data) == beforeData)
                || !(ExtensionDataTreeSnapshot(backup) == beforeBackup)
                || !(ExtensionDataTreeSnapshot(replacement) == beforeReplacement)
                return false
        }
        else
        {
            expected := mode = "committed" || mode = "first-run-installed" ? proposed : original
            if ExtensionDataImportPending(folder) || !(ExtensionDataTreeSnapshot(data) == expected)
                || !RecoverExtensionDataImports(folder)
                return false
            if mode = "committed" && !(ExtensionDataTreeSnapshot(backup) == original)
                return false
        }
        if FileRead(sentinel, "UTF-8") != "outside"
            return false
    }
    return true
}


; Exercise both the initiating and closing messages through the production
; OnMessage handlers. Directly calling the close action would miss reentrancy.
CheckExtensionReviewSmoke()
{
    global LauncherGui, LauncherScale, LauncherHeading
    LauncherScale := 100, LauncherHeading := 0
    LauncherGui := Gui("-Caption -Border", "Extension review smoke")
    try
    {
        InitButtonPainter()
        WriteMenuSmokeProgress("PHASE | Native extension review regression")
        RunMenuSmokeCase("Extension path review input dispatch", () => CheckExtensionReviewInputDispatch())
        LauncherGui.Destroy()
    }
    catch Error as err
    {
        detail := Format("FAIL: extension review - {} in {} at line {}: {}", Type(err), err.What, err.Line, SanitizeDiagnosticText(err.Message))
        WriteMenuSmokeProgress(detail)
        ExitApp(217)
    }
    WriteMenuSmokeProgress("COMPLETE | Compiled extension review smoke test")
    ExitApp(0)
}

CheckExtensionReviewInputDispatch()
{
    global LauncherGui, CharacterPage, ButtonFaces, LauncherScale, AccessibilityTextSize, MacroItems, MacroRoot
    global LauncherRestoreModalDepth
    originalRestoreDepth := LauncherRestoreModalDepth
    originalLauncher := LauncherGui, originalBook := CharacterPage
    originalScale := LauncherScale, originalTextSize := AccessibilityTextSize, originalItems := MacroItems, originalRoot := MacroRoot
    root := A_Temp "\tes3np-review-input-" NewLauncherFileId()
    customFolder := A_Temp "\tes3np-amendment-input-" NewLauncherFileId()
    owner := Gui("-Caption -DPIScale", "Extension input fixture")
    source := 'global FixtureDataDir := A_AppData "\tes3np-review-fixture-abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz"' Chr(10)
        . 'global FixtureLogDir := A_AppData "\tes3np-review-logs-abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz"' Chr(10)
        . 'FileAppend("a", FixtureDataDir "\settings.ini", "UTF-8-RAW")' Chr(10)
        . 'FileAppend("b", FixtureLogDir "\activity.log", "UTF-8-RAW")' Chr(10)
    try
    {
        LauncherGui := owner, CharacterPage := 0, MacroRoot := root
        DirCreate(customFolder)
        peer := root "\peer"
        DirCreate(peer)
        FileAppend(source, peer "\fixture.ahk", "UTF-8-RAW")
        primaryPeer := {Folder: peer, Name: "Installed fixture", Kind: "Macro", ProcessHandle: 0}
        MacroItems := [primaryPeer]
        secondPeer := root "\peer-two"
        DirCreate(secondPeer)
        ; The input dispatcher must tolerate a launcher without a built viewport.
        if ReleaseMenuScroll()
            throw Error("Unexpected active menu drag before extension input fixture.")
        ResetThemedPointerState()
        owner.Show("w340 h120")
        OnMessage(0x0201, PressButton)
        OnMessage(0x0202, ReleaseButton)
        OnMessage(0x0215, HandleCaptureLost)
        OnMessage(0x0100, HandleThemedButtonKey)
        CheckThemedReleaseIsolation(owner)
        for index, action in ["accept", "resolve", "cancel", "partial", "many", "deferred-cancel",
            "warning-accept", "warning-cancel", "warning-extra"]
        {
            WriteMenuSmokeProgress("TEST | Extension review " action " | START")
            caseBegan := A_TickCount
            LauncherScale := (index = 2 || index = 8) ? 50 : index = 4 ? 70 : 100
            AccessibilityTextSize := (index = 1 || index = 7) ? "Normal" : (index = 2 || index = 8) ? "Large" : "Extra Large"
            folder := root "\import-20261211000000-" NewLauncherFileId()
            DirCreate(folder)
            path := folder "\fixture.ahk"
            fixtureSource := source
            MacroItems := [primaryPeer]
            ; Reproduce the one-file review where clearing the last checkbox
            ; must disable Fix, not merely change the native checkmark.
            if action = "cancel"
                fixtureSource := 'global FixtureDataDir := A_AppData "\tes3np-review-fixture-abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz"' Chr(10)
                    . 'FileAppend("a", FixtureDataDir "\settings.ini", "UTF-8-RAW")' Chr(10)
            if action = "many"
            {
                Loop 10
                    fixtureSource .= 'global Extra' A_Index ' := A_AppData "\tes3np-review-extra\file-' A_Index '.ini"' Chr(10)
                        . 'FileAppend("x", Extra' A_Index ')' Chr(10)
                ExtensionWriteText(peer "\fixture.ahk", fixtureSource, "UTF-8-RAW")
                ExtensionWriteText(secondPeer "\fixture.ahk", fixtureSource, "UTF-8-RAW")
                MacroItems.Push({Folder: secondPeer, Name: "Second installed fixture", Kind: "Macro", ProcessHandle: 0})
            }
            warningOnly := InStr(action, "warning-") = 1
            if warningOnly
            {
                MacroItems := []
                ; Known external file and directory accesses, plus an unresolved path.
                fixtureSource .= Chr(10) 'DirCreate(FixtureDataDir)' Chr(10)
                    . 'FileAppend("unverified", UnknownFixturePath)' Chr(10)
                if action = "warning-extra"
                {
                    ; Two installed peers with unresolved operations but no
                    ; confirmed path collision. Never execute these scripts.
                    peerCode := "#Requires AutoHotkey v2.0" Chr(10)
                        . 'FileAppend("unverified", UnknownFixturePath)' Chr(10)
                    ExtensionWriteText(peer "\fixture.ahk", peerCode, "UTF-8-RAW")
                    ExtensionWriteText(secondPeer "\fixture.ahk", peerCode, "UTF-8-RAW")
                    MacroItems := [primaryPeer, {Folder: secondPeer, Name: "Second installed fixture", Kind: "Macro", ProcessHandle: 0}]
                }
            }
            FileAppend(fixtureSource, path, "UTF-8-RAW")
            state := {Done: false, Result: "", Failure: 0, Sent: false, Started: A_TickCount,
                Action: action, Phase: action = "many" ? -3 : 0, Review: 0, AmendmentPhase: 0,
                CustomFolder: customFolder, Entered: false, ReviewSeen: false, AmendmentSeen: false, InitialHandle: 0,
                PresentationWaits: Map(), FinalHandle: 0, FinalPressStarted: 0, FinalInput: "not queued",
                BeforeAmendment: 0,
                ExpectedFiles: warningOnly ? 0 : action = "many" ? 12 : action = "cancel" ? 1 : 2,
                WarningOnly: warningOnly,
                Caption: warningOnly ? (action = "warning-cancel" ? "Cancel Upload" : "Finish and Upload")
                    : action = "accept" ? "Ignore Conflicts and Upload"
                    : action = "resolve" ? "Amend 2 Conflicts and Upload"
                    : action = "partial" ? "Amend 1 Conflict and Upload" : "Cancel Extension Upload",
                Message: (index = 2 || index = 8) ? 0x0100 : 0x0202}
            button := AddStyledButton(owner, 10, 10, 300, 40, "Review fixture",
                RunExtensionReviewInputFixture.Bind(folder, state))
            ButtonFaces[button.Hwnd].DeferredAction := true
            state.InitialHandle := button.Hwnd
            probe := PollExtensionReviewInputFixture.Bind(state)
            SetTimer(probe, 25)
            try
            {
                StartExtensionReviewFixtureAction(state)
                while !state.Done
                    Sleep(20)
                if IsObject(state.Failure)
                    throw state.Failure
                expected := (action = "accept" || action = "partial" || action = "warning-accept" || action = "warning-extra")
                    ? "accepted" : action = "resolve" ? "resolved" : false
                if !state.Sent || state.Result != expected
                    throw Error("Extension review choice did not return the expected result.")
                if (action = "resolve" || action = "partial") && state.AmendmentPhase != 3
                    throw Error("Amendment confirmation was not dispatched through the production popup.")
                if action = "many" && state.AmendmentPhase != 3
                    throw Error("The large amendment popup did not restore the original review.")
                if !IsObject(state.Review) || !state.Review.Closed || state.Review.CallbackDepth
                    throw Error("Review callbacks did not finish before disposal.")
                ; Exercise late notifications with the actual disposed review state.
                ExtensionReviewRefresh(state.Review)
                ExtensionReviewScroll(state.Review, 0, 1)
                ExtensionReviewCopyPath(state.Review, 0)
                ExtensionReviewReconcile(state.Review)
                ExtensionReviewClose(state.Review, "accept")
                if LauncherRestoreModalDepth != originalRestoreDepth
                    throw Error("Conflict review leaked its native restore scope.")
                if !DllCall("IsWindowEnabled", "Ptr", owner.Hwnd)
                    || WinExist("tes3np - Extension Conflict Detected ahk_pid " DllCall("GetCurrentProcessId", "UInt"))
                    || WinExist("tes3np - Amend Extension Conflicts ahk_pid " DllCall("GetCurrentProcessId", "UInt"))
                    || WinExist("tes3np - Extension Warnings ahk_pid " DllCall("GetCurrentProcessId", "UInt"))
                    throw Error("Extension review did not release its modal owner.")
                if action = "resolve"
                {
                    if ExtensionScanPaths(folder).Paths.Length
                        || !InStr(FileRead(path, "UTF-8"), 'A_ScriptDir "\.tes3np-data\redirect-')
                        throw Error("Resolved source did not use owned storage.")
                }
                else if action = "partial"
                {
                    remaining := ExtensionReviewPaths(folder)
                    if remaining.Files.Length != 1 || state.Phase != 3
                        throw Error("Partial selection did not require a second informed decision.")
                }
                else if !(FileRead(path, "UTF-8") == fixtureSource)
                    throw Error("Accept or cancel unexpectedly changed source.")
            }
            finally
            {
                SetTimer(probe, 0)
                DestroyBookControl(button)
            }
            WriteMenuSmokeProgress("TEST | Extension review " action " | PASS | " (A_TickCount - caseBegan) " ms")
        }
        FileAppend("PASS: extension review long paths, full text and action geometry fit at Normal, Large and Extra Large text." Chr(10), "*")
        FileAppend("PASS: extension review accept, resolve, partial acceptance and cancel return through real mouse/key dispatch." Chr(10), "*")
        FileAppend("PASS: extension review single-file native row and Select All input updates count, caption and enabled state." Chr(10), "*")
        FileAppend("PASS: extension review native scrollbar navigation preserves off-screen selection and complete path access." Chr(10), "*")
        FileAppend("PASS: extension review defers close during active callbacks and ignores disposed notifications." Chr(10), "*")
        FileAppend("PASS: warning-only upload review has fixed controls, troubleshooting details, retained paths and explicit accept/cancel." Chr(10), "*")
    }
    finally
    {
        OnMessage(0x0201, PressButton, 0)
        OnMessage(0x0202, ReleaseButton, 0)
        OnMessage(0x0215, HandleCaptureLost, 0)
        OnMessage(0x0100, HandleThemedButtonKey, 0)
        try DestroyScaledMenu(owner)
        LauncherGui := originalLauncher, CharacterPage := originalBook
        LauncherScale := originalScale, AccessibilityTextSize := originalTextSize
        MacroItems := originalItems, MacroRoot := originalRoot
        try DeleteLauncherStagingTree(root)
        try DeleteLauncherStagingTree(customFolder)
    }
}

; Dispatch the initiating native click in two acknowledged steps. A queued
; mouse-up is not evidence that the preceding mouse-down captured its target.
StartExtensionReviewFixtureAction(state)
{
    global ButtonFaces, PressedButton
    handle := state.InitialHandle
    if !ButtonFaces.Has(handle) || !DllCall("IsWindowVisible", "Ptr", handle)
        || !DllCall("IsWindowEnabled", "Ptr", handle)
        || !DllCall("IsWindowEnabled", "Ptr", ButtonFaces[handle].Window)
        throw Error("Initiating review button or its owner is not ready.")
    if state.Message = 0x0100
    {
        if !PostExtensionReviewFixtureAction(handle, state.Message)
            throw Error("Could not post initiating review key input.")
        WriteMenuSmokeProgress("PHASE | Extension review " state.Action " key posted")
        return
    }
    if PressedButton || DllCall("GetCapture", "Ptr")
        throw Error("Initiating review click inherited an active capture.")
    point := 5 | (5 << 16)
    if !DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0201, "Ptr", 1, "Ptr", point, "Int")
        throw Error("Could not post initiating review press.")
    began := A_TickCount
    while PressedButton != handle || DllCall("GetCapture", "Ptr") != handle
    {
        if A_TickCount - began >= 1000
            throw Error("Initiating review press did not acquire native capture.")
        Sleep(10)
    }
    WriteMenuSmokeProgress("PHASE | Extension review " state.Action " press captured")
    if !DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0202, "Ptr", 0, "Ptr", point, "Int")
        throw Error("Could not post initiating review release.")
    WriteMenuSmokeProgress("PHASE | Extension review " state.Action " release posted")
}

PostExtensionReviewFixtureAction(handle, message)
{
    if message = 0x0100
        return !!DllCall("PostMessageW", "Ptr", handle, "UInt", message, "Ptr", 0x0D, "Ptr", 0, "Int")
    ; Dispatch a matched down/up pair to the actual native button.
    point := 5 | (5 << 16)
    return !!DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0201, "Ptr", 1, "Ptr", point, "Int")
        && !!DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0202, "Ptr", 0, "Ptr", point, "Int")
}

QueueExtensionReviewFixtureFinalAction(state, handle)
{
    global ButtonFaces, PressedButton
    if state.FinalHandle || state.Sent || !ButtonFaces.Has(handle)
        || !DllCall("IsWindowVisible", "Ptr", handle) || !DllCall("IsWindowEnabled", "Ptr", handle)
        || !DllCall("IsWindowEnabled", "Ptr", ButtonFaces[handle].Window)
        throw Error("Final review button or its owner is not ready.")
    if state.Message = 0x0100
    {
        if !PostExtensionReviewFixtureAction(handle, state.Message)
            throw Error("Could not post final review key.")
        state.Sent := true, state.FinalInput := "key posted"
        WriteMenuSmokeProgress("PHASE | Extension review " state.Action " final key posted")
        return
    }
    if PressedButton || DllCall("GetCapture", "Ptr")
        throw Error("Final review click inherited an active capture.")
    state.FinalHandle := handle, state.FinalPressStarted := A_TickCount, state.FinalInput := "press posted"
    point := 5 | (5 << 16)
    if !DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0201, "Ptr", 1, "Ptr", point, "Int")
        throw Error("Could not post final review press.")
    WriteMenuSmokeProgress("PHASE | Extension review " state.Action " final press posted")
}

PollExtensionReviewFixtureFinalAction(state)
{
    global ButtonFaces, PressedButton
    handle := state.FinalHandle
    if !handle
        return false
    if !ButtonFaces.Has(handle) || !DllCall("IsWindow", "Ptr", handle)
        || !DllCall("IsWindowEnabled", "Ptr", ButtonFaces[handle].Window)
        throw Error("Final review button disappeared or lost its enabled owner before release.")
    ; Yield to the actual window message dispatcher between timer ticks.
    ; Do not repost or invoke the production callback directly.
    if PressedButton != handle || DllCall("GetCapture", "Ptr") != handle
    {
        if A_TickCount - state.FinalPressStarted >= 1000
            throw Error("Final review press did not acquire native capture.")
        return true
    }
    WriteMenuSmokeProgress("PHASE | Extension review " state.Action " final press captured")
    point := 5 | (5 << 16)
    if !DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0202, "Ptr", 0, "Ptr", point, "Int")
        throw Error("Could not post final review release.")
    state.FinalHandle := 0, state.Sent := true, state.FinalInput := "release posted"
    WriteMenuSmokeProgress("PHASE | Extension review " state.Action " final release posted")
    return true
}

CheckThemedReleaseIsolation(owner)
{
    global PressedButton
    hits := {Count: 0}
    button := AddStyledButton(owner, 10, 10, 300, 40, "Input isolation fixture", (*) => hits.Count += 1)
    handle := button.Hwnd, point := 5 | (5 << 16)
    try
    {
        ResetThemedPointerState()
        ReleaseButton(0, point, 0x0202, handle)
        if hits.Count || PressedButton
            throw Error("Unmatched mouse release activated a themed button.")
        DllCall("EnableWindow", "Ptr", owner.Hwnd, "Int", 0)
        PressButton(1, point, 0x0201, handle)
        ReleaseButton(0, point, 0x0202, handle)
        ActivateThemedButton(handle)
        if hits.Count || PressedButton
            throw Error("Disabled modal owner accepted themed input.")
        DllCall("EnableWindow", "Ptr", owner.Hwnd, "Int", 1)
        PressButton(1, point, 0x0201, handle)
        if PressedButton != handle || DllCall("GetCapture", "Ptr") != handle
            throw Error("Themed press did not capture its own button.")
        HandleCaptureLost(0, 0, 0x0215, handle)
        DllCall("ReleaseCapture")
        ReleaseButton(0, point, 0x0202, handle)
        if hits.Count || PressedButton
            throw Error("Capture loss allowed an orphaned release to activate.")
        PressButton(1, point, 0x0201, handle)
        ReleaseButton(0, 0xFFFF, 0x0202, handle)
        if hits.Count || PressedButton
            throw Error("Outside mouse release activated a themed button.")
        PressButton(1, point, 0x0201, handle)
        ReleaseButton(0, point, 0x0202, handle)
        if hits.Count != 1 || PressedButton
            throw Error("Matched themed mouse click did not activate exactly once.")
        ReleaseButton(0, point, 0x0202, handle)
        if hits.Count != 1
            throw Error("Duplicate release activated a themed button.")
    }
    finally
    {
        DllCall("EnableWindow", "Ptr", owner.Hwnd, "Int", 1)
        ResetThemedPointerState()
        DestroyBookControl(button)
    }
}

RunExtensionReviewInputFixture(folder, state, *)
{
    state.Entered := true
    WriteMenuSmokeProgress("PHASE | Extension review " state.Action " callback entered")
    try state.Result := CheckExtensionPathReview(folder, "Conflict review fixture with a deliberately long extension display name", true)
    catch Error as err
        state.Failure := err
    finally state.Done := true
}

PollExtensionReviewInputFixture(state)
{
    try PollExtensionReviewInputFixtureCore(state)
    catch Error as err
    {
        WriteMenuSmokeProgress("TEST | Extension review " state.Action " | FAIL | " (A_TickCount - state.Started) " ms")
        WriteMenuSmokeProgress("FAIL: extension review input: " SanitizeDiagnosticText(err.Message))
        ExitApp(217)
    }
}

PollExtensionReviewInputFixtureCore(state)
{
    global ButtonFaces, LauncherRestoreModalDepth, PressedButton
    if state.Done
        return
    if A_TickCount - state.Started > 15000
    {
        WriteMenuSmokeProgress("TEST | Extension review " state.Action " | FAIL | " (A_TickCount - state.Started) " ms")
        pending := ButtonFaces.Has(state.InitialHandle) && ButtonFaces[state.InitialHandle].HasOwnProp("ActionPending")
            && ButtonFaces[state.InitialHandle].ActionPending
        visible := !!WinExist((state.WarningOnly ? "tes3np - Extension Warnings" : "tes3np - Extension Conflict Detected")
            " ahk_pid " DllCall("GetCurrentProcessId", "UInt"))
        WriteMenuSmokeProgress("FAIL: extension review input did not return. Review phase " state.Phase ", amendment phase " state.AmendmentPhase
            ". Entered " (state.Entered ? 1 : 0) ", review seen " (state.ReviewSeen ? 1 : 0)
            ", review visible " (visible ? 1 : 0) ", amendment seen " (state.AmendmentSeen ? 1 : 0)
            ", presentation waits " state.PresentationWaits.Count
            ", initial pending " (pending ? 1 : 0) ", initial pressed " (PressedButton = state.InitialHandle ? 1 : 0)
            ", initial captured " (DllCall("GetCapture", "Ptr") = state.InitialHandle ? 1 : 0)
            ", final input " state.FinalInput ", final sent " (state.Sent ? 1 : 0) ".")
        ExitApp(217)
    }
    if PollExtensionReviewFixtureFinalAction(state)
        return
    ; Resolve/partial/many use the actual new destination modal. Do not
    ; stop polling merely because the initial resolve button was sent.
    if state.Action = "resolve" || state.Action = "partial" || state.Action = "many"
        if PollExtensionAmendmentInputFixture(state)
            return
    if state.Sent
        return
    if state.Action = "many" && state.Phase = -2
    {
        for handle, face in ButtonFaces
        {
            if face.HasOwnProp("IsLabel") || !DllCall("IsWindowVisible", "Ptr", handle)
                || face.Gui.Title != "tes3np - Affected Extensions" || face.Control.Text != "Close"
                continue
            if !ExtensionReviewFixturePresented(state, face.Gui, "affected")
                return
            found := false
            for control in face.Gui
                if control.Type = "ListBox" && DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x018B, "Ptr", 0, "Ptr", 0, "Int") = 2
                    found := true
            if !found || !state.Review.PopupOpen || DllCall("IsWindowEnabled", "Ptr", state.Review.Panel.Hwnd)
                throw Error("Affected extensions popup lost a peer or its owner lock.")
            if !DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0100, "Ptr", 0x0D, "Ptr", 0, "Int")
                throw Error("Could not dismiss affected extensions popup.")
            state.Phase := -1
            return
        }
        return
    }
    for handle, face in ButtonFaces
    {
        if face.HasOwnProp("IsLabel") || !DllCall("IsWindowVisible", "Ptr", handle)
            || face.Gui.Title != (state.WarningOnly ? "tes3np - Extension Warnings" : "tes3np - Extension Conflict Detected")
            continue
        panel := face.Gui
        review := panel.ExtensionReviewState
        if !IsObject(review) || review.Closed || review.CallbackDepth
            continue
        if !ExtensionReviewFixturePresented(state, panel, "comparison")
            return
        state.Review := review
        if !state.ReviewSeen
        {
            state.ReviewSeen := true
            WriteMenuSmokeProgress("PHASE | Extension review " state.Action " comparison visible")
        }
        if LauncherRestoreModalDepth < 1
            throw Error("Live conflict review lacks its native restore scope.")
        if state.WarningOnly
        {
            card := review.Cards[1]
            if state.Phase = 0
            {
                if review.DetailExpanded || !PostExtensionReviewFixtureAction(card.Details.Hwnd, 0x0100)
                    throw Error("Warning details did not start collapsed or accept native input.")
                state.Phase := 1
                return
            }
            if state.Phase = 1
            {
                if !review.DetailExpanded
                    return
                if card.Details.Text != "Hide Details" || !PostExtensionReviewFixtureAction(card.Details.Hwnd, 0x0100)
                    throw Error("Warning details did not expand through native input.")
                state.Phase := 2
                return
            }
            if state.Phase = 2
            {
                if review.DetailExpanded
                    return
                if !PostExtensionReviewFixtureAction(review.Views[1].Next.Hwnd, 0x0100)
                    throw Error("Could not post warning next-finding input.")
                state.Phase := 3
                return
            }
            if state.Phase = 3
            {
                if review.Views[1].First != 2
                    return
                if !PostExtensionReviewFixtureAction(review.Views[1].Previous.Hwnd, 0x0100)
                    throw Error("Could not post warning previous-finding input.")
                state.Phase := 4
                return
            }
            if review.Views[1].First != 1 || face.Control.Text != state.Caption
                continue
            CheckExtensionWarningVisibleCopy(panel)
            QueueExtensionReviewFixtureFinalAction(state, handle)
            return
        }
        if state.Action = "deferred-cancel"
        {
            CheckExtensionReviewVisibleCopy(panel, state.ExpectedFiles)
            ExtensionReviewRun(review, CheckExtensionReviewDeferredClose)
            state.Sent := true
            return
        }
        if state.Action = "partial"
        {
            if state.Phase = 0 && review.Review.Files.Length = 2
            {
                CheckExtensionReviewVisibleCopy(panel, 2)
                check := review.Views[1].Cards[1].Check
                check.Focus()
                ; Exercise native checkbox keyboard input, including release.
                if !DllCall("PostMessageW", "Ptr", check.Hwnd, "UInt", 0x0100, "Ptr", 0x20, "Ptr", 0, "Int")
                    || !DllCall("PostMessageW", "Ptr", check.Hwnd, "UInt", 0x0101, "Ptr", 0x20, "Ptr", 0, "Int")
                    throw Error("Could not post checkbox input.")
                state.Phase := 1
                return
            }
            if state.Phase = 1 && review.Review.Files.Length = 2 && review.Resolve.Text = state.Caption
            {
                if !ExtensionReviewSelectionMatches(review)
                    throw Error("Checkbox selection does not match its group.")
                if face.Control = review.Resolve
                {
                    if !DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0100, "Ptr", 0x0D, "Ptr", 0, "Int")
                        throw Error("Could not post partial resolution.")
                    state.Phase := 2
                    return
                }
            }
            if state.Phase = 2 && state.AmendmentPhase = 3 && review.Review.Files.Length = 1 && face.Control.Text = "Ignore Conflicts and Upload"
            {
                if review.Resolve.Enabled || review.Resolve.Text != "Amend 0 Conflicts and Upload"
                    throw Error("Residual review must not silently resolve further conflicts.")
                if review.AllowRewrite || review.Selected.Count || !ExtensionReviewSelectionMatches(review)
                    throw Error("Residual review must preserve read-only selection.")
                for control in panel
                    if control.Visible && control.HasOwnProp("ChoiceCopySource")
                        && InStr(control.ChoiceCopySource, "The launcher cannot fix these files automatically.")
                        throw Error("Residual review incorrectly describes the remaining conflicts as unamendable.")
                for card in review.Views[1].Cards
                    if card.Check.Enabled || !InStr(card.Body.Text, "File location:")
                        || InStr(card.Body.Text, "Cannot amend automatically.")
                        || ExtensionReviewFileNote(review.Rows[card.Index]) != ""
                        throw Error("Residual review lost the read-only file path or gained an amendment note.")
                state.Sent := !!DllCall("PostMessageW", "Ptr", handle, "UInt", 0x0100, "Ptr", 0x0D, "Ptr", 0, "Int")
                state.Phase := 3
                return
            }
            continue
        }
        if state.Action = "many" && state.Phase < 5
        {
            if state.Phase = -3
            {
                if review.Groups.Length != 2 || !IsObject(review.AffectedButton)
                    throw Error("Affected extension count lost a confirmed installed peer.")
                CheckExtensionReviewScrollbars(review, "before affected popup")
                if !DllCall("PostMessageW", "Ptr", review.AffectedButton.Hwnd, "UInt", 0x0100, "Ptr", 0x0D, "Ptr", 0, "Int")
                    throw Error("Could not open affected extensions popup.")
                state.Phase := -2
                WriteMenuSmokeProgress("PHASE | Extension review many affected popup queued")
                return
            }
            if state.Phase = -1
            {
                if review.PopupOpen
                    return
                if !DllCall("IsWindowEnabled", "Ptr", review.Panel.Hwnd) || !ExtensionReviewSelectionMatches(review)
                    throw Error("Affected extensions popup changed parent selection or owner lock.")
                CheckExtensionReviewVisibleCopy(panel, state.ExpectedFiles)
                CheckExtensionReviewScrollbars(review, "after affected popup")
                state.Phase := 0
                return
            }
            view := review.Views[1]
            count := ExtensionEvidenceSelectedCount(review.Review.Files, review.Selected)
            firstCard := view.Cards[1]
            if state.Phase = 0
            {
                if !ExtensionReviewSelectionMatches(review)
                    throw Error("Initial scroll selection does not match native cards.")
                if !DllCall("PostMessageW", "Ptr", firstCard.Check.Hwnd, "UInt", 0x00F5, "Ptr", 0, "Ptr", 0, "Int")
                    throw Error("Could not deselect the first file before scrolling.")
                state.Phase := 1
                return
            }
            if state.Phase = 1
            {
                if count != state.ExpectedFiles - 1
                    return
                if ExtensionReviewNativeCheck(firstCard.Check) || !view.Bar.Down.Visible
                    throw Error("First file did not deselect before scrolling.")
                if !DllCall("PostMessageW", "Ptr", view.Bar.Down.Hwnd, "UInt", 0x0201, "Ptr", 0, "Ptr", 0, "Int")
                    throw Error("Could not post Next card input.")
                state.Phase := 2
                return
            }
            if state.Phase = 2
            {
                if view.First != 2
                    return
                if count != state.ExpectedFiles - 1 || !ExtensionReviewSelectionMatches(review)
                    || !ExtensionReviewNativeCheck(firstCard.Check) || !view.Bar.Up.Visible
                    throw Error("Scrolling changed the off-screen selection.")
                if !DllCall("PostMessageW", "Ptr", view.Bar.Up.Hwnd, "UInt", 0x0201, "Ptr", 0, "Ptr", 0, "Int")
                    throw Error("Could not post Previous card input.")
                state.Phase := 3
                return
            }
            if state.Phase = 3
            {
                if view.First != 1
                    return
                if count != state.ExpectedFiles - 1 || ExtensionReviewNativeCheck(firstCard.Check)
                    || !ExtensionReviewSelectionMatches(review)
                    throw Error("Returning to the first file lost its deselection.")
                if !DllCall("PostMessageW", "Ptr", review.All.Hwnd, "UInt", 0x00F5, "Ptr", 0, "Ptr", 0, "Int")
                    throw Error("Could not restore all files after scrolling.")
                state.Phase := 4
                return
            }
            if count != state.ExpectedFiles
                return
            if !ExtensionReviewSelectionMatches(review) || !ExtensionReviewNativeCheck(firstCard.Check)
                throw Error("Restoring all files did not include the recycled cards.")
            state.Phase := 5
        }
        if state.Action = "many" && state.Phase = 5
        {
            if state.AmendmentPhase < 3
            {
                if state.AmendmentPhase = 0 && face.Control = review.Resolve
                {
                    if !PostExtensionReviewFixtureAction(handle, 0x0100)
                        throw Error("Could not open the large amendment popup.")
                    state.BeforeAmendment := review
                    state.AmendmentPhase := 1
                }
                continue
            }
            if !IsObject(state.BeforeAmendment) || !state.BeforeAmendment.Closed || state.BeforeAmendment = review
                throw Error("Back from amendment did not recreate the conflict review.")
            if !ExtensionReviewSelectionMatches(review)
                || ExtensionEvidenceSelectedCount(review.Review.Files, review.Selected) != state.ExpectedFiles
                throw Error("Back from amendment review lost the original selection.")
            state.Phase := 6
            WriteMenuSmokeProgress("PHASE | Extension review many returned comparison verified")
        }
        if state.Action = "cancel" && state.Phase < 4
        {
            ; The actual row keyboard path must clear the only conflict.
            ; No selection handler is invoked directly during these phases.
            if state.Phase = 0
            {
                CheckExtensionReviewVisibleCopy(panel, state.ExpectedFiles)
                check := review.Views[1].Cards[1].Check
                if !DllCall("PostMessageW", "Ptr", check.Hwnd, "UInt", 0x00F5, "Ptr", 0, "Ptr", 0, "Int")
                    throw Error("Could not post single-file checkbox input.")
                state.Phase := 1
                return
            }
            expectedCount := Mod(state.Phase, 2) ? 0 : state.ExpectedFiles
            if ExtensionEvidenceSelectedCount(review.Review.Files, review.Selected) != expectedCount
                return
            if !ExtensionReviewSelectionMatches(review)
                || review.Resolve.Enabled != (expectedCount > 0)
                || review.Resolve.Text != ExtensionReviewActionCaption(expectedCount, "Install")
                || !!review.All.Value != (expectedCount > 0)
                || review.Count.Text != expectedCount " of " state.ExpectedFiles " selected"
                || !!DllCall("IsWindowEnabled", "Ptr", review.Resolve.Hwnd) != (expectedCount > 0)
                throw Error("Native Select All did not synchronize the conflict action.")
            for card in review.Cards
                if card.Status.Text != ExtensionReviewCardStatus(review.Rows[card.Index], review.Selected)
                    throw Error("Native Select All did not synchronize card status.")
            ; BM_CLICK uses the actual checkbox control's click path.
            if !DllCall("PostMessageW", "Ptr", review.All.Hwnd, "UInt", 0x00F5, "Ptr", 0, "Ptr", 0, "Int")
                throw Error("Could not post native Select All click.")
            state.Phase += 1
            return
        }
        if state.Action = "cancel" && state.Phase = 4
        {
            if ExtensionEvidenceSelectedCount(review.Review.Files, review.Selected) != state.ExpectedFiles
                return
            if !ExtensionReviewSelectionMatches(review) || !review.Resolve.Enabled
                || review.Resolve.Text != ExtensionReviewActionCaption(state.ExpectedFiles, "Install")
                || !review.All.Value
                throw Error("Native Select All did not restore the selected action.")
            state.Phase := 5
        }
        if face.Control.Text != state.Caption
            continue
        try CheckExtensionReviewVisibleCopy(panel, state.ExpectedFiles)
        catch Error as err
        {
            WriteMenuSmokeProgress("FAIL: extension review text layout: " SanitizeDiagnosticText(err.Message))
            ExitApp(217)
        }
        QueueExtensionReviewFixtureFinalAction(state, handle)
        break
    }
}


; Do not run a blocking desktop probe or post modal input from an observer
; that interrupted Gui.Show/RedrawWindow before the reveal's finally ran.
ExtensionReviewFixturePresented(testState, panel, stage)
{
    if !panel.HasOwnProp("ExtensionReviewPresented") || !panel.ExtensionReviewPresented
    {
        if !testState.PresentationWaits.Has(stage)
        {
            testState.PresentationWaits[stage] := true
            WriteMenuSmokeProgress("PHASE | Extension review " testState.Action " waiting for " stage " presentation")
        }
        ; Return to the interrupted presentation thread; the next timer
        ; dispatch observes the completed reveal, under the existing watchdog.
        return false
    }
    cloak := ReadNativeCloakState(panel.Hwnd)
    if cloak != 0
        throw Error("Extension review " stage " presentation completed with native cloak state " cloak ".")
    return true
}

CheckExtensionReviewScrollbars(review, stage)
{
    if review.Views[1].Bar.Page.MaxOffset <= 1 || review.InstalledBar.Page.MaxOffset <= 1
        throw Error("Conflict comparison lost an overflowing viewport.")
    if !NativeListScrollVisibleProbe(review.Views[1].Bar, "incoming " stage)
        throw Error("Conflict comparison did not render the shared native gold scrollbar: incoming " stage ".")
    if !NativeListScrollVisibleProbe(review.InstalledBar, "installed " stage)
        throw Error("Conflict comparison did not render the shared native gold scrollbar: installed " stage ".")
    WriteMenuSmokeProgress("PHASE | Extension review many scrollbars visible " stage)
}

PollExtensionAmendmentInputFixture(testState)
{
    global ButtonFaces, LauncherRestoreModalDepth
    for handle, face in ButtonFaces
    {
        if face.HasOwnProp("IsLabel") || !DllCall("IsWindowVisible", "Ptr", handle)
            || face.Gui.Title != "tes3np - Amend Extension Conflicts"
            continue
        panel := face.Gui
        state := panel.ExtensionAmendmentState
        if state.Closed || state.Busy
            return true
        if !ExtensionReviewFixturePresented(testState, panel, "amendment")
            return true
        if !testState.AmendmentSeen
        {
            testState.AmendmentSeen := true
            WriteMenuSmokeProgress("PHASE | Extension review " testState.Action " amendment visible")
        }
        if LauncherRestoreModalDepth < 1 || !IsObject(state.Plan) || !state.Cards.Length
            throw Error("Amendment modal did not preserve its native ownership scope.")
        if testState.AmendmentPhase = 3
            return true
        if testState.Action = "many"
        {
            if testState.AmendmentPhase = 1
            {
                if state.Length != 12 || state.Cards.Length != 2 || state.Bar.Page.MaxOffset != 11
                    || !NativeListScrollVisibleProbe(state.Bar, "amendment")
                    throw Error("Amendment cards did not use bounded gold scrollbar recycling.")
                CheckExtensionAmendmentVisibleCards(state)
                card := state.Cards[1]
                if !DllCall("PostMessageW", "Ptr", card.Custom.Hwnd, "UInt", 0x00F5, "Ptr", 0, "Ptr", 0, "Int")
                    throw Error("Could not select a native custom destination radio.")
                testState.AmendmentPhase := 2
                return true
            }
            if testState.AmendmentPhase = 2
            {
                row := state.Rows[1]
                if state.Plan[row.Id].Mode != "custom"
                    return true
                if state.Confirm.Enabled || !state.Cards[1].Browse.Enabled
                    throw Error("Custom destination without a folder did not disable confirmation.")
                state.Bar.Page.Offset := state.Bar.Page.MaxOffset
                NativeListScrollApply(state.Bar)
                CheckExtensionAmendmentVisibleCards(state)
                if state.First != 11 || state.Plan[row.Id].Mode != "custom"
                    throw Error("Scrolling lost an off-screen amendment choice.")
                state.Bar.Page.Offset := 1
                NativeListScrollApply(state.Bar)
                if !ExtensionReviewNativeCheck(state.Cards[1].Custom) || state.Confirm.Enabled
                    throw Error("Recycled amendment card lost its destination mode.")
                ; Exercise the exact folder acceptance used after DirSelect.
                ; The OS picker itself remains a manual interaction check.
                if !ExtensionAmendmentSetFolder(state, row.Id, testState.CustomFolder)
                    throw Error("A valid custom folder could not be assigned.")
                ExtensionAmendmentBind(state)
                if !state.Confirm.Enabled || ExtensionAmendmentValidate(state.Review, state.Selected, state.Plan) != ""
                    || state.Cards[1].Result.Value != testState.CustomFolder "\" row.Name
                    || FileExist(testState.CustomFolder "\" row.Name)
                    throw Error("Custom folder preview did not match the safe destination.")
                if !PostExtensionReviewFixtureAction(state.Reset.Hwnd, 0x0100)
                    throw Error("Could not reset amendment destinations.")
                testState.AmendmentPhase := 4
                return true
            }
            if testState.AmendmentPhase = 4
            {
                if state.Plan[state.Rows[1].Id].Mode != "auto"
                    return true
                if !state.Confirm.Enabled || !ExtensionReviewNativeCheck(state.Cards[1].Auto)
                    || state.Plan[state.Rows[1].Id].Folder != ""
                    throw Error("Reset all did not restore automatic destinations.")
                if !PostExtensionReviewFixtureAction(state.Back.Hwnd, 0x0100)
                    throw Error("Could not go back from the amendment popup.")
                testState.AmendmentPhase := 3
                return true
            }
            return true
        }
        CheckExtensionAmendmentVisibleCards(state)
        if !state.Confirm.Enabled || ExtensionEvidenceSelectedCount(state.Review.Files, state.Selected)
            != (testState.Action = "partial" ? 1 : 2)
            throw Error("Amendment popup did not preserve selected conflicts.")
        if !PostExtensionReviewFixtureAction(state.Confirm.Hwnd, testState.Message)
            throw Error("Could not confirm the amendment plan.")
        testState.AmendmentPhase := 3
        return true
    }
    return false
}

CheckExtensionAmendmentVisibleCards(state)
{
    state.Frame.Frame.GetPos(&x, &y, &w, &h)
    for card in state.Cards
    {
        row := state.Rows[card.Index]
        if card.Original.Value != row.Key || !CheckExtensionReviewFileIcon(card.FileIcon, true)
            throw Error("Amendment card lost the original file path or icon.")
        if row.Editable
        {
            choice := state.Plan[row.Id]
            if card.Result.Value != ExtensionAmendmentPreview(row.Group, row.Key, choice)
                || ExtensionReviewNativeCheck(card.Auto) != (choice.Mode = "auto")
                || ExtensionReviewNativeCheck(card.Custom) != (choice.Mode = "custom")
                throw Error("Amendment card lost its exact destination or native radio state.")
        }
        else if card.Result.Value != row.Key || card.Auto.Enabled || card.Custom.Enabled || card.Browse.Enabled
            throw Error("Unselected amendment card was editable.")
        card.Frame.GetPos(&fx, &fy, &fw, &fh)
        if fx < x || fy < y || fx + fw > x + w + 1 || fy + fh > y + h + 1
            throw Error("Amendment card exceeded its bounded viewport.")
        previousBottom := fy
        for control in [card.Name, card.Original, card.Auto, card.Custom, card.Folder, card.Result, card.Status]
        {
            control.GetPos(&cx, &cy, &cw, &ch)
            if cx < fx || cy < previousBottom - 1 || cx + cw > fx + fw + 1 || cy + ch > fy + fh + 1
                throw Error("Amendment card controls overlap or exceed their frame.")
            previousBottom := cy + ch
        }
    }
}

; Simulate a close arriving synchronously inside an active native callback.
CheckExtensionReviewDeferredClose(state)
{
    hwnd := state.Resolve.Hwnd
    ExtensionReviewClose(state, "cancel")
    if state.Closed || state.PendingClose != "cancel"
        || !DllCall("IsWindow", "Ptr", hwnd)
        throw Error("Review destroyed controls during an active callback.")
    ExtensionReviewRefresh(state)
    if !state.Resolve.Enabled || !DllCall("IsWindow", "Ptr", hwnd)
        throw Error("Deferred close interrupted selection refresh.")
}

; Validate the visible, scaled production dialog, not its unscaled draft.
CheckExtensionReviewFileIcon(parts, shown)
{
    if parts.Length != 8
        return false
    for part in parts
        if !part.HasOwnProp("ExtensionReviewDecoration") || part.Visible != shown
            || !DllCall("IsWindow", "Ptr", part.Hwnd)
            return false
    parts[1].GetPos(, , &w, &h)
    return w > 0 && h > 0
}

CheckExtensionReviewInstalledIcons(view)
{
    for slot, entry in view.Cards
    {
        item := view.Items[view.First + slot - 1]
        expectedFile := item.Heading ? item.Text : SubStr(item.Text, 5)
        if entry.Heading.Visible != item.Heading || entry.File.Visible = item.Heading
            || entry.Divider.Visible != item.Heading
            || entry.Heading.Value != item.Text || entry.File.Value != expectedFile
            throw Error("Installed group rendering lost the exact matching file.")
        if !CheckExtensionReviewFileIcon(entry.FileIcon, !item.Heading)
            throw Error("Installed file icon visibility does not match the recycled row.")
        if !item.Heading
        {
            entry.FileIcon[1].GetPos(&ix, &iy, &iw, &ih)
            entry.File.GetPos(&fx, &fy, , &fh)
            if ix + iw > fx || iy < fy || iy + ih > fy + fh + 1
                throw Error("Installed file icon overlaps the file label.")
        }
    }
}

CheckExtensionWarningVisibleCopy(panel)
{
    global ButtonFaces
    state := panel.ExtensionReviewState
    if !state.WarningOnly || state.Review.Files.Length || state.Selected.Count || IsObject(state.Resolve)
        || state.Views.Length != 1 || state.Cards.Length != 1
        || state.Accept.Text != "Finish and Upload" || state.Cancel.Text != "Cancel Upload"
        || !state.Accept.Enabled || !state.Cancel.Enabled
        throw Error("Warning-only review exposes conflict resolution or incorrect upload actions.")
    footerActions := 0, warningTitle := 0, incomingRole := 0, warningCopy := 0, helpCopy := 0
    installedRole := 0, installedList := 0
    expectedNames := ExtensionReviewWarningInstalledNames(state.Rows)
    for control in state.FooterControls
        if ButtonFaces.Has(control.Hwnd) && !ButtonFaces[control.Hwnd].HasOwnProp("IsLabel")
            footerActions += 1
    for control in panel
        if control.HasOwnProp("ChoiceCopySource")
        {
            if control.ChoiceCopySource = "Extension Warnings"
                warningTitle := control
            if control.ChoiceCopySource = "Incoming Extension Upload"
                incomingRole := control
            if control.ChoiceCopySource = "These extensions could not be fully scanned for conflicts because they reference files or directories outside their own installation directories. This isn't typically an issue, but be warned that there may be unforeseen problems we haven't been able to detect. Review the warnings below for each extension before uploading."
                warningCopy := control
            if control.ChoiceCopySource = "Installed Extension Warnings"
                installedRole := control
            if expectedNames != "" && control.ChoiceCopySource = expectedNames
                installedList := control
            if control.ChoiceCopySource = "Here are all the warnings for each extension listed above. If these warnings are expected, feel free to continue uploading. Otherwise, the info below will help you troubleshoot the problems."
                helpCopy := control
            if control.ChoiceCopySource = "ALREADY INSTALLED" || control.ChoiceCopySource = "Affected Installed Extensions"
                throw Error("Warning-only upload displays an installed comparison.")
        }
    if footerActions != 2 || !IsObject(warningTitle) || !IsObject(incomingRole) || !IsObject(warningCopy)
        || !IsObject(helpCopy) || IsObject(state.AffectedButton)
        || state.FooterControls.Length != 2
        throw Error("Warning-only review lacks its distinct heading or two footer actions.")
    view := state.Views[1], card := view.Cards[1]
    warningTitle.GetPos(, &titleY, , &titleH)
    warningCopy.GetPos(, &introY, , &introH)
    incomingRole.GetPos(, &incomingY)
    helpCopy.GetPos(, &helpY, , &helpH)
    if titleY + titleH > introY || introY + introH > incomingY
        throw Error("Warning introduction is not between the title and incoming extension.")
    if expectedNames = ""
    {
        if IsObject(installedRole) || IsObject(installedList)
            throw Error("Warning review displays an empty installed-extension section.")
    }
    else
    {
        if expectedNames != "Installed fixture, Second installed fixture"
            || !IsObject(installedRole) || !IsObject(installedList)
            throw Error("Warning review omitted or repeated an installed warning owner.")
        installedRole.GetPos(, &roleY, , &roleH)
        installedList.GetPos(, &listY, , &listH)
        if incomingY >= roleY || roleY + roleH > listY || listY + listH > helpY
            throw Error("Installed warning owner box overlaps adjacent copy.")
    }
    view.Frame.GetPos(, &frameY)
    if helpY + helpH > frameY
        throw Error("Warning troubleshooting guidance overlaps the information box.")
    if view.Length != state.Rows.Length || view.Length != (expectedNames = "" ? 2 : 4) || IsObject(view.Bar)
        || view.Previous.Text != "Previous Warning" || view.Next.Text != "Next Warning"
        || card.HasOwnProp("Copy") || card.HasOwnProp("Path")
        throw Error("Warning findings lack independent fixed navigation.")
    scale := panel.HasOwnProp("OwnedContentScale") ? panel.OwnedContentScale : 1.0
    card.Body.GetPos(, , , &bodyH)
    if bodyH + 1 < Floor(180 * scale)
        throw Error("Warning information reading area is too small.")
    controls := [view.Previous, view.Position, view.Next, card.Title, card.Details, card.Body,
        state.Accept, state.Cancel]
    fixed := []
    for control in controls
    {
        control.GetPos(&x, &y, &w, &h)
        fixed.Push({X: x, Y: y, W: w, H: h})
    }
    clipboard := ClipboardAll()
    sawFile := false, sawDirectory := false, sawPathless := false
    seenPaths := ExtensionEvidenceMap()
    try
    {
        Loop view.Length
        {
            index := A_Index
            if card.Index != index || view.Position.Text != index " of " view.Length
                || view.Previous.Enabled != (index > 1) || view.Next.Enabled != (index < view.Length)
                throw Error("Warning finding navigation lost its identity.")
            row := state.Rows[index]
            if card.Title.Text != ExtensionReviewWarningTitle(row) || InStr(card.Title.Text, " (incoming)")
                || InStr(card.Title.Text, " (installed)")
                throw Error("Warning heading does not match the retained finding or repeats its extension role.")
            if !card.Details.Enabled || !ExtensionReviewWarningHasDetails(row)
                throw Error("Warning fixture did not retain useful additional information.")
            if row.Kind = "external"
            {
                if !InStr(row.Detail, "Folders (") || !InStr(row.Detail, "Files (")
                    throw Error("External warning details did not separate folders and files.")
                for entry in row.Entries
                {
                    if seenPaths.Has(entry.Path)
                        throw Error("Grouped warning repeated a referenced path.")
                    seenPaths[entry.Path] := true
                    sawFile := sawFile || entry.PathKind = "file"
                    sawDirectory := sawDirectory || entry.PathKind = "directory"
                }
            }
            else if row.Kind = "analysis"
            {
                sawPathless := true
                if !InStr(row.Diagnostic, "fixture.ahk, line ") || !InStr(row.Diagnostic, "Operation: FileAppend")
                    || !InStr(row.Diagnostic, "UnknownFixturePath")
                    || !InStr(row.Diagnostic, "File Usage: Write / Modify") || InStr(row.Diagnostic, "Access:")
                    throw Error("Warning details did not retain the unresolved operation and source location.")
            }
            previousClipboard := A_Clipboard
            ExtensionReviewCopyPath(state, card)
            if !(A_Clipboard == previousClipboard)
                throw Error("Warning review unexpectedly changed the clipboard.")
            for expanded in [false, true]
            {
                if state.DetailExpanded != expanded
                    ExtensionReviewToggleDetails(state, card)
                if !(StrReplace(card.Body.Value, Chr(13)) == StrReplace(ExtensionReviewWarningText(row, expanded), Chr(13)))
                    || card.Details.Text != (expanded ? "Hide Details" : "View Details")
                    throw Error("Warning detail text changed its finding identity.")
                if !expanded && card.DetailBar.Page.MaxOffset != 1
                    throw Error("A short warning summary requires scrolling.")
                for slot, control in controls
                {
                    control.GetPos(&x, &y, &w, &h)
                    rect := fixed[slot]
                    if x != rect.X || y != rect.Y || w != rect.W || h != rect.H
                        throw Error("Warning detail toggle moved a fixed control.")
                }
                if expanded
                    for entry in row.Entries
                        if entry.Path != "" && !InStr(card.Body.Value, entry.Path, true)
                            throw Error("Warning details did not retain the exact referenced path.")
            }
            if row.HasOwnProp("Diagnostic")
            {
                ; Exercise overflow with fixture-only diagnostic text. Restore
                ; the actual retained analysis before leaving this finding.
                diagnostic := row.Diagnostic
                try
                {
                    Loop 40
                        row.Diagnostic .= Chr(13) Chr(10) "Synthetic diagnostic line " A_Index
                    ExtensionReviewBindWarningDetails(state, card)
                    bar := card.DetailBar
                    if bar.Page.MaxOffset <= 1 || !bar.Down.Visible
                        throw Error("Long warning diagnostic did not expose its scrollbar.")
                    bar.Page.Offset := bar.Page.MaxOffset
                    NativeListScrollApply(bar)
                    if bar.Page.Offset <= 1 || card.Index != index
                        throw Error("Warning diagnostic scrolling did not preserve finding identity.")
                    for slot, control in controls
                    {
                        control.GetPos(&x, &y, &w, &h)
                        rect := fixed[slot]
                        if x != rect.X || y != rect.Y || w != rect.W || h != rect.H
                            throw Error("Warning diagnostic scrolling moved a fixed control.")
                    }
                }
                finally
                {
                    row.Diagnostic := diagnostic
                    ExtensionReviewBindWarningDetails(state, card)
                }
            }
            if row.Kind = "analysis"
            {
                savedSummary := row.Summary, savedDiagnostic := row.Diagnostic
                try
                {
                    row.Summary := row.Diagnostic := "Source could not be read."
                    ExtensionReviewBindWarningDetails(state, card)
                    ExtensionReviewToggleDetails(state, card)
                    if card.Details.Enabled || state.DetailExpanded || card.Body.Value != row.Summary
                        throw Error("Warning details remained available without additional information.")
                }
                finally
                {
                    row.Summary := savedSummary, row.Diagnostic := savedDiagnostic
                    ExtensionReviewBindWarningDetails(state, card)
                }
                if !card.Details.Enabled
                    throw Error("Useful warning details were not re-enabled.")
            }
            if index < view.Length && !ExtensionReviewScroll(state, view, 1)
                throw Error("Warning navigation did not reach the next finding.")
        }
        if !sawFile || !sawDirectory || !sawPathless
            throw Error("Warning fixture did not exercise file, directory and pathless findings.")
        for item in state.Review.External
            if !seenPaths.Has(item.Key)
                throw Error("Grouped warning omitted a retained path.")
        ExtensionReviewScroll(state, view, 1 - view.First)
        if state.DetailExpanded
            ExtensionReviewToggleDetails(state, card)
        if card.Index != 1 || view.Position.Text != "1 of " view.Length
            throw Error("Warning navigation did not return to its first finding.")
    }
    finally A_Clipboard := clipboard
    bounds := Buffer(16, 0), rectangles := []
    if !DllCall("GetClientRect", "Ptr", panel.Hwnd, "Ptr", bounds)
        throw Error("Warning review client bounds unavailable.")
    width := NumGet(bounds, 8, "Int"), height := NumGet(bounds, 12, "Int")
    for control in panel
    {
        if control = panel.NativePromptBackground || !control.Visible || control.HasOwnProp("ExtensionReviewDecoration")
            continue
        control.GetPos(&x, &y, &w, &h)
        if x < 2 || y < 2 || x + w > width - 2 || y + h > height - 2
            throw Error("Warning control outside the gold frame.")
        rectangles.Push({Id: control.Hwnd, X: x, Y: y, Width: w, Height: h})
        if ButtonFaces.Has(control.Hwnd) && !ButtonFaces[control.Hwnd].HasOwnProp("IsLabel")
        {
            captions := control = card.Details ? ["View Details", "Hide Details"] : [control.Text]
            for caption in captions
                if MeasureAccessibleWrappedText(control, caption, Max(1, w - 8)) > h
                    throw Error("Warning action caption exceeds its native height: " caption)
        }
    }
    if ValidateAccessibleControlRectangles(rectangles, width, height).Errors.Length
        throw Error("Warning controls overlap.")
}

CheckExtensionReviewVisibleCopy(panel, expectedFiles := 2)
{
    global ButtonFaces, LauncherScale, AccessibilityTextSize
    bounds := Buffer(16, 0)
    if !DllCall("GetClientRect", "Ptr", panel.Hwnd, "Ptr", bounds)
        throw Error("Review client bounds unavailable.")
    width := NumGet(bounds, 8, "Int"), height := NumGet(bounds, 12, "Int")
    state := panel.ExtensionReviewState
    if state.Review.Files.Length != expectedFiles || state.Rows.Length < expectedFiles
        throw Error("Unexpected number of independent file conflicts.")
    rectangles := [], actions := 0
    for control in panel
    {
        if control = panel.NativePromptBackground || !control.Visible
            continue
        control.GetPos(&x, &y, &w, &h)
        if x < 2 || y < 2 || x + w > width - 2 || y + h > height - 2
            throw Error("Control outside the gold frame.")
        if control.HasOwnProp("ExtensionReviewDecoration")
            continue
        rectangles.Push({Id: control.Hwnd, X: x, Y: y, Width: w, Height: h})
        if control.HasOwnProp("ChoiceCopySource")
        {
            if !(RegExReplace(control.Text, "[\r\n]") == RegExReplace(control.ChoiceCopySource, "[\r\n]"))
                || MeasureAccessibleWrappedText(control, control.Text, w) > h
                throw Error("Review label lost copy or exceeds its native height.")
        }
        if ButtonFaces.Has(control.Hwnd) && !ButtonFaces[control.Hwnd].HasOwnProp("IsLabel")
        {
            actions += 1
            captions := [control.Text]
            if control = state.Resolve
                for count in [0, 1, 2, 9, 10, 11, 99, 100, 256]
                    captions.Push(ExtensionReviewActionCaption(count, "Install"))
            for caption in captions
            {
                required := MeasureAccessibleWrappedText(control, caption, Max(1, w - 8))
                if required > h
                    throw Error("Review action caption exceeds its native height: " caption
                        . " | width=" w " height=" h " required=" required
                        . " | scale=" LauncherScale " text=" AccessibilityTextSize)
            }
        }
    }
    if actions < 3 || !state.Resolve.Visible || !state.Accept.Visible || !state.Cancel.Visible
        throw Error("Missing review actions.")
    for card in state.Cards
    {
        card.Frame.GetPos(&fx, &fy, &fw, &fh)
        card.Body.GetPos(&bx, &by, &bw, &bh)
        heading := card.Title.Visible ? card.Title : card.Check
        heading.GetPos(, &hy, , &hh)
        ; Check the actual scaled inset and reading area, allowing one
        ; pixel for independent rounding of the native child bounds.
        cardScale := fw / (card.Index <= expectedFiles ? Floor((panel.NativePromptWidth - 56 - 24) / 2) - 36 : panel.NativePromptWidth - 56 - 36)
        minInset := Max(0, Floor(8 * cardScale) - 1)
        minBody := card.Index <= expectedFiles ? 36 : 132
        if bx - fx < minInset || fx + fw - bx - bw < minInset
            || by - hy - hh + 1 < Floor((card.Index <= expectedFiles ? 1 : 3) * cardScale)
            || bh + 1 < Floor(minBody * cardScale)
            throw Error("Conflict card reading area or padding is too small.")
        if card.Index <= expectedFiles
        {
            if !ExtensionReviewSeparateCheck(card)
                throw Error("Native conflict checkbox could not use the aligned label.")
            if ExtensionReviewSeparateCheck(card)
            {
                card.Check.GetPos(&checkX, &checkY, &checkW, &checkH)
                card.Title.GetPos(&titleX, , &titleW, &titleH)
                if Abs((checkY + checkH / 2) - (fy + fh / 2)) > 2
                    || titleX != bx || checkX + checkW > titleX
                    throw Error("Native conflict checkbox or text column is misaligned.")
                if !card.HasOwnProp("FileIcon") || !CheckExtensionReviewFileIcon(card.FileIcon, true)
                    throw Error("Incoming file icon is missing.")
                card.FileIcon[1].GetPos(&iconX, &iconY, &iconW, &iconH)
                if iconX < fx || iconY < fy || iconX + iconW > titleX
                    || iconY + iconH > checkY + 1
                    throw Error("Incoming file icon overlaps the filename or checkbox.")
                titleExtent := MeasureAccessibleSingleLineText(card.Title, card.Title.Text)
                if titleExtent.Width > titleW || titleExtent.Height > titleH
                    throw Error("Conflict filename does not fit its measured title lane.")
                iid := Buffer(16, 0), accPtr := 0
                if DllCall("ole32\CLSIDFromString", "WStr", "{618736E0-3C3D-11CF-810C-00AA00389B71}", "Ptr", iid, "Int") != 0
                    || DllCall("oleacc\AccessibleObjectFromWindow", "Ptr", card.Check.Hwnd, "UInt", 0xFFFFFFFC,
                        "Ptr", iid, "Ptr*", &accPtr, "Int") != 0 || !accPtr
                    throw Error("Native conflict checkbox accessibility object is missing.")
                accessible := ComValue(9, accPtr, 1)
                if !(accessible.accName(0) == state.Rows[card.Index].Name)
                    throw Error("Native conflict checkbox lost its accessible filename.")
                accessible := 0
            }
            card.Copy.GetPos(&copyX, &copyY, &copyW, &copyH)
            if copyX < bx + bw || Abs((copyY + copyH / 2) - (fy + fh / 2)) > 2
                || MeasureAccessibleSingleLineText(card.Copy, "Copy Path").Width + Floor(8 * cardScale) > copyW
                throw Error("Compact Copy Path alignment or caption padding is incorrect.")
            if AccessibilityTextSize = "Normal" && copyW > Round(fw * 0.28) + 2
                throw Error("Compact Copy Path consumes too much of the normal-text row.")
        }
        controls := [card.Check, card.Title, card.Body, card.Copy, card.Status]
        if card.HasOwnProp("Details")
        {
            if card.Body.Visible || !card.Summary.Visible || card.Details.Text != "View Details"
                throw Error("Diagnostic details must start collapsed.")
            card.Frame.GetPos(, , , &collapsedFrame)
            state.Resolve.GetPos(, &collapsedActionY)
            ExtensionReviewToggleDetails(state, card)
            card.Frame.GetPos(, , , &expandedFrame)
            state.Resolve.GetPos(, &expandedActionY)
            DllCall("GetClientRect", "Ptr", panel.Hwnd, "Ptr", bounds)
            card.Body.GetPos(&detailX, &detailY, &detailW, &detailH)
            if !card.Body.Visible || card.Summary.Visible || card.Details.Text != "Hide Details"
                || expandedFrame <= collapsedFrame || expandedActionY <= collapsedActionY
                || NumGet(bounds, 12, "Int") <= height
                || detailY + detailH > expandedActionY || !ExtensionReviewSelectionMatches(state)
                throw Error("Diagnostic details did not expand.")
            ExtensionReviewToggleDetails(state, card)
            card.Frame.GetPos(, , , &restoredFrame)
            state.Resolve.GetPos(, &restoredActionY)
            DllCall("GetClientRect", "Ptr", panel.Hwnd, "Ptr", bounds)
            if restoredFrame != collapsedFrame || restoredActionY != collapsedActionY || NumGet(bounds, 12, "Int") != height
                throw Error("Diagnostic collapse did not restore the original layout.")
            controls.Push(card.Summary, card.Details)
        }
        for control in controls
        {
            if !control.Visible
                continue
            control.GetPos(&cx, &cy, &cw, &ch)
            if cx < fx || cy < fy || cx + cw > fx + fw || cy + ch > fy + fh
                throw Error("A conflict card control extends outside its frame.")
        }
        if card.Status.Visible
        {
            card.Status.GetPos(, , &sw, &sh)
            for caption in ["Review only", "Files will be kept separate", "Files will remain shared"]
                if MeasureAccessibleWrappedText(card.Status, caption, Max(1, sw - 4)) > sh
                    throw Error("Card selection status does not fit.")
        }
    }
    if !state.Resolve.Enabled || state.Resolve.Text != ExtensionReviewActionCaption(expectedFiles, "Install")
        || !ExtensionReviewSelectionMatches(state)
        throw Error("Wrong initial resolution selection.")
    if !IsObject(state.InstalledBar) || state.InstalledLines.Length != ExtensionReviewInstalledLines(state.Groups).Length
        || state.Views[1].Bar = state.InstalledBar || !IsObject(state.InstalledView)
        throw Error("Missing independent installed conflict list.")
    if state.Views[1].RowOffset != 0 || state.Views[1].Length != expectedFiles
        || state.Views[1].Cards.Length != Min(expectedFiles, 4)
        throw Error("Wrong bounded file-card viewport.")
    view := state.Views[1]
    if !IsObject(view.ListFrame)
        throw Error("Incoming rows lost their shared list outline.")
    view.ListFrame.Frame.GetPos(&listX, &listY, &listW, &listH)
    view.ListFrame.Surface.GetPos(&surfaceX, &surfaceY, &surfaceW, &surfaceH)
    ; At the default 100 percent, the scaler returns before recording a scale.
    listScale := panel.HasOwnProp("OwnedContentScale") ? panel.OwnedContentScale : 1.0
    ; Position and size are rounded independently by the scaler. Check both
    ; leading insets and total insets against their respective rounding bounds.
    rim := 2 * listScale
    leftRim := surfaceX - listX, topRim := surfaceY - listY
    horizontalRim := listW - surfaceW, verticalRim := listH - surfaceH
    if Min(leftRim, topRim) < Floor(rim) || Max(leftRim, topRim) > Ceil(rim)
        || Min(horizontalRim, verticalRim) < Floor(2 * rim)
        || Max(horizontalRim, verticalRim) > Ceil(2 * rim)
        throw Error("Incoming list lost its inset gold rim.")
    for slot, card in view.Cards
        if card.HasOwnProp("Separator") != (slot < view.Cards.Length)
            throw Error("Incoming list separator count is incorrect.")
    if expectedFiles = 1
    {
        view := state.Views[1]
        view.Cards[1].Frame.GetPos(, , , &rowHeight)
        view.Bar.Lane.GetPos(, , , &viewportHeight)
        if viewportHeight > rowHeight + 2 || view.Bar.Page.MaxOffset != 1
            throw Error("Single conflict reserved unused row space.")
    }
    if state.Rows.Length > expectedFiles
    {
        if state.Views.Length != 2 || state.Views[2].RowOffset != expectedFiles
            || state.Views[2].Length != state.Rows.Length - expectedFiles || state.Views[2].Cards.Length != 1
            throw Error("Unconfirmed concerns were not separated from files.")
    }
    CheckExtensionReviewInstalledIcons(state.InstalledView)
    ; Independently scroll the installed list without changing the incoming selection.
    leftFirst := state.Views[1].First
    if expectedFiles = 12 && state.Groups.Length > 1 && state.InstalledBar.Page.MaxOffset <= 1
        throw Error("Large installed conflict list did not use its bounded scrollbar.")
    if state.InstalledBar.Page.MaxOffset > 1
    {
        state.InstalledBar.Page.Offset := state.InstalledBar.Page.MaxOffset
        NativeListScrollApply(state.InstalledBar)
        if state.InstalledBar.Page.Offset <= 1 || state.Views[1].First != leftFirst || !ExtensionReviewSelectionMatches(state)
            throw Error("Installed scrolling changed incoming selection or position.")
        CheckExtensionReviewInstalledIcons(state.InstalledView)
        state.InstalledBar.Page.Offset := 1
        NativeListScrollApply(state.InstalledBar)
        CheckExtensionReviewInstalledIcons(state.InstalledView)
    }
    ; Traverse every card, including off-screen paths and independent concerns.
    clipboard := ClipboardAll()
    try
    {
        for view in state.Views
        {
            ExtensionReviewScroll(state, view, 1 - view.First)
            seen := Map()
            Loop
            {
                for card in view.Cards
                {
                    row := state.Rows[card.Index]
                    seen[card.Index] := true
                    if !(StrReplace(card.Body.Value, Chr(13)) == StrReplace(ExtensionReviewRenderedBody(card, row), Chr(13)))
                        throw Error("Conflict row display text lost.")
                    if view.Files
                    {
                        editRect := Buffer(16, 0)
                        DllCall("SendMessageW", "Ptr", card.Body.Hwnd, "UInt", 0x00B2, "Ptr", 0, "Ptr", editRect)
                        nativeWidth := NumGet(editRect, 8, "Int") - NumGet(editRect, 0, "Int")
                        nativeHeight := NumGet(editRect, 12, "Int") - NumGet(editRect, 4, "Int")
                        lines := StrSplit(StrReplace(card.Body.Value, Chr(13)), Chr(10))
                        if lines.Length < 2 || lines[2] = "" || MeasureAccessibleSingleLineText(card.Body, lines[2]).Width > nativeWidth
                            || MeasureAccessibleWrappedText(card.Body, card.Body.Value, Max(1, nativeWidth)) > nativeHeight + 1
                            throw Error("Conflict row path or explanation is clipped.")
                        SplitPath(row.Path, &leaf)
                        if MeasureAccessibleSingleLineText(card.Body, "...\" leaf).Width <= nativeWidth - 16
                            && SubStr(lines[2], -StrLen(leaf)) != leaf
                            throw Error("Abbreviated conflict path lost its filename.")
                    }
                    if card.Status.Text != ExtensionReviewCardStatus(row, state.Selected)
                        throw Error("Card selection status is stale.")
                    if row.Path != ""
                    {
                        if !card.Copy.Visible || !card.Copy.Enabled
                            throw Error("Copy Path is unavailable.")
                        ExtensionReviewCopyPath(state, card)
                        if !(A_Clipboard == row.Path)
                            throw Error("Copied conflict path differs from the full path.")
                    }
                    else if card.Copy.Visible
                        throw Error("A pathless concern offers a fake Copy Path action.")
                }
                if !ExtensionReviewScroll(state, view, 1)
                    break
            }
            if seen.Count != view.Length
                throw Error("Card scrolling did not expose every finding.")
            ExtensionReviewScroll(state, view, 1 - view.First)
        }
    }
    finally A_Clipboard := clipboard
    state.All.Value := 0
    ExtensionReviewReconcile(state)
    if state.Resolve.Enabled || state.Resolve.Text != "Amend 0 Conflicts and Upload"
        throw Error("Zero selection must leave resolve visibly disabled.")
    for card in state.Cards
        if card.Status.Text != ExtensionReviewCardStatus(state.Rows[card.Index], state.Selected)
            throw Error("Conflict cards did not show cleared selections.")
    state.All.Value := 1
    ExtensionReviewReconcile(state)
    if !state.Resolve.Enabled || state.Resolve.Text != ExtensionReviewActionCaption(expectedFiles, "Install")
        || !ExtensionReviewSelectionMatches(state)
        throw Error("Select all did not restore resolution.")
    check := ValidateAccessibleControlRectangles(rectangles, width, height)
    if check.Errors.Length
        throw Error("Review controls overlap.")
}


; Paint the actual launcher artwork over deliberately different backgrounds.
; Interior pixels must not depend on the backdrop, and the outer top edge
; must not jump when a press changes state. Also exercise native enable/disable.
ButtonArtworkPixelNear(actual, expected, tolerance := 4)
{
    if actual = 0xFFFFFFFF
        return false
    for shift in [0, 8, 16]
        if Abs(((actual >> shift) & 255) - ((expected >> shift) & 255)) > tolerance
            return false
    return true
}

CheckLauncherButtonStateRendering()
{
    global LauncherGui, LauncherScale, ButtonFaces, EnhancedReadability
    savedGui := LauncherGui, savedScale := LauncherScale, savedContrast := EnhancedReadability
    panel := Gui("-DPIScale")
    screen := 0, dc := 0, bitmap := 0, oldBitmap := 0, graphics := 0
    controls := [], actions := {Count: 0}
    try
    {
        LauncherGui := panel
        main := AddLauncherButton(447, "", (*) => actions.Count += 1)
        book := AddStyledButton(panel, 0, 0, 220, 44, "", (*) => actions.Count += 1)
        wide := AddStyledButton(panel, 0, 0, 480, 38, "", (*) => actions.Count += 1)
        compact := AddStyledButton(panel, 0, 0, 55, 22, "", (*) => actions.Count += 1)
        controls.Push(main, book, wide, compact)
        screen := DllCall("GetDC", "Ptr", 0, "Ptr")
        dc := DllCall("CreateCompatibleDC", "Ptr", screen, "Ptr")
        bitmap := DllCall("CreateCompatibleBitmap", "Ptr", screen, "Int", 600, "Int", 100, "Ptr")
        oldBitmap := DllCall("SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        if !screen || !dc || !bitmap || !oldBitmap || oldBitmap = -1
            throw Error("Could not allocate button state test surface.")
        for percent in [50, 70, 100]
        {
            LauncherScale := percent
            for contrast in [false, true]
            {
                EnhancedReadability := contrast
                for control in controls
                {
                    ; Keep existing 50/100 percent production checks.
                    ; Add narrow/wide edge coverage at the intermediate scale.
                    extra := control = wide || control = compact
                    if (percent = 70) != extra
                        continue
                    face := ButtonFaces[control.Hwnd]
                    w := Round(face.BaseWidth * percent / 100)
                    h := Round(face.BaseHeight * percent / 100)
                    control.Move(0, 0, w, h)
                    ; Independently derive the expected visible rectangle
                    ; from the original art dimensions, not the painter helper.
                    left := face.Book ? 0 : Round(w * 44 / 2172)
                    right := face.Book ? w - 1 : Round(w * 2130 / 2172) - 1
                    top := face.Book ? 0 : Round(h * 171 / 724)
                    bottom := face.Book ? h - 1 : Round(h * 561 / 724) - 1
                    points := [], transparent := []
                    ; The outermost artwork corners are not part of the
                    ; opaque face. Sample the solid interior independently.
                    for fx in [0.08, 0.25, 0.5, 0.75, 0.92]
                        for fy in [0.18, 0.33, 0.5, 0.67, 0.82]
                            points.Push({X: left + Round((right - left) * fx),
                                Y: top + Round((bottom - top) * fy)})
                    ; Native rounded buttons must leave all four bounding
                    ; corners transparent, independent of the old image.
                    for px in [left, right]
                        for py in [top, bottom]
                            transparent.Push({X: px, Y: py})
                    ; Opaque interior remains invariant across both backdrops;
                    ; actual transparent corners must not acquire a dark box.
                    for disabled in [false, true]
                    {
                        control.Enabled := !disabled
                        normal := -1, edge := -1, disabledSamples := []
                        for state in ["normal", "down", "hover"]
                        {
                            face.State := state
                            first := []
                            for background in [0xFFBE1834, 0xFFE8D4A3]
                            {
                                if DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
                                    throw Error("Could not create button test graphics.")
                                try
                                {
                                    DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 7)
                                    DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", background)
                                    PaintButtonArtwork(graphics, face, w, h, state = "down" ? 2 : 0)
                                }
                                finally
                                {
                                    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
                                    graphics := 0
                                }
                                samples := []
                                for index, point in points
                                {
                                    pixel := DllCall("GetPixel", "Ptr", dc, "Int", point.X, "Int", point.Y, "UInt")
                                    if pixel = 0xFFFFFFFF
                                        throw Error("Invalid native button pixel.")
                                    samples.Push(pixel)
                                    if first.Length && pixel != first[index]
                                        throw Error(Format("Backdrop bleeds into visible button perimeter or interior: scale={} contrast={} disabled={} state={} point=({}, {}) expected={:06X} actual={:06X}.",
                                            percent, contrast, disabled, state, point.X, point.Y, first[index], pixel))
                                    if disabled && disabledSamples.Length && pixel != disabledSamples[index]
                                        throw Error("Disabled button perimeter responds to hover or press.")
                                }
                                center := DllCall("GetPixel", "Ptr", dc, "Int", w // 2, "Int", h // 2, "UInt")
                                ; Verify the warm upper band and bronze lower face
                                ; without relying on the renderer's palette object.
                                ; COLORREF is BGR, not the GDI+ ARGB ordering.
                                if face.Book && w >= 100 && h >= 20 && !contrast && !disabled && state = "normal"
                                {
                                    upperColor := DllCall("GetPixel", "Ptr", dc, "Int", w // 2, "Int", Round(h * 0.25), "UInt")
                                    lowerColor := DllCall("GetPixel", "Ptr", dc, "Int", w // 2, "Int", Round(h * 0.80), "UInt")
                                    if !ButtonArtworkPixelNear(upperColor, 0x60849F, 14)
                                        || !ButtonArtworkPixelNear(lowerColor, 0x3A5C77, 14)
                                        throw Error(Format("Native bronze gradient differs from its reference tones: upper={:06X} lower={:06X}.", upperColor, lowerColor))
                                }
                                ; Compare the original control's top edge. A visible
                                ; face pixel can intentionally change under the overlay.
                                edgePixel := DllCall("GetPixel", "Ptr", dc, "Int", w // 2, "Int", 0, "UInt")
                                if !first.Length
                                {
                                    first := samples
                                    if state = "normal"
                                        edge := edgePixel, normal := center
                                    else if state = "down" && edge != edgePixel
                                        throw Error("Button artwork edge moved on press.")
                                }
                                expectedBackdrop := background = 0xFFBE1834 ? 0x3418BE : 0xA3D4E8
                                for point in transparent
                                {
                                    actualBackdrop := DllCall("GetPixel", "Ptr", dc, "Int", point.X, "Int", point.Y, "UInt")
                                    if !ButtonArtworkPixelNear(actualBackdrop, expectedBackdrop)
                                        throw Error(Format("Button artwork corner acquired a backing: scale={} contrast={} disabled={} state={} point=({}, {}) expected={:06X} actual={:06X}.",
                                            percent, contrast, disabled, state, point.X, point.Y, expectedBackdrop, actualBackdrop))
                                }
                                if !face.Book
                                {
                                    ; The outline must stay within the artwork on all four sides,
                                    ; including the enhanced-readability hover state.
                                    for margin in [{X: w // 2, Y: 0}, {X: w // 2, Y: h - 1},
                                        {X: 0, Y: h // 2}, {X: w - 1, Y: h // 2}]
                                    {
                                        actualBackdrop := DllCall("GetPixel", "Ptr", dc, "Int", margin.X, "Int", margin.Y, "UInt")
                                        if actualBackdrop != expectedBackdrop
                                            throw Error(Format("Main launcher button lost intentional exterior spacing: scale={} contrast={} disabled={} state={} point=({}, {}) expected={:06X} actual={:06X}.",
                                                percent, contrast, disabled, state, margin.X, margin.Y, expectedBackdrop, actualBackdrop))
                                    }
                                }
                            }
                            if disabled && state = "normal"
                                disabledSamples := first
                            if !disabled && state = "down" && normal = center
                                throw Error("Pressed face lost its visual feedback.")
                        }
                    }
                    control.Enabled := true
                    if extra
                        continue
                    face.State := "normal"
                    PaintButtonToDC(control.Hwnd, dc)
                    enabledPixel := DllCall("GetPixel", "Ptr", dc, "Int", w // 2, "Int", h // 2, "UInt")
                    control.Enabled := false
                    disabledPixel := -1
                    for state in ["normal", "hover", "down"]
                    {
                        face.State := state
                        PaintButtonToDC(control.Hwnd, dc)
                        pixel := DllCall("GetPixel", "Ptr", dc, "Int", w // 2, "Int", h // 2, "UInt")
                        if state = "normal"
                            disabledPixel := pixel
                        else if pixel != disabledPixel
                            throw Error("Disabled button responds visually to hover or press.")
                        if pixel = enabledPixel || pixel = 0xFFFFFFFF
                            throw Error("Disabled button is not visually distinct.")
                        ActivateThemedButton(control.Hwnd)
                    }
                    if actions.Count
                        throw Error("Disabled button accepted an action.")
                    control.Enabled := true
                    face.State := "normal"
                    PaintButtonToDC(control.Hwnd, dc)
                    if DllCall("GetPixel", "Ptr", dc, "Int", w // 2, "Int", h // 2, "UInt") != enabledPixel
                        throw Error("Re-enabled button did not restore its normal face.")
                }
            }
        }
        FileAppend("PASS: native rounded buttons, opaque interior, transparent corners, disabled appearance and enabled restoration at 50 and 100 percent; narrow/wide edges at 70 percent." Chr(10), "*")
    }
    finally
    {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        for control in controls
            UnregisterThemedControl(control)
        panel.Destroy()
        if oldBitmap && oldBitmap != -1
            DllCall("SelectObject", "Ptr", dc, "Ptr", oldBitmap)
        if bitmap
            DllCall("DeleteObject", "Ptr", bitmap)
        if dc
            DllCall("DeleteDC", "Ptr", dc)
        if screen
            DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
        LauncherGui := savedGui, LauncherScale := savedScale, EnhancedReadability := savedContrast
    }
}

