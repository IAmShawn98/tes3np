; Native Trainer book ownership and launcher-only recovery coordination.
; No extension package entry, source path, process-name discovery, or
; profile credentials cross the worker boundary.
global NativeTrainerOwner := 0
global NativeTrainerBook := 0
global NativeTrainerRecovery := 0
global NativeTrainerOutcomeSeen := 0
global NativeTrainerOverlay := {Overlay: 0}

CTLauncherOwner()
{
    global NativeTrainerOwner
    if !IsObject(NativeTrainerOwner)
        NativeTrainerOwner := CTHostControllerNew(CTLauncherSelectRecord, CTLauncherBindingLabels, CTLauncherChanged)
    return NativeTrainerOwner
}

CTLauncherSelectRecord()
{
    global TES3NPCrashRecovery, Profiles, SelectedProfile
    ready := [], selected := []
    for _, record in TES3NPCrashRecovery
        if CTHostTrackedReady(record) && !(IsObject(record.Link) && MacroActiveRunOptedIn(record.Link))
        {
            ready.Push(record)
            if SelectedProfile > 0 && SelectedProfile <= Profiles.Length
                && record.CharacterKey == Profiles[SelectedProfile].Name
                selected.Push(record)
        }
    if selected.Length = 1
        return selected[1]
    if SelectedProfile > 0 && SelectedProfile <= Profiles.Length
        throw Error("The selected character does not have one unambiguous ready game session.")
    if ready.Length = 1
        return ready[1]
    throw Error(ready.Length ? "Select the character with the ready game session in Manage Characters."
        : "Launch a saved character and wait for login to finish before running a Trainer.")
}

CTLauncherBindingLabels()
{
    folder := ""
    try
    {
        record := CTLauncherSelectRecord()
        SplitPath(TrackedGameProcessImage(record.Handle), , &folder)
    }
    labels := Map()
    try
    {
        bindings := CTWorkerReadSavedBindings(folder)
        for role, key in bindings
            labels[role] := key = "" ? "Unverified" : AFBindingLabel(key)
    }
    return labels
}

CTLauncherState()
{
    global NativeTrainerRecovery
    if IsObject(NativeTrainerRecovery)
        return {Idle: false, ActiveId: NativeTrainerRecovery.Library.Profiles[1].Id, Phase: "recovering"}
    return CTHostControllerState(CTLauncherOwner())
}

CTLauncherStart(record, toggle, restart)
{
    if !CTLauncherState().Idle
        throw Error("Stop the active Trainer first.")
    CTHostControllerStart(CTLauncherOwner(), record, toggle, restart)
    SetTimer(CTLauncherOverlayTick, 250)
}

CTLauncherStop(id)
{
    global NativeTrainerRecovery
    if IsObject(NativeTrainerRecovery)
    {
        if NativeTrainerRecovery.Library.Profiles[1].Id != id
            return false
        NativeTrainerRecovery := 0
        SetTimer(CTLauncherRecoveryTick, 0)
        SetTimer(CTLauncherOverlayTick, 0)
        CTLauncherDestroyOverlay()
        CTLauncherRefreshBook()
        return true
    }
    return CTHostControllerStop(CTLauncherOwner(), id)
}

CTLauncherBuildBook(page)
{
    global NativeTrainerBook
    worker := {State: CTLauncherState, Start: CTLauncherStart, Stop: CTLauncherStop, Labels: CTLauncherBindingLabels}
    NativeTrainerBook := CTCreateBookController(page, worker)
    ; The common character-book alignment uses the right-page heading/copy.
    page.BookExtensionHeading := NativeTrainerBook.Panel.Heading
    page.BookExtensionDescription := NativeTrainerBook.Panel.Description
    return NativeTrainerBook
}

CTLauncherShowBook(page)
{
    global NativeTrainerBook
    CTLauncherReopenOwner()
    if !IsObject(NativeTrainerBook) || NativeTrainerBook.Page != page
        CTLauncherBuildBook(page)
    NativeTrainerBook.Visible := true
    if CTLauncherState().Idle && (!IsObject(NativeTrainerBook.Modal) || NativeTrainerBook.Modal.Closed)
    {
        try
        {
            NativeTrainerBook.Snapshot := CTStorageLoad()
            NativeTrainerBook.Unavailable := false
        }
        catch
            NativeTrainerBook.Unavailable := true
    }
    CTBookControllerRefresh(NativeTrainerBook)
}

