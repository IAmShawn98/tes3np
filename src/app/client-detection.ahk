; Managed TES3MP client selection, dependency verification and custom override cache.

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

PrepareMarkerlessClientRuntime()
{
    clientFolder := A_ScriptDir "\client"
    required := ["tes3mp.exe", "tes3mp-client-default.cfg", "defaults.bin", "openmw.cfg"]
    for name in required
    {
        path := clientFolder "\" name
        if !FileExist(path)
        {
            LogLauncherEvent("Bundled TES3MP runtime file missing.")
            MsgBox("This TES3NP installation is incomplete. Missing:" Chr(10) path Chr(10) Chr(10)
                . "Extract the complete TES3NP release ZIP and run the tes3np.exe inside it.",
                "Missing bundled TES3MP runtime", "Icon!")
            return false
        }
    }
    return true
}

; Both managed modes use the same manifest, staging and immutable generation
; protocol as the bundled-resource cache. These are user-selected bytes, not
; the official executable allowlist.
GetManagedCustomClientExecutable(source, &expectation)
{
    return PrepareManagedClient(A_ScriptDir "\client", "", source, &expectation)
}

GetMergedCustomClientExecutable(&expectation)
{
    return PrepareManagedClient(A_ScriptDir "\client", GetCustomOverrideFolder(), "", &expectation)
}

; Claim the in-process operation before any waiting lock call can yield.
; The shared filesystem lock also serializes separately installed launchers.
ClientCacheEnter()
{
    global AppDataDirectory
    global ClientCacheBusy
    previous := Critical("On")
    try
    {
        if ClientCacheBusy
            throw Error("Custom client operation already in progress.")
        ClientCacheBusy := true
    }
    finally Critical(previous)
    try
    {
        root := AppDataDirectory "\client-cache-v2"
        ResourceEnsureDirectory(root)
        return {Root: root, Handle: ResourceCacheLock(root)}
    }
    catch
    {
        ClientCacheBusy := false
        throw
    }
}

ClientCacheLeave(operation)
{
    global ClientCacheBusy
    DllCall("Kernel32\CloseHandle", "Ptr", operation.Handle)
    ClientCacheBusy := false
}

global ClientCacheBusy := false

