; Compiled assets are immutable generations. Source execution keeps checkout paths.
; No cache metadata is trusted as an expected digest.
global BundledResourceRoot := ""
global BundledResourceManifest := Map()

ResourceAttributes(path)
{
    return DllCall("Kernel32\GetFileAttributesW", "WStr", path, "UInt")
}

; Reject reparse points in every ancestor, not just the final entry.
ResourcePlainDirectory(path)
{
    if !RegExMatch(path, "i)^[a-z]:\\") || GetFullPath(path) != path
        return false
    current := SubStr(path, 1, 3)
    attrs := ResourceAttributes(current)
    if attrs = 0xFFFFFFFF || !(attrs & 0x10) || (attrs & 0x400)
        return false
    for part in StrSplit(SubStr(path, 4), "\")
    {
        if part = ""
            continue
        if part = "." || part = ".."
            return false
        current := RTrim(current, "\") "\" part
        attrs := ResourceAttributes(current)
        if attrs = 0xFFFFFFFF || !(attrs & 0x10) || (attrs & 0x400)
            return false
    }
    return true
}

ResourceEnsureDirectory(path, exclusive := false)
{
    SplitPath(path, , &parent)
    if !ResourcePlainDirectory(parent)
        throw Error("Resource cache parent unavailable.")
    created := DllCall("Kernel32\CreateDirectoryW", "WStr", path, "Ptr", 0, "Int")
    if (!created && exclusive) || !ResourcePlainDirectory(path)
        throw Error("Resource cache directory unavailable.")
}

; BY_HANDLE_FILE_INFORMATION: attributes, size and link count.
ResourcePlainFileHandle(handle)
{
    info := Buffer(52, 0)
    return DllCall("Kernel32\GetFileInformationByHandle", "Ptr", handle, "Ptr", info, "Int")
        && !(NumGet(info, 0, "UInt") & 0x410) && NumGet(info, 40, "UInt") = 1
}

ResourceOpenPlainFile(path)
{
    SplitPath(path, , &parent)
    if !ResourcePlainDirectory(parent)
        return -1
    ; Hold a read-only handle denying write/delete during hashing. Open the
    ; reparse entry rather than its target and require an ordinary single-link file.
    handle := DllCall("Kernel32\CreateFileW", "WStr", path, "UInt", 0x80000000,
        "UInt", 1, "Ptr", 0, "UInt", 3, "UInt", 0x00200000, "Ptr", 0, "Ptr")
    if handle = -1
        return -1
    if ResourcePlainFileHandle(handle)
        return handle
    DllCall("Kernel32\CloseHandle", "Ptr", handle)
    return -1
}

ResourceMatches(path, expected)
{
    handle := -1
    try
    {
        handle := ResourceOpenPlainFile(path)
        if handle = -1
            return false
        length := 0
        if !DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &length, "Int")
            return false
        return length = expected.Size && SHA256File(path) == expected.Hash
    }
    catch
        return false
    finally
        if handle != -1
            DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

ResourceMarkerMatches(root, version)
{
    path := root "\resource-version.txt"
    handle := -1
    try
    {
        handle := ResourceOpenPlainFile(path)
        if handle = -1
            return false
        length := 0
        return DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &length, "Int")
            && length = 64 && FileRead(path, "UTF-8") == version
    }
    catch
        return false
    finally
        if handle != -1
            DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

ResourceWriteMarker(root, version)
{
    if !ResourcePlainDirectory(root)
        throw Error("Resource staging unavailable.")
    ; CREATE_NEW cannot overwrite even a malicious preexisting link.
    handle := DllCall("Kernel32\CreateFileW", "WStr", root "\resource-version.txt",
        "UInt", 0x40000000, "UInt", 0, "Ptr", 0, "UInt", 1, "UInt", 0x00200000, "Ptr", 0, "Ptr")
    if handle = -1
        throw Error("Resource marker unavailable.")
    try
    {
        bytes := Buffer(65, 0), written := 0
        StrPut(version, bytes, "UTF-8")
        if !ResourcePlainFileHandle(handle)
            || !DllCall("Kernel32\WriteFile", "Ptr", handle, "Ptr", bytes, "UInt", 64,
                "UInt*", &written, "Ptr", 0, "Int") || written != 64
            || !DllCall("Kernel32\FlushFileBuffers", "Ptr", handle, "Int")
            throw Error("Resource marker write failed.")
    }
    finally
        DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

ResourceExpectedDirectories(manifest)
{
    dirs := Map()
    for relative, expected in manifest
    {
        SplitPath(relative, , &parent)
        while parent != ""
        {
            dirs[parent] := true
            SplitPath(parent, , &parent)
        }
    }
    return dirs
}

; Enumerate only declared directories; an extra entry, reparse point or
; wrong type rejects this generation. Never recurse into arbitrary content.
ResourceTreeMatches(root, folder, manifest, dirs, marker, &count)
{
    if !ResourcePlainDirectory(folder)
        return false
    Loop Files folder "\*", "FD"
    {
        path := A_LoopFileFullPath
        relative := SubStr(path, StrLen(root) + 2)
        if InStr(A_LoopFileAttrib, "L")
            return false
        if InStr(A_LoopFileAttrib, "D")
        {
            if !dirs.Has(relative) || !ResourceTreeMatches(root, path, manifest, dirs, marker, &count)
                return false
        }
        else if relative == "resource-version.txt" && marker
            continue
        else
        {
            if !manifest.Has(relative) || !ResourceMatches(path, manifest[relative])
                return false
            count += 1
        }
    }
    return true
}

ResourceGenerationMatches(root, manifest, version, marker := true)
{
    try
    {
        count := 0
        return ResourceTreeMatches(root, root, manifest, ResourceExpectedDirectories(manifest), marker, &count)
            && count = manifest.Count && (!marker || ResourceMarkerMatches(root, version))
    }
    catch
        return false
}

ResourceCacheLock(root)
{
    path := root "\publish.lock"
    Loop 40
    {
        if !ResourcePlainDirectory(root)
            throw Error("Resource cache path unavailable.")
        ; OPEN_ALWAYS, no share, OPEN_REPARSE_POINT. No lock bytes are written.
        handle := DllCall("Kernel32\CreateFileW", "WStr", path, "UInt", 0xC0000000,
            "UInt", 0, "Ptr", 0, "UInt", 4, "UInt", 0x00200000, "Ptr", 0, "Ptr")
        failure := A_LastError
        if handle != -1
        {
            if ResourcePlainFileHandle(handle)
                return handle
            DllCall("Kernel32\CloseHandle", "Ptr", handle)
            break
        }
        if failure != 32 && failure != 33
            break
        Sleep(250)
    }
    throw Error("Resource-cache publication lock unavailable.")
}

ResourceExtractDirectory(stage, relative)
{
    ; Parent names are build-generated allowlist literals.
    current := stage
    for part in StrSplit(relative, "\")
    {
        current .= "\" part
        ResourceEnsureDirectory(current)
    }
}

ResourceSelectGeneration(parent, manifest, version, extract, compactIdentity := false)
{
    ResourceEnsureDirectory(parent)
    ; Only F056 opts into a shorter directory key. It is a bucket, never
    ; an expected identity: every reuse/publication checks the full marker
    ; and manifest. F091 keeps its original full-length directory names.
    if compactIdentity && !RegExMatch(version, "^[0-9a-f]{64}$")
        throw Error("Invalid compact resource identity.")
    root := parent "\v-" (compactIdentity ? SubStr(version, 1, 24) : version)
    ResourceEnsureDirectory(root)
    lock := ResourceCacheLock(root)
    try
    {
        ; Count every staging/published entry. Failed or abandoned generations
        ; are never selected, overwritten, or automatically deleted.
        candidates := [], count := 0
        Loop Files root "\*", "FD"
        {
            if A_LoopFileName == "publish.lock"
                continue
            count += 1
            if count > 16
                throw Error("Resource-cache generation limit exceeded.")
            if !RegExMatch(A_LoopFileName, "^[gs]-[0-9a-f]{32}$")
                || !InStr(A_LoopFileAttrib, "D") || InStr(A_LoopFileAttrib, "L")
                throw Error("Resource-cache entry unsafe.")
            if SubStr(A_LoopFileName, 1, 2) == "g-"
                candidates.Push(A_LoopFileFullPath)
        }
        for generation in candidates
            if ResourceGenerationMatches(generation, manifest, version)
                return generation
        if count >= 16
            throw Error("Resource-cache repair capacity exhausted.")
        id := NewLauncherFileId()
        stage := root "\s-" id
        generation := root "\g-" id
        ResourceEnsureDirectory(stage, true)
        extract.Call(stage)
        if !ResourceGenerationMatches(stage, manifest, version, false)
            throw Error("Resource extraction verification failed.")
        ResourceWriteMarker(stage, version)
        ; Same-volume rename without replace: active generations are immutable.
        if !ResourcePlainDirectory(stage) || !ResourcePlainDirectory(root)
            || !DllCall("Kernel32\MoveFileExW", "WStr", stage, "WStr", generation, "UInt", 8, "Int")
            throw Error("Resource publication failed.")
        if !ResourceGenerationMatches(generation, manifest, version)
            throw Error("Published resource verification failed.")
        return generation
    }
    finally
        DllCall("Kernel32\CloseHandle", "Ptr", lock)
}

; A fixture root can only be selected by an already recognized check.
; Normal startup ignores the environment variable entirely.
ResourceCacheParent(probe := false)
{
    if probe
    {
        token := EnvGet("TES3NP_RESOURCE_FIXTURE")
        if token != ""
        {
            if !RegExMatch(token, "^[0-9a-f]{32}$")
                throw Error("Resource fixture identifier invalid.")
            fixture := A_Temp "\tes3np-build-" token "\resource-fixture"
            if !ResourcePlainDirectory(fixture)
                throw Error("Resource fixture unavailable.")
            ; The build creates this token in its exclusively allocated directory.
            ownership := fixture "\fixture-owner.txt"
            handle := ResourceOpenPlainFile(ownership)
            if handle = -1
                throw Error("Resource fixture ownership unavailable.")
            try
            {
                length := 0
                if !DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &length, "Int")
                    || length != 32 || FileRead(ownership, "UTF-8") != token
                    throw Error("Resource fixture ownership invalid.")
            }
            finally
                DllCall("Kernel32\CloseHandle", "Ptr", handle)
            return fixture "\resources-v2"
        }
    }
    if !ResourcePlainDirectory(A_AppData)
        throw Error("Resource cache AppData unavailable.")
    base := A_AppData "\tes3np"
    ResourceEnsureDirectory(base)
    return base "\resources-v2"
}

InitializeBundledResourceCache(manifest, version, extract, probe := false)
{
    global BundledResourceRoot, BundledResourceManifest
    if !A_IsCompiled
    {
        BundledResourceRoot := A_ScriptDir
        return
    }
    try
    {
        root := ResourceSelectGeneration(ResourceCacheParent(probe), manifest, version, extract)
        BundledResourceManifest := manifest
        BundledResourceRoot := root
    }
    catch
    {
        ; Fixed status only: never expose a cache path or raw exception.
        if probe
            FileAppend("RESOURCE CACHE | FAIL`n", "**")
        else
            MsgBox("TES3NP could not verify or repair its bundled resources. Close other launcher instances and restart. If this persists, contact support.", "TES3NP", "Icon!")
        ExitApp(240)
    }
}

BundledWorkerPath(name)
{
    global BundledResourceRoot, BundledResourceManifest
    relative := "scripts\" name
    if !A_IsCompiled
        return A_ScriptDir "\" relative
    if BundledResourceRoot = "" || !BundledResourceManifest.Has(relative)
        return ""
    path := BundledResourceRoot "\" relative
    ; No source/adjacent installation fallback for a compiled worker.
    return ResourceMatches(path, BundledResourceManifest[relative]) ? path : ""
}

; Exit-only compiled build probe. Prints only a fixed identity, never a path.
; The optional worker handshake requires a validated disposable fixture token.
ReportBundledResourceProbe(args)
{
    global BundledResourceRoot
    SplitPath(BundledResourceRoot, &name, &parent)
    SplitPath(parent, &identity)
    if !RegExMatch(name, "^g-[0-9a-f]{32}$") || !RegExMatch(identity, "^v-[0-9a-f]{64}$")
        ExitApp(240)
    FileAppend("RESOURCE CACHE | " identity "/" name "`n", "*")
    if args.Length = 1
        ExitApp(0)
    if args.Length != 2 || EnvGet("TES3NP_RESOURCE_FIXTURE") = ""
        || !RegExMatch(args[2], "^[a-z0-9-]+\.ps1$") || BundledWorkerPath(args[2]) = ""
        ExitApp(241)
    fixture := ResourceCacheParent(true)
    signal := fixture "\worker-check-go"
    ; The fixture controls when the external mutation has finished. Never run a worker.
    if FileExist(signal)
        ExitApp(241)
    FileAppend("RESOURCE WORKER | READY`n", "*")
    Loop 100
    {
        if FileExist(signal)
        {
            if BundledWorkerPath(args[2]) != ""
                ExitApp(241)
            FileAppend("RESOURCE WORKER | DENIED`n", "*")
            ExitApp(0)
        }
        Sleep(100)
    }
    ExitApp(241)
}
