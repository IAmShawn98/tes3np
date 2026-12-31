; Serialized login and tracking of launched game clients.

; Track successfully launched clients without retaining credentials or HWNDs.
global TES3NPActiveGameHandles := []
; Only opted-in characters retain a reconnect reference; session-aware macros
; can observe a selected process without owning its login or recovery.
global TES3NPCrashRecovery := Map()
global TES3NPRecoveryQueue := Map()
global GameRecoveryGeneration := 0
global GameLaunchIntent := 0
; Local, account-protected identities of completed launcher-owned sessions.
global GameSessionJournalEnabled := false
global GameSessionJournalPending := []
global GameSessionJournalDirty := false
global GameSessionJournalLease := 0
global GameSessionJournalStopRequested := false
global GameSessionJournalRetryMs := 1000

GameProcessWaitState(handle)
{
    if !handle
        return "unknown"
    result := DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 0, "UInt")
    return result = 0 ? "exited" : (result = 258 ? "running" : "unknown")
}

CountTES3NPGameClients()
{
    global TES3NPActiveGameHandles, TES3NPCrashRecovery, Client
    previous := Critical("On")
    try
    {
        live := []
        count := 0
        for handle in TES3NPActiveGameHandles
        {
            ; Only a positively signaled exit releases capacity. An unexpected
            ; wait failure is not evidence that the process has ended.
            occupied := GameProcessWaitState(handle) != "exited"
            if occupied
                count += 1
            if occupied || TES3NPCrashRecovery.Has(handle) || (Client.Enabled && Client.ProcessHandle = handle)
                live.Push(handle)
            else
                DllCall("CloseHandle", "Ptr", handle)
        }
        TES3NPActiveGameHandles := live
        return count
    }
    finally Critical(previous)
}

; CreateProcessW provides the original process handle, even for an immediate
; exit, without a second PID lookup. No shell, inherited handles or changed
; game arguments. The primary thread handle is not needed after dispatch.
DispatchTrackedGameProcess(session, arguments, workingDirectory)
{
    global Client, TES3NPActiveGameHandles
    previous := Critical("On")
    try
    {
        if Client != session || !session.Enabled || session.ProcessHandle || session.Phase != "launch"
            return "stale"
        if CountTES3NPGameClients() >= 4
            return "limit"
        command := '"' session.Executable '" ' arguments
        mutableCommand := Buffer(StrPut(command, "UTF-16") * 2, 0)
        StrPut(command, mutableCommand, "UTF-16")
        startup := Buffer(A_PtrSize = 8 ? 104 : 68, 0)
        NumPut("UInt", startup.Size, startup, 0)
        info := Buffer(2 * A_PtrSize + 8, 0)
        ; Reserve array storage before starting a process.
        TES3NPActiveGameHandles.Capacity := Max(TES3NPActiveGameHandles.Capacity, TES3NPActiveGameHandles.Length + 1)
        if !DllCall("Kernel32\CreateProcessW", "Str", session.Executable, "Ptr", mutableCommand.Ptr,
            "Ptr", 0, "Ptr", 0, "Int", false, "UInt", 0, "Ptr", 0, "Str", workingDirectory,
            "Ptr", startup.Ptr, "Ptr", info.Ptr, "Int")
            throw Error("Game process creation failed.")
        handle := NumGet(info, 0, "Ptr")
        thread := NumGet(info, A_PtrSize, "Ptr")
        ; Successful CreateProcessW guarantees these handles and identifiers.
        ; Publish ownership before any fallible follow-up or message pumping.
        TES3NPActiveGameHandles.Push(handle)
        session.ProcessHandle := handle
        session.PID := NumGet(info, 2 * A_PtrSize, "UInt")
        DllCall("CloseHandle", "Ptr", thread)
        return "started"
    }
    finally Critical(previous)
}

GameSessionProcessIsLive(session)
{
    return GameProcessWaitState(session.ProcessHandle) = "running"
        && DllCall("GetProcessId", "Ptr", session.ProcessHandle, "UInt") = session.PID
}

ReleaseTES3NPGameClients()
{
    global TES3NPActiveGameHandles
    for handle in TES3NPActiveGameHandles
        DllCall("CloseHandle", "Ptr", handle)
    TES3NPActiveGameHandles := []
}

CanStartAnotherTES3NPGame()
{
    count := CountTES3NPGameClients()
    if count >= 4
    {
        LogLauncherEvent("GAME | BLOCKED | Four TES3MP clients are already running.")
        MsgBox("TES3NP allows up to four simultaneous TES3MP clients. Close one game client before launching another.", "Game client limit")
        return false
    }
    return true
}

LaunchProfile(*)
{
    global SelectedProfile
    LaunchProfileIndex(SelectedProfile)
}

PlayVisibleProfile(position, *)
{
    global CharacterListPage
    index := VisibleCharacterProfileIndex(position)
    if index
    {
        CancelCharacterRowNameEdit()
        LaunchProfileIndex(index)
    }
}

ValidateLaunch(profile, executable)
{
    if !EnsureMorrowindForGameLaunch()
        return false
    SplitPath(executable, &filename)
    if StrLower(filename) != "tes3mp.exe" || !FileExist(executable)
    {
        LogLauncherEvent("GAME | BLOCKED | Selected TES3MP executable is missing or invalid.")
        MsgBox("TES3MP executable not found:" Chr(10) executable Chr(10) Chr(10) "Open Launcher Settings to select a working client, or return to the bundled one.", "Missing TES3MP client", "Icon!")
        return false
    }
    if !ValidateSelectedClientRuntime(executable)
        return false
    if ProfileHasUnreadablePassword(profile) || profile.Password = ""
    {
        LogLauncherEvent("GAME | BLOCKED | Character credentials require attention.")
        MsgBox("Edit " profile.Name " and re-enter their password.", "tes3np")
        return false
    }
    return true
}

; Snapshot only launch-relevant values in memory. A reloaded identical
; profile is valid, but a removed, edited or ambiguous profile is not.
NewGameLaunchApproval(profile, manual := false)
{
    global GameLaunchIntent
    previous := Critical("On")
    try
    {
        if manual
            GameLaunchIntent += 1
        return {Intent: GameLaunchIntent, Profile: IsObject(profile) ? profile.Clone() : 0,
            ClientChoice: GameLaunchClientChoice()}
    }
    finally Critical(previous)
}

InvalidateGameLaunchApproval()
{
    global GameLaunchIntent
    GameLaunchIntent += 1
}

GameLaunchClientChoice()
{
    global DataFile
    mode := IniRead(DataFile, "Launch", "ClientMode", "Bundled")
    source := (mode = "CustomExe" || mode = "CustomRuntime" || mode = "Custom")
        ? Trim(IniRead(DataFile, "Launch", "CustomExecutable", "")) : ""
    return mode "|" source
}

ApprovedGameLaunchProfile(snapshot, profiles)
{
    if !IsObject(snapshot) || ProfileHasUnreadablePassword(snapshot)
        return 0
    found := 0
    for saved in profiles
    {
        if saved.Name != snapshot.Name
            continue
        ; A second matching name makes the selection ambiguous, even when
        ; its password differs. Never substitute another saved character.
        if IsObject(found) || ProfileHasUnreadablePassword(saved) || !(saved.Name == snapshot.Name)
            || !(saved.Password == snapshot.Password)
            || saved.UsernameDelay != snapshot.UsernameDelay || saved.PasswordDelay != snapshot.PasswordDelay
            || saved.LoadDelay != snapshot.LoadDelay || saved.AutoReconnect != snapshot.AutoReconnect
            return 0
        found := saved
    }
    return found
}

GameLaunchApprovalCurrent(approval)
{
    global GameLaunchIntent, Profiles, LauncherDataResetting, ClientCacheBusy
    return IsObject(approval) && !LauncherDataResetting && !ClientCacheBusy && approval.Intent = GameLaunchIntent
        && approval.ClientChoice == GameLaunchClientChoice()
        && (!IsObject(approval.Profile) || IsObject(ApprovedGameLaunchProfile(approval.Profile, Profiles)))
}

; Recovery status must be evaluated after all preparation, not merely
; when a retry was queued. Manual Play remains independent of Online.
GameLaunchDispatchApproval(session)
{
    global GameRecoveryGeneration, Profiles
    if !GameLaunchApprovalCurrent(session.Approval) || !CanUseNPLauncher(false)
        return "cancel"
    if !session.Recovering
        return "allow"
    record := session.SessionRecord
    if session.RecoveryGeneration != GameRecoveryGeneration || !IsObject(record)
        || !GameObserverRecoveryAllowed(record)
        || RecoveryProfileForRecord(record) != ApprovedGameLaunchProfile(session.Approval.Profile, Profiles)
        || !IsObject(RecoveryProfileForRecord(record))
        return "cancel"
    return GameRecoveryServerOnline() ? "allow" : "park"
}

LaunchProfileIndex(index)
{
    LogLauncherEvent("GAME | SOURCE | Manual character launch requested | Index: " index ".")
    global Client, Profiles
    if Client.Enabled
    {
        LogLauncherEvent("GAME | BLOCKED | Launch requested while another monitored session is active.")
        if Client.Phase = "launch" || Client.Phase = "window"
            return
        MsgBox("TES3NP is still completing a character login. Try the next character when that login finishes.", "tes3np")
        return
    }
    if index < 1 || index > Profiles.Length || !CanUseNPLauncher() || !CanStartAnotherTES3NPGame()
        return
    profile := Profiles[index]
    approval := NewGameLaunchApproval(profile, true)
    executable := GetSharedExecutable(&cacheExpectation)
    claim := GetWaitingMacroSession(profile.Name)
    if IsObject(claim) && !profile.AutoReconnect
    {
        answer := MsgBox("A session-aware macro is waiting for a character. Crash Assist is disabled for this character."
            . "`n`nYes: continue without automatic recovery.`nNo: return to Character Book to enable Crash Assist, then Play again.",
            "Crash Assist is disabled", "YesNo Icon! Default2")
        if answer != "Yes"
            return
    }
    if ValidateLaunch(profile, executable)
    {
        if IsObject(claim)
            StartProfileSession(profile, executable, false, false, -1, 0, claim, cacheExpectation, approval)
        else
            StartProfileSession(profile, executable, false, false, -1, 0, 0, cacheExpectation, approval)
    }
}

