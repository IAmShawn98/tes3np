; Safe update client. Installation remains an explicit user action.

global UpdateBusy := false
global UpdateStartupRequest := 0
global UpdateStartupStarted := 0
global UpdateStartupPreviewAllowed := false
global LauncherVersionLabel := 0
global LauncherUpdateBadge := 0
global LauncherUpdateNumber := 0
global LauncherUnreadReleaseJob := 0
global LauncherObservedUpdateVersion := ""
global LauncherPublishedVersions := []
global LauncherPublishedHistoryVersion := ""
global LauncherPublishedHistoryChecked := 0
CreateLauncherVersionLabel()
{
    global AppConfig, LauncherGui, LauncherVersionLabel
    LauncherGui.SetFont("s12 cC5A45C", LauncherThemeFont())
    ; Measure the version-only caption against the existing corner anchors.
    ; Do not retain a transparent width reserve from the previous caption.
    LauncherVersionLabel := LauncherGui.Add("Text", "x12 y685 +0x200 BackgroundTrans", "v" AppConfig.Version)
    LauncherVersionLabel.GetPos(, , &naturalWidth)
    rect := GetLauncherVersionLabelRect(LauncherVersionLabel, 1, naturalWidth)
    LauncherVersionLabel.Move(, rect.Y, rect.W, rect.H)
    FitLauncherVersionLabelToText(LauncherVersionLabel)
    LauncherVersionLabel.OnEvent("Click", CheckForUpdates)
}

; Keep the installed version visible. Show a red (1) only for a newer
; published update that has not yet been viewed.
CreateLauncherUpdateBadge()
{
    global LauncherGui, LauncherVersionLabel, LauncherUpdateBadge, LauncherUpdateNumber
    x := GetLauncherUnreadBadgeX(LauncherVersionLabel, 1)
    diameter := LauncherUnreadBadgeDiameter(1, 1)
    y := GetLauncherUnreadBadgeY(LauncherVersionLabel, diameter, 1)
    inner := Max(1, Round(diameter * 0.90))
    inset := Floor((diameter - inner) / 2)
    bitmapPixels := Max(1, Round(diameter * GetLauncherBadgeDpiScale()))
    ; Gui.Add expects the image path here, not Picture.Value's size-prefixed
    ; syntax. Create with the plain asset, then resize the loaded picture.
    LauncherUpdateBadge := LauncherGui.Add("Picture",
        "x" x " y" y " w" diameter " h" diameter " +0x40 BackgroundTrans",
        A_ScriptDir "\assets\controls\update-unread-circle.png")
    LauncherUpdateBadge.Value := "*w" bitmapPixels " *h" bitmapPixels " "
        . A_ScriptDir "\assets\controls\update-unread-circle.png"
    LauncherUpdateBadge.Move(x, y, diameter, diameter)
    LauncherUpdateNumber := LauncherGui.Add("Text",
        "x" (x + inset) " y" (y + inset) " w" inner " h" inner " Center +0x200 BackgroundTrans", "1")
    ApplyLauncherBadgeFont(1)
    ShapeCircularUpdateBadge(LauncherUpdateBadge)
    ShapeCircularUpdateBadge(LauncherUpdateNumber)
    LauncherUpdateBadge.OnEvent("Click", CheckForUpdates)
    LauncherUpdateNumber.OnEvent("Click", CheckForUpdates)
    LauncherUpdateNumber.Visible := false
    LauncherUpdateBadge.Visible := false
}

IsLauncherFooterUpdateCursorTarget(handle)
{
    global LauncherVersionLabel, LauncherUpdateBadge, LauncherUpdateNumber
    for control in [LauncherVersionLabel, LauncherUpdateBadge, LauncherUpdateNumber]
        if IsObject(control) && control.Hwnd = handle
            return true
    return false
}