CTLauncherHideBook(page)
{
    global NativeTrainerBook
    if IsObject(NativeTrainerBook) && NativeTrainerBook.Page == page
    {
        NativeTrainerBook.Visible := false
        HideNativeTrainerBookPanel(NativeTrainerBook.Panel)
    }
}

CTLauncherDestroyBook(page)
{
    global NativeTrainerBook
    if IsObject(NativeTrainerBook) && NativeTrainerBook.Page == page
    {
        if IsObject(NativeTrainerBook.Modal) && !NativeTrainerBook.Modal.Closed
            CTDialogClose(NativeTrainerBook.Modal)
        NativeTrainerBook := 0
    }
}

CTLauncherRefreshBook()
{
    global NativeTrainerBook
    if IsObject(NativeTrainerBook) && NativeTrainerBook.HasOwnProp("Visible") && NativeTrainerBook.Visible
        try CTBookControllerRefresh(NativeTrainerBook)
}

CTLauncherChanged()
{
    global NativeTrainerOwner, NativeTrainerOutcomeSeen, NativeTrainerRecovery
    owner := NativeTrainerOwner
    if IsObject(owner) && IsObject(owner.LastOutcome) && owner.LastOutcome != NativeTrainerOutcomeSeen
    {
        outcome := owner.LastOutcome, NativeTrainerOutcomeSeen := outcome
        if !owner.Closing && IsObject(outcome.Library) && !outcome.ChatPending
        {
            if outcome.Status.Recovery && outcome.Status.CleanStop
                CTLauncherBeginRecovery(outcome, true)
            else if outcome.LostWhileRunning && outcome.GameExited && outcome.Status.ExitCode = 0
                CTLauncherBeginRecovery(outcome, false)
        }
    }
    if !IsObject(owner.Host) && !IsObject(NativeTrainerRecovery)
    {
        SetTimer(CTLauncherOverlayTick, 0)
        CTLauncherDestroyOverlay()
    }
    CTLauncherRefreshBook()
}

CTLauncherBeginRecovery(outcome, maintenance)
{
    global NativeTrainerRecovery, LauncherDataResetting
    record := outcome.Record, fields := StrSplit(outcome.Identity, "|"), birth := Integer(fields[7])
    if LauncherDataResetting || !record.AllowRecovery || !IsObject(RecoveryProfileForRecord(record))
        return
    if !maintenance && (record.State = "Ended" || record.State = "Failed")
        return
    ticket := {Record: record, Birth: birth, Library: outcome.Library, Maintenance: maintenance,
        Deadline: CTWorkerTick() + 900000}
    NativeTrainerRecovery := ticket
    if maintenance && !CTLauncherRequestMaintenance(ticket)
    {
        NativeTrainerRecovery := 0
        return
    }
    SetTimer(CTLauncherRecoveryTick, 250)
}

CTLauncherRecoveryAuthorized(record)
{
    global NativeTrainerRecovery, LauncherDataResetting
    return !LauncherDataResetting && IsObject(NativeTrainerRecovery)
        && NativeTrainerRecovery.Record == record && CTWorkerTick() <= NativeTrainerRecovery.Deadline
}

CTLauncherRequestMaintenance(ticket)
{
    global Client, TES3NPCrashRecovery, ExpansionMismatchDialog, ExpansionInstallPromptGui
    global ExpansionAutoFailurePromptGui, ExpansionPackPreflight
    old := Critical("On")
    try
    {
        record := ticket.Record
        if !CTLauncherRecoveryAuthorized(record) || !CTHostTrackedReady(record)
            || !CanUseNPLauncher(false) || !GameRecoveryServerOnline()
            || IsObject(ExpansionMismatchDialog) || IsObject(ExpansionInstallPromptGui)
            || IsObject(ExpansionAutoFailurePromptGui) || IsObject(ExpansionPackPreflight)
            || record.RecoveryCause != "" || record.Birth != ticket.Birth
            || !IsObject(RecoveryProfileForRecord(record)) || DllCall("IsHungAppWindow", "Ptr", record.HWND)
            || (IsObject(record.Link) && MacroActiveRunOptedIn(record.Link))
            return false
        if !DllCall("PostMessageW", "Ptr", record.HWND, "UInt", 0x0010, "Ptr", 0, "Ptr", 0, "Int")
            return false
        record.NativeTrainerRecovery := true
        record.RecoveryCause := "Maintenance", record.RecoveryObserver := 0
        record.MaintenanceCloseUntil := A_TickCount + 15000
        SetTrackedGameState(record, "Recovering")
        LogLauncherEvent("GAME | RECOVERY | Native Trainer graceful maintenance restart requested.")
        return true
    }
    finally Critical(old)
}

