; CP335 portable snapshot staging. The Chat Host archive helper transforms
; credentials in memory. This module never writes readable source passwords.
; Source and destination data are staged separately. Live changes run only
; after validation, explicit confirmation and quiescing cooperating writers.

PortableLauncherPreferenceKeys()
{
    ; Deliberate portable allowlist. Machine-specific path selections are
    ; recorded separately as intent, never activated automatically on restore.
    return [
        ["Launcher", "Scale", "Auto"],
        ["Launcher", "HideFavoriteSwitchExplanation", "0"],
        ["Accessibility", "TextSize", "Normal"],
        ["Accessibility", "EnhancedReadability", "0"],
        ["Accessibility", "ReduceMotion", "0"],
        ["Accessibility", "FollowWindows", "1"],
        ["Launch", "AutoMaximizeGame", "1"]
    ]
}

PortableLauncherPreferenceFiles()
{
    return ["map-window-bounds.ini", "chat-window-bounds.txt", "chat-display-mode.txt",
        "game-updates-position.txt", "game-updates-dismissed.txt"]
}

CreatePortableBackupStage()
{
    global AppDataDirectory
    if !ResourcePlainDirectory(AppDataDirectory)
        throw Error("Launcher data root is not safe.")
    stage := AppDataDirectory "\backup-stage-" NewLauncherFileId()
    if FileExist(stage)
        throw Error("Backup staging already exists.")
    ResourceEnsureDirectory(stage, true)
    return stage
}

PortableBackupIni(path)
{
    if FileExist(path)
        throw Error("Unexpected backup staging file.")
    ; Windows INI APIs preserve UTF-16LE for an existing file with BOM.
    file := FileOpen(path, "w", "UTF-8-RAW")
    if !IsObject(file)
        throw Error("Could not create backup settings.")
    try
    {
        bom := Buffer(2)
        NumPut("UShort", 0xFEFF, bom)
        if file.RawWrite(bom, 2) != 2
            throw Error("Could not initialize backup settings.")
    }
    finally file.Close()
}

PortableBackupRegularFile(path, maximum := 4194304)
{
    attributes := ResourceAttributes(path)
    if attributes = 0xFFFFFFFF || (attributes & 0x410) || FileGetSize(path) > maximum
        throw Error("Invalid or oversized backup source.")
    parent := ""
    SplitPath(path, , &parent)
    if !ResourcePlainDirectory(parent)
        throw Error("Invalid backup source directory.")
    if !RegExMatch(digest := SHA256File(path), "\A[0-9a-f]{64}\z")
        throw Error("Could not verify backup source.")
    return digest
}

PortableBackupCopy(source, target, maximum := 4194304)
{
    digest := PortableBackupRegularFile(source, maximum)
    if FileExist(target)
        throw Error("Unexpected backup staging collision.")
    FileCopy(source, target, false)
    if PortableBackupRegularFile(target, maximum) != digest
        || PortableBackupRegularFile(source, maximum) != digest
        throw Error("Backup source changed.")
    return digest
}

