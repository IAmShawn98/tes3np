; Launcher-owned Character Trainer library. The worker never writes this data.
; Native storage is the validated, byte-compatible ct-v1 library, not a script.
; All saves coordinate with launcher settings / portable backup / reset.

CTStoragePath(root)
{
    return root "\trainer\trainers-v1.txt"
}

CTStorageEmpty()
{
    return {Present: false, Text: "", Profiles: [], Toggle: "F8", Restart: "F9"}
}

CTStorageMissing(path)
{
    attributes := DllCall("Kernel32\GetFileAttributesW", "WStr", path, "UInt")
    failure := A_LastError
    if attributes != 0xFFFFFFFF
        return false
    if failure != 2 && failure != 3
        throw Error("Trainer data is unavailable.")
    return true
}

CTStorageReadHandle(handle)
{
    length := 0, read := 0
    if !DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &length, "Int")
        || length < 1 || length > 1300000
        throw Error("Invalid or oversized trainer library.")
    bytes := Buffer(length + 1, 0)
    if !DllCall("Kernel32\ReadFile", "Ptr", handle, "Ptr", bytes.Ptr, "UInt", length,
        "UInt*", &read, "Ptr", 0, "Int") || read != length
        throw Error("Trainer library read failed.")
    ; The canonical wire format uses ASCII; Unicode names and commands are hex.
    ; Reject embedded NUL, BOM, CRLF and lossy conversions, not silently repair.
    value := StrGet(bytes, length, "UTF-8")
    if StrLen(value) != length || RegExMatch(value, "[^\x09\x0A\x20-\x7E]")
        throw Error("Invalid trainer library encoding.")
    library := CTLibraryParse(value)
    library.Present := true, library.Text := value
    return library
}

