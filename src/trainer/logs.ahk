; Launcher-owned log directory; the fixed worker will share this exact naming
; boundary. Only the three daily Trainer categories are cleared, never legacy
; extension logs, other launcher files, subdirectories or linked entries.

CTLogFolder(root := "", create := false)
{
    global AppDataDirectory
    root := root = "" ? AppDataDirectory : root
    if !LauncherPlainDirectoryPath(root)
        throw Error("Trainer data directory unavailable.")
    trainer := root "\trainer", folder := trainer "\logs"
    if create && CTStorageMissing(trainer)
        ResourceEnsureDirectory(trainer, true)
    if CTStorageMissing(trainer)
        return ""
    if !LauncherPlainDirectoryPath(trainer)
        throw Error("Unsafe Trainer data directory.")
    if create && CTStorageMissing(folder)
        ResourceEnsureDirectory(folder, true)
    if CTStorageMissing(folder)
        return ""
    if !LauncherPlainDirectoryPath(folder)
        throw Error("Unsafe Trainer log directory.")
    return folder
}

CTLogFileNameValid(name)
{
    return !!RegExMatch(name, "\ATrainer-(All|Activity|Error)-\d{4}-\d{2}-\d{2}\.log\z")
}

CTClearLogFiles(root := "")
{
    global AppDataDirectory, LauncherDataResetting
    root := root = "" ? AppDataDirectory : root
    if LauncherDataResetting || !LauncherPlainDirectoryPath(root)
        throw Error("Trainer logs cannot be changed now.")
    previous := Critical("On"), lease := 0
    try
    {
        lease := TryLauncherSettingsLease(root "\settings.ini")
        if !lease || LauncherDataResetting
            throw Error("Launcher data is busy.")
        folder := CTLogFolder(root)
        deleted := 0, failed := 0
        if folder = ""
            return {Deleted: deleted, Failed: failed}
        Loop Files folder "\Trainer-*.log", "F"
        {
            if !CTLogFileNameValid(A_LoopFileName)
                continue
            path := A_LoopFileFullPath
            try
            {
                handle := OpenLauncherPlainReadHandle(path)
                if handle = -1
                    throw Error("Unsafe Trainer log file.")
                DllCall("Kernel32\CloseHandle", "Ptr", handle)
                FileDelete(path)
                deleted += 1
            }
            catch
                failed += 1
        }
        return {Deleted: deleted, Failed: failed}
    }
    finally
    {
        if lease
            DllCall("Kernel32\CloseHandle", "Ptr", lease)
        Critical(previous)
    }
}

; Only authenticated lifecycle notices map to the closed diagnostic
; vocabulary. Launcher owns persistence; worker has no log path or writer.
CTAppendWorkerLog(code, root := "")
{
    global AppDataDirectory, LauncherDataResetting
    entry := CTWorkerLogEntry(code)
    root := root = "" ? AppDataDirectory : root
    if LauncherDataResetting || !LauncherPlainDirectoryPath(root)
        return false
    lease := 0
    try
    {
        lease := TryLauncherSettingsLease(root "\settings.ini")
        if !lease || LauncherDataResetting
            return false
        folder := CTLogFolder(root, true), stamp := A_Now
        date := FormatTime(stamp, "yyyy-MM-dd")
        line := FormatTime(stamp, "yyyy-MM-dd HH:mm:ss") " | " StrUpper(entry.Category) " | " entry.Message "`r`n"
        categories := ["All", entry.Category = "error" ? "Error" : "Activity"]
        for category in categories
            if !CTAppendLogLine(folder, category, date, line)
                return false
        return true
    }
    catch
        return false
    finally
    {
        if lease
            DllCall("Kernel32\CloseHandle", "Ptr", lease)
    }
}

CTAppendLogLine(folder, category, date, line)
{
    ; Private helper: caller constructs the line exclusively from fixed text.
    name := "Trainer-" category "-" date ".log"
    if !CTLogFileNameValid(name) || !LauncherPlainDirectoryPath(folder)
        return false
    handle := DllCall("Kernel32\CreateFileW", "WStr", folder "\" name,
        "UInt", 0x84, "UInt", 1, "Ptr", 0, "UInt", 4, "UInt", 0x00200000, "Ptr", 0, "Ptr")
    if handle = -1
        return false
    try
    {
        if !LauncherPlainFileHandle(handle)
            return false
        size := StrPut(line, "UTF-8"), bytes := Buffer(size, 0), wrote := 0
        StrPut(line, bytes, "UTF-8")
        return DllCall("Kernel32\WriteFile", "Ptr", handle, "Ptr", bytes, "UInt", size - 1,
            "UInt*", &wrote, "Ptr", 0, "Int") && wrote = size - 1
    }
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}