StartProfileSession(profile, executable, packChecked := false, packCurrent := false, recoveryGeneration := -1,
    record := 0, macroClaim := 0, cacheExpectation := 0, approval := 0)
{
    global Client, TES3MPLastMismatchEvidence, DataFile, GameRecoveryGeneration, TES3NPRecoveryQueue, Profiles
    recovering := recoveryGeneration >= 0
    if recovering
    {
        if !IsObject(record) || !TES3NPRecoveryQueue.Has(record) || recoveryGeneration != GameRecoveryGeneration
            return
        record.PreflightUntil := 0
        record.RecoveryNoticeHandedOff := false
        profile := RecoveryProfileForRecord(record)
        if !GameObserverRecoveryAllowed(record) || !IsObject(profile)
        {
            CancelQueuedGameRecovery(record)
            return
        }
        if !GameRecoveryServerOnline()
            return
    }
    if !GameLaunchApprovalCurrent(approval)
    {
        if recovering && TES3NPRecoveryQueue.Has(record)
            CancelQueuedGameRecovery(record)
        return
    }
    ; A file picker or prompt can yield to another launch request.
    if Client.Enabled || !CanUseNPLauncher(!recovering) || !CanStartAnotherTES3NPGame()
        return
    config := PatchConfigurationPath()
    if !packChecked && ExpansionPackInLoadOrder(config)
    {
        if recovering
        {
            ; Retire the recovery notice before the existing preflight draws.
            ; The presentation-only flag also suppresses timer re-creation.
            record.RecoveryNoticeHandedOff := true
            DisposeGameRecoveryNotice()
        }
        if TES3MPCheckExpansionBeforeAction(config,
            ResumeProfileLaunch.Bind(profile, executable, recoveryGeneration, record, macroClaim, cacheExpectation, approval))
        {
            if recovering
                record.PreflightUntil := A_TickCount + 120000
            return
        }
    }
    previousCritical := Critical("On")
    try
    {
        if !GameLaunchApprovalCurrent(approval)
        {
            if recovering && TES3NPRecoveryQueue.Has(record)
                CancelQueuedGameRecovery(record)
            return
        }
        if Client.Enabled || !CanUseNPLauncher(false)
            || (recovering && (recoveryGeneration != GameRecoveryGeneration
                || !TES3NPRecoveryQueue.Has(record) || !GameRecoveryServerOnline()))
            return
        if IsObject(approval.Profile)
            profile := ApprovedGameLaunchProfile(approval.Profile, Profiles)
        if recovering
        {
            if !GameObserverRecoveryAllowed(record) || RecoveryProfileForRecord(record) != profile
            {
                CancelQueuedGameRecovery(record)
                return
            }
            TES3NPRecoveryQueue.Delete(record)
            record.Profile := profile
            record.CharacterLabel := SubStr(profile.Name, 1, 100)
            record.CharacterSpecies := NormalizeCharacterSpecies(profile.HasOwnProp("Species") ? profile.Species : "")
            record.CharacterPortrait := NormalizeCustomPortraitFile(profile.HasOwnProp("PortraitFile") ? profile.PortraitFile : "")
            record.RecoveryCause := ""
            record.MaintenanceCloseUntil := 0
        }
        else if IsObject(profile)
        {
            superseded := []
            for _, pending in TES3NPRecoveryQueue
                if pending.Profile.Name == profile.Name && pending.Profile.Password == profile.Password
                    superseded.Push(pending)
            for pending in superseded
                CancelQueuedGameRecovery(pending)
            ; Retain a lifetime record for every saved-character launch.
            ; Recovery credentials remain restricted to enabled profiles.
            record := NewTrackedGameSession(profile)
            CTLauncherClaimWaiting(record)
            AttachWaitingMacroSession(record, macroClaim)
        }
        if IsObject(record)
            SetTrackedGameState(record, "LoggingIn")
        session := {PID: 0, HWND: 0, Phase: "launch", Deadline: 0, Enabled: true, LaunchIssued: false,
            Profile: IsObject(profile) ? {Name: profile.Name, Password: profile.Password} : 0, Executable: executable, CacheExpectation: cacheExpectation,
            UsernameDelay: IsObject(profile) ? profile.UsernameDelay : 0,
            PasswordDelay: IsObject(profile) ? profile.PasswordDelay : 0,
            LoadDelay: IsObject(profile) ? profile.LoadDelay : 0, ProcessHandle: 0,
            ExpansionPackCurrent: packCurrent, AutoMaximize: false,
            SavedProfile: IsObject(profile) && profile.AutoReconnect ? profile : 0, Recovering: recovering,
            SessionRecord: record, Approval: approval, RecoveryGeneration: recoveryGeneration}
        Client := session
    }
    finally Critical(previousCritical)
    if recovering
        DisposeGameRecoveryNotice()
    ResetPendingExpansionPromptForNewLaunch()
    ; Every login gets fresh mismatch evidence. Retain the previous result
    ; only while its own failed-login dialog is available for Copy Info.
    TES3MPLastMismatchEvidence := 0
    source := recovering ? "Crash recovery" : (IsObject(profile) ? "Manual character" : "New Adventure")
    profileName := IsObject(profile) ? profile.Name : "New Adventure"
    LogLauncherEvent("GAME | SOURCE | StartProfileSession | Source: " source " | Character: " profileName ".")
    LogLauncherEvent("GAME | Launch requested | Character: " profileName ".")
    LogLauncherEvent("GAME | CLIENT | Mode: " IniRead(DataFile, "Launch", "ClientMode", "Bundled"))
    if Client != session || !Client.Enabled
        return
    if IsObject(profile)
    {
        BeginGameLoginProgress(profile.Name, profile.HasOwnProp("Species") ? profile.Species : "",
            profile.HasOwnProp("PortraitFile") ? profile.PortraitFile : "")
        SetTimer(UpdateGameLoginProgress, AppConfig.TooltipMs)
    }
    SetTimer(ClientTick, AppConfig.WatchdogMs)
    ClientTick()
}

ResumeProfileLaunch(profile, executable, recoveryGeneration, record, macroClaim, cacheExpectation, approval, packCurrent := false)
{
    StartProfileSession(profile, executable, true, packCurrent, recoveryGeneration, record, macroClaim, cacheExpectation, approval)
}

StopGameRecovery(*)
{
    global TES3NPCrashRecovery, GameRecoveryGeneration, TES3NPRecoveryQueue, GameSessionJournalPending, GameLaunchIntent, GameSessionJournalStopRequested
    previous := Critical("On")
    try
    {
        GameRecoveryGeneration += 1
        GameLaunchIntent += 1
        GameSessionJournalStopRequested := true
        for _, record in TES3NPCrashRecovery
            record.AllowRecovery := false, record.Profile := 0
        for entry in GameSessionJournalPending
            entry.AllowRecovery := false
        for _, record in TES3NPRecoveryQueue
        {
            record.AllowRecovery := false
            SetTrackedGameState(record, "Ended")
        }
        TES3NPRecoveryQueue.Clear()
        StopClient()
        SetTimer(RefreshGameRecoveryNotice, 0)
        DisposeGameRecoveryNotice()
        SaveTrackedGameJournal()
    }
    finally Critical(previous)
}

StopClient(*)
{
    global Client, LoginProgressMode, LoginProgressCloseAt, TES3NPCrashRecovery, TES3NPRecoveryQueue
    previous := Critical("On")
    try
    {
        if Client.HasOwnProp("SessionRecord") && IsObject(Client.SessionRecord)
        {
            record := Client.SessionRecord
            if record.State = "LoggingIn" || (record.State = "Recovering" && !TES3NPRecoveryQueue.Has(record))
                SetTrackedGameState(record, "Failed")
            Client.SessionRecord := 0
        }
        wasEnabled := Client.Enabled
        phase := Client.Phase
        Client.Enabled := false
        Client.Phase := "stopped"
        if !TES3NPCrashRecovery.Count && !TES3NPRecoveryQueue.Count
            SetTimer(ClientTick, 0)
        ; Saved LoadDelay may be only one second. Keep the four-second visual
        ; finishing sequence alive when the successful manual watchdog ends.
        keepProgress := Client.HasOwnProp("KeepLoginProgress") && Client.KeepLoginProgress
            && LoginProgressMode = "complete" && A_TickCount < LoginProgressCloseAt
        if !keepProgress
        {
            SetTimer(UpdateGameLoginProgress, 0)
            ; Cancellation, crash, plugin rejection and manual Stop must tear
            ; down the native always-on-top card, not merely clear its state.
            DisposeGameLoginProgress()
        }
        Client.Profile := 0
        if Client.HasOwnProp("Approval")
            Client.Approval := 0
        if Client.HasOwnProp("SavedProfile")
            Client.SavedProfile := 0
        Client.ProcessHandle := 0
        if wasEnabled
            LogLauncherEvent("GAME | Recovery stopped | Previous phase: " phase ".")
    }
    finally Critical(previous)
}

FindGameWindow(pid)
{
    for hwnd in WinGetList("ahk_pid " pid)
    {
        ; The window can disappear while the process is closing.
        try className := WinGetClass("ahk_id " hwnd)
        catch
            continue
        if !InStr(className, "SDL") || !DllCall("IsWindowVisible", "Ptr", hwnd)
            continue
        return hwnd
    }
    return 0
}

EndClientMonitoring(reason)
{
    global Client
    profileName := IsObject(Client.Profile) ? Client.Profile.Name : "New Adventure"
    LogLauncherEvent("GAME | STOP | Character: " profileName " | Reason: " reason ".")
    StopClient()
}