ScaleLauncherVersionLabel(scale)
{
    global LauncherVersionLabel, LauncherUpdateBadge, LauncherUpdateNumber
    if IsObject(LauncherVersionLabel)
    {
        LauncherVersionLabel.SetFont("s" Max(5, Round(AccessibilityFontSize(12) * scale)), LauncherThemeFont())
        LauncherVersionLabel.GetPos(, , &currentWidth)
        rect := GetLauncherVersionLabelRect(LauncherVersionLabel, scale, currentWidth)
        LauncherVersionLabel.Move(Round(12 * scale), rect.Y, rect.W, rect.H)
    }
    ApplyLauncherBadgeFont(scale)
    if IsObject(LauncherUpdateBadge)
        ShapeCircularUpdateBadge(LauncherUpdateBadge)
    if IsObject(LauncherUpdateNumber)
        SetLauncherUnreadBadgeNumber(LauncherUpdateNumber.Text)
}

; Preserve the red unread notification at the saved launcher scale.
ApplyLauncherBadgeFont(scale, sample := 0)
{
    global LauncherUpdateNumber
    number := IsObject(sample) ? sample : LauncherUpdateNumber
    if !IsObject(number)
        return
    ; Use more of the existing red circle for visibly larger white digits.
    ; Measure the actual native glyphs and back off only if they would clip.
    size := Max(6, Round(AccessibilityFontSize(20) * scale / GetLauncherBadgeDpiScale()))
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", number.Hwnd,
        "Ptr", bounds, "Int")
    {
        number.SetFont("s" size " Bold cFFFFFF", LauncherThemeFont())
        return
    }
    availableWidth := Max(1, NumGet(bounds, 8, "Int") - 1)
    availableHeight := Max(1, NumGet(bounds, 12, "Int"))
    Loop 12
    {
        number.SetFont("s" size " Bold cFFFFFF", LauncherThemeFont())
        try
        {
            if ReleaseNoteFits(number, number.Text,
                availableWidth) && ReleaseNoteLineHeight(number) <= availableHeight
                break
        }
        catch Error
            break
        if size <= 3
            break
        size -= 1
    }
}

; Clip both the red Picture and its numeral Text overlay to true circles.
; Windows owns the transferred GDI region lifetime.
ShapeCircularUpdateBadge(control)
{
    if !IsObject(control) || !DllCall("user32\IsWindow", "Ptr", control.Hwnd, "Int")
        return
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", control.Hwnd, "Ptr", bounds, "Int")
        return
    width := NumGet(bounds, 8, "Int"), height := NumGet(bounds, 12, "Int")
    diameter := Min(width, height)
    if diameter < 1
        return
    ; Always preserve a true circle at every unread count.
    region := DllCall("gdi32\CreateEllipticRgn", "Int", 0, "Int", 0,
        "Int", diameter, "Int", diameter, "Ptr")
    if region && !DllCall("user32\SetWindowRgn", "Ptr", control.Hwnd,
        "Ptr", region, "Int", 1, "Int")
        DllCall("gdi32\DeleteObject", "Ptr", region)
}

SetLauncherUpdateAvailable(isAvailable, latestVersion := "", unreadCount := 1)
{
    global AppConfig, LauncherUpdateBadge, LauncherUpdateNumber, LauncherVersionLabel
    global LauncherScale, LauncherObservedUpdateVersion
    if !IsObject(LauncherUpdateBadge) || !IsObject(LauncherUpdateNumber)
        return
    LauncherVersionLabel.Visible := true
    available := isAvailable && latestVersion != "" && unreadCount > 0
        && GetLauncherUpdateKind(AppConfig.Version, latestVersion) != ""
    ; Keep this reference even when the offered release is read: an earlier
    ; missed version may remain unread and the background scan may finish.
    LauncherObservedUpdateVersion := isAvailable ? latestVersion : ""
    wasVisible := LauncherUpdateBadge.Visible
    if !available
    {
        if wasVisible
        {
            LauncherUpdateNumber.Visible := false
            LauncherUpdateBadge.Visible := false
            RedrawLauncherUpdateBadge()
        }
        return
    }
    SetLauncherUnreadBadgeNumber(unreadCount)
    if !wasVisible
    {
        LauncherUpdateBadge.Visible := true
        LauncherUpdateNumber.Visible := true
        RedrawLauncherUpdateBadge()
    }
}