CTStorageReadPath(path)
{
    handle := OpenLauncherPlainReadHandle(path)
    if handle = -1
        throw Error("Trainer library is not a regular readable file.")
    try return CTStorageReadHandle(handle)
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

CTStorageLoad(root := "")
{
    global AppDataDirectory
    root := root = "" ? AppDataDirectory : root
    if !LauncherPlainDirectoryPath(root)
        throw Error("Trainer data root is unavailable.")
    folder := root "\trainer"
    if CTStorageMissing(folder)
        return CTStorageEmpty()
    if !LauncherPlainDirectoryPath(folder)
        throw Error("Unsafe trainer data directory.")
    path := CTStoragePath(root)
    return CTStorageMissing(path) ? CTStorageEmpty() : CTStorageReadPath(path)
}

CTStorageSame(left, right)
{
    return left.Present = right.Present && left.Text == right.Text
}

; Exclusive creation, bounded canonical ASCII, durable flush and readback.
CTStorageWriteNew(path, value)
{
    SplitPath(path, , &folder)
    if !LauncherPlainDirectoryPath(folder)
        throw Error("Trainer staging directory is unavailable.")
    if StrLen(value) < 1 || StrLen(value) > 1300000 || RegExMatch(value, "[^\x09\x0A\x20-\x7E]")
        throw Error("Invalid trainer library bytes.")
    handle := DllCall("Kernel32\CreateFileW", "WStr", path, "UInt", 0x40000000,
        "UInt", 0, "Ptr", 0, "UInt", 1, "UInt", 0x00200000, "Ptr", 0, "Ptr")
    if handle = -1
        throw Error("Trainer staging file already exists or is unavailable.")
    try
    {
        bytes := Buffer(StrLen(value) + 1, 0), written := 0
        StrPut(value, bytes, "UTF-8")
        if !LauncherPlainFileHandle(handle)
            || !DllCall("Kernel32\WriteFile", "Ptr", handle, "Ptr", bytes.Ptr, "UInt", StrLen(value),
                "UInt*", &written, "Ptr", 0, "Int") || written != StrLen(value)
            || !DllCall("Kernel32\FlushFileBuffers", "Ptr", handle, "Int")
            throw Error("Trainer staging write failed.")
    }
    catch
    {
        ; Only the entry exclusively created above may be removed.
        DllCall("Kernel32\CloseHandle", "Ptr", handle), handle := -1
        try FileDelete(path)
        throw
    }
    finally
        if handle != -1
            DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

; The expected snapshot comes from the editor's original load, not a fresh
; read immediately before save. A stale draft must never overwrite another save.
CTStorageCommit(expected, profiles, toggle, restart, root := "")
{
    global AppDataDirectory, LauncherDataResetting
    root := root = "" ? AppDataDirectory : root
    data := CTLibraryFormat(profiles, toggle, restart)
    next := CTLibraryParse(data)
    next.Present := true, next.Text := data
    if LauncherDataResetting || !LauncherPlainDirectoryPath(root)
        throw Error("Trainer data cannot be changed now.")
    previous := Critical("On"), lease := 0, temporary := "", owned := false
    try
    {
        lease := TryLauncherSettingsLease(root "\settings.ini")
        if !lease || LauncherDataResetting
            throw Error("Launcher data is busy. Try again.")
        before := CTStorageLoad(root)
        if !CTStorageSame(before, expected)
            throw Error("Trainer library changed. Reopen the editor.")
        if before.Present && before.Text == data
            return next
        folder := root "\trainer"
        if CTStorageMissing(folder)
            ResourceEnsureDirectory(folder, true)
        path := CTStoragePath(root)
        temporary := path ".write-" NewLauncherFileId() ".tmp"
        CTStorageWriteNew(temporary, data), owned := true
        if CTStorageReadPath(temporary).Text != data || !CTStorageSame(CTStorageLoad(root), before)
            throw Error("Trainer library changed during save.")
        ; No replace flag for the first save: an unexpectedly appearing file
        ; is preserved. Like settings, the lease coordinates cooperating writers.
        if !DllCall("Kernel32\MoveFileExW", "WStr", temporary, "WStr", path,
            "UInt", before.Present ? 9 : 8, "Int")
            throw Error("Unable to publish trainer library.")
        owned := false
        if !CTStorageSame(CTStorageLoad(root), next)
            throw Error("Trainer save could not be verified. Reopen the editor.")
        return next
    }
    finally
    {
        if owned
            try CTStorageDiscardStage(temporary)
        if lease
            DllCall("Kernel32\CloseHandle", "Ptr", lease)
        Critical(previous)
    }
}

CTStorageDiscardStage(path)
{
    ; Do not remove a substituted linked entry.
    handle := OpenLauncherPlainReadHandle(path)
    if handle != -1
    {
        DllCall("Kernel32\CloseHandle", "Ptr", handle)
        FileDelete(path)
    }
}

CTStorageFind(snapshot, id)
{
    for index, record in snapshot.Profiles
        if record.Id = id
            return index
    return 0
}

CTStorageNextId(snapshot)
{
    next := 1
    for record in snapshot.Profiles
        next := Max(next, record.Id + 1)
    if next > 999999999
        throw Error("Trainer identity limit reached.")
    return next
}

CTStorageSaveRecord(snapshot, record, creating, root := "")
{
    next := snapshot.Profiles.Clone()
    if creating
    {
        if next.Length >= 20 || record.Id != CTStorageNextId(snapshot)
            throw Error("Invalid new trainer identity or trainer limit.")
        next.Push(record)
    }
    else
    {
        index := CTStorageFind(snapshot, record.Id)
        if !index
            throw Error("Trainer no longer exists.")
        next[index] := record
    }
    return CTStorageCommit(snapshot, next, snapshot.Toggle, snapshot.Restart, root)
}

; The controller must require explicit user confirmation and idle worker before
; requesting deletion. This boundary never arms or changes running input.
CTStorageDeleteRecord(snapshot, id, root := "")
{
    index := CTStorageFind(snapshot, id)
    if !index
        throw Error("Trainer no longer exists.")
    next := snapshot.Profiles.Clone()
    next.RemoveAt(index)
    return CTStorageCommit(snapshot, next, snapshot.Toggle, snapshot.Restart, root)
}

CTStorageSaveHotkeys(snapshot, toggle, restart, root := "")
{
    return CTStorageCommit(snapshot, snapshot.Profiles, toggle, restart, root)
}

; Explicit migration from a selected legacy ct-v1 library. Only an absent
; native library can receive it, even if an existing native library is empty.
; Keep source open denying write/delete through commit; no legacy file is edited.
CTStorageImportLibrary(source, expectedSource, root := "")
{
    global AppDataDirectory
    root := root = "" ? AppDataDirectory : root
    SplitPath(source, &name)
    if name != "trainers-v1.txt" || GetFullPath(source) = GetFullPath(CTStoragePath(root))
        throw Error("Select an existing Character Trainer library.")
    sourceHandle := OpenLauncherPlainReadHandle(source)
    if sourceHandle = -1
        throw Error("Invalid legacy trainer library.")
    try
    {
        original := CTStorageReadHandle(sourceHandle)
        if !CTStorageSame(original, expectedSource)
            throw Error("Legacy trainer library changed. Review it again.")
        target := CTStorageLoad(root)
        if target.Present
            throw Error("Native trainer library already exists. Nothing was imported.")
        imported := CTStorageCommit(target, original.Profiles, original.Toggle, original.Restart, root)
        if !CTStorageSame(imported, original)
            throw Error("Imported trainer library did not match the source.")
        return imported
    }
    finally DllCall("Kernel32\CloseHandle", "Ptr", sourceHandle)
}

; Backup runs while the same launcher settings lease is held. Include only the
; named library, never logs, runtime messages, private records or scripts.
CaptureNativeTrainerBackup(payload, root := "")
{
    global AppDataDirectory
    root := root = "" ? AppDataDirectory : root
    snapshot := CTStorageLoad(root)
    if !snapshot.Present
        return false
    ResourceEnsureDirectory(payload "\trainer", true)
    target := CTStoragePath(payload)
    CTStorageWriteNew(target, snapshot.Text)
    if !CTStorageSame(CTStorageReadPath(target), snapshot) || !CTStorageSame(CTStorageLoad(root), snapshot)
        throw Error("Trainer library changed during backup.")
    return true
}

; Backups made before native Trainer support have no attachment; retain any
; current library. An archive with a library must be validated before preview.
NormalizeNativeTrainerBackup(payload, normalized, root)
{
    incoming := CTStorageLoad(payload)
    if !incoming.Present
        return 0
    before := CTStorageLoad(root)
    ResourceEnsureDirectory(normalized "\trainer", true)
    target := CTStoragePath(normalized)
    CTStorageWriteNew(target, incoming.Text)
    if !CTStorageSame(CTStorageReadPath(target), incoming) || !CTStorageSame(CTStorageLoad(payload), incoming)
        throw Error("Trainer backup changed during restore preparation.")
    return {Before: before, Incoming: incoming}
}

; Older installations may have only the original single-trainer settings.ini.
; Convert the recognized keys only after the user chooses a trainer name and
; reviews the preview. Never copy other settings into the launcher or rewrite
; the legacy file. Invalid or ambiguous assignments require manual review.
CTLegacyQuickPlan(path)
{
    saved := IniRead(path, "Keys", "QuickPages", "")
    if saved != ""
        return ParseMacroQuickKeyPlan(saved)
    menu := IniRead(path, "Keys", "PotionMenu", "")
    fourth := IniRead(path, "Keys", "Potion4", ""), first := IniRead(path, "Keys", "Potion1", "")
    savedCount := IniRead(path, "Keys", "PotionCount", "")
    if savedCount != "" && !RegExMatch(savedCount, "^(10|[0-9])$")
        throw Error("Review the legacy Quick Key count.")
    offset := savedCount = "" && fourth != "" ? 1 : 0
    count := savedCount != "" ? Integer(savedCount) : (first != "" || fourth != "" ? 3 : 0)
    keys := ""
    Loop count
    {
        fallback := A_Index <= 3 ? String(A_Index + 1) : ""
        digit := IniRead(path, "Keys", "Potion" (A_Index + offset), fallback)
        if !RegExMatch(digit, "^[0-9]$") || InStr(keys, digit, true)
            throw Error("Review the legacy Quick Key assignments.")
        keys .= digit
    }
    if keys = ""
        return ParseMacroQuickKeyPlan("1|-,-,-")
    if menu = ""
        return ParseMacroQuickKeyPlan("1|-,-," keys)
    if !RegExMatch(menu, "^[0-9]$")
        throw Error("Review the legacy Quick Key page switch before importing.")
    return ParseMacroQuickKeyPlan("1|-," menu ",-|-,-," keys)
}

CTLegacySettingsRead(path, handle, name)
{
    size := 0
    if !CTNameValid(name) || !DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &size, "Int")
        || size < 1 || size > 1300000
        throw Error("Invalid legacy Trainer settings or name.")
    hash := SHA256File(path)
    if !RegExMatch(hash, "^[0-9a-f]{64}$")
        throw Error("Unable to verify legacy Trainer settings.")
    ; Require identifiable Trainer fields rather than converting arbitrary INIs.
    if IniRead(path, "Keys", "Fishing", "") = "" && IniRead(path, "Keys", "QuickPages", "") = ""
        && IniRead(path, "Keys", "Potion1", "") = "" && IniRead(path, "Keys", "Potion4", "") = ""
        && IniRead(path, "Sequence", "Preparation", "") = "" && IniRead(path, "Sequence", "Loop", "") = ""
        && IniRead(path, "Timing", "FishingSeconds", "") = ""
        throw Error("No recognized legacy Trainer settings were found.")
    key := IniRead(path, "Keys", "Fishing", "LCtrl")
    toggle := IniRead(path, "HotKeys", "FishingToggle", "F8")
    restart := IniRead(path, "HotKeys", "FishingRestart", "F9")
    plan := CTLegacyQuickPlan(path)
    prep := AFSequenceParse(IniRead(path, "Sequence", "Preparation", "camera,afk,quick,pole"))
    loopEvents := AFSequenceParse(IniRead(path, "Sequence", "Loop", "fish"))
    if !IsObject(plan) || !IsObject(prep) || !IsObject(loopEvents)
        throw Error("Review invalid legacy Trainer actions or Quick Keys.")
    timings := CTTimingDefaults()
    for item in [["FishingSeconds", 1, 120], ["FirstPotionMs", 0, 30000],
        ["PotionGapMs", 0, 10000], ["MaintenanceMinutes", 0, 1440]]
    {
        value := IniRead(path, "Timing", item[1], timings[item[1]])
        if !RegExMatch(value, "^\d{1,6}$") || Number(value) < item[2] || Number(value) > item[3]
            throw Error("Review invalid legacy Trainer timing.")
        timings[item[1]] := Integer(value)
    }
    record := CTRecord(1, name, key, plan, prep, loopEvents, timings)
    text := CTLibraryFormat([record], toggle, restart)
    if SHA256File(path) != hash
        throw Error("Legacy Trainer settings changed during preview.")
    return {SourceHash: hash, Text: text, Name: name, Library: CTLibraryParse(text)}
}

CTStoragePreviewLegacySettings(path, name)
{
    SplitPath(path, &filename)
    if filename != "settings.ini"
        throw Error("Select the original Trainer settings.ini.")
    handle := OpenLauncherPlainReadHandle(path)
    if handle = -1
        throw Error("Invalid legacy Trainer settings.")
    try return CTLegacySettingsRead(path, handle, name)
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

CTStorageImportLegacySettings(path, preview, root := "")
{
    global AppDataDirectory
    root := root = "" ? AppDataDirectory : root
    SplitPath(path, &filename)
    if filename != "settings.ini" || GetFullPath(path) = GetFullPath(root "\settings.ini")
        throw Error("Select the original Trainer settings.ini, not launcher settings.")
    handle := OpenLauncherPlainReadHandle(path)
    if handle = -1
        throw Error("Invalid legacy Trainer settings.")
    try
    {
        checked := CTLegacySettingsRead(path, handle, preview.Name)
        if checked.SourceHash != preview.SourceHash || !(checked.Text == preview.Text)
            throw Error("Legacy Trainer settings changed. Review them again.")
        target := CTStorageLoad(root)
        if target.Present
            throw Error("Native trainer library already exists. Nothing was imported.")
        library := checked.Library
        return CTStorageCommit(target, library.Profiles, library.Toggle, library.Restart, root)
    }
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}
