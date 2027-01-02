; Launcher-side fixed native worker host. No extension executable selection,
; credentials or command-line fragments. Intentionally not mounted until
; controller/recovery/reset/exit integration is verified.

CTHostExpectedHash()
{
    ; @trainer-worker-sha256@
    return ""
}

CTHostRandomSession()
{
    bytes := Buffer(16, 0)
    if DllCall("bcrypt\BCryptGenRandom", "Ptr", 0, "Ptr", bytes, "UInt", 16, "UInt", 2, "Int") != 0
        throw Error("Trainer session identity unavailable.")
    result := ""
    Loop 16
        result .= Format("{:02X}", NumGet(bytes, A_Index - 1, "UChar"))
    return result
}

CTHostCloseHandle(handle)
{
    if handle && handle != -1
        DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

CTHostDuplicate(handle, inherit)
{
    copy := 0
    if !DllCall("Kernel32\DuplicateHandle", "Ptr", -1, "Ptr", handle, "Ptr", -1,
        "Ptr*", &copy, "UInt", 0x101000, "Int", inherit, "UInt", 0, "Int")
        throw Error("Trainer process handle unavailable.")
    return copy
}

CTHostSecurityAttributes()
{
    attributes := Buffer(A_PtrSize = 8 ? 24 : 12, 0)
    NumPut("UInt", attributes.Size, attributes), NumPut("Int", 1, attributes, A_PtrSize * 2)
    return attributes
}

; One local random single-instance pipe is used only as a construction
; mechanism for an overlapped launcher writer. No pipe name is passed to
; the worker. Its read endpoint is inherited and is synchronous.
CTHostCommandPipe(session)
{
    name := "\\.\pipe\TES3NP.Trainer." session
    server := DllCall("Kernel32\CreateNamedPipeW", "WStr", name,
        "UInt", 0x40080002, "UInt", 8, "UInt", 1, "UInt", 65536,
        "UInt", 0, "UInt", 0, "Ptr", 0, "Ptr")
    if server = -1
        throw Error("Trainer command pipe unavailable.")
    client := -1, connected := false
    try
    {
        attributes := CTHostSecurityAttributes()
        client := DllCall("Kernel32\CreateFileW", "WStr", name, "UInt", 0x80000000,
            "UInt", 0, "Ptr", attributes, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
        if client = -1
            throw Error("Trainer command endpoint unavailable.")
        ; Connected by CreateFile before ConnectNamedPipe. Reject any other
        ; result; no pending ConnectNamedPipe operation is allowed here.
        overlapped := Buffer(A_PtrSize = 8 ? 32 : 20, 0)
        if !DllCall("Kernel32\ConnectNamedPipe", "Ptr", server, "Ptr", overlapped, "Int")
        {
            error := A_LastError
            if error != 535
            {
                if error = 997
                {
                    DllCall("Kernel32\CancelIoEx", "Ptr", server, "Ptr", overlapped, "Int")
                    transferred := 0
                    DllCall("Kernel32\GetOverlappedResult", "Ptr", server, "Ptr", overlapped,
                        "UInt*", &transferred, "Int", true, "Int")
                }
                throw Error("Trainer command connection unavailable.")
            }
        }
        connected := true
        return {Server: server, Client: client}
    }
    finally
    {
        if !connected
            CTHostCloseHandle(client), CTHostCloseHandle(server)
    }
}

CTHostNoticePipe()
{
    attributes := CTHostSecurityAttributes(), reader := 0, writer := 0
    if !DllCall("Kernel32\CreatePipe", "Ptr*", &reader, "Ptr*", &writer, "Ptr", attributes, "UInt", 65536, "Int")
        throw Error("Trainer notice pipe unavailable.")
    if !DllCall("Kernel32\SetHandleInformation", "Ptr", reader, "UInt", 1, "UInt", 0, "Int")
    {
        CTHostCloseHandle(reader), CTHostCloseHandle(writer)
        throw Error("Trainer notice inheritance unavailable.")
    }
    return {Reader: reader, Writer: writer}
}

CTHostTrackedReady(record)
{
    global TES3NPCrashRecovery, LauncherDataResetting, Client
    if LauncherDataResetting || Client.Enabled || !IsObject(record) || record.State != "Ready"
        || !record.Handle || !TES3NPCrashRecovery.Has(record.Handle)
        || TES3NPCrashRecovery[record.Handle] != record || !record.HWND
        || !CTWorkerProcessLive(record.Handle, record.PID, record.Birth)
        || FindGameWindow(record.PID) != record.HWND
        return false
    return true
}

; STARTUPINFOEX with exact four-handle allowlist, CREATE_SUSPENDED.
; All child endpoints created by this caller; no ambient handles inherited.
CTHostSpawn(path, session, inherited, hwnd)
{
    listSize := 0, initialized := false
    DllCall("Kernel32\InitializeProcThreadAttributeList", "Ptr", 0, "UInt", 1, "UInt", 0, "UPtr*", &listSize, "Int")
    if !listSize || listSize > 65536
        throw Error("Trainer process creation unavailable.")
    list := Buffer(listSize, 0), handles := Buffer(A_PtrSize * 4, 0)
    if inherited.Length != 4
        throw Error("Trainer handle allowlist invalid.")
    for index, handle in inherited
        NumPut("Ptr", handle, handles, (index - 1) * A_PtrSize)
    siSize := A_PtrSize = 8 ? 104 : 68
    si := Buffer(siSize + A_PtrSize, 0), pi := Buffer(A_PtrSize * 2 + 8, 0)
    try
    {
        if !DllCall("Kernel32\InitializeProcThreadAttributeList", "Ptr", list, "UInt", 1, "UInt", 0, "UPtr*", &listSize, "Int")
            throw Error("Trainer handle allowlist unavailable.")
        initialized := true
        if !DllCall("Kernel32\UpdateProcThreadAttribute", "Ptr", list, "UInt", 0, "UPtr", 0x20002,
            "Ptr", handles, "UPtr", handles.Size, "Ptr", 0, "Ptr", 0, "Int")
            throw Error("Trainer restricted inheritance unavailable.")
        NumPut("UInt", si.Size, si), NumPut("Ptr", list.Ptr, si, siSize)
        command := '"' path '" --native-trainer-v1 ' session
        for handle in inherited
            command .= " " handle
        command .= " " hwnd
        commandBuffer := Buffer(StrPut(command, "UTF-16") * 2, 0)
        StrPut(command, commandBuffer, "UTF-16")
        if !DllCall("Kernel32\CreateProcessW", "WStr", path, "Ptr", commandBuffer, "Ptr", 0, "Ptr", 0,
            "Int", true, "UInt", 0x80004, "Ptr", 0, "WStr", A_ScriptDir, "Ptr", si, "Ptr", pi, "Int")
            throw Error("Trainer fixed worker could not start.")
        return {Process: NumGet(pi, 0, "Ptr"), Thread: NumGet(pi, A_PtrSize, "Ptr"),
            Pid: NumGet(pi, A_PtrSize * 2, "UInt")}
    }
    finally
    {
        if initialized
            DllCall("Kernel32\DeleteProcThreadAttributeList", "Ptr", list)
    }
}

CTHostCreate(record)
{
    if !A_IsCompiled || !CTHostTrackedReady(record)
        throw Error("Trainer requires an exact ready launcher-owned game.")
    expected := CTHostExpectedHash(), path := A_ScriptDir "\tes3np-trainer-worker.exe"
    if !RegExMatch(expected, "^[0-9a-f]{64}\z")
        throw Error("Trainer worker identity was not embedded.")
    lock := OpenLauncherPlainReadHandle(path)
    if lock = -1
        throw Error("Trainer worker file unavailable.")
    launcher := 0, childGame := 0, game := 0, command := 0, notice := 0, child := 0
    resumed := false, event := 0
    try
    {
        if !(SHA256File(path) == expected)
            throw Error("Trainer worker identity mismatch.")
        session := CTHostRandomSession(), launcher := CTHostDuplicate(-1, true)
        childGame := CTHostDuplicate(record.Handle, true), game := CTHostDuplicate(record.Handle, false)
        command := CTHostCommandPipe(session), notice := CTHostNoticePipe()
        child := CTHostSpawn(path, session, [launcher, childGame, command.Client, notice.Writer], record.HWND)
        identity := CTWorkerIdentity(session, DllCall("Kernel32\GetCurrentProcessId", "UInt"), CTWorkerBirth(-1),
            child.Pid, CTWorkerBirth(child.Process), record.PID, record.Birth, record.HWND)
        if !CTHostTrackedReady(record) || !CTWorkerExactLive(identity, -1, child.Process, game)
            throw Error("Trainer game identity changed during startup.")
        if StrLower(CTWorkerProcessPath(child.Process)) != StrLower(path)
            throw Error("Trainer executable mismatch.")
        event := DllCall("Kernel32\CreateEventW", "Ptr", 0, "Int", true, "Int", false, "Ptr", 0, "Ptr")
        if !event
            throw Error("Trainer transport event unavailable.")
        host := {Identity: identity, Process: child.Process, Game: game, Reader: notice.Reader,
            Writer: command.Server, Event: event, Record: record, Received: 0, Sent: 0,
            Header: Buffer(4, 0), Body: 0, Offset: 0, Pending: 0, WriteOffset: 0,
            Overlapped: 0, InFlight: false, WriteBytes: 0, Queued: [],
            Phase: "starting", ActiveId: 0, Ready: false, Closing: false,
            Recovery: false, LostWhileRunning: false, GameExited: false, Snapshot: 0, Progress: 0, Resume: false, StoppedAck: false, ChatPending: false, ExitCode: -1, LastActiveId: 0, LastLease: CTWorkerTick(), Deadline: CTWorkerTick() + 5000}
        if DllCall("Kernel32\ResumeThread", "Ptr", child.Thread, "UInt") != 1
            throw Error("Trainer worker resume failed.")
        resumed := true
        return host
    }
    finally
    {
        CTHostCloseHandle(lock), CTHostCloseHandle(launcher), CTHostCloseHandle(childGame)
        if IsObject(command)
            CTHostCloseHandle(command.Client)
        if IsObject(notice)
            CTHostCloseHandle(notice.Writer)
        if IsObject(child)
        {
            if !resumed
            {
                ; Only the newly created, still suspended, unarmed worker.
                DllCall("Kernel32\TerminateProcess", "Ptr", child.Process, "UInt", 1)
                CTHostCloseHandle(child.Process)
            }
            CTHostCloseHandle(child.Thread)
        }
        if !resumed
        {
            CTHostCloseHandle(game), CTHostCloseHandle(event)
            if IsObject(command)
                CTHostCloseHandle(command.Server)
            if IsObject(notice)
                CTHostCloseHandle(notice.Reader)
        }
    }
}

CTHostQueue(host, kind, id := 0, payload := "")
{
    allowed := false
    for command in CTWorkerHostCommands()
        if kind == command
            allowed := true
    if !allowed || host.Closing || host.Queued.Length >= 4
        throw Error("Trainer command queue unavailable.")
    ; Serial assigned when queued, not retried after a transport error.
    text := CTWorkerFrame(host.Identity, host.Sent + 1, kind, id, payload)
    size := StrLen(text), bytes := Buffer(size + 5, 0)
    NumPut("UInt", size, bytes), StrPut(text, bytes.Ptr + 4, size + 1, "UTF-8")
    host.Queued.Push({Bytes: bytes, Length: size + 4, Kind: kind})
    host.Sent += 1
}

CTHostWritePump(host)
{
    if host.InFlight
    {
        transferred := 0
        if !DllCall("Kernel32\GetOverlappedResult", "Ptr", host.Writer, "Ptr", host.Overlapped,
            "UInt*", &transferred, "Int", false, "Int")
        {
            error := A_LastError
            if error = 996 ; ERROR_IO_INCOMPLETE
                return
            host.InFlight := false
            if host.Closing && error = 995
                return
            throw Error("Trainer command write failed.")
        }
        host.InFlight := false
        if transferred != host.WriteBytes
            throw Error("Trainer command short write.")
        host.WriteOffset += transferred
    }
    if host.Closing
        return
    if IsObject(host.Pending) && host.WriteOffset = host.Pending.Length
        host.Pending := 0, host.WriteOffset := 0
    if !IsObject(host.Pending)
    {
        if !host.Queued.Length
            return
        host.Pending := host.Queued.RemoveAt(1), host.WriteOffset := 0
    }
    ; The payload and OVERLAPPED stay strongly referenced until completion.
    host.Overlapped := Buffer(A_PtrSize = 8 ? 32 : 20, 0)
    NumPut("Ptr", host.Event, host.Overlapped, A_PtrSize * 2 + 8)
    if !DllCall("Kernel32\ResetEvent", "Ptr", host.Event, "Int")
        throw Error("Trainer write event unavailable.")
    count := Min(65536, host.Pending.Length - host.WriteOffset), transferred := 0
    host.WriteBytes := count
    if DllCall("Kernel32\WriteFile", "Ptr", host.Writer, "Ptr", host.Pending.Bytes.Ptr + host.WriteOffset,
        "UInt", count, "UInt*", &transferred, "Ptr", host.Overlapped, "Int")
    {
        if transferred != count
            throw Error("Trainer command short write.")
        host.WriteOffset += transferred
    }
    else
    {
        error := A_LastError
        if error != 997 ; ERROR_IO_PENDING
            throw Error("Trainer command write unavailable.")
        host.InFlight := true
    }
}

CTHostStart(host, record, toggle, restart)
{
    if host.Phase != "ready" || host.ActiveId || !CTHostTrackedReady(host.Record)
        throw Error("Trainer worker not ready.")
    payload := CTLibraryFormat([record], toggle, restart, false)
    host.Snapshot := CTWorkerSnapshot(payload)
    host.ProfileLibrary := CTLibraryParse(payload)
    prepared := host.HasOwnProp("PreparedContinuation") && host.PreparedContinuation != ""
    if prepared
        CTHostQueue(host, "restore-prepared", record.Id, host.PreparedContinuation)
    ; Distinguish a full Run from a bare arm. The worker inhibits initial
    ; hotkeys until the parent receives the arm and authorizes resume.
    startKind := !prepared && host.Resume ? "start-run" : "start"
    CTHostQueue(host, startKind, record.Id, payload)
    if prepared
        host.Resume := true
    host.ActiveId := record.Id, host.LastActiveId := record.Id, host.Phase := "arming", host.Deadline := CTWorkerTick() + 15000
}

CTHostStop(host, id)
{
    if !id || host.ActiveId != id
        return false
    if host.Phase = "stopping" || host.Closing
        return true
    ; Cancel before worker arms by closing the channel, not by placing
    ; another command behind a potentially incomplete start payload.
    if host.Phase = "arming"
    {
        CTHostAbort(host)
        return true
    }
    CTHostQueue(host, "stop", id)
    host.Phase := "stopping", host.Deadline := CTWorkerTick() + 5000
    return true
}

CTHostNotice(host, frame, log := 0)
{
    if !IsObject(log)
        log := CTAppendWorkerLog
    if frame.Kind = "ready"
    {
        if host.Phase != "starting" || host.Ready || frame.Id
            throw Error("Unexpected Trainer ready notice.")
        host.Ready := true, host.Phase := "ready"
        return
    }
    if !host.ActiveId || frame.Id != host.ActiveId
        throw Error("Unexpected Trainer notice ID.")
    if frame.Kind = "progress"
    {
        if host.Phase = "stopping"
            return
        progress := CTWorkerParseProgress(frame.Payload)
        expected := (progress.Mode = "prep" || progress.Mode = "skip") ? host.Snapshot.Prep.Length : progress.Mode = "loop" ? host.Snapshot.Repeat.Length : 0
        if progress.Total != expected
            throw Error("Trainer progress profile mismatch.")
        host.Progress := progress
        return
    }
    if frame.Kind = "chat-pending"
    {
        host.ChatPending := true
        log.Call("chat-pending")
        return
    }
    ; A worker may emit a queued status immediately before consuming stop.
    if host.Phase = "stopping"
    {
        if frame.Kind = "stopped"
        {
            host.StoppedAck := true, host.Phase := "stopped", host.ActiveId := 0, host.Deadline := CTWorkerTick() + 5000
            log.Call("stopped")
            CTHostQueue(host, "shutdown")
        }
        else if frame.Kind != "armed" && frame.Kind != "preparing" && frame.Kind != "running" && frame.Kind != "paused" && frame.Kind != "failed"
            && frame.Kind != "recover"
            throw Error("Unexpected Trainer stopping notice.")
        return
    }
    switch frame.Kind
    {
        case "armed":
            if host.Phase != "arming"
                throw Error("Unexpected Trainer arm notice.")
            host.Phase := "armed"
            if host.HasOwnProp("Resume") && host.Resume
            {
                host.Resume := false
                CTHostQueue(host, "resume", host.ActiveId)
                host.PreparedContinuation := ""
            }
        case "preparing":
            if host.Phase != "armed" && host.Phase != "paused" && host.Phase != "running" && host.Phase != "failed"
                throw Error("Unexpected Trainer preparation notice.")
            host.Phase := "preparing", host.ChatPending := false
        case "running":
            if host.Phase != "preparing" && host.Phase != "armed" && host.Phase != "paused" && host.Phase != "running" && host.Phase != "failed"
                throw Error("Unexpected Trainer run notice.")
            host.Phase := "running", host.ChatPending := false
        case "paused":
            if host.Phase != "preparing" && host.Phase != "running" && host.Phase != "armed" && host.Phase != "paused"
                throw Error("Unexpected Trainer pause notice.")
            host.Phase := "paused"
        case "failed":
            if host.Phase != "arming" && host.Phase != "armed" && host.Phase != "running" && host.Phase != "paused" && host.Phase != "preparing"
                throw Error("Unexpected Trainer failure notice.")
            host.Phase := "failed"
        case "recover":
            if host.Phase != "running" || host.Recovery || !CTHostTrackedReady(host.Record)
                throw Error("Unauthorized Trainer recovery notice.")
            ; Before stopping the prepared worker, check launcher eligibility.
            ; A declined restart keeps this exact game and retries a full interval.
            if !CTLauncherMaintenanceEligible(host.Record, Integer(StrSplit(host.Identity, "|")[7]))
            {
                CTHostQueue(host, "defer", host.ActiveId)
                log.Call("defer")
                return
            }
            ; Only record the intent. The launcher recovery coordinator must
            ; stop and verify this worker before authorizing a game restart.
            CTWorkerParseContinuation(frame.Payload)
            host.PreparedContinuation := frame.Payload
            host.Recovery := true
            CTHostStop(host, host.ActiveId)
        default: throw Error("Unexpected Trainer notice.")
    }
    log.Call(frame.Kind = "failed" ? "input" : frame.Kind)
}

CTHostAbort(host)
{
    host.Closing := true, host.Phase := "closing"
    host.Queued := []
    if host.InFlight
        DllCall("Kernel32\CancelIoEx", "Ptr", host.Writer, "Ptr", host.Overlapped, "Int")
    else if host.Writer
    {
        CTHostCloseHandle(host.Writer)
        host.Writer := 0
    }
}

CTHostDispose(host)
{
    if host.InFlight || DllCall("Kernel32\WaitForSingleObject", "Ptr", host.Process, "UInt", 0, "UInt") != 0
        return false
    host.GameExited := DllCall("Kernel32\WaitForSingleObject", "Ptr", host.Game, "UInt", 0, "UInt") = 0
    code := 0
    if DllCall("Kernel32\GetExitCodeProcess", "Ptr", host.Process, "UInt*", &code, "Int")
        host.ExitCode := code
    for property in ["Writer", "Reader", "Event", "Game", "Process"]
    {
        CTHostCloseHandle(host.%property%)
        host.%property% := 0
    }
    host.Pending := 0, host.Overlapped := 0, host.Queued := [], host.Phase := "exited", host.ActiveId := 0
    return true
}

; Called by a launcher timer, including during orderly shutdown. Never
; blocks on a partial payload or process exit. No TerminateProcess for a
; resumed worker: failed cleanup is observable, never called successful.
CTHostPoll(host)
{
    if host.Phase = "exited"
        return
    old := Critical("On")
    try
    {
        if host.Closing
        {
            if host.InFlight
                CTHostWritePump(host)
            if !host.InFlight && host.Writer
                CTHostCloseHandle(host.Writer), host.Writer := 0
            CTHostDispose(host)
            return
        }
        if !CTHostTrackedReady(host.Record) || !CTWorkerExactLive(host.Identity, -1, host.Process, host.Game)
        {
            if (host.Phase = "running" || host.Phase = "preparing")
                && (DllCall("Kernel32\WaitForSingleObject", "Ptr", host.Game, "UInt", 0, "UInt") = 0
                    || host.Record.State = "Recovering")
                host.LostWhileRunning := true
            CTHostAbort(host)
            return
        }
        Loop 32
        {
            frame := CTWorkerReadFrame(host, CTWorkerNotices(), 256)
            if !IsObject(frame)
                break
            CTHostNotice(host, frame)
        }
        if (host.Phase = "starting" || host.Phase = "arming" || host.Phase = "stopping" || host.Phase = "stopped")
            && CTWorkerTick() > host.Deadline
        {
            CTHostAbort(host)
            return
        }
        ; Never flood the pipe behind a pending start or stop. A stalled
        ; write expires the worker lease instead of accumulating messages.
        if !IsObject(host.Pending) && !host.Queued.Length && host.Phase != "stopped"
            && CTWorkerTick() - host.LastLease >= 1000
        {
            CTHostQueue(host, "lease")
            host.LastLease := CTWorkerTick()
        }
        CTHostWritePump(host)
    }
    catch
    {
        CTHostAbort(host)
    }
    finally Critical(old)
}

CTHostStatus(host)
{
    id := host.ActiveId
    if !id && (host.Phase = "stopped" || host.Phase = "closing") && host.HasOwnProp("LastActiveId")
        id := host.LastActiveId
    return {Idle: host.Phase = "exited" || (host.Phase = "ready" && !host.ActiveId),
        ActiveId: id, Phase: host.Phase, Recovery: host.Recovery,
        CleanStop: host.Phase = "exited" && host.StoppedAck && host.ExitCode = 0, ExitCode: host.ExitCode}
}

CTHostVerifyWorkerFile()
{
    expected := CTHostExpectedHash(), path := A_ScriptDir "\tes3np-trainer-worker.exe"
    if !A_IsCompiled || !RegExMatch(expected, "^[0-9a-f]{64}\z")
        return false
    lock := OpenLauncherPlainReadHandle(path)
    if lock = -1
        return false
    try return SHA256File(path) == expected
    finally CTHostCloseHandle(lock)
}

CTHostShutdown(host)
{
    if host.Phase = "exited" || host.Closing || host.Phase = "stopped"
        return
    if host.ActiveId
    {
        CTHostStop(host, host.ActiveId)
        return
    }
    if host.Phase = "ready"
    {
        CTHostQueue(host, "shutdown")
        host.Phase := "stopped", host.Deadline := CTWorkerTick() + 5000
    }
    else
        CTHostAbort(host)
}

; Controller-facing adapter. Caller supplies the existing exact game
; selection and read-only binding-label service. No automatic selection
; or process discovery here. The launcher must retain owner until exit.
CTHostControllerNew(selectRecord, labels, changed)
{
    owner := {Host: 0, Pending: 0, Timer: 0, SelectRecord: selectRecord, Labels: labels,
        Changed: changed, LastOutcome: 0, Closing: false}
    owner.Timer := CTHostControllerTick.Bind(owner)
    return owner
}

CTHostControllerCallbacks(owner)
{
    return {State: CTHostControllerState.Bind(owner), Start: CTHostControllerStart.Bind(owner),
        Stop: CTHostControllerStop.Bind(owner), Labels: owner.Labels}
}

CTHostControllerState(owner)
{
    if IsObject(owner.Pending)
        return {Idle: false, ActiveId: owner.Pending.Record.Id, Phase: "starting"}
    if IsObject(owner.Host)
        return CTHostStatus(owner.Host)
    return {Idle: !owner.Closing, ActiveId: 0, Phase: owner.Closing ? "closing" : "idle"}
}

CTHostControllerStart(owner, record, toggle, restart)
{
    old := Critical("On")
    try
    {
        if owner.Closing || IsObject(owner.Host) || IsObject(owner.Pending)
            throw Error("Trainer worker is busy.")
        library := CTLibraryParse(CTLibraryFormat([record], toggle, restart, false))
        game := owner.SelectRecord.Call()
        if !CTHostTrackedReady(game)
            throw Error("Select an exact ready launcher-owned character session.")
        owner.Pending := {Record: library.Profiles[1], Toggle: library.Toggle, Restart: library.Restart}
        owner.LastOutcome := 0
        try
        {
            owner.Host := CTHostCreate(game)
            SetTimer(owner.Timer, 50)
        }
        catch
        {
            owner.Pending := 0
            throw Error("Trainer worker could not be opened.")
        }
    }
    finally Critical(old)
}

CTHostControllerStop(owner, id)
{
    old := Critical("On")
    try
    {
        if !IsObject(owner.Host) || !id
            return false
        if IsObject(owner.Pending)
        {
            if owner.Pending.Record.Id != id
                return false
            owner.Host.UserStopped := true
            owner.Pending := 0
            CTHostAbort(owner.Host)
            return true
        }
        if CTHostStatus(owner.Host).ActiveId != id
            return false
        ; Explicit user stop cancels any automatic recovery intent even if
        ; the worker was already stopping for maintenance.
        owner.Host.Recovery := false, owner.Host.LostWhileRunning := false, owner.Host.UserStopped := true
        if owner.Host.Phase = "stopped" || owner.Host.Closing
            return true
        return CTHostStop(owner.Host, id)
    }
    finally Critical(old)
}

CTHostControllerTick(owner)
{
    old := Critical("On"), notify := false
    try
    {
        if !IsObject(owner.Host)
        {
            SetTimer(owner.Timer, 0)
            return
        }
        host := owner.Host, prior := host.Phase, priorId := host.ActiveId
        CTHostPoll(host)
        if IsObject(owner.Pending) && host.Phase = "ready"
        {
            pending := owner.Pending
            CTHostStart(host, pending.Record, pending.Toggle, pending.Restart)
            owner.Pending := 0
        }
        if host.Phase = "exited"
        {
            ; Retain the exact record/lifetime reference and clean-stop
            ; evidence for a future launcher-only recovery coordinator.
            owner.LastOutcome := {Status: CTHostStatus(host), Record: host.Record,
                Identity: host.Identity, LastActiveId: host.LastActiveId, ChatPending: host.ChatPending,
                LostWhileRunning: host.LostWhileRunning, GameExited: host.GameExited,
                Library: host.HasOwnProp("ProfileLibrary") ? host.ProfileLibrary : 0,
                PreparedContinuation: host.HasOwnProp("PreparedContinuation") ? host.PreparedContinuation : "",
                UserStopped: host.HasOwnProp("UserStopped") && host.UserStopped}
            owner.Pending := 0, owner.Host := 0
            SetTimer(owner.Timer, 0)
        }
        notify := prior != host.Phase || priorId != host.ActiveId
        ; Publish the new recovery ticket before another UI callback can see
        ; an idle controller and start or edit a different Trainer.
        if host.Phase = "exited" && notify
        {
            try owner.Changed.Call()
            notify := false
        }
    }
    catch
    {
        owner.Pending := 0
        if IsObject(owner.Host)
            CTHostAbort(owner.Host)
        notify := true
    }
    finally Critical(old)
    if notify
        try owner.Changed.Call()
}

; Nonblocking lifecycle barrier for launcher exit/reset/update. The caller
; must keep polling and wait for the worker to exit; no successful reset
; or release of the owner while an active or pending worker still exists.
CTHostControllerClose(owner)
{
    old := Critical("On")
    try
    {
        owner.Closing := true
        if IsObject(owner.Host)
        {
            if IsObject(owner.Pending)
            {
                owner.Pending := 0
                CTHostAbort(owner.Host)
            }
            else
                CTHostShutdown(owner.Host)
        }
        return !IsObject(owner.Host)
    }
    finally Critical(old)
}
