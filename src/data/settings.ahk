; Profile persistence, shared executable settings and Windows password protection.

; Morrowind playable races in alphabetical order. Empty means an existing
; character has not chosen its race and keeps the original icon.
CharacterSpeciesOptions()
{
    return ["Argonian", "Breton", "Dark Elf", "High Elf", "Imperial",
        "Khajiit", "Nord", "Orc", "Redguard", "Wood Elf"]
}

NormalizeCharacterSpecies(value)
{
    value := Trim(value)
    for species in CharacterSpeciesOptions()
        if StrLower(species) = StrLower(value)
            return species
    return ""
}

; Custom portraits are private per-character images outside the install tree.
; Persist only a generated basename (never an arbitrary user-selected path).
NormalizeCustomPortraitFile(value)
{
    value := Trim(value)
    return RegExMatch(value, "i)^[0-9a-f]{32}\.(png|jpg|jpeg|bmp)$") ? StrLower(value) : ""
}

GetCustomPortraitPath(filename)
{
    filename := NormalizeCustomPortraitFile(filename)
    return filename = "" ? "" : AppDataDirectory "\portraits\" filename
}

LoadProfiles()
{
    global Profiles, DataFile, SelectedProfile, MaxCharacters
    global LoadedProfileRevision, LoadedProfilePath
    previous := Critical("On")
    priorProfiles := Profiles, priorSelection := SelectedProfile
    try
    {
        sourceIdentity := LauncherSettingsIdentity(DataFile)
        revision := ReadProfileSettingsRevision(DataFile, MaxCharacters)
        Profiles := []
        savedCount := IniRead(DataFile, "Profiles", "Count", "0")
        count := RegExMatch(savedCount, "^\d{1,6}$") ? Min(MaxCharacters, Integer(savedCount)) : 0
        saved := IniRead(DataFile, "Profiles", "Selected", "0")
        savedSlot := RegExMatch(saved, "^\d{1,6}$") ? Integer(saved) : 0
        SelectedProfile := 0
        Loop count
        {
            section := "Character" A_Index
            SetInterfaceLoadingText("Reading character " A_Index "...")
            name := IniRead(DataFile, section, "Name", "")
            encrypted := IniRead(DataFile, section, "Password", "")
            password := "", unreadable := ""
            if encrypted != ""
            {
                try password := ProtectPassword(encrypted, false)
                catch
                    unreadable := encrypted
            }
            if name != ""
            {
                Profiles.Push({Name: name, Password: password, UnreadablePassword: unreadable,
                    Species: NormalizeCharacterSpecies(IniRead(DataFile, section, "Species", "")),
                    PortraitFile: NormalizeCustomPortraitFile(IniRead(DataFile, section, "PortraitFile", "")),
                    UsernameDelay: ReadProfileDelay(section, "Username", AppConfig.UsernameDelay),
                    PasswordDelay: ReadProfileDelay(section, "PasswordDelay", AppConfig.PasswordDelay, "Password"),
                    LoadDelay: ReadProfileDelay(section, "Load", AppConfig.LoadDelay),
                    AutoReconnect: IniRead(DataFile, section, "AutoReconnect", "0") = "1"})
                if A_Index = savedSlot
                    SelectedProfile := Profiles.Length
            }
        }
        if !(revision == ReadProfileSettingsRevision(DataFile, MaxCharacters))
            || LauncherSettingsIdentity(DataFile) != sourceIdentity
            throw Error("Character settings changed during loading.")
        LoadedProfilePath := GetFullPath(DataFile)
        LoadedProfileRevision := revision
        ; Migrate older lists without a favorite to their first character.
        ; Write only the selection here: the launcher menu may not exist yet
        ; during startup, so SaveDefaultProfile() must not run at this point.
        if Profiles.Length && !SelectedProfile
        {
            SelectedProfile := 1
            if count = Profiles.Length
                try CommitProfileSelection(SelectedProfile)
        }
    }
    catch
    {
        Profiles := priorProfiles
        SelectedProfile := priorSelection
        throw
    }
    finally Critical(previous)
}

ReadProfileDelay(section, key, fallback, legacyKey := "")
{
    global DataFile
    legacyKey := legacyKey = "" ? key : legacyKey
    value := IniRead(DataFile, section, key, "")
    if value = ""
        value := IniRead(DataFile, "Timing", legacyKey, fallback)
    if !RegExMatch(value, "^\d+$")
        return fallback
    digits := LTrim(value, "0")
    return StrLen(digits) > 3 ? 300 : Max(1, Min(300, Integer("0" digits)))
}

ProfileHasUnreadablePassword(profile)
{
    return profile.HasOwnProp("UnreadablePassword") && profile.UnreadablePassword != ""
}

ProfilePasswordForSave(profile)
{
    if ProfileHasUnreadablePassword(profile) && profile.Password = ""
        return profile.UnreadablePassword
    return ProtectPassword(profile.Password)
}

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
    global DataFile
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

; Bind in-memory profile edits to the last observed profile generation,
; not unrelated keys such as update receipts or Expansion metadata.
ReadProfileSettingsRevision(path, maximum)
{
    revision := ""
    sections := ["Profiles", "Timing"]
    Loop maximum
        sections.Push("Character" A_Index)
    for section in sections
    {
        value := ""
        try value := IniRead(path, section)
        revision .= StrLen(value) ":" value
    }
    return revision
}

AssertProfileSettingsRevision(path, maximum)
{
    global LoadedProfilePath, LoadedProfileRevision, DataFile
    if LoadedProfilePath = GetFullPath(DataFile)
    {
        if !(ReadProfileSettingsRevision(path, maximum) == LoadedProfileRevision)
            throw Error("Saved characters changed. Reopen the Character Book and try again.")
    }
    else if IniRead(path, "Profiles", "Count", "0") != "0"
        throw Error("Saved characters must be loaded before saving.")
}

