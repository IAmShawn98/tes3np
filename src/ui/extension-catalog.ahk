; Official packages use the same Book and import lifecycle as local uploads.
global OfficialExtensionCatalog := {Entries: [], Loaded: false, Error: "", Job: 0,
    LastAttempt: 0, Open: false, Monitoring: false, Snapshot: "", Dirty: false,
    Queue: [], RecoveryPending: false, BlockedFolders: Map()}

OfficialRevisionValid(value)
{
    return RegExMatch(value, "\A[1-9][0-9]{0,9}\z") && Integer(value) <= 2147483647
}

OfficialRevisionNewer(current, offered)
{
    return OfficialRevisionValid(current) && OfficialRevisionValid(offered)
        && Integer(offered) > Integer(current)
}

OfficialExtensionCompatible(entry)
{
    global AppConfig
    try
    {
        current := ParseTes3npVersion(AppConfig.Version)
        required := ParseTes3npVersion(entry.MinimumLauncher)
        for index, number in current.Feature
            if number != required.Feature[index]
                return number > required.Feature[index]
        channels := Map("alpha", 1, "beta", 2, "live", 3)
        if current.Channel != required.Channel
            return channels[current.Channel] > channels[required.Channel]
        return current.Hotfix >= required.Hotfix
    }
    catch
        return false
}

OfficialExtensionIdValid(value)
{
    return RegExMatch(value, "\A[a-z][a-z0-9-]{0,47}\z")
}

OfficialExtensionFileValid(value)
{
    return RegExMatch(value, "\A[A-Za-z0-9][A-Za-z0-9_.-]{0,99}\z")
        && SubStr(value, -1) != "."
        && !RegExMatch(value, "i)\A(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)")
        && !RegExMatch(value, "i)\A(settings\.ini|trainers\.ini|trainers-v1\.txt)\z")
}

ReadOfficialFileInventory(path, prefix, count)
{
    if !RegExMatch(count, "\A[1-9][0-9]{0,2}\z") || Integer(count) > 500
        throw Error("Invalid extension file inventory.")
    files := [], seen := Map(), total := 0
    seen.CaseSense := "Off"
    Loop Integer(count)
    {
        section := prefix A_Index
        leaf := IniRead(path, section, "path", "")
        bytes := IniRead(path, section, "bytes", "")
        sha := IniRead(path, section, "sha256", "")
        if !OfficialExtensionFileValid(leaf) || seen.Has(leaf)
            || !RegExMatch(bytes, "\A(0|[1-9][0-9]{0,7})\z") || Integer(bytes) > 26214400
            || !RegExMatch(sha, "\A[0-9a-f]{64}\z")
            throw Error("Invalid extension file metadata.")
        total += Integer(bytes)
        if total > 52428800
            throw Error("Extension file inventory is too large.")
        seen[leaf] := true
        files.Push({Path: leaf, Bytes: Integer(bytes), Sha256: sha})
    }
    if !seen.Has("macro.ini")
        throw Error("Missing extension manifest.")
    return files
}

ReadOfficialExtensionIndex(path)
{
    if !FileExist(path) || InStr(FileExist(path), "L") || FileGetSize(path) > 4194304
        throw Error("Missing catalog.")
    if IniRead(path, "Catalog", "Schema", "") != "2"
        throw Error("Unsupported catalog schema.")
    count := IniRead(path, "Catalog", "Count", "")
    if !RegExMatch(count, "\A(0|[1-9][0-9]{0,2})\z") || Integer(count) > 200
        throw Error("Invalid catalog count.")
    entries := [], seen := Map()
    Loop Integer(count)
    {
        section := "Extension" A_Index
        id := IniRead(path, section, "id", "")
        revision := IniRead(path, section, "revision", "")
        name := IniRead(path, section, "name", "")
        description := IniRead(path, section, "description", "")
        minimum := IniRead(path, section, "minimumLauncher", "")
        sha := IniRead(path, section, "sha256", "")
        bytes := IniRead(path, section, "bytes", "")
        relative := IniRead(path, section, "path", "")
        if !OfficialExtensionIdValid(id) || seen.Has(id) || !OfficialRevisionValid(revision)
            || !NativeMacroPanelText(name, 100) || name = ""
            || !NativeMacroPanelText(description, 280) || description = ""
            || IniRead(path, section, "type", "") != "Macro"
            || IniRead(path, section, "protocol", "") != "1"
            || !RegExMatch(sha, "\A[0-9a-f]{64}\z")
            || !RegExMatch(bytes, "\A[1-9][0-9]{0,7}\z") || Integer(bytes) > 26214400
            || relative != "packages/" id "/" revision "/" id ".zip"
            throw Error("Invalid catalog entry.")
        ParseTes3npVersion(minimum)
        files := ReadOfficialFileInventory(path, section "File", IniRead(path, section, "FileCount", ""))
        entries.Push({Id: id, Name: name, Description: description, Revision: Integer(revision),
            MinimumLauncher: minimum, Sha256: sha, Bytes: Integer(bytes), Files: files})
        seen[id] := true
    }
    return entries
}

ReadOfficialPackageIdentity(folder)
{
    metadata := folder "\.tes3np-package.ini"
    try
    {
        if !IsPlainLauncherFolder(folder) || !FileExist(metadata)
            || InStr(FileExist(metadata), "L") || FileGetSize(metadata) > 262144
            return 0
        if IniRead(metadata, "Official", "Origin", "") != "CatalogV2"
            || IniRead(metadata, "Macro", "Kind", "Macro") != "Macro"
            return 0
        id := IniRead(metadata, "Official", "Id", "")
        revision := IniRead(metadata, "Official", "Revision", "")
        sha := IniRead(metadata, "Official", "Sha256", "")
        if !OfficialExtensionIdValid(id) || !OfficialRevisionValid(revision)
            || !RegExMatch(sha, "\A[0-9a-f]{64}\z")
            return 0
        files := ReadOfficialFileInventory(metadata, "OfficialFile", IniRead(metadata, "Official", "FileCount", ""))
        return {Id: id, Revision: Integer(revision), Sha256: sha, Files: files}
    }
    catch
        return 0
}

OfficialPackageMatches(folder, identity)
{
    if !IsObject(identity) || !IsPlainLauncherFolder(folder)
        return false
    try
    {
        for file in identity.Files
        {
            path := folder "\" file.Path
            attributes := FileExist(path)
            if attributes = "" || InStr(attributes, "L") || InStr(attributes, "D")
                || FileGetSize(path) != file.Bytes || SHA256File(path) != file.Sha256
                return false
        }
        return true
    }
    catch
        return false
}

FindOfficialExtension(id)
{
    global MacroItems
    found := 0
    for item in MacroItems
        if item.HasOwnProp("Official") && IsObject(item.Official) && item.Official.Id = id
        {
            if IsObject(found)
                return -1 ; ambiguous registration is never updated or installed again
            found := item
        }
    return found
}

FindOfficialCatalogEntry(id)
{
    global OfficialExtensionCatalog
    for entry in OfficialExtensionCatalog.Entries
        if entry.Id = id
            return entry
    return 0
}

HasOfficialExtensionUpdates()
{
    global OfficialExtensionCatalog, MacroItems
    if !OfficialExtensionCatalog.Loaded || OfficialExtensionCatalog.RecoveryPending
        return false
    for item in MacroItems
        if item.HasOwnProp("Official") && IsObject(item.Official)
        {
            entry := FindOfficialCatalogEntry(item.Official.Id)
            if IsObject(entry) && OfficialExtensionCompatible(entry)
                && OfficialRevisionNewer(item.Official.Revision, entry.Revision)
                && IsObject(FindOfficialExtension(entry.Id))
                return true
        }
    return false
}

