; Internal fixed-worker protocol, not an extension SDK or a public interface.
; These codecs have no side effects. Transport must authenticate both process
; handles, their creation times, and the session before accepting a message.
; A session is never reused across a game lifetime or launcher restart.

CTWorkerIdentity(session, launcherPid, launcherBirth, workerPid, workerBirth, gamePid, gameBirth, hwnd)
{
    if !RegExMatch(session, "^[0-9A-F]{32}\z")
        throw Error("Invalid Trainer session.")
    for pid in [launcherPid, workerPid, gamePid]
        if !RegExMatch(String(pid), "^[1-9][0-9]{0,9}\z") || pid > 4294967295
            throw Error("Invalid Trainer process identity.")
    if launcherPid = workerPid || launcherPid = gamePid || workerPid = gamePid
        throw Error("Trainer process identities overlap.")
    for birth in [launcherBirth, workerBirth, gameBirth, hwnd]
        if !RegExMatch(String(birth), "^[1-9][0-9]{0,18}\z") || StrLen(String(birth)) = 19 && StrCompare(String(birth), "9223372036854775807") > 0
            throw Error("Invalid Trainer lifetime identity.")
    return session "|" launcherPid "|" launcherBirth "|" workerPid "|" workerBirth "|" gamePid "|" gameBirth "|" hwnd
}

CTWorkerFrame(identity, serial, kind, id := 0, payload := "")
{
    parts := StrSplit(identity, "|")
    if parts.Length != 8 || !(CTWorkerIdentity(parts*) == identity)
        throw Error("Invalid Trainer identity.")
    if !RegExMatch(String(serial), "^[1-9][0-9]{0,8}\z") || !RegExMatch(String(id), "^(0|[1-9][0-9]{0,8})\z")
        throw Error("Invalid Trainer message number.")
    ; Only start carries a canonical, single-profile snapshot. No command
    ; line, executable, configuration path or free-form recovery request.
    if kind == "start"
    {
        if !id || StrLen(payload) > 1300000
            throw Error("Invalid Trainer start.")
        library := CTLibraryParse(payload)
        if library.Profiles.Length != 1 || library.Profiles[1].Id != id
            throw Error("Trainer snapshot identity mismatch.")
    }
    else
    {
        if payload != ""
            throw Error("Unexpected Trainer payload.")
        switch kind
        {
            case "ready", "shutdown", "lease":
                if id
                    throw Error("Unexpected Trainer ID.")
            case "armed", "stop", "stopped", "running", "paused", "failed", "recover", "chat-pending":
                if !id
                    throw Error("Missing Trainer ID.")
            default: throw Error("Unknown Trainer message.")
        }
    }
    return "ct-worker-v1|" identity "|" serial "|" kind "|" id "`n" payload
}

CTWorkerParseFrame(value, identity, nextSerial, allowed)
{
    if Type(value) != "String" || StrLen(value) > 1300256
        throw Error("Trainer message exceeds its bound.")
    pos := InStr(value, "`n")
    if !pos || pos > 256
        throw Error("Invalid Trainer header.")
    fields := StrSplit(SubStr(value, 1, pos - 1), "|")
    if fields.Length != 12 || !(fields[1] == "ct-worker-v1")
        throw Error("Invalid Trainer message format.")
    actual := ""
    Loop 8
        actual .= (A_Index = 1 ? "" : "|") fields[A_Index + 1]
    if !(actual == identity) || !(fields[10] == String(nextSerial))
        throw Error("Stale or foreign Trainer message.")
    kind := fields[11], id := fields[12], payload := SubStr(value, pos + 1)
    accepted := false
    for item in allowed
        if item == kind
            accepted := true
    if !accepted || !(CTWorkerFrame(actual, fields[10], kind, id, payload) == value)
        throw Error("Invalid Trainer message direction or encoding.")
    return {Serial: Integer(fields[10]), Kind: kind, Id: Integer(id), Payload: payload}
}

CTWorkerHostCommands()
{
    return ["start", "stop", "shutdown", "lease"]
}

CTWorkerNotices()
{
    return ["ready", "armed", "stopped", "running", "paused", "failed", "recover", "chat-pending"]
}
