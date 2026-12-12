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
    scan := {Paths: [], Hotkeys: [], Unknown: false, Files: 0, Bytes: 0, Visited: 0,
        Evidence: {Records: [], Groups: [], References: [], Unknown: false}}
    try ExtensionScanFolder(folder, "", scan, 0)
    catch
        scan.Unknown := true, scan.Evidence.Unknown := true
    ; The legacy scan also catches literals in unsupported syntax. Do not
    ; turn those literals into file collisions, but do retain uncertainty.
    for reference in scan.Paths
    {
        represented := false
        for item in scan.Evidence.References
            if item.File = reference.File && item.Key = reference.Key
                represented := true
        if !represented
            for item in scan.Evidence.Records
                if item.File = reference.File && item.Key = reference.Key
                    represented := true
        if !represented
            scan.Evidence.Unknown := true
    }
    if scan.Files != 1 || scan.Evidence.Unknown
        for group in scan.Evidence.Groups
            group.Safe := false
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
            scan.Unknown := true, scan.Evidence.Unknown := true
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
        evidence := ExtensionEvidenceScanText(source, A_LoopFileFullPath, simple)
        for field in ["Records", "Groups", "References"]
            for item in evidence.%field%
            {
                if scan.Evidence.%field%.Length < 256
                    scan.Evidence.%field%.Push(item)
                else
                    scan.Evidence.Unknown := true
            }
        scan.Evidence.Unknown := scan.Evidence.Unknown || evidence.Unknown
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
    installed := [], peers := [], incomplete := false, totalBytes := 0
    for item in MacroItems
    {
        if item.Kind != "Macro" || item.Folder = exclude
            continue
        if installed.Length >= 128 || totalBytes >= 104857600
        {
            incomplete := true
            break
        }
        scan := ExtensionScanPaths(item.Folder)
        totalBytes += scan.Bytes
        installed.Push({Name: item.Name, Folder: item.Folder, Scan: scan})
        peers.Push({Name: item.Name, Folder: item.Folder, Scan: scan.Evidence})
    }
    result := ExtensionEvidenceConflicts(incoming.Evidence, peers)
    result.Scan := incoming
    result.External := [], result.Hotkeys := []
    result.Unknown := result.Unknown || incoming.Unknown || incomplete
    ; Unverified peer code cannot be promoted to a file collision.
    ; Surface uncertainty when the incoming package has external references.
    if incoming.Evidence.Records.Length || incoming.Evidence.References.Length
        for peer in peers
            if peer.Scan.Unknown
                result.Unknown := true
    if incomplete
        for item in result.Files
            item.Eligible := false
    represented := ExtensionEvidenceMap()
    for item in result.Files
        represented[item.Key] := true
    for item in result.Potential
        represented[item.Incoming.Key] := true
    for item in incoming.Evidence.Records
    {
        if represented.Has(item.Key)
            continue
        if item.Operation = "dircreate"
        {
            covered := false
            for exact in result.Files
                if ExtensionPathsOverlap(item.Key, exact.Key)
                    covered := true
            if covered
                continue
        }
        represented[item.Key] := true
        result.External.Push(item)
    }
    for item in incoming.Evidence.References
    {
        if represented.Has(item.Key)
            continue
        used := false
        for access in incoming.Evidence.Records
            if ExtensionPathsOverlap(item.Key, access.Key)
                used := true
        if used
            continue
        represented[item.Key] := true
        if result.External.Length < 256
            result.External.Push(item)
        else
            result.Unknown := true
    }
    for key in incoming.Hotkeys
        for other in installed
            for old in other.Scan.Hotkeys
                if old = key
                {
                    if result.Hotkeys.Length < 128
                        result.Hotkeys.Push({Key: key, Peer: other.Name, Identity: other.Folder})
                    else
                        result.Unknown := true
                    break
                }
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
    leaf := record.HasOwnProp("Leaf") ? record.Leaf : ""
    if leaf != "" && !ExtensionEvidenceSafeSuffix("\" leaf)
        return false
    replacement := record.Prefix 'A_ScriptDir "\.tes3np-data\' redirect (leaf = "" ? "" : "\" leaf) '"'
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

ExtensionReviewNeedsPrompt(review, verb)
{
    ; Running an installed extension is not another import review. External
    ; references and incomplete analysis alone identify no peer conflict.
    if verb = "Run"
        return !!(review.Files.Length || review.Potential.Length || review.Hotkeys.Length)
    return !!ExtensionReviewRows(review).Length
}

CheckExtensionPathReview(folder, name, allowRewrite := false, exclude := "", verb := "")
{
    if verb = ""
        verb := exclude = "" ? "Install" : "Continue"
    resolved := false
    Loop 2
    {
        before := MacroSourceSnapshot(folder)
        review := ExtensionReviewPaths(folder, exclude)
        if !IsObject(before)
            review.Unknown := true
        if !ExtensionReviewNeedsPrompt(review, verb)
        {
            after := MacroSourceSnapshot(folder)
            if IsObject(before) && (!IsObject(after) || !(after.Text == before.Text))
                throw Error("Extension source changed during review. Please retry.")
            ; Do not persist an unverified informational scan as an
            ; accepted or fully clear review. Recheck it on a later run.
            if verb = "Run" && ExtensionReviewRows(review).Length
                return "informational"
            return resolved ? "resolved" : "clear"
        }
        eligible := allowRewrite && IsObject(before) && ExtensionIsManualReviewStage(folder)
        choice := ShowExtensionFileConflictReview(name, review, verb, eligible)
        if !IsObject(choice)
            return false
        after := MacroSourceSnapshot(folder)
        if IsObject(before) && (!IsObject(after) || !(before.Text == after.Text))
            throw Error("Extension source changed during review. Please retry.")
        fresh := ExtensionReviewPaths(folder, exclude)
        if !IsObject(before)
            fresh.Unknown := true
        if !(ExtensionReviewEvidenceSignature(fresh) == ExtensionReviewEvidenceSignature(review))
            throw Error("Extension conflicts changed during review. Please retry.")
        if choice.Action = "accept"
            return "accepted"
        if choice.Action != "resolve" || !eligible
            return false
        groups := ExtensionReviewSelectedGroups(fresh, choice.Selected)
        if !groups.Length || groups.Length != choice.Selected.Count
            throw Error("Selected conflict groups are no longer eligible.")
        ; Validate every selected declaration and replace the single staged
        ; source only after the full rewrite and rescan have succeeded.
        if !ExtensionApplySelectedRedirects(folder, fresh, choice.Selected, before)
            throw Error("Could not safely redirect selected paths. Original upload unchanged.")
        ; Re-scan after all staged edits; never silently accept remaining or
        ; newly discovered conflicts. The second prompt has no rewrite action.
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
    status := CheckExtensionPathReview(item.Folder, item.Name, false, item.Folder, "Run")
    if !status
        return false
    after := MacroSourceSnapshot(item.Folder)
    if IsObject(before) && (!IsObject(after) || !(before.Text == after.Text))
        return false
    ; If no reliable source fingerprint exists, require another review next run.
    if status != "informational"
        MarkExtensionPathReviewed(item.Folder, status)
    return true
}

; Conservative source-level evidence for fixed external file accesses.
; This module does not execute package source or claim runtime observation.
; It uses the existing ExtensionExternalBase and ExtensionPathKey helpers.

ExtensionEvidenceMap()
{
    result := Map()
    result.CaseSense := "Off"
    return result
}

ExtensionEvidenceLine(source)
{
    quote := "", mask := "", code := "", escaped := false
    for char in StrSplit(source)
    {
        if escaped
        {
            code .= char, mask .= " ", escaped := false
            continue
        }
        if quote != ""
        {
            code .= char, mask .= " "
            if char = Chr(96)
                escaped := true
            else if char = quote
                quote := ""
            continue
        }
        if char = ";" && (code = "" || RegExMatch(SubStr(code, -1), "\s"))
            break
        code .= char
        if char = Chr(34) || char = Chr(39)
            quote := char, mask .= " "
        else
            mask .= char
    }
    return {Code: Trim(code), Mask: Trim(mask), Complete: quote = "" && !escaped}
}

; Split only top-level call arguments. Refuse malformed strings and delimiters.
ExtensionEvidenceArguments(source)
{
    args := [], part := "", quote := "", depth := 0, escaped := false
    for char in StrSplit(source)
    {
        if escaped
        {
            part .= char, escaped := false
            continue
        }
        if quote != ""
        {
            part .= char
            if char = Chr(96)
                escaped := true
            else if char = quote
                quote := ""
            continue
        }
        if char = Chr(34) || char = Chr(39)
            quote := char
        else if InStr("([{", char)
            depth += 1
        else if InStr(")]}", char)
        {
            depth -= 1
            if depth < 0
                return 0
        }
        else if char = "," && !depth
        {
            args.Push(Trim(part)), part := ""
            continue
        }
        part .= char
    }
    if depth || quote != "" || escaped
        return 0
    args.Push(Trim(part))
    return args
}

ExtensionEvidenceLiteral(source)
{
    if StrLen(source) < 2
        return ""
    quote := SubStr(source, 1, 1)
    if (quote != Chr(34) && quote != Chr(39)) || SubStr(source, -1) != quote
        return ""
    value := SubStr(source, 2, -1)
    ; Do not interpret AHK escapes or embedded quotes as literal path data.
    if InStr(value, quote) || InStr(value, Chr(96)) || RegExMatch(value, "[\x00-\x1f]")
        return ""
    return value
}

ExtensionEvidenceSafeSuffix(value)
{
    ; No traversal, device names, alternate streams, wildcard or trailing
    ; Windows-normalized spaces/dots in the supported fixed-path grammar.
    if value = "" || !RegExMatch(value, 'i)\A\\[a-z0-9_ .-]+(?:\\[a-z0-9_ .-]+)*\z')
        return false
    for leaf in StrSplit(SubStr(value, 2), "\")
        if RegExMatch(leaf, 'i)\A(?:\.{1,2}|(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\..*)?)\z|[ .]\z')
            return false
    return true
}

; A fixed absolute literal, known external base, or a previously observed
; alias, followed by zero or more fixed suffixes. Never evaluate expressions.
ExtensionEvidenceExpression(expression, aliases)
{
    expression := Trim(expression)
    if expression = ""
        return 0
    literal := ExtensionEvidenceLiteral(expression)
    if literal != ""
    {
        ; Only ordinary fixed drive/UNC paths are exact evidence here.
        ; Ambiguous device paths, dot segments, ADS and trailing dots/spaces
        ; must not be equated with a proven file target.
        normalized := StrReplace(literal, "/", "\")
        if RegExMatch(normalized, 'i)\A[a-z]:\\', &drive)
            suffix := SubStr(normalized, 3)
        else if RegExMatch(normalized, 'i)\A\\\\[^\\]+\\[^\\]+', &share)
            suffix := SubStr(normalized, StrLen(share[0]) + 1)
        else
            return 0
        if !ExtensionEvidenceSafeSuffix(suffix)
            return 0
        key := ExtensionPathKey(normalized)
        return key = "" ? 0 : {Key: key, Group: 0, Local: false, Alias: ""}
    }
    if !RegExMatch(expression, 'i)\A([a-z_][a-z0-9_]*)(.*)\z', &parts)
        return 0
    variable := parts[1], rest := Trim(parts[2]), group := 0, localPath := false
    if aliases.Has(variable)
    {
        known := aliases[variable]
        path := known.Key, group := known.Group, localPath := known.Local
    }
    else if variable = "A_ScriptDir"
        path := "", localPath := true
    else
    {
        path := ExtensionExternalBase(variable)
        if path = ""
            return 0
    }
    while rest != ""
    {
        ; AHK implicit concatenation and explicit dot concatenation.
        if SubStr(rest, 1, 1) = "."
            rest := LTrim(SubStr(rest, 2))
        if !RegExMatch(rest, '\A("[^"\r\n]*")(.*)\z', &token)
            return 0
        suffix := ExtensionEvidenceLiteral(token[1])
        if !ExtensionEvidenceSafeSuffix(suffix)
            return 0
        path .= suffix
        rest := Trim(token[2])
    }
    if localPath
        return {Key: path, Group: group, Local: true, Alias: variable}
    key := ExtensionPathKey(path)
    return key = "" ? 0 : {Key: key, Group: group, Local: false, Alias: variable}
}

; Return [argument position, access mode, object type]. Do not label a
; directory operation as an exact file access or a FileExist as a write.
ExtensionEvidenceOperation(name, args)
{
    switch StrLower(name)
    {
        case "fileread", "iniread", "filegetsize":
            return [[1, "read", "file"]]
        case "fileappend":
            return [[2, "write", "file"]]
        case "iniwrite":
            return [[2, "write", "file"]]
        case "inidelete", "filedelete":
            return [[1, "write", "file"]]
        case "filecopy":
            return [[1, "read", "file"], [2, "write", "unknown"]]
        case "filemove":
            return [[1, "write", "file"], [2, "write", "unknown"]]
        case "filesetattrib", "filesettime":
            return [[2, "write", "unknown"]]
        case "filegettime", "filegetattrib":
            return [[1, "read", "unknown"]]
        case "dircreate", "dirdelete":
            return [[1, "write", "directory"]]
        case "dircopy":
            return [[1, "read", "directory"], [2, "write", "directory"]]
        case "dirmove":
            return [[1, "write", "directory"], [2, "write", "directory"]]
        case "fileexist", "direxist":
            return [[1, "read", "unknown"]]
        case "fileopen":
            if args.Length < 2
                return [[1, "read", "file"]]
            mode := StrLower(ExtensionEvidenceLiteral(args[2]))
            if mode = "r"
                return [[1, "read", "file"]]
            if mode = "w" || mode = "a" || mode = "rw" || mode = "wr"
                return [[1, "write", "file"]]
            return [[1, "unknown", "file"]]
    }
    return []
}

ExtensionEvidenceAdd(scan, item)
{
    if scan.Records.Length >= 256
    {
        scan.Unknown := true
        return
    }
    scan.Records.Push(item)
    if IsObject(item.Group)
        item.Group.Uses += 1
}

ExtensionEvidenceInvalidateAliases(aliases, mask, allowed := "")
{
    for variable, known in aliases
        if IsObject(known.Group) && RegExMatch(mask, "i)\b" variable "\b")
            && variable != allowed
            known.Group.Safe := false
}

; Bounded straight-line evidence. Calls inside unsupported expressions and
; unresolved dynamic paths are explicitly uncertain, not guessed filenames.
; Rewriting is restricted further to simple, single-scope source.
ExtensionEvidenceScanText(source, file, simple := false)
{
    scan := {Records: [], Groups: [], References: [], Unknown: false}
    aliases := ExtensionEvidenceMap()
    inComment := false, inContinuation := false, lineNo := 0, rewriteSafe := true
    ; Complex control flow/scopes/includes are not eligible for auto rewrite.
    ; Still collect directly recognizable evidence conservatively.
    if RegExMatch(source, 'im)^\s*(?:#Include\b|(?:if|else|for|while|loop|try|catch|finally|switch|class)\b|[{}()]|\w+\([^()\r\n]*\)\s*\{)')
        simple := false
    for raw in StrSplit(source, Chr(10))
    {
        lineNo += 1
        line := RTrim(raw, Chr(13)), trimmed := Trim(line)
        if StrLen(line) > 65536
        {
            scan.Unknown := true, rewriteSafe := false
            for variable, known in aliases
                if IsObject(known.Group)
                    known.Group.Safe := false
            aliases := ExtensionEvidenceMap()
            continue
        }
        if inContinuation
        {
            if SubStr(trimmed, 1, 1) = ")"
                inContinuation := false
            continue
        }
        if SubStr(trimmed, 1, 1) = "("
        {
            inContinuation := true, scan.Unknown := true, rewriteSafe := false
            aliases := ExtensionEvidenceMap()
            continue
        }
        if InStr(trimmed, "/*") = 1
        {
            inComment := true
            scan.Unknown := true, rewriteSafe := false
            aliases := ExtensionEvidenceMap()
        }
        if inComment
        {
            if InStr(trimmed, "*/")
                inComment := false
            continue
        }
        if trimmed = "" || SubStr(trimmed, 1, 1) = ";"
            continue
        lex := ExtensionEvidenceLine(line)
        if !lex.Complete
        {
            scan.Unknown := true, simple := false, rewriteSafe := false
            for variable, known in aliases
                if IsObject(known.Group)
                    known.Group.Safe := false
            aliases := ExtensionEvidenceMap()
            continue
        }
        if RegExMatch(lex.Mask, 'i)\A(?:[{}()]|(?:if|else|for|while|loop|try|catch|finally|switch|class)\b|#Include\b)')
        {
            for variable, known in aliases
                if IsObject(known.Group)
                    known.Group.Safe := false
            aliases := ExtensionEvidenceMap()
            rewriteSafe := false
            if RegExMatch(lex.Mask, 'i)\b(?:A_AppData(?:Common)?|A_Temp|A_MyDocuments|A_Desktop(?:Common)?|A_WorkingDir|EnvGet|FileRead|FileAppend|FileOpen|FileCopy|FileMove|FileDelete|IniRead|IniWrite|IniDelete|DirCreate|DirDelete|DirMove|DirCopy|RegWrite|RegDelete)\b')
                scan.Unknown := true
            continue
        }
        if RegExMatch(lex.Code, 'i)\A(?:(?:global|local|static)\s+)?([a-z_][a-z0-9_]*)\s*:=\s*(.+)\z', &assignment)
        {
            variable := assignment[1]
            value := ExtensionEvidenceExpression(assignment[2], aliases)
            if IsObject(value)
            {
                if aliases.Has(variable) && IsObject(aliases[variable].Group)
                    aliases[variable].Group.Safe := false
                if !value.Local && !IsObject(value.Group) && simple && scan.Groups.Length < 256
                    && RegExMatch(line, 'i)\A(\s*(?:(?:global|local|static)\s+)?[a-z_][a-z0-9_]*\s*:=\s*)(A_AppDataCommon|A_AppData|A_Temp|A_MyDocuments|A_DesktopCommon|A_Desktop)\s+"(\\[^"\r\n]+)"\s*\z', &decl)
                    && ExtensionEvidenceSafeSuffix(decl[3])
                {
                    value.Group := {File: file, Line: line, LineNo: lineNo, Prefix: decl[1],
                        Key: value.Key, Safe: true, Uses: 0, Directory: false, Leaf: ""}
                    scan.Groups.Push(value.Group)
                }
                aliases[variable] := value
                if !value.Local
                {
                    if scan.References.Length < 256
                        scan.References.Push({Key: value.Key, File: file, LineNo: lineNo, Group: value.Group})
                    else
                        scan.Unknown := true
                }
                ; A source declaration alone does not establish a file access.
                continue
            }
            if aliases.Has(variable)
            {
                if IsObject(aliases[variable].Group)
                    aliases[variable].Group.Safe := false
                aliases.Delete(variable)
            }
            ; Unsupported assignments may hide a reference or reassignment.
            rewriteSafe := false
            callText := assignment[2]
        }
        else
            callText := lex.Code
        if RegExMatch(callText, 'i)\A([a-z_][a-z0-9_]*)\s*\((.*)\)\z', &call)
        {
            args := ExtensionEvidenceArguments(call[2])
            if !IsObject(args)
            {
                scan.Unknown := true, rewriteSafe := false
                for variable, known in aliases
                    if IsObject(known.Group)
                        known.Group.Safe := false
                aliases := ExtensionEvidenceMap()
                continue
            }
            operations := ExtensionEvidenceOperation(call[1], args)
            if operations.Length
            {
                used := ExtensionEvidenceMap()
                for operation in operations
                {
                    if args.Length < operation[1]
                    {
                        scan.Unknown := true
                        continue
                    }
                    value := ExtensionEvidenceExpression(args[operation[1]], aliases)
                    if !IsObject(value)
                    {
                        if args[operation[1]] != '"*"' && args[operation[1]] != '"**"'
                            scan.Unknown := true
                        rewriteSafe := false
                        continue
                    }
                    if value.Alias != ""
                        used[value.Alias] := operation[1]
                    if value.Local
                        continue
                    item := {Key: value.Key, Access: operation[2], Kind: operation[3],
                        Operation: StrLower(call[1]), File: file, LineNo: lineNo, Group: value.Group}
                    ExtensionEvidenceAdd(scan, item)
                    if IsObject(value.Group)
                    {
                        if item.Kind = "directory" && item.Key = value.Group.Key
                            value.Group.Directory := true
                        if item.Kind = "file" && item.Key = value.Group.Key
                        {
                            SplitPath(item.Key, &leaf)
                            value.Group.Leaf := leaf
                        }
                        if item.Kind = "unknown" || item.Access = "unknown"
                            || (item.Kind = "directory" && item.Operation != "dircreate")
                            value.Group.Safe := false
                    }
                }
                ; Any use outside recognized path argument positions is not
                ; safe to rewrite. In particular, do not change data strings.
                for index, arg in args
                {
                    pathArgument := false
                    for operation in operations
                        if operation[1] = index
                            pathArgument := true
                    if !pathArgument
                    {
                        dataMask := ExtensionEvidenceLine(arg).Mask
                        if !RegExMatch(dataMask, 'i)\A(?:\s|[0-9.,+-]|Chr\(\s*[0-9]+\s*\))*\z')
                            rewriteSafe := false
                    }
                }
                for variable, known in aliases
                {
                    if !IsObject(known.Group)
                        continue
                    for index, arg in args
                        if RegExMatch(ExtensionEvidenceLine(arg).Mask, "i)\b" variable "\b")
                            && (!used.Has(variable) || used[variable] != index)
                            known.Group.Safe := false
                }
                continue
            }
        }
        if !RegExMatch(lex.Mask, 'i)\A(?:#Requires\b.*|#SingleInstance\b.*|Persistent\(\))\z')
        {
            rewriteSafe := false
            ; Unsupported calls/mutations may change variables. Do not
            ; report later uses of a stale alias as a fixed target.
            for variable, known in aliases
                if IsObject(known.Group)
                    known.Group.Safe := false
            aliases := ExtensionEvidenceMap()
        }
        if RegExMatch(lex.Mask, 'i)\b(?:A_AppData(?:Common)?|A_Temp|A_MyDocuments|A_Desktop(?:Common)?|A_WorkingDir|EnvGet|FileRead|FileAppend|FileOpen|FileCopy|FileMove|FileDelete|IniRead|IniWrite|IniDelete|DirCreate|DirDelete|DirMove|DirCopy|RegWrite|RegDelete)\b')
            scan.Unknown := true
    }
    for group in scan.Groups
    {
        if !simple || !rewriteSafe || scan.Unknown || !group.Uses || (group.Directory && group.Leaf != "")
            group.Safe := false
        ; A fixed declaration used only as a file or only as a directory.
        for item in scan.Records
            if item.Group = group && item.Kind = "file" && item.Key != group.Key
            {
                ; A declaration with descendant files is a linked directory.
                if group.Leaf != ""
                    group.Safe := false
                group.Directory := true
            }
        if !group.Directory && group.Leaf = ""
            group.Safe := false
    }
    return scan
}

; Merge exact statically identified file accesses. Read/read is not a
; write collision. Directory/unknown findings remain separate.
ExtensionEvidenceConflicts(incoming, peers)
{
    result := {Files: [], Potential: [], Unknown: incoming.Unknown}
    seen := ExtensionEvidenceMap(), comparisons := 0
    for item in incoming.Records
    {
        if item.Kind != "file"
            continue
        for peer in peers
        {
            for other in peer.Scan.Records
            {
                if ++comparisons > 250000
                    return ExtensionEvidenceIncomplete(result)
                if other.Kind != "file" || item.Key != other.Key
                    || (item.Access != "write" && other.Access != "write")
                    continue
                if !seen.Has(item.Key)
                {
                    if result.Files.Length >= 256
                    {
                        result.Unknown := true
                        continue
                    }
                    entry := {Key: item.Key, Incoming: [], Peers: [], Groups: []}
                    seen[item.Key] := entry
                    result.Files.Push(entry)
                }
                entry := seen[item.Key]
                identity := peer.HasOwnProp("Folder") ? peer.Folder : peer.Name
                if entry.Incoming.Length < 256
                    entry.Incoming.Push(item)
                else
                    result.Unknown := true
                peerKnown := false
                for knownPeer in entry.Peers
                    if knownPeer.Identity = identity
                        peerKnown := true
                if !peerKnown
                {
                    if entry.Peers.Length < 128
                        entry.Peers.Push({Name: peer.Name, Identity: identity, Record: other})
                    else
                        result.Unknown := true
                }
                if IsObject(item.Group)
                {
                    known := false
                    for group in entry.Groups
                        if group = item.Group
                            known := true
                    if !known
                        entry.Groups.Push(item.Group)
                }
            }
        }
    }
    ; A file touched through more than one declaration cannot be redirected
    ; by pretending one declaration represents every incoming access.
    for entry in result.Files
    {
        entry.Eligible := entry.Groups.Length = 1 && entry.Groups[1].Safe
        if entry.Eligible
            for item in incoming.Records
                if item.Kind = "file" && item.Key = entry.Key
                    && (!IsObject(item.Group) || item.Group != entry.Groups[1])
                    entry.Eligible := false
    }
    ; Redirecting a declaration must not relocate an unrelated file
    ; without consent. Only groups whose file accesses are all shown as
    ; exact conflicts are selectable; routine DirCreate remains context.
    for entry in result.Files
        for group in entry.Groups
            for item in incoming.Records
            {
                if !IsObject(item.Group) || item.Group != group
                    continue
                if item.Kind = "file" && !seen.Has(item.Key)
                    group.Safe := false
                if item.Kind = "directory"
                {
                    ; Creation of ancestors of the affected files is needed
                    ; for redirection. Unrelated directory targets are not.
                    covered := false
                    for target in result.Files
                    {
                        if InStr(target.Key, item.Key "\") != 1
                            continue
                        for dependency in target.Groups
                            if dependency = group
                                covered := true
                        if covered
                            break
                    }
                    if !covered
                        group.Safe := false
                }
            }
    for entry in result.Files
        if entry.Eligible && !entry.Groups[1].Safe
            entry.Eligible := false
    ; If any conflict through a declaration is ineligible, do not offer
    ; another linked file as independently resolvable.
    for entry in result.Files
        if !entry.Eligible
            for group in entry.Groups
                group.Safe := false
    for entry in result.Files
        if entry.Eligible && !entry.Groups[1].Safe
            entry.Eligible := false
    ; Distinct files under a shared directory are not a fabricated exact
    ; conflict. Keep explicit potential findings separately, with peer identity.
    possible := ExtensionEvidenceMap()
    for item in incoming.Records
        for peer in peers
            for other in peer.Scan.Records
            {
                if ++comparisons > 500000
                    return ExtensionEvidenceIncomplete(result)
                if item.Kind = "file" && other.Kind = "file"
                    continue
                if !ExtensionPathsOverlap(item.Key, other.Key)
                    || (item.Access = "read" && other.Access = "read")
                    continue
                identity := peer.HasOwnProp("Folder") ? peer.Folder : peer.Name
                ; Idempotent creation of a directory is context, not a
                ; second collision for a known shared file. Retain other
                ; directory operations and distinct-file shared roots.
                creationOnly := (item.Kind = "file" || item.Operation = "dircreate")
                    && (other.Kind = "file" || other.Operation = "dircreate")
                if creationOnly
                {
                    represented := false
                    for exact in result.Files
                    {
                        if item.Kind = "file" && item.Key != exact.Key
                            continue
                        if other.Kind = "file" && other.Key != exact.Key
                            continue
                        if !ExtensionPathsOverlap(item.Key, exact.Key) || !ExtensionPathsOverlap(other.Key, exact.Key)
                            continue
                        for knownPeer in exact.Peers
                            if knownPeer.Identity = identity
                                represented := true
                        if represented
                            break
                    }
                    if represented
                        continue
                    ; Group routine directory creation by shared ancestor.
                    root := StrLen(item.Key) <= StrLen(other.Key) ? item.Key : other.Key
                    key := "creation" Chr(10) root Chr(10) identity
                }
                else
                    key := item.Key Chr(10) other.Key Chr(10) identity
                if possible.Has(key)
                    continue
                if result.Potential.Length >= 256
                {
                    result.Unknown := true
                    continue
                }
                possible[key] := true
                result.Potential.Push({Incoming: item, Installed: other, Peer: peer.Name, Identity: identity})
            }
    ; Incomplete evidence is never sufficient to offer automatic changes.
    if result.Unknown
        for entry in result.Files
            entry.Eligible := false
    return result
}

ExtensionEvidenceIncomplete(result)
{
    result.Unknown := true
    for entry in result.Files
        entry.Eligible := false
    return result
}

ExtensionEvidenceSelectedCount(files, selected)
{
    count := 0
    for item in files
        if item.Eligible && selected.Has(item.Groups[1].LineNo ":" item.Groups[1].File)
            count += 1
    return count
}

ExtensionEvidenceResolveCaption(count)
{
    return "Resolve " (count > 10 ? "10+" : count) (count = 1 ? " Conflict" : " Conflicts") " and Install"
}

; Native conflict review uses the shared gold prompt, themed controls,
; accessibility and deferred input lifecycle.

ExtensionReviewGroupId(group)
{
    return group.LineNo ":" group.File
}

ExtensionReviewSelectedGroups(review, selected)
{
    result := []
    seen := ExtensionEvidenceMap()
    for item in review.Files
    {
        if !item.Eligible
            continue
        group := item.Groups[1], id := ExtensionReviewGroupId(group)
        if selected.Has(id) && !seen.Has(id)
        {
            seen[id] := true
            result.Push(group)
        }
    }
    return result
}

ExtensionReviewPeerNames(item)
{
    names := ""
    for peer in item.Peers
        names .= (names = "" ? "" : ", ") peer.Name
    return names
}

ExtensionReviewRows(review)
{
    rows := []
    for item in review.Files
    {
        SplitPath(item.Key, &leaf)
        group := item.Eligible ? ExtensionReviewGroupId(item.Groups[1]) : ""
        linked := 0
        if group != ""
            for other in review.Files
                if other.Eligible && ExtensionReviewGroupId(other.Groups[1]) = group
                    linked += 1
        detail := group = "" ? "The launcher cannot separate this file automatically." : linked > 1
            ? "These " linked " files must be fixed together."
            : "The launcher can make this extension use a separate file."
        rows.Push({Name: leaf, Path: item.Key, Peer: ExtensionReviewPeerNames(item),
            Group: group, Detail: "Also used by: " ExtensionReviewPeerNames(item) Chr(13) Chr(10) detail,
            Resolution: group = "" ? "Cannot fix" : linked > 1 ? "Linked (" linked ")" : "Can fix"})
    }
    for item in review.Potential
    {
        rows.Push({Name: "Possible shared files", Path: item.Incoming.Key,
            Peer: item.Peer, Group: "", Detail: "These extensions may use the same files or folder. No matching file was confirmed." Chr(13) Chr(10)
            . "Other path: " item.Installed.Key})
    }
    for item in review.External
        rows.Push({Name: "Files outside extension", Path: item.Key, Peer: "",
            Group: "", Detail: "This extension refers to files outside its own folder. No matching file in another extension was confirmed."})
    for item in review.Hotkeys
        rows.Push({Name: "Possible shared hotkey", Path: "", Peer: item.Peer,
            Group: "", Detail: item.Key})
    if review.Unknown
        rows.Push({Name: "Other file use unclear", Path: "", Peer: "", Group: "",
            Detail: "The launcher could not check every operation or file path. This is not a confirmed conflict."})
    return rows
}

ExtensionReviewActionCaption(count, verb)
{
    return "Fix " (count > 10 ? "10+" : count) (count = 1 ? " File" : " Files") " and " verb
}

ExtensionReviewAcceptCaption(count, verb)
{
    return verb " Anyway"
}

ExtensionReviewSetRowCheck(list, row, checked, eligible)
{
    ; LVS_EX_CHECKBOXES uses state image indices 1/2. Index zero removes
    ; the state image from ineligible rows rather than offering a fake option.
    desired := eligible ? (checked ? 0x2000 : 0x1000) : 0
    if ExtensionReviewRowCheck(list, row) = desired
        return
    item := Buffer(A_PtrSize = 8 ? 88 : 60, 0)
    NumPut("UInt", 0xF000, item, 16)
    NumPut("UInt", desired, item, 12)
    if !DllCall("SendMessageW", "Ptr", list.Hwnd, "UInt", 0x102B, "Ptr", row - 1, "Ptr", item, "Ptr")
        throw Error("Conflict selection could not be updated.")
}

ExtensionReviewRowCheck(list, row)
{
    return DllCall("SendMessageW", "Ptr", list.Hwnd, "UInt", 0x102C,
        "Ptr", row - 1, "Ptr", 0xF000, "Ptr") & 0xF000
}

ExtensionReviewSelectionMatches(state)
{
    if state.List.GetCount() != state.Rows.Length
        return false
    for index, row in state.Rows
    {
        if !(state.List.GetText(index, 1) == row.Name) || !(state.List.GetText(index, 4) == row.Path)
            return false
        expected := row.Group = "" ? 0 : state.Selected.Has(row.Group) ? 0x2000 : 0x1000
        if ExtensionReviewRowCheck(state.List, index) != expected
            return false
    }
    return true
}

; Native ListView notifications may be interrupted by a close action.
; Keep the controls alive until every active review callback has returned.
ExtensionReviewRun(state, callback, args*)
{
    previousCritical := A_IsCritical
    Critical("On")
    try
    {
        if state.Closed
            return
        state.CallbackDepth += 1
        try return callback.Call(state, args*)
        finally
        {
            state.CallbackDepth -= 1
            if !state.CallbackDepth && state.PendingClose != "" && !state.Closed
            {
                action := state.PendingClose
                state.PendingClose := ""
                SetTimer(ExtensionReviewClose.Bind(state, action), -1)
            }
        }
    }
    finally Critical(previousCritical)
}

ExtensionReviewRefresh(state)
{
    return ExtensionReviewRun(state, ExtensionReviewRefreshCore)
}

ExtensionReviewRefreshCore(state)
{
    if state.Closed
        return
    state.Syncing := true
    try
    {
        for index, row in state.Rows
        {
            eligible := row.Group != ""
            checked := eligible && state.Selected.Has(row.Group)
            ExtensionReviewSetRowCheck(state.List, index, checked, eligible)
            status := !eligible ? "Review only" : checked ? "Will fix" : "Leave as is"
            if state.List.GetText(index, 3) != status
                state.List.Modify(index, "Col3", status)
        }
        count := ExtensionEvidenceSelectedCount(state.Review.Files, state.Selected)
        state.Count.Text := count " to fix | " (state.Review.Files.Length - count) " left unchanged"
        other := state.Rows.Length - state.Review.Files.Length
        if other
            state.Count.Text .= Chr(10) other (other = 1 ? " other concern to review" : " other concerns to review")
        state.Resolve.Text := ExtensionReviewActionCaption(count, state.Verb)
        state.Resolve.Enabled := count > 0
        total := 0
        for row in state.Rows
            if row.Group != ""
                total += 1
        state.All.Enabled := total > 0
        state.All.Value := total > 0 && count = total ? 1 : 0
        DllCall("RedrawWindow", "Ptr", state.Resolve.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x0121)
    }
    finally state.Syncing := false
}

; Reconcile only actual differences from the last published group selection.
; Called by the modal owner loop and immediately before resolving.
ExtensionReviewReconcile(state, *)
{
    if state.Closed || state.Syncing || state.Closing || state.CallbackDepth || state.PendingClose != ""
        return false
    return ExtensionReviewRun(state, ExtensionReviewReconcileCore)
}

ExtensionReviewReconcileCore(state)
{
    if state.Closed || state.Syncing || state.Closing
        return false
    total := 0
    for row in state.Rows
        if row.Group != ""
            total += 1
    count := ExtensionEvidenceSelectedCount(state.Review.Files, state.Selected)
    expectedAll := total > 0 && count = total
    ; BM_GETCHECK is also used by the external native-state diagnostic.
    actualAll := DllCall("SendMessageW", "Ptr", state.All.Hwnd, "UInt", 0x00F0,
        "Ptr", 0, "Ptr", 0, "Ptr") = 1
    if total && (actualAll != expectedAll)
    {
        state.Selected.Clear()
        if actualAll
            for row in state.Rows
                if row.Group != ""
                    state.Selected[row.Group] := true
        ExtensionReviewRefresh(state)
        return true
    }
    changes := ExtensionEvidenceMap()
    repair := false
    for index, row in state.Rows
    {
        actual := ExtensionReviewRowCheck(state.List, index)
        if row.Group = ""
        {
            if actual
                repair := true
            continue
        }
        expected := state.Selected.Has(row.Group) ? 0x2000 : 0x1000
        if actual = expected
            continue
        if actual != 0x1000 && actual != 0x2000
        {
            repair := true
            continue
        }
        ; A linked group follows the changed row, not its unchanged peers.
        ; If simultaneous changes disagree, favor leaving the files unchanged.
        checked := actual = 0x2000
        changes[row.Group] := checked && (!changes.Has(row.Group) || changes[row.Group])
    }
    for group, checked in changes
    {
        if checked
            state.Selected[group] := true
        else if state.Selected.Has(group)
            state.Selected.Delete(group)
    }
    if changes.Count || repair
    {
        ExtensionReviewRefresh(state)
        return true
    }
    return false
}

ExtensionReviewCheckRow(state, control, row, checked)
{
    return ExtensionReviewRun(state, ExtensionReviewCheckRowCore, control, row, checked)
}

ExtensionReviewCheckRowCore(state, control, row, checked)
{
    if state.Closed || state.Syncing || row < 1 || row > state.Rows.Length
        return
    ; Direct fixture calls use the same live-state reconciliation.
    ExtensionReviewReconcileCore(state)
}

ExtensionReviewToggleAll(state, control, *)
{
    return ExtensionReviewRun(state, ExtensionReviewToggleAllCore, control)
}

ExtensionReviewToggleAllCore(state, control)
{
    if state.Closed || state.Syncing
        return
    ExtensionReviewReconcileCore(state)
}

ExtensionReviewSelectRow(state, *)
{
    return ExtensionReviewRun(state, ExtensionReviewSelectRowCore)
}

ExtensionReviewSelectRowCore(state)
{
    if state.Closed
        return
    index := state.List.GetNext()
    if !index || index > state.Rows.Length
    {
        state.Detail.Value := "", state.Copy.Enabled := false
        return
    }
    row := state.Rows[index]
    state.Detail.Value := row.Detail (row.Path = "" ? "" : Chr(13) Chr(10) Chr(13) Chr(10) "File path:" Chr(13) Chr(10) row.Path)
    state.Copy.Enabled := row.Path != ""
}

ExtensionReviewCopyPath(state, *)
{
    return ExtensionReviewRun(state, ExtensionReviewCopyPathCore)
}

ExtensionReviewCopyPathCore(state)
{
    if state.Closed
        return
    index := state.List.GetNext()
    if index && index <= state.Rows.Length && state.Rows[index].Path != ""
        A_Clipboard := state.Rows[index].Path
}

ExtensionReviewClose(state, action, *)
{
    previousCritical := A_IsCritical
    Critical("On")
    try
    {
        if state.Closed || state.Closing
            return
        ; Critical buffers ordinary GUI events and timers, but native message
        ; callbacks can still interrupt. Never destroy controls in a callback
        ; that another active review callback is still using.
        if state.CallbackDepth
        {
            if state.PendingClose = "" || action = "cancel"
                state.PendingClose := action
            return
        }
        ; If the native selection changed before this click was dispatched,
        ; refresh it and require a fresh confirmation of the updated count.
        if action = "resolve" && ExtensionReviewReconcileCore(state)
            return
        state.Closing := true
        try
        {
            if action = "resolve"
            {
                if ExtensionEvidenceSelectedCount(state.Review.Files, state.Selected) = 0
                    return
                if !ExtensionReviewSelectionMatches(state)
                {
                    ExtensionReviewRefresh(state)
                    return
                }
            }
            state.Value := action = "cancel" ? 0 : {Action: action, Selected: state.Selected.Clone()}
            state.Closed := true
            state.PendingClose := ""
            CloseGoldNativePrompt(state.Panel)
        }
        finally state.Closing := false
    }
    finally Critical(previousCritical)
}


ExtensionReviewAddAction(panel, y, width, caption, description, action, alternatives := unset)
{
    global ButtonFaces
    button := AddStyledButton(panel, 28, y, width, 48, caption, action)
    ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
    extent := MeasureAccessibleWrappedText(button, caption, Max(1, width - 24))
    ; Reserve space for every dynamic caption before scaling the dialog.
    if IsSet(alternatives)
        for alternative in alternatives
            extent := Max(extent, MeasureAccessibleWrappedText(button, alternative, Max(1, width - 24)))
    height := Max(48, extent + 20)
    MoveStyledButton(button, 28, y, width, height)
    y += height + 6
    if description != ""
    {
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, width, 20, description, true) + 10
    }
    return {Button: button, NextY: y}
}

ShowExtensionFileConflictReview(name, review, verb := "Install", allowRewrite := false)
{
    global CharacterPage, LauncherGui, ButtonFaces
    panel := 0
    owner := IsObject(CharacterPage) && DllCall("IsWindowVisible", "Ptr", CharacterPage.Hwnd)
        ? CharacterPage.Hwnd : LauncherGui.Hwnd
    state := {Owner: owner, OwnerDisabled: false, Panel: 0, Closed: false,
        Value: 0, Review: review, Verb: verb, Rows: [], Selected: ExtensionEvidenceMap(), Syncing: true,
        CallbackDepth: 0, PendingClose: "", Closing: false}
    try
    {
        width := 820, contentWidth := width - 56
        panel := CreateGoldNativePrompt(owner, "tes3np - Extension Conflict Detected", width, 400)
        state.Panel := panel
        panel.ExtensionReviewState := state
        y := 20
        heading := review.Files.Length ? "Extension Conflict Detected"
            : verb = "Run" ? "Possible Extension Conflict" : "Extension Resource Review"
        SetAccessibleTextFont(panel, "s17 Bold cC5A45C", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 34, heading, true) + 8
        SetAccessibleTextFont(panel, "s10 Bold cD98B81", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 20, verb = "Install" ? "NEW EXTENSION" : verb = "Run" ? "EXTENSION TO RUN"
                : verb = "Update" ? "EXTENSION TO UPDATE" : "EXTENSION BEING REVIEWED", true) + 2
        SetAccessibleTextFont(panel, "s12 Bold cEF9185", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 26, name, true) + 4
        peers := ExtensionEvidenceMap()
        for item in review.Files
            for peer in item.Peers
                peers[peer.Identity] := peer.Name
        for item in review.Potential
            peers[item.Identity] := item.Peer
        for item in review.Hotkeys
            peers[item.Identity] := item.Peer
        if peers.Count
        {
            SetAccessibleTextFont(panel, "s10 Bold cBCA572", LauncherThemeFont())
            y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 20,
                "ALREADY INSTALLED", true) + 2
            peerName := ""
            for identity, display in peers
            {
                peerName := display
                break
            }
            SetAccessibleTextFont(panel, "s12 Bold cE5C477", LauncherThemeFont())
            y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 26,
                peers.Count = 1 ? peerName : peers.Count " extensions (see list below)", true) + 6
        }
        SetAccessibleTextFont(panel, "s11 Norm cEDE1C9", LauncherThemeFont())
        warning := review.Files.Length
            ? "These extensions may change the same files. This could damage saved data."
            : verb = "Run" ? "These extensions may share files or keyboard shortcuts. No matching file was confirmed."
                : "The launcher could not check every file or operation. Review the concerns below before continuing."
        if review.Files.Length
            warning .= allowRewrite ? " We recommend keeping their files separate." : " The launcher cannot fix these files automatically."
        y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 36, warning, true) + 8
        SetAccessibleTextFont(panel, "s12 Bold cC5A45C", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 26,
            (review.Files.Length ? "Conflicting Files (" review.Files.Length ")" : "Other Concerns"), true) + 4
        ; A single scrollable native list has bounded HWND usage, regardless
        ; of the number of findings. The separate read-only field exposes
        ; the complete path/details and the exact clipboard value.
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        state.Frame := panel.Add("Text", "x28 y" y " w" contentWidth " h170 BackgroundC5A45C")
        state.List := panel.Add("ListView", "x30 y" (y + 2) " w" (contentWidth - 4) " h166 -Multi Checked NoSort NoSortHdr -LV0x10 ReadOnly Background171008 cEDE1C9",
            ["File / concern", "Also used by", "Action", "Full path"])
        state.Rows := ExtensionReviewRows(review)
        for row in state.Rows
        {
            if !allowRewrite && row.Group != ""
            {
                row.Group := ""
                row.Resolution := "Review only"
                row.Detail := "Also used by: " row.Peer Chr(13) Chr(10) "The launcher cannot separate this file automatically."
            }
            if row.Group != ""
                state.Selected[row.Group] := true
            state.List.Add("", row.Name, row.Peer, row.Group = "" ? "Review only" : row.Resolution, row.Path)
        }
        y += 176
        ; Native checkboxes do not support transparent backgrounds.
        state.All := panel.Add("CheckBox", "x28 y" y " w150 h30 cEDE1C9 Background171008", "Select All")
        state.Count := AddGoldPromptText(panel, "x188 y" y " w" (contentWidth - 160) " h30 Right BackgroundTrans +Wrap", "")
        countSample := "256 to fix | 256 left unchanged" Chr(10) "999 other concerns to review"
        countHeight := Max(30, MeasureAccessibleWrappedText(state.Count, countSample, contentWidth - 168) + 8)
        state.Count.Move(188, y, contentWidth - 160, countHeight)
        y += countHeight + 6
        ; Copy Path is a themed action too. Measure its actual accessible
        ; font instead of assuming a fixed 110-by-38 pixel button fits.
        state.Copy := AddStyledButton(panel, 28 + contentWidth - 160, y, 160, 48, "Copy Path",
            ExtensionReviewCopyPath.Bind(state))
        ButtonFaces[state.Copy.Hwnd].AccessibleWrappedButton := true
        copyWidth := Min(Floor(contentWidth / 3), Max(160,
            MeasureAccessibleSingleLineText(state.Copy, "Copy Path").Width + 32))
        copyHeight := Max(48, MeasureAccessibleWrappedText(state.Copy, "Copy Path", copyWidth - 24) + 20)
        MoveStyledButton(state.Copy, 28 + contentWidth - copyWidth, y, copyWidth, copyHeight)
        state.Copy.Enabled := false
        detailHeight := Max(112, copyHeight)
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        state.Detail := panel.Add("Edit", "x28 y" y " w" (contentWidth - copyWidth - 6)
            . " h" detailHeight " ReadOnly Multi +VScroll Background171008 cEDE1C9", "")
        y += detailHeight + 8
        resolveCaptions := []
        for count in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
            resolveCaptions.Push(ExtensionReviewActionCaption(count, verb))
        action := ExtensionReviewAddAction(panel, y, contentWidth, ExtensionReviewActionCaption(11, verb),
            "Keep the selected files separate. Existing files stay unchanged.", ExtensionReviewClose.Bind(state, "resolve"),
            resolveCaptions)
        state.Resolve := action.Button
        y := action.NextY
        action := ExtensionReviewAddAction(panel, y, contentWidth, ExtensionReviewAcceptCaption(review.Files.Length, verb),
            "Continue without fixing the concerns above. Your data may be at risk.",
            ExtensionReviewClose.Bind(state, "accept"))
        y := action.NextY
        action := ExtensionReviewAddAction(panel, y, contentWidth, verb = "Install" ? "Cancel Installation" : "Cancel",
            "",
            ExtensionReviewClose.Bind(state, "cancel"))
        panel.NativePromptHeight := action.NextY + 12
        panel.NativePromptBackground.Move(, , , panel.NativePromptHeight - 4)
        ; Selection has a single synchronization path in the modal wait loop.
        ; Native controls handle their own mouse and keyboard input.
        state.List.OnEvent("ItemSelect", ExtensionReviewSelectRow.Bind(state))
        panel.OnEvent("Escape", ExtensionReviewClose.Bind(state, "cancel"))
        panel.OnEvent("Close", ExtensionReviewClose.Bind(state, "cancel"))
        hwnd := panel.Hwnd
        ExtensionReviewRefresh(state)
        if DllCall("IsWindowEnabled", "Ptr", owner)
        {
            DllCall("EnableWindow", "Ptr", owner, "Int", 0)
            state.OwnerDisabled := true
        }
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(panel.NativePromptBackdrop,
            panel.NativePromptWidth, panel.NativePromptHeight))
        ScaleOwnedMenuContent(panel, scale)
        ; Measure actual client pixels after scaling. The full path remains
        ; in the row for selection validation, but is read in the detail box.
        listBounds := Buffer(16, 0)
        if !DllCall("GetClientRect", "Ptr", state.List.Hwnd, "Ptr", listBounds)
            throw Error("Could not measure conflict list.")
        listWidth := Max(3, NumGet(listBounds, 8, "Int") - 20)
        first := Floor(listWidth * 0.43), second := Floor(listWidth * 0.35)
        for index, columnWidth in [first, second, listWidth - first - second, 0]
            if !DllCall("SendMessageW", "Ptr", state.List.Hwnd, "UInt", 0x101E,
                "Ptr", index - 1, "Ptr", columnWidth, "Ptr")
                throw Error("Could not size conflict list column.")
        if state.Rows.Length
        {
            state.List.Modify(1, "Select Focus")
            ExtensionReviewSelectRow(state)
        }
        ShowGoldNativePrompt(panel, scale)
        ; Read the native selection on the review's own thread rather than
        ; depending on separately dispatched GUI events or timer threads.
        while !state.Closed && DllCall("IsWindow", "Ptr", hwnd)
        {
            ExtensionReviewReconcile(state)
            Sleep(25)
        }
        return state.Value
    }
    finally
    {
        if IsObject(panel) && !state.Closed
        {
            state.Closed := true
            state.PendingClose := ""
            try CloseGoldNativePrompt(panel)
        }
        if state.OwnerDisabled && DllCall("IsWindow", "Ptr", owner)
            DllCall("EnableWindow", "Ptr", owner, "Int", 1)
        if IsObject(panel)
            panel.ExtensionReviewState := 0
        state.Panel := 0
        for property in ["List", "Frame", "Detail", "Copy", "Resolve", "Count", "All"]
            if state.HasOwnProp(property)
                state.%property% := 0
    }
}