GetLauncherBadgeDpiScale()
{
    global LauncherGui
    ; GuiControl.Move/GetPos apply Windows DPI scaling automatically.
    ; The old code requested 25 logical px, producing a roughly 52px
    ; circle on the user's high-DPI launcher. Convert the desired *screen*
    ; pixels back to GUI coordinates before requesting the bitmap.
    try
    {
        if IsObject(LauncherGui)
        {
            dpi := DllCall("user32\GetDpiForWindow", "Ptr", LauncherGui.Hwnd, "UInt")
            if dpi >= 96
                return dpi / 96
        }
    }
    catch Error
    {
        ; GetDpiForWindow is unavailable on older Windows versions.
    }
    return Max(1, A_ScreenDPI / 96)
}

; Fit the current glyphs with two logical pixels of safety padding.
; Re-measure when scaling or Interface Text changes so shorter text frees
; its old space and the minimum font size still fits at reduced scales.
LauncherVersionLabelRequiredWidth(label)
{
    return Ceil(MeasureMissedUpdateTextWidth(label, label.Text)
        / GetLauncherBadgeDpiScale()) + 2
}

GetLauncherVersionLabelRect(label, scale, baseWidth)
{
    global LauncherControlLayout
    ; Use the immutable scaled width only as a fallback. The current font
    ; determines the actual hit rectangle and the bottom anchor stays fixed.
    if LauncherControlLayout.Has(label.Hwnd)
        baseWidth := Round(LauncherControlLayout[label.Hwnd].Width * scale)
    h := Max(Round(24 * scale), Ceil(ReleaseNoteLineHeight(label) / GetLauncherBadgeDpiScale()) + 2)
    y := Round(709 * scale) - h
    try width := LauncherVersionLabelRequiredWidth(label)
    catch Error
        width := Max(1, baseWidth)
    return {Y: y, W: width, H: h}
}

FitLauncherVersionLabelToText(label)
{
    try required := LauncherVersionLabelRequiredWidth(label)
    catch Error
        return
    label.GetPos(, , &currentWidth)
    if required > currentWidth
        label.Move(, , required, )
}

; Anchor to the actual RENDERED end of the version label, not the
; Text-control width, so the safety padding does not accumulate.
; GetTextExtentPoint32W returns device pixels; GUI GetPos uses DPI-aware
; coordinates, so convert before composing the adjacent X position.
GetLauncherUnreadBadgeX(label, scale)
{
    label.GetPos(&labelX, , &labelWidth)
    dpi := GetLauncherBadgeDpiScale()
    try
    {
        textPixels := MeasureMissedUpdateTextWidth(label, label.Text)
        textWidth := Ceil(textPixels / dpi)
        if textWidth > 0
            return labelX + textWidth + Max(1, Round(4 * scale))
    }
    catch Error
    {
        ; A missing device context must not keep the launcher from loading.
    }
    ; Without native metrics, stay outside the actual control rather than
    ; guessing from the obsolete padded width and risking overlap.
    return labelX + labelWidth + Max(1, Round(4 * scale))
}

LauncherUnreadBadgeDiameter(count, scale)
{
    digits := StrLen("" Max(1, count))
    ; Physical pixels, not the original bitmap size. The circle follows
    ; launcher scale and Interface Text while keeping a readable floor.
    physical := Max(24, Round(AccessibilityFontSize(26 + 7 * (digits - 1)) * scale))
    return Max(1, Round(physical / GetLauncherBadgeDpiScale()))
}

GetLauncherUnreadBadgeY(label, diameter, scale)
{
    label.GetPos(, &labelY, , &labelH)
    ; Center on the text rectangle and keep the entire circle inside the
    ; launcher at reduced scale, where the physical-pixel floor applies.
    return Min(Round(labelY + (labelH - diameter) / 2), Round(714 * scale) - diameter)
}