StartOfficialCatalogWorker(mode, entry := 0, item := 0)
{
    if LegacyExtensionsRetired()
        throw Error("Extensions are retired.")
    global MacroRoot
    if !IsPlainLauncherFolder(MacroRoot)
        throw Error("Extension folder unavailable.")
    folder := MacroRoot "\import-" FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
    DirCreate(folder)
    try
    {
        helper := BundledWorkerPath("extension-catalog.ps1")
        if helper = ""
            throw Error("Bundled helper could not be verified. Restart TES3NP.")
        powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
        command := '"' powershell '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' helper '" -Mode ' mode ' -Destination "' folder '"'
        if IsObject(entry)
            command .= ' -Id "' entry.Id '" -Revision "' entry.Revision '" -Sha256 "' entry.Sha256 '"'
        worker := StartTrackedLauncherWorker(powershell, command, "", folder)
        worker.Folder := folder, worker.Started := A_TickCount
        worker.OfficialEntry := entry, worker.OfficialTarget := item
        return worker
    }
    catch
    {
        if !ExtensionWriterPending(folder)
            DeleteLauncherStagingTree(folder)
        throw
    }
}

StartOfficialCatalogMonitoring(*)
{
    if LegacyExtensionsRetired()
        return
    global OfficialExtensionCatalog
    if A_Args.Length && RegExMatch(A_Args[1], "^--check")
        return
    if OfficialExtensionCatalog.Monitoring
        return
    OfficialExtensionCatalog.Monitoring := true
    SetTimer(RequestOfficialCatalogRefresh, 60000)
    RequestOfficialCatalogRefresh()
}

OpenOfficialCatalog()
{
    if LegacyExtensionsRetired()
        return
    global OfficialExtensionCatalog
    if A_Args.Length && RegExMatch(A_Args[1], "^--check")
        return
    OfficialExtensionCatalog.Open := true
    StartOfficialCatalogMonitoring()
    RefreshOfficialCatalogWhenSafe()
    RequestOfficialCatalogRefresh()
}

CloseOfficialCatalog()
{
    global OfficialExtensionCatalog
    OfficialExtensionCatalog.Open := false
    ; Closing the book pauses presentation, not monitoring.
    SetTimer(RefreshOfficialCatalogWhenSafe, 0)
}

RequestOfficialCatalogRefresh(force := false)
{
    if LegacyExtensionsRetired()
        return
    global OfficialExtensionCatalog, MacroRoot, AppDataDirectory, MacroImport, LauncherDataResetting
    state := OfficialExtensionCatalog
    if !state.HasOwnProp("Monitoring") || !state.Monitoring || IsObject(state.Job)
        || IsObject(MacroImport) || LauncherDataResetting
        return
    ; Allow for timer granularity so a one-minute tick is not skipped just
    ; because the prior request began a few milliseconds after the timer.
    if !force && state.LastAttempt && A_TickCount - state.LastAttempt < 55000
        return
    state.LastAttempt := A_TickCount
    try
    {
        if !FileExist(MacroRoot) && IsPlainLauncherFolder(AppDataDirectory)
            DirCreate(MacroRoot)
        state.Job := StartOfficialCatalogWorker("Catalog")
        SetTimer(CheckOfficialCatalogWorker, 200)
    }
    catch
    {
        SetOfficialCatalogFailure(state)
        RefreshOfficialCatalogWhenSafe()
    }
}

; Unchanged validated snapshots preserve their entry objects and row identity.
ApplyOfficialCatalogSnapshot(state, entries, snapshot)
{
    changed := !state.Loaded || !(state.Snapshot == snapshot)
    if changed
    {
        state.Entries := entries
        state.Snapshot := snapshot
    }
    if changed || state.Error != ""
        state.Dirty := true
    state.Loaded := true
    state.Error := ""
}

SetOfficialCatalogFailure(state)
{
    message := state.Loaded ? "Catalog refresh failed; showing the last loaded catalog."
        : "Could not load official extensions. Please try again later."
    if state.Error != message
    {
        state.Error := message
        state.Dirty := true
    }
}

CheckOfficialCatalogWorker()
{
    global OfficialExtensionCatalog
    state := OfficialExtensionCatalog
    if !IsObject(state.Job)
        return
    pending := state.Job
    running := GameProcessWaitState(pending.ProcessHandle) != "exited"
        || (pending.HasOwnProp("StopPending") && pending.StopPending)
    if running && A_TickCount - pending.Started < 120000
        return
    SetTimer(CheckOfficialCatalogWorker, 0)
    closed := false
    try
    {
        closed := StopMacroImportWorker(pending)
        if !closed
        {
            pending.StopPending := true
            SetTimer(CheckOfficialCatalogWorker, 1000)
            return
        }
        if running || !FileExist(pending.Folder "\.import-success")
            || FileExist(pending.Folder "\.import-error")
            throw Error("Catalog unavailable.")
        path := pending.Folder "\catalog.ini"
        entries := ReadOfficialExtensionIndex(path)
        ApplyOfficialCatalogSnapshot(state, entries, FileRead(path, "UTF-16"))
    }
    catch
        SetOfficialCatalogFailure(state)
    finally
    {
        if closed
        {
            DeleteLauncherStagingTree(pending.Folder)
            state.Job := 0
            RefreshOfficialCatalogWhenSafe()
        }
    }
}

; Do not disturb editing, mouse capture, modal dialogs or transactions.
RefreshOfficialCatalogWhenSafe(*)
{
    global OfficialExtensionCatalog, CharacterPage, MacroList, MacroNameEdit, MacroImport
    global PressedButton, InterfaceUpdating, LaunchSettingsHeading
    state := OfficialExtensionCatalog
    if !state.Open || !state.Dirty || !IsObject(CharacterPage) || !IsObject(MacroList)
        return
    if PressedButton || InterfaceUpdating || IsObject(MacroImport)
        || (IsObject(MacroNameEdit) && IsObject(MacroNameEdit.EditingItem))
        || LaunchSettingsHeading.Visible
        || !DllCall("user32\IsWindowVisible", "Ptr", CharacterPage.Hwnd, "Int")
        || !DllCall("user32\IsWindowEnabled", "Ptr", CharacterPage.Hwnd, "Int")
    {
        SetTimer(RefreshOfficialCatalogWhenSafe, -250)
        return
    }
    state.Dirty := false
    RefreshMacroButtons()
}

CleanupOfficialCatalog()
{
    global OfficialExtensionCatalog
    CloseOfficialCatalog()
    OfficialExtensionCatalog.Monitoring := false
    SetTimer(StartOfficialCatalogMonitoring, 0)
    SetTimer(RequestOfficialCatalogRefresh, 0)
    SetTimer(CheckOfficialCatalogWorker, 0)
    if IsObject(OfficialExtensionCatalog.Job)
    {
        pending := OfficialExtensionCatalog.Job
        try
            if StopMacroImportWorker(pending)
                DeleteLauncherStagingTree(pending.Folder)
        OfficialExtensionCatalog.Job := 0
    }
    OfficialExtensionCatalog.Queue := []
}

BuildExtensionSearch(page, callback)
{
    global LauncherMorrowindFont
    SetAccessibleTextFont(page, "s11 Norm c382314", LauncherMorrowindFont)
    search := page.Add("Edit", "x525 y185 w355 h28 Hidden Limit100 -Multi BackgroundE2CEA2 c382314 -E0x200 -Border")
    PrepareBookSearchEdit(page, search)
    search.OnEvent("Change", callback)
    DllCall("SendMessageW", "Ptr", search.Hwnd, "UInt", 0x1501, "Ptr", 1, "WStr", "Search extensions...")
    return search
}

