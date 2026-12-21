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
