; Launcher logging, log retention, and diagnostic privacy.

global LauncherLogFile := AppDataDirectory "\launcher.log"

GetDiagnosticLogNames()
{
    return ["launcher.log", "chat-host.log", "patch-all.log",
        "patch-errors.log", "render-errors.log"]
}

; Diagnostic mutations stay inside the launcher-owned root. Native handles
; refuse links and deny competing writes/deletion while reading a snapshot.
DiagnosticParentPlain(path)
{
    global AppDataDirectory
    SplitPath(path, &leaf, &parent)
    return leaf != "" && GetFullPath(path) == path
        && StrLower(parent) = StrLower(AppDataDirectory)
        && LauncherPlainDirectoryPath(parent)
}

DiagnosticFileStamp(handle)
{
    info := Buffer(52, 0)
    if !DllCall("Kernel32\GetFileInformationByHandle", "Ptr", handle, "Ptr", info, "Int")
        || (NumGet(info, 0, "UInt") & 0x410) || NumGet(info, 40, "UInt") != 1
        throw Error("Diagnostic file identity unavailable.")
    ; Volume, file index, creation/write times and size; reads may change access time.
    return NumGet(info, 28, "UInt") ":" NumGet(info, 44, "UInt") ":" NumGet(info, 48, "UInt")
        . ":" NumGet(info, 4, "Int64") ":" NumGet(info, 20, "Int64")
        . ":" NumGet(info, 32, "UInt") ":" NumGet(info, 36, "UInt")
}

DiagnosticReadBytes(handle, offset, length)
{
    if length < 0 || length > 4 * 1024 * 1024
        throw Error("Diagnostic read exceeds bounded budget.")
    bytes := Buffer(length + 1, 0), got := 0
    if !DllCall("Kernel32\SetFilePointerEx", "Ptr", handle, "Int64", offset, "Ptr", 0, "UInt", 0, "Int")
        || (length && (!DllCall("Kernel32\ReadFile", "Ptr", handle, "Ptr", bytes.Ptr, "UInt", length,
            "UInt*", &got, "Ptr", 0, "Int") || got != length))
        throw Error("Diagnostic read did not complete.")
    return bytes
}

DiagnosticDecodeUtf8(bytes, offset, length)
{
    if length >= 3 && NumGet(bytes, offset, "UChar") = 0xEF
        && NumGet(bytes, offset + 1, "UChar") = 0xBB && NumGet(bytes, offset + 2, "UChar") = 0xBF
        offset += 3, length -= 3
    if !length
        return ""
    ; Do not rewrite invalid UTF-8 or embedded NUL as lossy replacement text.
    if DllCall("msvcrt\memchr", "Ptr", bytes.Ptr + offset, "Int", 0, "UPtr", length, "Cdecl Ptr")
        throw Error("Invalid diagnostic text.")
    chars := DllCall("Kernel32\MultiByteToWideChar", "UInt", 65001, "UInt", 8,
        "Ptr", bytes.Ptr + offset, "Int", length, "Ptr", 0, "Int", 0, "Int")
    if !chars
        throw Error("Invalid diagnostic UTF-8.")
    wide := Buffer((chars + 1) * 2, 0)
    if DllCall("Kernel32\MultiByteToWideChar", "UInt", 65001, "UInt", 8,
        "Ptr", bytes.Ptr + offset, "Int", length, "Ptr", wide.Ptr, "Int", chars, "Int") != chars
        throw Error("Diagnostic decoding failed.")
    return StrGet(wide, chars, "UTF-16")
}