FindCrashRecoveryProfile(profile)
{
    global Profiles
    if !IsObject(profile) || ProfileHasUnreadablePassword(profile)
        return 0
    ; Reopening the Character Book reloads profiles from disk. Match the
    ; login rather than the object, and fail closed if it is ambiguous.
    found := 0
    for saved in Profiles
    {
        if ProfileHasUnreadablePassword(saved)
            continue
        if saved == profile
            return saved.AutoReconnect ? saved : 0
        if saved.Name == profile.Name && saved.Password == profile.Password
        {
            if IsObject(found)
                return 0
            found := saved
        }
    }
    return IsObject(found) && found.AutoReconnect ? found : 0
}

IsTES3MPCrashExit(exitCode)
{
    ; The legacy client may return other nonzero codes for startup failures.
    ; Recognize Windows crash statuses, including typical unhandled C++ errors.
    return exitCode = 0xC0000005 || exitCode = 0xC000001D || exitCode = 0xC0000094
        || exitCode = 0xC00000FD || exitCode = 0xC0000374 || exitCode = 0xC0000409
        || exitCode = 0xE06D7363
}

ReadTES3MPExitCode(handle)
{
    if handle
    {
        result := Buffer(4, 0)
        if DllCall("GetExitCodeProcess", "Ptr", handle, "Ptr", result)
            return NumGet(result, 0, "UInt")
    }
    return -1
}

; The host owns the profile and resolves display-only identity for native controls.
; A macro never receives the saved profile, credentials or portrait path.
NewTrackedGameSession(profile)
{
    return {Profile: profile.AutoReconnect ? profile : 0, CharacterLabel: SubStr(profile.Name, 1, 100),
        CharacterKey: profile.Name,
        CharacterSpecies: NormalizeCharacterSpecies(profile.HasOwnProp("Species") ? profile.Species : ""),
        CharacterPortrait: NormalizeCustomPortraitFile(profile.HasOwnProp("PortraitFile") ? profile.PortraitFile : ""),
        Link: 0, State: "LoggingIn", PID: 0, HWND: 0, Handle: 0,
        Birth: 0, Executable: "", RestoredPending: false,
        AllowRecovery: !!profile.AutoReconnect, RecoveryCause: "", RecoveryObserver: 0, Attempts: 0, Due: 0,
        ReadyAt: 0, NextProbe: 0, PreflightUntil: 0, MaintenanceCloseUntil: 0}
}

SetTrackedGameState(record, state)
{
    wasReady := record.State = "Ready"
    record.State := state
    if state = "Ended" || state = "Failed"
        record.Profile := 0, record.AllowRecovery := false
    if IsObject(record.Link) && record.Link.Record == record
        record.Link.State := state
    if wasReady || state = "Ready"
        SaveTrackedGameJournal()
}

ProcessCreationStamp(handle)
{
    if !handle
        return 0
    times := Buffer(32, 0)
    if !DllCall("GetProcessTimes", "Ptr", handle, "Ptr", times.Ptr,
        "Ptr", times.Ptr + 8, "Ptr", times.Ptr + 16, "Ptr", times.Ptr + 24)
        return 0
    return NumGet(times, 0, "Int64")
}

; A session journal is local runtime state, not a portable backup or macro
; protocol. It records only identities from completed, launcher-owned logins.
; The whole bounded payload uses the existing current-user DPAPI protection.
TrackedGameProcessImage(handle)
{
    if !handle
        return ""
    count := 32768, imageBuffer := Buffer(count * 2, 0)
    if !DllCall("Kernel32\QueryFullProcessImageNameW", "Ptr", handle, "UInt", 0,
        "Ptr", imageBuffer.Ptr, "UInt*", &count, "Int")
        return ""
    return StrGet(imageBuffer, count, "UTF-16")
}

GameJournalIdentityValid(pid, birth)
{
    return RegExMatch(String(pid), "^[1-9][0-9]{0,9}$") && pid + 0 <= 4294967295
        && RegExMatch(String(birth), "^[1-9][0-9]{0,17}$")
}

GameJournalEntryValid(entry)
{
    if !GameJournalIdentityValid(entry.PID, entry.Birth)
        || !RegExMatch(String(entry.AllowRecovery + 0), "^[01]$")
        || StrLen(entry.CharacterKey) < 1 || StrLen(entry.CharacterKey) > 256
        || RegExMatch(entry.CharacterKey, "[\x00-\x1F\x7F|]")
        || StrLen(entry.Executable) > 4096 || RegExMatch(entry.Executable, "[\x00-\x1F\x7F|]")
        || !RegExMatch(entry.Executable, "i)^(?:[a-z]:\\|\\\\)")
        return false
    SplitPath(entry.Executable, &filename)
    return StrLower(filename) = "tes3mp.exe"
}

GameJournalText(ownerPID, ownerBirth, entries)
{
    if !GameJournalIdentityValid(ownerPID, ownerBirth) || entries.Length > 4
        throw Error("Invalid game session journal.")
    result := "TES3NP-GAME-SESSIONS-1|" ownerPID "|" ownerBirth
    seen := Map()
    for entry in entries
    {
        if !GameJournalEntryValid(entry) || seen.Has(entry.PID + 0)
            throw Error("Invalid game session identity.")
        seen[entry.PID + 0] := true
        result .= Chr(10) entry.PID "|" entry.Birth "|" (entry.AllowRecovery ? 1 : 0)
            . "|" entry.CharacterKey "|" entry.Executable
    }
    return result
}

ParseGameJournal(text)
{
    try
    {
        if StrLen(text) > 18000
            return 0
        lines := StrSplit(text, Chr(10)), header := StrSplit(lines[1], "|")
        if lines.Length > 5 || header.Length != 3 || header[1] != "TES3NP-GAME-SESSIONS-1"
            || !GameJournalIdentityValid(header[2], header[3])
            return 0
        entries := [], seen := Map()
        Loop lines.Length - 1
        {
            fields := StrSplit(lines[A_Index + 1], "|")
            if fields.Length != 5 || !RegExMatch(fields[3], "^[01]$")
                return 0
            entry := {PID: fields[1], Birth: fields[2], AllowRecovery: fields[3] = "1",
                CharacterKey: fields[4], Executable: fields[5]}
            if !GameJournalEntryValid(entry) || seen.Has(entry.PID + 0)
                return 0
            entry.PID += 0, entry.Birth += 0, seen[entry.PID] := true
            entries.Push(entry)
        }
        return {OwnerPID: header[2] + 0, OwnerBirth: header[3] + 0, Entries: entries}
    }
    catch
        return 0
}

GameJournalProfile(characterKey, profiles)
{
    found := 0
    for profile in profiles
    {
        if profile.Name == characterKey
        {
            if IsObject(found)
                return 0
            found := profile
        }
    }
    return found
}

; A named kernel object is a lifetime lease shared by cooperating launchers
; with the same normalized local AppData path. No file is locked during reset.
; Existing object or access denied means wait; release by closing the handle.
GameJournalLeaseName(root)
{
    normalized := StrLower(RTrim(GetFullPath(root), "\/"))
    return "Global\TES3NP.GameJournal." StrReplace(normalized, "\", "|")
}

TryGameJournalLease(root)
{
    name := GameJournalLeaseName(root)
    if StrLen(name) >= 260
        return 0
    DllCall("SetLastError", "UInt", 0)
    handle := DllCall("CreateMutexW", "Ptr", 0, "Int", false, "Str", name, "Ptr")
    existed := A_LastError = 183
    if handle && existed
    {
        DllCall("CloseHandle", "Ptr", handle)
        return 0
    }
    return handle
}

; Explicitly distinguish an absent file from access or attribute failure.
ReadGameSessionJournal(path)
{
    attributes := DllCall("GetFileAttributesW", "Str", path, "UInt")
    failure := A_LastError
    if attributes = 0xFFFFFFFF
    {
        if failure = 2
            return {OwnerPID: 0, OwnerBirth: 0, Entries: []}
        throw Error("Game session journal attributes unavailable.")
    }
    if attributes & 0x410
        throw Error("Invalid game session journal file.")
    file := FileOpen(path, "r", "UTF-8")
    if !IsObject(file)
        throw Error("Game session journal unavailable.")
    try
    {
        if file.Length > 1048576
            throw Error("Game session journal too large.")
        encrypted := file.Read(1048577)
        if StrLen(encrypted) > 1048576
            throw Error("Game session journal too large.")
    }
    finally file.Close()
    journal := ParseGameJournal(ProtectPassword(encrypted, false))
    if !IsObject(journal)
        throw Error("Invalid game session journal.")
    return journal
}

; A query failure is not an exit. OpenProcess invalid-parameter (87) for a
; validated nonzero PID is the absent-process case, not access denied.
GameJournalOwnerExited(pid, birth)
{
    handle := DllCall("OpenProcess", "UInt", 0x101000, "Int", 0, "UInt", pid, "Ptr")
    failure := A_LastError
    if !handle
        return failure = 87
    try
    {
        stamp := ProcessCreationStamp(handle)
        return DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 0, "UInt") = 0
            || (stamp && stamp != birth)
    }
    finally DllCall("CloseHandle", "Ptr", handle)
}