; Read canonical profile state from the settings snapshot under its lease.
; The caller must stop all extension/ChatHost/map writers and hold the settings
; lease throughout capture; we do not acquire it recursively.
CapturePortableLauncherSnapshot(stage)
{
    global DataFile, AppDataDirectory, MaxCharacters
    if !ResourcePlainDirectory(stage)
        throw Error("Backup staging unavailable.")
    before := LauncherSettingsIdentity(DataFile)
    payload := stage "\payload"
    ResourceEnsureDirectory(payload, true)
    settings := payload "\settings.ini"
    PortableBackupIni(settings)
    IniWrite("2", settings, "Backup", "Version")
    count := IniRead(DataFile, "Profiles", "Count", "0")
    if !RegExMatch(count, "\A\d{1,2}\z") || Integer(count) > MaxCharacters
        throw Error("Invalid saved profile count.")
    count := Integer(count)
    selected := IniRead(DataFile, "Profiles", "Selected", count ? "1" : "0")
    if !RegExMatch(selected, "\A\d{1,2}\z") || Integer(selected) > count
        || (count && Integer(selected) = 0)
        throw Error("Invalid saved profile selection.")
    IniWrite(count, settings, "Profiles", "Count")
    IniWrite(selected, settings, "Profiles", "Selected")
    for entry in PortableLauncherPreferenceKeys()
        IniWrite(IniRead(DataFile, entry[1], entry[2], entry[3]), settings, entry[1], entry[2])
    ; Record intent for machine-specific settings, not trusted installation
    ; state or executable files. A destination must resolve these explicitly.
    for entry in [["Launch", "ClientMode"], ["Launch", "CustomExecutable"],
        ["Patch", "MorrowindFolder"], ["Patch", "ConfigFile"],
        ["Launcher", "DesktopShortcutChoice"]]
        IniWrite(IniRead(DataFile, entry[1], entry[2], ""), settings, "LocalIntent", entry[2])
    portraitRoot := AppDataDirectory "\portraits"
    portraitCopies := Map()
    Loop count
    {
        section := "Character" A_Index
        name := IniRead(DataFile, section, "Name", "")
        rawSpecies := IniRead(DataFile, section, "Species", "")
        species := NormalizeCharacterSpecies(rawSpecies)
        if Trim(name) = "" || StrLen(name) > 256 || RegExMatch(name, "[\r\n]")
            || (rawSpecies != "" && species = "")
            throw Error("Invalid saved character.")
        encrypted := IniRead(DataFile, section, "Password", "")
        if encrypted != ""
        {
            ; Verify credentials now without persisting the decrypted value.
            password := ProtectPassword(encrypted, false)
            if StrLen(password) > 4096 || RegExMatch(password, "[\r\n]")
                throw Error("Saved password exceeds portable limits.")
            password := ""
        }
        IniWrite(name, settings, section, "Name")
        IniWrite(species, settings, section, "Species")
        IniWrite(encrypted, settings, section, "Password")
        for entry in [["Username", AppConfig.UsernameDelay], ["PasswordDelay", AppConfig.PasswordDelay],
            ["Load", AppConfig.LoadDelay]]
        {
            value := IniRead(DataFile, section, entry[1], entry[2])
            if !RegExMatch(value, "\A\d{1,3}\z") || Integer(value) < 1 || Integer(value) > 300
                throw Error("Invalid saved character timing.")
            IniWrite(value, settings, section, entry[1])
        }
        reconnect := IniRead(DataFile, section, "AutoReconnect", "0")
        if reconnect != "0" && reconnect != "1"
            throw Error("Invalid reconnect setting.")
        IniWrite(reconnect, settings, section, "AutoReconnect")
        rawPortrait := IniRead(DataFile, section, "PortraitFile", "")
        portrait := NormalizeCustomPortraitFile(rawPortrait)
        if rawPortrait != "" && portrait = ""
            throw Error("Unsupported custom portrait format.")
        if portrait != "" && !portraitCopies.Has(portrait)
        {
            if !ResourcePlainDirectory(portraitRoot)
                throw Error("Invalid custom portrait directory.")
            ResourceEnsureDirectory(payload "\portraits", false)
            source := portraitRoot "\" portrait
            digest := PortableBackupRegularFile(source, 10485760)
            portableName := InstallOriginalCharacterPortrait(source, payload "\portraits")
            if PortableBackupRegularFile(source, 10485760) != digest
                throw Error("Custom portrait changed during export.")
            portraitCopies[portrait] := portableName
        }
        IniWrite(portrait = "" ? "" : portraitCopies[portrait], settings, section, "PortraitFile")
    }
    for filename in PortableLauncherPreferenceFiles()
    {
        path := AppDataDirectory "\" filename
        if !FileExist(path)
            continue
        ResourceEnsureDirectory(payload "\preferences", false)
        PortableBackupCopy(path, payload "\preferences\" filename, 262144)
    }
    CaptureNativeTrainerBackup(payload)
    result := CapturePortableExtensionInventory(stage, payload)
    if LauncherSettingsIdentity(DataFile) != before
        throw Error("Settings changed during backup capture.")
    return result
}

; Stable identity: official verified package ID, otherwise exact script digest.
; The declared data family and file allowlist remain separate compatibility
; checks. Names chosen by the player are inventory labels, not identities.
PortableExtensionIdentity(folder, entry, kind)
{
    if kind != "Macro" || !ExtensionOwnedPackage(folder) || !ValidMacroEntry(folder, entry)
        return 0
    official := ReadOfficialPackageIdentity(folder)
    if IsObject(official)
    {
        if !OfficialPackageMatches(folder, official)
            return 0
        return {Kind: "Official", Value: official.Id, Revision: official.Revision}
    }
    path := folder "\" entry
    if !RegExMatch(digest := PortableBackupRegularFile(path), "\A[0-9a-f]{64}\z")
        return 0
    return {Kind: "Local", Value: digest, Revision: 0}
}

PortableExtensionKey(identity, family)
{
    ; Same SHA-256 as the UTF-8-RAW draft format, without a temporary file.
    text := identity.Kind "|" identity.Value "|" family
    bytes := Buffer(StrPut(text, "UTF-8"))
    StrPut(text, bytes, "UTF-8")
    algorithm := 0, hash := 0
    try
    {
        if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &algorithm, "WStr", "SHA256", "Ptr", 0, "UInt", 0, "Int")
            || DllCall("bcrypt\BCryptCreateHash", "Ptr", algorithm, "Ptr*", &hash, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt", 0, "UInt", 0, "Int")
            || DllCall("bcrypt\BCryptHashData", "Ptr", hash, "Ptr", bytes.Ptr, "UInt", bytes.Size - 1, "UInt", 0, "Int")
            throw Error("Could not identify portable extension.")
        digest := Buffer(32)
        if DllCall("bcrypt\BCryptFinishHash", "Ptr", hash, "Ptr", digest.Ptr, "UInt", digest.Size, "UInt", 0, "Int")
            throw Error("Could not identify portable extension.")
        result := ""
        Loop digest.Size
            result .= Format("{:02x}", NumGet(digest, A_Index - 1, "UChar"))
        return result
    }
    finally
    {
        if hash
            DllCall("bcrypt\BCryptDestroyHash", "Ptr", hash, "Int")
        if algorithm
            DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", algorithm, "UInt", 0, "Int")
    }
}

CapturePortableExtensionInventory(stage, payload)
{
    global MacroRoot, AppDataDirectory
    inventory := payload "\extension-inventory.ini"
    PortableBackupIni(inventory)
    IniWrite("1", inventory, "Inventory", "Version")
    count := 0, supported := 0, unsupported := 0, seen := Map()
    if FileExist(MacroRoot)
    {
        if !ResourcePlainDirectory(MacroRoot)
            throw Error("Unsafe installed extension directory.")
        Loop Files MacroRoot "\*", "D"
        {
            folder := A_LoopFileFullPath
            if IsMacroImportFolderName(A_LoopFileName)
                continue
            if InStr(A_LoopFileAttrib, "L")
                throw Error("Linked installed extension directory.")
            ; Match the existing extension inventory reader: directories
            ; without package registration are not installed extensions.
            if !FileExist(folder "\.tes3np-package.ini")
                continue
            if !ExtensionOwnedPackage(folder)
                throw Error("Unverified installed extension directory.")
            if ++count > 64
                throw Error("Too many installed extensions for a portable backup.")
            section := "Extension" count
            metadata := folder "\.tes3np-package.ini"
            name := IniRead(metadata, "Macro", "Name", "Extension")
            if StrLen(name) > 256 || RegExMatch(name, "[\r\n]")
                throw Error("Invalid extension label.")
            kind := IniRead(metadata, "Macro", "Kind", "Macro")
            entry := IniRead(metadata, "Macro", "Entry", "")
            IniWrite(name, inventory, section, "Name")
            IniWrite(kind, inventory, section, "Kind")
            identity := PortableExtensionIdentity(folder, entry, kind)
            if IsObject(identity)
            {
                IniWrite(identity.Kind, inventory, section, "IdentityKind")
                IniWrite(identity.Value, inventory, section, "Identity")
                IniWrite(identity.Revision, inventory, section, "Revision")
            }
            spec := kind = "Macro" ? ExtensionDataTransferSpec(folder) : 0
            if !IsObject(identity) || !IsObject(spec)
            {
                IniWrite("Unsupported", inventory, section, "Status")
                unsupported += 1
                continue
            }
            key := PortableExtensionKey(identity, spec.Family)
            if seen.Has(key)
                throw Error("Duplicate compatible installed extension identity.")
            seen[key] := section
            root := ExtensionDataDirectory(folder)
            if ExtensionWriterRecordsPending()
                throw Error("An extension writer is still running.")
            hashes := FileExist(root) ? ExtensionTransferFileHashes(root, spec.Names) : Map()
            if !hashes.Count && IsObject(spec.Legacy) && FileExist(spec.Legacy.Root)
            {
                root := spec.Legacy.Root
                hashes := ExtensionTransferFileHashes(root, spec.Legacy.Names)
            }
            IniWrite(spec.Family, inventory, section, "Family")
            IniWrite(key, inventory, section, "Key")
            IniWrite(hashes.Count ? "Data" : "NoData", inventory, section, "Status")
            supported += 1
            if !hashes.Count
                continue
            folderTarget := payload "\extensions\" key
            ResourceEnsureDirectory(payload "\extensions", false)
            ResourceEnsureDirectory(folderTarget, true)
            ResourceEnsureDirectory(folderTarget "\data", true)
            manifest := folderTarget "\metadata.ini"
            PortableBackupIni(manifest)
            IniWrite("1", manifest, "Data", "Protocol")
            IniWrite(identity.Kind, manifest, "Data", "IdentityKind")
            IniWrite(identity.Value, manifest, "Data", "Identity")
            IniWrite(spec.Family, manifest, "Data", "Family")
            names := ""
            for filename, digest in hashes
            {
                if PortableBackupCopy(root "\" filename, folderTarget "\data\" filename, 2097152) != digest
                    throw Error("Extension data changed during capture.")
                names .= (names = "" ? "" : "|") filename
            }
            IniWrite(names, manifest, "Data", "Files")
            if !ExtensionTransferHashesEqual(hashes, ExtensionTransferFileHashes(root, spec.Names))
                throw Error("Extension data changed during capture.")
        }
    }
    pendingRoot := AppDataDirectory "\portable-extension-data"
    if FileExist(pendingRoot)
    {
        if !ResourcePlainDirectory(pendingRoot)
            throw Error("Invalid pending extension data directory.")
        Loop Files pendingRoot "\*", "D"
        {
            key := A_LoopFileName, folder := A_LoopFileFullPath
            if !RegExMatch(key, "\A[0-9a-f]{64}\z") || InStr(A_LoopFileAttrib, "L")
                throw Error("Invalid pending extension record.")
            manifest := PortableReadDataManifest(folder)
            if PortableExtensionKey(manifest.Identity, manifest.Family) != key
                throw Error("Pending extension identity mismatch.")
            if seen.Has(key)
            {
                previous := payload "\extensions\" key
                if !DirExist(previous)
                {
                    ; Installed but has no data yet: retain the pending data.
                    section := seen[key]
                    IniWrite("Data", inventory, section, "Status")
                    CopyPortablePendingData(folder, payload, key, manifest)
                    continue
                }
                existing := PortableReadDataManifest(previous)
                if !ExtensionTransferHashesEqual(manifest.Hashes, existing.Hashes)
                    throw Error("Pending extension data conflicts with installed data. Restore or review the pending data before exporting.")
                continue
            }
            if ++count > 64
                throw Error("Too many installed or pending extensions.")
            section := "Extension" count
            IniWrite("Pending compatible extension", inventory, section, "Name")
            IniWrite("Macro", inventory, section, "Kind")
            IniWrite("Data", inventory, section, "Status")
            IniWrite(manifest.Identity.Kind, inventory, section, "IdentityKind")
            IniWrite(manifest.Identity.Value, inventory, section, "Identity")
            IniWrite("0", inventory, section, "Revision")
            IniWrite(manifest.Family, inventory, section, "Family")
            IniWrite(key, inventory, section, "Key")
            CopyPortablePendingData(folder, payload, key, manifest)
            seen[key] := section
            supported += 1
        }
    }
    IniWrite(count, inventory, "Inventory", "Count")
    return {Count: count, Supported: supported, Unsupported: unsupported}
}

; Strict semantic import boundary. Never install the extracted INI as-is:
; copy current local settings into a separate proposed file and write only
; recognized, validated portable values.
PortableRequireIniKeys(path, section, keys)
{
    expected := Map()
    for key in keys
        expected[key] := true
    seen := Map()
    contents := IniRead(path, section)
    for line in StrSplit(contents, "`n", "`r")
    {
        if line = ""
            continue
        split := InStr(line, "=")
        if !split
            throw Error("Malformed backup record.")
        key := SubStr(line, 1, split - 1)
        if !expected.Has(key) || seen.Has(key)
            throw Error("Unexpected backup record field.")
        seen[key] := true
    }
    if seen.Count != expected.Count
        throw Error("Incomplete backup record.")
}

PortableRequireIniSections(path, sections)
{
    expected := Map()
    for section in sections
        expected[section] := true
    actual := Map()
    for section in StrSplit(IniRead(path), "`n", "`r")
    {
        if section = ""
            continue
        if !expected.Has(section) || actual.Has(section)
            throw Error("Unexpected backup section.")
        actual[section] := true
    }
    if actual.Count != expected.Count
        throw Error("Incomplete backup sections.")
}

PortableReadInteger(path, section, key, minimum, maximum)
{
    value := IniRead(path, section, key, "")
    if !RegExMatch(value, "\A\d{1,6}\z") || Integer(value) < minimum || Integer(value) > maximum
        throw Error("Invalid saved numeric value.")
    return Integer(value)
}

PortableValidatePreference(section, key, value)
{
    if key = "Scale"
        return RegExMatch(value, "\A(?:Auto|50|60|70|80|90|100)\z")
    if key = "TextSize"
        return RegExMatch(value, "\A(?:Normal|Large|Extra Large)\z")
    return value = "0" || value = "1"
}

PortableValidatePreferenceFile(path, filename)
{
    PortableBackupRegularFile(path, 262144)
    if filename = "map-window-bounds.ini"
    {
        PortableRequireIniSections(path, ["Window"])
        PortableRequireIniKeys(path, "Window", ["Bounds"])
        value := IniRead(path, "Window", "Bounds", "")
        return value = "auto" || IsObject(ParseLauncherMapBounds(value))
    }
    value := Trim(FileRead(path, "UTF-8"))
    switch filename
    {
        case "chat-window-bounds.txt":
            return value = "auto" || IsObject(ParseLauncherMapBounds(value))
        case "chat-display-mode.txt":
            return RegExMatch(value, "\A(?:Automatic|Always Shown|Always Hidden)\z")
        case "game-updates-dismissed.txt":
            if !RegExMatch(value, "\A(?:open:)?(\d{1,20})\z", &match)
                return false
            digits := LTrim(match[1], "0")
            return StrLen(digits) < 20 || (StrLen(digits) = 20 && StrCompare(digits, "18446744073709551615") <= 0)
        case "game-updates-position.txt":
            parts := StrSplit(value, ",")
            if parts.Length != 2
                return false
            for part in parts
                if !RegExMatch(part, "i)\A[+-]?(?:\d{1,10}(?:\.\d{0,12})?|\.\d{1,12})(?:e[+-]?\d{1,2})?\z")
                    || Abs(Number(part)) > 1000000
                    return false
            return true
    }
    return false
}

PortableValidatePng(path)
{
    PortableBackupRegularFile(path)
    file := FileOpen(path, "r")
    if !IsObject(file)
        return false
    try
    {
        header := Buffer(24)
        if file.RawRead(header, 24) != 24
            return false
        ; Exact signature, first IHDR and bounded standard dimensions.
        if NumGet(header, 0, "UInt") != 0x474E5089 || NumGet(header, 4, "UInt") != 0x0A1A0A0D
            || NumGet(header, 8, "UInt") != 0x0D000000 || NumGet(header, 12, "UInt") != 0x52444849
            || NumGet(header, 16, "UInt") != 0x00020000 || NumGet(header, 20, "UInt") != 0x00020000
            return false
    }
    finally file.Close()
    return IsValidOriginalCharacterImage(path)
}

PortableDataFilename(name)
{
    return RegExMatch(name, "i)\A[a-z0-9][a-z0-9_.-]{0,79}\.(ini|json|txt|dat|cfg|csv)\z")
        && !RegExMatch(name, "i)^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)")
}

PortableReadDataManifest(folder)
{
    if !ResourcePlainDirectory(folder) || !ResourcePlainDirectory(folder "\data")
        throw Error("Invalid pending extension source.")
    path := folder "\metadata.ini"
    PortableBackupRegularFile(path, 262144)
    PortableRequireIniSections(path, ["Data"])
    PortableRequireIniKeys(path, "Data", ["Protocol", "IdentityKind", "Identity", "Family", "Files"])
    kind := IniRead(path, "Data", "IdentityKind", "")
    value := IniRead(path, "Data", "Identity", "")
    family := IniRead(path, "Data", "Family", "")
    if IniRead(path, "Data", "Protocol", "") != "1"
        || !RegExMatch(family, "\A[a-z][a-z0-9-]{0,47}\z")
        || !(kind = "Official" && OfficialExtensionIdValid(value)
            || kind = "Local" && RegExMatch(value, "\A[0-9a-f]{64}\z"))
        throw Error("Invalid portable extension identity.")
    names := StrSplit(IniRead(path, "Data", "Files", ""), "|")
    seen := Map()
    seen.CaseSense := "Off"
    if names.Length < 1 || names.Length > 8
        throw Error("Invalid portable extension file list.")
    for name in names
    {
        if !PortableDataFilename(name) || seen.Has(name)
            throw Error("Unexpected portable extension data filename.")
        seen[name] := true
    }
    hashes := ExtensionTransferFileHashes(folder "\data", names)
    if hashes.Count != names.Length
        throw Error("Incomplete portable extension data.")
    Loop Files folder "\data\*", "FD"
        if !seen.Has(A_LoopFileName) || RegExMatch(A_LoopFileAttrib, "[DL]")
            throw Error("Unexpected extension data attachment.")
    Loop Files folder "\*", "FD"
        if !(A_LoopFileName = "metadata.ini" || A_LoopFileName = "data")
            throw Error("Unexpected extension data record.")
    return {Identity: {Kind: kind, Value: value}, Family: family, Names: names, Hashes: hashes, Root: folder "\data"}
}

NormalizePortableLauncherRestore(stage)
{
    global DataFile, MaxCharacters, AppDataDirectory
    payload := stage "\payload", normalized := stage "\normalized"
    if !ResourcePlainDirectory(payload)
        throw Error("Invalid backup staging.")
    ResourceEnsureDirectory(normalized, true)
    source := payload "\settings.ini", target := normalized "\settings.ini"
    PortableBackupRegularFile(source)
    if IniRead(source, "Backup", "Version", "") != "2"
        throw Error("Unsupported launcher data backup.")
    count := PortableReadInteger(source, "Profiles", "Count", 0, MaxCharacters)
    selected := PortableReadInteger(source, "Profiles", "Selected", count ? 1 : 0, count)
    sections := ["Backup", "Profiles", "Launcher", "Accessibility", "Launch", "LocalIntent"]
    Loop count
        sections.Push("Character" A_Index)
    PortableRequireIniSections(source, sections)
    PortableRequireIniKeys(source, "Backup", ["Version"])
    PortableRequireIniKeys(source, "Profiles", ["Count", "Selected"])
    PortableRequireIniKeys(source, "Launcher", ["Scale", "HideFavoriteSwitchExplanation"])
    PortableRequireIniKeys(source, "Accessibility", ["TextSize", "EnhancedReadability", "ReduceMotion", "FollowWindows"])
    PortableRequireIniKeys(source, "Launch", ["AutoMaximizeGame"])
    PortableRequireIniKeys(source, "LocalIntent", ["ClientMode", "CustomExecutable", "MorrowindFolder", "ConfigFile", "DesktopShortcutChoice"])
    before := LauncherSettingsIdentity(DataFile)
    if before = "absent"
        PortableBackupIni(target)
    else
        PortableBackupCopy(DataFile, target)
    ; Preserve unrelated machine-local settings and existing installation state.
    ; Machine-specific paths in the archive are informational only.
    for entry in PortableLauncherPreferenceKeys()
    {
        value := IniRead(source, entry[1], entry[2], "")
        if !PortableValidatePreference(entry[1], entry[2], value)
            throw Error("Invalid portable launcher setting.")
        IniWrite(value, target, entry[1], entry[2])
    }
    Loop MaxCharacters
        try IniDelete(target, "Character" A_Index)
    IniWrite(count, target, "Profiles", "Count")
    IniWrite(selected, target, "Profiles", "Selected")
    portraits := Map()
    Loop count
    {
        section := "Character" A_Index
        PortableRequireIniKeys(source, section, ["Name", "Species", "Password", "Username", "PasswordDelay", "Load", "AutoReconnect", "PortraitFile"])
        name := IniRead(source, section, "Name", "")
        species := IniRead(source, section, "Species", "")
        if Trim(name) = "" || StrLen(name) > 256 || RegExMatch(name, "[\r\n]")
            || (species != "" && NormalizeCharacterSpecies(species) != species)
            throw Error("Invalid portable character.")
        encrypted := IniRead(source, section, "Password", "")
        if encrypted = "" || !RegExMatch(encrypted, "\A[0-9A-Fa-f]+\z")
            throw Error("Invalid restored credential.")
        password := ProtectPassword(encrypted, false)
        if StrLen(password) > 4096 || RegExMatch(password, "[\r\n]")
            throw Error("Invalid restored password.")
        password := ""
        IniWrite(name, target, section, "Name")
        IniWrite(species, target, section, "Species")
        IniWrite(encrypted, target, section, "Password")
        for key in ["Username", "PasswordDelay", "Load"]
            IniWrite(PortableReadInteger(source, section, key, 1, 300), target, section, key)
        IniWrite(PortableReadInteger(source, section, "AutoReconnect", 0, 1), target, section, "AutoReconnect")
        portrait := IniRead(source, section, "PortraitFile", "")
        if portrait != ""
        {
            if !RegExMatch(portrait, "\A[0-9a-f]{32}\.png\z")
                throw Error("Invalid portable portrait filename.")
            if !portraits.Has(portrait)
            {
                path := payload "\portraits\" portrait
                if !PortableValidatePng(path)
                    throw Error("Invalid portable portrait image.")
                ResourceEnsureDirectory(normalized "\portraits", false)
                portraits[portrait] := InstallOriginalCharacterPortrait(path, normalized "\portraits")
            }
        }
        IniWrite(portrait = "" ? "" : portraits[portrait], target, section, "PortraitFile")
    }
    if FileExist(payload "\portraits")
    {
        if !ResourcePlainDirectory(payload "\portraits")
            throw Error("Invalid portrait attachments.")
        Loop Files payload "\portraits\*", "FD"
            if !portraits.Has(A_LoopFileName) || RegExMatch(A_LoopFileAttrib, "[DL]")
                throw Error("Unreferenced portrait attachment.")
    }
    for filename in PortableLauncherPreferenceFiles()
    {
        path := payload "\preferences\" filename
        if FileExist(path)
        {
            if !PortableValidatePreferenceFile(path, filename)
                throw Error("Invalid portable window preference.")
            PortableBackupCopy(path, normalized "\" filename, 262144)
        }
    }
    ; Retain the old path choices for reference without activating an imported
    ; executable or granting an imported archive authority to modify a config.
    intent := normalized "\portable-local-intent.ini"
    PortableBackupIni(intent)
    for key in ["ClientMode", "CustomExecutable", "MorrowindFolder", "ConfigFile", "DesktopShortcutChoice"]
    {
        value := IniRead(source, "LocalIntent", key, "")
        if StrLen(value) > 32767 || RegExMatch(value, "[\r\n]")
            throw Error("Invalid machine-specific preference.")
        IniWrite(value, intent, "LocalIntent", key)
    }
    trainer := NormalizeNativeTrainerBackup(payload, normalized, AppDataDirectory)
    inventory := NormalizePortableExtensionRestore(stage, payload, normalized)
    if LauncherSettingsIdentity(DataFile) != before
        throw Error("Live launcher settings changed during restore preparation.")
    return {Count: count, Portraits: portraits.Count, Extensions: inventory.Count, Pending: inventory.Pending,
        Unsupported: inventory.Unsupported, Expected: before, Trainer: trainer}
}

NormalizePortableExtensionRestore(stage, payload, normalized)
{
    inventory := payload "\extension-inventory.ini"
    PortableBackupRegularFile(inventory, 262144)
    if IniRead(inventory, "Inventory", "Version", "") != "1"
        throw Error("Unsupported extension inventory.")
    count := PortableReadInteger(inventory, "Inventory", "Count", 0, 64)
    sections := ["Inventory"]
    seen := Map(), pending := 0, unsupported := 0
    Loop count
        sections.Push("Extension" A_Index)
    PortableRequireIniSections(inventory, sections)
    PortableRequireIniKeys(inventory, "Inventory", ["Version", "Count"])
    Loop count
    {
        section := "Extension" A_Index
        name := IniRead(inventory, section, "Name", "")
        kind := IniRead(inventory, section, "Kind", "")
        status := IniRead(inventory, section, "Status", "")
        if name = "" || StrLen(name) > 256 || RegExMatch(name, "[\r\n]")
            || !RegExMatch(kind, "\A(?:Macro|App)\z") || !RegExMatch(status, "\A(?:Unsupported|NoData|Data)\z")
            throw Error("Invalid extension inventory entry.")
        identityKind := IniRead(inventory, section, "IdentityKind", "")
        identityValue := IniRead(inventory, section, "Identity", "")
        keys := ["Name", "Kind", "Status"]
        if identityKind != "" || identityValue != ""
        {
            if !(identityKind = "Official" && OfficialExtensionIdValid(identityValue)
                || identityKind = "Local" && RegExMatch(identityValue, "\A[0-9a-f]{64}\z"))
                throw Error("Invalid extension inventory identity.")
            keys.Push("IdentityKind", "Identity", "Revision")
            revision := IniRead(inventory, section, "Revision", "")
            if revision != "0" && !OfficialRevisionValid(revision)
                throw Error("Invalid extension inventory revision.")
        }
        if status = "Unsupported"
        {
            PortableRequireIniKeys(inventory, section, keys)
            unsupported += 1
            continue
        }
        family := IniRead(inventory, section, "Family", "")
        key := IniRead(inventory, section, "Key", "")
        identity := {Kind: identityKind, Value: identityValue}
        if kind != "Macro" || identityKind = "" || !RegExMatch(family, "\A[a-z][a-z0-9-]{0,47}\z")
            || !RegExMatch(key, "\A[0-9a-f]{64}\z") || key != PortableExtensionKey(identity, family)
            || seen.Has(key)
            throw Error("Invalid extension inventory compatibility record.")
        keys.Push("Family", "Key")
        PortableRequireIniKeys(inventory, section, keys)
        seen[key] := status
        if status != "Data"
            continue
        source := payload "\extensions\" key
        manifest := PortableReadDataManifest(source)
        if manifest.Identity.Kind != identityKind || manifest.Identity.Value != identityValue || manifest.Family != family
            throw Error("Extension inventory and data identity differ.")
        ResourceEnsureDirectory(normalized "\portable-extension-data", false)
        target := normalized "\portable-extension-data\" key
        ResourceEnsureDirectory(target, true)
        ResourceEnsureDirectory(target "\data", true)
        PortableBackupCopy(source "\metadata.ini", target "\metadata.ini", 262144)
        for filename, digest in manifest.Hashes
            if PortableBackupCopy(manifest.Root "\" filename, target "\data\" filename, 2097152) != digest
                throw Error("Extension data attachment changed.")
        pending += 1
    }
    if FileExist(payload "\extensions")
    {
        if !ResourcePlainDirectory(payload "\extensions")
            throw Error("Invalid extension data attachments.")
        Loop Files payload "\extensions\*", "FD"
            if !seen.Has(A_LoopFileName) || seen[A_LoopFileName] != "Data"
                || !InStr(A_LoopFileAttrib, "D") || InStr(A_LoopFileAttrib, "L")
                throw Error("Unreferenced extension data attachment.")
    }
    PortableBackupCopy(inventory, normalized "\portable-extension-inventory.ini", 262144)
    return {Count: count, Pending: pending, Unsupported: unsupported}
}

CopyPortablePendingData(folder, payload, key, manifest)
{
    ResourceEnsureDirectory(payload "\extensions", false)
    target := payload "\extensions\" key
    ResourceEnsureDirectory(target, true)
    ResourceEnsureDirectory(target "\data", true)
    PortableBackupCopy(folder "\metadata.ini", target "\metadata.ini", 262144)
    for name, digest in manifest.Hashes
        if PortableBackupCopy(manifest.Root "\" name, target "\data\" name, 2097152) != digest
            throw Error("Pending extension data changed.")
}

PortablePendingExtensionSource(item, spec)
{
    global AppDataDirectory
    ; A data-transfer descriptor can lack an executable entry. In that case
    ; no exact portable identity can be established; retain normal peer/legacy
    ; transfer behavior without adopting any pending archive data.
    if !IsObject(item) || !IsObject(spec) || !item.HasOwnProp("Folder")
        || !item.HasOwnProp("Entry") || !item.HasOwnProp("Kind")
        return 0
    identity := PortableExtensionIdentity(item.Folder, item.Entry, item.Kind)
    if !IsObject(identity)
        return 0
    key := PortableExtensionKey(identity, spec.Family)
    parent := AppDataDirectory "\portable-extension-data"
    folder := parent "\" key
    if !FileExist(folder)
        return 0
    if !ResourcePlainDirectory(parent)
        throw Error("Invalid pending extension data directory.")
    manifest := PortableReadDataManifest(folder)
    if manifest.Identity.Kind != identity.Kind || manifest.Identity.Value != identity.Value || manifest.Family != spec.Family
        throw Error("Pending extension identity mismatch.")
    for name in manifest.Names
        if !spec.Allowed.Has(name)
            throw Error("Pending extension data requires a different compatible version.")
    return {Name: "Imported Launcher Data", Root: manifest.Root, Names: manifest.Names,
        Hashes: manifest.Hashes, Item: 0, PortableKey: key}
}

; A confirmed copy is archived outside the active pending namespace, not
; deleted. This prevents stale imported settings from being offered again
; after the user begins configuring the restored extension.
ArchiveAppliedPortableExtension(source)
{
    global AppDataDirectory
    key := source.PortableKey
    parent := AppDataDirectory "\portable-extension-data"
    folder := parent "\" key
    if !RegExMatch(key, "\A[0-9a-f]{64}\z") || source.Root != folder "\data"
        || !ResourcePlainDirectory(parent)
        throw Error("Invalid applied portable data.")
    current := PortableReadDataManifest(folder)
    if !ExtensionTransferHashesEqual(source.Hashes, current.Hashes)
        throw Error("Pending data changed after copying.")
    history := AppDataDirectory "\portable-extension-history"
    ResourceEnsureDirectory(history, false)
    target := history "\" key "-" NewLauncherFileId()
    if FileExist(target)
        throw Error("Unexpected portable data archive collision.")
    DirMove(folder, target)
    if !ResourcePlainDirectory(target) || FileExist(folder)
        throw Error("Could not retain applied backup data.")
}

PreparePendingPortableExtension(item, spec)
{
    global DataFile
    source := PortablePendingExtensionSource(item, spec)
    if !IsObject(source)
        return -1
    data := ExtensionDataDirectory(item.Folder)
    ; Different existing settings are never overwritten without explicit
    ; permission. Keeping current data retains the backup for manual copying.
    choices := [
        {Caption: "Restore Backup Data", Description: "Copy the saved settings from your launcher backup. Existing destination data is backed up.", Action: "restore"},
        {Caption: DirExist(data) ? "Keep Current Data" : "Start Fresh", Description: "Keep this imported backup available for a later manual copy.", Action: "keep"},
        {Caption: "Cancel", Description: "Do not run this extension.", Action: "cancel"}]
    choice := ShowNativeMacroLaunchChoices("Extension Data", "Imported launcher backup data matches " item.Name ".", choices, 620)
    if !IsObject(choice) || choice.Action = "cancel"
        return false
    if choice.Action = "keep"
    {
        ; Avoid silently discarding the import; user can still choose it
        ; through the existing Copy Existing Data control on later runs.
        if !ExtensionTransferTargetReady(item, true)
            return false
        ExtensionDataDirectory(item.Folder, true)
        item.PortableBackupDeclined := source.PortableKey
        return true
    }
    previous := Critical("On"), lease := 0
    try
    {
        lease := TryLauncherSettingsLease(DataFile)
        if !lease || !ExtensionTransferTargetReady(item, true) || !ExtensionTransferWritersStopped(item)
            throw Error("Stop other extension writers before restoring backup data.")
        currentSpec := ExtensionDataTransferSpec(item.Folder)
        current := PortablePendingExtensionSource(item, currentSpec)
        if !IsObject(current) || current.PortableKey != source.PortableKey
            || !ExtensionTransferHashesEqual(current.Hashes, source.Hashes)
            throw Error("Imported extension data changed before restoration.")
        CopyCompatibleExtensionData(item.Folder, source.Root, source.Names, source.Hashes)
        if !ExtensionTransferHashesEqual(source.Hashes, ExtensionTransferFileHashes(data, source.Names))
            throw Error("Restored extension data could not be verified.")
        ArchiveAppliedPortableExtension(source)
        return true
    }
    finally
    {
        if lease
            DllCall("CloseHandle", "Ptr", lease)
        Critical(previous)
    }
}

PortableBackupHostPath()
{
    path := A_ScriptDir "\chat-host\tes3np.ChatHost.exe"
    if !FileExist(path)
        throw Error("The launcher backup helper is not installed. Reinstall the complete launcher.")
    return path
}

RunPortableBackupHost(mode, stage, argument, owner)
{
    host := PortableBackupHostPath()
    return RunWait('"' host '" --launcher-backup ' mode ' "' stage '" "' argument '" ' owner.Hwnd,
        A_ScriptDir, "Hide")
}

PortableBackupWritersReady()
{
    global Client, TES3NPRecoveryQueue, GameSessionJournalPending
    return !Client.Enabled && !CountTES3NPGameClients() && !TES3NPRecoveryQueue.Count
        && !GameSessionJournalPending.Length && CanResetLauncherAppData(false)
}

; Source and import callbacks are intentionally serialized with the same
; settings lease used by game/extension starts and normal settings writers.
PortableLauncherDataAction(mode, settings, *)
{
    RunPortableLauncherDataAction(mode, settings)
}

PortableBackupImportKind(path, allowLegacy, count)
{
    if RegExMatch(path, "i)\.(?:zip|tes3npbackup)$")
        return "portable"
    SplitPath(path, &name)
    if name = "trainers-v1.txt"
        return "trainer"
    if allowLegacy && !count && RegExMatch(path, "i)\.ini$")
        return "legacy"
    return ""
}

RunPortableLauncherDataAction(mode, settings, allowLegacy := false)
{
    global DataFile, AppDataDirectory, LauncherDataResetting, LauncherResetSettingsLease, Profiles
    static busy := false
    if busy || LauncherDataResetting
        return
    settings.Opt("+OwnDialogs")
    if !PortableBackupWritersReady()
    {
        MsgBox("Close running games and extensions, and wait for launcher updates or other operations to finish.", "Launcher Data", "Icon!")
        return
    }
    try PortableBackupHostPath()
    catch as err
    {
        MsgBox(err.Message, "Launcher Data", "Icon!")
        return
    }
    filter := "Launcher or Trainer data (*.zip; *.tes3npbackup; *.ini; *.txt)"
    path := mode = "export"
        ? FileSelect("S16", "tes3np-backup-" FormatTime(, "yyyyMMdd"), "Export Launcher Data", "Launcher backup (*.zip; *.tes3npbackup)")
        : FileSelect(1, , "Import Launcher Data", filter)
    if path = ""
        return
    if mode = "import"
    {
        kind := PortableBackupImportKind(path, allowLegacy, Profiles.Length)
        SplitPath(path, &name)
        if kind = "trainer"
        {
            CTLauncherImportLegacyData(path, false)
            return
        }
        if name = "settings.ini" && GetFullPath(path) != GetFullPath(DataFile)
        {
            choice := MsgBox("Is this the original Character Trainer settings.ini? Choose Yes for a copy-only Trainer import, No to use the normal launcher backup import, or Cancel.", "Import Data", "YesNoCancel Icon?")
            if choice = "Cancel"
                return
            if choice = "Yes"
            {
                CTLauncherImportLegacyData(path, true)
                return
            }
        }
        if kind = "legacy"
        {
            ImportLauncherData(path)
            return
        }
        if kind != "portable"
        {
            MsgBox("Select a ZIP or protected launcher backup, trainers-v1.txt, or original Trainer settings.ini. Legacy launcher INI backups require an empty character list.", "Import Launcher Data", "Icon!")
            return
        }
    }
    stage := "", lease := 0, servicesStopped := false, completed := false, recoveryRequired := false, restartHash := ""
    previous := Critical("On")
    busy := true
    try
    {
        if !PortableBackupWritersReady()
            throw Error("A launcher operation is still active.")
        lease := TryLauncherSettingsLease(DataFile)
        if !lease
            throw Error("Launcher settings are busy.")
        LauncherResetSettingsLease := lease
        LauncherDataResetting := true
        servicesStopped := true
        if !DisposeLauncherMapPanel() || !StopEmbeddedInGameChat(true)
            || !WaitLauncherProfileWritersStopped(AppDataDirectory)
            || !PortableBackupWritersReady()
            throw Error("Launcher services or extension writers did not finish.")
        stage := CreatePortableBackupStage()
        if mode = "export"
        {
            captured := CapturePortableLauncherSnapshot(stage)
            if captured.Unsupported && MsgBox(captured.Unsupported " installed extension(s) do not declare compatible portable data. "
                . "Their names are included in the inventory, but their program files and unsupported data are not included. Continue?", "Export Launcher Data", "YesNo Icon!") != "Yes"
                return
            result := RunPortableBackupHost("export", stage, path, settings)
            if result = 0
                MsgBox("Launcher data exported. Keep your backup private and somewhere safe.", "Export Launcher Data", "Iconi")
            return
        }
        if RunPortableBackupHost("import", stage, path, settings) != 0
            return
        restored := NormalizePortableLauncherRestore(stage)
        warning := "This backup contains " restored.Count " character(s), " restored.Portraits " custom portrait(s), and "
            . restored.Pending " compatible extension data set(s)." Chr(10) Chr(10)
            . "Importing replaces your saved character list and portable launcher preferences. Present launcher-specific installation paths are kept. "
            . "Re-select any custom game or installation paths if needed; previous paths are saved for reference in portable-local-intent.ini in Launcher AppData." Chr(10) Chr(10)
            . "Extension programs are not installed by importing. Reinstall matching extensions and confirm their saved data when prompted."
        if IsObject(restored.Trainer)
            warning .= Chr(10) Chr(10) "This backup contains " restored.Trainer.Incoming.Profiles.Length
                . " trainer(s). Importing replaces your saved Trainer library and its global hotkeys."
        if restored.Unsupported
            warning .= Chr(10) Chr(10) restored.Unsupported " inventoried extension(s) have no supported portable data."
        warning .= Chr(10) Chr(10) "Import this data? TES3NP will restart automatically after a successful restore."
        if MsgBox(warning, "Import Launcher Data", "YesNo Icon!") != "Yes"
            return
        if !PortableBackupWritersReady() || !LauncherProfileWritersStopped(AppDataDirectory)
            || LauncherSettingsIdentity(DataFile) != restored.Expected
            || (IsObject(restored.Trainer) && !CTStorageSame(CTStorageLoad(), restored.Trainer.Before))
            throw Error("Launcher data changed before restoration.")
        ; If the helper dies after publishing any live file, its durable
        ; journal is recovered before the next launcher starts.
        proposedHash := LauncherSettingsIdentity(stage "\normalized\settings.ini")
        if !RegExMatch(proposedHash, "i)^[0-9a-f]{64}$")
            throw Error("The normalized settings could not be verified.")
        result := RunPortableBackupHost("apply", stage, restored.Expected, settings)
        if result != 0
        {
            recoveryRequired := FileExist(stage "\restore-journal.json") != ""
            if recoveryRequired
                throw Error("Restore requires recovery. TES3NP will close; reopen it to recover the original data.")
            return
        }
        if !FileExist(stage "\restore-committed") || !FileExist(stage "\restore-journal.json")
            || LauncherSettingsIdentity(DataFile) != proposedHash
            || (IsObject(restored.Trainer) && !CTStorageSame(CTStorageLoad(), restored.Trainer.Incoming))
        {
            recoveryRequired := true
            throw Error("The completion of the restore could not be verified. Reopen TES3NP to recover safely.")
        }
        completed := true
        ; Retire the journal first, only after the commit marker is confirmed.
        ; A crash during cleanup cannot make a completed restore roll back.
        FileDelete(stage "\restore-journal.json")
        restartHash := proposedHash
        MsgBox("Launcher data imported successfully. TES3NP will restart automatically.", "Import Launcher Data", "Iconi T2")
    }
    catch as err
    {
        if stage != "" && FileExist(stage "\restore-journal.json")
            recoveryRequired := true
        MsgBox(recoveryRequired
            ? "The restore requires recovery. TES3NP will close; reopen it to recover safely."
            : "The launcher data operation could not complete. No incomplete restore will be applied." Chr(10) Chr(10) err.Message, "Launcher Data", "Icon!")
    }
    finally
    {
        ; No normal writer cleanup while a restored file is installed or a
        ; durable recovery journal is pending. Keep leases until process exit.
        if completed || recoveryRequired
        {
            if completed && !recoveryRequired && stage != "" && !FileExist(stage "\restore-journal.json")
                try DeleteLauncherStagingTree(stage)
            ; Leave the modal callback before releasing the native painter/windows.
            ; Keep reset mode and both process-owned leases until exit; never
            ; resume normal writers against a restored or recovering profile.
            SetTimer(FinishPortableRestoreExit.Bind(completed && !recoveryRequired ? restartHash : ""), -50)
            Critical(previous)
        }
        else
        {
            if stage != "" && !FileExist(stage "\restore-journal.json")
                try DeleteLauncherStagingTree(stage)
            LauncherDataResetting := false
            LauncherResetSettingsLease := 0
            if lease
                DllCall("CloseHandle", "Ptr", lease)
            busy := false
            Critical(previous)
            if servicesStopped
                try StartEmbeddedInGameChat()
        }
    }
}

FinishPortableRestoreExit(restoreHash := "")
{
    global LauncherDataResetting, LauncherResetSettingsLease
    if !LauncherDataResetting || !LauncherResetSettingsLease
        return
    Critical("On")
    Thread("NoTimers", true)
    ; The regular OnExit deliberately skips cleanup in reset mode. Explicitly
    ; release native resources using the already-tested reset teardown instead
    ; of leaving live subclasses, timers and GDI+ objects to abrupt exit.
    try
    {
        DisposeLauncherResetPresentation()
        if restoreHash != ""
            StartLauncherRestoreRestart(restoreHash)
    }
    catch
        MsgBox(restoreHash != ""
            ? "Launcher data was imported, but TES3NP could not prepare its automatic restart. Please reopen TES3NP manually."
            : "TES3NP needs to close to finish the launcher data operation. Reopen it before making further changes.",
            "Launcher Data", "Icon!")
    ExitApp(0)
}

; Called before settings, profile, chat or extension startup. A live restore
; journal is never ignored; uncertain recovery blocks normal launcher work.
RecoverPortableLauncherRestores()
{
    global AppDataDirectory, DataFile, GameSessionJournalLease
    if !FileExist(AppDataDirectory)
        return true
    if !ResourcePlainDirectory(AppDataDirectory)
        return false
    stages := []
    Loop Files AppDataDirectory "\backup-stage-*", "D"
    {
        if !RegExMatch(A_LoopFileName, "\Abackup-stage-[0-9a-f]{32}\z") || InStr(A_LoopFileAttrib, "L")
            continue
        if FileExist(A_LoopFileFullPath "\restore-journal.json")
            stages.Push(A_LoopFileFullPath)
    }
    if !stages.Length
        return true
    if stages.Length != 1
        return false
    lease := 0, sessionLease := 0
    try
    {
        lease := TryLauncherSettingsLease(DataFile)
        sessionLease := GameSessionJournalLease ? GameSessionJournalLease : TryGameJournalLease(AppDataDirectory)
        if !lease || !sessionLease || !LauncherResetExtensionWritersStopped()
            || !WaitLauncherProfileWritersStopped(AppDataDirectory)
            return false
        host := PortableBackupHostPath()
        stage := stages[1]
        if RunWait('"' host '" --launcher-backup-recover "' stage '"', A_ScriptDir, "Hide") != 0
            || FileExist(stage "\restore-journal.json")
            return false
        try DeleteLauncherStagingTree(stage)
        return true
    }
    catch
        return false
    finally
    {
        if lease
            DllCall("CloseHandle", "Ptr", lease)
        if sessionLease && sessionLease != GameSessionJournalLease
            DllCall("CloseHandle", "Ptr", sessionLease)
    }
}
