; Shared launcher settings transaction used by every settings writer.

; Only cooperating writers are serialized. Reject a busy lease without
; waiting inside a GUI callback. A named kernel object disappears on exit.
LauncherSettingsLeaseName(path)
{
    normalized := StrLower(GetFullPath(path))
    ; A CRC bucket only names the exclusive lease; a collision conservatively
    ; blocks another writer rather than allowing it. It is not file identity.
    bytes := Buffer(StrPut(normalized, "UTF-16") * 2, 0)
    StrPut(normalized, bytes, "UTF-16")
    bucket := DllCall("ntdll\RtlComputeCrc32", "UInt", 0, "Ptr", bytes.Ptr, "UInt", bytes.Size, "UInt")
    return "Global\TES3NP.Settings." Format("{:08X}", bucket)
}

TryLauncherSettingsLease(path)
{
    name := LauncherSettingsLeaseName(path)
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

LauncherSettingsIdentity(path)
{
    attributes := DllCall("GetFileAttributesW", "Str", path, "UInt")
    failure := A_LastError
    if attributes = 0xFFFFFFFF
    {
        if failure = 2 || failure = 3
            return "absent"
        throw Error("Launcher settings attributes unavailable.")
    }
    if attributes & 0x410 || FileGetSize(path) > 4194304
        throw Error("Invalid or oversized launcher settings.")
    hash := SHA256File(path)
    if !RegExMatch(hash, "i)^[0-9a-f]{64}$")
        throw Error("Unable to verify launcher settings.")
    return hash
}

; All production settings.ini mutations enter this boundary. The callback
; receives only the unique sibling staging path and must not show UI or yield.
; An uncooperative external writer can still race the final OS replacement.
MutateLauncherSettings(action, path := "")
{
    global DataFile, LauncherDataResetting
    if LauncherDataResetting
        throw Error("Launcher data reset is in progress.")
    path := path = "" ? DataFile : path
    previous := Critical("On")
    lease := 0, temporary := "", owned := false
    try
    {
        lease := TryLauncherSettingsLease(path)
        if !lease
            throw Error("Launcher settings are busy. Try again.")
        SplitPath(path, , &folder)
        DirCreate(folder)
        before := LauncherSettingsIdentity(path)
        temporary := path ".write-" NewLauncherFileId() ".tmp"
        if FileExist(temporary)
            throw Error("Unexpected launcher settings staging path.")
        owned := true
        if before != "absent"
        {
            FileCopy(path, temporary, false)
            if LauncherSettingsIdentity(temporary) != before
                throw Error("Launcher settings changed during staging.")
        }
        result := action.Call(temporary)
        ; A delete of an absent key/file may legitimately have no effect.
        if !FileExist(temporary) && before = "absent"
        {
            if LauncherSettingsIdentity(path) != before
                throw Error("Launcher settings changed during the transaction.")
            return result
        }
        if LauncherSettingsIdentity(temporary) = "absent"
            throw Error("Launcher settings staging disappeared.")
        if LauncherSettingsIdentity(path) != before
            throw Error("Launcher settings changed during the transaction.")
        if !DllCall("MoveFileExW", "Str", temporary, "Str", path, "UInt", 9, "Int")
            throw Error("Unable to publish launcher settings.")
        owned := false
        return result
    }
    finally
    {
        if owned && FileExist(temporary)
            try FileDelete(temporary)
        if lease
            DllCall("CloseHandle", "Ptr", lease)
        Critical(previous)
    }
}

WriteLauncherSetting(value, section, key := unset)
{
    if IsSet(key)
        WriteLauncherSettings([[value, section, key]])
    else
        MutateLauncherSettings(StageLauncherSection.Bind(value, section))
}

StageLauncherSection(value, section, path)
{
    IniWrite(value, path, section)
    return true
}

DeleteLauncherSetting(section, key)
{
    MutateLauncherSettings(StageLauncherSettingDeletion.Bind(section, key))
}

StageLauncherSettingDeletion(section, key, path)
{
    IniDelete(path, section, key)
    return true
}

WriteLauncherSettings(entries, path := "")
{
    MutateLauncherSettings(WriteLauncherSettingsEntries.Bind(entries), path)
}

WriteLauncherSettingsEntries(entries, path)
{
    for entry in entries
        IniWrite(entry[1], path, entry[2], entry[3])
    return true
}
