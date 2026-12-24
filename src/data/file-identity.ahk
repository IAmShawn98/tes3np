; Shared side-effect-free Windows file identity, normalized paths and unique staging identifiers.

SHA256File(path)
{
    ; Hash in-process so verifying a file cannot yield to a second launcher
    ; callback or share a temporary command-output file with that callback.
    algorithm := 0, hash := 0, file := 0
    try
    {
        file := FileOpen(path, "r")
        file.Pos := 0
        if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &algorithm,
            "WStr", "SHA256", "Ptr", 0, "UInt", 0, "Int") != 0
            return ""
        if DllCall("bcrypt\BCryptCreateHash", "Ptr", algorithm, "Ptr*", &hash,
            "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt", 0, "UInt", 0, "Int") != 0
            return ""

        chunk := Buffer(65536)
        while count := file.RawRead(chunk, chunk.Size)
            if DllCall("bcrypt\BCryptHashData", "Ptr", hash, "Ptr", chunk.Ptr,
                "UInt", count, "UInt", 0, "Int") != 0
                return ""
        if file.Pos != file.Length
            return ""

        digest := Buffer(32)
        if DllCall("bcrypt\BCryptFinishHash", "Ptr", hash, "Ptr", digest.Ptr,
            "UInt", digest.Size, "UInt", 0, "Int") != 0
            return ""

        text := ""
        Loop digest.Size
            text .= Format("{:02x}", NumGet(digest, A_Index - 1, "UChar"))
        return text
    }
    catch Error
        return ""
    finally
    {
        if hash
            DllCall("bcrypt\BCryptDestroyHash", "Ptr", hash, "Int")
        if algorithm
            DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", algorithm, "UInt", 0, "Int")
        if IsObject(file)
            file.Close()
    }
}

GetFullPath(path)
{
    size := DllCall("Kernel32\GetFullPathNameW", "Str", path, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt")
    if !size
        throw Error("Unable to resolve the full file path.")
    pathBuffer := Buffer(size * 2, 0)
    if !DllCall("Kernel32\GetFullPathNameW", "Str", path, "UInt", size, "Ptr", pathBuffer, "Ptr", 0, "UInt")
        throw Error("Unable to resolve the full file path.")
    return StrGet(pathBuffer)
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

; Reject reparse points in every ancestor, not just the final entry.
LauncherPlainDirectoryPath(path)
{
    if !RegExMatch(path, "i)^[a-z]:\\") || GetFullPath(path) != path
        return false
    current := SubStr(path, 1, 3)
    attrs := DllCall("Kernel32\GetFileAttributesW", "WStr", current, "UInt")
    if attrs = 0xFFFFFFFF || !(attrs & 0x10) || (attrs & 0x400)
        return false
    for part in StrSplit(SubStr(path, 4), "\")
    {
        if part = ""
            continue
        if part = "." || part = ".."
            return false
        current := RTrim(current, "\") "\" part
        attrs := DllCall("Kernel32\GetFileAttributesW", "WStr", current, "UInt")
        if attrs = 0xFFFFFFFF || !(attrs & 0x10) || (attrs & 0x400)
            return false
    }
    return true
}

; BY_HANDLE_FILE_INFORMATION: attributes, size and link count.
LauncherPlainFileHandle(handle)
{
    info := Buffer(52, 0)
    return DllCall("Kernel32\GetFileInformationByHandle", "Ptr", handle, "Ptr", info, "Int")
        && !(NumGet(info, 0, "UInt") & 0x410) && NumGet(info, 40, "UInt") = 1
}

OpenLauncherPlainReadHandle(path)
{
    SplitPath(path, , &parent)
    if !LauncherPlainDirectoryPath(parent)
        return -1
    ; Hold a read-only handle denying write/delete during hashing. Open the
    ; reparse entry rather than its target and require an ordinary single-link file.
    handle := DllCall("Kernel32\CreateFileW", "WStr", path, "UInt", 0x80000000,
        "UInt", 1, "Ptr", 0, "UInt", 3, "UInt", 0x00200000, "Ptr", 0, "Ptr")
    if handle = -1
        return -1
    if LauncherPlainFileHandle(handle)
        return handle
    DllCall("Kernel32\CloseHandle", "Ptr", handle)
    return -1
}
