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

RunExtensionWithData(executable, command, directory, item, &pid)
{
    if LegacyExtensionsRetired()
        throw Error("Extensions are retired.")
    global LauncherDataResetting, DataFile
    if !IsObject(item)
        throw Error("Extension process owner unavailable.")
    previous := Critical("On")
    saved := EnvGet("TES3NP_EXTENSION_DATA"), lease := 0
    try
    {
        if LauncherDataResetting || MacroProcessMayBeLive(item)
            throw Error("Extension process state unavailable.")
        lease := TryLauncherSettingsLease(DataFile)
        if !lease
            throw Error("Launcher data is busy.")
        MacroReleaseExitedHandle(item)
        path := ExtensionDataDirectory(item.Folder, true)
        EnvSet("TES3NP_EXTENSION_DATA", path)
        marker := PrepareExtensionWriterMarker(item.Folder)
        try worker := StartLauncherOwnedProcess(executable, command, directory)
        catch
        {
            if FileRead(marker, "UTF-8") = "tes3np-writer-v1|pending"
                try FileDelete(marker)
            throw
        }
        item.ProcessHandle := worker.ProcessHandle
        item.WriterMarker := marker
        pid := worker.PID
        PublishExtensionWriterMarker(marker, worker)
    }
    finally
    {
        try EnvSet("TES3NP_EXTENSION_DATA", saved)
        finally
        {
            if lease
                DllCall("CloseHandle", "Ptr", lease)
            Critical(previous)
        }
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
        case "a_programfiles": return A_ProgramFiles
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

; Retain bounded, local-only troubleshooting metadata. Never retain raw
; source lines or argument values, which may contain private information.
ExtensionScanNote(scan, reason, file := "", lineNo := 0, operation := "")
{
    scan.Unknown := true
    if !scan.HasOwnProp("Notes")
        scan.Notes := []
    operation := SubStr(operation, 1, 100)
    for old in scan.Notes
        if old.Reason = reason && old.File = file && old.LineNo = lineNo && old.Operation = operation
            return
    if scan.Notes.Length >= 32
    {
        scan.NotesTruncated := true
        return
    }
    scan.Notes.Push({Reason: reason, File: file, LineNo: lineNo, Operation: operation})
}

ExtensionScanMergeNotes(target, source)
{
    if source.HasOwnProp("Notes")
        for note in source.Notes
            ExtensionScanNote(target, note.Reason, note.File, note.LineNo, note.Operation)
    if source.HasOwnProp("NotesTruncated") && source.NotesTruncated
        target.NotesTruncated := true
}

ExtensionScanPaths(folder)
{
    scan := {Paths: [], Hotkeys: [], Unknown: false, Files: 0, Bytes: 0, Visited: 0,
        Evidence: {Records: [], Groups: [], References: [], Unknown: false}}
    try ExtensionScanFolder(folder, "", scan, 0)
    catch
    {
        scan.Unknown := true, scan.Evidence.Unknown := true
        ExtensionScanNote(scan.Evidence, "Source traversal stopped before all entries could be reviewed.")
    }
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
            ExtensionScanNote(scan.Evidence, "A possible external path was found in syntax that could not be resolved as a fixed reference.",
                reference.File, reference.LineNo, "External path reference")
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
    {
        ExtensionScanNote(scan.Evidence, depth > 16 ? "Source directory nesting exceeds the review limit."
            : "Source directory could not be verified as an ordinary folder.", directory)
        throw Error("Unverifiable source directory.")
    }
    Loop Files directory "\*", "FD"
    {
        if ++scan.Visited > 4000
        {
            ExtensionScanNote(scan.Evidence, "The source directory entry review limit was reached.", directory)
            throw Error("Source review limit exceeded.")
        }
        if InStr(A_LoopFileAttrib, "L")
        {
            scan.Unknown := true
            ExtensionScanNote(scan.Evidence, "A linked or redirected filesystem entry was not scanned.", A_LoopFileFullPath)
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
        {
            ExtensionScanNote(scan.Evidence, "The source file count or byte review limit was reached.", A_LoopFileFullPath)
            throw Error("Source review limit exceeded.")
        }
        try source := FileRead(A_LoopFileFullPath, "UTF-8")
        catch as err
        {
            ExtensionScanNote(scan.Evidence, "Source file could not be read.", A_LoopFileFullPath)
            throw err
        }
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
                    ExtensionScanNote(scan.Evidence, "The combined " field " evidence limit was reached.", A_LoopFileFullPath)
            }
        scan.Evidence.Unknown := scan.Evidence.Unknown || evidence.Unknown
        ExtensionScanMergeNotes(scan.Evidence, evidence)
    }
}

ExtensionScanText(source, file, simple, scan)
{
    basePattern := "A_AppDataCommon|A_AppData|A_Temp|A_MyDocuments|A_DesktopCommon|A_Desktop|A_ProgramFiles"
    inComment := false, lineNo := 0
    for line in StrSplit(source, Chr(10))
    {
        lineNo += 1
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
        if StrLen(line) > 65536
        {
            ExtensionScanNote(scan, "The source line exceeds the supported lexical review length.", file, lineNo)
            continue
        }
        if RegExMatch(trimmed, "i)^#Include")
            ExtensionScanNote(scan, "An include directive was found. The scan does not verify all include targets.", file, lineNo, "#Include")
        else if RegExMatch(trimmed, "i)\b(?:RegWrite|RegDelete)\b", &registry)
            ExtensionScanNote(scan, "A possible registry operation was detected. Registry targets are not verified by this scan.", file, lineNo, registry[0])
        lex := RegExMatch(line, "i)\b(?:Hotkey|EnvGet)\b") ? ExtensionEvidenceLine(line) : {Mask: ""}
        if RegExMatch(trimmed, 'i)^([~*$<>^!+#a-z0-9_ &]{1,48})::', &hotkey)
            ExtensionAddHotkey(scan, hotkey[1], file, lineNo)
        if RegExMatch(lex.Mask, "i)\bHotkey\s*\(")
        {
            sites := ExtensionEvidenceNamedCalls(lex, 'i)\b(Hotkey)\s*\(')
            if !lex.Complete || sites.Unknown
                ExtensionHotkeyUnknown(scan, file, lineNo)
            for site in sites.Calls
            {
                ; The two-argument built-in Off operation only disables an
                ; existing binding in this script. It cannot register a new one.
                if ExtensionHotkeyDisableOnly(site.Args)
                    continue
                key := site.Args.Length ? ExtensionEvidenceLiteral(site.Args[1]) : ""
                if key = "" || StrLen(key) > 48
                    ExtensionHotkeyUnknown(scan, file, lineNo)
                else
                    ExtensionAddHotkey(scan, key, file, lineNo)
            }
        }
        if RegExMatch(RegExReplace(lex.Mask, "i)\bHotkey\s*\(", " "), "i)\bHotkey\b")
            ExtensionHotkeyUnknown(scan, file, lineNo)
        if RegExMatch(lex.Mask, "i)\bEnvGet\s*\(")
        {
            sites := ExtensionEvidenceNamedCalls(lex, 'i)\b(EnvGet)\s*\(')
            if !lex.Complete || sites.Unknown
                ExtensionScanNote(scan, "The environment-dependent value cannot be verified as a fixed location.", file, lineNo, "EnvGet")
            for site in sites.Calls
                if site.Args.Length != 1 || site.Args[1] != '"TES3NP_EXTENSION_DATA"'
                    ExtensionScanNote(scan, "The environment-dependent value cannot be verified as a fixed location.", file, lineNo, "EnvGet")
        }
        ; A complete, bounded text transform does not access its string operands as paths.
        if RegExMatch(line, "i)\b(?:StrReplace|RegExReplace)\s*\(") && ExtensionEvidenceTextTransform(ExtensionEvidenceLine(line))
            continue
        position := 1, found := false
        pattern := 'i)\b(' basePattern ')\s+"(\\[^"\r\n]+)"'
        while position := RegExMatch(line, pattern, &m, position)
        {
            found := true
            key := ExtensionPathKey(ExtensionExternalBase(m[1]) m[2])
            if key = ""
                ExtensionScanNote(scan, "The external path could not be normalized.", file, lineNo, "External path reference")
            else
            {
                rewrite := false, prefix := ""
                ; Only a complete, simple directory-variable declaration is eligible.
                if simple && StrLower(m[1]) != "a_programfiles" && RegExMatch(line, 'i)^(\s*(?:(?:global|local|static)\s+)?[a-z_][a-z0-9_]*(?:dir|folder|root)\s*:=\s*)(' basePattern ')\s+"(\\[a-z0-9_ .-]+(?:\\[a-z0-9_ .-]+)*)"\s*$', &decl)
                    && !RegExMatch(decl[3], '(?:^|\\)\.{1,2}(?:\\|$)|[ .](?:\\|$)')
                {
                    rewrite := true
                    prefix := decl[1]
                }
                ExtensionAddPath(scan, {Key: key, File: file, Line: line, LineNo: lineNo, Prefix: prefix, Rewrite: rewrite})
            }
            position += StrLen(m[0])
        }
        if !found && RegExMatch(line, "i)\b(?:" basePattern ")\b")
            ExtensionScanNote(scan, "The external directory expression is not a supported fixed path.", file, lineNo, "External path reference")
        position := 1
        while position := RegExMatch(line, 'i)"([a-z]:\\[^"\r\n]+|\\\\[^"\r\n]+)"', &literal, position)
        {
            key := ExtensionPathKey(literal[1])
            if key != ""
                ExtensionAddPath(scan, {Key: key, File: file, Line: line, LineNo: lineNo, Prefix: "", Rewrite: false})
            else
                ExtensionScanNote(scan, "The absolute path could not be normalized.", file, lineNo, "Absolute path reference")
            position += StrLen(literal[0])
        }
        if RegExMatch(line, 'i)"(?:\.\.[\\/]|%[^%]+%[\\/])') || RegExMatch(line, "i)\bA_WorkingDir\b")
            || (RegExMatch(line, "i)\bSetWorkingDir\b") && !RegExMatch(line, "i)\bSetWorkingDir\s*\(?\s*A_ScriptDir\s*\)?\s*$"))
            ExtensionScanNote(scan, "The path may depend on a parent directory, environment value or working directory.", file, lineNo, "Relative path reference")
    }
}

ExtensionAddPath(scan, record)
{
    if scan.Paths.Length >= 256
    {
        ExtensionScanNote(scan, "The external path reference limit was reached.", record.File, record.LineNo)
        return
    }
    for old in scan.Paths
        if old.Key = record.Key && old.File = record.File && old.Line == record.Line
            return
    scan.Paths.Push(record)
}

ExtensionHotkeyUnknown(scan, file, lineNo)
{
    scan.HotkeyUnverified := true
    ExtensionScanNote(scan, "The keyboard shortcut is not a supported fixed literal. Possible overlaps cannot be determined from source.", file, lineNo, "Hotkey")
}

ExtensionHotkeyDisableOnly(args)
{
    return args.Length = 2 && StrLower(ExtensionEvidenceLiteral(args[2])) = "off"
        && (ExtensionEvidenceLiteral(args[1]) != "" || RegExMatch(args[1], 'i)\A[a-z_][a-z0-9_]*\z'))
}

; For simple literal chords only, the physical shortcut can be shared
; regardless of modifier order, key-up vs key-down or hook/pass-through
; prefix. Preserve complex/custom/side-specific/wildcard spellings rather
; than guessing their scope. The result describes a possible overlap.
ExtensionHotkeyKey(value)
{
    key := StrLower(Trim(value))
    if !RegExMatch(key, '\A([~$]*)([!^+#]*)([a-z0-9_]+)(?:[ \t]+up)?\z', &match)
        return key
    modifiers := ""
    for symbol in ["^", "!", "+", "#"]
    {
        count := StrLen(match[2]) - StrLen(StrReplace(match[2], symbol))
        if count > 1
            return key
        if count
            modifiers .= symbol
    }
    return modifiers match[3]
}

ExtensionAddHotkey(scan, value, file := "", lineNo := 0)
{
    key := ExtensionHotkeyKey(value)
    if key = ""
        return
    if !RegExMatch(StrLower(Trim(value)), '\A[~$]*[!^+#]*[a-z0-9_]+(?:[ \t]+up)?\z')
        ExtensionHotkeyUnknown(scan, file, lineNo)
    for old in scan.Hotkeys
        if old = key
            return
    if scan.Hotkeys.Length < 128
        scan.Hotkeys.Push(key)
    else
    {
        scan.HotkeyUnverified := true
        ExtensionScanNote(scan, "The keyboard shortcut review limit was reached.", file, lineNo, "Hotkey")
    }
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
    result.Peers := peers
    result.Incomplete := incomplete
    result.External := [], result.Hotkeys := []
    result.Unknown := result.Unknown || incoming.Unknown || incomplete
    result.AnalysisNotes := []
    if incoming.Unknown || incoming.Evidence.Unknown
        ExtensionReviewAppendScanNotes(result, [incoming, incoming.Evidence], folder, true, "",
            "Source analysis could not verify every file or operation.")
    if incomplete
        result.AnalysisNotes.Push({Incoming: false, Name: "", Reason: "The installed extension review limit was reached."})
    ; Unverified peer code cannot be promoted to a file collision.
    ; Surface uncertainty when the incoming package has external references
    ; or when configured/complex peer shortcuts may overlap incoming shortcuts.
    for index, peer in peers
    {
        legacy := installed[index].Scan
        relevantFiles := (incoming.Evidence.Records.Length || incoming.Evidence.References.Length) && peer.Scan.Unknown
        relevantKeys := (incoming.Hotkeys.Length || incoming.HasOwnProp("HotkeyUnverified"))
            && legacy.HasOwnProp("HotkeyUnverified")
        if relevantFiles || relevantKeys
        {
            result.Unknown := true
            ExtensionReviewAppendScanNotes(result, [peer.Scan, legacy], peer.Folder, false, peer.Name,
                "Source analysis of this installed extension was incomplete.")
        }
    }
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
        if item.Operation = "getfileattributesw" && item.Access = "read"
        {
            concrete := false
            for access in incoming.Evidence.Records
                if access.Key = item.Key && access.Kind = "file" && access.Access = "read"
                {
                    concrete := true
                    break
                }
            if concrete
                continue
        }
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
            ExtensionScanNote(result, "The external reference display limit was reached.")
    }
    for key in incoming.Hotkeys
        for other in installed
            for old in other.Scan.Hotkeys
                if old = key
                {
                    if result.Hotkeys.Length < 128
                        result.Hotkeys.Push({Key: key, Peer: other.Name, Identity: other.Folder})
                    else
                        ExtensionScanNote(result, "The shared keyboard shortcut display limit was reached.")
                    break
                }
    if result.HasOwnProp("Notes")
        ExtensionReviewAppendScanNotes(result, [result], "", false, "")
    return result
}

ExtensionReviewAppendScanNotes(review, scans, folder, incoming, name, fallback := "")
{
    collected := {Unknown: false}
    for scan in scans
        ExtensionScanMergeNotes(collected, scan)
    if collected.HasOwnProp("Notes")
    {
        for note in collected.Notes
        {
            source := note.File
            if folder != "" && InStr(source, RTrim(folder, "\") "\") = 1
                source := SubStr(source, StrLen(RTrim(folder, "\")) + 2)
            else if source != ""
            {
                if source = folder
                    source := "(extension folder)"
                else
                {
                    SplitPath(source, &leaf)
                    source := leaf
                }
            }
            if StrLen(source) > 384
            {
                SplitPath(source, &leaf)
                source := "...\" leaf
            }
            review.AnalysisNotes.Push({Incoming: incoming, Name: name, Identity: folder,
                Reason: note.Reason, Source: source, LineNo: note.LineNo, Operation: note.Operation})
        }
    }
    else if fallback != ""
        review.AnalysisNotes.Push({Incoming: incoming, Name: name, Identity: folder, Reason: fallback})
    if collected.HasOwnProp("NotesTruncated") && collected.NotesTruncated
        review.AnalysisNotes.Push({Incoming: incoming, Name: name, Identity: folder,
            Reason: "More analysis findings were encountered than can be displayed. Review the source around the listed findings."})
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
        {
            review.Unknown := true
            review.AnalysisNotes.Push({Incoming: true, Name: "", Reason: "A stable source snapshot could not be verified."})
        }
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
        priorSelection := 0, plan := 0
        loop
        {
            choice := ShowExtensionFileConflictReview(name, review, verb, eligible, priorSelection)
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
            plan := ExtensionAmendmentPlan(fresh, choice.Selected)
            if !IsObject(plan)
                return false
            if verb = "Install"
            {
                decision := ShowExtensionAmendmentReview(name, fresh, choice.Selected, plan)
                if decision = "back"
                {
                    priorSelection := choice.Selected.Clone()
                    continue
                }
                if decision != "confirm"
                    return false
                after := MacroSourceSnapshot(folder)
                if !IsObject(after) || !(after.Text == before.Text)
                    throw Error("Extension source changed during amendment review. Please retry.")
                fresh := ExtensionReviewPaths(folder, exclude)
                if !(ExtensionReviewEvidenceSignature(fresh) == ExtensionReviewEvidenceSignature(review))
                    throw Error("Extension conflicts changed during amendment review. Please retry.")
                reason := ExtensionAmendmentValidate(fresh, choice.Selected, plan)
                if reason != ""
                    throw Error(reason)
            }
            break
        }
        ; Validate every selected declaration and replace the single staged
        ; source only after the full rewrite and rescan have succeeded.
        if !ExtensionApplySelectedRedirects(folder, fresh, choice.Selected, before, plan)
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
    if !ExtensionOwnedPackage(folder) || ExtensionWriterPending(folder, true)
        throw Error("Unverified extension package or unresolved writer.")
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
    if !RecoverExtensionDataImports(item.Folder)
        throw Error("An interrupted data import requires recovery.")
    data := ExtensionDataDirectory(item.Folder)
    transfer := ExtensionDataTransferSpec(item.Folder)
    if IsObject(transfer)
    {
        pending := PortablePendingExtensionSource(item, transfer)
        if IsObject(pending) && !(item.HasOwnProp("PortableBackupDeclined") && item.PortableBackupDeclined = pending.PortableKey)
            return PreparePendingPortableExtension(item, transfer)
        return DirExist(data) ? true : RequestExtensionDataTransfer(item, true)
    }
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
    global MacroItems, DetachedMacroProcesses
    if DetachedMacroProcesses.Count || ExtensionWriterRecordsPending(item.Folder, true)
        return true
    key := ExtensionPathKey(path)
    for other in MacroItems
    {
        if other = item || other.Kind != "Macro"
            continue
        if (other.HasOwnProp("Launching") && other.Launching)
            || (MacroProcessMayBeLive(other) && !MacroProcessRunning(other))
            return true
        if !MacroProcessMayBeLive(other)
            continue
        for record in ExtensionScanPaths(other.Folder).Paths
            if ExtensionPathsOverlap(record.Key, key)
                return true
    }
    return false
}

; Data-family declarations describe compatible saved data, never an
; extension release/version or official provenance.
ExtensionDataTransferSpec(folder)
{
    if !ExtensionOwnedPackage(folder)
        return 0
    manifest := folder "\macro.ini"
    attrs := FileExist(manifest)
    if attrs = "" || RegExMatch(attrs, "[DL]") || FileGetSize(manifest) > 262144
        return 0
    if IniRead(manifest, "Macro", "DataProtocol", "") != "1"
        return 0
    family := IniRead(manifest, "Data", "Family", "")
    list := IniRead(manifest, "Data", "Files", "")
    if family = "" && list = ""
    {
        ; Character Trainer catalog revision 1 predates explicit Data Family /
        ; Files declarations. Source audited from the pinned official package.
        ; Only the exact verified release or exact local entry is eligible.
        ; Do not infer compatibility from a display name or arbitrary file.
        entry := folder "\CharacterTrainer.ahk"
        if !FileExist(entry) || InStr(FileExist(entry), "D") || InStr(FileExist(entry), "L")
            || FileGetSize(entry) != 209004
            || SHA256File(entry) != "798f8c3ab1d9cc93bfc0eb8cfe292fb1b0445c8b6bb64c2a2a884795002f4c4b"
            || SHA256File(manifest) != "04713355eb17ad297edbf4bd9769f3343ddc623a532945c7886e1190e44d24e8"
            return 0
        official := ReadOfficialPackageIdentity(folder)
        if IsObject(official) && (official.Id != "character-trainer" || official.Revision != 1
            || official.Sha256 != "d7b1f014804db7d21872c0c79dba2e36c29dc38c493e40dfb6f31d9a97e3bddf"
            || !OfficialPackageMatches(folder, official))
            return 0
        family := "character-trainer-v1"
        list := "settings.ini|trainers-v1.txt"
    }
    if !RegExMatch(family, "\A[a-z][a-z0-9-]{0,47}\z") || list = ""
        throw Error("Invalid compatible data declaration.")
    names := [], allowed := Map(), hashes := Map()
    allowed.CaseSense := "Off"
    for name in StrSplit(list, "|")
    {
        if names.Length >= 8 || allowed.Has(name)
            || !RegExMatch(name, "i)\A[a-z0-9][a-z0-9_.-]{0,79}\.(ini|json|txt|dat|cfg|csv)\z")
            || RegExMatch(name, "i)^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)")
            throw Error("Invalid compatible data filename.")
        names.Push(name), allowed[name] := true
    }
    old := IniRead(manifest, "Data", "CompatibleEntrySha256", "")
    if old != ""
        for digest in StrSplit(old, "|")
        {
            if hashes.Count >= 8 || hashes.Has(digest) || !RegExMatch(digest, "\A[0-9a-f]{64}\z")
                throw Error("Invalid compatible entry identity.")
            hashes[digest] := true
        }
    legacy := ExtensionLegacyDataSpec(folder)
    if IsObject(legacy)
        for name in legacy.Names
            if !allowed.Has(name)
                throw Error("Legacy data is outside the compatible allowlist.")
    return {Family: family, Names: names, Allowed: allowed, Hashes: hashes, Legacy: legacy}
}

ExtensionDataTransferSupported(item)
{
    try
        return IsObject(item) && IsObject(ExtensionDataTransferSpec(item.Folder))
    catch
        return false
}

ExtensionCompatibleDataSource(item, spec)
{
    if !ExtensionOwnedPackage(item.Folder) || item.Kind != "Macro" || !ValidMacroEntry(item.Folder, item.Entry)
        return false
    try
    {
        peer := ExtensionDataTransferSpec(item.Folder)
        if IsObject(peer) && peer.Family == spec.Family
        {
            for name in spec.Names
                if !peer.Allowed.Has(name)
                    return false
            return true
        }
        ; Older packages can opt in by an explicitly declared exact entry
        ; digest, without treating a display name as compatibility.
        path := item.Folder "\" item.Entry
        attrs := FileExist(path)
        return spec.Hashes.Count && attrs != "" && !RegExMatch(attrs, "[DL]")
            && FileGetSize(path) <= 4194304 && spec.Hashes.Has(SHA256File(path))
    }
    catch
        return false
}

ExtensionTransferFileHashes(root, names)
{
    if !IsPlainLauncherFolder(root)
        throw Error("Data source is not a plain directory.")
    hashes := Map()
    hashes.CaseSense := "Off"
    for name in names
    {
        if !RegExMatch(name, "i)\A[a-z0-9][a-z0-9_.-]{0,79}\.(ini|json|txt|dat|cfg|csv)\z")
            || RegExMatch(name, "i)^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)")
            throw Error("Invalid data filename.")
        path := root "\" name
        attrs := FileExist(path)
        if attrs = ""
            continue
        if RegExMatch(attrs, "[DL]") || FileGetSize(path) > 2097152
            throw Error("Data file cannot be copied safely.")
        digest := SHA256File(path)
        if !RegExMatch(digest, "\A[0-9a-f]{64}\z")
            throw Error("Data file could not be verified.")
        hashes[name] := digest
    }
    return hashes
}

ExtensionTransferHashesEqual(first, second)
{
    if first.Count != second.Count
        return false
    for name, digest in first
        if !second.Has(name) || second[name] != digest
            return false
    return true
}

ExtensionTransferSources(item, spec)
{
    global MacroItems
    sources := []
    pending := PortablePendingExtensionSource(item, spec)
    if IsObject(pending)
        sources.Push(pending)
    if IsObject(spec.Legacy) && IsPlainLauncherFolder(spec.Legacy.Root)
    {
        try
        {
            hashes := ExtensionTransferFileHashes(spec.Legacy.Root, spec.Legacy.Names)
            if hashes.Count
                sources.Push({Name: "Previous AppData", Root: spec.Legacy.Root, Names: spec.Legacy.Names, Hashes: hashes, Item: 0})
        }
    }
    for other in MacroItems
    {
        if other = item || !ExtensionCompatibleDataSource(other, spec)
            continue
        try
        {
            root := ExtensionDataDirectory(other.Folder)
            if !IsPlainLauncherFolder(root)
                continue
            hashes := ExtensionTransferFileHashes(root, spec.Names)
            if hashes.Count
                sources.Push({Name: other.Name, Root: root, Names: spec.Names, Hashes: hashes, Item: other})
        }
    }
    return sources
}

ExtensionTransferTargetReady(item, firstRun)
{
    global MacroImport
    return !IsObject(MacroImport) && FindInstalledMacroIndex(item)
        && !MacroProcessMayBeLive(item) && !OfficialExtensionRecoveryBlocked(item.Folder)
        && (firstRun || !(item.HasOwnProp("Launching") && item.Launching))
}

ExtensionTransferWritersStopped(item)
{
    global MacroItems, DetachedMacroProcesses
    if DetachedMacroProcesses.Count || ExtensionWriterRecordsPending(item.Folder)
        return false
    ; Unknown dynamic paths cannot prove that another script is not a
    ; writer. Require other tracked scripts to be stopped for this copy.
    for other in MacroItems
        if other != item && other.Kind = "Macro"
            && (MacroProcessMayBeLive(other) || (other.HasOwnProp("Launching") && other.Launching))
            return false
    return true
}

ExtensionDataTreeSnapshot(path)
{
    attributes := DllCall("GetFileAttributesW", "Str", path, "UInt")
    failure := A_LastError
    if attributes = 0xFFFFFFFF
    {
        if failure = 2 || failure = 3
            return ""
        throw Error("Unable to inspect managed data.")
    }
    if !ResourcePlainDirectory(path)
        throw Error("Invalid managed data directory.")
    records := "", visited := 0, bytes := 0
    CollectOfficialExtensionExtras(path, "", Map(), &records, &visited, &bytes, 1)
    return "present" Chr(10) Sort(records, "C")
}

; The journal contains the exact bounded canonical snapshots (including each
; file's SHA-256 and empty directories). It is local recovery data, not a
; signature or a claim about uncooperative external writers.
ExtensionDataImportJournal(original, proposed)
{
    if (original != "" && InStr(original, "present" Chr(10)) != 1)
        || InStr(proposed, "present" Chr(10)) != 1
        throw Error("Invalid managed data snapshot.")
    return "tes3np-data-import-v2" Chr(10) StrLen(original) Chr(10) original proposed
}

ReadExtensionDataImportJournal(marker)
{
    SplitPath(marker, , &parent)
    attributes := ResourceAttributes(marker)
    if !ResourcePlainDirectory(parent) || attributes = 0xFFFFFFFF
        || (attributes & 0x410) || FileGetSize(marker) > 4194304
        throw Error("Invalid managed data journal.")
    contents := FileRead(marker, "UTF-8")
    if contents == "tes3np-data-import-v1"
        return {Version: 1, Contents: contents}
    prefix := "tes3np-data-import-v2" Chr(10)
    if SubStr(contents, 1, StrLen(prefix)) != prefix
        throw Error("Unknown managed data journal.")
    body := SubStr(contents, StrLen(prefix) + 1)
    delimiter := InStr(body, Chr(10))
    count := delimiter ? SubStr(body, 1, delimiter - 1) : ""
    if !RegExMatch(count, "\A(?:0|[1-9][0-9]{0,6})\z")
        throw Error("Invalid managed data journal length.")
    payload := SubStr(body, delimiter + 1)
    length := Integer(count)
    if length >= StrLen(payload)
        throw Error("Incomplete managed data journal.")
    original := length ? SubStr(payload, 1, length) : ""
    proposed := SubStr(payload, length + 1)
    if !(ExtensionDataImportJournal(original, proposed) == contents)
        throw Error("Invalid managed data journal snapshots.")
    return {Version: 2, Contents: contents, Original: original, Proposed: proposed}
}

ExtensionDataImportPending(folder)
{
    Loop Files folder "\.tes3np-data-import-*", "FD"
        if RegExMatch(A_LoopFileName, "i)\A\.tes3np-data-import-[0-9a-f]{32}\z")
            && (!InStr(A_LoopFileAttrib, "D") || InStr(A_LoopFileAttrib, "L")
                || FileExist(A_LoopFileFullPath "\pending"))
            return true
    return false
}

RecoverExtensionDataImportStage(folder, stage)
{
    if !ExtensionOwnedPackage(folder) || !ResourcePlainDirectory(stage)
        return false
    SplitPath(stage, &leaf, &parent)
    if parent != folder || !RegExMatch(leaf, "i)\A\.tes3np-data-import-[0-9a-f]{32}\z")
        return false
    marker := stage "\pending", data := folder "\.tes3np-data"
    backup := stage "\backup", replacement := stage "\replacement"
    if !FileExist(marker)
        return true
    journal := ReadExtensionDataImportJournal(marker)
    current := ExtensionDataTreeSnapshot(data)
    saved := ExtensionDataTreeSnapshot(backup)
    staged := ExtensionDataTreeSnapshot(replacement)
    if journal.Version = 1
    {
        ; Legacy records cannot establish a completed replacement. Retain
        ; ambiguous data and backups; only restore into an absent target.
        if current != "" || saved = ""
            return false
        DirMove(backup, data)
        if !(ExtensionDataTreeSnapshot(data) == saved)
            return false
    }
    else
    {
        original := journal.Original, proposed := journal.Proposed
        if current == proposed && staged = "" && saved == original
        {
            ; The exact replacement is installed and the old tree retained.
        }
        else if current == original && saved = ""
            && (staged == proposed || (original != "" && staged = ""))
        {
            ; No original was moved, or rollback restored it. No data loss.
        }
        else if current = "" && original != "" && saved == original
            && (staged = "" || staged == proposed)
        {
            DirMove(backup, data)
            if !(ExtensionDataTreeSnapshot(data) == original)
                return false
        }
        else
            return false
    }
    if !(ReadExtensionDataImportJournal(marker).Contents == journal.Contents)
        return false
    FileDelete(marker)
    return true
}

RecoverExtensionDataImports(folder)
{
    try
    {
        if !ExtensionOwnedPackage(folder) || ExtensionWriterPending(folder)
            return false
        pending := []
        Loop Files folder "\.tes3np-data-import-*", "FD"
        {
            if !RegExMatch(A_LoopFileName, "i)\A\.tes3np-data-import-[0-9a-f]{32}\z")
                continue
            if !ResourcePlainDirectory(A_LoopFileFullPath)
                return false
            if FileExist(A_LoopFileFullPath "\pending")
                pending.Push(A_LoopFileFullPath)
        }
        ; Two journals cannot establish an unambiguous recovery order.
        if pending.Length > 1
            return false
        return !pending.Length || RecoverExtensionDataImportStage(folder, pending[1])
    }
    catch
        return false
}

; All named files are staged and verified before either tree is renamed.
; Unlisted destination files survive; only the listed source files replace
; corresponding files. The original destination tree is retained as backup.
CopyCompatibleExtensionData(folder, source, names, expected)
{
    folderKey := ExtensionPathKey(folder), sourceKey := ExtensionPathKey(source)
    if !ExtensionOwnedPackage(folder) || !ResourcePlainDirectory(folder) || !ResourcePlainDirectory(source)
        || folderKey = "" || sourceKey = "" || ExtensionPathsOverlap(folderKey, sourceKey)
        || ExtensionWriterPending(folder) || ExtensionDataImportPending(folder) || !expected.Count
        throw Error("Invalid data transfer source or destination.")
    if !ExtensionTransferHashesEqual(expected, ExtensionTransferFileHashes(source, names))
        throw Error("Source files changed before import.")
    data := ExtensionDataDirectory(folder)
    original := ExtensionDataTreeSnapshot(data)
    stage := folder "\.tes3np-data-import-" NewLauncherFileId()
    if FileExist(stage)
        throw Error("Data import staging already exists.")
    replacement := stage "\replacement", backup := stage "\backup", marker := stage "\pending"
    journalPublished := false, stageOwned := false
    try
    {
        ResourceEnsureDirectory(stage, true)
        stageOwned := true
        ResourceEnsureDirectory(replacement, true)
        if original != ""
        {
            visited := 0, bytes := 0
            CopyOfficialExtensionExtras(data, replacement, Map(), &visited, &bytes, 1)
            if !(ExtensionDataTreeSnapshot(replacement) == original)
                throw Error("Existing data backup verification failed.")
        }
        for name, digest in expected
        {
            target := replacement "\" name
            if FileExist(target) && RegExMatch(FileExist(target), "[DL]")
                throw Error("Invalid data replacement file.")
            FileCopy(source "\" name, target, true)
            if SHA256File(target) != digest
                throw Error("Copied data hash mismatch.")
        }
        proposed := ExtensionDataTreeSnapshot(replacement)
        if !ExtensionTransferHashesEqual(expected, ExtensionTransferFileHashes(source, names))
            || !(ExtensionDataTreeSnapshot(data) == original)
            throw Error("Data changed during import.")
        journal := ExtensionDataImportJournal(original, proposed)
        temporaryMarker := stage "\pending.tmp"
        if FileExist(marker) || FileExist(temporaryMarker) || !ResourcePlainDirectory(stage)
            throw Error("Unexpected data recovery journal.")
        FileAppend(journal, temporaryMarker, "UTF-8-RAW")
        if !(ReadExtensionDataImportJournal(temporaryMarker).Contents == journal)
            throw Error("Could not record data recovery.")
        if !DllCall("MoveFileExW", "Str", temporaryMarker, "Str", marker, "UInt", 8, "Int")
            throw Error("Could not publish data recovery.")
        journalPublished := true
        if !(ReadExtensionDataImportJournal(marker).Contents == journal)
            || !(ExtensionDataTreeSnapshot(data) == original)
            || !(ExtensionDataTreeSnapshot(replacement) == proposed)
            || ExtensionDataTreeSnapshot(backup) != ""
            throw Error("Managed data changed before installation.")
        if original != ""
            DirMove(data, backup)
        DirMove(replacement, data)
        if !(ExtensionDataTreeSnapshot(data) == proposed)
            || !(ExtensionDataTreeSnapshot(backup) == original)
            || ExtensionDataTreeSnapshot(replacement) != ""
            || !(ReadExtensionDataImportJournal(marker).Contents == journal)
            throw Error("Imported data verification failed.")
        FileDelete(marker)
        journalPublished := false
        return DirExist(backup) ? backup : ""
    }
    catch
    {
        ; Never move or delete an unverified installed tree on failure.
        ; Recovery may only restore an intact backup into an absent target.
        if journalPublished && FileExist(marker)
            try RecoverExtensionDataImportStage(folder, stage)
        throw Error("Data import did not complete. Original source data was not modified. Reopen the launcher if recovery is required.")
    }
    finally
    {
        if stageOwned && !journalPublished && !FileExist(marker) && !FileExist(backup)
            try DeleteLauncherStagingTree(stage)
    }
}

RequestExtensionDataTransfer(item, firstRun := false)
{
    if !ExtensionTransferTargetReady(item, firstRun)
        return false
    spec := ExtensionDataTransferSpec(item.Folder)
    if !IsObject(spec)
        return firstRun
    sources := ExtensionTransferSources(item, spec)
    if !sources.Length
    {
        if !firstRun
            MsgBox("No compatible existing data was found.", "Extension Data")
        return firstRun
    }
    if firstRun
    {
        choices := [
            {Caption: "Copy Existing Data", Description: "Choose compatible saved data. The original files remain untouched.", Action: "copy"},
            {Caption: "Start Fresh", Description: "Use an independent empty data directory.", Action: "fresh"},
            {Caption: "Cancel", Description: "Do not start this extension.", Action: "cancel"}]
        choice := ShowNativeMacroLaunchChoices("Extension Data", "Compatible existing data was found for " item.Name ".", choices, 620)
        if !IsObject(choice) || choice.Action = "cancel"
            return false
        if choice.Action = "fresh"
        {
            if !ExtensionTransferTargetReady(item, firstRun)
                return false
            ExtensionDataDirectory(item.Folder, true)
            return true
        }
    }
    for index, source in sources
    {
        names := ""
        for name, digest in source.Hashes
            names .= (names = "" ? "" : Chr(10)) name
        choices := [{Caption: "Copy This Data", Description: "Copy the listed files. Existing destination files with these names will be replaced; the original destination is backed up.", Action: "copy"}]
        if index < sources.Length
            choices.Push({Caption: "Next Source", Description: "", Action: "next"})
        choices.Push({Caption: "Cancel", Description: "", Action: "cancel"})
        choice := ShowNativeMacroLaunchChoices("Extension Data", "Source: " source.Name Chr(10) source.Root Chr(10) Chr(10) names
            . Chr(10) Chr(10) "Destination: " item.Name Chr(10) ExtensionDataDirectory(item.Folder)
            . Chr(10) Chr(10) "Close other programs using these files before copying.", choices, 620)
        if !IsObject(choice) || choice.Action = "cancel"
            return false
        if choice.Action = "next"
            continue
        if !ExtensionTransferWritersStopped(item)
        {
            MsgBox("Stop other running extensions before copying existing data.", "Extension Data", "Icon!")
            return false
        }
        previous := Critical("On")
        try
        {
            if !ExtensionTransferTargetReady(item, firstRun) || !ExtensionTransferWritersStopped(item)
                return false
            if (!firstRun && (!item.HasOwnProp("Official") || !IsObject(item.Official)))
                || (item.HasOwnProp("Official") && IsObject(item.Official)
                    && (FindOfficialExtension(item.Official.Id) != item || !OfficialPackageMatches(item.Folder, item.Official)))
                throw Error("Installed extension files changed. Update the extension before importing data.")
            current := ExtensionDataTransferSpec(item.Folder)
            if !IsObject(current) || current.Family != spec.Family
                return false
            ; The user approved one exact source and file snapshot, not a
            ; replacement source that appeared while the dialog was open.
            selected := 0
            for candidate in ExtensionTransferSources(item, current)
                if candidate.Root = source.Root && candidate.Item = source.Item
                    && ExtensionTransferHashesEqual(candidate.Hashes, source.Hashes)
                {
                    selected := candidate
                    break
                }
            if !IsObject(selected)
                throw Error("Selected data changed before copying.")
            backup := CopyCompatibleExtensionData(item.Folder, selected.Root, selected.Names, selected.Hashes)
            if selected.HasOwnProp("PortableKey")
                ArchiveAppliedPortableExtension(selected)
        }
        finally Critical(previous)
        if !firstRun
            MsgBox("Existing data copied successfully." (backup = "" ? "" : Chr(10) Chr(10) "Original destination backup:" Chr(10) backup Chr(10) "Keep a separate copy before uninstalling."), "Extension Data")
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
    ; Preserve exact character offsets between code and masked strings for call scanning.
    first := StrLen(code) - StrLen(LTrim(code)) + 1
    code := Trim(code)
    return {Code: code, Mask: Trim(mask), AlignedMask: SubStr(mask, first, StrLen(code)),
        Complete: quote = "" && !escaped}
}

; Split only top-level call arguments. Refuse malformed strings and delimiters.
ExtensionEvidenceArguments(source, spans := 0)
{
    args := [], part := "", quote := "", stack := [], escaped := false
    offset := 0, start := 1
    for char in StrSplit(source)
    {
        offset += StrLen(char)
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
            stack.Push(char)
        else if InStr(")]}", char)
        {
            if !stack.Length || InStr(")]}", char) != InStr("([{", stack.Pop())
                return 0
        }
        else if char = "," && !stack.Length
        {
            args.Push(Trim(part)), part := ""
            if IsObject(spans)
                spans.Push({Start: start, Length: offset - start})
            start := offset + 1
            continue
        }
        part .= char
    }
    if stack.Length || quote != "" || escaped
        return 0
    args.Push(Trim(part))
    if IsObject(spans)
        spans.Push({Start: start, Length: offset - start + 1})
    return args
}

; Only an exactly balanced parenthesized expression is a call. Strings have
; already been masked without changing positions. Never execute package code.
ExtensionEvidenceCallEnd(mask, opening)
{
    stack := []
    Loop StrLen(mask) - opening + 1
    {
        position := opening + A_Index - 1, char := SubStr(mask, position, 1)
        if InStr("([{", char)
            stack.Push(char)
        else if InStr(")]}", char)
        {
            if !stack.Length || InStr(")]}", char) != InStr("([{", stack.Pop())
                return 0
            if !stack.Length
                return position
        }
    }
    return 0
}

ExtensionEvidenceWholeCall(source)
{
    lex := ExtensionEvidenceLine(source)
    if !lex.Complete || !RegExMatch(lex.AlignedMask, 'i)\A([a-z_][a-z0-9_]*)\s*\(', &match)
        return 0
    opening := StrLen(match[0])
    if ExtensionEvidenceCallEnd(lex.AlignedMask, opening) != StrLen(lex.Code)
        return 0
    return {Name: match[1], Text: SubStr(lex.Code, opening + 1, StrLen(lex.Code) - opening - 1)}
}

; Recognize only explicit call sites, including nested calls and calls in
; assignments/conditions. A method or malformed call never becomes proof.
ExtensionEvidenceFileCalls(lex)
{
    names := 'FileRead|IniRead|FileGetSize|FileAppend|IniWrite|IniDelete|FileDelete|FileCopy|FileMove|FileSetAttrib|FileSetTime|FileGetTime|FileGetAttrib|DirCreate|DirDelete|DirCopy|DirMove|FileExist|DirExist|FileOpen'
    pattern := 'i)\b(' names ')\s*\('
    result := ExtensionEvidenceNamedCalls(lex, pattern)
    ; Function references and other indirect uses are not verified calls.
    remaining := RegExReplace(lex.AlignedMask, pattern, " ")
    if RegExMatch(remaining, 'i)\b(?:' names ')\b')
        result.Unknown := true
    ; Only this explicit native read-only metadata signature is supported.
    ; Do not treat arbitrary DllCall or a custom wrapper as file evidence.
    if InStr(lex.Code, "GetFileAttributes")
    {
        native := ExtensionEvidenceNamedCalls(lex, 'i)\b(DllCall)\s*\(')
        if native.Unknown
            result.Unknown := true
        for site in native.Calls
        {
            target := site.Args.Length ? ExtensionEvidenceLiteral(site.Args[1]) : ""
            if !site.Args.Length || !InStr(site.Args[1], "GetFileAttributes")
                continue
            if site.Args.Length = 4 && target == "GetFileAttributesW"
                && ExtensionEvidenceLiteral(site.Args[2]) = "WStr"
                && ExtensionEvidenceLiteral(site.Args[4]) = "UInt"
            {
                site.Name := "GetFileAttributesW"
                result.Calls.Push(site)
            }
            else
                result.Unknown := true
        }
    }
    return result
}

ExtensionEvidenceNamedCalls(lex, pattern)
{
    result := {Calls: [], Unknown: false}
    if !lex.Complete || StrLen(lex.AlignedMask) != StrLen(lex.Code)
    {
        result.Unknown := true
        return result
    }
    position := 1, visited := 0
    while found := RegExMatch(lex.AlignedMask, pattern, &match, position)
    {
        opening := found + StrLen(match[0]) - 1
        position := opening + 1
        if ++visited > 128
        {
            result.Unknown := true
            break
        }
        ; A call through a property, object or dynamic receiver is not a
        ; verified built-in operation.
        if found > 1 && RegExMatch(RTrim(SubStr(lex.AlignedMask, 1, found - 1)), '\.\z')
        {
            result.Unknown := true
            continue
        }
        ending := ExtensionEvidenceCallEnd(lex.AlignedMask, opening)
        if !ending
        {
            result.Unknown := true
            continue
        }
        spans := []
        arguments := ExtensionEvidenceArguments(SubStr(lex.Code, opening + 1, ending - opening - 1), spans)
        if !IsObject(arguments)
        {
            result.Unknown := true
            continue
        }
        for span in spans
            span.Start += opening
        result.Calls.Push({Name: match[1], Args: arguments, Spans: spans})
    }
    return result
}


; Only a fixed installation-local leaf template with decimal substitutions.
; No dynamic directories, aliases, external bases or rewrite eligibility.
ExtensionEvidenceLocalNumericPath(argument)
{
    if !RegExMatch(Trim(argument), 'i)\AA_ScriptDir[ \t]+(Format\(.+\))\z', &match)
        return false
    call := ExtensionEvidenceWholeCall(match[1])
    if !IsObject(call) || StrLower(call.Name) != "format"
        return false
    args := ExtensionEvidenceArguments(call.Text)
    if !IsObject(args) || args.Length < 2 || args.Length > 9
        return false
    template := ExtensionEvidenceLiteral(args[1])
    if StrLen(template) > 180
        || !RegExMatch(template, '\A\\\.tes3np-data\\[a-zA-Z0-9_][a-zA-Z0-9_. -]*(?:\{:(?:0[1-8])?d\}[a-zA-Z0-9_. -]*)+\.[a-zA-Z0-9]{1,12}\z')
        return false
    exemplar := RegExReplace(template, '\{:(?:0[1-8])?d\}', "9", &count)
    if count != args.Length - 1 || !ExtensionEvidenceSafeSuffix(exemplar)
        return false
    if RegExMatch(template, 'i)\A\\\.tes3np-data\\(?:COM|LPT)\{:')
        return false
    for index, value in args
        if index > 1 && !RegExMatch(value, 'i)\A(?:[a-z_][a-z0-9_]*|[0-9]{1,18})\z')
            return false
    return true
}


; The launcher session protocol uses a fixed installation-local directory
; with a hexadecimal identity. Numeric formatting cannot inject path
; separators. This is lexical path evidence, not authentication or a sandbox.
ExtensionEvidenceLocalSessionPath(argument, name)
{
    if !RegExMatch(Trim(argument), 'i)\AA_ScriptDir[ \t]+(Format\(.+\))\z', &match)
        return false
    call := ExtensionEvidenceWholeCall(match[1])
    if !IsObject(call) || StrLower(call.Name) != "format"
        return false
    args := ExtensionEvidenceArguments(call.Text)
    if !IsObject(args) || args.Length != 5
        return false
    template := ExtensionEvidenceLiteral(args[1])
    prefix := '\.tes3np-data\temp\tes3np-macro-session-{:08x}{:08x}{:08x}{:08x}'
    if SubStr(template, 1, StrLen(prefix)) !== prefix
        return false
    leaf := SubStr(template, StrLen(prefix) + 1)
    if StrLower(name) = "direxist"
    {
        if leaf != ""
            return false
    }
    else if !RegExMatch(leaf, '\A\\[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,63}\.[a-zA-Z0-9]{1,12}\z')
        || !ExtensionEvidenceSafeSuffix(leaf)
        return false
    for index, value in args
        if index > 1 && !RegExMatch(value, 'i)\A(?:[a-z_][a-z0-9_]*|[0-9]{1,10})\z')
            return false
    return true
}

; Complex statements cannot confer rewrite eligibility or carry aliases
; through branches/unknown calls. Only independently fixed arguments can
; contribute evidence; unresolved paths still generate actionable warnings.
ExtensionEvidenceStandardStream(name, position, argument)
{
    ; A stdout/stderr marker is special only at FileAppend's output position.
    ; A wildcard delete, move, or other file operand remains uncertain.
    return StrLower(name) = "fileappend" && position = 2 && (argument = '"*"' || argument = '"**"')
}

; Only a complete assignment of a built-in text transform with scalar
; operands is recognized. The result is not a fixed path or rewrite alias.
ExtensionEvidenceTextTransform(lex)
{
    if !lex.Complete || !RegExMatch(lex.Code, 'i)\A[a-z_][a-z0-9_]*\s*:=\s*(.+)\z', &match)
        return false
    call := ExtensionEvidenceWholeCall(match[1])
    if !IsObject(call) || !RegExMatch(call.Name, 'i)\A(?:StrReplace|RegExReplace)\z')
        return false
    args := ExtensionEvidenceArguments(call.Text)
    if !IsObject(args) || (args.Length != 3 && !(StrLower(call.Name) = "strreplace" && args.Length = 4
        && RegExMatch(args[4], 'i)\A(?:true|false)\z')))
        return false
    ; Regex patterns must be fixed text without PCRE callout/control syntax.
    if StrLower(call.Name) = "regexreplace"
    {
        pattern := ExtensionEvidenceLiteral(args[2])
        if pattern = "" || InStr(pattern, "(?") || InStr(pattern, "(*")
            return false
    }
    for index, arg in args
    {
        if index = 4
            continue
        if RegExMatch(arg, 'i)\A[a-z_][a-z0-9_]*\z') || arg = '""' || arg = "''"
            continue
        if ExtensionEvidenceLiteral(arg) != ""
            continue
        if RegExMatch(arg, 'i)\A("[^"\x60\x00-\x1f]*"|\x27[^\x27\x60\x00-\x1f]*\x27)[ \t]+[a-z_][a-z0-9_]*\z')
            continue
        return false
    }
    return true
}

; A direct A_LoopFileFullPath delete is local only in this complete,
; nonrecursive loop shape. No nested loop, arbitrary call or variable path
; can intervene. Match all surrounding statements, not a remembered alias.
ExtensionEvidenceLocalEnumeratedDelete(lines, lineNo)
{
    if lineNo < 7 || lineNo + 5 > lines.Length
        return false
    parts := []
    Loop 12
    {
        line := Trim(RTrim(lines[lineNo - 6 + A_Index - 1], Chr(13)))
        if StrLen(line) > 65536
            return false
        parts.Push(line)
    }
    if !RegExMatch(parts[1], 'i)\ALoop Files, A_ScriptDir "\\\.tes3np-data\\([a-z0-9_][a-z0-9_.-]{0,63})\*\.([a-z0-9]{1,12})", "F"\z', &pattern)
        || !ExtensionEvidenceSafeSuffix("\" pattern[1] "x." pattern[2])
        return false
    return parts[2] = "{" && parts[3] = "try" && parts[4] = "{"
        && parts[5] = 'if !DirExist(A_ScriptDir) || !DirExist(A_ScriptDir "\.tes3np-data") || InStr(DirExist(A_ScriptDir), "L") || InStr(DirExist(A_ScriptDir "\.tes3np-data"), "L") || InStr(A_LoopFileAttrib, "L")'
        && RegExMatch(parts[6], 'i)\Athrow Error\("[a-z0-9 .-]+"\)\z')
        && parts[7] = "FileDelete(A_LoopFileFullPath)"
        && RegExMatch(parts[8], 'i)\A[a-z_][a-z0-9_]* \+= 1\z')
        && parts[9] = "}" && parts[10] = "catch"
        && RegExMatch(parts[11], 'i)\A[a-z_][a-z0-9_]* \+= 1\z')
        && parts[12] = "}"
}

ExtensionEvidenceReviewComplex(scan, lex, file, lineNo, sites := 0)
{
    if !IsObject(sites)
        sites := ExtensionEvidenceFileCalls(lex)
    aliases := ExtensionEvidenceMap()
    unexplained := lex.AlignedMask
    for call in sites.Calls
    {
        for operation in ExtensionEvidenceOperation(call.Name, call.Args)
        {
            if call.Args.Length < operation[1]
            {
                ExtensionScanNote(scan, "The expected path argument could not be identified.", file, lineNo,
                    call.Name " (path argument " operation[1] ")")
                continue
            }
            argument := call.Args[operation[1]]
            if operation[3] != "directory" && (ExtensionEvidenceLocalNumericPath(argument)
                || ExtensionEvidenceLocalSessionPath(argument, call.Name))
                continue
            value := ExtensionEvidenceExpression(argument, aliases)
            if !IsObject(value)
            {
                if !ExtensionEvidenceStandardStream(call.Name, operation[1], argument)
                {
                    ExtensionScanNote(scan, "The path could not be resolved to a fixed location. Check how the path argument is constructed.",
                        file, lineNo, ExtensionEvidencePathHint(call.Name, operation, argument))
                }
                continue
            }
            if !value.Local
                ExtensionEvidenceAdd(scan, {Key: value.Key, Access: operation[2], Kind: operation[3],
                    Operation: StrLower(call.Name), File: file, LineNo: lineNo, Group: 0})
            ; A fully resolved argument can account for only its own lexical
            ; span. Do not clear identical strings or external bases elsewhere.
            span := call.Spans[operation[1]]
            if span.Start < 1 || span.Length < 1 || span.Start + span.Length - 1 > StrLen(unexplained)
                || Trim(SubStr(lex.Code, span.Start, span.Length)) !== argument
            {
                sites.Unknown := true
                continue
            }
            unexplained := SubStr(unexplained, 1, span.Start - 1)
                . RegExReplace(SubStr(unexplained, span.Start, span.Length), ".", " ")
                . SubStr(unexplained, span.Start + span.Length)
        }
    }
    ; Retain uncertainty for unrecognized file-related syntax or external
    ; base/environment references not explained by a fixed call. This is not
    ; an interpreter: do not infer what unrelated calls might do.
    ; The declared environment value may be read for comparison, but it is
    ; not a proven path. Any subsequent file operation on the value is reviewed.
    managedEnvRead := RegExMatch(lex.Code, 'i)\A(?:(?:global|local|static)\s+)?[a-z_][a-z0-9_]*\s*:=\s*EnvGet\(\s*"TES3NP_EXTENSION_DATA"\s*\)\z')
    if sites.Unknown || (RegExMatch(unexplained, 'i)\b(?:A_AppData(?:Common)?|A_Temp|A_MyDocuments|A_Desktop(?:Common)?|A_ProgramFiles|A_WorkingDir)\b') && !ExtensionEvidenceTextTransform(lex))
        || RegExMatch(lex.Mask, 'i)\b(?:RegWrite|RegDelete)\b')
        || (!managedEnvRead && RegExMatch(lex.Mask, 'i)\bEnvGet\b'))
        || (!sites.Calls.Length && RegExMatch(lex.Mask, 'i)\b(?:FileRead|FileAppend|FileOpen|FileCopy|FileMove|FileDelete|IniRead|IniWrite|IniDelete|DirCreate|DirDelete|DirMove|DirCopy|FileExist|DirExist|FileGetSize|FileGetTime|FileGetAttrib|FileSetAttrib|FileSetTime)\b'))
        ExtensionScanNote(scan, "A file-related expression uses syntax the scanner cannot verify.", file, lineNo)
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
        case "getfileattributesw":
            ; Reached only through exact parsed DllCall signature, not a
            ; user-defined GetFileAttributesW function. Its target may be a directory.
            return [[3, "read", "unknown"]]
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

ExtensionEvidencePathHint(name, operation, argument)
{
    hint := RegExMatch(argument, "i)\A[a-z_][a-z0-9_]{0,63}\z") ? ", variable " argument : ""
    ; Retain only a controlled access category, never raw mode or path data.
    if StrLower(name) = "fileopen" && (operation[2] = "read" || operation[2] = "write")
        hint .= ", mode " operation[2]
    return name " (path argument " operation[1] hint ")"
}

ExtensionEvidenceAdd(scan, item)
{
    if scan.Records.Length >= 256
    {
        ExtensionScanNote(scan, "The file operation evidence limit was reached.", item.File, item.LineNo, item.Operation)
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
    lines := StrSplit(source, Chr(10))
    for raw in lines
    {
        lineNo += 1
        line := RTrim(raw, Chr(13)), trimmed := Trim(line)
        if StrLen(line) > 65536
        {
            ExtensionScanNote(scan, "The source line exceeds the supported lexical review length.", file, lineNo)
            rewriteSafe := false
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
            inContinuation := true, rewriteSafe := false
            ExtensionScanNote(scan, "Continuation syntax was not analyzed as a fixed file expression.", file, lineNo)
            aliases := ExtensionEvidenceMap()
            continue
        }
        if InStr(trimmed, "/*") = 1
        {
            inComment := true
            ExtensionScanNote(scan, "Block-comment syntax was marked uncertain by the conservative lexical scan.", file, lineNo)
            rewriteSafe := false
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
            ExtensionScanNote(scan, "The source line could not be parsed completely.", file, lineNo)
            simple := false, rewriteSafe := false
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
            ExtensionEvidenceReviewComplex(scan, lex, file, lineNo)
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
                        ExtensionScanNote(scan, "The source reference evidence limit was reached.", file, lineNo, "Path declaration")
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
        sites := ExtensionEvidenceFileCalls(lex)
        call := !sites.Unknown && sites.Calls.Length = 1 ? ExtensionEvidenceWholeCall(callText) : 0
        if IsObject(call) && StrLower(call.Name) = StrLower(sites.Calls[1].Name)
            && StrLower(call.Name) != "getfileattributesw"
        {
            args := ExtensionEvidenceArguments(call.Text)
            if !IsObject(args)
            {
                if ExtensionEvidenceOperation(call.Name, []).Length
                    ExtensionScanNote(scan, "The operation arguments could not be parsed completely.", file, lineNo, call.Name)
                rewriteSafe := false
                for variable, known in aliases
                    if IsObject(known.Group)
                        known.Group.Safe := false
                aliases := ExtensionEvidenceMap()
                continue
            }
            operations := ExtensionEvidenceOperation(call.Name, args)
            if operations.Length
            {
                used := ExtensionEvidenceMap()
                for operation in operations
                {
                    if args.Length < operation[1]
                    {
                        ExtensionScanNote(scan, "The expected path argument could not be identified.", file, lineNo,
                            call.Name " (path argument " operation[1] ")")
                        continue
                    }
                    if StrLower(call.Name) = "filedelete" && operation[1] = 1 && args.Length = 1
                        && args[1] = "A_LoopFileFullPath" && ExtensionEvidenceLocalEnumeratedDelete(lines, lineNo)
                    {
                        rewriteSafe := false
                        continue
                    }
                    if operation[3] != "directory" && (ExtensionEvidenceLocalNumericPath(args[operation[1]])
                        || ExtensionEvidenceLocalSessionPath(args[operation[1]], call.Name))
                    {
                        rewriteSafe := false
                        continue
                    }
                    value := ExtensionEvidenceExpression(args[operation[1]], aliases)
                    if !IsObject(value)
                    {
                        if !ExtensionEvidenceStandardStream(call.Name, operation[1], args[operation[1]])
                        {
                            argument := Trim(args[operation[1]])
                            ExtensionScanNote(scan, "The path could not be resolved to a fixed location. Check how the path argument is constructed.",
                                file, lineNo, ExtensionEvidencePathHint(call.Name, operation, argument))
                        }
                        rewriteSafe := false
                        continue
                    }
                    if value.Alias != ""
                        used[value.Alias] := operation[1]
                    if value.Local
                        continue
                    item := {Key: value.Key, Access: operation[2], Kind: operation[3],
                        Operation: StrLower(call.Name), File: file, LineNo: lineNo, Group: value.Group}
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
        ExtensionEvidenceReviewComplex(scan, lex, file, lineNo, sites)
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
                        ExtensionScanNote(result, "The exact file conflict evidence limit was reached.")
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
                    ExtensionScanNote(result, "The incoming file evidence limit was reached.")
                peerKnown := false
                for knownPeer in entry.Peers
                    if knownPeer.Identity = identity
                        peerKnown := true
                if !peerKnown
                {
                    if entry.Peers.Length < 128
                        entry.Peers.Push({Name: peer.Name, Identity: identity, Record: other})
                    else
                        ExtensionScanNote(result, "The installed file evidence limit was reached.")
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
                ; The exact same-key read metadata is additional context
                ; for an already confirmed file collision with this peer.
                if item.Key = other.Key && (item.Operation = "getfileattributesw" || other.Operation = "getfileattributesw")
                    && seen.Has(item.Key)
                {
                    confirmed := false
                    for knownPeer in seen[item.Key].Peers
                        if knownPeer.Identity = identity
                        {
                            confirmed := true
                            break
                        }
                    if confirmed
                        continue
                }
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
                    ExtensionScanNote(result, "The possible shared location evidence limit was reached.")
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
    ExtensionScanNote(result, "The file comparison work limit was reached before every location could be checked.")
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
            PathKind: item.Incoming.HasOwnProp("Kind") ? item.Incoming.Kind : "", Peer: item.Peer, Group: "", Detail: "These extensions may use the same files or folder. No matching file was confirmed." Chr(13) Chr(10)
            . "Other path: " item.Installed.Key})
    }
    for item in review.External
        rows.Push({Name: "Files outside extension", Path: item.Key, Peer: "",
            PathKind: item.HasOwnProp("Kind") ? item.Kind : "", Group: "",
            Detail: "This extension refers to a location outside its own directory. No matching file in another extension was confirmed."})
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
    if verb = "Install"
        return "Amend " count (count = 1 ? " Conflict" : " Conflicts") " and Upload"
    return "Fix " (count > 10 ? "10+" : count) (count = 1 ? " File" : " Files") " and " verb
}

ExtensionReviewAcceptCaption(count, verb)
{
    return verb = "Install" ? (count ? "Ignore Conflicts and Upload" : "Finish and Upload") : verb " Anyway"
}

ExtensionReviewNativeCheck(control)
{
    return DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x00F0,
        "Ptr", 0, "Ptr", 0, "Ptr") = 1
}

ExtensionReviewCardText(row)
{
    ; Confirmed peer attribution is shown in the independent installed list.
    if row.HasOwnProp("Resolution")
    {
        detail := SubStr(row.Detail, InStr(row.Detail, Chr(10)) + 1)
        return "File location:" Chr(13) Chr(10) row.Path Chr(13) Chr(10) detail
    }
    detail := row.HasOwnProp("Diagnostic") ? row.Diagnostic : row.Detail
    if row.Peer != ""
        detail := "Affected extension: " row.Peer Chr(13) Chr(10) detail
    return detail (row.Path = "" ? "" : Chr(13) Chr(10) "File location:" Chr(13) Chr(10) row.Path)
}

ExtensionReviewFitLine(control, value, width)
{
    width := Max(1, width)
    if MeasureAccessibleSingleLineText(control, value).Width <= width
        return value
    ellipsis := "..."
    if MeasureAccessibleSingleLineText(control, ellipsis).Width > width
        return ""
    ; Preserve the beginning and filename/end, never cut a grapheme.
    clusters := [], pos := 1
    while RegExMatch(value, "\X", &cluster, pos)
    {
        clusters.Push(cluster[0])
        pos := cluster.Pos + cluster.Len
    }
    low := 0, high := Max(0, clusters.Length - 1), best := ellipsis
    while low <= high
    {
        keep := (low + high) // 2
        head := keep // 3, tail := keep - head
        candidate := ""
        Loop head
            candidate .= clusters[A_Index]
        candidate .= ellipsis
        Loop tail
            candidate .= clusters[clusters.Length - tail + A_Index]
        if MeasureAccessibleSingleLineText(control, candidate).Width <= width
            best := candidate, low := keep + 1
        else
            high := keep - 1
    }
    return best
}

ExtensionReviewFitPath(control, path, width)
{
    if MeasureAccessibleSingleLineText(control, path).Width <= width
        return path
    SplitPath(path, &leaf, &directory)
    best := "...\" leaf
    if MeasureAccessibleSingleLineText(control, best).Width > width
        return ExtensionReviewFitLine(control, path, width)
    ; Prefer complete leading directory components and the complete leaf.
    prefix := ""
    for index, component in StrSplit(directory, "\")
    {
        prefix .= (index = 1 ? "" : "\") component
        if prefix = ""
            continue
        candidate := RTrim(prefix, "\") "\...\" leaf
        if MeasureAccessibleSingleLineText(control, candidate).Width > width
            break
        best := candidate
    }
    return best
}

; Keep the standard checkbox HWND and its full accessible filename even
; when its visible label is a separate, aligned native static control.
ExtensionReviewAnnotateCheck(card, name)
{
    if card.HasOwnProp("AccessibleName") && card.AccessibleName == name
        return
    if !card.HasOwnProp("NameService")
    {
        card.NameService := ComObject("{B5F8350B-0548-48B1-A6EE-88BD00B4A5E7}",
            "{6E26E776-04F0-495D-80E4-3330352E3169}")
        card.NameGuid := Buffer(16, 0)
        if DllCall("ole32\CLSIDFromString", "WStr", "{608D3DF8-8128-4AA7-A428-F55E49267291}",
            "Ptr", card.NameGuid, "Int") != 0
            throw Error("Unable to prepare native accessible name.")
    }
    ; IAccPropServices::SetHwndPropStr, OBJID_CLIENT, CHILDID_SELF.
    ; A by-value GUID uses indirect passing on Win64 and four DWORDs on Win32.
    if A_PtrSize = 8
        ComCall(7, card.NameService, "Ptr", card.Check.Hwnd, "UInt", 0xFFFFFFFC,
            "UInt", 0, "Ptr", card.NameGuid, "WStr", name)
    else
        ComCall(7, card.NameService, "Ptr", card.Check.Hwnd, "UInt", 0xFFFFFFFC,
            "UInt", 0, "UInt", NumGet(card.NameGuid, 0, "UInt"), "UInt", NumGet(card.NameGuid, 4, "UInt"),
            "UInt", NumGet(card.NameGuid, 8, "UInt"), "UInt", NumGet(card.NameGuid, 12, "UInt"), "WStr", name)
    card.AccessibleName := name
}

ExtensionReviewClearCheckNames(state)
{
    if !state.HasOwnProp("Cards")
        return
    for card in state.Cards
        if card.HasOwnProp("NameService")
        {
            if card.HasOwnProp("NameGuid") && DllCall("IsWindow", "Ptr", card.Check.Hwnd)
                try ComCall(9, card.NameService, "Ptr", card.Check.Hwnd, "UInt", 0xFFFFFFFC,
                    "UInt", 0, "Ptr", card.NameGuid, "Int", 1)
            card.DeleteProp("NameService")
        }
}

ExtensionReviewFileTitleClick(state, card, *)
{
    if state.Closed || state.Closing || state.PopupOpen || state.Syncing || !card.Check.Enabled
        return
    ; Preserve clicking the filename as a native checkbox activation.
    DllCall("SendMessageW", "Ptr", card.Check.Hwnd, "UInt", 0x00F5, "Ptr", 0, "Ptr", 0)
}

ExtensionReviewSeparateCheck(card)
{
    return card.HasOwnProp("SeparateCheck") && card.SeparateCheck
}

ExtensionReviewRenderedName(card, row)
{
    name := ExtensionReviewDisplayName(row)
    if !row.HasOwnProp("Resolution")
        return name
    if ExtensionReviewSeparateCheck(card)
    {
        card.Title.GetPos(, , &width)
        return ExtensionReviewFitLine(card.Title, name, width - 6)
    }
    card.Check.GetPos(, , &width)
    scale := card.Check.Gui.HasOwnProp("OwnedContentScale") ? card.Check.Gui.OwnedContentScale : 1.0
    return ExtensionReviewFitLine(card.Check, name, width - Max(24, Round(36 * scale)))
}

ExtensionReviewFileNote(row)
{
    if row.Resolution = "Review only"
        return ""
    if row.Group = ""
        return "Cannot amend automatically."
    if InStr(row.Resolution, "Linked (") = 1
        return SubStr(row.Detail, InStr(row.Detail, Chr(10)) + 1)
    return ""
}

ExtensionReviewRenderedBody(card, row)
{
    if !row.HasOwnProp("Resolution")
        return ExtensionReviewCardText(row)
    card.Body.GetPos(, , &width)
    rect := Buffer(16, 0)
    DllCall("SendMessageW", "Ptr", card.Body.Hwnd, "UInt", 0x00B2, "Ptr", 0, "Ptr", rect)
    nativeWidth := NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int")
    textWidth := nativeWidth > 0 ? Min(width - 12, nativeWidth - 8) : width - 12
    path := ExtensionReviewFitPath(card.Body, row.Path, Max(1, textWidth))
    note := ExtensionReviewFileNote(row)
    return "File location:" Chr(13) Chr(10) path (note = "" ? "" : Chr(13) Chr(10) note)
}

ExtensionReviewCardStatus(row, selected)
{
    return row.Group = "" ? "Review only" : selected.Has(row.Group)
        ? "Files will be kept separate" : "Files will remain shared"
}

ExtensionReviewSelectionMatches(state)
{
    if state.WarningOnly
        return !state.Selected.Count && !IsObject(state.Resolve)
    eligible := ExtensionEvidenceMap()
    for row in state.Rows
        if row.Group != ""
            eligible[row.Group] := true
    for group, chosen in state.Selected
        if !chosen || !eligible.Has(group)
            return false
    base := 0, visible := 0
    for view in state.Views
    {
        files := base = 0 && state.Review.Files.Length > 0
        length := files ? state.Review.Files.Length : state.Rows.Length - base
        slots := files ? Min(length, 4) : 1
        if length < 1 || view.RowOffset != base || view.Length != length || view.Cards.Length != slots
            || view.First < 1 || view.First > length - slots + 1
            return false
        for slot, card in view.Cards
        {
            index := view.RowOffset + view.First + slot - 1
            visible += 1
            if card.Index != index || index < 1 || index > state.Rows.Length
                || visible > state.Cards.Length || state.Cards[visible] != card
                return false
            row := state.Rows[index]
            if !(StrReplace(card.Body.Value, Chr(13)) == StrReplace(ExtensionReviewRenderedBody(card, row), Chr(13)))
                return false
            separate := ExtensionReviewSeparateCheck(card)
            rendered := ExtensionReviewRenderedName(card, row)
            if !(card.Check.Text == (separate ? "" : rendered)) || !(card.Title.Text == rendered)
                || (separate && !(card.AccessibleName == row.Name))
                return false
            if card.Check.Visible != (row.Group != "" || view.Files) || card.Title.Visible != (separate || (row.Group = "" && !view.Files))
                || card.Check.Enabled != (row.Group != "")
                || card.Copy.Visible != (row.Path != "") || card.Copy.Enabled != (row.Path != "")
                || card.Status.Text != ExtensionReviewCardStatus(row, state.Selected)
                return false
            if ExtensionReviewNativeCheck(card.Check) != (row.Group != "" && state.Selected.Has(row.Group))
                return false
        }
        base += view.Length
    }
    if base != state.Rows.Length || visible != state.Cards.Length
        return false
    count := ExtensionEvidenceSelectedCount(state.Review.Files, state.Selected)
    total := 0
    for row in state.Rows
        if row.Group != ""
            total += 1
    if IsObject(state.All) && ExtensionReviewNativeCheck(state.All) != (total > 0 && count = total)
        return false
    if IsObject(state.Count) && state.Count.Text != count " of " state.Review.Files.Length " selected"
        return false
    return state.Resolve.Text = ExtensionReviewActionCaption(count, state.Verb)
        && state.Resolve.Enabled = (count > 0)
}

; Native review callbacks may be interrupted by a close action.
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
    if state.WarningOnly
    {
        state.Syncing := false
        return
    }
    state.Syncing := true
    try
    {
        for card in state.Cards
        {
            row := state.Rows[card.Index]
            eligible := row.Group != ""
            checked := eligible && state.Selected.Has(row.Group)
            if ExtensionReviewNativeCheck(card.Check) != checked
                card.Check.Value := checked ? 1 : 0
            card.Status.Text := ExtensionReviewCardStatus(row, state.Selected)
        }
        count := ExtensionEvidenceSelectedCount(state.Review.Files, state.Selected)
        if IsObject(state.Count)
            state.Count.Text := count " of " state.Review.Files.Length " selected"
        state.Resolve.Text := ExtensionReviewActionCaption(count, state.Verb)
        state.Resolve.Enabled := count > 0
        total := 0
        for row in state.Rows
            if row.Group != ""
                total += 1
        if IsObject(state.All)
        {
            state.All.Enabled := total > 0
            state.All.Value := total > 0 && count = total ? 1 : 0
        }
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
    if state.Closed || state.Syncing || state.Closing || state.WarningOnly
        return false
    total := 0
    for row in state.Rows
        if row.Group != ""
            total += 1
    count := ExtensionEvidenceSelectedCount(state.Review.Files, state.Selected)
    expectedAll := total > 0 && count = total
    ; Read actual native checkbox values on the modal owner thread.
    actualAll := IsObject(state.All) && ExtensionReviewNativeCheck(state.All)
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
    for card in state.Cards
    {
        row := state.Rows[card.Index]
        actual := ExtensionReviewNativeCheck(card.Check)
        if row.Group = ""
        {
            if actual
                repair := true
            continue
        }
        expected := state.Selected.Has(row.Group)
        if actual = expected
            continue
        ; A linked group follows a changed visible card, not unchanged peers.
        ; If simultaneous changes disagree, leave the files unchanged.
        changes[row.Group] := actual && (!changes.Has(row.Group) || changes[row.Group])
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

ExtensionReviewBindView(state, view)
{
    if state.WarningOnly
    {
        ExtensionReviewBindWarningView(state, view)
        return
    }
    for slot, card in view.Cards
    {
        index := view.RowOffset + view.First + slot - 1
        row := state.Rows[index]
        card.Index := index
        separate := ExtensionReviewSeparateCheck(card)
        if separate
            ExtensionReviewAnnotateCheck(card, row.Name)
        rendered := ExtensionReviewRenderedName(card, row)
        card.Check.Text := separate ? "" : rendered
        card.Title.Text := rendered
        eligible := row.Group != ""
        card.Check.Enabled := eligible
        card.Check.Visible := eligible || view.Files
        card.Title.Visible := separate || (!eligible && !view.Files)
        card.Body.Value := ExtensionReviewRenderedBody(card, row)
        ; Start the field at its first line after changing cards.
        DllCall("SendMessageW", "Ptr", card.Body.Hwnd, "UInt", 0x00B1, "Ptr", 0, "Ptr", 0)
        DllCall("SendMessageW", "Ptr", card.Body.Hwnd, "UInt", 0x00B7, "Ptr", 0, "Ptr", 0)
        card.Copy.Visible := row.Path != ""
        card.Copy.Enabled := row.Path != ""
        if !view.Files
        {
            card.Summary.Text := ExtensionReviewConcernSummary(row)
            card.Details.Text := "View Details"
            card.Body.Visible := false
            card.Summary.Visible := true
            NativeListScrollSync(card.DetailBar)
        }
    }
    if IsObject(view.Position)
    {
        view.Position.Text := view.First "-" (view.First + view.Cards.Length - 1) " of " view.Length
        view.Previous.Enabled := view.First > 1
        view.Next.Enabled := view.First + view.Cards.Length - 1 < view.Length
    }
}

ExtensionReviewScroll(state, view, delta, *)
{
    return ExtensionReviewRun(state, ExtensionReviewScrollCore, view, delta)
}

ExtensionReviewScrollCore(state, view, delta)
{
    if state.Closed || state.Syncing || state.Closing || state.CallbackDepth > 1
        || state.PendingClose != "" || !IsObject(view)
        return false
    ; Publish visible edits before reusing card HWNDs.
    ExtensionReviewReconcileCore(state)
    first := Max(1, Min(view.Length - view.Cards.Length + 1, view.First + delta))
    if first = view.First
        return false
    state.Syncing := true
    try
    {
        if !state.WarningOnly && !view.Files && state.DetailExpanded
            ExtensionReviewSetDetails(state, view.Cards[1], false)
        view.First := first
        ExtensionReviewBindView(state, view)
    }
    finally state.Syncing := false
    ExtensionReviewRefreshCore(state)
    if IsObject(view.Bar)
        NativeListScrollSync(view.Bar)
    return true
}

ExtensionReviewWheel(state, wParam, lParam, message, hwnd)
{
    if state.Closed || state.Syncing || state.Closing || state.CallbackDepth || state.PopupOpen
        || !IsObject(state.Panel) || !IsObject(state.ScrollEditor)
        return
    root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")
    if hwnd != state.Panel.Hwnd && root != state.Panel.Hwnd
        return
    if IsObject(state.InstalledBar) && state.InstalledBar.Page.MaxOffset > 1
    {
        result := UpdateNotesMouseWheel(state.InstalledFrame.Hwnd, state.InstalledBar.Page,
            state.InstalledBar.Refresh, wParam, lParam, message, hwnd)
        if Type(result) = "Integer"
            return result
    }
    for view in state.Views
    {
        if !view.Files
            for card in view.Cards
                if card.Body.Visible && card.DetailBar.Page.MaxOffset > 1
                {
                    result := UpdateNotesMouseWheel(card.Body.Hwnd, card.DetailBar.Page,
                        card.DetailBar.Refresh, wParam, lParam, message, hwnd)
                    if Type(result) != "Integer"
                        result := UpdateNotesMouseWheel(card.DetailBar.Lane.Hwnd, card.DetailBar.Page,
                            card.DetailBar.Refresh, wParam, lParam, message, hwnd)
                    if Type(result) = "Integer"
                        return result
                }
        if IsObject(view.Bar) && view.Bar.Page.MaxOffset > 1
        {
            ; Whole-pane wheel routing includes the filename/path rows, not
            ; just the narrow scrollbar lane.
            result := UpdateNotesMouseWheel(view.Frame.Hwnd, view.Bar.Page,
                view.Bar.Refresh, wParam, lParam, message, hwnd)
            if Type(result) = "Integer"
                return result
        }
    }
}

ExtensionReviewCopyPath(state, card, *)
{
    return ExtensionReviewRun(state, ExtensionReviewCopyPathCore, card)
}

ExtensionReviewCopyPathCore(state, card)
{
    if state.Closed || state.Syncing || state.Closing || state.WarningOnly || !IsObject(card)
        || card.Index < 1 || card.Index > state.Rows.Length
        return
    row := state.Rows[card.Index]
    if row.Path != ""
        A_Clipboard := row.Path
}

ExtensionReviewCardButton(panel, x, y, width, caption, action, cardSurface := false, compact := false)
{
    global ButtonFaces
    if cardSurface
    {
        hadBackground := panel.HasOwnProp("ThemedButtonBackground")
        previous := hadBackground ? panel.ThemedButtonBackground : 0
        panel.ThemedButtonBackground := 0xFF1C140B
        try button := AddStyledButton(panel, x, y, width, 40, caption, action)
        finally
        {
            if hadBackground
                panel.ThemedButtonBackground := previous
            else
                panel.DeleteProp("ThemedButtonBackground")
        }
    }
    else
        button := AddStyledButton(panel, x, y, width, 40, caption, action)
    ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
    height := compact ? Max(32, MeasureAccessibleWrappedText(button, caption, Max(1, width - 16)) + 12)
        : Max(40, MeasureAccessibleWrappedText(button, caption, Max(1, width - 24)) + 20)
    MoveStyledButton(button, x, y, width, height)
    return {Control: button, Height: height}
}

ExtensionReviewInstalledGroups(review)
{
    groups := [], identities := ExtensionEvidenceMap(), names := ExtensionEvidenceMap()
    for item in review.Files
        for peer in item.Peers
        {
            if !identities.Has(peer.Identity)
            {
                group := {Identity: peer.Identity, Name: peer.Name, Files: [], Label: peer.Name}
                identities[peer.Identity] := group
                groups.Push(group)
                names[peer.Name] := names.Has(peer.Name) ? names[peer.Name] + 1 : 1
            }
            identities[peer.Identity].Files.Push(item.Key)
        }
    seen := ExtensionEvidenceMap()
    for group in groups
        if names[group.Name] > 1
        {
            seen[group.Name] := seen.Has(group.Name) ? seen[group.Name] + 1 : 1
            group.Label := group.Name " (" seen[group.Name] " of " names[group.Name] ")"
        }
    return groups
}

ExtensionReviewInstalledLines(groups)
{
    lines := [], names := ExtensionEvidenceMap(), distinct := ExtensionEvidenceMap()
    for group in groups
        for path in group.Files
            if !distinct.Has(path)
            {
                distinct[path] := true
                SplitPath(path, &leaf)
                names[leaf] := names.Has(leaf) ? names[leaf] + 1 : 1
            }
    for group in groups
    {
        lines.Push(group.Label " (" group.Files.Length ")")
        for path in group.Files
        {
            SplitPath(path, &leaf)
            lines.Push("    " (names[leaf] > 1 ? path : leaf))
        }
    }
    return lines
}

ExtensionReviewAffectedMenu(state, *)
{
    if state.Closed || state.Closing || !state.Groups.Length || state.PopupOpen
        return
    state.PopupOpen := true
    state.ScrollEditor.Busy := true
    owner := state.Panel.Hwnd, popup := 0, editor := 0, locked := false
    result := {Closed: false}
    try
    {
        popup := CreateGoldNativePrompt(owner, "tes3np - Affected Extensions", 540, 400)
        SetAccessibleTextFont(popup, "s15 Bold cC5A45C", LauncherThemeFont())
        y := 20 + AddBoundedMacroChoiceCopy(popup, 24, 20, 492, 34,
            "Affected Extensions (" state.Groups.Length ")", true) + 12
        lines := []
        for group in state.Groups
            lines.Push(group.Label " - " group.Files.Length " matching files")
        SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
        rows := popup.Add("ListBox", "x24 y" y " w468 h220 -0x200000 -0x100000 +0x4000 -Border -E0x200 Background1C140B cEDE1C9", lines)
        editor := {Gui: popup, Closed: false, Busy: false, Child: 0, ScrollBars: [],
            Subclasses: [], DrawHandles: [], ParentDrawHandle: 0, ParentDrawCallback: 0, SubclassCallback: 0}
        nested := {ScrollEditor: editor}
        rowHeight := Max(24, DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int"))
        listHeight := Min(220, Max(56, rowHeight * Min(lines.Length, 8) + 4))
        rows.Move(, , , listHeight)
        bar := ExtensionReviewAddBar(nested, 0, rows, 496, y, listHeight)
        y += listHeight + 12
        close := ExtensionReviewCardButton(popup, 24, y, 492, "Close", ExtensionReviewDismissPopup.Bind(result))
        popup.NativePromptHeight := y + close.Height + 18
        popup.NativePromptBackground.Move(, , , popup.NativePromptHeight - 4)
        popup.OnEvent("Escape", ExtensionReviewDismissPopup.Bind(result))
        popup.OnEvent("Close", ExtensionReviewDismissPopup.Bind(result))
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(popup.NativePromptBackdrop, 540, popup.NativePromptHeight))
        ScaleOwnedMenuContent(popup, scale)
        ExtensionReviewAttachBars(nested)
        ExtensionReviewSyncBars(nested)
        if DllCall("IsWindowEnabled", "Ptr", owner)
        {
            DllCall("EnableWindow", "Ptr", owner, "Int", 0)
            locked := true
        }
        ; A test observer must not block the presentation thread before
        ; ShowGoldNativePrompt has released its acquired compositor stages.
        popup.ExtensionReviewPresented := false
        ShowGoldNativePrompt(popup, scale)
        popup.ExtensionReviewPresented := true
        hwnd := popup.Hwnd
        while !result.Closed && !state.Closed && DllCall("IsWindow", "Ptr", hwnd)
        {
            offset := 1 + DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Int")
            if offset != bar.Page.Offset && !bar.Drag.Active
                NativeListScrollSync(bar)
            ExtensionReviewPollBars(nested)
            Sleep(25)
        }
    }
    finally
    {
        if IsObject(popup)
            popup.ExtensionReviewPresented := false
        if IsObject(editor)
            try ExtensionReviewDetachBars({ScrollEditor: editor})
        ; Match the native list dialog teardown: the comparison must be
        ; eligible for activation when Windows destroys the nested group.
        if locked && DllCall("IsWindow", "Ptr", owner)
            DllCall("EnableWindow", "Ptr", owner, "Int", 1)
        if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        if IsObject(editor)
            ExtensionReviewReleaseBars({ScrollEditor: editor})
        if !state.Closed && LiveInterfaceWindowHwnd(state.Panel)
            PaintPreparedWindow(state.Panel)
        if IsObject(state.ScrollEditor)
            state.ScrollEditor.Busy := false
        state.PopupOpen := false
    }
}

ExtensionReviewDismissPopup(result, *)
{
    result.Closed := true
}



ExtensionReviewGroupAnalysisNotes(notes)
{
    ; Consolidate presentation only. Preserve the original bounded evidence,
    ; extension identity, filename, exact reason and operation/argument.
    groups := [], seen := Map()
    for note in notes
    {
        identity := note.HasOwnProp("Identity") ? note.Identity : note.Name
        source := note.HasOwnProp("Source") ? note.Source : ""
        operation := note.HasOwnProp("Operation") ? note.Operation : ""
        lineNo := note.HasOwnProp("LineNo") ? note.LineNo : 0
        key := ""
        for value in [note.Incoming ? "incoming" : "installed", identity, note.Name,
            note.Reason, source, operation, lineNo ? "known line" : "unknown line"]
            key .= ExtensionReviewSignatureValue(value)
        if !seen.Has(key)
        {
            group := {Incoming: note.Incoming, Name: note.Name, Identity: identity,
                Reason: note.Reason, Source: source, Operation: operation, Lines: [], SeenLines: Map()}
            groups.Push(group), seen[key] := group
        }
        group := seen[key]
        if lineNo && !group.SeenLines.Has(lineNo)
        {
            group.SeenLines[lineNo] := true
            group.Lines.Push(lineNo)
        }
    }
    return groups
}

ExtensionReviewAnalysisAccessHint(operation)
{
    ; Use only retained identifiers and the controlled FileOpen access mode.
    ; Old diagnostics and dynamic/unsupported modes remain unknown.
    if !RegExMatch(operation, "i)^([a-z_][a-z0-9_]*) \(path argument ([0-9]+)(?:, variable [a-z_][a-z0-9_]*)?(?:, mode (read|write))?\)$", &match)
        return ""
    name := StrLower(match[1])
    if name = "fileopen" && match[2] + 0 = 1
        return match[3] = "read" ? "Read Only" : match[3] = "write" ? "Write / Modify" : "Unknown"
    for item in ExtensionEvidenceOperation(name, [])
        if item[1] = match[2] + 0
        {
            if name = "filedelete" || name = "dirdelete"
                return "Delete"
            return item[2] = "read" ? "Read Only" : item[2] = "write" ? "Write / Modify" : "Unknown"
        }
    return ""
}

ExtensionReviewAnalysisNoteText(note)
{
    detail := note.Reason
    if note.Source != ""
    {
        detail .= Chr(13) Chr(10) "Source: " note.Source
        if note.Lines.Length
        {
            lines := ""
            for lineNo in note.Lines
                lines .= (lines = "" ? "" : ", ") lineNo
            detail .= (note.Lines.Length = 1 ? ", line " : ", lines ") lines
        }
    }
    if note.Operation != ""
    {
        detail .= Chr(13) Chr(10) "Operation: " note.Operation
        usage := ExtensionReviewAnalysisAccessHint(note.Operation)
        if usage != ""
            detail .= Chr(13) Chr(10) "File Usage: " usage
    }
    return detail
}

ExtensionReviewAnalysisText(review, incomingName)
{
    result := "No additional matching file conflict has been confirmed."
    if review.HasOwnProp("AnalysisNotes")
        for note in ExtensionReviewGroupAnalysisNotes(review.AnalysisNotes)
        {
            name := note.Incoming ? incomingName : note.Name
            entry := Chr(13) Chr(10) Chr(13) Chr(10) (name = "" ? "Review: " : name ": ") ExtensionReviewAnalysisNoteText(note)
            if StrLen(result) + StrLen(entry) > 12000
            {
                result .= Chr(13) Chr(10) Chr(13) Chr(10) "More findings were retained than can be displayed in this comparison."
                break
            }
            result .= entry
        }
    return result Chr(13) Chr(10) Chr(13) Chr(10) "Only retained source locations and operations are listed. Unverified behavior is not a confirmed conflict."
}

ExtensionReviewDisplayName(row)
{
    return row.Name = "Other file use unclear" ? "Incomplete File Analysis" : row.Name
}

ExtensionReviewConcernSummary(row)
{
    if row.Name = "Other file use unclear"
        return "Some file operations or locations could not be verified. No additional conflict is confirmed."
    if row.Name = "Possible shared files"
        return "A shared location may be used; an exact matching file was not confirmed."
    if row.Name = "Possible shared hotkey"
        return "A keyboard shortcut may be shared with an installed extension."
    return "File use outside the extension was identified."
}

ExtensionReviewToggleDetails(state, card, *)
{
    return ExtensionReviewRun(state, ExtensionReviewToggleDetailsCore, card)
}

ExtensionReviewToggleDetailsCore(state, card)
{
    if state.Closed || state.Closing || state.PopupOpen || !IsObject(card)
        return
    if state.WarningOnly
    {
        if !ExtensionReviewWarningHasDetails(state.Rows[card.Index])
            return
        state.DetailExpanded := !state.DetailExpanded
        ExtensionReviewBindWarningDetails(state, card)
        return
    }
    ExtensionReviewSetDetails(state, card, !state.DetailExpanded)
}

ExtensionReviewRememberRect(control, kind, entries)
{
    control.GetPos(&x, &y, &w, &h)
    entries.Push({Control: control, Kind: kind, X: x, Y: y, W: w, H: h})
}

ExtensionReviewPrepareDetails(state)
{
    if !IsObject(state.DetailCard)
        return
    card := state.DetailCard, view := state.Views[state.Views.Length]
    card.Body.GetPos(, , , &expandedHeight)
    card.Summary.GetPos(, , , &collapsedHeight)
    state.DetailPixels := Max(0, expandedHeight - collapsedHeight)
    entries := []
    for control in [card.Frame, card.Surface, view.Frame, view.Surface, view.Bar.Lane,
        state.Panel.NativePromptBackground]
        ExtensionReviewRememberRect(control, "height", entries)
    if card.HasPathRow
        ExtensionReviewRememberRect(card.Copy, "button", entries)
    for control in state.FooterControls
        ExtensionReviewRememberRect(control, "footer", entries)
    state.DetailRects := entries
}

ExtensionReviewSetDetails(state, card, expanded)
{
    global ButtonFaces
    if state.DetailExpanded = expanded || !IsObject(state.Panel)
        return
    panel := state.Panel, delta := expanded ? state.DetailPixels : 0
    rect := Buffer(16, 0)
    if !DllCall("user32\GetWindowRect", "Ptr", panel.Hwnd, "Ptr", rect)
        throw OSError()
    x := NumGet(rect, 0, "Int"), y := NumGet(rect, 4, "Int")
    width := NumGet(rect, 8, "Int") - x, oldHeight := NumGet(rect, 12, "Int") - y
    height := state.CollapsedPixels + delta
    monitor := MonitorFromPoint(x + width // 2, y + oldHeight // 2)
    MonitorGetWorkArea(monitor, &workLeft, &workTop, &workRight, &workBottom)
    nextY := Max(workTop, Min(workBottom - height, y + Round((oldHeight - height) / 2)))
    ; Synchronous prepared-frame reflow only; no restore/activation interception.
    stage := DllCall("IsWindowVisible", "Ptr", panel.Hwnd) && AcquireNativePresentation(panel)
    try
    {
        card.Body.Visible := false
        card.Summary.Visible := false
        for entry in state.DetailRects
        {
            control := entry.Control
            nextH := entry.H + (entry.Kind = "height" ? delta : 0)
            rowY := entry.Y + (entry.Kind = "height" ? 0 : delta)
            if ButtonFaces.Has(control.Hwnd) && !ButtonFaces[control.Hwnd].HasOwnProp("IsLabel")
                MoveStyledButton(control, entry.X, rowY, entry.W, nextH)
            else
                control.Move(entry.X, rowY, entry.W, nextH)
        }
        panel.NativePromptHeight := state.CollapsedHeight + (expanded ? state.DetailReserve : 0)
        card.Summary.Visible := !expanded
        card.Body.Visible := expanded
        card.Details.Text := expanded ? "Hide Details" : "View Details"
        state.DetailExpanded := expanded
        NativeListScrollSync(card.DetailBar)
        NativeListScrollSync(state.Views[state.Views.Length].Bar)
        if !DllCall("user32\SetWindowPos", "Ptr", panel.Hwnd, "Ptr", 0, "Int", x, "Int", nextY,
            "Int", width, "Int", height, "UInt", 0x14, "Int")
            throw OSError()
        PaintPreparedWindow(panel)
    }
    finally ReleaseNativePresentation(panel, stage)
}



ExtensionReviewSyncViewport(view, page)
{
    page.Total := view.Length
    page.VisibleRows := view.Cards.Length
    page.MaxOffset := Max(1, page.Total - page.VisibleRows + 1)
    page.Offset := view.First
}

ExtensionReviewApplyViewport(state, view, offset)
{
    ExtensionReviewScroll(state, view, offset - view.First)
}

ExtensionReviewSyncDetail(card, page)
{
    if !card.Body.Visible
    {
        page.Total := 0, page.VisibleRows := 1, page.Offset := 1, page.MaxOffset := 1
        return
    }
    hwnd := card.Body.Hwnd
    rect := Buffer(16, 0)
    DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00B2, "Ptr", 0, "Ptr", rect)
    lineHeight := Max(1, MeasureAccessibleSingleLineText(card.Body, "File location").Height)
    page.Total := Max(1, DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00BA, "Ptr", 0, "Ptr", 0, "Int"))
    page.VisibleRows := Max(1, Floor((NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")) / lineHeight))
    page.MaxOffset := Max(1, page.Total - page.VisibleRows + 1)
    page.Offset := Max(1, Min(page.MaxOffset, 1 + DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00CE, "Ptr", 0, "Ptr", 0, "Int")))
}

ExtensionReviewApplyDetail(card, offset)
{
    if !card.Body.Visible
        return
    hwnd := card.Body.Hwnd
    current := 1 + DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00CE, "Ptr", 0, "Ptr", 0, "Int")
    DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x00B6, "Ptr", 0, "Ptr", offset - current)
}

ExtensionReviewAddBar(state, view, rows, x, y, height)
{
    bar := NativeListScrollCreate(state.ScrollEditor, rows, x, y, height)
    state.ScrollEditor.ScrollBars.Push(bar)
    bar.PollDrag := true
    if IsObject(view)
    {
        view.Bar := bar
        bar.SyncViewport := ExtensionReviewSyncViewport.Bind(view)
        bar.ApplyViewport := ExtensionReviewApplyViewport.Bind(state, view)
        bar.ArrowStep := 1
    }
    return bar
}

ExtensionReviewAttachBars(state)
{
    editor := state.ScrollEditor
    editor.ScrollTexture := NativeListScrollLoadTexture()
    editor.SubclassCallback := CallbackCreate(NativeListV2SubclassProc, , 6)
    registry := NativeListV2SubclassRegistry()
    for bar in editor.ScrollBars
        for part in ["Up", "Track", "Down"]
        {
            handle := bar.%part%.Hwnd
            if !DllCall("comctl32\SetWindowSubclass", "Ptr", handle, "Ptr", editor.SubclassCallback,
                "UPtr", 0x4C32, "UPtr", 0, "Int")
                throw OSError()
            editor.Subclasses.Push(handle)
            registry[handle] := {Editor: editor, Role: "gold-" part, ScrollBar: bar}
        }
}

ExtensionReviewDetachBars(state)
{
    if !IsObject(state.ScrollEditor) || state.ScrollEditor.Closed
        return
    state.ScrollEditor.Closed := true
    ExtensionReviewClearCheckNames(state)
    NativeListV2DetachControls(state.ScrollEditor)
}

ExtensionReviewReleaseBars(state)
{
    if IsObject(state.ScrollEditor)
        NativeListV2ReleaseCallback(state.ScrollEditor)
}

ExtensionReviewSyncBars(state)
{
    for bar in state.ScrollEditor.ScrollBars
        NativeListScrollSync(bar)
}

ExtensionReviewPollBars(state)
{
    for bar in state.ScrollEditor.ScrollBars
        if bar.Drag.Active
            UpdateNotesDragMove(bar.Drag, bar.Page, bar.Refresh)
    if state.HasOwnProp("Cards")
        for card in state.Cards
            if card.HasOwnProp("DetailBar") && card.Body.Visible && !card.DetailBar.Drag.Active
            {
                offset := 1 + DllCall("SendMessageW", "Ptr", card.Body.Hwnd, "UInt", 0x00CE, "Ptr", 0, "Ptr", 0, "Int")
                if offset != card.DetailBar.Page.Offset
                    NativeListScrollSync(card.DetailBar)
            }
}

ExtensionReviewFrame(panel, x, y, width, height, color, rim := 1)
{
    frame := panel.Add("Text", "x" x " y" y " w" width " h" height " Background" color)
    frame.ExtensionReviewDecoration := true
    surface := panel.Add("Text", "x" (x + rim) " y" (y + rim) " w" (width - 2 * rim) " h" (height - 2 * rim) " Background1C140B")
    surface.ExtensionReviewDecoration := true
    return {Frame: frame, Surface: surface}
}

; Small folded-page artwork built from native static rectangles. It uses
; the existing prompt surface and scales with the other owned controls.
; No font glyph, external file association or resource handle is required.
ExtensionReviewAddFileIcon(panel, x, y)
{
    parts := []
    for piece in [[0, 0, 14, 16, "C5A45C"], [2, 2, 10, 12, "1C140B"],
        [10, 0, 4, 2, "1C140B"], [12, 2, 2, 2, "1C140B"],
        [9, 2, 1, 4, "C5A45C"], [9, 5, 5, 1, "C5A45C"],
        [4, 8, 6, 1, "EDE1C9"], [4, 11, 5, 1, "EDE1C9"]]
    {
        part := panel.Add("Text", "x" (x + piece[1]) " y" (y + piece[2])
            " w" piece[3] " h" piece[4] " Background" piece[5] " -Tabstop")
        part.ExtensionReviewDecoration := true
        parts.Push(part)
    }
    return parts
}

ExtensionReviewSetFileIconVisible(parts, shown)
{
    for part in parts
        part.Visible := shown
}

ExtensionReviewWarningPeerLabel(review, identity, name)
{
    ; The display name alone is not a stable installed-extension identity.
    if !review.HasOwnProp("Peers")
        return name
    total := 0, position := 0
    for peer in review.Peers
        if peer.Name = name
        {
            total += 1
            if peer.Folder = identity
                position := total
        }
    return name (total > 1 && position ? " (" position " of " total ")" : "")
}

ExtensionReviewWarningAdd(rows, groups, kind, identity, owner, title, key, detail, pathKind := "", path := "")
{
    groupKey := kind Chr(10) identity
    if !groups.Has(groupKey)
    {
        row := {Name: title, Kind: kind, Owner: owner, OwnerIdentity: identity, Group: "", Path: "", Peer: "",
            Entries: [], Seen: ExtensionEvidenceMap(), Detail: "", Summary: ""}
        groups[groupKey] := row
        rows.Push(row)
    }
    row := groups[groupKey]
    if row.Seen.Has(key)
    {
        ; Prefer a known file/directory type over an unresolved reference.
        entry := row.Entries[row.Seen[key]]
        if path != "" && entry.PathKind = "" && pathKind != ""
            entry.PathKind := pathKind, entry.Text := detail
        return
    }
    row.Entries.Push({Text: detail, PathKind: pathKind, Path: path})
    row.Seen[key] := row.Entries.Length
}

ExtensionReviewExternalDetails(entries)
{
    newline := Chr(13) Chr(10)
    result := "These locations are referenced outside this extension's installation directory. They may be intentional; no matching file conflict was confirmed for these references."
    for category in [["directory", "Folders"], ["file", "Files"], ["", "Other locations (type unverified)"]]
    {
        count := 0, section := ""
        for entry in entries
        {
            if entry.PathKind != category[1]
                continue
            count += 1
            SplitPath(entry.Path, &leaf)
            if leaf = ""
                section .= newline count ". " entry.Path
            else
                section .= newline count ". " leaf newline "    " entry.Path
            section .= newline
        }
        if count
            result .= newline newline category[2] " (" count ")" newline RTrim(section, Chr(13) Chr(10))
    }
    return result
}

ExtensionReviewWarningRows(review, incomingName)
{
    rows := [], groups := ExtensionEvidenceMap()
    incoming := incomingName
    for item in review.External
    {
        kind := item.HasOwnProp("Kind") ? item.Kind : ""
        kind := kind = "file" || kind = "directory" ? kind : ""
        label := kind = "file" ? "File: " : kind = "directory" ? "Directory: " : "Location: "
        ExtensionReviewWarningAdd(rows, groups, "external", "incoming", incoming, "External File References",
            item.Key, label item.Key, kind, item.Key)
    }
    for item in review.Potential
    {
        owner := ExtensionReviewWarningPeerLabel(review, item.Identity, item.Peer)
        ; Keep distinct path pairs and operations; don't repeat identical findings.
        key := item.Incoming.Key Chr(10) item.Installed.Key Chr(10) item.Incoming.Operation Chr(10) item.Installed.Operation
        detail := "Incoming: " item.Incoming.Key " (" item.Incoming.Operation ")" Chr(13) Chr(10)
            . "Installed: " item.Installed.Key " (" item.Installed.Operation ")"
        ExtensionReviewWarningAdd(rows, groups, "shared", "peer:" item.Identity, owner, "Possible Shared Files", key, detail)
    }
    for item in review.Hotkeys
    {
        owner := ExtensionReviewWarningPeerLabel(review, item.Identity, item.Peer)
        ExtensionReviewWarningAdd(rows, groups, "hotkey", "peer:" item.Identity, owner, "Possible Shared Hotkeys",
            item.Key, "Shortcut: " item.Key)
    }
    if review.HasOwnProp("AnalysisNotes")
        for note in ExtensionReviewGroupAnalysisNotes(review.AnalysisNotes)
        {
            identity := note.HasOwnProp("Identity") ? note.Identity : note.Name
            owner := note.Incoming ? incoming : note.Name != ""
                ? ExtensionReviewWarningPeerLabel(review, identity, note.Name) : "Installed extension review"
            key := note.Incoming ? "incoming" : note.Name != "" ? "peer:" identity : "review"
            detail := ExtensionReviewAnalysisNoteText(note)
            ExtensionReviewWarningAdd(rows, groups, "analysis", key, owner, "Incomplete File Analysis", detail, detail)
        }
    if review.Unknown && !(review.HasOwnProp("AnalysisNotes") && review.AnalysisNotes.Length)
        ExtensionReviewWarningAdd(rows, groups, "analysis", "review", "Extension review", "Incomplete File Analysis",
            "unattributed", "The scan could not verify every file or operation. The exact extension or source operation was not retained.")
    for row in rows
    {
        files := 0, directories := 0, locations := 0
        for entry in row.Entries
        {
            if row.Kind = "external"
            {
                if entry.PathKind = "file"
                    files += 1
                else if entry.PathKind = "directory"
                    directories += 1
                else
                    locations += 1
            }
            row.Detail .= (row.Detail = "" ? "" : Chr(13) Chr(10) Chr(13) Chr(10)) entry.Text
        }
        count := row.Entries.Length
        if row.Kind = "external"
        {
            counts := ""
            for item in [[files, "file", "files"], [directories, "directory", "directories"], [locations, "location", "locations"]]
                if item[1]
                    counts .= (counts = "" ? "" : ", ") item[1] " " (item[1] = 1 ? item[2] : item[3])
            row.Summary := "References " counts " outside its own installation directory."
            row.Detail := ExtensionReviewExternalDetails(row.Entries)
        }
        else if row.Kind = "shared"
            row.Summary := count (count = 1 ? " possible overlapping location pair" : " possible overlapping location pairs")
                . " with the incoming extension. No matching file was confirmed."
        else if row.Kind = "hotkey"
            row.Summary := count (count = 1 ? " keyboard shortcut may also be used" : " keyboard shortcuts may also be used") " by the incoming extension."
        else
        {
            row.Diagnostic := row.Detail
            row.Summary := count = 1 && !InStr(row.Detail, Chr(10)) ? row.Detail
                : "Source analysis was incomplete. " count (count = 1 ? " diagnostic group." : " diagnostic groups.")
        }
    }
    return rows
}

ExtensionReviewWarningInstalledNames(rows)
{
    seen := ExtensionEvidenceMap(), names := ""
    for row in rows
    {
        if InStr(row.OwnerIdentity, "peer:") != 1 || seen.Has(row.OwnerIdentity)
            continue
        seen[row.OwnerIdentity] := true
        name := row.Owner
        names .= (names = "" ? "" : ", ") name
    }
    return names
}

ExtensionReviewWarningTitle(row)
{
    return row.Owner " - " row.Name
}

ExtensionReviewWarningText(row, expanded)
{
    return expanded ? (row.HasOwnProp("Diagnostic") ? row.Diagnostic : row.Detail) : row.Summary
}

ExtensionReviewWarningHasDetails(row)
{
    return !(ExtensionReviewWarningText(row, false) == ExtensionReviewWarningText(row, true))
}

ExtensionReviewResetEditPosition(control)
{
    DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x00B1, "Ptr", 0, "Ptr", 0)
    DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x00B7, "Ptr", 0, "Ptr", 0)
}

ExtensionReviewBindWarningDetails(state, card)
{
    row := state.Rows[card.Index]
    hasDetails := ExtensionReviewWarningHasDetails(row)
    if !hasDetails
        state.DetailExpanded := false
    card.Details.Enabled := hasDetails
    card.Body.Value := ExtensionReviewWarningText(row, state.DetailExpanded)
    ExtensionReviewResetEditPosition(card.Body)
    card.Details.Text := state.DetailExpanded ? "Hide Details" : "View Details"
    NativeListScrollSync(card.DetailBar)
}

ExtensionReviewBindWarningView(state, view)
{
    card := view.Cards[1], card.Index := view.First
    row := state.Rows[card.Index]
    card.Title.Text := ExtensionReviewWarningTitle(row)
    view.Position.Text := view.First " of " view.Length
    view.Previous.Enabled := view.First > 1
    view.Next.Enabled := view.First < view.Length
    ExtensionReviewBindWarningDetails(state, card)
}

ExtensionReviewBuildWarningView(state, y, width)
{
    panel := state.Panel, x := 28, left := x + 16, inner := width - 32
    view := {RowOffset: 0, Length: state.Rows.Length, First: 1, Cards: [], Files: false, Bar: 0}
    frame := ExtensionReviewFrame(panel, x, y, width, 100, "C5A45C")
    view.Frame := frame.Frame, view.Surface := frame.Surface
    top := y + 12
    card := {Index: 1, Frame: frame.Frame, Surface: frame.Surface}
    ; Navigation and actions have their own fixed lanes. Only the read-only
    ; information field uses the diagnostic scrollbar.
    navW := 260, actionW := 230
    previous := ExtensionReviewCardButton(panel, left, top, navW, "Previous Warning",
        ExtensionReviewScroll.Bind(state, view, -1), true)
    next := ExtensionReviewCardButton(panel, left + inner - navW, top, navW, "Next Warning",
        ExtensionReviewScroll.Bind(state, view, 1), true)
    view.Previous := previous.Control, view.Next := next.Control
    SetAccessibleTextFont(panel, "s11 Bold cE5C477", LauncherThemeFont())
    view.Position := AddGoldPromptText(panel, "x" (left + navW + 12) " y" top " w" (inner - 2 * navW - 24)
        " h36 Background1C140B +Wrap", "", true)
    navH := Max(previous.Height, next.Height,
        MeasureAccessibleWrappedText(view.Position, "999 of 999", inner - 2 * navW - 32) + 14)
    MoveStyledButton(view.Previous, left, top, navW, navH)
    MoveStyledButton(view.Next, left + inner - navW, top, navW, navH)
    view.Position.Move(, top + 4, , navH - 8)
    top += navH + 14
    SetAccessibleTextFont(panel, "s12 Bold cE5C477", LauncherThemeFont())
    card.Title := AddGoldPromptText(panel, "x" left " y" top " w" (inner - actionW - 16)
        " h40 Background1C140B +Wrap", "")
    details := ExtensionReviewCardButton(panel, left + inner - actionW, top, actionW, "View Details",
        ExtensionReviewToggleDetails.Bind(state, card), true)
    card.Details := details.Control
    titleH := Max(details.Height, MeasureAccessibleWrappedText(card.Details, "Hide Details", actionW - 24) + 20)
    for row in state.Rows
        titleH := Max(titleH, MeasureAccessibleWrappedText(card.Title, ExtensionReviewWarningTitle(row), inner - actionW - 24) + 10)
    card.Title.Move(, , , titleH)
    MoveStyledButton(card.Details, left + inner - actionW, top, actionW, titleH)
    top += titleH + 10
    SetAccessibleTextFont(panel, "s12 Norm cEDE1C9", LauncherThemeFont())
    bodyW := inner - 26
    card.Body := panel.Add("Edit", "x" left " y" top " w" bodyW
        " h180 ReadOnly Multi +0x40 -VScroll -Border -E0x200 Background1C140B cEDE1C9", "")
    bodyH := 180
    for row in state.Rows
        for expanded in [false, true]
            bodyH := Max(bodyH, Min(250, MeasureAccessibleWrappedText(card.Body,
                ExtensionReviewWarningText(row, expanded), bodyW - 24) + 24))
    card.Body.Move(, , , bodyH)
    card.DetailBar := ExtensionReviewAddBar(state, 0, card.Body, left + inner - 20, top, bodyH)
    card.DetailBar.SyncViewport := ExtensionReviewSyncDetail.Bind(card)
    card.DetailBar.ApplyViewport := ExtensionReviewApplyDetail.Bind(card)
    bottom := top + bodyH + 12
    frame.Frame.Move(, , , bottom - y)
    frame.Surface.Move(, , , bottom - y - 2)
    state.Cards.Push(card), view.Cards.Push(card), state.Views.Push(view)
    ExtensionReviewBindWarningView(state, view)
    return bottom
}

ExtensionReviewBuildView(state, y, width, base, length, slots, files := true)
{
    panel := state.Panel
    x := 28, inner := width - 56
    view := {RowOffset: base, Length: length, First: 1, Cards: [], Position: 0,
        Previous: 0, Next: 0, Bar: 0, Files: files}
    firstY := y
    frame := ExtensionReviewFrame(panel, x, y, width, 100, "C5A45C")
    view.Frame := frame.Frame, view.Surface := frame.Surface
    y += 10
    if files
    {
        SetAccessibleTextFont(panel, "s12 Bold cEF9185", LauncherThemeFont())
        caption := state.Verb = "Install" ? "Incoming Extension Upload" : "Extension Under Review"
        y += AddBoundedMacroChoiceCopy(panel, x + 12, y, width - 24, 26, caption) + 3
        divider := panel.Add("Text", "x" (x + 12) " y" y " w" (width - 24) " h2 BackgroundAD6C61")
        divider.ExtensionReviewDecoration := true
        y += 5
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        if state.AllowRewrite
            y += AddBoundedMacroChoiceCopy(panel, x + 12, y, width - 24, 20,
                "Deselect any conflicts you wish to leave unchanged before submitting.") + 2
        state.All := panel.Add("CheckBox", "x" (x + 12) " y" y " w" (width - 24) " h30 cEDE1C9 Background1C140B", "Select All")
        checkHeight := Max(26, MeasureAccessibleWrappedText(state.All, "Select All", width - 60) + 6)
        state.All.Move(, , , checkHeight)
        y += checkHeight + 4
    }
    rowsTop := y
    if files
        view.ListFrame := ExtensionReviewFrame(panel, x + 6, rowsTop - 2, width - 32, 100, "C5A45C", 2)
    showConcernCopy := false
    if !files
        Loop length
            if state.Rows[base + A_Index].Path != ""
                showConcernCopy := true
    Loop Min(length, slots)
    {
        card := {Index: 0, Frame: 0}
        ; Shared list outline and thin row separators, not individual bordered cards.
        rowFrame := ExtensionReviewFrame(panel, x + 8, y, width - 36, 100, "1C140B")
        card.Frame := rowFrame.Frame, card.Surface := rowFrame.Surface
        left := x + 16, top := y + (files ? 3 : 8)
        copyWidth := files ? 96 : 186
        headingWidth := inner - copyWidth - 12
        SetAccessibleTextFont(panel, files ? "s11 Norm cEDE1C9" : "s11 Bold cE5C477", LauncherThemeFont())
        card.Check := panel.Add("CheckBox", "x" left " y" top " w" headingWidth " h30 cEDE1C9 Background1C140B", "")
        card.Title := AddGoldPromptText(panel, "x" left " y" top " w" headingWidth " h30 Background1C140B +0x4000 +0x80", "")
        card.SeparateCheck := false
        if files
        {
            ; If system accessibility annotation is unavailable, retain the
            ; original labelled native checkbox rather than an unnamed one.
            try
            {
                ExtensionReviewAnnotateCheck(card, state.Rows[base + A_Index].Name)
                card.SeparateCheck := true
            }
            catch
                card.SeparateCheck := false
            if card.SeparateCheck
            {
                SetAccessibleTextFont(card.Title, "s12 Bold cEDE1C9", LauncherThemeFont())
                card.Title.OnEvent("Click", ExtensionReviewFileTitleClick.Bind(state, card))
            }
        }
        headingHeight := files ? Max(22, MeasureAccessibleSingleLineText(card.SeparateCheck ? card.Title : card.Check, "File name").Height + 3)
            : Max(30, MeasureAccessibleSingleLineText(card.Check, "File name").Height + 10)
        if files
        {
            copy := ExtensionReviewCardButton(panel, left + inner - copyWidth, top, copyWidth, "Copy Path",
                ExtensionReviewCopyPath.Bind(state, card), true, true)
            card.Copy := copy.Control
            ; A compact secondary action leaves the path lane more reading room.
            ; Measure the shared accessible font before reserving the column.
            SetAccessibleTextFont(card.Copy, "s9 Bold", LauncherThemeFont())
            captionExtent := MeasureAccessibleSingleLineText(card.Copy, "Copy Path")
            largerText := AccessibilityFontMultiplier() > 1
            copyWidth := Min(inner - 144, Max(copyWidth,
                captionExtent.Width + (largerText ? 32 : 18)))
            copy.Height := Max(38, MeasureAccessibleWrappedText(card.Copy, "Copy Path", copyWidth - 16) + 14)
            ; Reduced native fonts are rounded independently of the control.
            ; Reserve a measured second line when scaling or larger text can
            ; make the caption wrap, without shrinking the requested font.
            if largerText || GetOwnedMenuScale() < 1
                copy.Height := Max(copy.Height, 2 * captionExtent.Height + 16)
            headingWidth := inner - copyWidth - 12
        }
        else
        {
            details := ExtensionReviewCardButton(panel, left + inner - copyWidth, top, copyWidth,
                "View Details", ExtensionReviewToggleDetails.Bind(state, card), true, true)
            card.Details := details.Control
            headingHeight := Max(headingHeight, details.Height)
        }
        textInset := files ? (card.SeparateCheck ? 38 : 25) : 0
        card.Check.Move(, , headingWidth, headingHeight)
        card.Title.Move(left + (card.SeparateCheck ? textInset : 0), top,
            headingWidth - (card.SeparateCheck ? textInset : 0), headingHeight)
        top += headingHeight + (files ? 1 : 3)
        SetAccessibleTextFont(panel, files ? "s9 Norm cEDE1C9" : "s10 Norm cEDE1C9", LauncherThemeFont())
        bodyX := left + textInset
        bodyWidth := files ? headingWidth - textInset : inner - 24
        card.Body := panel.Add("Edit", "x" bodyX " y" top " w" bodyWidth " h70 ReadOnly Multi +0x40 -VScroll -Border -E0x200 Background1C140B cEDE1C9", "")
        if files
        {
            ; The common case uses exactly two measured lines. Extra linked
            ; or read-only explanation gets its own measured space.
            lineHeight := MeasureAccessibleSingleLineText(card.Body, "File location:").Height
            labelHeight := MeasureAccessibleWrappedText(card.Body, "File location:", bodyWidth - 16)
            bodyHeight := Max(36, labelHeight + lineHeight + 10)
            Loop length
            {
                note := ExtensionReviewFileNote(state.Rows[base + A_Index])
                if note != ""
                    bodyHeight := Max(bodyHeight, labelHeight + lineHeight
                        + MeasureAccessibleWrappedText(card.Body, note, bodyWidth - 16) + 18)
            }
            card.Body.Move(, , , bodyHeight)
            bottom := Max(top + bodyHeight + 3, y + copy.Height + 10)
            MoveStyledButton(card.Copy, left + inner - copyWidth,
                y + Floor((bottom - y - copy.Height) / 2), copyWidth, copy.Height)
            if card.SeparateCheck
            {
                card.Check.Move(left, y + Floor((bottom - y - headingHeight) / 2), textInset - 8, headingHeight)
                ; Reuse the existing gutter above the centered checkbox.
                card.FileIcon := ExtensionReviewAddFileIcon(panel, left + 2, y + 3)
            }
        }
        else
        {
            ; Collapsed summary and expanded detail use different measured
            ; heights; reserve the largest bounded expansion for this list.
            card.Summary := AddGoldPromptText(panel, "x" left " y" top " w" inner " h50 Background1C140B +Wrap", "")
            summaryHeight := 36, detailHeight := 132
            Loop length
            {
                concern := state.Rows[base + A_Index]
                summaryHeight := Max(summaryHeight,
                    MeasureAccessibleWrappedText(card.Summary, ExtensionReviewConcernSummary(concern), inner - 16) + 14)
                detailHeight := Max(detailHeight, Min(230,
                    MeasureAccessibleWrappedText(card.Body, ExtensionReviewCardText(concern), bodyWidth - 16) + 20))
            }
            detailHeight := Max(detailHeight, summaryHeight + 48)
            card.Summary.Move(, , , summaryHeight)
            card.Body.Move(, , , detailHeight)
            card.DetailBar := ExtensionReviewAddBar(state, 0, card.Body, left + inner - 20, top, detailHeight)
            card.DetailBar.SyncViewport := ExtensionReviewSyncDetail.Bind(card)
            card.DetailBar.ApplyViewport := ExtensionReviewApplyDetail.Bind(card)
            card.HasPathRow := showConcernCopy
            state.DetailCard := card, state.DetailReserve := detailHeight - summaryHeight
            top += summaryHeight + 4
            copy := ExtensionReviewCardButton(panel, left + inner - copyWidth, showConcernCopy ? top : y + 8,
                copyWidth, "Copy Path", ExtensionReviewCopyPath.Bind(state, card), true)
            card.Copy := copy.Control
            bottom := top + (showConcernCopy ? copy.Height : 0) + 8
        }
        card.Status := AddGoldPromptText(panel, "x" left " y" top " w" inner " h20 Hidden Background1C140B", "")
        card.Frame.Move(, , , bottom - y), card.Surface.Move(, , , bottom - y - 2)
        state.Cards.Push(card), view.Cards.Push(card)
        if files && A_Index < Min(length, slots)
        {
            card.Separator := panel.Add("Text", "x" left " y" bottom " w" inner " h1 Background79633C")
            card.Separator.ExtensionReviewDecoration := true
        }
        y := bottom + (files ? 2 : 4)
    }
    ; Grow only for actual visible rows; the existing four-row cap bounds overflow.
    view.RowsTop := rowsTop, view.RowsHeight := y - rowsTop - (files ? 2 : 4)
    if files
    {
        view.ListFrame.Frame.Move(, , , view.RowsHeight + 4)
        view.ListFrame.Surface.Move(, , , view.RowsHeight)
    }
    ExtensionReviewAddBar(state, view, view.Cards[1].Frame, x + width - 25, rowsTop, view.RowsHeight)
    if files
    {
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        state.Count := AddGoldPromptText(panel, "x" (x + 8) " y" (y + 2) " w" (width - 16) " h30 Background1C140B +Wrap", "", true)
        countHeight := Max(26, MeasureAccessibleWrappedText(state.Count, "256 of 256 selected", width - 24) + 6)
        state.Count.Move(, , , countHeight)
        y += countHeight + 4
    }
    y += 6
    frame.Frame.Move(, , , y - firstY), frame.Surface.Move(, , , y - firstY - 2)
    state.Views.Push(view)
    ExtensionReviewBindView(state, view)
    return y
}

ExtensionReviewInstalledItems(groups)
{
    items := [], lines := ExtensionReviewInstalledLines(groups), index := 0
    for group in groups
    {
        items.Push({Text: lines[++index], Heading: true})
        for path in group.Files
            items.Push({Text: lines[++index], Heading: false})
    }
    return items
}

ExtensionReviewBindInstalled(view)
{
    for slot, card in view.Cards
    {
        item := view.Items[view.First + slot - 1]
        card.Heading.Value := item.Text
        ; The file icon replaces the four-space display indent, not the name.
        card.File.Value := item.Heading ? item.Text : SubStr(item.Text, 5)
        ExtensionReviewSetFileIconVisible(card.FileIcon, !item.Heading)
        for control in [card.Heading, card.File]
        {
            DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x00B1, "Ptr", 0, "Ptr", 0)
            DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x00B7, "Ptr", 0, "Ptr", 0)
        }
        card.Heading.Visible := item.Heading
        card.File.Visible := !item.Heading
        card.Divider.Visible := item.Heading
    }
}

ExtensionReviewApplyInstalled(state, view, offset)
{
    ExtensionReviewRun(state, ExtensionReviewApplyInstalledCore, view, offset)
}

ExtensionReviewApplyInstalledCore(state, view, offset)
{
    if state.Closing || state.Syncing || state.CallbackDepth > 1 || state.PendingClose != ""
        return
    first := Max(1, Min(view.Length - view.Cards.Length + 1, offset))
    if first = view.First
        return
    view.First := first
    ExtensionReviewBindInstalled(view)
}

ExtensionReviewBuildInstalled(state, x, y, width, bottom)
{
    panel := state.Panel
    frame := ExtensionReviewFrame(panel, x, y, width, bottom - y, "C5A45C")
    state.InstalledFrame := frame.Frame
    SetAccessibleTextFont(panel, "s12 Bold cE5C477", LauncherThemeFont())
    y += 10
    y += AddBoundedMacroChoiceCopy(panel, x + 12, y, width - 24, 26, "Affected Installed Extensions") + 3
    divider := panel.Add("Text", "x" (x + 12) " y" y " w" (width - 24) " h2 BackgroundC5A45C")
    divider.ExtensionReviewDecoration := true
    y += 5
    state.InstalledLines := ExtensionReviewInstalledLines(state.Groups)
    items := ExtensionReviewInstalledItems(state.Groups)
    rowsTop := y
    view := {Items: items, Length: items.Length, First: 1, Cards: [], Bar: 0}
    state.InstalledView := view
    ; Native read-only single-line edits preserve long names and paths.
    rowX := x + 12, rowWidth := width - 44
    available := Max(32, bottom - y - 12)
    pitch := 0
    Loop items.Length
    {
        if pitch && y + pitch > bottom - 10
            break
        SetAccessibleTextFont(panel, "s11 Bold cE5C477", LauncherThemeFont())
        heading := panel.Add("Edit", "x" rowX " y" y " w" rowWidth " h26 ReadOnly -Border -E0x200 Background1C140B cE5C477", "")
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        file := panel.Add("Edit", "x" (rowX + 24) " y" y " w" (rowWidth - 24) " h26 ReadOnly -Border -E0x200 Background1C140B cEDE1C9", "")
        if !pitch
            pitch := Max(26, MeasureAccessibleSingleLineText(heading, "Extension").Height + 8,
                MeasureAccessibleSingleLineText(file, "File name").Height + 8)
        heading.Move(, , , pitch - 2), file.Move(, , , pitch - 2)
        line := panel.Add("Text", "x" rowX " y" (y + pitch - 1) " w" rowWidth " h1 Background79633C")
        line.ExtensionReviewDecoration := true
        iconParts := ExtensionReviewAddFileIcon(panel, rowX + 3, y + Floor((pitch - 2 - 16) / 2))
        view.Cards.Push({Heading: heading, File: file, Divider: line, FileIcon: iconParts})
        y += pitch
    }
    ExtensionReviewBindInstalled(view)
    state.InstalledBar := ExtensionReviewAddBar(state, 0, frame.Frame, x + width - 25, rowsTop, available)
    view.Bar := state.InstalledBar
    view.Bar.SyncViewport := ExtensionReviewSyncViewport.Bind(view)
    view.Bar.ApplyViewport := ExtensionReviewApplyInstalled.Bind(state, view)
    view.Bar.ArrowStep := 1
}


ExtensionReviewClose(state, action, *)
{
    previousCritical := A_IsCritical
    Critical("On")
    try
    {
        if state.Closed || state.Closing || state.PopupOpen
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
            ExtensionReviewDetachBars(state)
            CloseGoldNativePrompt(state.Panel)
            ExtensionReviewReleaseBars(state)
        }
        finally state.Closing := false
    }
    finally Critical(previousCritical)
}


ExtensionReviewAddAction(panel, y, width, caption, description, action, alternatives := unset)
{
    global ButtonFaces
    x := 38, width -= 20
    button := AddStyledButton(panel, x, y, width, 44, caption, action)
    ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
    extent := MeasureAccessibleWrappedText(button, caption, Max(1, width - 24))
    ; Reserve space for every dynamic caption before scaling the dialog.
    if IsSet(alternatives)
        for alternative in alternatives
            extent := Max(extent, MeasureAccessibleWrappedText(button, alternative, Max(1, width - 24)))
    height := Max(44, extent + 18)
    MoveStyledButton(button, x, y, width, height)
    y += height + 4
    if description != ""
    {
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, x, y, width, 20, description, true) + 8
    }
    return {Button: button, NextY: y}
}

ExtensionReviewWarningOwnerBox(panel, y, x, width, heading, names, bounded := false)
{
    frame := ExtensionReviewFrame(panel, x, y, width, 100, "C5A45C")
    top := y + 10
    SetAccessibleTextFont(panel, "s12 Bold cE5C477", LauncherThemeFont())
    top += AddBoundedMacroChoiceCopy(panel, x + 12, top, width - 24, 26, heading, true) + 6
    divider := panel.Add("Text", "x" (x + 12) " y" top " w" (width - 24) " h1 BackgroundC5A45C")
    divider.ExtensionReviewDecoration := true
    top += 8
    SetAccessibleTextFont(panel, "s12 Bold cFFFF00", LauncherThemeFont())
    if !bounded
        top += AddBoundedMacroChoiceCopy(panel, x + 12, top, width - 24, 26, names, true) + 10
    else
    {
        ; Match the existing centered yellow copy for ordinary lists. Use a
        ; bounded, scrollable native field only for exceptionally long lists.
        label := AddGoldPromptText(panel, "x" (x + 12) " y" top " w" (width - 24)
            " h26 BackgroundTrans +Wrap +0x80", "", true)
        display := PrepareAccessibleBookName(label, names, Max(1, width - 48))
        height := Max(26, MeasureAccessibleWrappedText(label, display, Max(1, width - 40)) + 10)
        if height <= 100
        {
            label.Text := display
            label.ChoiceCopySource := names
            label.Move(, , , height)
        }
        else
        {
            label.Visible := false
            label.Move(, , , 1)
            height := 100
            list := panel.Add("Edit", "x" (x + 12) " y" top " w" (width - 24)
                " h" height " ReadOnly Multi Center +VScroll -Border -E0x200 Background1C140B cFFFF00", names)
            list.ChoiceCopySource := names
        }
        top += height + 10
    }
    frame.Frame.Move(, , , top - y)
    frame.Surface.Move(, , , top - y - 2)
    return top + 10
}

ShowExtensionFileConflictReview(name, review, verb := "Install", allowRewrite := false, priorSelection := 0)
{
    global CharacterPage, LauncherGui, ButtonFaces, LauncherRestoreModalDepth
    panel := 0, wheel := 0, restoreScope := false
    owner := IsObject(CharacterPage) && DllCall("IsWindowVisible", "Ptr", CharacterPage.Hwnd)
        ? CharacterPage.Hwnd : LauncherGui.Hwnd
    state := {Owner: owner, OwnerDisabled: false, Panel: 0, Closed: false,
        Value: 0, Review: review, Verb: verb, Rows: [], Cards: [], Views: [], All: 0, Count: 0,
        WarningOnly: verb = "Install" && !review.Files.Length, Resolve: 0,
        Selected: ExtensionEvidenceMap(), Syncing: true, CallbackDepth: 0, PendingClose: "", Closing: false,
        ScrollEditor: 0, Groups: [], InstalledView: 0, InstalledBar: 0, PopupOpen: false, AffectedButton: 0,
        AllowRewrite: allowRewrite, DetailCard: 0, DetailReserve: 0, DetailExpanded: false, DetailPixels: 0,
        DetailRects: [], FooterControls: []}
    try
    {
        width := 1040, contentWidth := width - 56
        panel := CreateGoldNativePrompt(owner, state.WarningOnly ? "tes3np - Extension Warnings" : "tes3np - Extension Conflict Detected", width, 400)
        state.Panel := panel
        panel.ExtensionReviewState := state
        state.ScrollEditor := {Gui: panel, Closed: false, Busy: false, Child: 0, ScrollBars: [],
            Subclasses: [], DrawHandles: [], ParentDrawHandle: 0, ParentDrawCallback: 0, SubclassCallback: 0}
        state.Groups := ExtensionReviewInstalledGroups(review)
        y := 18
        heading := review.Files.Length ? "Extension Conflict Detected"
            : state.WarningOnly ? "Extension Warnings"
            : verb = "Run" ? "Possible Extension Conflict" : "Extension Resource Review"
        SetAccessibleTextFont(panel, "s17 Bold cC5A45C", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 34, heading, true) + 6
        state.Rows := state.WarningOnly ? ExtensionReviewWarningRows(review, name) : ExtensionReviewRows(review)
        peers := ExtensionEvidenceMap()
        for group in state.Groups
            peers[group.Identity] := group.Label
        ; Align the two extension roles in measured columns. A review
        ; without an identified peer retains the centered full-width layout.
        roleGap := 24
        roleWidth := Floor((contentWidth - roleGap) / 2)
        installedX := 28 + roleWidth + roleGap
        if state.WarningOnly
        {
            SetAccessibleTextFont(panel, "s11 Norm cEDE1C9", LauncherThemeFont())
            warning := review.External.Length
                ? "These extensions could not be fully scanned for conflicts because they reference files or directories outside their own installation directories. This isn't typically an issue, but be warned that there may be unforeseen problems we haven't been able to detect. Review the warnings below for each extension before uploading."
                : "No matching file conflict was confirmed. Review these warnings before uploading; not every possible file or operation can be verified."
            y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 36, warning, true) + 12
            incomingX := 52, incomingWidth := contentWidth - 48
            y := ExtensionReviewWarningOwnerBox(panel, y, incomingX, incomingWidth, "Incoming Extension Upload", name)
            installedNames := ExtensionReviewWarningInstalledNames(state.Rows)
            if installedNames != ""
                y := ExtensionReviewWarningOwnerBox(panel, y, incomingX, incomingWidth,
                    "Installed Extension Warnings", installedNames, true)
        }
        else
        {
            incomingWidth := peers.Count ? roleWidth : contentWidth
            incomingRole := verb = "Install" ? "NEW EXTENSION" : verb = "Run" ? "EXTENSION TO RUN"
                : verb = "Update" ? "EXTENSION TO UPDATE" : "EXTENSION BEING REVIEWED"
            SetAccessibleTextFont(panel, "s10 Bold cD98B81", LauncherThemeFont())
            roleHeight := AddBoundedMacroChoiceCopy(panel, 28, y, incomingWidth, 20, incomingRole, true)
            if peers.Count
            {
                SetAccessibleTextFont(panel, "s10 Bold cBCA572", LauncherThemeFont())
                roleHeight := Max(roleHeight, AddBoundedMacroChoiceCopy(panel, installedX, y, roleWidth, 20,
                    "ALREADY INSTALLED", true))
            }
            y += roleHeight + 2
            SetAccessibleTextFont(panel, "s12 Bold cEF9185", LauncherThemeFont())
            nameHeight := AddBoundedMacroChoiceCopy(panel, 28, y, incomingWidth, 26, name, true)
            if peers.Count
            {
                peerName := ""
                for identity, display in peers
                {
                    peerName := display
                    break
                }
                SetAccessibleTextFont(panel, "s12 Bold cE5C477", LauncherThemeFont())
                if peers.Count = 1
                    nameHeight := Max(nameHeight, AddBoundedMacroChoiceCopy(panel, installedX, y, roleWidth, 26, peerName, true))
                else
                {
                    menuWidth := Min(roleWidth, 220)
                    menuButton := ExtensionReviewCardButton(panel, installedX + Floor((roleWidth - menuWidth) / 2), y,
                        menuWidth, peers.Count " Extensions", ExtensionReviewAffectedMenu.Bind(state), false, true)
                    state.AffectedButton := menuButton.Control
                    ; Do not enter a nested modal inside the native key/mouse message handler.
                    ButtonFaces[state.AffectedButton.Hwnd].DeferredAction := true
                    nameHeight := Max(nameHeight, menuButton.Height)
                }
            }
            y += nameHeight + 10
        }
        if !state.WarningOnly
        {
            SetAccessibleTextFont(panel, "s11 Norm cEDE1C9", LauncherThemeFont())
            warning := review.Files.Length
                ? "These extensions share the same file paths, which could damage saved data across the affected extensions."
                : verb = "Run" ? "These extensions may share files or keyboard shortcuts. No matching file was confirmed."
                    : "The launcher could not check every file or operation. Review the concerns below before continuing."
            if review.Files.Length && allowRewrite
                warning .= " Unless you understand the risks of these conflicts, we recommend amending them by assigning unique file paths to the selected conflicts below."
            y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 36, warning, true) + 12
        }
        for row in state.Rows
        {
            if row.Name = "Other file use unclear"
                row.Diagnostic := ExtensionReviewAnalysisText(review, name)
            if !allowRewrite && row.HasOwnProp("Resolution")
            {
                ; A review-only pass does not establish that the original
                ; conflict is intrinsically unamendable.
                row.Group := ""
                row.Resolution := "Review only"
                row.Detail := "Also used by: " row.Peer Chr(13) Chr(10)
            }
            if row.Group != "" && (!IsObject(priorSelection) || priorSelection.Has(row.Group))
                state.Selected[row.Group] := true
        }
        if review.Files.Length
        {
            comparisonTop := y
            y := ExtensionReviewBuildView(state, y, roleWidth, 0, review.Files.Length, 4)
            ExtensionReviewBuildInstalled(state, installedX, comparisonTop, roleWidth, y)
            y += 8
        }
        other := state.Rows.Length - review.Files.Length
        if other
        {
            SetAccessibleTextFont(panel, "s12 Bold cC5A45C", LauncherThemeFont())
            y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 26,
                "Additional Information (" other ")", true) + 6
            if state.WarningOnly
            {
                SetAccessibleTextFont(panel, "s11 Norm cEDE1C9", LauncherThemeFont())
                y += AddBoundedMacroChoiceCopy(panel, 28, y, contentWidth, 36,
                    "Here are all the warnings for each extension listed above. If these warnings are expected, feel free to continue uploading. Otherwise, the info below will help you troubleshoot the problems.", true) + 10
            }
            y := state.WarningOnly ? ExtensionReviewBuildWarningView(state, y, contentWidth)
                : ExtensionReviewBuildView(state, y, contentWidth, review.Files.Length, other, 1, false)
        }
        y += 10
        beforeFooter := Map()
        for control in panel
            beforeFooter[control.Hwnd] := true
        if !state.WarningOnly
        {
            resolveCaptions := []
            for count in [0, 1, 2, 9, 10, 11, 99, 100, 256]
                resolveCaptions.Push(ExtensionReviewActionCaption(count, verb))
            action := ExtensionReviewAddAction(panel, y, contentWidth, ExtensionReviewActionCaption(11, verb),
                verb = "Install" ? "Fix the selected conflicts and install the new extension." : "Keep the selected files separate. Existing files stay unchanged.",
                ExtensionReviewClose.Bind(state, "resolve"),
                resolveCaptions)
            state.Resolve := action.Button
            y := action.NextY
        }
        action := ExtensionReviewAddAction(panel, y, contentWidth, ExtensionReviewAcceptCaption(review.Files.Length, verb),
            state.WarningOnly ? ""
                : verb = "Install" ? "Ignore the warnings and install anyway." : "Continue without fixing the concerns above. Your data may be at risk.",
            ExtensionReviewClose.Bind(state, "accept"))
        state.Accept := action.Button
        y := action.NextY + (state.WarningOnly ? 8 : 0)
        action := ExtensionReviewAddAction(panel, y, contentWidth, state.WarningOnly ? "Cancel Upload" : verb = "Install" ? "Cancel Extension Upload" : "Cancel",
            state.WarningOnly ? "" : verb = "Install" ? "Abort, abort, abort!" : "",
            ExtensionReviewClose.Bind(state, "cancel"))
        state.Cancel := action.Button
        for control in panel
            if !beforeFooter.Has(control.Hwnd)
                state.FooterControls.Push(control)
        panel.NativePromptHeight := action.NextY + 16
        state.CollapsedHeight := panel.NativePromptHeight
        panel.NativePromptBackground.Move(, , , panel.NativePromptHeight - 4)
        ; Selection has a single synchronization path in the modal wait loop.
        ; Native controls handle their own mouse and keyboard input.
        wheel := ExtensionReviewWheel.Bind(state)
        OnMessage(0x020A, wheel)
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
            panel.NativePromptWidth, panel.NativePromptHeight + state.DetailReserve))
        ScaleOwnedMenuContent(panel, scale)
        state.CollapsedPixels := Round(state.CollapsedHeight * scale)
        ExtensionReviewPrepareDetails(state)
        ; Refresh abbreviated text against the final scaled native fonts and widths.
        for view in state.Views
            ExtensionReviewBindView(state, view)
        ExtensionReviewRefresh(state)
        ExtensionReviewAttachBars(state)
        ExtensionReviewSyncBars(state)
        ; Complete any earlier restore stages before entering this modal.
        FinishLauncherRestorePresentation()
        LauncherRestoreModalDepth += 1
        restoreScope := true
        panel.ExtensionReviewPresented := false
        ShowGoldNativePrompt(panel, scale)
        panel.ExtensionReviewPresented := true
        ; Read the native selection on the review's own thread rather than
        ; depending on separately dispatched GUI events or timer threads.
        while !state.Closed && DllCall("IsWindow", "Ptr", hwnd)
        {
            ExtensionReviewReconcile(state)
            ExtensionReviewPollBars(state)
            Sleep(25)
        }
        return state.Value
    }
    finally
    {
        if IsObject(panel)
            panel.ExtensionReviewPresented := false
        if restoreScope
            LauncherRestoreModalDepth -= 1
        if IsObject(wheel)
            OnMessage(0x020A, wheel, 0)
        if IsObject(panel) && !state.Closed
        {
            state.Closed := true
            state.PendingClose := ""
            try ExtensionReviewDetachBars(state)
            try CloseGoldNativePrompt(panel)
        }
        ExtensionReviewReleaseBars(state)
        if state.OwnerDisabled && DllCall("IsWindow", "Ptr", owner)
            DllCall("EnableWindow", "Ptr", owner, "Int", 1)
        if IsObject(panel)
            panel.ExtensionReviewState := 0
        state.Panel := 0
        state.Cards := [], state.Views := [], state.Groups := []
        state.ScrollEditor := 0, state.InstalledView := 0, state.InstalledBar := 0, state.AffectedButton := 0
        state.DetailCard := 0, state.DetailRects := [], state.FooterControls := []
        for property in ["Resolve", "Accept", "Cancel", "Count", "All"]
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

ExtensionAmendmentRows(review, selected)
{
    rows := []
    for item in review.Files
    {
        SplitPath(item.Key, &leaf)
        group := item.Eligible ? item.Groups[1] : 0
        id := IsObject(group) ? ExtensionReviewGroupId(group) : ""
        editable := id != "" && selected.Has(id)
        linked := 0
        if editable
            for other in review.Files
                if other.Eligible && ExtensionReviewGroupId(other.Groups[1]) = id
                    linked += 1
        rows.Push({Name: leaf, Key: item.Key, Group: group, Id: id,
            Editable: editable, Linked: linked, Eligible: item.Eligible})
    }
    return rows
}

ExtensionAmendmentLabel(panel, x, y, width, caption, font, minHeight := 20)
{
    SetAccessibleTextFont(panel, font, LauncherThemeFont())
    label := AddGoldPromptText(panel, "x" x " y" y " w" width " h" minHeight " Background1C140B +Wrap", caption)
    height := Max(minHeight, MeasureAccessibleWrappedText(label, caption, width - 8) + 6)
    label.Move(, , , height)
    return {Control: label, Height: height}
}

ExtensionAmendmentPathField(panel, x, y, width)
{
    SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
    field := panel.Add("Edit", "x" x " y" y " w" width " h30 ReadOnly -Border -E0x200 +0x80 Background302416 cEDE1C9", "")
    height := Max(30, MeasureAccessibleSingleLineText(field, "File location").Height + 12)
    field.Move(, , , height)
    return {Control: field, Height: height}
}

ExtensionAmendmentSetField(field, value)
{
    field.Value := value
    ; Keep the whole exact path in a native read-only, selectable edit.
    DllCall("SendMessageW", "Ptr", field.Hwnd, "UInt", 0x00B1, "Ptr", 0, "Ptr", 0)
    DllCall("SendMessageW", "Ptr", field.Hwnd, "UInt", 0x00B7, "Ptr", 0, "Ptr", 0)
}

ExtensionAmendmentBuildCard(state, x, y, width)
{
    panel := state.Panel, start := y
    frame := ExtensionReviewFrame(panel, x, y, width, 100, "8F7847")
    card := {Frame: frame.Frame, Surface: frame.Surface, Index: 0, BoundMode: ""}
    left := x + 14, inner := width - 28
    y += 10
    iconParts := ExtensionReviewAddFileIcon(panel, left, y + 4)
    card.FileIcon := iconParts
    heading := ExtensionAmendmentLabel(panel, left + 24, y, inner - 150, "File name", "s12 Bold cEDE1C9", 28)
    position := ExtensionAmendmentLabel(panel, left + inner - 120, y, 120, "256 of 256", "s10 Norm cE5C477", 28)
    card.Name := heading.Control, card.Position := position.Control
    y += Max(heading.Height, position.Height) + 3
    label := ExtensionAmendmentLabel(panel, left, y, inner, "Current location", "s10 Bold cEF9185")
    y += label.Height
    field := ExtensionAmendmentPathField(panel, left, y, inner)
    card.Original := field.Control
    y += field.Height + 4
    label := ExtensionAmendmentLabel(panel, left, y, inner, "New location", "s10 Bold cE5C477")
    y += label.Height
    SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
    card.Auto := panel.Add("Radio", "x" left " y" y " w" inner " h26 +Group Background1C140B cEDE1C9", "Automatically assign a unique location")
    radioHeight := Max(30, MeasureAccessibleWrappedText(card.Auto, card.Auto.Text, inner - 36) + 12)
    card.Auto.Move(, , , radioHeight)
    y += radioHeight
    card.Custom := panel.Add("Radio", "x" left " y" y " w" inner " h26 Background1C140B cEDE1C9", "Choose a custom folder")
    radioHeight := Max(30, MeasureAccessibleWrappedText(card.Custom, card.Custom.Text, inner - 36) + 12)
    card.Custom.Move(, , , radioHeight)
    y += radioHeight + 3
    ; Keep a stationary path lane so switching a radio never moves a card
    ; or the confirmation footer. Browse only enables in custom mode.
    browseWidth := 144
    field := ExtensionAmendmentPathField(panel, left, y, inner - browseWidth - 10)
    card.Folder := field.Control
    browse := ExtensionReviewCardButton(panel, left + inner - browseWidth, y, browseWidth,
        "Browse...", ExtensionAmendmentRequest.Bind(state, "browse", card), true, true)
    card.Browse := browse.Control
    laneHeight := Max(field.Height, browse.Height, 40)
    card.Folder.Move(, , , laneHeight)
    MoveStyledButton(card.Browse, left + inner - browseWidth, y, browseWidth, laneHeight)
    y += laneHeight + 3
    label := ExtensionAmendmentLabel(panel, left, y, inner, "Resulting file location", "s10 Bold cE5C477")
    y += label.Height
    field := ExtensionAmendmentPathField(panel, left, y, inner)
    card.Result := field.Control
    y += field.Height + 3
    status := ExtensionAmendmentLabel(panel, left, y, inner,
        "Linked files: 256 files share this destination.", "s10 Norm cE5C477")
    card.Status := status.Control
    y += status.Height + 6
    card.Frame.Move(, , , y - start)
    card.Surface.Move(, , , y - start - 2)
    state.Cards.Push(card)
    return y + 6
}

ExtensionAmendmentBind(state)
{
    if state.Closed || state.Syncing
        return
    state.Syncing := true
    try ExtensionAmendmentBindCore(state)
    finally state.Syncing := false
}

ExtensionAmendmentBindCore(state)
{
    for slot, card in state.Cards
    {
        index := state.First + slot - 1, row := state.Rows[index]
        card.Index := index
        card.Name.GetPos(, , &width)
        card.Name.Text := ExtensionReviewFitLine(card.Name, row.Name, width - 6)
        card.Position.Text := index " of " state.Length
        ExtensionAmendmentSetField(card.Original, row.Key)
        choice := row.Editable ? state.Plan[row.Id] : 0
        mode := row.Editable ? choice.Mode : ""
        card.BoundMode := mode
        card.Auto.Value := mode = "auto"
        card.Custom.Value := mode = "custom"
        card.Auto.Enabled := row.Editable, card.Custom.Enabled := row.Editable
        card.Browse.Enabled := mode = "custom"
        if row.Editable
        {
            path := ExtensionAmendmentPreview(row.Group, row.Key, choice)
            if mode = "auto"
                folder := "Extension folder\.tes3np-data\" choice.Redirect
            else
                folder := choice.Folder = "" ? "Choose a folder..." : choice.Folder
            ExtensionAmendmentSetField(card.Folder, folder)
            ExtensionAmendmentSetField(card.Result, path)
            card.Status.Text := row.Linked > 1 ? "Linked files: " row.Linked " files share this destination."
                : mode = "auto" ? "Automatically assigned" : "Custom destination"
        }
        else
        {
            ExtensionAmendmentSetField(card.Folder, "No amendment selected")
            ExtensionAmendmentSetField(card.Result, row.Key)
            card.Status.Text := row.Eligible ? "Left unchanged in the conflict review." : "Cannot be amended automatically."
        }
    }
    automatic := 0, custom := 0, ready := true
    for row in state.Rows
        if row.Editable
        {
            choice := state.Plan[row.Id]
            if choice.Mode = "auto"
                automatic += 1
            else
            {
                custom += 1
                if choice.Folder = ""
                    ready := false
            }
        }
    state.Confirm.Enabled := ready && automatic + custom > 0
    state.Count.Text := automatic " automatic - " custom " custom - " (state.Length - automatic - custom) " unchanged"
}

; Native radio state is reconciled before a recycled slot is reused or an
; action is processed. A linked group is one destination, not independent
; filename edits. Compare against the last bound mode to avoid overwriting
; a newly changed group from another unchanged visible slot.
ExtensionAmendmentReconcile(state)
{
    if state.Closed || state.Busy || state.Syncing
        return
    changed := false
    for card in state.Cards
    {
        row := state.Rows[card.Index]
        if !row.Editable
            continue
        mode := ExtensionReviewNativeCheck(card.Custom) ? "custom"
            : ExtensionReviewNativeCheck(card.Auto) ? "auto" : card.BoundMode
        if mode != card.BoundMode
        {
            state.Plan[row.Id].Mode := mode
            changed := true
        }
    }
    if changed
    {
        state.Status.Text := "Existing extension files will remain untouched."
        ExtensionAmendmentBind(state)
    }
}

ExtensionAmendmentScroll(state, offset)
{
    if state.Closed || state.Busy || state.Syncing || state.Pending != ""
        return
    ExtensionAmendmentReconcile(state)
    first := Max(1, Min(state.Length - state.Cards.Length + 1, offset))
    if first != state.First
    {
        state.First := first
        ExtensionAmendmentBind(state)
    }
}

ExtensionAmendmentWheel(state, wParam, lParam, message, hwnd)
{
    if state.Closed || state.Busy || state.Syncing || state.Pending != "" || state.Bar.Page.MaxOffset <= 1
        return
    root := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")
    if hwnd != state.Panel.Hwnd && root != state.Panel.Hwnd
        return
    return UpdateNotesMouseWheel(state.Frame.Frame.Hwnd, state.Bar.Page,
        state.Bar.Refresh, wParam, lParam, message, hwnd)
}

; Native button callbacks only queue work. The modal loop owns the folder
; picker, close and validation so no nested dialog blocks mouse-up dispatch.
ExtensionAmendmentRequest(state, action, card := 0, *)
{
    if state.Closed || state.Busy || state.Syncing || state.Pending != ""
        return
    if action = "browse"
    {
        row := state.Rows[card.Index]
        if !row.Editable
            return
        state.BrowseId := row.Id
    }
    state.Pending := action
}

ExtensionAmendmentSetFolder(state, id, folder)
{
    if !state.Plan.Has(id) || state.Plan[id].Mode != "custom" || !ExtensionAmendmentPlainPath(folder, true)
        return false
    state.Plan[id].Folder := RTrim(folder, "\")
    return true
}

ExtensionAmendmentHandleRequest(state)
{
    if state.Pending = ""
        return
    ExtensionAmendmentReconcile(state)
    action := state.Pending, state.Pending := ""
    if action = "back" || action = "cancel"
    {
        state.Decision := action, state.Closed := true
        return
    }
    if action = "reset"
    {
        for id, choice in state.Plan
            choice.Mode := "auto", choice.Folder := ""
        state.Status.Text := "Existing extension files will remain untouched."
        ExtensionAmendmentBind(state)
        return
    }
    if action = "browse"
    {
        if !state.Plan.Has(state.BrowseId)
            return
        choice := state.Plan[state.BrowseId]
        if choice.Mode != "custom"
            return
        state.Busy := true, state.ScrollEditor.Busy := true
        try
        {
            state.Panel.Opt("+OwnDialogs")
            start := choice.Folder != "" ? choice.Folder : A_MyDocuments
            picked := DirSelect("*" start, 0, "Choose a destination folder")
            if picked != ""
            {
                if ExtensionAmendmentSetFolder(state, state.BrowseId, picked)
                {
                    reason := ExtensionAmendmentValidate(state.Review, state.Selected, state.Plan)
                    state.Status.Text := reason = "" ? "Existing extension files will remain untouched." : reason
                }
                else
                    state.Status.Text := "Choose an existing ordinary local folder without unsupported path characters."
            }
        }
        finally
        {
            state.ScrollEditor.Busy := false, state.Busy := false
            ExtensionAmendmentBind(state)
        }
        return
    }
    if action = "confirm"
    {
        reason := ExtensionAmendmentValidate(state.Review, state.Selected, state.Plan)
        if reason != ""
        {
            state.Status.Text := reason
            return
        }
        state.Decision := "confirm", state.Closed := true
    }
}

ShowExtensionAmendmentReview(name, review, selected, plan)
{
    global CharacterPage, LauncherGui, LauncherRestoreModalDepth
    owner := IsObject(CharacterPage) && DllCall("IsWindowVisible", "Ptr", CharacterPage.Hwnd)
        ? CharacterPage.Hwnd : LauncherGui.Hwnd
    state := {Panel: 0, ScrollEditor: 0, Cards: [], Rows: ExtensionAmendmentRows(review, selected),
        Review: review, Selected: selected.Clone(), Plan: plan, First: 1, Length: review.Files.Length,
        Closed: false, Busy: false, Syncing: false, Pending: "", BrowseId: "", Decision: "cancel", Bar: 0}
    panel := 0, wheel := 0, locked := false, restoreScope := false
    try
    {
        width := 880, content := width - 56
        panel := CreateGoldNativePrompt(owner, "tes3np - Amend Extension Conflicts", width, 400)
        state.Panel := panel
        panel.ExtensionAmendmentState := state
        state.ScrollEditor := {Gui: panel, Closed: false, Busy: false, Child: 0, ScrollBars: [],
            Subclasses: [], DrawHandles: [], ParentDrawHandle: 0, ParentDrawCallback: 0, SubclassCallback: 0}
        y := 16
        SetAccessibleTextFont(panel, "s17 Bold cC5A45C", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, content, 32, "Amend Extension Conflicts", true) + 3
        SetAccessibleTextFont(panel, "s12 Bold cEF9185", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, content, 24, name, true) + 3
        SetAccessibleTextFont(panel, "s10 Norm cEDE1C9", LauncherThemeFont())
        y += AddBoundedMacroChoiceCopy(panel, 28, y, content, 24,
            "Review the new file locations before uploading this extension.", true) + 8
        heading := ExtensionAmendmentLabel(panel, 28, y, content - 230, state.Length " conflicting files", "s11 Bold cE5C477", 30)
        reset := ExtensionReviewCardButton(panel, width - 238, y, 210, "Set all to automatic",
            ExtensionAmendmentRequest.Bind(state, "reset"))
        state.Reset := reset.Control
        y += Max(heading.Height, reset.Height) + 8
        rowsTop := y + 4
        state.Frame := ExtensionReviewFrame(panel, 28, y, content, 100, "C5A45C")
        y := rowsTop
        ; A bounded viewport of two recycled cards, with no hidden controls
        ; allocated per additional conflict. All off-screen choices live in Plan.
        Loop Min(2, state.Length)
            y := ExtensionAmendmentBuildCard(state, 34, y, content - 40)
        rowsHeight := y - rowsTop - 2
        state.Frame.Frame.Move(, , , rowsHeight + 8)
        state.Frame.Surface.Move(, , , rowsHeight + 6)
        state.Bar := ExtensionReviewAddBar(state, 0, state.Frame.Frame, width - 56, rowsTop, rowsHeight)
        state.Bar.SyncViewport := ExtensionReviewSyncViewport.Bind(state)
        state.Bar.ApplyViewport := ExtensionAmendmentScroll.Bind(state)
        state.Bar.ArrowStep := 1
        y += 12
        label := ExtensionAmendmentLabel(panel, 28, y, content, "256 automatic - 256 custom - 256 unchanged", "s10 Norm cE5C477", 26)
        state.Count := label.Control
        y += label.Height + 3
        label := ExtensionAmendmentLabel(panel, 28, y, content,
            "The custom destination review limit was reached. Use automatic storage.", "s10 Norm cEDE1C9", 32)
        state.Status := label.Control
        statusHeight := label.Height
        for message in ["The selected amendment groups changed. Please retry.",
            "A selected file cannot be amended safely.",
            "The automatic destination is invalid.",
            "Choose an existing ordinary local folder for each custom destination.",
            "The installed extension review is incomplete; choose automatic storage.",
            "A custom destination is not a supported fixed path.",
            "Choose a folder outside launcher-owned and system directories.",
            "Two amendment destinations overlap. Choose separate locations.",
            "The custom destination overlaps an original extension path.",
            "The custom destination review limit was reached. Use automatic storage.",
            "The custom destination overlaps an installed extension path.",
            "A resulting file path cannot be verified safely.",
            "A destination file already exists. Choose an empty file location.",
            "A destination directory is not an ordinary folder.",
            "Choose an existing ordinary local folder without unsupported path characters.",
            "Existing extension files will remain untouched."]
            statusHeight := Max(statusHeight, MeasureAccessibleWrappedText(state.Status, message, content - 8) + 12)
        state.Status.Move(, , , statusHeight)
        state.Status.Text := "Existing extension files will remain untouched."
        y += statusHeight + 4
        count := ExtensionEvidenceSelectedCount(review.Files, selected)
        caption := "Confirm " count (count = 1 ? " Amendment" : " Amendments") " and Upload"
        action := ExtensionReviewAddAction(panel, y, content, caption, "",
            ExtensionAmendmentRequest.Bind(state, "confirm"))
        state.Confirm := action.Button
        action := ExtensionReviewAddAction(panel, action.NextY, content, "Back to Conflict Review", "",
            ExtensionAmendmentRequest.Bind(state, "back"))
        state.Back := action.Button
        panel.NativePromptHeight := action.NextY + 14
        panel.NativePromptBackground.Move(, , , panel.NativePromptHeight - 4)
        panel.OnEvent("Escape", ExtensionAmendmentRequest.Bind(state, "back"))
        panel.OnEvent("Close", ExtensionAmendmentRequest.Bind(state, "cancel"))
        wheel := ExtensionAmendmentWheel.Bind(state)
        OnMessage(0x020A, wheel)
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(panel.NativePromptBackdrop, width, panel.NativePromptHeight))
        ScaleOwnedMenuContent(panel, scale)
        ExtensionAmendmentBind(state)
        ExtensionReviewAttachBars(state)
        ExtensionReviewSyncBars(state)
        if DllCall("IsWindowEnabled", "Ptr", owner)
        {
            DllCall("EnableWindow", "Ptr", owner, "Int", 0)
            locked := true
        }
        FinishLauncherRestorePresentation()
        LauncherRestoreModalDepth += 1, restoreScope := true
        panel.ExtensionReviewPresented := false
        ShowGoldNativePrompt(panel, scale)
        panel.ExtensionReviewPresented := true
        hwnd := panel.Hwnd
        while !state.Closed && DllCall("IsWindow", "Ptr", hwnd)
        {
            ExtensionAmendmentReconcile(state)
            ExtensionAmendmentHandleRequest(state)
            if !state.Closed
                ExtensionReviewPollBars(state)
            Sleep(25)
        }
        return state.Decision
    }
    finally
    {
        state.Closed := true
        if IsObject(panel)
            panel.ExtensionReviewPresented := false
        if restoreScope
            LauncherRestoreModalDepth -= 1
        if IsObject(wheel)
            OnMessage(0x020A, wheel, 0)
        if IsObject(panel)
        {
            try ExtensionReviewDetachBars(state)
            try CloseGoldNativePrompt(panel)
            panel.ExtensionAmendmentState := 0
        }
        ExtensionReviewReleaseBars(state)
        if locked && DllCall("IsWindow", "Ptr", owner)
            DllCall("EnableWindow", "Ptr", owner, "Int", 1)
        state.Panel := 0, state.ScrollEditor := 0, state.Cards := []
        state.Frame := 0, state.Bar := 0
        for property in ["Confirm", "Back", "Count", "Status", "Reset"]
            if state.HasOwnProp(property)
                state.%property% := 0
    }
}

ExtensionAmendmentPlan(review, selected)
{
    groups := ExtensionReviewSelectedGroups(review, selected)
    if !groups.Length || groups.Length != selected.Count
        return 0
    plan := ExtensionEvidenceMap(), ids := ExtensionEvidenceMap()
    for group in groups
    {
        redirect := "redirect-" NewLauncherFileId()
        if ids.Has(redirect)
            return 0
        ids[redirect] := true
        plan[ExtensionReviewGroupId(group)] := {Mode: "auto", Folder: "", Redirect: redirect}
    }
    return plan
}

; Restrict custom destinations to existing ordinary local folders and the
; same fixed path grammar understood by the non-executing evidence scanner.
ExtensionAmendmentPlainPath(path, requireFolder := false)
{
    path := RTrim(path, "\")
    if !RegExMatch(path, 'i)\A[a-z]:\\') || !ExtensionEvidenceSafeSuffix(SubStr(path, 3))
        || StrLen(path) > 240
        return false
    if requireFolder && !IsPlainLauncherFolder(path)
        return false
    if DllCall("GetDriveTypeW", "Str", SubStr(path, 1, 3), "UInt") != 3
        return false
    current := path
    while StrLen(current) > 3
    {
        attributes := DllCall("GetFileAttributesW", "Str", current, "UInt")
        if attributes = 0xFFFFFFFF
        {
            if A_LastError != 2 && A_LastError != 3
                return false
        }
        else if (attributes & 0x400) || (current != path && !(attributes & 0x10))
            return false
        SplitPath(current, , &parent)
        if parent = "" || parent = current
            return false
        current := parent
    }
    ; Reject abbreviated aliases and paths outside the supported grammar.
    if requireFolder
    {
        bufferPath := Buffer(65536, 0)
        count := DllCall("GetLongPathNameW", "Str", path, "Ptr", bufferPath, "UInt", 32768, "UInt")
        if !count || count >= 32768 || StrLower(StrGet(bufferPath, count, "UTF-16")) != StrLower(path)
            return false
        handle := DllCall("CreateFileW", "Str", path, "UInt", 0, "UInt", 7, "Ptr", 0,
            "UInt", 3, "UInt", 0x02200000, "Ptr", 0, "Ptr")
        if handle = -1 || !handle
            return false
        try
        {
            count := DllCall("GetFinalPathNameByHandleW", "Ptr", handle, "Ptr", bufferPath,
                "UInt", 32768, "UInt", 0, "UInt")
            if !count || count >= 32768 || StrLower(StrGet(bufferPath, count, "UTF-16")) != StrLower("\\?\" path)
                return false
        }
        finally DllCall("CloseHandle", "Ptr", handle)
    }
    return true
}

ExtensionAmendmentCustomBase(group, choice)
{
    return RTrim(choice.Folder, "\") (group.Directory ? "" : "\" group.Leaf)
}

ExtensionAmendmentMappedKey(group, key, destination)
{
    if key = group.Key
        return destination
    if InStr(key, group.Key "\") = 1
        return destination SubStr(key, StrLen(group.Key) + 1)
    return ""
}

ExtensionAmendmentPreview(group, key, choice)
{
    if choice.Mode = "custom"
    {
        if choice.Folder = ""
            return "Choose a destination folder."
        destination := ExtensionAmendmentCustomBase(group, choice)
    }
    else
        destination := "Extension folder\.tes3np-data\" choice.Redirect (group.Directory ? "" : "\" group.Leaf)
    return ExtensionAmendmentMappedKey(group, key, destination)
}

ExtensionAmendmentValidate(review, selected, plan)
{
    global AppDataDirectory, MacroRoot
    groups := ExtensionReviewSelectedGroups(review, selected)
    if !IsObject(plan) || !groups.Length || groups.Length != selected.Count || plan.Count != groups.Length
        return "The selected amendment groups changed. Please retry."
    ids := ExtensionEvidenceMap(), targets := [], comparisons := 0
    for group in groups
    {
        id := ExtensionReviewGroupId(group)
        if !plan.Has(id) || !group.Safe
            return "A selected file cannot be amended safely."
        choice := plan[id]
        if !RegExMatch(choice.Redirect, "i)\Aredirect-[0-9a-f]{32}\z") || ids.Has(choice.Redirect)
            return "The automatic destination is invalid."
        ids[choice.Redirect] := true
        if choice.Mode = "auto"
            continue
        if choice.Mode != "custom" || !ExtensionAmendmentPlainPath(choice.Folder, true)
            return "Choose an existing ordinary local folder for each custom destination."
        if !review.HasOwnProp("Peers") || review.Incomplete
            return "The installed extension review is incomplete; choose automatic storage."
        base := ExtensionAmendmentCustomBase(group, choice)
        destination := ExtensionPathKey(base)
        if destination = "" || !ExtensionAmendmentPlainPath(base)
            return "A custom destination is not a supported fixed path."
        for protected in [AppDataDirectory, MacroRoot, A_WinDir, A_ProgramFiles]
            if protected != "" && ExtensionPathsOverlap(destination, ExtensionPathKey(protected))
                return "Choose a folder outside launcher-owned and system directories."
        for target in targets
            if ExtensionPathsOverlap(destination, target)
                return "Two amendment destinations overlap. Choose separate locations."
        targets.Push(destination)
        ; Existing files and every known original/peer access or declaration
        ; are preserved. Incomplete peer analysis remains a separate warning.
        for field in ["Records", "References"]
        {
            for item in review.Scan.Evidence.%field%
                if ExtensionPathsOverlap(destination, item.Key)
                    return "The custom destination overlaps an original extension path."
            for peer in review.Peers
                for item in peer.Scan.%field%
                {
                    if ++comparisons > 500000
                        return "The custom destination review limit was reached. Use automatic storage."
                    if ExtensionPathsOverlap(destination, item.Key)
                        return "The custom destination overlaps an installed extension path."
                }
        }
        for item in review.Scan.Evidence.Records
        {
            if !IsObject(item.Group) || item.Group != group
                continue
            mapped := ExtensionAmendmentMappedKey(group, item.Key, base)
            if mapped = "" || !ExtensionAmendmentPlainPath(mapped)
                return "A resulting file path cannot be verified safely."
            if item.Kind = "file" && FileExist(mapped)
                return "A destination file already exists. Choose an empty file location."
            if item.Kind = "directory" && FileExist(mapped) && !IsPlainLauncherFolder(mapped)
                return "A destination directory is not an ordinary folder."
        }
    }
    return ""
}

ExtensionPrepareRedirectSource(source, file, review, selected, plan := 0)
{
    groups := ExtensionReviewSelectedGroups(review, selected)
    if !groups.Length || groups.Length != selected.Count
        return 0
    if !IsObject(plan)
        plan := ExtensionAmendmentPlan(review, selected)
    if ExtensionAmendmentValidate(review, selected, plan) != ""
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
        choice := plan[ExtensionReviewGroupId(group)]
        if choice.Mode = "custom"
            replacement := '"' ExtensionAmendmentCustomBase(group, choice) '"'
        else
        {
            redirect := choice.Redirect
            if redirects.Has(redirect)
                return 0
            redirects[redirect] := true
            replacement := 'A_ScriptDir "\.tes3np-data\' redirect (leaf = "" ? "" : "\" leaf) '"'
        }
        lines[group.LineNo] := group.Prefix replacement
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
    ; Verify the complete record and declaration sets, including newly
    ; external custom targets, rather than treating them as unknown or local.
    for field in ["Records", "References"]
    {
        remaining := ExtensionEvidenceMap()
        for item in review.Scan.Evidence.%field%
        {
            expectedKey := item.Key
            if IsObject(item.Group) && selected.Has(ExtensionReviewGroupId(item.Group))
            {
                choice := plan[ExtensionReviewGroupId(item.Group)]
                if choice.Mode = "auto"
                    continue
                expectedKey := ExtensionAmendmentMappedKey(item.Group, item.Key,
                    ExtensionPathKey(ExtensionAmendmentCustomBase(item.Group, choice)))
                if expectedKey = ""
                    return 0
            }
            key := field = "Records" ? item.LineNo "|" item.Kind "|" item.Access "|" item.Operation "|" expectedKey
                : item.LineNo "|" expectedKey
            remaining[key] := remaining.Has(key) ? remaining[key] + 1 : 1
        }
        for item in scan.%field%
        {
            key := field = "Records" ? ExtensionReviewRecordKey(item) : item.LineNo "|" item.Key
            if !remaining.Has(key) || remaining[key] < 1
                return 0
            remaining[key] -= 1
        }
        for key, count in remaining
            if count
                return 0
    }
    return {Text: revised, Redirects: redirects}
}

ExtensionApplySelectedRedirects(folder, review, selected, expected, plan := 0)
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
    if !IsObject(plan)
        plan := ExtensionAmendmentPlan(review, selected)
    revised := ExtensionPrepareRedirectSource(source, file, review, selected, plan)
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
        ; Custom directories are never created or written by the importer.
        if revised.Redirects.Count
        {
            DirCreate(data), madeData := true
            for redirect in revised.Redirects
            {
                if !IsPlainLauncherFolder(data) || FileExist(data "\" redirect)
                    return false
                DirCreate(data "\" redirect)
            }
        }
        ExtensionCheckRemovalTree(folder)
        current := MacroSourceSnapshot(folder)
        if !IsObject(current) || !(current.Text == expected.Text) || SHA256File(temp) != newHash
            return false
        ; Re-read installed peers immediately before commit for any custom
        ; destination. No external data is created, moved or deleted here.
        for id, choice in plan
            if choice.Mode = "custom"
            {
                latest := ExtensionReviewPaths(folder)
                if !(ExtensionReviewEvidenceSignature(latest) == ExtensionReviewEvidenceSignature(review))
                    || ExtensionAmendmentValidate(latest, selected, plan) != ""
                    return false
                break
            }
        if ExtensionAmendmentValidate(review, selected, plan) != ""
            return false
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
