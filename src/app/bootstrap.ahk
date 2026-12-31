; Application startup, quick-launch choice, tray wiring and shutdown.

global LauncherExpansionToggle := 0

StartLauncher()
{
    global HoverTimer, LauncherGui

    if !RecoverPortableLauncherRestores()
    {
        MsgBox("Launcher data restore recovery could not complete safely. Close other launcher instances and extensions, then reopen TES3NP. Recovery files have been retained.", "Launcher Data", "Icon!")
        ExitApp()
    }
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
    if !CTLauncherBookEnabled()
        SetTimer(StartOfficialCatalogMonitoring, -1250)
    SetTimer(OfferDesktopShortcutOnFirstLaunch, -1800)
    LogLauncherEvent("Launcher startup completed. Version v" AppConfig.Version ".")
    SetTimer(StartEmbeddedInGameChat, -1)
}

RequireLauncherAssets()
{
    for asset in ["backgrounds\launcher.png", "controls\update-unread-circle.png", "controls\scroll-panel.png", "headings\quest.png",
        "headings\together.png", "controls\button.png", "backgrounds\character-book.png", "backgrounds\character-book-editor.png", "icons\tes3np.ico"]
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
    OnExit(CTLauncherGuardExit)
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
DisposeLauncherResetPresentation(resetFeedbackHwnd := 0)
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
    DestroyLauncherResetWindows(resetFeedbackHwnd)
    DisposeButtonPainter()
    if !ReleaseLauncherMorrowindFont()
        throw Error("The launcher font could not be released.")
    for icon in IconHandles
        DllCall("DestroyIcon", "Ptr", icon)
    IconHandles := []
}

DestroyLauncherResetWindows(resetFeedbackHwnd := 0)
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
            if hwnd = root || hwnd = resetFeedbackHwnd || !DllCall("IsWindow", "Ptr", hwnd)
                continue
            gui := GuiFromHwnd(hwnd)
            if IsObject(gui)
                DestroyScaledMenu(gui)
        }
        if root && DllCall("IsWindow", "Ptr", root)
            DestroyScaledMenu(LauncherGui)
        for hwnd in WinGetList(pidSelector)
            if hwnd != resetFeedbackHwnd && IsObject(GuiFromHwnd(hwnd))
                throw Error("A launcher window is still active.")
    }
    finally DetectHiddenWindows(oldHidden)
}

; The restart coordinator is an in-memory Windows PowerShell command, not a
; script stored in the AppData we just deleted. Only a positively committed
; handoff can relaunch, and only after the exact old process has exited.
ResetRestartEncodedCommand(script)
{
    bytes := Buffer(StrPut(script, "UTF-16") * 2, 0)
    StrPut(script, bytes, "UTF-16")
    characters := 0, flags := 0x40000001
    if !DllCall("crypt32\CryptBinaryToStringW", "Ptr", bytes, "UInt", StrLen(script) * 2,
        "UInt", flags, "Ptr", 0, "UInt*", &characters)
        throw Error("Could not prepare the reset restart command.")
    encoded := Buffer(characters * 2, 0)
    if !DllCall("crypt32\CryptBinaryToStringW", "Ptr", bytes, "UInt", StrLen(script) * 2,
        "UInt", flags, "Ptr", encoded, "UInt*", &characters)
        throw Error("Could not encode the reset restart command.")
    return StrGet(encoded, "UTF-16")
}

NewResetRestartEvent(name)
{
    DllCall("SetLastError", "UInt", 0)
    handle := DllCall("CreateEventW", "Ptr", 0, "Int", true, "Int", false, "Str", name, "Ptr")
    failure := A_LastError
    if !handle || failure = 183
    {
        if handle
            DllCall("CloseHandle", "Ptr", handle)
        throw Error("Could not reserve the reset restart signal.")
    }
    return handle
}

