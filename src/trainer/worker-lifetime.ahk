; Read-only Windows process/window identity checks. The transport must hold
; its own authenticated handles (SYNCHRONIZE | QUERY_LIMITED_INFORMATION)
; for the full session, not reopen a PID after it exits or rely on titles.
CTWorkerProcessLive(handle, pid, birth)
{
    if !handle || DllCall("Kernel32\WaitForSingleObject", "Ptr", handle, "UInt", 0, "UInt") != 0x102
        return false
    if DllCall("Kernel32\GetProcessId", "Ptr", handle, "UInt") != pid
        return false
    times := Buffer(32, 0)
    if !DllCall("Kernel32\GetProcessTimes", "Ptr", handle, "Ptr", times.Ptr,
        "Ptr", times.Ptr + 8, "Ptr", times.Ptr + 16, "Ptr", times.Ptr + 24, "Int")
        return false
    return NumGet(times, 0, "Int64") = birth
        && DllCall("Kernel32\WaitForSingleObject", "Ptr", handle, "UInt", 0, "UInt") = 0x102
}

CTWorkerExactLive(identity, launcher, worker, game, foreground := false)
{
    parts := StrSplit(identity, "|")
    if parts.Length != 8 || !(CTWorkerIdentity(parts*) == identity)
        return false
    if !(launcher = -1 ? (DllCall("Kernel32\GetCurrentProcessId", "UInt") = Integer(parts[2])
        && CTWorkerBirth(-1) = Integer(parts[3])) : CTWorkerProcessLive(launcher, Integer(parts[2]), Integer(parts[3])))
        || !(worker = -1 ? (DllCall("Kernel32\GetCurrentProcessId", "UInt") = Integer(parts[4])
            && CTWorkerBirth(-1) = Integer(parts[5])) : CTWorkerProcessLive(worker, Integer(parts[4]), Integer(parts[5])))
        || !CTWorkerProcessLive(game, Integer(parts[6]), Integer(parts[7]))
        return false
    hwnd := Integer(parts[8]), windowPid := 0
    if !DllCall("User32\IsWindow", "Ptr", hwnd, "Int")
        || !DllCall("User32\GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", &windowPid, "UInt")
        || windowPid != Integer(parts[6])
        return false
    return !foreground || DllCall("User32\GetForegroundWindow", "Ptr") = hwnd
}

CTWorkerBirth(handle)
{
    times := Buffer(32, 0)
    if !DllCall("Kernel32\GetProcessTimes", "Ptr", handle, "Ptr", times.Ptr,
        "Ptr", times.Ptr + 8, "Ptr", times.Ptr + 16, "Ptr", times.Ptr + 24, "Int")
        throw Error("Trainer process identity unavailable.")
    return NumGet(times, 0, "Int64")
}

