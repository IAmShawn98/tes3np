; Native Trainer book ownership and launcher-only recovery coordination.
; No extension package entry, source path, process-name discovery, or
; profile credentials cross the worker boundary.
global NativeTrainerOwner := 0
global NativeTrainerBook := 0
global NativeTrainerRecovery := 0
global NativeTrainerWaiting := 0
global NativeTrainerOutcomeSeen := 0
global NativeTrainerOverlay := {Overlay: 0}

CTLauncherOwner()
{
    global NativeTrainerOwner
    if !IsObject(NativeTrainerOwner)
        NativeTrainerOwner := CTHostControllerNew(CTLauncherSelectRecord, CTLauncherBindingLabels, CTLauncherChanged)
    return NativeTrainerOwner
}

CTLauncherSelectRecord(allowWait := false)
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
    if allowWait && !selected.Length && (SelectedProfile > 0 && SelectedProfile <= Profiles.Length || !ready.Length)
        return 0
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
    global NativeTrainerRecovery, NativeTrainerWaiting
    if IsObject(NativeTrainerWaiting)
        return {Idle: false, ActiveId: NativeTrainerWaiting.Library.Profiles[1].Id, Phase: "waiting"}
    if IsObject(NativeTrainerRecovery)
        return {Idle: false, ActiveId: NativeTrainerRecovery.Library.Profiles[1].Id, Phase: "recovering"}
    return CTHostControllerState(CTLauncherOwner())
}

CTLauncherStart(record, toggle, restart)
{
    global NativeTrainerWaiting, Profiles, SelectedProfile, Client
    old := Critical("On")
    try
    {
        if !CTLauncherState().Idle
            throw Error("Stop the active Trainer first.")
        library := CTLibraryParse(CTLibraryFormat([record], toggle, restart, false))
        game := CTLauncherSelectRecord(true)
        if IsObject(game)
        {
            CTLauncherStartExact(library, game)
            return
        }
        character := SelectedProfile > 0 && SelectedProfile <= Profiles.Length ? Profiles[SelectedProfile].Name : ""
        NativeTrainerWaiting := {Library: library, Character: character, Record: 0}
        ; A manual saved-character login already in progress is also eligible.
        if Client.Enabled && !Client.Recovering && IsObject(Client.SessionRecord)
            CTLauncherClaimWaiting(Client.SessionRecord)
    }
    finally Critical(old)
}

CTLauncherStartExact(library, game, continuation := "")
{
    owner := CTLauncherOwner()
    if owner.Closing || IsObject(owner.Host) || IsObject(owner.Pending)
        || !CTHostTrackedReady(game) || (IsObject(game.Link) && MacroActiveRunOptedIn(game.Link))
        throw Error("Trainer game session is unavailable.")
    if continuation != ""
        CTWorkerParseContinuation(continuation)
    owner.Pending := {Record: library.Profiles[1], Toggle: library.Toggle, Restart: library.Restart}
    owner.LastOutcome := 0
    try
    {
        owner.Host := CTHostCreate(game)
        ; CP385 explicit library Run requests full preparation, not just hotkeys.
        owner.Host.Resume := continuation = ""
        owner.Host.PreparedContinuation := continuation
        SetTimer(owner.Timer, 50)
        SetTimer(CTLauncherOverlayTick, 250)
    }
    catch
    {
        owner.Pending := 0
        throw Error("Trainer worker could not be opened.")
    }
}

CTLauncherWaitingMatches(ticket, record)
{
    return IsObject(ticket) && IsObject(record)
        && (ticket.Character = "" || ticket.Character == record.CharacterKey)
        && (!IsObject(ticket.Record) || ticket.Record == record
            || ticket.Record.State = "Ended" || ticket.Record.State = "Failed")
}

; Called only for explicit manual saved-character launches, never restoration,
; process discovery, New Adventure or reconnect.
CTLauncherClaimWaiting(record)
{
    global NativeTrainerWaiting
    if CTLauncherWaitingMatches(NativeTrainerWaiting, record)
        NativeTrainerWaiting.Record := record
}

