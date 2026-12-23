; Application startup, quick-launch choice, tray wiring and shutdown.

global LauncherExpansionToggle := 0

StartLauncher()
{
    global HoverTimer, LauncherGui

    LogLauncherEvent("Launcher startup beginning.")
    RequireLauncherAssets()
    ConfigureLauncherTrayMenu()
    InitializeHappyHourJiub()
    TraySetIcon(A_ScriptDir "\assets\icons\tes3np.ico")
    A_IconTip := "tes3np - Nerevarine Prophecies Launcher"

    LoadLauncherScale()
    InitializeLauncherMorrowindFont()
    LoadProfiles()
    TrimStoredDiagnosticLogs()
    SanitizeExistingDiagnosticLogs()
    ; Restore any saved client override before the launch controls are available.
    RecoverCustomClientOverrides()
    RecoverExpansionImports()
    RecoverOfficialExtensionUpdates()

    BuildLauncherWindow()
    RegisterLauncherEventHandlers()
    SetTimer(HoverTimer, 30)
    ; Present the native launcher independently of the optional Chat Host.
    ShowLauncherWindow()
    ; ShowLauncherWindow completes child painting before revealing the
    ; native launcher; background services begin only after that boundary.

    RestoreTrackedGameJournal()
    StartLauncherCarousel()
    SetTimer(CleanupStaleLauncherData, -1000)
    SetTimer(CheckForUpdateAvailability, -250)
    SetTimer(CheckForLiveUpdateAvailability, 60000)
    SetTimer(StartOfficialCatalogMonitoring, -1250)
    SetTimer(OfferDesktopShortcutOnFirstLaunch, -1800)
    LogLauncherEvent("Launcher startup completed. Version v" AppConfig.Version ".")
    SetTimer(StartEmbeddedInGameChat, -1)
}