SaveTrackedGameJournal()
{
    global GameSessionJournalEnabled, GameSessionJournalPending, GameSessionJournalDirty
    global TES3NPCrashRecovery, LauncherDataResetting, AppDataDirectory, GameSessionJournalLease
    if !GameSessionJournalEnabled || !GameSessionJournalLease || LauncherDataResetting
        return
    static waiting := false
    previous := Critical("On"), temporary := ""
    try
    {
        GameSessionJournalDirty := true
        entries := CollectGameJournalEntries(TES3NPCrashRecovery, GameSessionJournalPending)
        owner := DllCall("GetCurrentProcess", "Ptr")
        text := GameJournalText(DllCall("GetCurrentProcessId", "UInt"), ProcessCreationStamp(owner), entries)
        DirCreate(AppDataDirectory)
        if !IsPlainLauncherFolder(AppDataDirectory)
            throw Error("Invalid game session journal directory.")
        path := AppDataDirectory "\game-sessions.v1"
        attributes := DllCall("GetFileAttributesW", "Str", path, "UInt")
        failure := A_LastError
        if (attributes = 0xFFFFFFFF && failure != 2)
            || (attributes != 0xFFFFFFFF && attributes & 0x410)
            throw Error("Invalid game session journal file.")
        temporary := path "." NewLauncherFileId() ".tmp"
        file := FileOpen(temporary, "w", "UTF-8-RAW")
        if !IsObject(file)
            throw Error("Cannot write game session journal.")
        try
        {
            encrypted := ProtectPassword(text)
            if file.Write(encrypted) != StrLen(encrypted)
                throw Error("Incomplete game session journal write.")
        }
        finally file.Close()
        FileMove(temporary, path, true)
        GameSessionJournalDirty := false
        waiting := false
    }
    catch
    {
        ; Retry without logging any character identity, path or payload.
        if !waiting
            LogLauncherEvent("GAME | Session journal update deferred; previous data retained.")
        waiting := true
        SetTimer(RefreshRestoredGameSessions, 1000)
    }
    finally
    {
        if temporary != "" && FileExist(temporary)
            try FileDelete(temporary)
        Critical(previous)
    }
}

; An uncertain identity or overflow cannot safely replace a known-good
; journal. Confirmed exit may be omitted; unresolved entries must survive.
CollectGameJournalEntries(records, pending)
{
    entries := [], seen := Map()
    for handle, record in records
    {
        if record.State != "Ready" || record.RecoveryCause != ""
            continue
        state := GameProcessWaitState(handle)
        if state = "exited"
            continue
        if state != "running" || !record.Birth || ProcessCreationStamp(handle) != record.Birth
            || DllCall("GetProcessId", "Ptr", handle, "UInt") != record.PID
            throw Error("Game session identity unavailable.")
        if record.Executable = ""
            record.Executable := TrackedGameProcessImage(handle)
        entry := {PID: record.PID, Birth: record.Birth, CharacterKey: record.CharacterKey,
            Executable: record.Executable, AllowRecovery: !!IsObject(RecoveryProfileForRecord(record))}
        if !GameJournalEntryValid(entry) || seen.Has(entry.PID)
            throw Error("Invalid game session identity.")
        seen[entry.PID] := entry
        entries.Push(entry)
    }
    for entry in pending
    {
        if seen.Has(entry.PID)
        {
            existing := seen[entry.PID]
            if existing.Birth != entry.Birth || !(existing.CharacterKey == entry.CharacterKey)
                || StrLower(existing.Executable) != StrLower(entry.Executable)
                throw Error("Conflicting game session identity.")
            ; Revocation is sticky even when an exact pending entry overlaps.
            existing.AllowRecovery := existing.AllowRecovery && entry.AllowRecovery
            continue
        }
        if !GameJournalEntryValid(entry) || entries.Length >= 4
            throw Error("Game session journal exceeds its limit.")
        seen[entry.PID] := entry
        entries.Push(entry)
    }
    return entries
}

GameJournalProcessMatches(entry, pid, stamp, image)
{
    return pid = entry.PID && stamp = entry.Birth && image != ""
        && StrLower(image) = StrLower(entry.Executable)
}

; Reopen only the exact recorded process, never enumerate unrelated games.
; The existing Ready claim gate still requires its live SDL window.
RestoreJournalGame(entry)
{
    global Profiles, TES3NPCrashRecovery, TES3NPActiveGameHandles
    profile := GameJournalProfile(entry.CharacterKey, Profiles)
    if !IsObject(profile)
        return "discard"
    for handle, record in TES3NPCrashRecovery
        if record.PID = entry.PID && record.Birth = entry.Birth
            return "discard"
    handle := DllCall("OpenProcess", "UInt", 0x101001, "Int", 0, "UInt", entry.PID, "Ptr")
    if !handle
        handle := DllCall("OpenProcess", "UInt", 0x101000, "Int", 0, "UInt", entry.PID, "Ptr")
    failure := A_LastError
    if !handle
        return failure = 87 ? "discard" : "retry"
    retained := false
    try
    {
        state := GameProcessWaitState(handle)
        if state != "running"
            return state = "exited" ? "discard" : "retry"
        stamp := ProcessCreationStamp(handle), image := TrackedGameProcessImage(handle)
        if !stamp || image = ""
            return "retry"
        if !GameJournalProcessMatches(entry, DllCall("GetProcessId", "Ptr", handle, "UInt"), stamp, image)
            return "discard"
        ; Restore never adds a fifth retained handle or duplicates an active
        ; login/anonymous process that is already represented in the registry.
        for active in TES3NPActiveGameHandles
            if DllCall("GetProcessId", "Ptr", active, "UInt") = entry.PID
                && ProcessCreationStamp(active) = stamp
                return "retry"
        if CountTES3NPGameClients() >= 4
            return "retry"
        record := NewTrackedGameSession(profile)
        record.AllowRecovery := entry.AllowRecovery && profile.AutoReconnect
        if !record.AllowRecovery
            record.Profile := 0
        record.Handle := handle, record.PID := entry.PID, record.Birth := stamp
        record.Executable := image, record.HWND := FindGameWindow(entry.PID)
        if record.HWND && DllCall("IsHungAppWindow", "Ptr", record.HWND)
            record.HWND := 0
        record.RestoredPending := !record.HWND
        record.State := "Ready", record.ReadyAt := A_TickCount, record.NextProbe := A_TickCount
        TES3NPCrashRecovery[handle] := record
        TES3NPActiveGameHandles.Push(handle)
        retained := true
        return "restored"
    }
    finally
    {
        if !retained
            DllCall("CloseHandle", "Ptr", handle)
    }
}

RefreshRestoredGameSessions(*)
{
    global GameSessionJournalEnabled, GameSessionJournalPending, GameSessionJournalDirty
    global TES3NPCrashRecovery, LauncherDataResetting, AppConfig
    if !GameSessionJournalEnabled || LauncherDataResetting
    {
        SetTimer(RefreshRestoredGameSessions, 0)
        return
    }
    previous := Critical("On")
    try
    {
        pending := [], changed := false, restored := false, waitingWindow := false
        for entry in GameSessionJournalPending
        {
            try result := RestoreJournalGame(entry)
            catch
                result := "retry"
            if result = "retry"
                pending.Push(entry)
            else
            {
                changed := true
                if result = "restored"
                    restored := true
            }
        }
        GameSessionJournalPending := pending
        for handle, record in TES3NPCrashRecovery
        {
            if !record.RestoredPending || record.State != "Ready" || IsObject(record.Link)
                continue
            if DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 0, "UInt") != 258
                || ProcessCreationStamp(handle) != record.Birth
                || DllCall("GetProcessId", "Ptr", handle, "UInt") != record.PID
                continue
            hwnd := FindGameWindow(record.PID)
            if hwnd && !DllCall("IsHungAppWindow", "Ptr", hwnd)
                record.HWND := hwnd, record.RestoredPending := false
            else
                waitingWindow := true
        }
        if restored
            SetTimer(ClientTick, AppConfig.WatchdogMs)
        if changed || GameSessionJournalDirty
            SaveTrackedGameJournal()
        SetTimer(RefreshRestoredGameSessions, pending.Length || waitingWindow || GameSessionJournalDirty ? 1000 : 0)
    }
    finally Critical(previous)
}

ScheduleGameJournalRestore()
{
    global GameSessionJournalRetryMs
    SetTimer(RestoreTrackedGameJournal, -GameSessionJournalRetryMs)
    GameSessionJournalRetryMs := Min(30000, GameSessionJournalRetryMs * 2)
}

RestoreTrackedGameJournal()
{
    global GameSessionJournalEnabled, GameSessionJournalPending, LauncherDataResetting, AppDataDirectory
    global GameSessionJournalLease, GameSessionJournalStopRequested, GameSessionJournalRetryMs, GameSessionJournalDirty
    static waiting := false
    if LauncherDataResetting || GameSessionJournalEnabled
        return
    previous := Critical("On")
    try
    {
        if !GameSessionJournalLease
            GameSessionJournalLease := TryGameJournalLease(AppDataDirectory)
        if !GameSessionJournalLease
            throw Error("Game session journal lease unavailable.")
        DirCreate(AppDataDirectory)
        if !IsPlainLauncherFolder(AppDataDirectory)
            throw Error("Invalid game session journal directory.")
        journal := ReadGameSessionJournal(AppDataDirectory "\game-sessions.v1")
        if journal.OwnerPID && !GameJournalOwnerExited(journal.OwnerPID, journal.OwnerBirth)
            throw Error("Game session journal owner is active.")
        GameSessionJournalPending := journal.Entries
        if GameSessionJournalStopRequested
            for entry in GameSessionJournalPending
                entry.AllowRecovery := false
        GameSessionJournalEnabled := true
        GameSessionJournalRetryMs := 1000
        waiting := false
        RefreshRestoredGameSessions()
        SaveTrackedGameJournal()
    }
    catch
    {
        if GameSessionJournalEnabled
        {
            GameSessionJournalDirty := true
            SetTimer(RefreshRestoredGameSessions, 1000)
            return
        }
        ; Preserve unreadable/invalid bytes: no ownership transition, adoption
        ; or replacing the existing file until a successful protected read.
        if !waiting
            LogLauncherEvent("GAME | Session journal unavailable; existing session identities preserved; retrying.")
        waiting := true
        ScheduleGameJournalRestore()
    }
    finally Critical(previous)
}