SetLauncherUnreadBadgeNumber(count)
{
    global LauncherUpdateBadge, LauncherUpdateNumber, LauncherVersionLabel, LauncherScale
    if !IsObject(LauncherUpdateBadge) || !IsObject(LauncherUpdateNumber)
        || !IsObject(LauncherVersionLabel)
        return
    value := "" Max(1, Integer(count))
    scale := LauncherScale / 100
    diameter := LauncherUnreadBadgeDiameter(count, scale)
    LauncherUpdateBadge.GetPos(&oldX, &oldY, &oldWidth, &oldHeight)
    x := GetLauncherUnreadBadgeX(LauncherVersionLabel, scale)
    centeredY := GetLauncherUnreadBadgeY(LauncherVersionLabel, diameter, scale)
    if LauncherUpdateNumber.Text = value && oldWidth = diameter
        && oldHeight = diameter && oldX = x && oldY = centeredY
        return
    wasVisible := LauncherUpdateBadge.Visible
    if wasVisible
    {
        LauncherUpdateNumber.Visible := false
        LauncherUpdateBadge.Visible := false
        RedrawLauncherUpdateBadge()
    }
    ; Explicit bitmap size plus SS_REALSIZECONTROL keeps the 48px PNG from
    ; showing at its native size. Load first, then set final control bounds:
    ; replacing Picture.Value must never re-expand the resized circle.
    bitmapPixels := Max(1, Round(diameter * GetLauncherBadgeDpiScale()))
    LauncherUpdateBadge.Value := "*w" bitmapPixels " *h" bitmapPixels " "
        . A_ScriptDir "\assets\controls\update-unread-circle.png"
    LauncherUpdateBadge.Move(x, centeredY, diameter, diameter)
    ; The numeral has no background of its own: reveal the circular PNG
    ; beneath it rather than painting an opaque red rectangular Text control.
    innerWidth := Max(1, Round(diameter * 0.90))
    innerHeight := innerWidth
    LauncherUpdateNumber.Move(x + Floor((diameter - innerWidth) / 2),
        centeredY + Floor((diameter - innerHeight) / 2), innerWidth, innerHeight)
    LauncherUpdateNumber.Text := value
    ShapeCircularUpdateBadge(LauncherUpdateNumber)
    ApplyLauncherBadgeFont(scale)
    ShapeCircularUpdateBadge(LauncherUpdateBadge)
    if wasVisible
    {
        LauncherUpdateBadge.Visible := true
        LauncherUpdateNumber.Visible := true
        RedrawLauncherUpdateBadge()
    }
}

; Repaint the existing backdrop and all children only underneath the
; badge (including when hidden). Screen-to-client mapping uses *physical*
; Win32 pixels, so scaling is not applied a second time.
RedrawLauncherUpdateBadge()
{
    global LauncherGui, LauncherUpdateBadge
    if !IsObject(LauncherGui) || !IsObject(LauncherUpdateBadge)
        return
    rect := Buffer(16, 0)
    if !DllCall("user32\GetWindowRect", "Ptr", LauncherUpdateBadge.Hwnd, "Ptr", rect, "Int")
        return
    DllCall("user32\MapWindowPoints", "Ptr", 0, "Ptr", LauncherGui.Hwnd,
        "Ptr", rect, "UInt", 2, "Int")
    ; RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN | RDW_UPDATENOW
    DllCall("user32\RedrawWindow", "Ptr", LauncherGui.Hwnd,
        "Ptr", rect, "Ptr", 0, "UInt", 0x0185, "Int")
}

CheckForUpdateAvailability(*)
{
    RequestLauncherUpdateAvailability(true)
}

CheckForLiveUpdateAvailability(*)
{
    RequestLauncherUpdateAvailability(false)
}

; Only the original startup request may schedule an automatic preview.
RequestLauncherUpdateAvailability(startup)
{
    global AppConfig, UpdateBusy, UpdateStartupRequest, UpdateStartupStarted, UpdateStartupPreviewAllowed
    if UpdateBusy || IsObject(UpdateStartupRequest)
        return
    try {
        request := ComObject("WinHttp.WinHttpRequest.5.1")
        request.SetTimeouts(5000, 5000, 10000, 10000)
        request.Open("GET", GetUpdateManifestUrl(AppConfig.Version), true)
        request.SetRequestHeader("User-Agent", "tes3np updater")
        request.SetRequestHeader("Cache-Control", "no-cache")
        request.SetRequestHeader("Pragma", "no-cache")
        UpdateStartupRequest := request
        UpdateStartupStarted := A_TickCount
        UpdateStartupPreviewAllowed := startup
        request.Send()
        SetTimer(PollStartupUpdateAvailability, 100)
    } catch Error as err {
        CancelLauncherAvailabilityRequest()
        ; Failed refreshes never clear a previously verified offer.
        LogLauncherEvent("UPDATE | Availability check unavailable (" Type(err) ").")
    }
}

