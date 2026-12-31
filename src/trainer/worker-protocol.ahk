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
    ; Start carries the canonical single-profile snapshot; other payloads
    ; are bounded progress or fixed prepared-state tokens. No command line,
    ; executable, configuration path or free-form recovery request.
    if kind == "start" || kind == "start-run"
    {
        if !id || StrLen(payload) > 1300000
            throw Error("Invalid Trainer start.")
        library := CTLibraryParse(payload)
        if library.Profiles.Length != 1 || library.Profiles[1].Id != id
            throw Error("Trainer snapshot identity mismatch.")
    }
    else if kind == "recover" || kind == "restore-prepared"
    {
        if !id
            throw Error("Missing Trainer continuation ID.")
        CTWorkerParseContinuation(payload)
    }
    else if kind == "progress"
    {
        if !id
            throw Error("Missing Trainer progress ID.")
        CTWorkerParseProgress(payload)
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
            case "armed", "stop", "stopped", "preparing", "running", "paused", "failed", "chat-pending", "resume", "defer":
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
    return ["start", "start-run", "stop", "shutdown", "lease", "resume", "defer", "restore-prepared"]
}

CTWorkerNotices()
{
    return ["ready", "armed", "stopped", "preparing", "running", "paused", "failed", "recover", "chat-pending", "progress"]
}


; Fixed numeric progress, not worker-supplied display text or commands.
CTWorkerParseProgress(payload)
{
    if !RegExMatch(payload, "^(prep|loop|idle|skip)\|([0-9]{1,3})\|([0-9]{1,3})\|([0-9]{1,3})\|([0-9]{1,7})\|([0-9]{1,8})\z", &m)
        throw Error("Malformed Trainer progress.")
    index := Integer(m[2]), done := Integer(m[3]), total := Integer(m[4])
    wait := Integer(m[5]), reboot := Integer(m[6])
    if index > total || done > total || total > 100 || (index && index != done + 1)
        || wait > 3600000 || reboot > 86400000
        throw Error("Invalid Trainer progress bounds.")
    if !(payload == m[1] "|" index "|" done "|" total "|" wait "|" reboot)
        throw Error("Noncanonical Trainer progress.")
    return {Mode: m[1], Index: index, Done: done, Total: total, WaitMs: wait, RebootMs: reboot}
}

; Fixed 58-character token: camera/pole bits followed by fourteen
; (blocked bit, three-digit scan-code or ---) slots. Private memory only.
; No paths, commands, arbitrary text, credentials or profile data.
CTWorkerContinuationRoles()
{
    return ["chat", "chatmode", "camera", "pole", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
}

CTWorkerParseContinuation(payload)
{
    if !RegExMatch(payload, "^[01]{2}(?:[01](?:[0-9A-F]{3}|---)){14}\z")
        throw Error("Invalid Trainer prepared continuation.")
    baseline := Map(), blocked := Map()
    for index, role in CTWorkerContinuationRoles()
    {
        pos := 3 + (index - 1) * 4, code := SubStr(payload, pos + 1, 3)
        baseline[role] := code = "---" ? "" : "sc" code
        if SubStr(payload, pos, 1) = "1"
            blocked[role] := true
    }
    return {Camera: SubStr(payload, 1, 1) = "1", Pole: SubStr(payload, 2, 1) = "1",
        Baseline: baseline, Blocked: blocked}
}