BuildOfficialCatalogControls(page)
{
    global LauncherMorrowindFont, ButtonFaces
    page.ExtensionBrowseActive := false
    page.ExtensionTabs := [
        AddStyledButton(page, 525, 144, 175, 29, "Installed Extensions", SwitchOfficialCatalogTab.Bind(false)),
        AddStyledButton(page, 705, 144, 175, 29, "Extension Browser", SwitchOfficialCatalogTab.Bind(true))]
    page.InstalledExtensionSearch := BuildExtensionSearch(page, InstalledExtensionSearchChanged)
    search := BuildExtensionSearch(page, OfficialCatalogSearchChanged)
    controls := [search], rows := []
    Loop 4
    {
        position := A_Index
        y := 225 + (position - 1) * 70
        SetAccessibleTextFont(page, "s12 Bold c241408", LauncherMorrowindFont)
        name := AddBookLabel(page, 525, y, 355, 22, "")
        ButtonFaces[name.Hwnd].UseControlPosition := true
        SetAccessibleTextFont(page, "s11 Norm c241408", LauncherMorrowindFont)
        description := page.Add("Text", "x525 y" (y + 25) " w355 h38 BackgroundTrans +Wrap +0x80", "")
        tail := page.Add("Text", "x525 y" (y + 25) " w355 h20 BackgroundTrans +0x80", "")
        SetAccessibleTextFont(page, "s11 Underline c72502D", LauncherMorrowindFont)
        details := page.Add("Text", "x525 y" (y + 25) " w90 h20 BackgroundTrans +0x100 +0x80", "Show more")
        details.OnEvent("Click", ToggleOfficialCatalogDescription.Bind(position))
        SetAccessibleTextFont(page, "s11 Norm c241408", LauncherMorrowindFont)
        action := AddStyledButton(page, 525, y + 66, 130, 24, "Install", ActivateOfficialCatalogRow.Bind(position))
        importData := AddStyledButton(page, 665, y + 66, 210, 24, "Import Existing Data", ActivateOfficialCatalogDataImport.Bind(position))
        ButtonFaces[action.Hwnd].DeferredAction := true
        ButtonFaces[importData.Hwnd].DeferredAction := true
        rows.Push({Name: name, Description: description, Tail: tail, Details: details, Action: action, ImportData: importData, Entry: 0})
        controls.Push(name, description, tail, details, action, importData)
    }
    previous := AddStyledButton(page, 525, 400, 105, 30, "Previous", ChangeOfficialCatalogPage.Bind(-1))
    next := AddStyledButton(page, 775, 400, 105, 30, "Next", ChangeOfficialCatalogPage.Bind(1))
    SetAccessibleTextFont(page, "s12 Norm c241408", LauncherMorrowindFont)
    caption := page.Add("Text", "x632 y400 w141 h30 Center BackgroundTrans", "")
    feedback := page.Add("Text", "x525 y443 w355 h38 BackgroundTrans +Wrap", "")
    page.CatalogView := {Search: search, Rows: rows, Previous: previous, Next: next,
        Page: caption, Feedback: feedback, Offset: 0, Slots: 1, Expanded: Map(), DescriptionCache: Map(), DescriptionKey: ""}
    controls.Push(previous, next, caption, feedback)
    page.CatalogControls := controls
    for control in page.CatalogControls
        control.Visible := false
}

PositionExtensionSearch(search, y)
{
    scale := GetCharacterBookScale()
    extent := MeasureAccessibleSingleLineText(search, "Search extensions...")
    height := Max(28, Ceil((extent.Height + BookS(8)) / scale))
    MoveMacroTextIfChanged(search, BookS(525), BookS(y), BookS(355), BookS(height))
    if !search.Visible
    {
        search.Visible := true
        DllCall("RedrawWindow", "Ptr", search.Hwnd, "Ptr", 0, "Ptr", 0, "UInt", 0x501)
    }
    return y + height + 15
}

PositionInstalledExtensionSearch(page, y)
{
    return page.HasOwnProp("InstalledExtensionSearch")
        ? PositionExtensionSearch(page.InstalledExtensionSearch, y) : y
}

InstalledExtensionSearchChanged(*)
{
    global CharacterPage, MacroScrollOffset, MacroNameEdit
    if !IsObject(CharacterPage) || !CharacterPage.HasOwnProp("InstalledExtensionSearch")
        || CharacterPage.ExtensionBrowseActive
        || (IsSet(MacroNameEdit) && IsObject(MacroNameEdit)
            && MacroNameEdit.HasOwnProp("EditingItem") && IsObject(MacroNameEdit.EditingItem))
        return
    MacroScrollOffset := 0
    RefreshMacroButtons()
}

SetOfficialCatalogTabs(page, browse)
{
    global ButtonFaces
    if !page.HasOwnProp("ExtensionTabs")
        return
    for index, button in page.ExtensionTabs
    {
        checked := index = (browse ? 2 : 1)
        face := ButtonFaces[button.Hwnd]
        if !face.HasOwnProp("MacroSelected") || face.MacroSelected != checked
        {
            face.MacroSelected := checked
            DllCall("InvalidateRect", "Ptr", button.Hwnd, "Ptr", 0, "Int", 0)
        }
        button.Visible := true
    }
}

HideOfficialCatalogControls(page)
{
    if !IsObject(page) || !page.HasOwnProp("ExtensionTabs")
        return
    for control in page.ExtensionTabs
        control.Visible := false
    page.InstalledExtensionSearch.Visible := false
    for control in page.CatalogControls
        control.Visible := false
}

ResetOfficialCatalogTab(page)
{
    if !page.HasOwnProp("ExtensionTabs")
        return
    page.ExtensionBrowseActive := false
    page.CatalogView.Offset := 0
    for control in page.CatalogControls
        control.Visible := false
    SetOfficialCatalogTabs(page, false)
}

PositionOfficialCatalogTabs(page, copyY, copyHeight)
{
    if !page.HasOwnProp("ExtensionTabs")
        return 0
    y := Max(copyY + Ceil(copyHeight / GetCharacterBookScale()) + 10, CharacterBookAlignedActionY(page))
    first := BookActionMetrics(page.ExtensionTabs[1], "Installed Extensions", 175, 29)
    second := BookActionMetrics(page.ExtensionTabs[2], "Extension Browser", 175, 29)
    if first.Width + second.Width + 5 <= 355
    {
        height := Max(first.Height, second.Height)
        MoveMeasuredBookAction(page.ExtensionTabs[1], 525, y, 175, height)
        MoveMeasuredBookAction(page.ExtensionTabs[2], 705, y, 175, height)
        return y + height + 12
    }
    ; The approved normal view is side-by-side. Preserve legibility at
    ; unusually large text sizes rather than clipping either caption.
    MoveMeasuredBookAction(page.ExtensionTabs[1], 525, y, 355, first.Height)
    y += first.Height + 5
    MoveMeasuredBookAction(page.ExtensionTabs[2], 525, y, 355, second.Height)
    return y + second.Height + 12
}

SwitchOfficialCatalogTab(browse, *)
{
    global CharacterPage, MacroBookControls, MacroList, MacroNameEdit, OfficialExtensionCatalog
    if !IsObject(CharacterPage) || !CharacterPage.HasOwnProp("ExtensionTabs")
        || CharacterPage.ExtensionBrowseActive = browse
        return
    if IsObject(MacroNameEdit.EditingItem)
        return
    BeginInterfaceUpdate(CharacterPage)
    try
    {
        CharacterPage.ExtensionBrowseActive := browse
        SetOfficialCatalogTabs(CharacterPage, browse)
        if browse
        {
            for index, control in MacroBookControls
                if index > 2
                    control.Visible := false
            MacroNameEdit.Visible := false
            CharacterPage.InstalledExtensionSearch.Visible := false
            RefreshOfficialCatalogView()
        }
        else
        {
            for control in CharacterPage.CatalogControls
                control.Visible := false
            for index, control in MacroBookControls
                if control != MacroList && control != CharacterPage.MacroUpdateButton
                    control.Visible := true
            MacroList.Visible := false
            RefreshMacroButtons()
        }
    }
    finally EndInterfaceUpdate()
    if browse
        RequestOfficialCatalogRefresh(!OfficialExtensionCatalog.Loaded && !IsObject(OfficialExtensionCatalog.Job))
}