StopTrackedGameJournal()
{
    global GameSessionJournalEnabled, GameSessionJournalLease
    previous := Critical("On")
    try
    {
        ; Preserve consent and Ready identities before normal shutdown disables
        ; the in-memory recovery engine. A full reset must not recreate files.
        SaveTrackedGameJournal()
        GameSessionJournalEnabled := false
        SetTimer(RestoreTrackedGameJournal, 0)
        SetTimer(RefreshRestoredGameSessions, 0)
        if GameSessionJournalLease
            DllCall("CloseHandle", "Ptr", GameSessionJournalLease)
        GameSessionJournalLease := 0
    }
    finally Critical(previous)
}


RecoveryProfileForRecord(record)
{
    return record.AllowRecovery ? FindCrashRecoveryProfile(record.Profile) : 0
}

; Console closure is distinct from a Windows crash. Only explicit live
; observer intent can authorize retrying this interruption status.
IsTES3MPConsoleCloseExit(exitCode)
{
    return exitCode = 0xC000013A
}

; Ordinary window/console closure is recoverable only for an exact linked
; session with an opt-in live active observer and an allowed saved profile.
GameObserverExitEligible(record, exitCode)
{
    return (exitCode = 0 || IsTES3MPConsoleCloseExit(exitCode)) && record.State = "Ready" && record.RecoveryCause = ""
        && !record.RestoredPending && IsObject(record.Link) && record.Link.Record == record
        && record.Link.State = "Ready" && IsObject(RecoveryProfileForRecord(record))
        && MacroActiveRunAuthorized(record.Link)
}

; Explicit saved-character Play binds the observer before Ready. Preserve
; permanent startup failure handling; an explicit console interruption may
; occur before the SDL window, while an ordinary zero exit still requires it.
GameObserverLoginExitEligible(record, exitCode, phase)
{
    return IsObject(record) && record.State = "LoggingIn" && record.RecoveryCause = ""
        && !record.RestoredPending && IsObject(record.Link) && record.Link.Record == record
        && record.Link.State = "LoggingIn" && IsObject(RecoveryProfileForRecord(record))
        && (phase = "window" || phase = "username" || phase = "password" || phase = "loading")
        && (IsTES3MPCrashExit(exitCode) || IsTES3MPConsoleCloseExit(exitCode) || (exitCode = 0 && phase != "window"))
        && MacroActiveRunAuthorized(record.Link)
}

; Keep the existing exit/mismatch watchdog in charge when a window vanishes
; between probes. Never infer a crash solely from an absent SDL window.
GameLoginProcessExited(session)
{
    return session.ProcessHandle
        && DllCall("WaitForSingleObject", "Ptr", session.ProcessHandle, "UInt", 0, "UInt") = 0
}

GameObserverRecoveryAllowed(record)
{
    if record.HasOwnProp("NativeTrainerRecovery") && record.NativeTrainerRecovery && !CTLauncherRecoveryAuthorized(record)
        return false
    return !IsObject(record.RecoveryObserver)
        || (record.Link == record.RecoveryObserver && record.Link.Record == record
            && MacroActiveRunAuthorized(record.Link))
}


GameRecoveryStatusAllowsLaunch(status, seen, now)
{
    return status = 1 && seen > 0 && now >= seen && now - seen <= 45000
}

GameRecoveryServerOnline()
{
    global LauncherServerStatus, LauncherServerStatusSeen, EmbeddedChatPid
    return EmbeddedChatPid && ProcessExist(EmbeddedChatPid)
        && GameRecoveryStatusAllowsLaunch(LauncherServerStatus, LauncherServerStatusSeen, A_TickCount)
}

GameRecoveryBackoff(attempts)
{
    return Min(60000, 5000 * (2 ** Min(4, Max(0, attempts - 1))))
}

; Opt-in extension maintenance requests are not crash evidence. Only the
; exact associated Ready game may be asked to close gracefully, and only
; when a currently approved saved profile can be relaunched. The ordinary
; recovery queue retains ownership of login and fresh Online checks.
RequestTrackedGameMaintenanceRestart(link, birth)
{
    global Client, TES3NPCrashRecovery
    global ExpansionMismatchDialog, ExpansionInstallPromptGui, ExpansionAutoFailurePromptGui, ExpansionPackPreflight
    previous := Critical("On")
    try
    {
        record := link.Record
        if Client.Enabled || !CanUseNPLauncher(false) || IsObject(ExpansionMismatchDialog)
            || IsObject(ExpansionInstallPromptGui) || IsObject(ExpansionAutoFailurePromptGui)
            || IsObject(ExpansionPackPreflight) || !GameRecoveryServerOnline()
            || !IsObject(record) || record.Link != link || link.State != "Ready"
            || record.State != "Ready" || record.RecoveryCause != "" || !record.Handle
            || record.Birth != birth || !TES3NPCrashRecovery.Has(record.Handle)
            || TES3NPCrashRecovery[record.Handle] != record || !IsObject(RecoveryProfileForRecord(record))
            || DllCall("WaitForSingleObject", "Ptr", record.Handle, "UInt", 0, "UInt") != 258
            || ProcessCreationStamp(record.Handle) != birth
            || DllCall("GetProcessId", "Ptr", record.Handle, "UInt") != record.PID
            || !record.HWND || FindGameWindow(record.PID) != record.HWND
            || DllCall("IsHungAppWindow", "Ptr", record.HWND)
            || (MacroActiveRunOptedIn(link) && !MacroActiveRunAuthorized(link))
            return false
        ; WM_CLOSE is a graceful request, not TerminateProcess. A rejected
        ; or unanswered close expires; a later ordinary exit stays ordinary.
        if !DllCall("PostMessageW", "Ptr", record.HWND, "UInt", 0x0010, "Ptr", 0, "Ptr", 0, "Int")
            return false
        record.RecoveryCause := "Maintenance"
        record.RecoveryObserver := MacroActiveRunOptedIn(link) ? link : 0
        record.MaintenanceCloseUntil := A_TickCount + 15000
        SetTrackedGameState(record, "Recovering")
        LogLauncherEvent("GAME | RECOVERY | Graceful maintenance restart requested for associated game.")
        return true
    }
    finally Critical(previous)
}

; Permanent-login evidence takes precedence over broad connection wording.
GameRecoveryErrorKind(details)
{
    if RegExMatch(details, "i)(password|credentials|authentication|banned|kicked|plugins?|load order|version mismatch|missing (master|file|dll))")
        return "Permanent"
    if RegExMatch(details, "i)(connection (error|failed|lost|closed)|disconnected|failed to connect|unable to connect|server unavailable)")
        return "Connection"
    if RegExMatch(details, "i)(has stopped working|unhandled exception|application crash)")
        return "Crash"
    return ""
}

; Only a dialog belonging to this exact game is evidence.
FindTrackedGameError(record)
{
    if !record.Handle || !record.PID
        || DllCall("WaitForSingleObject", "Ptr", record.Handle, "UInt", 0, "UInt") != 258
        return ""
    for hwnd in WinGetList()
    {
        if hwnd = record.HWND
            continue
        try
        {
            if !DllCall("IsWindowVisible", "Ptr", hwnd) || WinGetClass("ahk_id " hwnd) != "#32770"
                continue
            pid := WinGetPID("ahk_id " hwnd)
            owner := DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr")
            if pid != record.PID && (!record.HWND || owner != record.HWND)
                continue
            if owner = record.HWND && owner && WinGetPID("ahk_id " owner) != record.PID
                continue
            kind := GameRecoveryErrorKind(WinGetTitle("ahk_id " hwnd) . " " . WinGetText("ahk_id " hwnd))
            if kind != ""
                return kind
        }
        catch
            continue
    }
    return ""
}

QueueTrackedGameRecovery(record, increment := true)
{
    global TES3NPRecoveryQueue, AppConfig
    record.Handle := 0, record.PID := 0, record.HWND := 0, record.Birth := 0
    record.MaintenanceCloseUntil := 0
    if !GameObserverRecoveryAllowed(record) || !IsObject(RecoveryProfileForRecord(record))
    {
        SetTrackedGameState(record, "Ended")
        return false
    }
    if record.ReadyAt && A_TickCount - record.ReadyAt >= 60000
        record.Attempts := 0
    record.ReadyAt := 0
    if increment
        record.Attempts += 1
    record.Due := A_TickCount + GameRecoveryBackoff(record.Attempts)
    record.PreflightUntil := 0
    record.RecoveryNoticeHandedOff := false
    TES3NPRecoveryQueue[record] := record
    SetTrackedGameState(record, "Recovering")
    SetTimer(ClientTick, AppConfig.WatchdogMs)
    LogLauncherEvent("GAME | RECOVERY | Character recovery queued; waiting for fresh Online status and retry delay.")
    SetTimer(RefreshGameRecoveryNotice, 250)
    return true
}

CancelQueuedGameRecovery(record)
{
    global TES3NPRecoveryQueue
    if TES3NPRecoveryQueue.Has(record)
        TES3NPRecoveryQueue.Delete(record)
    SetTrackedGameState(record, "Ended")
}

; The recovery notice observes the existing queue; it never launches a game.
; The existing Expansion Pack check or login progress owns the UI once boot begins.
GameRecoveryNoticeTarget()
{
    global Client, TES3NPRecoveryQueue
    if Client.Enabled
        return 0
    for _, record in TES3NPRecoveryQueue
        return record.HasOwnProp("RecoveryNoticeHandedOff") && record.RecoveryNoticeHandedOff ? 0 : record
    return 0
}

GameRecoveryNoticeStatus()
{
    return "Waiting for game client..."
}