ExtensionReviewSignatureValue(value)
{
    return StrLen(value) ":" value
}

ExtensionReviewEvidenceSignature(review)
{
    result := ExtensionReviewSignatureValue(review.Unknown ? "1" : "0")
    for row in ExtensionReviewRows(review)
        for value in [row.Name, row.Path, row.Peer, row.Group, row.Detail]
            result .= ExtensionReviewSignatureValue(value)
    for item in review.Potential
        for value in [item.Identity, item.Incoming.File, item.Incoming.LineNo, item.Incoming.Operation,
            item.Installed.File, item.Installed.LineNo, item.Installed.Operation, item.Installed.Key]
            result .= ExtensionReviewSignatureValue(value)
    for item in review.Hotkeys
        result .= ExtensionReviewSignatureValue(item.Identity)
    for item in review.Files
    {
        for peer in item.Peers
            for value in [peer.Identity, peer.Record.File, peer.Record.LineNo, peer.Record.Access]
                result .= ExtensionReviewSignatureValue(value)
        for group in item.Groups
            for value in [group.File, group.LineNo, group.Line, group.Key, group.Safe ? "1" : "0"]
                result .= ExtensionReviewSignatureValue(value)
    }
    return result
}


; Rewrite only the launcher's unregistered manual-import staging tree.
ExtensionIsManualReviewStage(folder)
{
    global MacroRoot
    SplitPath(folder, &leaf, &parent)
    return parent = MacroRoot && IsMacroImportFolderName(leaf)
        && IsPlainLauncherFolder(MacroRoot) && IsPlainLauncherFolder(folder)
        && !FileExist(folder "\.tes3np-package.ini")
}