; A missing leaf is distinct from an inaccessible or redirected path.
DiagnosticSnapshot(path, limit, tail := false, threshold := 0)
{
    if !DiagnosticParentPlain(path)
        throw Error("Diagnostic parent unavailable.")
    attributes := DllCall("Kernel32\GetFileAttributesW", "WStr", path, "UInt")
    if attributes = 0xFFFFFFFF
    {
        if A_LastError = 2
            return {Absent: true}
        throw Error("Diagnostic attributes unavailable.")
    }
    handle := OpenLauncherPlainReadHandle(path)
    if handle = -1
        throw Error("Diagnostic file busy or not plain.")
    try
    {
        stamp := DiagnosticFileStamp(handle), length := 0
        if !DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &length, "Int")
            throw Error("Diagnostic length unavailable.")
        if threshold && length <= threshold
            return {Absent: false, Small: true}
        if !tail && length > limit
            throw Error("Diagnostic migration size limit exceeded.")
        offset := tail ? Max(0, length - limit - 1) : 0
        count := length - offset
        bytes := DiagnosticReadBytes(handle, offset, count)
        start := 0
        if tail && length > limit
        {
            ; A bounded search avoids scanning an arbitrarily long partial event.
            boundary := DllCall("msvcrt\memchr", "Ptr", bytes.Ptr, "Int", 10, "UPtr", count, "Cdecl Ptr")
            if !boundary
                throw Error("No complete diagnostic line in bounded tail.")
            start := boundary - bytes.Ptr + 1
        }
        text := DiagnosticDecodeUtf8(bytes, start, count - start)
        if DiagnosticFileStamp(handle) != stamp
            throw Error("Diagnostic file changed while reading.")
        return {Absent: false, Small: false, Stamp: stamp, Text: text, Bytes: bytes, Count: count, Limit: limit, Tail: tail}
    }
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

DiagnosticWriteUtf8(handle, text, bom := false)
{
    count := StrPut(text, "UTF-8"), prefix := bom ? 3 : 0
    bytes := Buffer(count + prefix, 0), written := 0
    if bom
        NumPut("UChar", 0xEF, "UChar", 0xBB, "UChar", 0xBF, bytes)
    StrPut(text, bytes.Ptr + prefix, count, "UTF-8")
    length := count - 1 + prefix
    if length && (!DllCall("Kernel32\WriteFile", "Ptr", handle, "Ptr", bytes.Ptr, "UInt", length,
        "UInt*", &written, "Ptr", 0, "Int") || written != length)
        throw Error("Diagnostic write incomplete.")
}