RefreshGameRecoveryNotice(*)
{
    global Client, TES3NPRecoveryQueue, LauncherGui
    global ExpansionMismatchDialog, ExpansionInstallPromptGui, ExpansionAutoFailurePromptGui, ExpansionPackPreflight
    static failedRecord := 0
    previous := Critical("On")
    record := 0
    try
    {
        record := GameRecoveryNoticeTarget()
        if !IsObject(record)
        {
            DisposeGameRecoveryNotice()
            if !TES3NPRecoveryQueue.Count
                SetTimer(RefreshGameRecoveryNotice, 0)
            failedRecord := 0
            return
        }
        ; An Expansion Pack prompt has its own progress/cancel controls.
        ; Do not stack another owned window above it or steal game focus.
        if !IsObject(LauncherGui) || !DllCall("IsWindowVisible", "Ptr", LauncherGui.Hwnd)
            || DllCall("IsIconic", "Ptr", LauncherGui.Hwnd) || !DllCall("IsWindowEnabled", "Ptr", LauncherGui.Hwnd)
            || IsObject(ExpansionMismatchDialog) || IsObject(ExpansionInstallPromptGui)
            || IsObject(ExpansionAutoFailurePromptGui) || IsObject(ExpansionPackPreflight)
        {
            DisposeGameRecoveryNotice()
            return
        }
        if failedRecord == record
            return
        UpdateGameRecoveryNotice(record, GameRecoveryNoticeStatus())
    }
    catch Error as err
    {
        ; A presentation failure must never affect recovery eligibility.
        DisposeGameRecoveryNotice()
        if failedRecord != record
            LogLauncherEvent("GAME | RECOVERY | Native recovery notice unavailable (" Type(err) ").")
        failedRecord := record
    }
    finally Critical(previous)
}

CancelGameRecoveryNotice(record, *)
{
    global TES3NPRecoveryQueue
    previous := Critical("On")
    try
    {
        ; A stale click must not cancel another character or a session
        ; already handed to preflight/login. Do not change saved Crash Assist.
        if !IsObject(record) || record != GameRecoveryNoticeTarget() || !TES3NPRecoveryQueue.Has(record)
            return
        CancelQueuedGameRecovery(record)
        LogLauncherEvent("GAME | RECOVERY | Session recovery canceled before relaunch.")
    }
    finally
    {
        Critical(previous)
        RefreshGameRecoveryNotice()
    }
}


CheckTES3MPCrashRecovery()
{
    global Client, TES3NPCrashRecovery, TES3NPRecoveryQueue, GameRecoveryGeneration
    global ExpansionMismatchDialog, ExpansionInstallPromptGui, ExpansionAutoFailurePromptGui, ExpansionPackPreflight
    static checking := false
    if checking || Client.Enabled || !CanUseNPLauncher(false) || IsObject(ExpansionMismatchDialog)
        || IsObject(ExpansionInstallPromptGui) || IsObject(ExpansionAutoFailurePromptGui)
        || IsObject(ExpansionPackPreflight)
        return
    checking := true
    try
    {
        for handle, record in TES3NPCrashRecovery
        {
            state := GameProcessWaitState(handle)
            if state = "unknown"
                continue
            if state = "running"
            {
                if record.RecoveryCause = "Maintenance"
                {
                    if A_TickCount >= record.MaintenanceCloseUntil
                    {
                        ; No forced shutdown or repeated close within this
                        ; transaction. Resume the existing lifetime.
                        record.RecoveryCause := ""
                        record.RecoveryObserver := 0
                        record.MaintenanceCloseUntil := 0
                        if record.HasOwnProp("NativeTrainerRecovery")
                            record.DeleteProp("NativeTrainerRecovery")
                        SetTrackedGameState(record, "Ready")
                        LogLauncherEvent("GAME | RECOVERY | Maintenance close timed out; game left running.")
                    }
                    continue
                }
                if record.RestoredPending || record.RecoveryCause != "" || record.State != "Ready" || A_TickCount < record.NextProbe
                    continue
                record.NextProbe := A_TickCount + 10000
                if !IsObject(record.Link) && !IsObject(RecoveryProfileForRecord(record))
                    continue
                kind := FindTrackedGameError(record)
                if kind = ""
                    continue
                if kind = "Permanent"
                {
                    SetTrackedGameState(record, "Failed")
                    continue
                }
                if !IsObject(RecoveryProfileForRecord(record))
                {
                    SetTrackedGameState(record, "Ended")
                    continue
                }
                if DllCall("TerminateProcess", "Ptr", handle, "UInt", 1)
                {
                    record.RecoveryCause := kind
                    SetTrackedGameState(record, "Recovering")
                    LogLauncherEvent("GAME | RECOVERY | Game-owned error dialog; waiting for process exit.")
                }
                else
                    SetTrackedGameState(record, "Failed")
                continue
            }
            exitCode := ReadTES3MPExitCode(handle)
            LogLauncherEvent("GAME | EXIT | Tracked process ended | Phase: " record.State " | Exit code: "
                (exitCode = -1 ? "unavailable" : Format("0x{:08X}", exitCode)))
            TES3NPCrashRecovery.Delete(handle)
            if GameObserverExitEligible(record, exitCode)
            {
                record.RecoveryCause := "ObserverExit"
                record.RecoveryObserver := record.Link
                LogLauncherEvent("GAME | RECOVERY | Active session observer requested recovery after game closure.")
            }
            if !record.RestoredPending && (record.RecoveryCause != "" || IsTES3MPCrashExit(exitCode)) && record.AllowRecovery
                QueueTrackedGameRecovery(record)
            else
                SetTrackedGameState(record, "Ended")
            CountTES3NPGameClients()
            break
        }
        expired := []
        for _, record in TES3NPRecoveryQueue
            if !GameObserverRecoveryAllowed(record) || !IsObject(RecoveryProfileForRecord(record))
                expired.Push(record)
        for record in expired
            CancelQueuedGameRecovery(record)
        if Client.Enabled || !GameRecoveryServerOnline() || CountTES3NPGameClients() >= 4
            return
        for _, record in TES3NPRecoveryQueue
        {
            profile := RecoveryProfileForRecord(record)
            if !IsObject(profile)
            {
                CancelQueuedGameRecovery(record)
                break
            }
            if record.PreflightUntil
            {
                if A_TickCount >= record.PreflightUntil
                    CancelQueuedGameRecovery(record)
                continue
            }
            if A_TickCount < record.Due
                continue
            generation := GameRecoveryGeneration
            approval := NewGameLaunchApproval(profile)
            record.Due := A_TickCount + 5000
            executable := GetSharedExecutable(&cacheExpectation)
            if !ValidateLaunch(profile, executable)
                CancelQueuedGameRecovery(record)
            else if generation = GameRecoveryGeneration && TES3NPRecoveryQueue.Has(record)
                StartProfileSession(profile, executable, false, false, generation, record, 0, cacheExpectation, approval)
            break
        }
    }
    finally
    {
        checking := false
        if !Client.Enabled && !TES3NPCrashRecovery.Count && !TES3NPRecoveryQueue.Count
            SetTimer(ClientTick, 0)
    }
}

; Caller holds Critical and has confirmed the current controller.
CheckGameLaunchDispatchApproval(session)
{
    decision := GameLaunchDispatchApproval(session)
    if decision = "allow"
        return true
    if decision = "park"
        QueueTrackedGameRecovery(session.SessionRecord, false)
    StopClient()
    return false
}