OfficialCatalogSearchChanged(*)
{
    global CharacterPage
    if IsObject(CharacterPage) && CharacterPage.HasOwnProp("CatalogView")
        && CharacterPage.ExtensionBrowseActive
    {
        CharacterPage.CatalogView.Offset := 0
        RefreshOfficialCatalogView()
    }
}

FilterOfficialCatalog(entries, query)
{
    matches := [], words := StrSplit(Trim(RegExReplace(StrLower(query), "\s+", " ")), " ")
    for entry in entries
    {
        haystack := StrLower(entry.Name " " entry.Description " macro " entry.Id)
        matched := true
        for word in words
            if word != "" && !InStr(haystack, word)
            {
                matched := false
                break
            }
        if matched
            matches.Push(entry)
    }
    return matches
}

ChangeOfficialCatalogPage(delta, *)
{
    global CharacterPage, OfficialExtensionCatalog
    if !IsObject(CharacterPage) || !CharacterPage.HasOwnProp("CatalogView")
        || !CharacterPage.ExtensionBrowseActive
        return
    view := CharacterPage.CatalogView
    count := FilterOfficialCatalog(OfficialExtensionCatalog.Entries, view.Search.Value).Length
    plan := GetMacroPagePlan(count, view.Slots, view.Offset)
    next := Max(1, Min(plan.Total, plan.Number + delta))
    view.Offset := (next - 1) * view.Slots
    RefreshOfficialCatalogView()
}

OfficialCatalogRowAction(entry)
{
    global OfficialExtensionCatalog, MacroImport
    item := FindOfficialExtension(entry.Id)
    busy := IsObject(MacroImport) || OfficialExtensionCatalog.RecoveryPending
    if IsObject(item)
        return {Caption: "Uninstall", Enabled: !busy && !MacroProcessMayBeLive(item)
            && !(item.HasOwnProp("Launching") && item.Launching)
            && !OfficialExtensionRecoveryBlocked(item.Folder), Item: item}
    if item
        return {Caption: "Uninstall", Enabled: false, Item: 0}
    return {Caption: "Install", Enabled: !busy && OfficialExtensionCompatible(entry), Item: 0}
}

; Character cap is a default, not a fixed pixel layout. Wrap explicitly
; using the native font metrics so the subtle text link follows the last
; rendered line, without consuming a separate action-button row.
OfficialCatalogDescriptionText(description, expanded)
{
    if StrLen(description) <= 105
        return {Text: description, Link: ""}
    if expanded
        return {Text: description, Link: "Show less"}
    prefix := SubStr(description, 1, 105)
    if SubStr(description, 106, 1) != " "
        prefix := RegExReplace(prefix, "\s+\S*$", "")
    if StrLen(prefix) < 40
        prefix := SubStr(description, 1, 105)
    return {Text: RTrim(prefix) "...", Link: "Show more"}
}

PlanOfficialCatalogDescription(sample, text, link, scale)
{
    width := BookS(351)
    lines := [], line := ""
    for word in StrSplit(text, " ")
    {
        candidate := line = "" ? word : line " " word
        if line != "" && MeasureAccessibleSingleLineText(sample.Description, candidate).Width > width
        {
            lines.Push(line)
            line := word
        }
        else
            line := candidate
        ; Split oversized tokens at grapheme boundaries, not UTF-16 halves.
        if line != "" && MeasureAccessibleSingleLineText(sample.Description, line).Width > width
        {
            pieces := StrSplit(PrepareAccessibleBookName(sample.Description, line, width), Chr(10))
            for index, piece in pieces
                if index < pieces.Length
                    lines.Push(piece)
            line := pieces[pieces.Length]
        }
    }
    if line != "" || !lines.Length
        lines.Push(line)
    body := ""
    for value in lines
        body .= (body = "" ? "" : Chr(10)) value
    lineH := Max(1, MeasureAccessibleWrappedText(sample.Description, "Ag", width))
    bodyH := Max(lineH, MeasureAccessibleWrappedText(sample.Description, body, width))
    linkX := 0, linkY := 0, linkW := 0, linkH := 0
    tail := "", tailW := 0, tailH := 0
    bodyH += BookS(2)
    if link != ""
    {
        metric := MeasureAccessibleSingleLineText(sample.Details, link)
        linkW := metric.Width + BookS(4), linkH := Max(lineH, metric.Height) + BookS(2)
        tailW := MeasureAccessibleSingleLineText(sample.Tail, lines[lines.Length]).Width + BookS(2)
        linkX := tailW + BookS(3)
        if linkX + linkW <= width
        {
            ; The last line and its link have disjoint native rectangles.
            tail := lines.Pop()
            body := ""
            for value in lines
                body .= (body = "" ? "" : Chr(10)) value
            bodyH := body = "" ? 0 : MeasureAccessibleWrappedText(sample.Description, body, width)
            tailH := lineH + BookS(2)
            linkY := bodyH
        }
        else
            linkX := 0, linkY := bodyH, tailW := 0
    }
    return {Text: body, Tail: tail, TailWidth: tailW, TailHeight: tailH,
        Link: link, BodyHeight: bodyH, LinkX: linkX, LinkY: linkY, LinkWidth: linkW, LinkHeight: linkH,
        Height: Max(20, Ceil((Max(bodyH, linkY + Max(linkH, tailH)) + BookS(4)) / scale))}
}

ToggleOfficialCatalogDescription(position, *)
{
    global CharacterPage, OfficialExtensionCatalog, LaunchSettingsHeading
    if !IsObject(CharacterPage) || !CharacterPage.HasOwnProp("CatalogView")
        || !CharacterPage.ExtensionBrowseActive || LaunchSettingsHeading.Visible
        return
    view := CharacterPage.CatalogView
    if position < 1 || position > view.Rows.Length
        return
    row := view.Rows[position], entry := row.Entry
    if !row.Details.Visible || !IsObject(entry) || FindOfficialCatalogEntry(entry.Id) != entry
        return
    for candidate in FilterOfficialCatalog(OfficialExtensionCatalog.Entries, view.Search.Value)
        if candidate = entry
        {
            view.Expanded[entry.Id] := !view.Expanded.Get(entry.Id, false)
            ; Keep the clicked entry in view even if expansion reduces slots.
            view.FocusEntry := entry.Id
            RefreshOfficialCatalogView()
            return
        }
}

ActivateOfficialCatalogDataImport(position, *)
{
    global CharacterPage, OfficialExtensionCatalog, LaunchSettingsHeading
    if !IsObject(CharacterPage) || !CharacterPage.HasOwnProp("CatalogView")
        || !CharacterPage.ExtensionBrowseActive || LaunchSettingsHeading.Visible
        return
    view := CharacterPage.CatalogView
    if position < 1 || position > view.Rows.Length
        return
    row := view.Rows[position], entry := row.Entry
    if !row.ImportData.Visible || !row.ImportData.Enabled || !IsObject(entry)
        || FindOfficialCatalogEntry(entry.Id) != entry
        return
    for candidate in FilterOfficialCatalog(OfficialExtensionCatalog.Entries, view.Search.Value)
        if candidate = entry
        {
            action := OfficialCatalogRowAction(entry)
            if action.Enabled && IsObject(action.Item) && ExtensionDataTransferSupported(action.Item)
            {
                try RequestExtensionDataTransfer(action.Item)
                catch
                    MsgBox("Existing data could not be imported safely. Original source files were not modified.", "Extension Data", "Icon!")
                RefreshOfficialCatalogView()
            }
            return
        }
}

