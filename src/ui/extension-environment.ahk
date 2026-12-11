; Installation-local extension storage and bounded, non-executing path review.

ExtensionDataDirectory(folder, create := false)
{
    global MacroRoot
    SplitPath(folder, &leaf, &parent)
    if parent != MacroRoot || !RegExMatch(leaf, "i)\Apackage-\d{14}-(\d+|[0-9a-f]{32})\z")
        || !IsPlainLauncherFolder(MacroRoot) || !IsPlainLauncherFolder(folder)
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
    buffer := Buffer(65536, 0)
    count := DllCall("GetFullPathNameW", "Str", path, "UInt", 32768, "Ptr", buffer, "Ptr", 0, "UInt")
    if !count || count >= 32768
        return ""
    return StrLower(RTrim(StrGet(buffer, count, "UTF-16"), "\"))
}

ExtensionPathsOverlap(a, b)
{
    return a != "" && b != "" && (a = b || InStr(a, b "\") = 1 || InStr(b, a "\") = 1)
}

ExtensionScanPaths(folder)
{
    scan := {Paths: [], Unknown: false, Files: 0, Bytes: 0, Visited: 0}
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
        if !depth && A_LoopFileName = ".tes3np-data"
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
        if RegExMatch(line, 'i)\bA_ScriptDir\s+"\\\.\.(?:\\|")')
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

ExtensionReviewPaths(folder, exclude := "")
{
    global MacroItems
    incoming := ExtensionScanPaths(folder)
    installed := []
    for item in MacroItems
    {
        if item.Kind != "Macro" || item.Folder = exclude
            continue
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
    Loop 2
    {
        review := ExtensionReviewPaths(folder, exclude)
        if review.Text = ""
            return true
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
            return true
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
            if !ExtensionRedirectPath(folder, record, redirects[record.Key])
                throw Error("Could not safely redirect the selected path. Original upload unchanged.")
        }
        allowRewrite := false
    }
    return false
}

ExtensionOwnedPackage(folder)
{
    global MacroRoot
    SplitPath(folder, &leaf, &parent)
    metadata := folder "\.tes3np-package.ini"
    attrs := FileExist(metadata)
    return parent = MacroRoot && RegExMatch(leaf, "i)\A(?:package|app)-\d{14}-(?:\d+|[0-9a-f]{32})\z")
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
        return message Chr(10) Chr(10) "Linked applications and their external files are not uninstalled."
    scan := ExtensionScanPaths(item.Folder)
    if scan.Paths.Length || scan.Unknown
        message .= Chr(10) Chr(10) "External or unverified data is not deleted automatically. Shared files may remain."
    return message Chr(10) Chr(10) "This action cannot be undone."
}