ResetRestartWorkerScript(pid, birth, executable, arguments, directory, root, readyName, commitName, showFailure := true, commitTimeout := 15000, restoreHash := "")
{
    ; All strings are single-quoted PowerShell literals, then UTF-16 encoded.
    ; No discovered cmdlets, script files, raw user arguments, or shell dispatch.
    script := "$ErrorActionPreference='Stop'`n$committed=$false`n$parent=$ready=$commit=$null`ntry {`n"
    script .= "$ready=[Threading.EventWaitHandle]::OpenExisting('" PsQuote(readyName) "')`n"
    script .= "$commit=[Threading.EventWaitHandle]::OpenExisting('" PsQuote(commitName) "')`n"
    script .= "$parent=[Diagnostics.Process]::GetProcessById(" pid ")`n$null=$parent.Handle`n"
    script .= "if ($parent.StartTime.ToFileTimeUtc() -ne " birth ") { throw 'Wrong parent.' }`n"
    script .= "$null=$ready.Set()`nif (!$commit.WaitOne(" Max(1, Min(15000, commitTimeout)) ")) { exit 2 }`n$committed=$true`n"
    script .= "if (!$parent.WaitForExit(20000) -or $parent.ExitCode -ne 0) { throw 'Parent did not exit cleanly.' }`n"
    if restoreHash = ""
    {
        script .= "try { $null=[IO.File]::GetAttributes('" PsQuote(root) "'); throw 'Reset directory exists.' } "
        script .= "catch { $cause=$_.Exception; while ($null -ne $cause.InnerException) { $cause=$cause.InnerException }; if ($cause -isnot [IO.FileNotFoundException] -and $cause -isnot [IO.DirectoryNotFoundException]) { throw } }`n"
    }
    else
    {
        if !RegExMatch(restoreHash, "i)^[0-9a-f]{64}$")
            throw Error("Restore restart requires a verified settings identity.")
        script .= "$root='" PsQuote(root) "'`n$attrs=[IO.File]::GetAttributes($root)`n"
        script .= "if (($attrs -band 1040) -ne 16) { throw 'Invalid restored profile directory.' }`n"
        script .= "$settings=[IO.Path]::Combine($root,'settings.ini')`n$attrs=[IO.File]::GetAttributes($settings)`n"
        script .= "if (($attrs -band 1040) -ne 0) { throw 'Invalid restored settings file.' }`n"
        script .= "$stream=[IO.File]::OpenRead($settings)`n$hasher=$null`ntry { if ($stream.Length -gt 4194304) { throw 'Oversized restored settings.' }; $hasher=[Security.Cryptography.SHA256]::Create(); $actual=[BitConverter]::ToString($hasher.ComputeHash($stream)).Replace('-',''); if ($actual -ne '" restoreHash "') { throw 'Restored settings changed.' } } finally { $stream.Dispose(); if ($null -ne $hasher) { $hasher.Dispose() } }`n"
    }
    script .= "$start=[Diagnostics.ProcessStartInfo]::new()`n$start.FileName='" PsQuote(executable) "'`n"
    script .= "$start.Arguments='" PsQuote(arguments) "'`n$start.WorkingDirectory='" PsQuote(directory) "'`n"
    script .= "$start.UseShellExecute=$false`n$replacement=[Diagnostics.Process]::Start($start)`n"
    script .= "if ($null -eq $replacement) { throw 'Restart failed.' }`n$replacement.Dispose()`nexit 0`n} catch {`n"
    if showFailure
    {
        failureText := restoreHash = "" ? "AppData was reset, but TES3NP could not restart. Please reopen TES3NP manually."
            : "Launcher data was imported, but TES3NP could not restart. Please reopen TES3NP manually."
        title := restoreHash = "" ? "tes3np - Reset AppData" : "tes3np - Import Launcher Data"
        script .= "if ($committed) { try { $null=[Reflection.Assembly]::Load('System.Windows.Forms, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089'); $null=[Windows.Forms.MessageBox]::Show('" PsQuote(failureText) "','" PsQuote(title) "') } catch {} }`n"
    }
    script .= "exit 1`n} finally { foreach ($item in @($parent,$ready,$commit)) { if ($null -ne $item) { $item.Dispose() } } }"
    return script
}

