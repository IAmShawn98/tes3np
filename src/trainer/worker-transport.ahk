; Private inherited pipe transport. The launcher must create a fresh pair
; with explicit inheritable handle allowlist (only worker ends), close its
; copies of worker ends, and give the worker held read-only process handles.
; No endpoint names, ambient environment, paths, or arbitrary script args.
CTWorkerTick()
{
    return DllCall("Kernel32\GetTickCount64", "UInt64")
}

CTWorkerProcessPath(handle)
{
    path := Buffer(65536, 0), count := 32768
    if !DllCall("Kernel32\QueryFullProcessImageNameW", "Ptr", handle, "UInt", 0,
        "Ptr", path, "UInt*", &count, "Int")
        throw Error("Trainer process path unavailable.")
    return StrGet(path, count, "UTF-16")
}

CTWorkerParentPid()
{
    info := Buffer(A_PtrSize * 6, 0)
    if DllCall("ntdll\NtQueryInformationProcess", "Ptr", -1, "Int", 0,
        "Ptr", info, "UInt", info.Size, "Ptr", 0, "Int") != 0
        throw Error("Trainer parent identity unavailable.")
    return NumGet(info, A_PtrSize * 5, "UPtr")
}

CTWorkerBootstrap(args)
{
    ; Compiled executable only. No direct invocation of the source script.
    if !A_IsCompiled || args.Length != 7 || !(args[1] == "--native-trainer-v1")
        throw Error("Trainer requires its launcher.")
    session := args[2], handles := []
    Loop 4
    {
        value := args[A_Index + 2]
        if !RegExMatch(value, "^[1-9][0-9]{0,9}\z") || value + 0 > 4294967295
            throw Error("Invalid Trainer handle.")
        handle := Integer(value)
        for previous in handles
            if previous = handle
                throw Error("Duplicate Trainer handle.")
        handles.Push(handle)
    }
    if !RegExMatch(args[7], "^[1-9][0-9]{0,18}\z")
        throw Error("Invalid Trainer window.")
    launcher := handles[1], game := handles[2], reader := handles[3], writer := handles[4]
    for pipe in [reader, writer]
        if DllCall("Kernel32\GetFileType", "Ptr", pipe, "UInt") != 3
            throw Error("Trainer pipe unavailable.")
    launcherPid := DllCall("Kernel32\GetProcessId", "Ptr", launcher, "UInt")
    gamePid := DllCall("Kernel32\GetProcessId", "Ptr", game, "UInt")
    workerPid := DllCall("Kernel32\GetCurrentProcessId", "UInt")
    if launcherPid != CTWorkerParentPid() || StrLower(CTWorkerProcessPath(launcher)) != StrLower(A_ScriptDir "\tes3np.exe")
        throw Error("Trainer parent mismatch.")
    identity := CTWorkerIdentity(session, launcherPid, CTWorkerBirth(launcher),
        workerPid, CTWorkerBirth(-1), gamePid, CTWorkerBirth(game), Integer(args[7]))
    if !CTWorkerExactLive(identity, launcher, -1, game)
        throw Error("Trainer session unavailable.")
    ; The running worker pseudo-handle cannot be waited on as a conventional
    ; target by other processes; its own live status is verified locally.
    return {Identity: identity, Launcher: launcher, Game: game, Reader: reader, Writer: writer,
        Hwnd: Integer(args[7]), Received: 0, Sent: 0, Lease: CTWorkerTick(),
        Header: Buffer(4, 0), Body: 0, Offset: 0}
}

CTWorkerPipeAvailable(pipe)
{
    available := 0
    if !DllCall("Kernel32\PeekNamedPipe", "Ptr", pipe, "Ptr", 0, "UInt", 0,
        "Ptr", 0, "UInt*", &available, "Ptr", 0, "Int")
        throw Error("Trainer pipe closed.")
    return available
}

CTWorkerPipeRead(pipe, target, count)
{
    got := 0
    if !DllCall("Kernel32\ReadFile", "Ptr", pipe, "Ptr", target, "UInt", count,
        "UInt*", &got, "Ptr", 0, "Int") || got != count
        throw Error("Trainer pipe read failed.")
}

; Incremental bounded read: never waits for a partial header or payload.
; All accepted frames contain canonical ASCII (profile text is hex encoded).
CTWorkerReadFrame(channel, allowed := 0, maxLength := 1300256)
{
    if !IsObject(channel.Body)
    {
        if CTWorkerPipeAvailable(channel.Reader) < 4
            return 0
        CTWorkerPipeRead(channel.Reader, channel.Header.Ptr, 4)
        length := NumGet(channel.Header, 0, "UInt")
        if !length || length > maxLength
            throw Error("Trainer frame length invalid.")
        channel.Body := Buffer(length + 1, 0), channel.Offset := 0
    }
    count := Min(CTWorkerPipeAvailable(channel.Reader), channel.Body.Size - 1 - channel.Offset, 65536)
    if count
    {
        CTWorkerPipeRead(channel.Reader, channel.Body.Ptr + channel.Offset, count)
        channel.Offset += count
    }
    if channel.Offset != channel.Body.Size - 1
        return 0
    text := StrGet(channel.Body, channel.Offset, "UTF-8")
    if StrLen(text) != channel.Offset || RegExMatch(text, "[^\x09\x0A\x20-\x7E]")
        throw Error("Trainer frame encoding invalid.")
    channel.Body := 0, channel.Offset := 0
    frame := CTWorkerParseFrame(text, channel.Identity, channel.Received + 1, IsObject(allowed) ? allowed : CTWorkerHostCommands())
    channel.Received += 1
    return frame
}

; Only short fixed-vocabulary notices and bounded numeric/state tokens,
; never the profile, travel back.
; Host must drain this pipe continuously and enforce its own worker timeout.
CTWorkerWriteNotice(channel, kind, id := 0, payload := "")
{
    text := CTWorkerFrame(channel.Identity, channel.Sent + 1, kind, id, payload)
    size := StrLen(text), bytes := Buffer(size + 5, 0)
    NumPut("UInt", size, bytes), StrPut(text, bytes.Ptr + 4, size + 1, "UTF-8")
    wrote := 0
    if !DllCall("Kernel32\WriteFile", "Ptr", channel.Writer, "Ptr", bytes,
        "UInt", size + 4, "UInt*", &wrote, "Ptr", 0, "Int") || wrote != size + 4
        throw Error("Trainer notice unavailable.")
    channel.Sent += 1
}