DiagnosticStampMatches(path, stamp)
{
    if !DiagnosticParentPlain(path)
        return false
    handle := OpenLauncherPlainReadHandle(path)
    if handle = -1
        return false
    try return DiagnosticFileStamp(handle) = stamp
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

DiagnosticReplaceSnapshot(path, before, text, testBeforeCommit := 0)
{
    if !DiagnosticParentPlain(path)
        throw Error("Diagnostic parent unavailable.")
    stage := path ".write-" NewLauncherFileId() ".tmp"
    handle := DllCall("Kernel32\CreateFileW", "WStr", stage, "UInt", 0x40000000,
        "UInt", 0, "Ptr", 0, "UInt", 1, "UInt", 0x00200000, "Ptr", 0, "Ptr")
    if handle = -1
        throw Error("Diagnostic staging unavailable.")
    stamp := "", published := false
    try
    {
        try
        {
            if !LauncherPlainFileHandle(handle)
                throw Error("Diagnostic staging is not plain.")
            DiagnosticWriteUtf8(handle, text, true)
            if !DllCall("Kernel32\FlushFileBuffers", "Ptr", handle)
                throw Error("Diagnostic stage flush failed.")
        }
        finally
        {
            ; Capture only the identity of the file we actually opened.
            try stamp := DiagnosticFileStamp(handle)
            finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
        }
        if IsObject(testBeforeCommit)
            testBeforeCommit.Call()
        staged := DiagnosticSnapshot(stage, 4 * 1024 * 1024)
        current := DiagnosticSnapshot(path, before.Limit, before.Tail)
        if staged.Absent || staged.Stamp != stamp || !(staged.Text == text)
            || current.Absent || current.Stamp != before.Stamp || current.Count != before.Count
            || DllCall("ntdll\RtlCompareMemory", "Ptr", current.Bytes.Ptr, "Ptr", before.Bytes.Ptr,
                "UPtr", before.Count, "UPtr") != before.Count
            throw Error("Diagnostic snapshot or stage changed.")
        if !DiagnosticStampMatches(stage, stamp) || !DiagnosticStampMatches(path, before.Stamp)
            throw Error("Diagnostic identity changed before replacement.")
        ; Immediately replace. Noncooperating writers can still race this OS boundary.
        if !DllCall("Kernel32\MoveFileExW", "WStr", stage, "WStr", path, "UInt", 9, "Int")
            throw Error("Diagnostic replacement failed.")
        published := true
        return true
    }
    finally
    {
        if !published && stamp != ""
            try
            {
                if DiagnosticStampMatches(stage, stamp)
                    FileDelete(stage)
            }
    }
}

; The first startup event precedes the legacy scrub. Never append through a
; reparse or hard-link entry; write via the checked append-only handle.
AppendOwnedDiagnostic(path, text, separatePrevious := false)
{
    global AppDataDirectory, LauncherDataResetting
    if LauncherDataResetting
        return false
    SplitPath(AppDataDirectory, , &parent)
    if !LauncherPlainDirectoryPath(parent)
        return false
    if !DirExist(AppDataDirectory)
        DllCall("Kernel32\CreateDirectoryW", "WStr", AppDataDirectory, "Ptr", 0)
    if !DiagnosticParentPlain(path)
        return false
    handle := DllCall("Kernel32\CreateFileW", "WStr", path, "UInt", 0x80000004,
        "UInt", 1, "Ptr", 0, "UInt", 4, "UInt", 0x00200000, "Ptr", 0, "Ptr")
    if handle = -1
        return false
    try
    {
        length := 0
        if !LauncherPlainFileHandle(handle)
            || !DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &length, "Int")
            return false
        if separatePrevious && length > 0
        {
            last := NumGet(DiagnosticReadBytes(handle, length - 1, 1), 0, "UChar")
            if last != 10 && last != 13
                text := "`n" text
        }
        if !DllCall("Kernel32\SetFilePointerEx", "Ptr", handle, "Int64", 0, "Ptr", 0, "UInt", 2, "Int")
            return false
        DiagnosticWriteUtf8(handle, text, !length)
        return true
    }
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

ReadBugReportLog()
{
    global AppDataDirectory
    ; Keep the existing report attachment budget. Reserve a tail for each
    ; supplemental log and give the remaining space to the launcher log.
    report := ""
    for filename in GetDiagnosticLogNames()
    {
        if filename = "launcher.log"
            continue
        content := ReadBugReportDiagnosticTail(AppDataDirectory "\" filename, 16 * 1024)
        if content != ""
            report .= "`n`n===== " filename " =====`n" content
    }
    launcherHeader := "===== launcher.log =====`n"
    launcherBudget := 96 * 1024 - (StrPut(launcherHeader report, "UTF-8") - 1)
    launcher := ReadBugReportDiagnosticTail(AppDataDirectory "\launcher.log", launcherBudget)
    return launcher = "" ? LTrim(report, "`n") : launcherHeader launcher report
}

ReadBugReportDiagnosticTail(path, byteLimit)
{
    if byteLimit <= 0
        return ""
    try
    {
        snapshot := DiagnosticSnapshot(path, byteLimit, true)
        if snapshot.Absent
            return ""
        content := SanitizeDiagnosticText(snapshot.Text)
    }
    catch
        return ""

    if StrPut(content, "UTF-8") - 1 <= byteLimit
        return content
    ; The sanitizer can insert spaces around separators. Cap the resulting
    ; attachment by UTF-8 bytes while keeping the newest complete lines.
    lines := StrSplit(content, "`n")
    tail := ""
    Loop lines.Length
    {
        line := lines[lines.Length - A_Index + 1]
        length := StrPut(line, "UTF-8") - 1 + (tail = "" ? 0 : 1)
        if length > byteLimit
            break
        tail := line (tail = "" ? "" : "`n" tail)
        byteLimit -= length
    }
    return tail
}

TrimStoredDiagnosticLogs()
{
    for filename in GetDiagnosticLogNames()
        TrimDiagnosticLog(AppDataDirectory "\" filename)
}

LogLauncherEvent(message)
{
    global LauncherLogFile, LauncherDataResetting
    if LauncherDataResetting
        return
    static firstWriteChecked := false
    try
    {
        safe := SanitizeDiagnosticText(message)
        if safe = ""
            return
        if AppendOwnedDiagnostic(LauncherLogFile,
            FormatTime(, "yyyy-MM-dd HH:mm:ss") " | " StrReplace(StrReplace(safe, "`r", " "), "`n", " ") "`n",
            !firstWriteChecked)
        {
            firstWriteChecked := true
            TrimDiagnosticLog(LauncherLogFile)
        }
    }
}

; Keep recent complete UTF-8 events in the same file used by Copy Logs.
TrimDiagnosticLog(path)
{
    try
    {
        snapshot := DiagnosticSnapshot(path, 1024 * 1024, true, 2 * 1024 * 1024)
        if snapshot.Absent || snapshot.Small
            return false
        return DiagnosticReplaceSnapshot(path, snapshot, snapshot.Text)
    }
    catch
        return false
}

SanitizeDiagnosticText(text)
{
    ; Shareable diagnostics keep event context but never expose private values.
    ; Older placeholder-style entries are also cleaned up when copied or migrated.
    global Profiles
    windowsUser := EnvGet("USERNAME")
    ; Repair older migration boundaries where the next timestamp was joined
    ; directly after a completed log sentence, before filtering or exporting.
    text := RegExReplace(text, "\.(?=\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} \| )", ".`n")
    text := RegExReplace(text, "i)\[(?:credential|user|identity|secret|url|path|network path|email|IP|identifier|Discord ID) omitted\]", "")
    for profile in Profiles
    {
        if IsObject(profile) && profile.HasOwnProp("Password") && profile.Password != ""
            text := StrReplace(text, profile.Password, "", false)
    }
    clean := ""
    for line in StrSplit(text, "`n", "`r")
    {
        outputLine := ""
        for item in StrSplit(line, "|")
        {
            item := Trim(item)
            ; Clear older privacy notes when migrating existing diagnostics.
            item := StrReplace(item, "Executable path omitted.", "")
            item := StrReplace(item, "Password value not logged.", "")
            item := StrReplace(item, "; local Windows event description omitted for privacy.", ".")
            ; Drop complete private identity/credential fields, including labels.
            item := RegExReplace(item, "i)\b(?:Account|User|Windows\s+User(?:name)?|Password|Token|Secret|Authorization|Cookie|Api[-_]?Key)\s*[:=].*$", "")
            item := RegExReplace(item, "i)%(?:LOCALAPPDATA|APPDATA|USERPROFILE)%(?:[\\/].*)?$", "")
            item := RegExReplace(item, "i)\b(?:https?|wss?)://\S+", "")
            item := RegExReplace(item, "i)\b[A-Z]:[\\/].*$", "")
            item := RegExReplace(item, "\\\\.*$", "")
            item := RegExReplace(item, "i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b", "")
            item := RegExReplace(item, "\b(?:\d{1,3}\.){3}\d{1,3}\b", "")
            item := RegExReplace(item, "\b\d{16,21}\b", "")
            ; Remove a standalone Windows account name in non-character fields.
            ; The "Character:" field is public gameplay information.
            if StrLen(windowsUser) >= 3 && !RegExMatch(item, "i)^Character\s*:")
                item := RegExReplace(item, "i)(?<![\p{L}\p{N}_])\Q" windowsUser "\E(?![\p{L}\p{N}_])", "")
            item := RegExReplace(item, "[ \t]{2,}", " ")
            ; A removed value should not leave "Path:", "URL:", or extra pipes.
            item := RegExReplace(item, "i)\b(?:Executable(?:\s+path)?|Source\s+path|Destination|Install|Stage|Path|Folder|File|URL|Mail|Email)\s*[:=]\s*$", "")
            item := Trim(item, " `t:=")
            if item != ""
                outputLine .= (outputLine = "" ? "" : " | ") item
        }
        if outputLine != ""
            clean .= (clean = "" ? "" : "`n") outputLine
    }
    return clean
}

; Scrub older shareable diagnostics in place, keeping private app data separate.
SanitizeExistingDiagnosticLogs()
{
    global AppDataDirectory, DataFile
    if IniRead(DataFile, "Diagnostics", "PrivacyScrubVersion", "") = "4"
        return
    complete := true
    filenames := GetDiagnosticLogNames()
    ; The legacy crash-query output needs privacy cleanup alongside the logs.
    filenames.Push("tes3mp-crash-query.txt")
    for filename in filenames
    {
        path := AppDataDirectory "\" filename
        try
        {
            snapshot := DiagnosticSnapshot(path, 4 * 1024 * 1024)
            if snapshot.Absent
                continue
            original := snapshot.Text
            safe := SanitizeDiagnosticText(original)
            ; Persist a final event boundary for subsequent appends.
            if safe != ""
                safe := RTrim(safe, "`r`n") "`n"
            if original != safe
                DiagnosticReplaceSnapshot(path, snapshot, safe)
            else if !DiagnosticStampMatches(path, snapshot.Stamp)
                throw Error("Diagnostic snapshot changed.")
        }
        catch
            complete := false
    }
    if complete
    {
        try WriteLauncherSetting("4", "Diagnostics", "PrivacyScrubVersion")
    }
}

OpenLauncherDataFolder(*)
{
    DirCreate(AppDataDirectory)
    Run('explorer.exe "' AppDataDirectory '"')
}