SaveProfiles()
{
    global Profiles, SelectedProfile, MaxCharacters, DataFile, LoadedProfilePath, LoadedProfileRevision
    SetInterfaceLoadingText("Saving character settings...")
    previous := Critical("On")
    try
    {
        LoadedProfileRevision := MutateLauncherSettings(StageCharacterProfiles.Bind(Profiles, SelectedProfile, MaxCharacters))
        LoadedProfilePath := GetFullPath(DataFile)
    }
    finally Critical(previous)
}

StageCharacterProfiles(profiles, selected, maximum, temporary)
{
    AssertProfileSettingsRevision(temporary, maximum)
    IniWrite(profiles.Length, temporary, "Profiles", "Count")
    IniWrite(selected, temporary, "Profiles", "Selected")
    for index, profile in profiles
    {
        section := "Character" index
        IniWrite(profile.Name, temporary, section, "Name")
        IniWrite(NormalizeCharacterSpecies(profile.Species), temporary, section, "Species")
        IniWrite(NormalizeCustomPortraitFile(profile.PortraitFile), temporary, section, "PortraitFile")
        IniWrite(ProfilePasswordForSave(profile), temporary, section, "Password")
        IniWrite(profile.AutoReconnect ? "1" : "0", temporary, section, "AutoReconnect")
        for key in ["Executable", "UseExpansionPack"]
            try IniDelete(temporary, section, key)
        IniWrite(profile.UsernameDelay, temporary, section, "Username")
        IniWrite(profile.PasswordDelay, temporary, section, "PasswordDelay")
        IniWrite(profile.LoadDelay, temporary, section, "Load")
    }
    Loop maximum - profiles.Length
        try IniDelete(temporary, "Character" (profiles.Length + A_Index))
    return ReadProfileSettingsRevision(temporary, maximum)
}

SaveDefaultProfile(index)
{
    global SelectedProfile
    previous := Critical("On")
    try
    {
        CommitProfileSelection(index)
        SelectedProfile := index
    }
    finally Critical(previous)
    UpdateCharacterMenuLabel()
}

CommitProfileSelection(index)
{
    global MaxCharacters, DataFile, LoadedProfilePath, LoadedProfileRevision
    previous := Critical("On")
    try
    {
        LoadedProfileRevision := MutateLauncherSettings(StageProfileSelection.Bind(index, MaxCharacters))
        LoadedProfilePath := GetFullPath(DataFile)
    }
    finally Critical(previous)
}

StageProfileSelection(index, maximum, temporary)
{
    AssertProfileSettingsRevision(temporary, maximum)
    IniWrite(index, temporary, "Profiles", "Selected")
    return ReadProfileSettingsRevision(temporary, maximum)
}

GetSharedExecutable(&expectation)
{
    expectation := 0
    global DataFile
    mode := IniRead(DataFile, "Launch", "ClientMode", "Bundled")
    if mode = "CustomOverrides"
        return GetMergedCustomClientExecutable(&expectation)
    if mode = "CustomExe"
    {
        source := Trim(IniRead(DataFile, "Launch", "CustomExecutable", ""))
        return source = "" ? "" : GetManagedCustomClientExecutable(source, &expectation)
    }
    if mode = "CustomRuntime" || mode = "Custom"
        return Trim(IniRead(DataFile, "Launch", "CustomExecutable", ""))
    return A_ScriptDir "\client\tes3mp.exe"
}

ProtectPassword(value, encrypt := true)
{
    ; Windows DPAPI ties saved secrets to the current Windows account.
    if encrypt
    {
        size := StrPut(value, "UTF-8")
        bytes := Buffer(size)
        StrPut(value, bytes, "UTF-8")
    }
    else
    {
        if !RegExMatch(value, "^(?:[0-9A-Fa-f]{2})+$")
            throw Error("Invalid encrypted password")
        size := StrLen(value) // 2
        bytes := Buffer(size)
        Loop size
            NumPut("UChar", Integer("0x" SubStr(value, A_Index * 2 - 1, 2)), bytes, A_Index - 1)
    }
    input := Buffer(A_PtrSize * 2, 0)
    output := Buffer(A_PtrSize * 2, 0)
    NumPut("UInt", size, input)
    NumPut("Ptr", bytes.Ptr, input, A_PtrSize)
    functionName := encrypt ? "CryptProtectData" : "CryptUnprotectData"
    if !DllCall("Crypt32\" functionName, "Ptr", input, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 1, "Ptr", output)
        throw Error("Password encryption failed")
    data := NumGet(output, A_PtrSize, "Ptr")
    try
    {
        if !encrypt
            return StrGet(data, "UTF-8")
        result := ""
        Loop NumGet(output, 0, "UInt")
            result .= Format("{:02X}", NumGet(data, A_Index - 1, "UChar"))
        return result
    }
    finally DllCall("LocalFree", "Ptr", data)
}

NewCharacterProfile()
{
    return {Name: "", Password: "", Species: "", PortraitFile: "", UsernameDelay: AppConfig.UsernameDelay,
        PasswordDelay: AppConfig.PasswordDelay, LoadDelay: AppConfig.LoadDelay, AutoReconnect: false}
}

NewLauncherFileId()
{
    uuid := Buffer(16, 0)
    if DllCall("ole32\CoCreateGuid", "Ptr", uuid, "Int") != 0
        throw Error("Could not allocate a unique file identifier.")
    id := ""
    Loop 16
        id .= Format("{:02x}", NumGet(uuid, A_Index - 1, "UChar"))
    return id
}