CancelLauncherAvailabilityRequest()
{
    global UpdateStartupRequest, UpdateStartupPreviewAllowed
    SetTimer(PollStartupUpdateAvailability, 0)
    request := UpdateStartupRequest
    UpdateStartupRequest := 0
    UpdateStartupPreviewAllowed := false
    if IsObject(request)
        try request.Abort()
}

PollStartupUpdateAvailability(*)
{
    global AppConfig, UpdateBusy, UpdateStartupRequest, UpdateStartupStarted, UpdateStartupPreviewAllowed
    global LauncherObservedUpdateVersion, LauncherPublishedVersions
    global LauncherPublishedHistoryVersion, LauncherPublishedHistoryChecked
    request := UpdateStartupRequest
    if !IsObject(request) {
        SetTimer(PollStartupUpdateAvailability, 0)
        return
    }
    elapsed := A_TickCount - UpdateStartupStarted
    if elapsed > 30000 {
        CancelLauncherAvailabilityRequest()
        LogLauncherEvent("UPDATE | Availability check timed out after " elapsed "ms.")
        return
    }
    try {
        if !request.WaitForResponse(0)
            return
        ; Do not apply a response superseded by a manual check.
        Critical("On")
        if UpdateBusy || request != UpdateStartupRequest
            return
        startup := UpdateStartupPreviewAllowed
        SetTimer(PollStartupUpdateAvailability, 0)
        UpdateStartupRequest := 0
        UpdateStartupPreviewAllowed := false
        if request.Status != 200
            throw Error("Update metadata returned HTTP " request.Status ".")
        manifest := ParseAndValidateUpdateManifest(request.ResponseText, AppConfig.Version)
        previous := LauncherObservedUpdateVersion
        available := manifest.UpdateEnabled && GetLauncherUpdateKind(AppConfig.Version, manifest.Version) != ""
        if available
        {
            unread := CountLauncherOfferUnread(LauncherPublishedVersions, AppConfig.Version, manifest.version)
            SetLauncherUpdateAvailable(true, manifest.version, unread.Count)
            if LauncherPublishedHistoryVersion != manifest.version
                || A_TickCount - LauncherPublishedHistoryChecked >= 300000
                StartLauncherUnreadReleaseCount(AppConfig.Version, manifest.version)
            if startup
                if !HasSeenUpdateAutoPreview(manifest.version)
                    SetTimer(AutoPreviewNewUpdate.Bind(manifest.version), -4000)
        }
        else
        {
            SetLauncherUpdateAvailable(false)
            LauncherPublishedVersions := []
            LauncherPublishedHistoryVersion := ""
            LauncherPublishedHistoryChecked := 0
        }
        if startup || previous != LauncherObservedUpdateVersion
            LogLauncherEvent("UPDATE | Availability check | Current: v" AppConfig.Version " | Latest: v" manifest.version " | Available: " (available ? "yes" : "no") " | Elapsed: " elapsed "ms.")
    } catch Error as err {
        if request = UpdateStartupRequest
            CancelLauncherAvailabilityRequest()
        LogLauncherEvent("UPDATE | Availability check unavailable (" Type(err) ") after " elapsed "ms.")
    }
}

CleanupLauncherUpdateMonitoring()
{
    SetTimer(CheckForUpdateAvailability, 0)
    SetTimer(CheckForLiveUpdateAvailability, 0)
    CancelLauncherAvailabilityRequest()
    StopLauncherUnreadReleaseCount()
}

