; Installation-local extension storage and bounded, non-executing path review.

ExtensionDataDirectory(folder, create := false)
{
    if !ExtensionOwnedPackage(folder)
        throw Error("Invalid extension installation directory.")
    path := folder "\.tes3np-data"
    if FileExist(path) && !IsPlainLauncherFolder(path)
        throw Error("Invalid extension data directory.")
    if create
    {
        for child in ["", "\settings", "\logs", "\temp"]
        {
            target := path child
            if FileExist(target) && !IsPlainLauncherFolder(target)
                throw Error("Invalid extension data directory.")
            DirCreate(target)
        }
    }
    return path
}

RunExtensionWithData(command, directory, item, &pid)
{
    if !IsObject(item)
    {
        Run(command, directory, , &pid)
        return
    }
    path := ExtensionDataDirectory(item.Folder, true)
    previous := Critical("On")
    saved := EnvGet("TES3NP_EXTENSION_DATA")
    try
    {
        EnvSet("TES3NP_EXTENSION_DATA", path)
        Run(command, directory, , &pid)
    }
    finally
    {
        try EnvSet("TES3NP_EXTENSION_DATA", saved)
        finally Critical(previous)
    }
}

ExtensionExternalBase(name)
{
    switch StrLower(name)
    {
        case "a_appdata": return A_AppData
        case "a_appdatacommon": return A_AppDataCommon
        case "a_temp": return A_Temp
        case "a_mydocuments": return A_MyDocuments
        case "a_desktop": return A_Desktop
        case "a_desktopcommon": return A_DesktopCommon
        case "a_localappdata": return EnvGet("LOCALAPPDATA")
    }
    return ""
}