ClientTick()
{
    global Client, DataFile, TES3NPCrashRecovery
    session := Client
    if !session.Enabled
    {
        CheckTES3MPCrashRecovery()
        return
    }
    try
    {
        if session.Phase = "launch"
        {
            ; Claim this launch attempt before preparation. A reentrant
            ; watchdog must not dispatch another TES3MP process.
            previous := Critical("On")
            try
            {
                if Client != session || !session.Enabled || session.LaunchIssued
                    return
                session.LaunchIssued := true
            }
            finally Critical(previous)
            LogLauncherEvent("GAME | SOURCE | Preparing tracked TES3MP launch | Character: " (IsObject(Client.Profile) ? Client.Profile.Name : "New Adventure") " | Phase: " Client.Phase ".")
            if !ValidateSelectedClientRuntime(Client.Executable)
                throw Error("Selected TES3MP runtime is incomplete.")
            ; Recheck the game files immediately before starting the process.
            if !EnsureMorrowindForGameLaunch()
            {
                if Client = session
                    StopClient()
                return
            }
            if Client != session || !Client.Enabled
                return
            SplitPath(Client.Executable, , &workingDirectory)
            Client.LogWatch := CaptureTES3MPLogBaseline()
            previous := Critical("On")
            try
            {
                if Client != session || !session.Enabled
                    return
                if !CheckGameLaunchDispatchApproval(session)
                    return
            }
            finally Critical(previous)
            if IsObject(Client.Profile)
                Client.AutoMaximize := PrepareGameWindowMode()
            if !ValidateManagedClientDispatch(session.Executable, session.CacheExpectation)
                throw Error("Managed client runtime changed before launch.")
            ; Recheck consent after window-mode preparation, immediately before
            ; dispatch. Serialize the check with host Stop/detach actions.
            ; Once a process has been launched, normal login may finish.
            previous := Critical("On")
            try
            {
                if Client != session || !Client.Enabled
                    return
                if !CheckGameLaunchDispatchApproval(session)
                    return
                result := DispatchTrackedGameProcess(session, "--connect=" AppConfig.Server, workingDirectory)
                if result = "stale"
                    return
                if result = "limit"
                {
                    if session.Recovering
                        QueueTrackedGameRecovery(session.SessionRecord, false)
                    StopClient()
                }
                else
                {
                    session.Approval := 0
                    if IsObject(session.SessionRecord)
                    {
                        record := session.SessionRecord
                        record.Handle := session.ProcessHandle, record.PID := session.PID
                        record.Birth := ProcessCreationStamp(session.ProcessHandle)
                    }
                    session.Phase := "window"
                    session.Deadline := A_TickCount + AppConfig.GameWindowWaitMs
                }
            }
            finally Critical(previous)
            if result = "limit"
            {
                LogLauncherEvent("GAME | BLOCKED | Four tracked TES3MP client slots occupied at dispatch.")
                if !session.Recovering
                    MsgBox("TES3NP allows up to four simultaneous TES3MP clients. Close one game client before launching another.", "Game client limit")
                return
            }
            if Client != session || !session.Enabled
                return
            LogLauncherEvent("GAME | TES3MP process started | PID: " session.PID ".")
        }
        ; Read only log output created after this launch. This is part of the
        ; existing client watchdog, not a parallel reconnect or polling timer.
        if Client != session || !session.Enabled
            return
        if session.Phase != "launch" && CheckTES3MPPluginMismatch()
            return
        if Client != session || !session.Enabled
            return
        state := GameProcessWaitState(session.ProcessHandle)
        if state = "unknown" || (state = "running" && !GameSessionProcessIsLive(session))
        {
            ; Keep the slot reserved; never enter credentials or recover a
            ; process whose exact identity/lifetime cannot be confirmed.
            EndClientMonitoring("Game process identity or lifetime unavailable")
            return
        }
        if state = "exited"
        {
            ; A rejected client may exit before its last log writes are flushed.
            ; Keep the existing watchdog alive briefly to capture only NEW
            ; mismatch evidence, then stop normally if nothing appears.
            if !Client.HasOwnProp("MismatchExitGraceUntil")
            {
                Client.MismatchExitGraceUntil := A_TickCount + 2000
                return
            }
            if A_TickCount < Client.MismatchExitGraceUntil
                return
            codeText := "unavailable"
            exitCode := ReadTES3MPExitCode(Client.ProcessHandle)
            if exitCode != -1
            {
                codeText := Format("0x{:08X}", exitCode)
                if exitCode = 0
                    codeText .= " (normal exit)"
                else if exitCode = 0xC0000005
                    codeText .= " (access violation)"
                else if exitCode = 0xC0000409
                    codeText .= " (stack buffer overrun / fail-fast)"
                else if exitCode = 0xC000001D
                    codeText .= " (illegal instruction)"
            }
            LogLauncherEvent("GAME | EXIT | Process ended | Phase: " Client.Phase " | Exit code: " codeText " | Mode: " IniRead(DataFile, "Launch", "ClientMode", "Bundled"))
            record := Client.SessionRecord
            if Client.ProcessHandle && GameObserverLoginExitEligible(record, exitCode, Client.Phase)
            {
                record.RecoveryCause := "ObserverLoginExit"
                record.RecoveryObserver := record.Link
                LogLauncherEvent("GAME | RECOVERY | Active session observer requested recovery during login.")
            }
            retryCrash := IsObject(record) && Client.ProcessHandle
                && (record.RecoveryCause != "" || IsTES3MPCrashExit(exitCode))
                && QueueTrackedGameRecovery(record)
            if !retryCrash
                LogLauncherEvent("GAME | Game process closed; login recovery stopped.")
            failedToStart := Client.Phase = "window" && !retryCrash
            StopClient()
            if failedToStart
            {
                message := "TES3MP closed before a game window opened. Exit code: " codeText "."
                if exitCode = 0xC0000135 || exitCode = 0xC0000139 || exitCode = 0xC000007B
                    message .= Chr(10) Chr(10) "For a custom EXE, choose the folder with matching DLLs in TES3MP Setup."
                else if exitCode = 0
                    message .= "`n`nCheck that Morrowind GOTY (or Morrowind with Tribunal and Bloodmoon) is installed "
                        . "and that the active OpenMW configuration points to its Data Files folder and loads all three master files."
                MsgBox(message, "TES3MP Startup Failed", "Icon!")
            }
            return
        }
        if IsObject(Client.SessionRecord)
        {
            record := Client.SessionRecord
            if record.RecoveryCause != ""
                return
            if A_TickCount >= record.NextProbe
            {
                record.NextProbe := A_TickCount + 1000
                kind := FindTrackedGameError(record)
                if kind != ""
                {
                    if kind = "Permanent"
                    {
                        EndClientMonitoring("Game-owned permanent login error; automatic recovery stopped")
                        return
                    }
                    previous := Critical("On")
                    try
                    {
                        if Client != session || !session.Enabled
                            return
                        if IsObject(RecoveryProfileForRecord(record)) && GameSessionProcessIsLive(session)
                            && DllCall("TerminateProcess", "Ptr", session.ProcessHandle, "UInt", 1)
                        {
                            record.RecoveryCause := kind
                            SetTrackedGameState(record, "Recovering")
                            return
                        }
                        EndClientMonitoring("Game-owned error dialog; automatic recovery unavailable")
                        return
                    }
                    finally Critical(previous)
                }
            }
        }
        if Client != session || !session.Enabled || !GameSessionProcessIsLive(session)
            return
        hwnd := FindGameWindow(session.PID)
        if Client.Phase = "window"
        {
            if hwnd
            {
                MaximizeNewCharacterWindow(Client, hwnd)
                if Client != session || !Client.Enabled
                    return
                Client.HWND := hwnd
                if IsObject(Client.SessionRecord)
                    Client.SessionRecord.HWND := hwnd
                LogLauncherEvent("GAME | TES3MP game window detected.")
                if !IsObject(Client.Profile)
                {
                    Client.Phase := "playing"
                    Client.Deadline := A_TickCount + 15000
                    LogLauncherEvent("GAME | SUCCESS | Game session started for new adventure.")
                }
                else
                {
                    Client.Phase := "username"
                    SetGameLoginProgressStage(1)
                    Client.Deadline := A_TickCount + Client.UsernameDelay * 1000
                    LogLauncherEvent("GAME | Login stage | Waiting for username screen.")
                }
            }
            else if A_TickCount >= Client.Deadline
            {
                if GameLoginProcessExited(session)
                    return
                EndClientMonitoring("Game window did not appear")
                MsgBox("TES3MP did not open a game window in time. Check for a TES3MP error window and close the client if it is still running.",
                    "TES3MP Startup Timed Out", "Icon!")
            }
            return
        }
        if !hwnd || hwnd != Client.HWND
        {
            ; The game can replace its SDL window with a plugin-error window.
            ; Give the existing fresh-log checker time to catch that rejection.
            if !Client.HasOwnProp("MismatchWindowGraceUntil") || !Client.MismatchWindowGraceUntil
                Client.MismatchWindowGraceUntil := A_TickCount + 2000
            if A_TickCount >= Client.MismatchWindowGraceUntil && !GameLoginProcessExited(session)
                EndClientMonitoring("Game window lost")
            return
        }
        Client.MismatchWindowGraceUntil := 0
        if Client.Phase = "playing"
        {
            ; A new-adventure launch needs a short connection-error watch, not
            ; a permanent second login controller or continuous game monitoring.
            if !IsObject(Client.Profile) && A_TickCount >= Client.Deadline
            {
                StopClient()
                return
            }
            if DllCall("IsHungAppWindow", "Ptr", hwnd)
                EndClientMonitoring("Game window is unresponsive")
            return
        }
        if A_TickCount < Client.Deadline
            return
        if Client.Phase = "loading"
        {
            Client.Phase := "playing"
            LogLauncherEvent("GAME | SUCCESS | Login completed | Character: " Client.Profile.Name " | Active clients: " CountTES3NPGameClients() ".")
            ; Completed manual logins no longer hold the one-at-a-time login
            ; watchdog. Keep the game running and allow another launch.
            if Client.ProcessHandle && IsObject(Client.SessionRecord)
            {
                record := Client.SessionRecord
                record.ReadyAt := A_TickCount
                record.NextProbe := A_TickCount
                record.Executable := TrackedGameProcessImage(Client.ProcessHandle)
                record.RecoveryObserver := 0
                record.RestoredPending := false
                TES3NPCrashRecovery[Client.ProcessHandle] := record
                ; This is the existing configured LoadDelay, not a server
                ; assertion that authentication succeeded.
                SetTrackedGameState(record, "Ready")
            }
            manualTrainerRecord := !Client.Recovering ? Client.SessionRecord : 0
            Client.KeepLoginProgress := true
            StopClient()
            if IsObject(manualTrainerRecord)
                CTLauncherCompleteWaiting(manualTrainerRecord)
            return
        }
        if Client != session || !Client.Enabled
            return
        WinActivate("ahk_id " hwnd)
        focused := WinWaitActive("ahk_id " hwnd, , 2)
        if Client != session || !Client.Enabled
            return
        if !focused
            throw Error("Could not focus game window")
        ; The tray stop action can run while WinWaitActive is waiting.
        previousCritical := A_IsCritical
        Critical("On")
        try
        {
            if Client != session || !Client.Enabled || Client.HWND != hwnd
                || !GameSessionProcessIsLive(session)
                return
            if !WinActive("ahk_id " hwnd)
                return
            if Client.Phase = "username"
            {
                SetGameLoginProgressStage(2)
                LogLauncherEvent("GAME | Login stage | Entering username.")
                if !GameSessionProcessIsLive(session) || !WinActive("ahk_id " hwnd) || WinGetPID("ahk_id " hwnd) != session.PID
                    return
                SendText(Client.Profile.Name)
                Send("{Enter}")
                SetGameLoginProgressStage(3)
                Client.Phase := "password"
                Client.Deadline := A_TickCount + Client.PasswordDelay * 1000
            }
            else if Client.Phase = "password"
            {
                SetGameLoginProgressStage(4)
                LogLauncherEvent("GAME | Login stage | Entering password.")
                if !GameSessionProcessIsLive(session) || !WinActive("ahk_id " hwnd) || WinGetPID("ahk_id " hwnd) != session.PID
                    return
                SendText(Client.Profile.Password)
                Send("{Enter}")
                ; Finish only the visual. The saved LoadDelay and recovery continue.
                CompleteGameLoginProgress(Client.Profile.Name, Client.PID, Client.HWND)
                Client.Phase := "loading"
                Client.Deadline := A_TickCount + Client.LoadDelay * 1000
            }
        }
        finally Critical(previousCritical)
    }
    catch Error as err
    {
        previous := Critical("On")
        try
        {
            if Client != session || !session.Enabled
                return
            ; A real process exit during focus or login input belongs to the
            ; normal exit watchdog, including its fresh mismatch grace period.
            if GameLoginProcessExited(session)
                return
            ; Only terminate the exact retained process on a launch/login
            ; exception. A failed termination does not release its slot.
            if GameSessionProcessIsLive(session)
                DllCall("TerminateProcess", "Ptr", session.ProcessHandle, "UInt", 0)
            LogLauncherEvent("GAME | ERROR | Client launch/login exception type: " Type(err) ".")
            failedToStart := session.Phase = "launch" || session.Phase = "window"
            EndClientMonitoring("Client launch or login failed")
        }
        finally Critical(previous)
        if failedToStart
            MsgBox("TES3MP could not start. Check the selected executable and its dependencies in TES3MP Setup.",
                "TES3MP Startup Failed", "Icon!")
    }
}