StopLauncherUnreadReleaseCount()
{
    global LauncherUnreadReleaseJob
    SetTimer(PollLauncherUnreadReleaseCount, 0)
    job := LauncherUnreadReleaseJob
    if IsObject(job)
    {
        ; Stop only the process handle owned by this job, never a recycled PID.
        try
        {
            if !StopMacroImportWorker(job)
            {
                job.StopPending := true
                SetTimer(PollLauncherUnreadReleaseCount, 1000)
                return
            }
            LauncherUnreadReleaseJob := 0
            CleanupUnreadReleaseCountFiles(job)
        }
    }
}

; Run the existing, verified published-history reader off the GUI thread.
; Only genuine GitHub releases (not draft tags or local notes) contribute to
; this unread count. This uses the same safe, bounded five-page feed as the
; full update preview and never installs or downloads a launcher build.
StartLauncherUnreadReleaseCount(installed, latest)
{
    global LauncherUnreadReleaseJob
    if IsObject(LauncherUnreadReleaseJob)
        return
    ParseTes3npVersion(installed)
    ParseTes3npVersion(latest)
    script := BundledWorkerPath("fetch-release-notes.ps1")
    if script = "" || !FileExist(script)
        return
    prefix := A_Temp "\tes3np-unread-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount
    releaseFile := prefix "-releases.txt"
    hotfixFile := prefix "-hotfixes.txt"
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    command := '"' powershell '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' script
        . '" -InstalledVersion "' installed '" -LatestVersion "' latest
        . '" -ReleaseOutputPath "' releaseFile '" -HotfixOutputPath "' hotfixFile '"'
    try
    {
        job := StartTrackedLauncherWorker(powershell, command, A_ScriptDir)
        job.Start := A_TickCount, job.Installed := installed, job.Latest := latest
        job.ReleaseFile := releaseFile, job.HotfixFile := hotfixFile
        LauncherUnreadReleaseJob := job
        SetTimer(PollLauncherUnreadReleaseCount, 200)
    }
    catch Error as err
        LogLauncherEvent("UPDATE | Unread published-release count unavailable (" Type(err) ").")
}

; Read the subprocess result only after it exits; never block the GUI or
; guess how many hotfix tags were published.
PollLauncherUnreadReleaseCount(*)
{
    global LauncherUnreadReleaseJob, LauncherObservedUpdateVersion, LauncherPublishedVersions
    global LauncherPublishedHistoryVersion, LauncherPublishedHistoryChecked
    job := LauncherUnreadReleaseJob
    if !IsObject(job)
    {
        SetTimer(PollLauncherUnreadReleaseCount, 0)
        return
    }
    if A_TickCount - job.Start > 60000
    {
        if !job.HasOwnProp("StopPending")
            LogLauncherEvent("UPDATE | Unread published-release count timed out.")
        StopLauncherUnreadReleaseCount()
        return
    }
    if GameProcessWaitState(job.ProcessHandle) != "exited"
        return
    Critical("On")
    if job != LauncherUnreadReleaseJob
        return
    SetTimer(PollLauncherUnreadReleaseCount, 0)
    closed := false
    try
    {
        closed := StopMacroImportWorker(job)
        if !closed
        {
            SetTimer(PollLauncherUnreadReleaseCount, 1000)
            return
        }
        LauncherUnreadReleaseJob := 0
        if !FileExist(job.ReleaseFile) || !FileExist(job.HotfixFile)
            throw Error("GitHub published-history scan did not complete.")
        records := []
        AddPublishedNoteRecords(FileRead(job.ReleaseFile, "UTF-8"), records)
        AddPublishedNoteRecords(FileRead(job.HotfixFile, "UTF-8"), records)
        latestFound := false
        for record in records
            if record.Version = job.Latest
                latestFound := true
        if !latestFound
            throw Error("Unread count did not include the verified latest release.")
        if LauncherObservedUpdateVersion = job.Latest
        {
            LauncherPublishedVersions := records
            LauncherPublishedHistoryVersion := job.Latest
            LauncherPublishedHistoryChecked := A_TickCount
            unread := CountUnseenPublishedUpdateRecords(records, job.Installed)
            SetLauncherUpdateAvailable(true, job.Latest, unread.Count)
            LogLauncherEvent("UPDATE | Verified " unread.Count " unread published release(s).")
        }
    }
    catch Error as err
        LogLauncherEvent("UPDATE | Unread published-release count unavailable (" Type(err) ").")
    finally
        if closed
            CleanupUnreadReleaseCountFiles(job)
}