ExtensionReviewRecordKey(item)
{
    return item.LineNo "|" item.Kind "|" item.Access "|" item.Operation "|" item.Key
}

ExtensionPrepareRedirectSource(source, file, review, selected)
{
    groups := ExtensionReviewSelectedGroups(review, selected)
    if !groups.Length || groups.Length != selected.Count
        return 0
    lines := StrSplit(source, Chr(10)), redirects := ExtensionEvidenceMap(), changed := Map()
    for group in groups
    {
        if !group.Safe || group.File != file || group.LineNo < 1 || group.LineNo > lines.Length
            || changed.Has(group.LineNo)
            return 0
        original := lines[group.LineNo]
        if !(RTrim(original, Chr(13)) == group.Line)
            return 0
        leaf := group.Directory ? "" : group.Leaf
        if leaf != "" && !ExtensionEvidenceSafeSuffix("\" leaf)
            return 0
        redirect := "redirect-" NewLauncherFileId()
        if redirects.Has(redirect)
            return 0
        redirects[redirect] := true
        lines[group.LineNo] := group.Prefix 'A_ScriptDir "\.tes3np-data\' redirect (leaf = "" ? "" : "\" leaf) '"'
            . (SubStr(original, -1) = Chr(13) ? Chr(13) : "")
        changed[group.LineNo] := true
    }
    revised := ""
    for index, line in lines
        revised .= (index = 1 ? "" : Chr(10)) line
    ; Check the actual revised source, not only string replacement results.
    ; Every nonselected external access must remain exactly as before.
    scan := ExtensionEvidenceScanText(revised, file, true)
    if scan.Unknown || SubStr(source, -1) != SubStr(revised, -1)
        return 0
    remaining := ExtensionEvidenceMap()
    for item in review.Scan.Evidence.Records
    {
        if IsObject(item.Group) && selected.Has(ExtensionReviewGroupId(item.Group))
            continue
        key := ExtensionReviewRecordKey(item)
        remaining[key] := remaining.Has(key) ? remaining[key] + 1 : 1
    }
    for item in scan.Records
    {
        key := ExtensionReviewRecordKey(item)
        if !remaining.Has(key) || remaining[key] < 1
            return 0
        remaining[key] -= 1
    }
    for key, count in remaining
        if count
            return 0
    return {Text: revised, Redirects: redirects}
}

ExtensionApplySelectedRedirects(folder, review, selected, expected)
{
    if !ExtensionIsManualReviewStage(folder) || !IsObject(expected) || review.Scan.Files != 1
        return false
    groups := ExtensionReviewSelectedGroups(review, selected)
    if !groups.Length || groups.Length != selected.Count
        return false
    file := groups[1].File
    SplitPath(file, &leaf, &parent)
    if parent != folder || !RegExMatch(leaf, "i)\.ahk$")
        return false
    ExtensionCheckRemovalTree(folder)
    current := MacroSourceSnapshot(folder)
    if !IsObject(current) || !(current.Text == expected.Text)
        return false
    attrs := FileExist(file)
    if attrs = "" || RegExMatch(attrs, "[DL]") || FileGetSize(file) > 4194304
        return false
    originalHash := SHA256File(file)
    raw := FileRead(file, "RAW")
    encoding := raw.Size >= 3 && NumGet(raw, 0, "UChar") = 239
        && NumGet(raw, 1, "UChar") = 187 && NumGet(raw, 2, "UChar") = 191 ? "UTF-8" : "UTF-8-RAW"
    source := FileRead(file, "UTF-8")
    revised := ExtensionPrepareRedirectSource(source, file, review, selected)
    if !IsObject(revised)
        return false
    data := folder "\.tes3np-data"
    if FileExist(data)
        return false
    temp := folder "\.tes3np-redirect-" NewLauncherFileId() ".tmp"
    if FileExist(temp)
        return false
    madeData := false, committed := false
    try
    {
        ExtensionWriteText(temp, source, encoding)
        if SHA256File(temp) != originalHash || SHA256File(file) != originalHash
            return false
        ExtensionWriteText(temp, revised.Text, encoding)
        if !(FileRead(temp, "UTF-8") == revised.Text)
            return false
        newHash := SHA256File(temp)
        oldRecord := StrLower(leaf) "|" originalHash Chr(10)
        newRecord := StrLower(leaf) "|" newHash Chr(10)
        expectedAfter := StrReplace(expected.Text, oldRecord, newRecord, true, &count)
        if count != 1 || !RegExMatch(newHash, "\A[0-9a-f]{64}\z")
            return false
        current := MacroSourceSnapshot(folder)
        if !IsObject(current) || !(current.Text == expected.Text) || FileExist(data)
            return false
        DirCreate(data), madeData := true
        for redirect in revised.Redirects
        {
            if !IsPlainLauncherFolder(data) || FileExist(data "\" redirect)
                return false
            DirCreate(data "\" redirect)
        }
        ExtensionCheckRemovalTree(folder)
        current := MacroSourceSnapshot(folder)
        if !IsObject(current) || !(current.Text == expected.Text) || SHA256File(temp) != newHash
            return false
        FileMove(temp, file, true)
        committed := true
        current := MacroSourceSnapshot(folder)
        ; On a post-commit failure the outer importer discards the entire
        ; staging folder. Never register a partly verified package.
        return IsObject(current) && current.Text == expectedAfter && SHA256File(file) = newHash
    }
    finally
    {
        if FileExist(temp)
            try FileDelete(temp)
        if madeData && !committed && IsPlainLauncherFolder(data)
            try DeleteLauncherStagingTree(data)
    }
}