CTLauncherCompleteWaiting(record)
{
    global NativeTrainerWaiting
    old := Critical("On")
    try
    {
        ticket := NativeTrainerWaiting
        if !IsObject(ticket) || ticket.Record != record || !CTHostTrackedReady(record)
            return
        NativeTrainerWaiting := 0
        try CTLauncherStartExact(ticket.Library, record)
        catch
            MsgBox("Trainer could not start on the selected game session.", "Character Trainer", "Icon!")
        CTLauncherRefreshBook()
    }
    finally Critical(old)
}

CTLauncherStop(id)
{
    global NativeTrainerRecovery, NativeTrainerWaiting
    old := Critical("On")
    try
    {
        if IsObject(NativeTrainerWaiting)
        {
            if NativeTrainerWaiting.Library.Profiles[1].Id != id
                return false
            NativeTrainerWaiting := 0
            CTLauncherRefreshBook()
            return true
        }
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
    finally Critical(old)
}

CTLauncherBuildBook(page)
{
    global NativeTrainerBook
    worker := {State: CTLauncherState, Start: CTLauncherStart, Stop: CTLauncherStop, Labels: CTLauncherBindingLabels}
    NativeTrainerBook := CTCreateBookController(page, worker, false)
    page.NativeTrainerPage := true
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
            if !IsObject(NativeTrainerRecovery) && !outcome.Status.CleanStop && !outcome.UserStopped
                && outcome.Status.ExitCode != 0
                try CTAppendWorkerLog("worker-exit")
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
    ticket := {Record: record, Birth: birth, Identity: outcome.Identity, Library: outcome.Library,
        Maintenance: maintenance, Continuation: maintenance ? outcome.PreparedContinuation : "",
        Deadline: CTWorkerTick() + 900000}
    if maintenance
        CTWorkerParseContinuation(ticket.Continuation)
    NativeTrainerRecovery := ticket
    SetTimer(CTLauncherRecoveryTick, 250)
    if maintenance
    {
        requested := false
        try requested := CTLauncherRequestMaintenance(ticket)
        if !requested
            try CTAppendWorkerLog("defer")
    }
}

CTLauncherRecoveryAuthorized(record)
{
    global NativeTrainerRecovery, LauncherDataResetting
    return !LauncherDataResetting && IsObject(NativeTrainerRecovery)
        && NativeTrainerRecovery.Record == record && CTWorkerTick() <= NativeTrainerRecovery.Deadline
}

CTLauncherMaintenanceEligible(record, birth)
{
    global ExpansionMismatchDialog, ExpansionInstallPromptGui
    global ExpansionAutoFailurePromptGui, ExpansionPackPreflight
    return CTHostTrackedReady(record) && record.AllowRecovery
        && CanUseNPLauncher(false) && GameRecoveryServerOnline()
        && !IsObject(ExpansionMismatchDialog) && !IsObject(ExpansionInstallPromptGui)
        && !IsObject(ExpansionAutoFailurePromptGui) && !IsObject(ExpansionPackPreflight)
        && record.RecoveryCause = "" && record.Birth = birth
        && IsObject(RecoveryProfileForRecord(record)) && !DllCall("IsHungAppWindow", "Ptr", record.HWND)
        && !(IsObject(record.Link) && MacroActiveRunOptedIn(record.Link))
}

CTLauncherRequestMaintenance(ticket)
{
    old := Critical("On")
    try
    {
        record := ticket.Record
        if !CTLauncherRecoveryAuthorized(record) || !CTLauncherSameGameLifetime(ticket, record)
            || !CTLauncherMaintenanceEligible(record, ticket.Birth)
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

CTLauncherSameGameLifetime(ticket, record)
{
    fields := StrSplit(ticket.Identity, "|")
    return fields.Length = 8 && ticket.Record == record && record.Birth = ticket.Birth
        && record.PID = Integer(fields[6]) && record.Birth = Integer(fields[7])
        && record.HWND = Integer(fields[8])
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
        {
            CTLauncherEndRecovery()
            return
        }
        if !CTHostTrackedReady(record)
            return
        continuation := ""
        if record.Birth = ticket.Birth
        {
            ; A declined close or timeout may restore this exact old lifetime.
            ; Never apply a saved prepared state to a different PID, HWND,
            ; record, or game birth. No replay of setup on the surviving game.
            if !ticket.Maintenance
                return
            if !CTLauncherSameGameLifetime(ticket, record) || record.RecoveryCause != ""
            {
                CTLauncherEndRecovery()
                return
            }
            ; A graceful-close confirmation or hung game cannot receive
            ; automatic input while dialog/close state is unresolved.
            if !DllCall("IsWindowEnabled", "Ptr", record.HWND)
                || DllCall("IsHungAppWindow", "Ptr", record.HWND) || FindTrackedGameError(record) != ""
                return
            continuation := ticket.Continuation
        }
        if IsObject(NativeTrainerOwner.Host) || IsObject(NativeTrainerOwner.Pending)
            return
        try
        {
            CTLauncherStartExact(ticket.Library, record, continuation)
            if record.HasOwnProp("NativeTrainerRecovery")
                record.DeleteProp("NativeTrainerRecovery")
        }
        catch
        {
            try CTAppendWorkerLog("worker-exit")
        }
        CTLauncherEndRecovery()
    }
    finally Critical(old)
}

CTLauncherEndRecovery()
{
    global NativeTrainerRecovery, NativeTrainerOwner
    NativeTrainerRecovery := 0
    SetTimer(CTLauncherRecoveryTick, 0)
    if !IsObject(NativeTrainerOwner.Host)
    {
        SetTimer(CTLauncherOverlayTick, 0)
        CTLauncherDestroyOverlay()
    }
    CTLauncherRefreshBook()
}

CTLauncherIdleForData()
{
    global NativeTrainerOwner, NativeTrainerRecovery, NativeTrainerWaiting
    return !IsObject(NativeTrainerWaiting) && !IsObject(NativeTrainerRecovery) && (!IsObject(NativeTrainerOwner) || !IsObject(NativeTrainerOwner.Host))
}

; Explicit bounded cooperative exit barrier. Never kill a resumed worker.
; No settings lease is taken until the worker is gone. Cancelled shutdown
; can reopen the owner only when there is no worker or pending recovery.
CTLauncherQuiesce()
{
    global NativeTrainerOwner, NativeTrainerRecovery, NativeTrainerWaiting
    NativeTrainerWaiting := 0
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

; No command-line argument can restore the retired normal Extensions book.
; Historical helpers and recovery code remain available to explicit fixtures.
CTLauncherBookEnabled()
{
    return true
}

; User-selected copy-only migration through the existing Import Data dialog.
; Never enumerate, execute, remove or overwrite any legacy extension files.
CTLauncherImportLegacyData(path, single)
{
    global NativeTrainerBook
    try
    {
        if !PortableBackupWritersReady() || CTStorageLoad().Present
            || (IsObject(NativeTrainerBook) && IsObject(NativeTrainerBook.Modal) && !NativeTrainerBook.Modal.Closed)
            throw Error("Close running games and stop the Trainer. Import requires an absent native Trainer library.")
        if single
        {
            name := InputBox("Name the Trainer to import.", "Import Character Trainer", "w360 h130", "Imported Trainer")
            if name.Result != "OK"
                return
            preview := CTStoragePreviewLegacySettings(path, name.Value)
            library := preview.Library
        }
        else
            preview := CTStorageReadPath(path), library := preview
        message := "Copy " library.Profiles.Length " trainer(s) into the native Trainer library?" Chr(10) Chr(10)
            . "Global hotkeys: " library.Toggle " / " library.Restart "." Chr(10)
            . "The original data will not be changed. Review the imported actions and settings before running."
        if MsgBox(message, "Import Character Trainer", "YesNo Icon? Default2") != "Yes"
            return
        old := Critical("On")
        try
        {
            if !PortableBackupWritersReady() || CTStorageLoad().Present
                || (IsObject(NativeTrainerBook) && IsObject(NativeTrainerBook.Modal) && !NativeTrainerBook.Modal.Closed)
                throw Error("Trainer data or launcher activity changed. Import cancelled.")
            saved := single ? CTStorageImportLegacySettings(path, preview) : CTStorageImportLibrary(path, preview)
            if IsObject(NativeTrainerBook)
            {
                NativeTrainerBook.Snapshot := saved, NativeTrainerBook.Unavailable := false
                NativeTrainerBook.Selected := 0, NativeTrainerBook.PageNumber := 1
                CTLauncherRefreshBook()
            }
        }
        finally Critical(old)
        MsgBox("Trainer data copied. The original file was left unchanged.", "Import Character Trainer", "Iconi")
    }
    catch as err
        MsgBox(err.Message, "Import Character Trainer", "Icon!")
}
