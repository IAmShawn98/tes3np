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