CTLauncherRecoveryTick()
{
    global NativeTrainerRecovery, NativeTrainerOwner, LauncherDataResetting
    old := Critical("On")
    try
    {
        ticket := NativeTrainerRecovery
        if !IsObject(ticket)
        {
            SetTimer(CTLauncherRecoveryTick, 0)
            return
        }
        record := ticket.Record
        if LauncherDataResetting || NativeTrainerOwner.Closing || CTWorkerTick() > ticket.Deadline
            || !record.AllowRecovery || record.State = "Ended" || record.State = "Failed"
            || (ticket.Maintenance && record.State = "Ready" && record.Birth = ticket.Birth && record.RecoveryCause = "")
        {
            NativeTrainerRecovery := 0
            SetTimer(CTLauncherRecoveryTick, 0)
            SetTimer(CTLauncherOverlayTick, 0)
            CTLauncherDestroyOverlay()
            CTLauncherRefreshBook()
            return
        }
        if !CTHostTrackedReady(record) || record.Birth = ticket.Birth
            return
        ; Require a new birth of the exact same record. Never run on a
        ; different user's chosen character or a reused PID/window.
        library := ticket.Library, owner := NativeTrainerOwner
        if IsObject(owner.Host) || IsObject(owner.Pending)
            return
        owner.Pending := {Record: library.Profiles[1], Toggle: library.Toggle, Restart: library.Restart}
        try
        {
            owner.Host := CTHostCreate(record)
            owner.Host.Resume := true
            owner.LastOutcome := 0
            SetTimer(owner.Timer, 50)
            if record.HasOwnProp("NativeTrainerRecovery")
                record.DeleteProp("NativeTrainerRecovery")
        }
        catch
            owner.Pending := 0
        NativeTrainerRecovery := 0
        SetTimer(CTLauncherRecoveryTick, 0)
        CTLauncherRefreshBook()
    }
    finally Critical(old)
}

CTLauncherIdleForData()
{
    global NativeTrainerOwner, NativeTrainerRecovery
    return !IsObject(NativeTrainerRecovery) && (!IsObject(NativeTrainerOwner) || !IsObject(NativeTrainerOwner.Host))
}

; Explicit bounded cooperative exit barrier. Never kill a resumed worker.
; No settings lease is taken until the worker is gone. Cancelled shutdown
; can reopen the owner only when there is no worker or pending recovery.
CTLauncherQuiesce()
{
    global NativeTrainerOwner, NativeTrainerRecovery
    NativeTrainerRecovery := 0
    SetTimer(CTLauncherRecoveryTick, 0)
    if !IsObject(NativeTrainerOwner)
        return true
    owner := NativeTrainerOwner
    if CTHostControllerClose(owner)
        return true
    deadline := CTWorkerTick() + 7000
    while IsObject(owner.Host) && CTWorkerTick() < deadline
    {
        CTHostControllerTick(owner)
        Sleep(50)
    }
    return !IsObject(owner.Host)
}

CTLauncherGuardExit(*)
{
    if !CTLauncherQuiesce()
    {
        MsgBox("Character Trainer has not confirmed worker exit. Wait for it to stop before closing TES3NP.", "tes3np", "Icon!")
        return 1
    }
    SetTimer(CTLauncherOverlayTick, 0)
    CTLauncherDestroyOverlay()
}

CTLauncherReopenOwner()
{
    global NativeTrainerOwner
    if IsObject(NativeTrainerOwner) && !IsObject(NativeTrainerOwner.Host)
        NativeTrainerOwner.Closing := false
}

; Existing legacy UI fixtures are kept until retired in the dedicated
; extension cleanup checkpoint. Normal candidate navigation uses Trainer.
CTLauncherBookEnabled()
{
    return !A_Args.Length || !RegExMatch(A_Args[1], "^--check(?:-|$)")
}