ExtensionPathKey(path)
{
    path := StrReplace(path, "/", "\")
    if !RegExMatch(path, 'i)^(?:[a-z]:\\|\\\\[^\\]+\\[^\\]+(?:\\|$))')
        || RegExMatch(path, '[\x00-\x1f<>|?*"]') || InStr(path, "\\?\") = 1 || InStr(path, "\\.\") = 1
        return ""
    pathBuffer := Buffer(65536, 0)
    count := DllCall("GetFullPathNameW", "Str", path, "UInt", 32768, "Ptr", pathBuffer, "Ptr", 0, "UInt")
    if !count || count >= 32768
        return ""
    return StrLower(RTrim(StrGet(pathBuffer, count, "UTF-16"), "\"))
}

ExtensionPathsOverlap(a, b)
{
    return a != "" && b != "" && (a = b || InStr(a, b "\") = 1 || InStr(b, a "\") = 1)
}

IsExtensionDataLeaf(name)
{
    return name = ".tes3np-data" || RegExMatch(name, "i)\A\.tes3np-data-import-[0-9a-f]{32}\z")
}

ExtensionScanPaths(folder)
{
    scan := {Paths: [], Hotkeys: [], Unknown: false, Files: 0, Bytes: 0, Visited: 0}
    try ExtensionScanFolder(folder, "", scan, 0)
    catch
        scan.Unknown := true
    return scan
}

ExtensionScanFolder(folder, relative, scan, depth)
{
    directory := relative = "" ? folder : folder "\" relative
    if depth > 16 || !IsPlainLauncherFolder(directory)
        throw Error("Unverifiable source directory.")
    Loop Files directory "\*", "FD"
    {
        if ++scan.Visited > 4000
            throw Error("Source review limit exceeded.")
        if InStr(A_LoopFileAttrib, "L")
        {
            scan.Unknown := true
            continue
        }
        if !depth && IsExtensionDataLeaf(A_LoopFileName)
            continue
        name := relative = "" ? A_LoopFileName : relative "\" A_LoopFileName
        if InStr(A_LoopFileAttrib, "D")
        {
            ExtensionScanFolder(folder, name, scan, depth + 1)
            continue
        }
        if !RegExMatch(name, "i)\.ahk$")
            continue
        scan.Bytes += A_LoopFileSize
        if ++scan.Files > 500 || scan.Bytes > 26214400 || A_LoopFileSize > 4194304
            throw Error("Source review limit exceeded.")
        source := FileRead(A_LoopFileFullPath, "UTF-8")
        ; Never automatically rewrite source with ambiguous multiline lexical structure.
        simple := !depth && !InStr(source, "/*") && !RegExMatch(source, "m)^\s*\(")
            && !RegExMatch(source, "im)^\s*#Include")
        ExtensionScanText(source, A_LoopFileFullPath, simple, scan)
    }
}

ExtensionScanText(source, file, simple, scan)
{
    basePattern := "A_AppDataCommon|A_AppData|A_Temp|A_MyDocuments|A_DesktopCommon|A_Desktop"
    inComment := false
    for line in StrSplit(source, Chr(10))
    {
        line := RTrim(line, Chr(13)), trimmed := Trim(line)
        if InStr(trimmed, "/*") = 1
            inComment := true
        if inComment
        {
            if InStr(trimmed, "*/") = 1
                inComment := false
            continue
        }
        if trimmed = "" || SubStr(trimmed, 1, 1) = ";"
            continue
        if RegExMatch(trimmed, "i)^#Include") || RegExMatch(trimmed, "i)\b(?:RegWrite|RegDelete)\b")
            scan.Unknown := true
        if RegExMatch(trimmed, 'i)^([~*$<>^!+#a-z0-9_ &]{1,48})::', &hotkey)
            ExtensionAddHotkey(scan, hotkey[1])
        else if RegExMatch(trimmed, 'i)\bHotkey\s*\(\s*"([^"\r\n]{1,48})"', &hotkey)
            ExtensionAddHotkey(scan, hotkey[1])
        else if RegExMatch(trimmed, "i)\bHotkey\s*\(")
            scan.Unknown := true
        if RegExMatch(trimmed, "i)\bEnvGet\s*\(") && !InStr(trimmed, 'EnvGet("TES3NP_EXTENSION_DATA")')
            scan.Unknown := true
        position := 1, found := false
        pattern := 'i)\b(' basePattern ')\s+"(\\[^"\r\n]+)"'
        while position := RegExMatch(line, pattern, &m, position)
        {
            found := true
            key := ExtensionPathKey(ExtensionExternalBase(m[1]) m[2])
            if key = ""
                scan.Unknown := true
            else
            {
                rewrite := false, prefix := ""
                ; Only a complete, simple directory-variable declaration is eligible.
                if simple && RegExMatch(line, 'i)^(\s*(?:(?:global|local|static)\s+)?[a-z_][a-z0-9_]*(?:dir|folder|root)\s*:=\s*)(' basePattern ')\s+"(\\[a-z0-9_ .-]+(?:\\[a-z0-9_ .-]+)*)"\s*$', &decl)
                    && !RegExMatch(decl[3], '(?:^|\\)\.{1,2}(?:\\|$)|[ .](?:\\|$)')
                {
                    rewrite := true
                    prefix := decl[1]
                }
                ExtensionAddPath(scan, {Key: key, File: file, Line: line, Prefix: prefix, Rewrite: rewrite})
            }
            position += StrLen(m[0])
        }
        if !found && RegExMatch(line, "i)\b(?:" basePattern ")\b")
            scan.Unknown := true
        position := 1
        while position := RegExMatch(line, 'i)"([a-z]:\\[^"\r\n]+|\\\\[^"\r\n]+)"', &literal, position)
        {
            key := ExtensionPathKey(literal[1])
            if key != ""
                ExtensionAddPath(scan, {Key: key, File: file, Line: line, Prefix: "", Rewrite: false})
            else
                scan.Unknown := true
            position += StrLen(literal[0])
        }
        if RegExMatch(line, 'i)"(?:\.\.[\\/]|%[^%]+%[\\/])') || RegExMatch(line, "i)\bA_WorkingDir\b")
            || (RegExMatch(line, "i)\bSetWorkingDir\b") && !RegExMatch(line, "i)\bSetWorkingDir\s*\(?\s*A_ScriptDir\s*\)?\s*$"))
            scan.Unknown := true
    }
}

ExtensionAddPath(scan, record)
{
    if scan.Paths.Length >= 256
    {
        scan.Unknown := true
        return
    }
    for old in scan.Paths
        if old.Key = record.Key && old.File = record.File && old.Line == record.Line
            return
    scan.Paths.Push(record)
}

ExtensionAddHotkey(scan, value)
{
    key := StrLower(Trim(value))
    if key = ""
        return
    for old in scan.Hotkeys
        if old = key
            return
    if scan.Hotkeys.Length < 128
        scan.Hotkeys.Push(key)
    else
        scan.Unknown := true
}

ExtensionReviewPaths(folder, exclude := "")
{
    global MacroItems
    incoming := ExtensionScanPaths(folder)
    installed := []
    for item in MacroItems
    {
        if item.Kind != "Macro" || item.Folder = exclude
            continue
        if installed.Length >= 128
        {
            incoming.Unknown := true
            break
        }
        installed.Push({Name: item.Name, Scan: ExtensionScanPaths(item.Folder)})
    }
    result := {Scan: incoming, Records: [], CanResolve: false, Text: ""}
    for record in incoming.Paths
    {
        names := ""
        for other in installed
        {
            for path in other.Scan.Paths
                if ExtensionPathsOverlap(record.Key, path.Key)
                {
                    names .= (names = "" ? "" : ", ") other.Name
                    break
                }
        }
        result.Records.Push(record)
        result.CanResolve := result.CanResolve || record.Rewrite
        if result.Records.Length <= 6
            result.Text .= (result.Text = "" ? "" : Chr(10) Chr(10))
                . (names = "" ? "External path (ownership not verified)" : "Path overlap with " SubStr(names, 1, 160))
                . Chr(10) SubStr(record.Key, 1, 220)
    }
    if result.Records.Length > 6
        result.Text .= Chr(10) Chr(10) (result.Records.Length - 6) " additional external path(s)."
    shownKeys := 0
    for key in incoming.Hotkeys
        for other in installed
            for old in other.Scan.Hotkeys
                if old = key
                {
                    if ++shownKeys <= 4
                        result.Text .= (result.Text = "" ? "" : Chr(10) Chr(10))
                            . "Potential hotkey overlap with " SubStr(other.Name, 1, 100) ": " key
                    break
                }
    if shownKeys > 4
        result.Text .= Chr(10) (shownKeys - 4) " additional hotkey overlap(s)."
    if incoming.Unknown
        result.Text .= (result.Text = "" ? "" : Chr(10) Chr(10))
            . "Some paths or external operations could not be verified."
    return result
}

ExtensionWriteText(path, content, encoding)
{
    stream := FileOpen(path, "w", encoding)
    try stream.Write(content)
    finally stream.Close()
}

ExtensionRedirectPath(folder, record, redirect)
{
    if !record.Rewrite || !RegExMatch(redirect, "i)\Aredirect-[0-9a-f]{32}\z")
        return false
    SplitPath(record.File, , &parent)
    if parent != folder || !IsPlainLauncherFolder(folder)
        return false
    attributes := FileExist(record.File)
    if attributes = "" || InStr(attributes, "L") || InStr(attributes, "D")
        return false
    raw := FileRead(record.File, "RAW")
    if raw.Size > 4194304
        return false
    encoding := raw.Size >= 3 && NumGet(raw, 0, "UChar") = 239
        && NumGet(raw, 1, "UChar") = 187 && NumGet(raw, 2, "UChar") = 191 ? "UTF-8" : "UTF-8-RAW"
    source := FileRead(record.File, "UTF-8")
    replacement := record.Prefix 'A_ScriptDir "\.tes3np-data\' redirect '"'
    revised := StrReplace(source, record.Line, replacement, true, &count)
    if count != 1 || revised = source
        return false
    temp := folder "\.tes3np-redirect-" NewLauncherFileId() ".tmp"
    if FileExist(temp)
        return false
    originalHash := SHA256File(record.File)
    try
    {
        ; Refuse to rewrite an encoding that cannot be reproduced byte-for-byte.
        ExtensionWriteText(temp, source, encoding)
        if SHA256File(temp) != originalHash || SHA256File(record.File) != originalHash
            return false
        ExtensionWriteText(temp, revised, encoding)
        if !(FileRead(temp, "UTF-8") == revised)
            return false
        data := folder "\.tes3np-data"
        if FileExist(data) && !IsPlainLauncherFolder(data)
            return false
        DirCreate(data "\" redirect)
        if SHA256File(record.File) != originalHash
            return false
        FileMove(temp, record.File, true)
        return true
    }
    finally
        if FileExist(temp)
            try FileDelete(temp)
}

CheckExtensionPathReview(folder, name, allowRewrite := false, exclude := "")
{
    resolved := false
    Loop 2
    {
        review := ExtensionReviewPaths(folder, exclude)
        if review.Text = ""
            return resolved ? "resolved" : "clear"
        choices := []
        if allowRewrite && review.CanResolve
            choices.Push({Caption: "Resolve Conflict", Description: "Redirect recognizable directory declarations into this installation. Start with empty local data.", Action: "resolve"})
        choices.Push({Caption: "Accept Conflict and Continue", Description: "Shared or unverified resources may overwrite data. External files may remain after removal.", Action: "accept"})
        choices.Push({Caption: "Cancel Installation", Description: "Keep the original source unchanged and correct paths manually.", Action: "cancel"})
        choice := ShowNativeMacroLaunchChoices("Extension Path Review",
            SubStr(name, 1, 100) Chr(10) Chr(10) review.Text Chr(10) Chr(10)
            . "Static review cannot guarantee isolation. Shared files may cause conflicting saves or data loss.", choices, 660)
        if !IsObject(choice) || choice.Action = "cancel"
            return false
        if choice.Action = "accept"
            return "accepted"
        if choice.Action != "resolve" || !allowRewrite
            return false
        redirects := Map()
        redirects.CaseSense := "Off"
        for record in review.Records
        {
            if !record.Rewrite
                continue
            if !redirects.Has(record.Key)
                redirects[record.Key] := "redirect-" NewLauncherFileId()
            ; Refresh the lexical review before every staged edit.
            current := ExtensionScanPaths(folder), found := false
            for candidate in current.Paths
                if candidate.Rewrite && candidate.File = record.File && candidate.Line == record.Line && candidate.Key = record.Key
                {
                    found := ExtensionRedirectPath(folder, candidate, redirects[record.Key])
                    break
                }
            if !found
                throw Error("Could not safely redirect the selected path. Original upload unchanged.")
        }
        resolved := true, allowRewrite := false
    }
    return false
}

ExtensionOwnedPackage(folder)
{
    global MacroRoot
    SplitPath(folder, &leaf, &parent)
    metadata := folder "\.tes3np-package.ini"
    attrs := FileExist(metadata)
    return parent = MacroRoot && leaf != "" && !IsMacroImportFolderName(leaf)
        && !RegExMatch(leaf, "i)^(?:\.{1,2}|\.tes3np-.*)$")
        && IsPlainLauncherFolder(MacroRoot) && IsPlainLauncherFolder(folder)
        && attrs != "" && !InStr(attrs, "D") && !InStr(attrs, "L")
}

ExtensionCheckRemovalTree(folder, depth := 0)
{
    if depth > 32 || !IsPlainLauncherFolder(folder)
        throw Error("Unexpected extension directory.")
    Loop Files folder "\*", "FD"
    {
        if InStr(A_LoopFileAttrib, "L")
            throw Error("Extension contains a linked path.")
        if InStr(A_LoopFileAttrib, "D")
            ExtensionCheckRemovalTree(A_LoopFileFullPath, depth + 1)
    }
}

ExtensionDeleteOwnedContents(folder, top := false, depth := 0)
{
    if depth > 32 || !IsPlainLauncherFolder(folder)
        throw Error("Unexpected extension directory.")
    Loop Files folder "\*", "FD"
    {
        if InStr(A_LoopFileAttrib, "L")
            throw Error("Extension contains a linked path.")
        if top && A_LoopFileName = ".tes3np-package.ini"
            continue
        if InStr(A_LoopFileAttrib, "D")
        {
            ExtensionDeleteOwnedContents(A_LoopFileFullPath, false, depth + 1)
            DirDelete(A_LoopFileFullPath)
        }
        else
            FileDelete(A_LoopFileFullPath)
    }
}

RemoveOwnedExtensionPackage(folder)
{
    if !ExtensionOwnedPackage(folder)
        throw Error("Unverified extension package.")
    ExtensionCheckRemovalTree(folder)
    metadata := folder "\.tes3np-package.ini"
    raw := FileRead(metadata, "RAW")
    ExtensionDeleteOwnedContents(folder, true)
    FileDelete(metadata)
    try DirDelete(folder)
    catch
    {
        ; Keep registration available for retry if the final empty folder is locked.
        if IsPlainLauncherFolder(folder) && !FileExist(metadata)
        {
            stream := FileOpen(metadata, "w", "UTF-8-RAW")
            try stream.RawWrite(raw)
            finally stream.Close()
        }
        throw
    }
}

ExtensionRemovalDescription(item)
{
    message := "Remove " item.Name " permanently?" Chr(10) Chr(10)
        . "This deletes its installed package and all installation-owned settings, saved data, logs and temporary files."
    if item.Kind = "App"
        return message Chr(10) Chr(10) "Linked applications and their external files are not uninstalled." Chr(10) Chr(10) "This action cannot be undone."
    message .= Chr(10) Chr(10) "External or shared files outside this installation are not deleted automatically."
    return message Chr(10) Chr(10) "This action cannot be undone."
}


; Optional first-run import of an explicit, flat AppData file allowlist.
ExtensionLegacyDataSpec(folder)
{
    manifest := folder "\macro.ini"
    version := IniRead(manifest, "Macro", "DataProtocol", "")
    if version = ""
        return 0
    if version != "1"
        throw Error("Unsupported extension data protocol.")
    relative := IniRead(manifest, "Data", "LegacyAppData", "")
    list := IniRead(manifest, "Data", "LegacyFiles", "")
    if relative = "" && list = ""
        return 0
    if !RegExMatch(relative, "i)\A[a-z0-9_-][a-z0-9_. -]{0,79}\z")
        || RegExMatch(relative, "i)[ .]$|^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)") || list = ""
        throw Error("Invalid legacy data declaration.")
    names := [], seen := Map()
    seen.CaseSense := "Off"
    for value in StrSplit(list, "|")
    {
        if names.Length >= 8 || seen.Has(value)
            || !RegExMatch(value, "i)\A[a-z0-9][a-z0-9_.-]{0,79}\z")
            || !RegExMatch(value, "i)\.(ini|json|txt|dat|cfg|csv)$")
            || RegExMatch(value, "i)[.]$|^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)")
            throw Error("Invalid legacy data filename.")
        seen[value] := true
        names.Push(value)
    }
    return {Root: A_AppData "\" relative, Names: names}
}

PrepareExtensionData(item)
{
    data := ExtensionDataDirectory(item.Folder)
    spec := ExtensionLegacyDataSpec(item.Folder)
    if !IsObject(spec) || DirExist(data)
        return true
    if !FileExist(spec.Root)
        return true
    if !IsPlainLauncherFolder(spec.Root)
        throw Error("Legacy data directory cannot be copied safely.")
    names := [], text := ""
    for name in spec.Names
    {
        path := spec.Root "\" name
        attributes := FileExist(path)
        if attributes = ""
            continue
        if RegExMatch(attributes, "[DL]") || FileGetSize(path) > 2097152
            throw Error("Legacy data file cannot be copied safely.")
        names.Push(name)
        text .= (text = "" ? "" : Chr(10)) name
    }
    if !names.Length
        return true
    choices := [
        {Caption: "Copy Existing Data", Description: "Copy only the listed files. The original files remain untouched. Stop other writers first.", Action: "copy"},
        {Caption: "Start Fresh", Description: "Use an independent empty data directory.", Action: "fresh"},
        {Caption: "Cancel", Description: "Do not start this extension.", Action: "cancel"}]
    choice := ShowNativeMacroLaunchChoices("Extension Data",
        item.Name " can copy existing files from:" Chr(10) spec.Root Chr(10) Chr(10) text
        . Chr(10) Chr(10) "Only copy data you recognize. Other installations will keep their original files.", choices, 620)
    if !IsObject(choice) || choice.Action = "cancel"
        return false
    if choice.Action = "fresh"
    {
        ExtensionDataDirectory(item.Folder, true)
        return true
    }
    if choice.Action != "copy"
        return false
    if ExtensionLegacyWriterRunning(item, spec.Root)
    {
        MsgBox("Stop other extensions using the original data before copying it.", "Extension Data", "Icon!")
        return false
    }
    if !ExtensionCopyLegacyData(item.Folder, data, spec.Root, names)
        throw Error("Existing data changed or could not be copied. Original files were not modified.")
    return true
}

ExtensionCopyLegacyData(folder, data, source, names)
{
    if !IsPlainLauncherFolder(folder) || !IsPlainLauncherFolder(source)
        || data != folder "\.tes3np-data" || FileExist(data)
        return false
    stage := folder "\.tes3np-data-import-" NewLauncherFileId()
    if FileExist(stage)
        return false
    try
    {
        DirCreate(stage)
        hashes := Map()
        for name in names
        {
            if !RegExMatch(name, "i)\A[a-z0-9][a-z0-9_.-]{0,79}\z")
                return false
            from := source "\" name
            attrs := FileExist(from)
            if attrs = "" || RegExMatch(attrs, "[DL]") || FileGetSize(from) > 2097152
                return false
            digest := SHA256File(from)
            if !RegExMatch(digest, "\A[0-9a-f]{64}\z")
                return false
            FileCopy(from, stage "\" name)
            if SHA256File(stage "\" name) != digest
                return false
            hashes[name] := digest
        }
        if !IsPlainLauncherFolder(source) || FileExist(data)
            return false
        for name, digest in hashes
            if RegExMatch(FileExist(source "\" name), "[DL]") || SHA256File(source "\" name) != digest
                return false
        DirMove(stage, data)
        return true
    }
    finally
        if DirExist(stage)
            DeleteLauncherStagingTree(stage)
}


ExtensionLegacyWriterRunning(item, path)
{
    global MacroItems
    key := ExtensionPathKey(path)
    for other in MacroItems
    {
        if other = item || other.Kind != "Macro" || !MacroProcessRunning(other)
            continue
        for record in ExtensionScanPaths(other.Folder).Paths
            if ExtensionPathsOverlap(record.Key, key)
                return true
    }
    return false
}

ExtensionPathReviewFingerprint(folder)
{
    try
    {
        state := folder "\.tes3np-source-state.txt"
        attrs := FileExist(state)
        if attrs = "" || RegExMatch(attrs, "[DL]") || FileGetSize(state) > 262144
            return ""
        snapshot := MacroSourceSnapshot(folder)
        if !IsObject(snapshot) || !(FileRead(state, "UTF-8") == snapshot.Text)
            return ""
        digest := SHA256File(state)
        return RegExMatch(digest, "\A[0-9a-f]{64}\z") ? digest : ""
    }
    catch
        return ""
}

MarkExtensionPathReviewed(folder, status)
{
    if status != "clear" && status != "resolved" && status != "accepted"
        return false
    path := folder "\.tes3np-package.ini"
    attrs := FileExist(path)
    digest := ExtensionPathReviewFingerprint(folder)
    if digest = "" || attrs = "" || RegExMatch(attrs, "[DL]")
        return false
    try
    {
        IniWrite(status, path, "PathReview", "Status")
        IniWrite(digest, path, "PathReview", "SourceSha256")
        return IniRead(path, "PathReview", "SourceSha256", "") = digest
            && IniRead(path, "PathReview", "Status", "") = status
    }
    catch
        return false
}

ExtensionPathReviewCurrent(folder)
{
    path := folder "\.tes3np-package.ini"
    attrs := FileExist(path)
    if attrs = "" || RegExMatch(attrs, "[DL]")
        return false
    try
    {
        digest := ExtensionPathReviewFingerprint(folder)
        status := IniRead(path, "PathReview", "Status", "")
        return digest != "" && IniRead(path, "PathReview", "SourceSha256", "") = digest
            && (status = "clear" || status = "resolved" || status = "accepted")
    }
    catch
        return false
}

EnsureExtensionPathReviewed(item)
{
    if ExtensionPathReviewCurrent(item.Folder)
        return true
    before := MacroSourceSnapshot(item.Folder)
    status := CheckExtensionPathReview(item.Folder, item.Name, false, item.Folder)
    if !status
        return false
    after := MacroSourceSnapshot(item.Folder)
    if IsObject(before) && (!IsObject(after) || !(before.Text == after.Text))
        return false
    ; If no reliable source fingerprint exists, require another review next run.
    MarkExtensionPathReviewed(item.Folder, status)
    return true
}