StartNewAdventure(*)
{
    if !CanUseNPLauncher()
        return
    global Client
    if Client.Enabled
    {
        LogLauncherEvent("GAME | BLOCKED | New Adventure requested while another monitored session is active.")
        MsgBox("A game session is already being monitored. Use the tray menu to stop recovery before starting another.", "tes3np")
        return
    }
    if !CanStartAnotherTES3NPGame()
        return
    approval := NewGameLaunchApproval(0, true)
    if !EnsureMorrowindForGameLaunch()
        return
    executable := GetSharedExecutable(&cacheExpectation)
    if !ValidateSelectedClientRuntime(executable)
        return
    ; Use the same tracked launch watchdog so a new-adventure connection
    ; receives exactly the same fresh-log mismatch handling as saved profiles.
    LogLauncherEvent("GAME | New Adventure launch requested.")
    StartProfileSession(0, executable, false, false, -1, 0, 0, cacheExpectation, approval)
}


; OpenMW 0.47 reads these two user Video settings before creating its SDL
; window. Keep resolution, screen, other settings and normal resizing intact.
GameAutoMaximizeEnabled()
{
    global DataFile
    return IniRead(DataFile, "Launch", "AutoMaximizeGame", "1") = "1"
}

GameVideoSettingsBusy()
{
    return ProcessExist("tes3mp.exe") || ProcessExist("openmw.exe")
        || ProcessExist("openmw-launcher.exe")
}

ReadGameVideoSettings(path)
{
    if DirExist(path)
        throw Error("Video settings path is a directory.")
    if !FileExist(path)
        return {Exists: false, Text: ""}
    raw := FileRead(path, "RAW")
    if !raw.Size
        return {Exists: true, Text: ""}
    ; Do not transcode or truncate an unrecognized settings file.
    value := StrGet(raw.Ptr, raw.Size, "UTF-8")
    encoded := Buffer(StrPut(value, "UTF-8"))
    StrPut(value, encoded, "UTF-8")
    if encoded.Size != raw.Size + 1
        || DllCall("msvcrt\memcmp", "Ptr", raw.Ptr, "Ptr", encoded.Ptr, "UPtr", raw.Size, "CDecl Int") != 0
        || SubStr(value, 1, 1) = Chr(0xFEFF)
        throw Error("Video settings are not plain UTF-8.")
    return {Exists: true, Text: value}
}

PlanGameVideoSettings(contents, targets)
{
    values := Map("fullscreen", "missing", "window border", "missing")
    positions := Map(), lines := StrSplit(contents, Chr(10)), videoHeader := 0, video := false
    cr := InStr(contents, Chr(13) Chr(10)) ? Chr(13) : ""
    for index, line in lines
    {
        clean := Trim(line, " " Chr(9) Chr(13))
        if clean = "" || SubStr(clean, 1, 1) = "#"
            continue
        if SubStr(clean, 1, 1) = "["
        {
            if !RegExMatch(clean, "^\[([^\]]+)\](.*)$", &section)
                throw Error("Unsupported settings category.")
            video := Trim(section[1]) == "Video"
            if video
            {
                if Trim(section[2]) != ""
                    throw Error("Unsupported inline Video setting.")
                videoHeader := index
            }
            continue
        }
        if !video || !RegExMatch(clean, "^(fullscreen|window border)[ \t]*=(.*)$", &setting)
            continue
        key := setting[1], value := Trim(setting[2], " " Chr(9))
        if positions.Has(key) || !(value == "true" || value == "false")
            throw Error("Ambiguous Video setting.")
        positions[key] := index, values[key] := value
    }
    missing := []
    for key in ["fullscreen", "window border"]
    {
        if !targets.Has(key)
            continue
        desired := targets[key]
        if values[key] == desired
            continue
        if positions.Has(key)
        {
            index := positions[key]
            ending := SubStr(lines[index], -1) = Chr(13) ? Chr(13) : ""
            lines[index] := desired = "missing" ? ending : key " = " desired ending
        }
        else if desired != "missing"
            missing.Push(key " = " desired cr)
    }
    if missing.Length
    {
        if !videoHeader
        {
            if lines.Length && lines[lines.Length] = ""
                lines.Pop()
            if lines.Length && SubStr(lines[lines.Length], -1) != Chr(13) && cr != ""
                lines[lines.Length] .= cr
            lines.Push("[Video]" cr)
            videoHeader := lines.Length
        }
        ; A final header without a newline needs a separator too.
        if cr != "" && SubStr(lines[videoHeader], -1) != Chr(13)
            lines[videoHeader] .= cr
        for offset, line in missing
            lines.InsertAt(videoHeader + offset, line)
        if videoHeader + missing.Length = lines.Length
            lines.Push("")
    }
    result := ""
    for index, line in lines
        result .= (index = 1 ? "" : Chr(10)) line
    return {Values: values, Text: result}
}

WriteGameVideoSettings(path, original, contents)
{
    SplitPath(path, , &folder)
    temp := path "." NewLauncherFileId() ".tmp"
    try
    {
        DirCreate(folder)
        FileAppend(contents, temp, "UTF-8-RAW")
        staged := ReadGameVideoSettings(temp)
        if !(staged.Text == contents)
            throw Error("Video settings staging verification failed.")
        current := ReadGameVideoSettings(path)
        if GameVideoSettingsBusy() || current.Exists != original.Exists || !(current.Text == original.Text)
            throw Error("Shared Video settings changed or are in use.")
        ; Publish the complete file beside the original. Never overwrite an
        ; unexpectedly created first-run file or edit a running game's settings.
        if !DllCall("MoveFileExW", "WStr", temp, "WStr", path,
            "UInt", original.Exists ? 0x9 : 0x8, "Int")
            throw Error("Video settings publication failed.")
    }
    finally
    {
        if FileExist(temp)
            try FileDelete(temp)
    }
}

PrepareGameWindowMode()
{
    global DataFile
    try
    {
        enabled := GameAutoMaximizeEnabled()
        savedMode := IniRead(DataFile, "Launch", "PreviousGameVideoMode", "")
        if !enabled && savedMode = ""
            return false
        ; The engine uses the Windows Documents user config directory, not the
        ; independently selectable Expansion Pack configuration path.
        path := A_MyDocuments "\My Games\OpenMW\settings.cfg"
        original := ReadGameVideoSettings(path)
        plan := PlanGameVideoSettings(original.Text, Map())
        wanted := Map("fullscreen", "false", "window border", "true")
        journal := StrSplit(savedMode = "" ? "keep|keep" : savedMode, "|")
        if journal.Length != 2
            throw Error("Invalid Video settings restoration record.")
        previous := Map("fullscreen", journal[1], "window border", journal[2])
        for key, value in previous
            if !RegExMatch(value, "^(keep|missing|true|false)$")
                throw Error("Invalid Video settings restoration value.")
        targets := Map()
        for key, desired in wanted
        {
            actual := plan.Values[key]
            if enabled && actual != desired
            {
                previous[key] := actual
                targets[key] := desired
            }
            else if !enabled && previous[key] != "keep" && actual = desired
                targets[key] := previous[key]
        }
        if targets.Count
        {
            if GameVideoSettingsBusy()
            {
                LogLauncherEvent("GAME | Window mode unchanged: shared Video settings are in use.")
                return false
            }
            ; Record the previous values before publishing changes, so an
            ; interrupted launch can still be undone on a later opt-out.
            if enabled
                WriteLauncherSetting(previous["fullscreen"] "|" previous["window border"], "Launch", "PreviousGameVideoMode")
            updated := PlanGameVideoSettings(original.Text, targets)
            WriteGameVideoSettings(path, original, updated.Text)
        }
        if !enabled && savedMode != "" && !GameVideoSettingsBusy()
            DeleteLauncherSetting("Launch", "PreviousGameVideoMode")
        return enabled
    }
    catch
    {
        ; A configuration problem must not block login or change a live game.
        LogLauncherEvent("GAME | Automatic window mode could not be prepared; using existing game settings.")
        return false
    }
}

MaximizeNewCharacterWindow(session, hwnd)
{
    if !session.AutoMaximize || !IsObject(session.Profile) || !hwnd || !session.ProcessHandle
        return
    try
    {
        pid := 0
        DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", &pid)
        if pid != session.PID || DllCall("GetProcessId", "Ptr", session.ProcessHandle, "UInt") != pid
            || DllCall("WaitForSingleObject", "Ptr", session.ProcessHandle, "UInt", 0, "UInt") != 258
            || DllCall("IsHungAppWindow", "Ptr", hwnd)
            return
        style := DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -16, "UInt")
        ; Only maximize a real bordered, resizable window. Never convert an
        ; exclusive or borderless game by changing its native window styles.
        if (style & 0x00C40000) != 0x00C40000
        {
            LogLauncherEvent("GAME | Auto-maximize skipped: game window is not bordered and resizable.")
            return
        }
        if !DllCall("IsZoomed", "Ptr", hwnd)
            if !DllCall("ShowWindowAsync", "Ptr", hwnd, "Int", 3, "Int") ; SW_MAXIMIZE
                LogLauncherEvent("GAME | Automatic game window maximization was unavailable.")
    }
    catch
        LogLauncherEvent("GAME | Automatic game window maximization was unavailable.")
}