RequireLauncherAssets()
{
    for asset in ["backgrounds\launcher.png", "controls\update-unread-circle.png", "controls\scroll-panel.png", "headings\quest.png",
        "headings\together.png", "controls\button.png", "backgrounds\character-book.png", "icons\tes3np.ico"]
    {
        if !FileExist(A_ScriptDir "\assets\" asset)
        {
            LogLauncherEvent("Startup failed: missing asset " asset)
            MsgBox("A required asset is missing: " asset "`nExtract the entire ZIP before running tes3np.", "tes3np")
            ExitApp()
        }
    }
}

ConfigureLauncherTrayMenu()
{
    A_TrayMenu.Add("Open Launcher", ShowLauncherWindow)
    A_TrayMenu.Default := "Open Launcher"
    A_TrayMenu.Add("Stop game recovery", StopGameRecovery)
    A_TrayMenu.Add("Enable / Disable Expansion Pack", ToggleExpansionPack)
    A_TrayMenu.Add("Open Expansion Pack Downloads", (*) => ShowTES3MPExpansionMismatchDialog("Browse"))
}

BuildLauncherWindow()
{
    global LauncherGui, LauncherExpansionToggle, ButtonFaces

    LauncherGui := CreateAccessibleLayoutGui("-Caption -Border", A_IconTip)
    ; WS_CLIPCHILDREN keeps launcher repaints from drawing over the embedded chat window.
    styleGetter := A_PtrSize = 8 ? "GetWindowLongPtrW" : "GetWindowLongW"
    styleSetter := A_PtrSize = 8 ? "SetWindowLongPtrW" : "SetWindowLongW"
    launcherStyle := DllCall("user32\" styleGetter, "Ptr", LauncherGui.Hwnd, "Int", -16, "Ptr")
    DllCall("user32\" styleSetter, "Ptr", LauncherGui.Hwnd, "Int", -16, "Ptr", launcherStyle | 0x02000000, "Ptr")

    SetWindowIcons()
    BuildFrontPage()
    CreateLauncherVersionLabel()
    settingsButton := AddStyledButton(LauncherGui, 820, 684, 140, 32, "Launcher Settings", OpenLauncherSettingsV016)
    LauncherExpansionToggle := AddStyledButton(LauncherGui, 0, 0, 190, 27, "Expansion Pack: Disabled", ToggleExpansionPack)
    ButtonFaces[settingsButton.Hwnd].LauncherEdgeButton := true
    ButtonFaces[LauncherExpansionToggle.Hwnd].LauncherEdgeButton := true
    RefreshExpansionPackToggle()
    CreateLauncherUpdateBadge()
    CreateLauncherChatToggle()
    CreateLauncherMapToggle()
    CreateLauncherDiscordAccount()
    CreateLauncherServerUpdates()
    ; Include Jiub in the layout snapshot so it scales with the other controls.
    CreateHappyHourJiub()
    CaptureLauncherControlLayout()
    ApplyAccessibilityTextSize()
    ApplyEnhancedReadability()
    InitializeV016UiRefinements()
}

RegisterLauncherEventHandlers()
{
    global LauncherGui
    OnMessage(0x0201, HandleMouseDown)
    OnMessage(0x0202, ReleaseButton)
    OnMessage(0x0100, HandleThemedButtonKey)
    OnMessage(0x0007, HandleThemedButtonFocus)
    OnMessage(0x0008, HandleThemedButtonFocus)
    OnMessage(0x0215, HandleCaptureLost)
    OnMessage(0x0013, HandleLauncherRestoreQuery)
    OnMessage(0x0018, HandleLauncherOwnedVisibility)
    LauncherGui.OnEvent("Close", QuitLauncher)
    LauncherGui.OnEvent("Size", LauncherServerUpdatesResized)
    OnExit(GuardPatchExit)
    OnExit(CleanupLauncher)
}

SetWindowIcons()
{
    global LauncherGui, IconHandles
    for entry in [[1, 32], [0, 16]]
    {
        icon := LoadPicture(A_ScriptDir "\assets\icons\tes3np.ico", "Icon1 w" entry[2] " h" entry[2], &imageType)
        IconHandles.Push(icon)
        DllCall("SendMessageW", "Ptr", LauncherGui.Hwnd, "UInt", 0x80,
            "UPtr", entry[1], "Ptr", icon, "Ptr")
    }
}

CleanupLauncher(*)
{
    global LauncherGui, HoverTimer, IconHandles, CharacterPage, LauncherDataResetting
    ; A reset has already quiesced its writers and must hold its leases
    ; through process exit. Do not run ordinary cleanup against removed data.
    if LauncherDataResetting
        return
    ; A confirmed full reset must not recreate logs or settings during OnExit.
    ; Normal shutdown records diagnostics; a full reset must not recreate user data.
    if !LauncherDataResetting
    {
        LogLauncherEvent("Launcher shutting down.")
    }
    StopTrackedGameJournal()
    StopGameRecovery()
    ReleaseTES3NPGameClients()
    DisposeGameLoginProgress()
    DisposeLauncherCarousel()
    DisposeHappyHourJiub()
    DisposeLauncherMapPanel()
    StopEmbeddedInGameChat()
    DisposeLauncherServerStatus()
    CleanupLauncherUpdateMonitoring()
    CleanupMacros()
    CleanupPatcher()
    SetTimer(HoverTimer, 0)
    FinishLauncherRestorePresentation()
    SetTimer(ShowSlowInterfaceLoading, 0)
    SetTimer(ReleaseInterfaceFrame, 0)
    ReleaseInterfaceFrame()
    if IsObject(CharacterPage)
        DestroyCharacterBookWindow(CharacterPage)
    LauncherGui.Destroy()
    DisposeButtonPainter()
    ReleaseLauncherMorrowindFont()
    for icon in IconHandles
        DllCall("DestroyIcon", "Ptr", icon)
    IconHandles := []
}

; A confirmed reset must release resource-cache readers before the first
; deletion, not rely on OS handle cleanup after ExitApp. No ordinary
; writer cleanup here: the session/settings leases stay held until exit.
DisposeLauncherResetPresentation()
{
    global HoverTimer, CharacterPage, LauncherGui, IconHandles, LauncherDataResetting
    if !LauncherDataResetting
        throw Error("Launcher reset presentation requires reset mode.")
    ; Stop timer admission before destroying HWNDs. Bound deferred actions
    ; also check reset mode at dispatch.
    for timer in [HoverTimer, SyncKeyboardFocus, CleanupStaleLauncherData,
        OfferDesktopShortcutOnFirstLaunch, StartEmbeddedInGameChat,
        ShowLauncherDiscordLoginIfLoading, RepaintLauncherServerUpdates,
        StartOfficialCatalogMonitoring, RequestOfficialCatalogRefresh,
        RefreshOfficialCatalogWhenSafe, CheckOfficialCatalogWorker,
        CheckMacroImport, RefreshMacroProcesses, PollMacroSessionLinks,
        RefreshNativeMacroPanel, ClientTick, UpdateGameLoginProgress,
        RestoreTrackedGameJournal, RefreshRestoredGameSessions]
        SetTimer(timer, 0)
    CleanupLauncherUpdateMonitoring()
    OnMessage(0x0201, HandleMouseDown, 0)
    OnMessage(0x0202, ReleaseButton, 0)
    OnMessage(0x0100, HandleThemedButtonKey, 0)
    OnMessage(0x0007, HandleThemedButtonFocus, 0)
    OnMessage(0x0008, HandleThemedButtonFocus, 0)
    OnMessage(0x0215, HandleCaptureLost, 0)
    OnMessage(0x0013, HandleLauncherRestoreQuery, 0)
    OnMessage(0x0018, HandleLauncherOwnedVisibility, 0)
    DllCall("ReleaseCapture")
    DisposeGameLoginProgress()
    DisposeLauncherCarousel()
    DisposeHappyHourJiub()
    DisposeLauncherServerStatus()
    FinishLauncherRestorePresentation()
    SetTimer(ShowSlowInterfaceLoading, 0)
    SetTimer(ReleaseInterfaceFrame, 0)
    ReleaseInterfaceFrame()
    if IsObject(CharacterPage)
        DestroyCharacterBookWindow(CharacterPage)
    ; Destroy remaining native AHK GUIs while themed state is still alive,
    ; including hidden owned settings and editor windows. Do not send a
    ; Close event or touch any external window/process.
    DestroyLauncherResetWindows()
    DisposeButtonPainter()
    if !ReleaseLauncherMorrowindFont()
        throw Error("The launcher font could not be released.")
    for icon in IconHandles
        DllCall("DestroyIcon", "Ptr", icon)
    IconHandles := []
}

DestroyLauncherResetWindows()
{
    global LauncherGui
    oldHidden := A_DetectHiddenWindows
    DetectHiddenWindows(true)
    try
    {
        root := LiveInterfaceWindowHwnd(LauncherGui)
        pidSelector := "ahk_pid " ProcessExist()
        for hwnd in WinGetList(pidSelector)
        {
            if hwnd = root || !DllCall("IsWindow", "Ptr", hwnd)
                continue
            gui := GuiFromHwnd(hwnd)
            if IsObject(gui)
                DestroyScaledMenu(gui)
        }
        if root && DllCall("IsWindow", "Ptr", root)
            DestroyScaledMenu(LauncherGui)
        for hwnd in WinGetList(pidSelector)
            if IsObject(GuiFromHwnd(hwnd))
                throw Error("A launcher window is still active.")
    }
    finally DetectHiddenWindows(oldHidden)
}


OfferDesktopShortcutOnFirstLaunch(*)
{
    global DataFile, AppDataDirectory
    ; Prompt once for a complete compiled distribution, never for source-tree
    ; tests and never again after either answer has been saved.
    if !A_IsCompiled || !FileExist(A_ScriptDir "\client\tes3mp.exe")
        return
    if IniRead(DataFile, "Launcher", "DesktopShortcutChoice", "") != ""
        return

    answer := MsgBox("Would you like a desktop shortcut for Nerevarine Prophecies?", "tes3np", "YesNo Icon?")
    ; Record the choice before attempting filesystem operations. Otherwise an
    ; unwritable desktop re-prompts at every startup despite the user's answer.
    DirCreate(AppDataDirectory)
    WriteLauncherSetting(answer = "Yes" ? "Yes" : "No", "Launcher", "DesktopShortcutChoice")
    if answer = "Yes"
    {
        try
        {
            FileCreateShortcut(A_ScriptFullPath, A_Desktop "\Nerevarine Prophecies.lnk",
                A_ScriptDir, "", "Launch Nerevarine Prophecies", A_ScriptFullPath)
        }
        catch Error as err
        {
            reason := SanitizeDiagnosticText(err.Message)
            if reason = ""
                reason := "Windows could not create the shortcut."
            MsgBox("Could not create the desktop shortcut: " reason
                "`nThe launcher will respect your choice and will not ask again.", "tes3np", "Icon!")
        }
    }
}