RefreshOfficialCatalogView()
{
    global CharacterPage, MacroBookControls, OfficialExtensionCatalog, MacroImport, LaunchSettingsHeading, ButtonFaces, AccessibilityTextSize
    if !IsObject(CharacterPage) || !CharacterPage.HasOwnProp("CatalogView")
        || !CharacterPage.ExtensionBrowseActive || LaunchSettingsHeading.Visible
        return
    page := CharacterPage, view := page.CatalogView, state := OfficialExtensionCatalog
    page.InstalledExtensionSearch.Visible := false
    explanation := MacroBookControls[2]
    copyY := BookHeadingCopyY(MacroBookControls[1], 525, 355, 30, 80)
    scale := GetCharacterBookScale()
    copyHeight := Max(BookS(48), MeasureAccessibleWrappedText(explanation, explanation.Text, BookS(351)) + BookS(4))
    MoveMacroTextIfChanged(explanation, BookS(525), BookS(copyY), BookS(355), copyHeight)
    y := PositionExtensionSearch(view.Search, PositionOfficialCatalogTabs(page, copyY, copyHeight))
    results := FilterOfficialCatalog(state.Entries, view.Search.Value)
    message := IsObject(MacroImport) && MacroImport.HasOwnProp("OfficialEntry") ? "Downloading and checking extension package..."
        : state.Error != "" ? state.Error
        : !state.Loaded ? "Loading official extensions..."
        : !results.Length ? "No extensions found." : ""
    if state.RecoveryPending
        message := "An interrupted extension update requires recovery before another installation."
    if view.Feedback.Text != message
        view.Feedback.Text := message
    feedbackH := message = "" ? 0 : Max(30, Ceil((MeasureAccessibleWrappedText(view.Feedback, message, BookS(351)) + BookS(4)) / scale))
    sample := view.Rows[1]
    nameH := Max(22, Ceil((MeasureAccessibleSingleLineText(sample.Name, "Ag").Height + BookS(4)) / scale))
    installMetric := BookActionMetrics(sample.Action, "Install", 130, 24)
    uninstallMetric := BookActionMetrics(sample.Action, "Uninstall", 130, 24)
    actionH := Max(installMetric.Height, uninstallMetric.Height)
    actionW := Min(355, Max(installMetric.Width, uninstallMetric.Width))
    importMetric := BookActionMetrics(sample.ImportData, "Import Existing Data", 210, 24)
    importW := Min(355, importMetric.Width)
    importH := importMetric.Height
    stackImport := actionW + importW + 10 > 355
    navH := Max(BookActionMetrics(view.Previous, "Previous", 105, 30).Height,
        BookActionMetrics(view.Next, "Next", 105, 30).Height,
        Ceil((MeasureAccessibleWrappedText(view.Page, "Page " Max(1, results.Length) " of " Max(1, results.Length), BookS(137)) + BookS(4)) / scale))
    ; Measure every possible page so navigation does not jump on a long description.
    heights := [], descriptions := [], actions := [], actionHeights := []
    cacheKey := scale "|" AccessibilityTextSize "|" A_ScreenDPI "|"
        . DllCall("SendMessageW", "Ptr", sample.Description.Hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
    if view.DescriptionKey != cacheKey
        view.DescriptionCache := Map(), view.DescriptionKey := cacheKey
    for entry in results
    {
        action := OfficialCatalogRowAction(entry)
        action.Import := IsObject(action.Item) && ExtensionDataTransferSupported(action.Item)
        actions.Push(action)
        actionHeights.Push(!action.Import ? actionH : stackImport ? actionH + 7 + importH : Max(actionH, importH))
        description := entry.Description
        if !FindOfficialExtension(entry.Id) && !OfficialExtensionCompatible(entry)
            description := "(Requires launcher " entry.MinimumLauncher ".) " description
        content := OfficialCatalogDescriptionText(description, view.Expanded.Get(entry.Id, false))
        key := content.Text "|" content.Link
        if !view.DescriptionCache.Has(key)
        {
            if view.DescriptionCache.Count >= 800
                view.DescriptionCache := Map()
            view.DescriptionCache[key] := PlanOfficialCatalogDescription(sample, content.Text, content.Link, scale)
        }
        layout := view.DescriptionCache[key]
        descriptions.Push(layout)
        heights.Push(layout.Height)
    }
    slots := 0
    Loop view.Rows.Length
    {
        candidate := view.Rows.Length - A_Index + 1
        maxHeight := 0, currentHeight := 0
        for index, height in heights
        {
            currentHeight += nameH + 3 + height + 7 + actionHeights[index] + 12
            if Mod(index, candidate) = 0 || index = heights.Length
            {
                maxHeight := Max(maxHeight, currentHeight)
                currentHeight := 0
            }
        }
        required := y + maxHeight + (results.Length > candidate ? navH + 8 : 0) + feedbackH
        if SetCharacterBookLayoutExtra("Macros", Max(0, required - 490))
        {
            slots := candidate
            break
        }
    }
    if !slots
    {
        for row in view.Rows
        {
            row.Entry := 0
            ButtonFaces[row.Action.Hwnd].DeferredIdentity := 0
            ButtonFaces[row.ImportData.Hwnd].DeferredIdentity := 0
            for control in [row.Name, row.Description, row.Tail, row.Details, row.Action, row.ImportData]
                control.Visible := false
        }
        for control in [view.Previous, view.Next, view.Page]
            control.Visible := false
        view.Feedback.Text := "The extension list does not fit at this interface size."
        MoveMacroTextIfChanged(view.Feedback, BookS(525), BookS(y), BookS(355),
            Max(BookS(30), MeasureAccessibleWrappedText(view.Feedback, view.Feedback.Text, BookS(351)) + BookS(4)))
        view.Feedback.Visible := true
        return
    }
    view.Slots := slots
    if view.HasOwnProp("FocusEntry")
    {
        for index, entry in results
            if entry.Id = view.FocusEntry
            {
                view.Offset := ((index - 1) // slots) * slots
                break
            }
        view.DeleteProp("FocusEntry")
    }
    plan := GetMacroPagePlan(results.Length, slots, view.Offset)
    view.Offset := plan.Offset
    for position, row in view.Rows
    {
        if position > plan.Count
        {
            row.Entry := 0
            ButtonFaces[row.Action.Hwnd].DeferredIdentity := 0
            ButtonFaces[row.ImportData.Hwnd].DeferredIdentity := 0
            for control in [row.Name, row.Description, row.Tail, row.Details, row.Action, row.ImportData]
                if control.Visible
                    control.Visible := false
            continue
        }
        index := plan.Offset + position
        entry := results[index]
        row.Entry := entry
        if row.Name.Text != entry.Name
        {
            if row.Name.Visible
                SetPaintedLabelText(row.Name, entry.Name)
            else
                row.Name.Text := entry.Name
        }
        layout := descriptions[index]
        if row.Description.Text != layout.Text
            row.Description.Text := layout.Text
        MoveMacroStyledIfChanged(row.Name, 525, y, 355, nameH)
        y += nameH + 3
        MoveMacroTextIfChanged(row.Description, BookS(525), BookS(y), BookS(355), Max(1, layout.BodyHeight))
        if layout.Tail != ""
        {
            if row.Tail.Text != layout.Tail
                row.Tail.Text := layout.Tail
            MoveMacroTextIfChanged(row.Tail, BookS(525), BookS(y) + layout.LinkY, layout.TailWidth, layout.TailHeight)
        }
        if row.Tail.Visible != (layout.Tail != "")
            row.Tail.Visible := layout.Tail != ""
        if layout.Link != ""
        {
            if row.Details.Text != layout.Link
                row.Details.Text := layout.Link
            MoveMacroTextIfChanged(row.Details, BookS(525) + layout.LinkX, BookS(y) + layout.LinkY, layout.LinkWidth, layout.LinkHeight)
        }
        if row.Details.Visible != (layout.Link != "")
            row.Details.Visible := layout.Link != ""
        y += heights[index] + 7
        action := actions[index]
        face := ButtonFaces[row.Action.Hwnd]
        binding := face.HasOwnProp("DeferredIdentity") ? face.DeferredIdentity : 0
        if !IsObject(binding) || binding.Entry != entry || binding.Caption != action.Caption
            || binding.Item != action.Item
            face.DeferredIdentity := {Entry: entry, Caption: action.Caption, Item: action.Item}
        if row.Action.Text != action.Caption
            SetPaintedLabelText(row.Action, action.Caption)
        MoveMeasuredBookAction(row.Action, 525, y, actionW, actionH)
        if row.Action.Enabled != action.Enabled
            row.Action.Enabled := action.Enabled
        for control in [row.Name, row.Action]
            if !control.Visible
                control.Visible := true
        if row.Description.Visible != (layout.Text != "")
            row.Description.Visible := layout.Text != ""
        importFace := ButtonFaces[row.ImportData.Hwnd]
        importBinding := importFace.HasOwnProp("DeferredIdentity") ? importFace.DeferredIdentity : 0
        if action.Import
        {
            if !IsObject(importBinding) || importBinding.Entry != entry || importBinding.Item != action.Item
                importFace.DeferredIdentity := {Entry: entry, Item: action.Item}
            MoveMeasuredBookAction(row.ImportData, stackImport ? 525 : 525 + actionW + 10,
                stackImport ? y + actionH + 7 : y, importW, stackImport ? importH : Max(actionH, importH))
            if row.ImportData.Enabled != action.Enabled
                row.ImportData.Enabled := action.Enabled
        }
        else
            importFace.DeferredIdentity := 0
        if row.ImportData.Visible != action.Import
            row.ImportData.Visible := action.Import
        y += actionHeights[index] + 12
    }
    nav := plan.Total > 1
    if nav
    {
        MoveMeasuredBookAction(view.Previous, 525, y, 105, navH)
        MoveMeasuredBookAction(view.Next, 775, y, 105, navH)
        MoveMacroTextIfChanged(view.Page, BookS(632), BookS(y), BookS(141), BookS(navH))
        pageText := "Page " plan.Number " of " plan.Total
        if view.Page.Text != pageText
            view.Page.Text := pageText
        if view.Previous.Enabled != (plan.Number > 1)
            view.Previous.Enabled := plan.Number > 1
        if view.Next.Enabled != (plan.Number < plan.Total)
            view.Next.Enabled := plan.Number < plan.Total
        y += navH + 8
    }
    for control in [view.Previous, view.Next, view.Page]
        if control.Visible != nav
            control.Visible := nav
    MoveMacroTextIfChanged(view.Feedback, BookS(525), BookS(y), BookS(355), BookS(Max(30, feedbackH)))
    if view.Feedback.Visible != (message != "")
        view.Feedback.Visible := message != ""
}

ActivateOfficialCatalogRow(position, *)
{
    global CharacterPage, OfficialExtensionCatalog, LaunchSettingsHeading
    if !IsObject(CharacterPage) || !CharacterPage.HasOwnProp("CatalogView")
        || !CharacterPage.ExtensionBrowseActive || LaunchSettingsHeading.Visible
        return
    view := CharacterPage.CatalogView
    if position < 1 || position > view.Rows.Length
        return
    row := view.Rows[position], entry := row.Entry
    if !row.Action.Visible || !row.Action.Enabled || !IsObject(entry)
        return
    if FindOfficialCatalogEntry(entry.Id) != entry
        return
    found := false
    for match in FilterOfficialCatalog(OfficialExtensionCatalog.Entries, view.Search.Value)
        if match = entry
        {
            found := true
            break
        }
    if !found
        return
    action := OfficialCatalogRowAction(entry)
    if !action.Enabled || action.Caption != row.Action.Text
        return
    if IsObject(action.Item)
        RemoveInstalledMacroItem(action.Item, entry.Id)
    else
        StartOfficialPackageImport(entry)
}

StartOfficialPackageImport(entry, target := 0)
{
    if LegacyExtensionsRetired()
        return false
    global MacroImport, MacroStatus, MacroImportButton, OfficialExtensionCatalog, MacroNameEdit
    if IsObject(MacroImport) || OfficialExtensionCatalog.RecoveryPending || !OfficialExtensionCompatible(entry)
        return false
    found := FindOfficialExtension(entry.Id)
    if IsObject(target)
    {
        if !IsObject(found) || found != target || MacroProcessMayBeLive(target)
            || OfficialExtensionRecoveryBlocked(target.Folder)
            || (target.HasOwnProp("Launching") && target.Launching)
            || IsObject(MacroNameEdit.EditingItem)
            || !OfficialRevisionNewer(target.Official.Revision, entry.Revision)
            || !OfficialPackageMatches(target.Folder, target.Official)
            return false
    }
    else if found
        return false
    try
    {
        MacroImport := StartOfficialCatalogWorker("Download", entry, target)
        SetTimer(CheckMacroImport, 200)
        MacroImportButton.Enabled := false
        MacroStatus.Text := "Downloading and checking extension package..."
        RefreshMacroButtons()
        return true
    }
    catch
    {
        MacroStatus.Text := "Import failed: Could not start extension download."
        RefreshMacroButtons()
        return false
    }
}

QueueOfficialExtensionUpdates()
{
    if LegacyExtensionsRetired()
        return
    global MacroItems, OfficialExtensionCatalog
    state := OfficialExtensionCatalog
    state.Queue := []
    if state.RecoveryPending || !state.Loaded
        return
    for item in MacroItems
        if item.HasOwnProp("Official") && IsObject(item.Official)
        {
            entry := FindOfficialCatalogEntry(item.Official.Id)
            if IsObject(entry) && OfficialExtensionCompatible(entry)
                && OfficialRevisionNewer(item.Official.Revision, entry.Revision)
                state.Queue.Push({Entry: entry, Target: item})
        }
    ContinueOfficialExtensionUpdates()
}

ContinueOfficialExtensionUpdates()
{
    if LegacyExtensionsRetired()
        return
    global OfficialExtensionCatalog, MacroImport
    state := OfficialExtensionCatalog
    blocked := 0
    while !IsObject(MacroImport) && state.Queue.Length
    {
        job := state.Queue.RemoveAt(1)
        if StartOfficialPackageImport(job.Entry, job.Target)
            break
        blocked += 1
    }
    if blocked
        MsgBox(blocked " official extension update(s) could not start. Stop running extensions and keep their original package files unchanged before updating.", "Update Extensions")
}

WriteOfficialPackageRegistration(folder, entry, name, script, reviewStatus := "")
{
    path := folder "\.tes3np-package.ini"
    IniWrite(Chr(34) name Chr(34), path, "Macro", "Name")
    IniWrite(entry.Description, path, "Macro", "Description")
    IniWrite(script, path, "Macro", "Entry")
    IniWrite("Macro", path, "Macro", "Kind")
    IniWrite("CatalogV2", path, "Official", "Origin")
    IniWrite(entry.Id, path, "Official", "Id")
    IniWrite(entry.Revision, path, "Official", "Revision")
    IniWrite(entry.Sha256, path, "Official", "Sha256")
    IniWrite(entry.Files.Length, path, "Official", "FileCount")
    for index, file in entry.Files
    {
        section := "OfficialFile" index
        IniWrite(file.Path, path, section, "path")
        IniWrite(file.Bytes, path, section, "bytes")
        IniWrite(file.Sha256, path, section, "sha256")
    }
    identity := ReadOfficialPackageIdentity(folder)
    snapshot := MacroSourceSnapshot(folder)
    if !IsObject(identity) || identity.Id != entry.Id || identity.Revision != entry.Revision
        || identity.Sha256 != entry.Sha256 || !OfficialPackageMatches(folder, identity)
        || !IsObject(snapshot) || !SaveMacroSourceSnapshot(folder, snapshot)
        throw Error("Could not register verified extension.")
    if reviewStatus != "" && !MarkExtensionPathReviewed(folder, reviewStatus)
        throw Error("Could not record extension path review.")
}

; Copy only non-distributed files. Never overwrite extras that collide with
; the new package, and never follow a reparse point. Original stays intact
; until the replacement directory has been fully prepared and verified.
CopyOfficialExtensionExtras(source, destination, oldFiles, &visited, &bytes, depth := 0)
{
    if depth > 16 || !IsPlainLauncherFolder(source) || !IsPlainLauncherFolder(destination)
        throw Error("Unsupported extension data layout.")
    Loop Files source "\*", "FD"
    {
        leaf := A_LoopFileName
        visited += 1
        if visited > 4000 || InStr(A_LoopFileAttrib, "L")
            throw Error("Unsupported extension data layout.")
        if !depth && (oldFiles.Has(leaf) || RegExMatch(leaf, "i)\A\.tes3np-(package\.ini|source-state\.(txt|tmp))\z"))
            continue
        from := A_LoopFileFullPath, to := destination "\" leaf
        if FileExist(to) || DirExist(to)
            throw Error("Extension update would overwrite a locally managed file.")
        if InStr(A_LoopFileAttrib, "D")
        {
            DirCreate(to)
            CopyOfficialExtensionExtras(from, to, oldFiles, &visited, &bytes, depth + 1)
        }
        else
        {
            bytes += A_LoopFileSize
            if bytes > 52428800
                throw Error("Extension local data exceeds the safe update limit.")
            digest := SHA256File(from)
            FileCopy(from, to)
            if !RegExMatch(digest, "\A[0-9a-f]{64}\z") || SHA256File(to) != digest
                || SHA256File(from) != digest
                throw Error("Extension data changed during update.")
        }
    }
}

OfficialExtensionExtrasSnapshot(folder, identity)
{
    known := Map(), known.CaseSense := "Off"
    for file in identity.Files
        known[file.Path] := true
    records := "", visited := 0, bytes := 0
    CollectOfficialExtensionExtras(folder, "", known, &records, &visited, &bytes)
    return Sort(records, "C")
}

CollectOfficialExtensionExtras(folder, relative, known, &records, &visited, &bytes, depth := 0)
{
    if depth > 16 || !IsPlainLauncherFolder(folder)
        throw Error("Unsupported extension data layout.")
    Loop Files folder "\*", "FD"
    {
        visited += 1
        if visited > 4000 || InStr(A_LoopFileAttrib, "L")
            throw Error("Unsupported extension data layout.")
        leaf := A_LoopFileName
        if !depth && (known.Has(leaf) || RegExMatch(leaf, "i)\A\.tes3np-(package\.ini|source-state\.(txt|tmp))\z"))
            continue
        name := relative = "" ? leaf : relative "\" leaf
        if InStr(A_LoopFileAttrib, "D")
        {
            records .= "D|" name Chr(10)
            CollectOfficialExtensionExtras(A_LoopFileFullPath, name, known, &records, &visited, &bytes, depth + 1)
        }
        else
        {
            bytes += A_LoopFileSize
            if bytes > 52428800
                throw Error("Extension local data exceeds the safe update limit.")
            hash := SHA256File(A_LoopFileFullPath)
            if !RegExMatch(hash, "\A[0-9a-f]{64}\z")
                throw Error("Could not verify extension data.")
            records .= "F|" name "|" A_LoopFileSize "|" hash Chr(10)
        }
    }
}

OfficialUpdateTargetLeaf(folder)
{
    global MacroRoot
    SplitPath(folder, &leaf, &parent)
    if StrLower(parent) != StrLower(MacroRoot)
        || !RegExMatch(leaf, "\Apackage-\d{14}-(\d+|[0-9a-f]{32})\z")
        return ""
    return leaf
}

; A prepared journal protects the old folder from generic staging cleanup.
; On interruption, a verified new target is complete; if no target exists,
; restore the original folder. Never delete an ambiguous target or backup.
RecoverOfficialExtensionStage(stage)
{
    global MacroRoot
    journal := stage "\.tes3np-update-journal.ini"
    if ExtensionWriterPending(stage, true)
        return false
    if !FileExist(journal)
    {
        DeleteLauncherStagingTree(stage)
        return true
    }
    try
    {
        if !IsPlainLauncherFolder(stage) || InStr(FileExist(journal), "L") || FileGetSize(journal) > 8192
            return false
        leaf := IniRead(journal, "Update", "Target", "")
        id := IniRead(journal, "Update", "Id", "")
        oldRevision := IniRead(journal, "Update", "OldRevision", "")
        newRevision := IniRead(journal, "Update", "NewRevision", "")
        oldSha := IniRead(journal, "Update", "OldSha", "")
        newSha := IniRead(journal, "Update", "NewSha", "")
        if !OfficialExtensionIdValid(id) || !OfficialRevisionValid(oldRevision)
            || !OfficialRevisionNewer(oldRevision, newRevision)
            || !RegExMatch(oldSha, "\A[0-9a-f]{64}\z")
            || !RegExMatch(newSha, "\A[0-9a-f]{64}\z")
            || !RegExMatch(leaf, "\Apackage-\d{14}-(\d+|[0-9a-f]{32})\z")
            return false
        target := MacroRoot "\" leaf, backup := stage "\backup"
        if ExtensionWriterPending(target, true)
            return false
        committed := IniRead(journal, "Update", "Committed", "") = "1"
        old := ReadOfficialPackageIdentity(backup)
        if DirExist(backup) && (!IsPlainLauncherFolder(backup)
            || (!committed && (!IsObject(old) || old.Id != id || old.Revision != oldRevision || old.Sha256 != oldSha
            || !OfficialPackageMatches(backup, old))))
            return false
        if !FileExist(target) && !DirExist(target)
        {
            if committed || !IsObject(old)
                return false
            DirMove(backup, target)
        }
        else
        {
            active := ReadOfficialPackageIdentity(target)
            if !IsObject(active) || active.Id != id || !OfficialPackageMatches(target, active)
                return false
            if DirExist(backup)
            {
                if active.Revision != newRevision || active.Sha256 != newSha
                    return false
                if !committed
                {
                    if OfficialExtensionExtrasSnapshot(backup, old) != OfficialExtensionExtrasSnapshot(target, active)
                        return false
                    ; Persist completion before deleting any old data, so an
                    ; interrupted backup cleanup can finish without old hashes.
                    IniWrite("1", journal, "Update", "Committed")
                    if IniRead(journal, "Update", "Committed", "") != "1"
                        return false
                }
            }
            else if (active.Revision != oldRevision || active.Sha256 != oldSha)
                && (active.Revision != newRevision || active.Sha256 != newSha)
                return false
        }
        ; Remove backup only after verifying the live target or restoring it.
        ; If cleanup is incomplete, keep the journal for the next recovery.
        if DirExist(backup)
            DeleteLauncherStagingTree(backup)
        if DirExist(backup)
            return false
        DeleteLauncherStagingTree(stage)
        return !DirExist(stage)
    }
    catch
        return false
}

RecoverOfficialExtensionUpdates()
{
    global MacroRoot, OfficialExtensionCatalog, MacroImport
    state := OfficialExtensionCatalog
    state.RecoveryPending := false
    state.BlockedFolders := Map()
    state.BlockedFolders.CaseSense := "Off"
    if !IsPlainLauncherFolder(MacroRoot)
        return
    Loop Files MacroRoot "\import-*", "D"
    {
        if !IsMacroImportFolderName(A_LoopFileName)
            || !FileExist(A_LoopFileFullPath "\.tes3np-update-journal.ini")
            || (IsObject(MacroImport) && MacroImport.Folder = A_LoopFileFullPath)
            continue
        if ExtensionWriterPending(A_LoopFileFullPath, true)
            || !RecoverOfficialExtensionStage(A_LoopFileFullPath)
            MarkOfficialRecoveryPending(A_LoopFileFullPath)
    }
}

MarkOfficialRecoveryPending(stage)
{
    global OfficialExtensionCatalog, MacroRoot
    OfficialExtensionCatalog.RecoveryPending := true
    try
    {
        journal := stage "\.tes3np-update-journal.ini"
        if !IsPlainLauncherFolder(stage) || InStr(FileExist(journal), "L")
            return
        leaf := IniRead(journal, "Update", "Target", "")
        if RegExMatch(leaf, "\Apackage-\d{14}-(\d+|[0-9a-f]{32})\z")
            OfficialExtensionCatalog.BlockedFolders[MacroRoot "\" leaf] := true
    }
}

OfficialExtensionRecoveryBlocked(folder)
{
    global OfficialExtensionCatalog
    return OfficialExtensionCatalog.BlockedFolders.Has(folder) || ExtensionDataImportPending(folder)
}

CleanupMacroImportStage(pending)
{
    global OfficialExtensionCatalog
    if FileExist(pending.Folder "\.tes3np-update-journal.ini")
    {
        if !RecoverOfficialExtensionStage(pending.Folder)
            MarkOfficialRecoveryPending(pending.Folder)
    }
    else
        DeleteLauncherStagingTree(pending.Folder)
}

CommitOfficialExtensionUpdate(pending, entry, script, reviewStatus := "")
{
    global MacroList, MacroItems, OfficialExtensionCatalog
    target := pending.OfficialTarget
    if !IsObject(target) || MacroProcessMayBeLive(target) || (target.HasOwnProp("Launching") && target.Launching)
        || OfficialExtensionRecoveryBlocked(target.Folder)
        || FindOfficialExtension(entry.Id) != target
        || !OfficialRevisionNewer(target.Official.Revision, entry.Revision)
        || !OfficialPackageMatches(target.Folder, target.Official)
        throw Error("Installed extension changed or is running.")
    leaf := OfficialUpdateTargetLeaf(target.Folder)
    if leaf = ""
        throw Error("Invalid installed extension folder.")
    replacement := pending.Folder "\package"
    oldFiles := Map(), oldFiles.CaseSense := "Off"
    for file in target.Official.Files
        oldFiles[file.Path] := true
    visited := 0, bytes := 0
    CopyOfficialExtensionExtras(target.Folder, replacement, oldFiles, &visited, &bytes)
    WriteOfficialPackageRegistration(replacement, entry, target.Name, script, reviewStatus)
    journal := pending.Folder "\.tes3np-update-journal.ini"
    previousCritical := Critical("On")
    try
    {
        if MacroProcessMayBeLive(target) || (target.HasOwnProp("Launching") && target.Launching)
            || OfficialExtensionRecoveryBlocked(target.Folder)
            || !OfficialPackageMatches(target.Folder, target.Official)
            || OfficialExtensionExtrasSnapshot(target.Folder, target.Official) != OfficialExtensionExtrasSnapshot(replacement, entry)
            throw Error("Installed extension changed before update.")
        IniWrite(leaf, journal, "Update", "Target")
        IniWrite(entry.Id, journal, "Update", "Id")
        IniWrite(target.Official.Revision, journal, "Update", "OldRevision")
        IniWrite(entry.Revision, journal, "Update", "NewRevision")
        IniWrite(target.Official.Sha256, journal, "Update", "OldSha")
        IniWrite(entry.Sha256, journal, "Update", "NewSha")
        if IniRead(journal, "Update", "OldRevision", "") != target.Official.Revision
            || IniRead(journal, "Update", "NewRevision", "") != entry.Revision
            || IniRead(journal, "Update", "OldSha", "") != target.Official.Sha256
            || IniRead(journal, "Update", "NewSha", "") != entry.Sha256
            throw Error("Could not prepare update recovery.")
        DirMove(target.Folder, pending.Folder "\backup")
        DirMove(replacement, target.Folder)
        if !RecoverOfficialExtensionStage(pending.Folder)
        {
            MarkOfficialRecoveryPending(pending.Folder)
            throw Error("Extension update needs recovery; backup retained.")
        }
        active := ReadOfficialPackageIdentity(target.Folder)
        if !IsObject(active) || active.Id != entry.Id || active.Revision != entry.Revision || active.Sha256 != entry.Sha256
            throw Error("Updated extension registration is unavailable.")
        target.Official := active
        target.Entry := script, target.Description := entry.Description, target.SourceChanged := false
        target.LastError := ""
        for row, item in MacroItems
            if item = target
                MacroList.Modify(row, , item.Name, "Ready", MacroTypeLabel(item))
    }
    catch
    {
        if FileExist(journal) && !RecoverOfficialExtensionStage(pending.Folder)
            MarkOfficialRecoveryPending(pending.Folder)
        throw
    }
    finally Critical(previousCritical)
}

FinishOfficialPackageImport(pending)
{
    global MacroRoot
    entries := ReadOfficialExtensionIndex(pending.Folder "\catalog.ini")
    expected := pending.OfficialEntry
    if entries.Length != 1
        throw Error("Invalid downloaded extension metadata.")
    entry := entries[1]
    package := pending.Folder "\package"
    if entry.Id != expected.Id || entry.Revision != expected.Revision || entry.Sha256 != expected.Sha256
        || !OfficialExtensionCompatible(entry) || !OfficialPackageMatches(package, entry)
        throw Error("Downloaded extension failed verification.")
    manifest := package "\macro.ini"
    script := IniRead(manifest, "Macro", "Entry", "")
    if !ValidMacroEntry(package, script) || IniRead(manifest, "Macro", "Name", "") != entry.Name
        || IniRead(manifest, "Macro", "Description", "") != entry.Description
        || (IniRead(manifest, "Macro", "PanelProtocol", "") = "1" && !IsObject(ReadNativeMacroPanelSpec(package)))
        throw Error("Invalid official extension manifest.")
    exclude := IsObject(pending.OfficialTarget) ? pending.OfficialTarget.Folder : ""
    reviewStatus := CheckExtensionPathReview(package, entry.Name, false, exclude, IsObject(pending.OfficialTarget) ? "Update" : "Install")
    if !reviewStatus
    {
        DeleteLauncherStagingTree(pending.Folder)
        return
    }
    if IsObject(pending.OfficialTarget)
    {
        CommitOfficialExtensionUpdate(pending, entry, script, reviewStatus)
        return
    }
    if FindOfficialExtension(entry.Id)
        throw Error("Official extension is already installed.")
    WriteOfficialPackageRegistration(package, entry, entry.Name, script, reviewStatus)
    destination := MacroRoot "\package-" FormatTime(, "yyyyMMddHHmmss") "-" NewLauncherFileId()
    DirMove(package, destination)
    DeleteLauncherStagingTree(pending.Folder)
    AddImportedMacro(destination, entry.Name, entry.Description, script)
}