StartResetRestartWorker(pid, birth, executable, arguments, directory, root, showFailure := true, commitTimeout := 15000, restoreHash := "")
{
    if !pid || !birth || !FileExist(executable)
        throw Error("Reset restart identity is unavailable.")
    token := "Local\TES3NP.Reset." NewLauncherFileId()
    readyName := token ".Ready", commitName := token ".Commit"
    job := {Ready: 0, Commit: 0, ProcessHandle: 0}
    try
    {
        job.Ready := NewResetRestartEvent(readyName)
        job.Commit := NewResetRestartEvent(commitName)
        script := ResetRestartWorkerScript(pid, birth, executable, arguments, directory, root, readyName, commitName, showFailure, commitTimeout, restoreHash)
        powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        command := '"' powershell '" -NoProfile -NonInteractive -EncodedCommand ' ResetRestartEncodedCommand(script)
        worker := StartLauncherOwnedProcess(powershell, command, directory, true)
        job.ProcessHandle := worker.ProcessHandle
        if DllCall("WaitForSingleObject", "Ptr", job.Ready, "UInt", 7000, "UInt") != 0
            || GameProcessWaitState(job.ProcessHandle) != "running"
            throw Error("Reset restart worker did not confirm readiness.")
        return job
    }
    catch
    {
        CloseResetRestartWorker(job)
        throw
    }
}

CloseResetRestartWorker(job)
{
    for key in ["Ready", "Commit", "ProcessHandle"]
        if job.%key%
        {
            DllCall("CloseHandle", "Ptr", job.%key%)
            job.%key% := 0
        }
}

CommitResetRestartWorker(job)
{
    if GameProcessWaitState(job.ProcessHandle) != "running"
        || !DllCall("SetEvent", "Ptr", job.Commit, "Int")
        throw Error("Could not authorize the reset restart.")
}

StartLauncherResetRestart(root)
{
    global LauncherDataResetting, LauncherResetSettingsLease, AppDataDirectory
    if !LauncherDataResetting || !LauncherResetSettingsLease || root != AppDataDirectory
        throw Error("Reset restart requires the confirmed launcher reset.")
    attributes := DllCall("GetFileAttributesW", "Str", root, "UInt")
    failure := A_LastError
    if attributes != 0xFFFFFFFF || (failure != 2 && failure != 3)
        throw Error("Reset restart requires absent AppData.")
    executable := A_IsCompiled ? A_ScriptFullPath : A_AhkPath
    arguments := A_IsCompiled ? "" : '"' A_ScriptFullPath '"'
    pid := DllCall("GetCurrentProcessId", "UInt")
    birth := ProcessCreationStamp(DllCall("GetCurrentProcess", "Ptr"))
    job := StartResetRestartWorker(pid, birth, executable, arguments, A_ScriptDir, root)
    try CommitResetRestartWorker(job)
    finally CloseResetRestartWorker(job)
}


; Only a confirmed, verified portable restore uses the existing restart
; coordinator's restored-file mode. Unlike a reset, settings must exist
; and match the normalized payload both before and after the old PID exits.
StartLauncherRestoreRestart(restoreHash)
{
    global LauncherDataResetting, LauncherResetSettingsLease, AppDataDirectory, DataFile
    if !LauncherDataResetting || !LauncherResetSettingsLease
        || !ResourcePlainDirectory(AppDataDirectory)
        || GetFullPath(DataFile) != GetFullPath(AppDataDirectory "\settings.ini")
        || !RegExMatch(restoreHash, "i)^[0-9a-f]{64}$")
        || LauncherSettingsIdentity(DataFile) != restoreHash
        throw Error("Restore restart requires verified imported settings.")
    executable := A_IsCompiled ? A_ScriptFullPath : A_AhkPath
    arguments := A_IsCompiled ? "" : '"' A_ScriptFullPath '"'
    pid := DllCall("GetCurrentProcessId", "UInt")
    birth := ProcessCreationStamp(DllCall("GetCurrentProcess", "Ptr"))
    job := StartResetRestartWorker(pid, birth, executable, arguments, A_ScriptDir, AppDataDirectory, true, 15000, restoreHash)
    try CommitResetRestartWorker(job)
    finally CloseResetRestartWorker(job)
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