ClientRelativeName(relative)
{
    if relative = "" || StrLen(relative) > 1024
        throw Error("Invalid client dependency name.")
    for part in StrSplit(relative, "\")
        if part = "" || part = "." || part = ".."
            || RegExMatch(part, '[\x00-\x1f<>:"/|?*]|[. ]$')
            || RegExMatch(part, "i)^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)")
            throw Error("Invalid client dependency name.")
    relative := StrLower(relative)
    if relative = "resource-version.txt" || relative = ".ready"
        throw Error("Reserved cache metadata name.")
    return relative
}

ClientCaptureFile(path)
{
    handle := ResourceOpenPlainFile(path)
    if handle = -1
        throw Error("A client file could not be read safely.")
    try
    {
        length := 0
        if !DllCall("Kernel32\GetFileSizeEx", "Ptr", handle, "Int64*", &length, "Int")
            || length > 8 * 1024 * 1024 * 1024
            throw Error("A client file size could not be read or exceeds the limit.")
        digest := SHA256File(path)
        if !RegExMatch(digest, "^[0-9a-f]{64}$")
            throw Error("A client file checksum could not be read.")
        return {Source: path, Size: length, Hash: digest}
    }
    finally DllCall("Kernel32\CloseHandle", "Ptr", handle)
}

ClientCaptureDirectory(root, folder, manifest, seen, prefix, &count, &total)
{
    if !ResourcePlainDirectory(folder)
        throw Error("A client directory is unavailable or redirected.")
    Loop Files folder "\*", "FD"
    {
        count += 1
        if count > 20000
            throw Error("Client dependency inventory limit exceeded.")
        path := A_LoopFileFullPath
        relative := ClientRelativeName(prefix SubStr(path, StrLen(root) + 2))
        if seen.Has(relative)
            throw Error("Duplicate client dependency name.")
        seen[relative] := true
        if InStr(A_LoopFileAttrib, "L")
            throw Error("Redirected client dependency is not supported.")
        if InStr(A_LoopFileAttrib, "D")
            ClientCaptureDirectory(root, path, manifest, seen, prefix, &count, &total)
        else
        {
            if manifest.Has(relative)
                throw Error("Duplicate client dependency name.")
            expected := ClientCaptureFile(path)
            total += expected.Size
            if total > 8 * 1024 * 1024 * 1024
                throw Error("Client dependency size limit exceeded.")
            manifest[relative] := expected
        }
    }
}

ClientCaptureTree(root, prefix := "")
{
    root := RTrim(GetFullPath(root), "\")
    manifest := Map(), seen := Map(), count := 0, total := 0
    ClientCaptureDirectory(root, root, manifest, seen, prefix, &count, &total)
    return manifest
}

ClientOverlay(manifest, overrides)
{
    for relative, expected in overrides
        manifest[relative] := expected
}

ClientManifestVersion(manifest)
{
    names := "", total := 0
    if manifest.Count > 20000
        throw Error("Client dependency inventory limit exceeded.")
    for relative, expected in manifest
    {
        names .= relative "`n"
        total += expected.Size
        if total > 8 * 1024 * 1024 * 1024
            throw Error("Client dependency size limit exceeded.")
    }
    serialized := ""
    for relative in StrSplit(Sort(RTrim(names, "`n"), "C"), "`n")
    {
        expected := manifest[relative]
        serialized .= StrLen(relative) ":" relative ":" expected.Size ":" expected.Hash "`n"
    }
    bytes := Buffer(StrPut(serialized, "UTF-8"))
    StrPut(serialized, bytes, "UTF-8")
    algorithm := 0, digest := Buffer(32)
    if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &algorithm,
        "WStr", "SHA256", "Ptr", 0, "UInt", 0, "Int") != 0
        throw Error("Client manifest hashing unavailable.")
    try
    {
        if DllCall("bcrypt\BCryptHash", "Ptr", algorithm, "Ptr", 0, "UInt", 0,
            "Ptr", bytes.Ptr, "UInt", bytes.Size - 1, "Ptr", digest.Ptr, "UInt", 32, "Int") != 0
            throw Error("Client manifest hashing failed.")
        version := ""
        Loop 32
            version .= Format("{:02x}", NumGet(digest, A_Index - 1, "UChar"))
        return version
    }
    finally DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", algorithm, "UInt", 0, "Int")
}

ClientBuildManifest(bundled, overrides, source)
{
    manifest := ClientCaptureTree(bundled)
    if overrides != ""
    {
        custom := ClientCaptureTree(overrides)
        if !custom.Has("tes3mp.exe")
            throw Error("Saved custom executable unavailable.")
        ClientOverlay(manifest, custom)
    }
    else
    {
        source := GetFullPath(source)
        SplitPath(source, &filename)
        if StrLower(filename) != "tes3mp.exe"
            throw Error("Selected executable name is invalid.")
        manifest["tes3mp.exe"] := ClientCaptureFile(source)
    }
    for required in ["tes3mp.exe", "tes3mp-client-default.cfg", "defaults.bin", "openmw.cfg"]
        if !manifest.Has(required)
            throw Error("Incomplete selected runtime.")
    ; Reject file/directory collisions before creating a staging tree.
    for relative, expected in manifest
    {
        SplitPath(relative, , &parent)
        while parent != ""
        {
            if manifest.Has(parent)
                throw Error("Conflicting client file and directory names.")
            SplitPath(parent, , &parent)
        }
    }
    return manifest
}

ClientCopySnapshot(manifest, stage)
{
    for relative, expected in manifest
    {
        target := stage "\" relative
        SplitPath(relative, , &parent)
        if parent != ""
            ResourceExtractDirectory(stage, parent)
        ; Check the captured bytes at source and destination. No second
        ; copy enumeration or metadata-only fallback is permitted.
        if !ResourceMatches(expected.Source, expected)
            throw Error("Client source changed while preparing the runtime.")
        FileCopy(expected.Source, target, false)
        if !ResourceMatches(target, expected)
            throw Error("Client copy verification failed.")
    }
}

ClientExtractSnapshot(manifest, version, bundled, overrides, source, stage)
{
    ClientCopySnapshot(manifest, stage)
    if ClientManifestVersion(ClientBuildManifest(bundled, overrides, source)) != version
        throw Error("Client source inventory changed while preparing the runtime.")
}

ClientAssertPathBudget(manifest, destination)
{
    ; Keep generated paths within the conservative ordinary Win32 path
    ; budget. Fail before staging rather than accumulating partial copies.
    ; Do not change OS settings, redirect profiles or weaken byte verification.
    for relative, expected in manifest
    {
        target := destination "\" relative
        SplitPath(target, , &parent)
        if StrLen(target) > 259 || StrLen(parent) > 247 || StrLen(expected.Source) > 259
            throw Error("Custom client path exceeds the supported path length.")
    }
}

ClientSelectVerifiedGeneration(root, bundled, overrides, source)
{
    manifest := ClientBuildManifest(bundled, overrides, source)
    version := ClientManifestVersion(manifest)
    ; A 96-bit bucket key saves 40 characters; full SHA256 remains the
    ; authoritative identity in the marker and complete verification.
    bucket := root "\v-" SubStr(version, 1, 24)
    ; Both legacy and compact buckets count toward the existing cap.
    ; Legacy full-name generations are retained but never selected here.
    count := 0
    Loop Files root "\v-*", "FD"
    {
        count += 1
        if count > 32 || !RegExMatch(A_LoopFileName, "^v-(?:[0-9a-f]{24}|[0-9a-f]{64})$")
            || !InStr(A_LoopFileAttrib, "D") || InStr(A_LoopFileAttrib, "L")
            throw Error("Client cache identity limit or unsafe entry.")
    }
    if count >= 32 && !ResourcePlainDirectory(bucket)
        throw Error("Client cache capacity reached; contact support for safe maintenance.")
    ; Staging and published names have the same length. Full marker and
    ; inventory checks prevent even a bucket collision from selecting
    ; another identity. Colliding identities share the per-bucket limit.
    ClientAssertPathBudget(manifest, bucket "\s-00000000000000000000000000000000")
    generation := ResourceSelectGeneration(root, manifest, version,
        ClientExtractSnapshot.Bind(manifest, version, bundled, overrides, source), true)
    return {Folder: generation, Manifest: manifest, Version: version}
}

PrepareManagedClient(bundled, overrides, source, &expectation)
{
    expectation := 0
    operation := 0
    try
    {
        operation := ClientCacheEnter()
        if overrides != ""
            RecoverCustomClientOverridesLocked()
        expectation := ClientSelectVerifiedGeneration(operation.Root, bundled, overrides, source)
        return expectation.Folder "\tes3mp.exe"
    }
    catch Error as err
    {
        expectation := 0
        LogLauncherEvent("GAME | Managed custom runtime verification failed (" Type(err) ").")
        MsgBox("Could not verify the custom TES3MP setup. Check the selected files and permissions, then retry or select the included setup. Your original files were not changed.",
            "Custom client error", "Icon!")
        return ""
    }
    finally
        if IsObject(operation)
            ClientCacheLeave(operation)
}

; A delayed launch retains the exact expected manifest from selection.
; Neither the cache marker nor later settings can replace that expectation.
ValidateManagedClientDispatch(executable, expectation)
{
    if !IsObject(expectation)
        return true
    return executable == expectation.Folder "\tes3mp.exe"
        && ResourceGenerationMatches(expectation.Folder, expectation.Manifest, expectation.Version)
}

; Validate the selected runtime rather than assuming the bundled client.
ValidateSelectedClientRuntime(executable)
{
    if !FileExist(executable)
    {
        MsgBox("Selected TES3MP executable was not found:`n" executable, "Missing TES3MP", "Icon!")
        return false
    }
    SplitPath(executable, , &folder)
    for name in ["tes3mp-client-default.cfg", "defaults.bin", "openmw.cfg"]
    {
        if !FileExist(folder "\" name)
        {
            MsgBox("Selected TES3MP runtime is incomplete.`nMissing: " folder "\" name
                . "`n`nSelect a complete TES3MP installation through Launcher Settings.", "TES3MP files missing", "Icon!")
            return false
        }
    }
    return true
}

; Restore the prior verified-or-legacy saved overrides if an interrupted swap
; left the active directory absent. Never delete or replace either tree.
RecoverCustomClientOverrides()
{
    global AppDataDirectory
    managed := AppDataDirectory "\custom-client"
    if DirExist(managed "\overrides") || !DirExist(managed "\previous")
        return
    operation := 0
    try
    {
        operation := ClientCacheEnter()
        RecoverCustomClientOverridesLocked()
    }
    catch Error as err
        LogLauncherEvent("GAME | Interrupted custom-client recovery failed (" Type(err) ").")
    finally
        if IsObject(operation)
            ClientCacheLeave(operation)
}

ClientMoveDirectory(source, target)
{
    SplitPath(target, , &parent)
    if !ResourcePlainDirectory(source) || !ResourcePlainDirectory(parent)
        || ResourceAttributes(target) != 0xFFFFFFFF
        || !DllCall("Kernel32\MoveFileExW", "WStr", source, "WStr", target, "UInt", 8, "Int")
        throw Error("Client directory transaction failed.")
}

RecoverCustomClientOverridesLocked()
{
    global AppDataDirectory
    managed := AppDataDirectory "\custom-client"
    active := managed "\overrides", previous := managed "\previous"
    if ResourceAttributes(active) != 0xFFFFFFFF || ResourceAttributes(previous) = 0xFFFFFFFF
        return
    ClientMoveDirectory(previous, active)
    LogLauncherEvent("GAME | Recovered saved overrides from interrupted custom-client installation.")
}

GetCustomOverrideFolder()
{
    global AppDataDirectory
    return AppDataDirectory "\custom-client\overrides"
}

ClientOverrideManifest(source, dependencies)
{
    manifest := Map()
    if dependencies != ""
    {
        dependencies := RTrim(GetFullPath(dependencies), "\")
        SplitPath(dependencies, &selectedName)
        prefix := StrLower(selectedName) = "mygui" ? "resources\mygui\" :
            StrLower(selectedName) = "resources" ? "resources\" : ""
        manifest := ClientCaptureTree(dependencies, prefix)
        if !manifest.Count
            throw Error("Selected dependencies folder contains no files.")
    }
    source := GetFullPath(source)
    SplitPath(source, &filename)
    if StrLower(filename) != "tes3mp.exe"
        throw Error("Invalid custom executable name.")
    ; Explicit selected EXE always wins.
    manifest["tes3mp.exe"] := ClientCaptureFile(source)
    return manifest
}

InstallCustomClientOverrides(source, dependencies := "")
{
    global AppDataDirectory
    operation := 0
    try
    {
        operation := ClientCacheEnter()
        managed := AppDataDirectory "\custom-client"
        overrides := managed "\overrides", backup := managed "\previous"
        ResourceEnsureDirectory(managed)
        RecoverCustomClientOverridesLocked()
        if dependencies != ""
        {
            dependencyPath := StrLower(RTrim(GetFullPath(dependencies), "\") "\")
            managedPath := StrLower(managed "\")
            if InStr(dependencyPath, managedPath) = 1 || InStr(managedPath, dependencyPath) = 1
                throw Error("Invalid dependencies folder.")
        }
        ; Keep old incoming and prior saved copies for recovery. Bound the
        ; unique staging/retired entries instead of deleting user data.
        count := 0
        Loop Files managed "\*", "FD"
        {
            if RegExMatch(A_LoopFileName, "i)^(incoming|retired)-[0-9a-f]{32}$")
            {
                if !InStr(A_LoopFileAttrib, "D") || InStr(A_LoopFileAttrib, "L")
                    throw Error("Unsafe custom-client transaction entry.")
                count += 1
            }
        }
        if count >= 15
            throw Error("Custom-client transaction capacity reached.")
        manifest := ClientOverrideManifest(source, dependencies)
        version := ClientManifestVersion(manifest)
        incoming := managed "\incoming-" NewLauncherFileId()
        ClientAssertPathBudget(manifest, incoming)
        ResourceEnsureDirectory(incoming, true)
        ClientCopySnapshot(manifest, incoming)
        if !ResourceGenerationMatches(incoming, manifest, version, false)
            || ClientManifestVersion(ClientOverrideManifest(source, dependencies)) != version
            throw Error("Custom dependency staging verification failed.")
        ; The old previous directory is never recursively deleted. Move it
        ; aside before the existing previous/active recovery transaction.
        if ResourceAttributes(backup) != 0xFFFFFFFF
        {
            if !ResourcePlainDirectory(overrides)
                throw Error("The previous custom client could not be recovered.")
            ClientMoveDirectory(backup, managed "\retired-" NewLauncherFileId())
        }
        if ResourceAttributes(overrides) != 0xFFFFFFFF
            ClientMoveDirectory(overrides, backup)
        try ClientMoveDirectory(incoming, overrides)
        catch
        {
            RecoverCustomClientOverridesLocked()
            throw
        }
        LogLauncherEvent("GAME | Custom executable and dependencies stored as verified overrides.")
        return true
    }
    catch Error as err
    {
        LogLauncherEvent("GAME | Custom override installation failed (" Type(err) ").")
        MsgBox("Unable to verify and save the custom files. Check the selected files and permissions, then retry. Existing files were retained.", "Game Client", "Icon!")
        return false
    }
    finally
        if IsObject(operation)
            ClientCacheLeave(operation)
}