CleanupUnreadReleaseCountFiles(job)
{
    try FileDelete(job.ReleaseFile)
    try FileDelete(job.HotfixFile)
}

; Per-version receipts persist in settings.ini without removing the
; release entry. Reading the current offered version does not clear older
; unread versions. The legacy scalar is used only for the *exact* old receipt.
IsPublishedVersionRead(version, fixturePath := "")
{
    global DataFile
    ParseTes3npVersion(version)
    path := fixturePath != "" ? fixturePath : DataFile
    if IniRead(path, "ReadPublishedVersions", version, "") = "1"
        return true
    return IniRead(path, "Updates", "LastAutoPreviewVersion", "") = version
}

MarkPublishedVersionRead(version, offered := false, fixturePath := "")
{
    global DataFile, AppDataDirectory
    ParseTes3npVersion(version)
    if fixturePath = ""
        DirCreate(AppDataDirectory)
    path := fixturePath != "" ? fixturePath : DataFile
    entries := [["1", "ReadPublishedVersions", version]]
    if offered
        entries.Push([version, "Updates", "LastAutoPreviewVersion"])
    WriteLauncherSettings(entries, path)
}

; A Map of read versions may be supplied by native offline regression tests.
CountUnseenPublishedUpdateRecords(records, installed, seenState := 0)
{
    unique := Map()
    unread := 0
    for record in records
    {
        version := record.Version
        if unique.Has(version) || GetLauncherUpdateKind(installed, version) = ""
            continue
        unique[version] := true
        read := IsObject(seenState) ? seenState.Has(version) : IsPublishedVersionRead(version)
        if !read
            unread += 1
    }
    return {Count: unread}
}

; A newly validated offer counts immediately; previously verified earlier
; versions retain their independent read receipts.
CountLauncherOfferUnread(records, installed, latest, seenState := 0)
{
    offered := [{Version: latest}]
    for record in records
        if record.Version = latest || GetLauncherUpdateKind(record.Version, latest) != ""
            offered.Push(record)
    return CountUnseenPublishedUpdateRecords(offered, installed, seenState)
}

; Recount the same verified records that remain visible in the menu.
; A delayed background scan also checks the latest read receipts before it
; can repaint the footer, so it cannot resurrect cleared notifications.
RefreshLauncherPublishedUnreadCount(versions := 0, latest := "")
{
    global AppConfig, LauncherPublishedVersions, LauncherObservedUpdateVersion
    ; A temporarily unavailable changelog must not discard previously
    ; verified history or make older unread notifications disappear.
    ; An explicit empty list means that this offer has no missed updates.
    ; A default numeric 0 still means keep the previous verified history.
    if IsObject(versions)
        LauncherPublishedVersions := versions
    if latest = ""
        latest := LauncherObservedUpdateVersion
    if latest = ""
        return
    count := CountLauncherOfferUnread(LauncherPublishedVersions, AppConfig.Version, latest).Count
    SetLauncherUpdateAvailable(true, latest, count)
}

HasSeenUpdateAutoPreview(version)
{
    global DataFile
    if IsPublishedVersionRead(version)
        return true
    ; Automatic popup suppression stays monotonic if a stale manifest
    ; temporarily advertises an older release. This does NOT mark older
    ; historical versions read or subtract them from the footer count.
    seen := IniRead(DataFile, "Updates", "LastAutoPreviewVersion", "")
    if seen = ""
        return false
    try
    {
        if ParseTes3npVersion(seen).Channel = ParseTes3npVersion(version).Channel
            return CompareUpdateNoteVersions(seen, version) >= 0
    }
    catch Error
        return false
    return false
}

AutoPreviewNewUpdate(version, *)
{
    global LauncherGui, UpdateBusy, LauncherObservedUpdateVersion, LauncherDataResetting
    if LauncherDataResetting
        return
    if UpdateBusy || LauncherObservedUpdateVersion != version || HasSeenUpdateAutoPreview(version)
        return
    if !IsObject(LauncherGui) || !DllCall("user32\IsWindowVisible", "Ptr", LauncherGui.Hwnd)
        return
    CheckForUpdates()
}

CheckForUpdates(*)
{
    global AppConfig, UpdateBusy, LauncherGui, DataFile
    if UpdateBusy {
        LogLauncherEvent("UPDATE | Check ignored because another update operation is active.")
        return
    }
    UpdateBusy := true
    CancelLauncherAvailabilityRequest()
    StopLauncherUnreadReleaseCount()
    staged := ""
    handedOff := false
    failureMode := "error"
    LogLauncherEvent("UPDATE | Checking trusted update manifest. Current: v" AppConfig.Version ".")
    try {
        manifest := ParseAndValidateUpdateManifest(DownloadUpdateText(GetUpdateManifestUrl(AppConfig.Version)), AppConfig.Version)
        latest := manifest.version
        kind := GetLauncherUpdateKind(AppConfig.Version, latest)
        LogLauncherEvent("UPDATE | Manifest validated. Current: v" AppConfig.Version " | Latest: v" latest ".")
        if !manifest.updateEnabled {
            SetLauncherUpdateAvailable(false)
            LogLauncherEvent("UPDATE | Automatic installation disabled by release metadata.")
            ShowUpdateStatusPanel("disabled", AppConfig.Version, latest)
            return
        }
        if kind = "" {
            SetLauncherUpdateAvailable(false)
            LogLauncherEvent("UPDATE | SUCCESS | Launcher is up to date.")
            ShowUpdateStatusPanel("current", AppConfig.Version)
            return
        }
        ; Entering the preview marks only the offered release as read.
        ; Older published versions stay unread until individually clicked
        ; or cleared by the user's explicit Clear action.
        LogLauncherEvent("UPDATE | Update available: v" latest ".")
        ; Viewing the update preview never downloads, stages, or installs files.
        choice := ShowUpdatePreview(AppConfig.Version, latest, manifest.channel, kind)
        ; Update Now is the explicit user action that authorizes download,
        ; verification, and installation. Do not add redundant prompts.
        if choice = "Yes" {
            failureMode := "download"
            ; The shared loading card advances once for each of six phases.
            BeginInterfaceUpdate(LauncherGui, "Downloading update...", true, 6)
            try {
                staged := DownloadAndStageUpdate(manifest, &failureMode)
                SetInterfaceLoadingText("Ready to install!")
            } finally EndInterfaceUpdate()
            LogLauncherEvent("UPDATE | READY | Verified update staged for v" latest ".")
            ; Keep the established transactional worker and startup rollback.
            StartTransactionalUpdate(manifest.version, staged)
            handedOff := true
            LogLauncherEvent("UPDATE | Transactional installer started for v" latest ".")
            ExitApp(0)
        } else {
            LogLauncherEvent("UPDATE | User deferred update v" latest "; unread indicator remains hidden until a newer update.")
        }
    } catch Error as err {
        LogLauncherEvent("ERROR | UPDATE | " Type(err))
        ShowUpdateStatusPanel(failureMode, AppConfig.Version)
    } finally {
        if !handedOff
            CTLauncherReopenOwner()
        if staged != "" && !handedOff
            DeleteLauncherStagingTree(staged)
        UpdateBusy := false
    }
}

DownloadUpdateText(url)
{
    request := ComObject("WinHttp.WinHttpRequest.5.1")
    request.SetTimeouts(5000, 5000, 10000, 10000)
    request.Open("GET", url, false)
    request.SetRequestHeader("User-Agent", "tes3np updater")
    request.SetRequestHeader("Cache-Control", "no-cache")
    request.SetRequestHeader("Pragma", "no-cache")
    request.Send()
    if request.Status != 200
        throw Error("Update metadata returned HTTP " request.Status ".")
    return request.ResponseText
}
