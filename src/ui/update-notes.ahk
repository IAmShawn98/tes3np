; Load release notes and display them in the update dialogs' scrollable viewport.

ReadBundledVersionNotes(version)
{
    changelog := A_ScriptDir "\RELEASE_NOTES.md"
    try content := StrReplace(FileRead(changelog, "UTF-8"), "`r", "")
    catch
        return ""
    collecting := false
    notes := ""
    for line in StrSplit(content, "`n") {
        if RegExMatch(line, "^##[ \t]+") {
            if collecting
                break
            collecting := RegExMatch(line, "^##[ \t]+v(\S+)", &heading) && heading[1] = version
            continue
        }
        if collecting
            notes .= line "`n"
    }
    return Trim(notes, " `t`n")
}

ReadVersionReleaseNotes(version)
{
    bundled := ReadBundledVersionNotes(version)
    return bundled != "" ? bundled : ReadPublishedVersionNotes(version)
}

ReadPublishedVersionNotes(version)
{
    global BundledResourceRoot
    script := (A_IsCompiled ? BundledResourceRoot : A_ScriptDir) "\scripts\fetch-release-notes.ps1"
    unavailable := "Release notes for v" version " are currently unavailable. Check GitHub Releases for details."
    if !FileExist(script)
        return unavailable
    output := A_Temp "\tes3np-notes-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount ".txt"
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    command := '"' powershell '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' script
        . '" -Version "' version '" -OutputPath "' output '"'
    try {
        if RunWait(command, A_ScriptDir, "Hide") != 0 || !FileExist(output)
            return unavailable
        return FileRead(output, "UTF-8")
    } catch Error {
        return unavailable
    } finally {
        try FileDelete(output)
    }
}


; Read published base releases and dated hotfixes from actual GitHub
; publications. Missing history is never presented as if it were complete.
ReadPublishedUpdateHistory(installedVersion, latestVersion)
{
    global BundledResourceRoot
    script := (A_IsCompiled ? BundledResourceRoot : A_ScriptDir) "\scripts\fetch-release-notes.ps1"
    unavailable := "Published release history is unavailable. See GitHub Releases for complete details."
    result := {Release: unavailable, Hotfix: unavailable}
    if !FileExist(script)
        return result
    prefix := A_Temp "\tes3np-history-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount
    featureFile := prefix "-releases.txt"
    hotfixFile := prefix "-hotfixes.txt"
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    command := '"' powershell '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' script
        . '" -InstalledVersion "' installedVersion '" -LatestVersion "' latestVersion
        . '" -ReleaseOutputPath "' featureFile '" -HotfixOutputPath "' hotfixFile '"'
    try
    {
        if RunWait(command, A_ScriptDir, "Hide") != 0 || !FileExist(featureFile) || !FileExist(hotfixFile)
            return result
        result.Release := FileRead(featureFile, "UTF-8")
        result.Hotfix := FileRead(hotfixFile, "UTF-8")
        return result
    }
    catch Error
        return result
    finally
    {
        try FileDelete(featureFile)
        try FileDelete(hotfixFile)
    }
}


; A GitHub tag can outlive its historical Release page when the one
; current prerelease record is retagged. Link to the website's per-version
; history anchors for this consolidated .21-alpha family only.
GetPublishedVersionNotesUrl(version)
{
    if version = "0.1.21-alpha"
        return "https://iamshawn98.github.io/tes3np/#base-v0.1.21-alpha"
    if RegExMatch(version, "^0\.1\.21-alpha\.[1-9][0-9]*$")
        return "https://iamshawn98.github.io/tes3np/#patch-v" version
    return "https://github.com/IAmShawn98/tes3np/releases/tag/v" version
}

; An update preview includes only the missed published versions.
ReadPublishedCategorizedUpdateNotes(installedVersion, latestVersion, separateLatest := false)
{
    history := ReadPublishedUpdateHistory(installedVersion, latestVersion)
    unavailable := "Published release history is unavailable. See GitHub Releases for complete details."
    if InStr(history.Release, unavailable) || InStr(history.Hotfix, unavailable)
        return separateLatest ? EmptyPublishedPreviewSections(unavailable) : unavailable
    try {
        records := []
        AddPublishedNoteRecords(history.Release, records)
        AddPublishedNoteRecords(history.Hotfix, records)
        if !records.Length
            return separateLatest ? EmptyPublishedPreviewSections(unavailable) : unavailable
        ; Merge the two published lists newest-first without changing content.
        Loop records.Length {
            index := 1
            while index < records.Length {
                if CompareUpdateNoteVersions(records[index].Version, records[index + 1].Version) < 0 {
                    current := records[index]
                    records[index] := records[index + 1]
                    records[index + 1] := current
                }
                index += 1
            }
        }
        if separateLatest
            return BuildPublishedPreviewSections(records)
        return BuildCategorizedUpdateNotes(records)
    } catch Error {
        return separateLatest ? EmptyPublishedPreviewSections(unavailable) : unavailable
    }
}

EmptyPublishedPreviewSections(message)
{
    return {Title: "", Compact: message, Expanded: message, Latest: message,
        EarlierCount: 0, EarlierLabels: [], MissedVersions: [], HistoryVerified: false}
}

; Only the newest missed published release is expanded initially. All earlier
; missed releases remain available by clicking the preview's optional toggle.
; This uses the same verified publication history, not bundled/unpublished data.
BuildPublishedPreviewSections(records)
{
    if !records.Length
        return EmptyPublishedPreviewSections("Published release history is unavailable.")
    newest := records[1]
    title := (newest.Hotfix ? "Latest Patch — v" : "Latest Release — v") newest.Version
    compact := BuildCategorizedUpdateNotes([newest], false)
    latestNotes := compact
    expanded := compact
    earlierLabels := []
    ; The currently offered release is NOT missed. Only older published
    ; releases still newer than the installation belong in this section.
    ; Keep authoritative per-version links and independent read receipts.
    missedVersions := []
    for index, record in records
    {
        if index = 1
            continue
        missedVersions.Push({Version: record.Version, Label: "v" record.Version,
            Url: GetPublishedVersionNotesUrl(record.Version)})
    }
    earlierCount := records.Length - 1
    if earlierCount > 0
    {
        compact .= "`n`n### Earlier updates included"
        compact .= "`nYou also missed " earlierCount " earlier " (earlierCount = 1 ? "update." : "updates.")
        expanded .= "`n`n### Earlier updates included"
        Loop earlierCount
        {
            oldRecord := records[A_Index + 1]
            earlierLabels.Push("v" oldRecord.Version)
            compact .= "`n- " oldRecord.Label
            expanded .= "`n`n#### " oldRecord.Label
                . "`n" BuildCategorizedUpdateNotes([oldRecord], false)
        }
    }
    return {Title: title, Compact: compact, Expanded: expanded,
        Latest: latestNotes, EarlierCount: earlierCount, EarlierLabels: earlierLabels,
        MissedVersions: missedVersions, HistoryVerified: true}
}

AddPublishedNoteRecords(history, records)
{
    active := 0
    for line in StrSplit(StrReplace(history, "`r", ""), "`n") {
        if RegExMatch(line, "^###[ `t]+v(\S+)", &match) {
            version := match[1]
            info := ParseTes3npVersion(version)
            active := {Version: version, Label: Trim(SubStr(line, 5)),
                Hotfix: info.Hotfix > 0, Notes: ""}
            records.Push(active)
        } else if IsObject(active) {
            active.Notes .= line "`n"
        }
    }
}

CompareUpdateNoteVersions(left, right)
{
    a := ParseTes3npVersion(left)
    b := ParseTes3npVersion(right)
    for index, number in a.Feature {
        if number != b.Feature[index]
            return number > b.Feature[index] ? 1 : -1
    }
    return a.Hotfix = b.Hotfix ? 0 : a.Hotfix > b.Hotfix ? 1 : -1
}

; Use the bundled changelog for the installed base release and every installed
; hotfix. Do not show an uninstalled version or rely on GitHub when offline.
ReadInstalledCumulativeNotes(version)
{
    base := GetTes3npOriginalVersion(version)
    info := ParseTes3npVersion(version)
    records := []
    Loop info.Hotfix + 1 {
        number := A_Index - 1
        entryVersion := number = 0 ? base : base "." number
        notes := ReadBundledVersionNotes(entryVersion)
        if notes = "" {
            if number = 0
                notes := ReadPublishedVersionNotes(base)
            if notes = "" || InStr(notes, "currently unavailable")
                return "Complete release notes for v" version " are unavailable. See GitHub Releases."
        }
        records.Push({Version: entryVersion, Label: "v" entryVersion,
            Hotfix: number > 0, Notes: notes})
    }
    return BuildInstalledVersionNotes(records)
}

; Keep the installed hotfix visible immediately, rather than burying it
; below the original release under shared category headings. The single
; scrolling viewport and the published-update preview remain unchanged.
BuildInstalledVersionNotes(records)
{
    result := ""
    Loop records.Length {
        record := records[records.Length - A_Index + 1]
        if !record.Hotfix
            title := "Base Release"
        else if A_Index = 1
            title := "Latest Patch"
        else
            title := "Earlier Patch"
        details := BuildCategorizedUpdateNotes([record], false)
        if result != ""
            result .= "`n`n"
        result .= "## " title " — " record.Label "`n`n" details
    }
    return result != "" ? result : "Release notes are unavailable. See GitHub Releases."
}

NoteCategoryName(heading)
{
    switch heading {
        case "New Features", "Improvements", "Removed Features", "Other Changes":
            return heading
        ; Historical release notes may use "Hotfixes". Keep their content,
        ; but display all fixes under Bug Fixes: "hotfix" is a release type.
        case "Bug Fixes", "Fixed", "Hotfixes":
            return "Bug Fixes"
        case "Install":
            return ""
        default:
            return heading
    }
}

; Preserve each change's original category and show its source version/date.
BuildCategorizedUpdateNotes(records, includeVersionHeadings := true)
{
    ; Custom named feature sections keep their titles and discovery order.
    ; The standard categories remain in their established positions.
    order := ["New Features", "Improvements", "Removed Features", "Other Changes", "Bug Fixes"]
    combined := Map()
    for category in order
        combined[category] := []
    for record in records {
        current := ""
        sections := Map()
        for category in order
            sections[category] := []
        for rawLine in StrSplit(StrReplace(record.Notes, "`r", ""), "`n") {
            line := Trim(rawLine)
            if RegExMatch(line, "^###[ `t]+(.+)$", &heading) {
                current := NoteCategoryName(heading[1])
                if current != "" && !combined.Has(current) {
                    order.InsertAt(order.Length - 2, current)
                    combined[current] := []
                }
                if current != "" && !sections.Has(current)
                    sections[current] := []
                continue
            }
            if current = ""
                continue
            if RegExMatch(line, "^[-*+][ `t]+(.+)$", &bullet)
                sections[current].Push("- " bullet[1])
            else if line != ""
                sections[current].Push(line)
        }
        for category in order {
            if !sections[category].Length
                continue
            part := includeVersionHeadings ? "#### " record.Label : ""
            for bullet in sections[category]
                part .= (part = "" ? "" : "`n") bullet
            combined[category].Push(part)
        }
    }
    output := ""
    for category in order {
        if !combined[category].Length
            continue
        if output != ""
            output .= "`n`n"
        output .= "### " category
        for part in combined[category]
            output .= "`n`n" part
    }
    return output != "" ? output : "Release notes are unavailable. See GitHub Releases."
}

GetTes3npOriginalVersion(version)
{
    info := ParseTes3npVersion(version)
    feature := info.Feature[1] "." info.Feature[2] "." info.Feature[3]
    ; Legacy live builds used unsuffixed base release tags.
    return info.Channel = "live" && !InStr(version, "-live") ? feature : feature "-" info.Channel
}

ReleaseNoteFits(control, text, maxWidth)
{
    extent := ReleaseNoteTextWidth(control, text)
    return extent >= 0 && extent <= maxWidth
}

ReleaseNoteTextWidth(control, text)
{
    ; Measure in the label's font so wrapping follows the rendered width.
    if text = ""
        return 0
    hFont := DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr") ; WM_GETFONT
    dc := DllCall("user32\GetDC", "Ptr", control.Hwnd, "Ptr")
    if !dc
        return -1
    oldFont := hFont ? DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", hFont, "Ptr") : 0
    size := Buffer(8, 0)
    success := DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "Str", text,
        "Int", StrLen(text), "Ptr", size, "Int")
    if oldFont
        DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldFont)
    DllCall("user32\ReleaseDC", "Ptr", control.Hwnd, "Ptr", dc)
    return success ? NumGet(size, 0, "Int") : -1
}

WrapReleaseNoteLines(line, control, maxWidth)
{
    parts := []
    remaining := Trim(line)
    while remaining != "" {
        if ReleaseNoteFits(control, remaining, maxWidth) {
            parts.Push(remaining)
            break
        }
        ; Break on the last word boundary which actually fits on screen.
        splitAt := 0
        pos := 1
        while (pos := InStr(remaining, " ", , pos)) {
            if !ReleaseNoteFits(control, SubStr(remaining, 1, pos - 1), maxWidth)
                break
            splitAt := pos
            pos += 1
        }
        if splitAt > 0 {
            parts.Push(RTrim(SubStr(remaining, 1, splitAt - 1)))
            remaining := LTrim(SubStr(remaining, splitAt + 1))
            continue
        }
        ; Even exceptionally long unbroken tokens must not be clipped.
        cut := 1
        while cut < StrLen(remaining) && ReleaseNoteFits(control, SubStr(remaining, 1, cut + 1), maxWidth)
            cut += 1
        parts.Push(SubStr(remaining, 1, cut))
        remaining := LTrim(SubStr(remaining, cut + 1))
    }
    return parts
}

; Render plain category headings and bullet points, as shown in RELEASE_NOTES.md.
; Each on-screen row is measured in the real control font before scrolling.
BuildStyledReleaseNoteRows(content, measureRow, maxWidth, premium := false, compact := false, scale := 1.0)
{
    rows := []
    paragraphBreak := false
    previousKind := ""
    for entry in StrSplit(StrReplace(content, "`r", ""), "`n") {
        line := Trim(entry)
        if line = "" {
            paragraphBreak := true
            continue
        }
        kind := "body", bullet := false
        if RegExMatch(line, "^#{1,6}\s+") {
            line := RegExReplace(line, "^#{1,6}\s+", "")
            kind := "heading"
        } else if RegExMatch(line, "^[-*+]\s+") {
            bullet := true
            line := StrReplace(RegExReplace(line, "^[-*+]\s+", ""), "**", "")
        }
        SetAccessibleTextFont(measureRow, UpdateNoteFont(kind, premium, compact, scale), UpdateNoteFontFace(kind, premium))
        ; Reserve the actual bullet-prefix width, not guessed spaces. Every
        ; continuation uses the same text start and remaining measured width.
        indent := bullet ? Max(0, ReleaseNoteTextWidth(measureRow, "• ")) : 0
        indent := Min(indent, Max(0, maxWidth - 1))
        gap := ""
        if rows.Length {
            if kind = "heading"
                gap := "section"
            else if previousKind = "heading"
                gap := "heading-body"
            else if bullet && previousKind = "bullet"
                gap := "bullet"
            else if paragraphBreak
                gap := "paragraph"
            else if bullet
                gap := "bullet"
        }
        for index, part in WrapReleaseNoteLines(line, measureRow, Max(1, maxWidth - indent)) {
            display := bullet && index = 1 ? "• " part : part
            rows.Push({Text: display, Kind: kind, GapBefore: index = 1 ? gap : "",
                Indent: bullet && index > 1 ? indent : 0})
        }
        previousKind := bullet ? "bullet" : kind
        paragraphBreak := false
    }
    SetAccessibleTextFont(measureRow, UpdateNoteFont("body", premium, compact, scale), UpdateNoteFontFace("body", premium))
    if !rows.Length
        rows.Push({Text: "No release notes available.", Kind: "body", GapBefore: "", Indent: 0})
    return rows
}

; The forward painter and reverse last-page calculation share exact gaps.
; One semantic spacing policy for installed and published release notes.
; Values are logical pixels, scaled once; Markdown needs no layout hacks.
ReleaseNoteSpacing(scale, compact := false)
{
    px := (value) => Round(value * scale)
    return {Line: compact ? Max(0, px(1)) : Max(1, px(2)),
        Section: compact ? Max(2, px(8)) : Max(2, px(16)),
        HeadingBody: compact ? Max(1, px(5)) : Max(1, px(10)),
        Paragraph: compact ? Max(1, px(2)) : Max(1, px(4)),
        Bullet: compact ? Max(1, px(2)) : Max(1, px(3))}
}

ReleaseNoteRowGap(entry, spacing)
{
    switch entry.GapBefore {
        case "section": return spacing.Section
        case "heading-body": return spacing.HeadingBody
        case "paragraph": return spacing.Paragraph
        case "bullet": return spacing.Bullet
    }
    return 0
}

; Both initial and replacement content use exactly the same last-page math.
ReleaseNoteLastOffset(lines, rowHeight, viewportHeight, spacing)
{
    lastOffset := lines.Length
    used := rowHeight
    while lastOffset > 1 {
        nextHeight := used + rowHeight + spacing.Line + ReleaseNoteRowGap(lines[lastOffset], spacing)
        if nextHeight > viewportHeight
            break
        used := nextHeight
        lastOffset -= 1
    }
    return lastOffset
}

UpdateNotesMouseWheel(viewportHwnd, page, refresh, wParam, lParam, msg, hwnd)
{
    ; A global WM_MOUSEWHEEL handler can run after its dialog is destroyed.
    ; Keep the captured HWND rather than dereferencing a dead GUI control.
    if page.Closed || !DllCall("user32\IsWindow", "Ptr", viewportHwnd, "Int")
        return
    mx := (lParam & 0xFFFF) << 48 >> 48
    my := ((lParam >> 16) & 0xFFFF) << 48 >> 48
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetWindowRect", "Ptr", viewportHwnd, "Ptr", bounds)
        return
    if mx < NumGet(bounds, 0, "Int") || mx >= NumGet(bounds, 8, "Int")
        || my < NumGet(bounds, 4, "Int") || my >= NumGet(bounds, 12, "Int")
        return
    delta := (wParam >> 16) << 48 >> 48
    page.Offset += delta > 0 ? -3 : 3
    refresh()
    return 0
}

UpdateNotesDragMove(drag, page, refresh)
{
    if !drag.Active
        return
    if page.Closed || !DllCall("user32\IsWindow", "Ptr", drag.PanelHwnd, "Int")
    {
        drag.Active := false
        SetTimer(drag.Timer, 0)
        return
    }
    if !GetKeyState("LButton", "P") {
        drag.Active := false
        SetTimer(drag.Timer, 0)
        DllCall("user32\ReleaseCapture")
        return
    }
    cursor := Buffer(8, 0)
    DllCall("user32\GetCursorPos", "Ptr", cursor)
    mouseY := NumGet(cursor, 4, "Int")
    maxOffset := page.MaxOffset
    ; Mouse coordinates are physical pixels; use the actual on-screen track size.
    travel := Max(1, drag.TrackPixels - drag.ThumbPixels)
    page.Offset := 1 + Round((mouseY - drag.StartY) * (maxOffset - 1) / travel) + drag.StartOffset - 1
    refresh()
}

StartUpdateNotesDrag(panelHwnd, thumbHwnd, trackHwnd, drag, page, refresh, wParam, lParam, msg, hwnd)
{
    ; WM_LBUTTONDOWN may be dispatched between Destroy() and unregister().
    ; Native HWND checks avoid the "Gui has no window" fatal error.
    if page.Closed || page.MaxOffset <= 1
        || !DllCall("user32\IsWindow", "Ptr", panelHwnd, "Int")
        return
    ; Hit-test the thumb by screen position because the press can reach its parent.
    if DllCall("user32\GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") != panelHwnd
        && hwnd != panelHwnd
        return
    cursor := Buffer(8, 0)
    if !DllCall("user32\GetCursorPos", "Ptr", cursor)
        return
    mouseX := NumGet(cursor, 0, "Int")
    mouseY := NumGet(cursor, 4, "Int")
    trackRect := Buffer(16, 0)
    thumbRect := Buffer(16, 0)
    if !DllCall("user32\GetWindowRect", "Ptr", trackHwnd, "Ptr", trackRect)
        || !DllCall("user32\GetWindowRect", "Ptr", thumbHwnd, "Ptr", thumbRect)
        return
    ; Make the slender gold handle easier to grab without changing its design.
    if mouseX < NumGet(trackRect, 0, "Int") - 5
        || mouseX > NumGet(trackRect, 8, "Int") + 5
        || mouseY < NumGet(thumbRect, 4, "Int") - 3
        || mouseY > NumGet(thumbRect, 12, "Int") + 3
        return
    drag.Active := true
    drag.StartY := mouseY
    drag.StartOffset := page.Offset
    drag.TrackPixels := NumGet(trackRect, 12, "Int") - NumGet(trackRect, 4, "Int")
    drag.ThumbPixels := NumGet(thumbRect, 12, "Int") - NumGet(thumbRect, 4, "Int")
    DllCall("user32\SetCapture", "Ptr", panelHwnd)
    drag.Timer := UpdateNotesDragMove.Bind(drag, page, refresh)
    SetTimer(drag.Timer, 16)
    return 0
}

; Release-note rows used to rely on Static's independent background erasure.
; In a gold-backed prompt, moving or changing their text could expose a gold
; rectangle for a single DWM frame. Keep the proven native row sizing, text
; wrapping, scroll math, and control accessibility; paint each row's dark face
; and its text together in ONE buffered transfer, using its actual font.
AttachUpdateNoteRowPainter(row, premium, compact)
{
    global UpdateNoteRowPaintCallback, UpdateNoteRowPaintState
    if !IsSet(UpdateNoteRowPaintState)
        UpdateNoteRowPaintState := Map()
    if !IsSet(UpdateNoteRowPaintCallback)
        UpdateNoteRowPaintCallback := CallbackCreate(UpdateNoteRowWindowProc, "Fast", 6)
    handle := row.Hwnd
    UpdateNoteRowPaintState[handle] := {Control: row, Kind: "body", Premium: premium, Compact: compact}
    if !DllCall("comctl32\SetWindowSubclass", "Ptr", handle, "Ptr", UpdateNoteRowPaintCallback, "UPtr", 1, "UPtr", 0, "Int")
    {
        UpdateNoteRowPaintState.Delete(handle)
        throw OSError()
    }
}

UpdateNoteRowWindowProc(handle, message, wParam, lParam, subclassId, reference)
{
    global UpdateNoteRowPaintState, UpdateNoteRowPaintCallback
    if message = 0x0082 ; WM_NCDESTROY: HWNDs are reused, never leave stale records
    {
        if UpdateNoteRowPaintState.Has(handle)
            UpdateNoteRowPaintState.Delete(handle)
        DllCall("comctl32\RemoveWindowSubclass", "Ptr", handle, "Ptr", UpdateNoteRowPaintCallback, "UPtr", 1)
    }
    if UpdateNoteRowPaintState.Has(handle)
    {
        if message = 0x0014 ; WM_ERASEBKGND; the buffered frame fills its own dark face
            return 1
        if message = 0x000F ; WM_PAINT
        {
            paint := Buffer(A_PtrSize = 8 ? 72 : 64, 0)
            dc := DllCall("user32\BeginPaint", "Ptr", handle, "Ptr", paint, "Ptr")
            if dc
            {
                try PaintBufferedUpdateNoteRow(handle, dc)
                finally DllCall("user32\EndPaint", "Ptr", handle, "Ptr", paint)
            }
            return 0
        }
        if message = 0x0318 ; WM_PRINTCLIENT for print/screenshot and native smoke tests
        {
            if wParam
                PaintBufferedUpdateNoteRow(handle, wParam)
            return 0
        }
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", handle, "UInt", message,
        "Ptr", wParam, "Ptr", lParam, "Ptr")
}

PaintBufferedUpdateNoteRow(handle, targetDC)
{
    global UpdateNoteRowPaintState
    if !targetDC || !UpdateNoteRowPaintState.Has(handle)
        return
    state := UpdateNoteRowPaintState[handle]
    rect := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", handle, "Ptr", rect, "Int")
        return
    width := NumGet(rect, 8, "Int"), height := NumGet(rect, 12, "Int")
    if width <= 0 || height <= 0
        return
    memoryDC := DllCall("gdi32\CreateCompatibleDC", "Ptr", targetDC, "Ptr")
    if !memoryDC
        return
    bitmap := 0, oldBitmap := 0, brush := 0, oldFont := 0
    try
    {
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", targetDC, "Int", width, "Int", height, "Ptr")
        if !bitmap
            return
        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", bitmap, "Ptr")
        brush := DllCall("gdi32\CreateSolidBrush", "UInt", 0x081017, "Ptr") ; #171008 (COLORREF BGR)
        if brush
            DllCall("user32\FillRect", "Ptr", memoryDC, "Ptr", rect, "Ptr", brush)
        font := DllCall("user32\SendMessageW", "Ptr", handle, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
        if font
            oldFont := DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", font, "Ptr")
        DllCall("gdi32\SetBkMode", "Ptr", memoryDC, "Int", 1) ; TRANSPARENT on our dark bitmap
        color := state.Kind = "heading" ? (state.Premium || state.Compact ? 0x6EC9F5 : 0x70BEE7)
            : (state.Premium || state.Compact ? 0xDCF0FF : 0xD6E9F4)
        DllCall("gdi32\SetTextColor", "Ptr", memoryDC, "UInt", color)
        ; The layout engine has already wrapped each text line and measured its
        ; font. Do not change its height or positioning as the rejected fix did.
        DllCall("user32\DrawTextW", "Ptr", memoryDC, "WStr", state.Control.Text,
            "Int", -1, "Ptr", rect, "UInt", 0x0820) ; DT_SINGLELINE | DT_NOPREFIX
        DllCall("gdi32\BitBlt", "Ptr", targetDC, "Int", 0, "Int", 0, "Int", width, "Int", height,
            "Ptr", memoryDC, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
    }
    finally
    {
        if oldFont
            DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", oldFont, "Ptr")
        if brush
            DllCall("gdi32\DeleteObject", "Ptr", brush)
        if oldBitmap
            DllCall("gdi32\SelectObject", "Ptr", memoryDC, "Ptr", oldBitmap, "Ptr")
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        DllCall("gdi32\DeleteDC", "Ptr", memoryDC)
    }
}

UpdateNoteFont(kind, premium := false, compact := false, scale := 1.0)
{
    if compact
    {
        ; Compact sample and real preview use smaller, actually scaled type.
        ; Version Status and existing menu tests still use the original font.
        size := Max(5, Round((kind = "heading" ? 12 : 11) * scale))
        return "s" size (kind = "heading" ? " Bold cF5C96E" : " Norm cFFF0DC")
    }
    if premium
        return kind = "heading" ? "s12 Bold cF5C96E" : "s11 Norm cFFF0DC"
    return kind = "heading" ? "s12 Bold cE7BE70" : "s11 Norm cF4E9D6"
}

UpdateNoteFontFace(kind, premium := false)
{
    return LauncherThemeFont()
}

ReleaseNoteLineHeight(control)
{
    hwnd := control.Hwnd
    font := DllCall("SendMessageW", "Ptr", hwnd, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
    dc := DllCall("user32\GetDC", "Ptr", hwnd, "Ptr")
    if !dc
        throw OSError()
    previous := font ? DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font, "Ptr") : 0
    try {
        metrics := Buffer(60, 0) ; TEXTMETRICW
        if !DllCall("gdi32\GetTextMetricsW", "Ptr", dc, "Ptr", metrics, "Int")
            throw OSError()
        return NumGet(metrics, 0, "Int") ; tmHeight
    } finally {
        if previous
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", previous)
        DllCall("user32\ReleaseDC", "Ptr", hwnd, "Ptr", dc)
    }
}

AddUpdateNotesViewport(panel, notes, scale, switcher := 0, topExtra := 0, bottomExtra := 0, premium := false, compactLayout := false, fixedEarlier := false)
{
    ; The taller update preview reflows the same existing viewport without
    ; changing the verified Version Status geometry (both extras default 0).
    px := (value) => Round(value * scale)
    ; Compact preview uses the real 560px gold card. When missed releases
    ; exist, reserve a full four-row lower list; the upper notes retain their
    ; own independently scrollable viewport and arrow buttons.
    ; The compact scroll hit area must remain INSIDE the existing outer
    ; changelog frame (x20..580), never paint over its gold edge or header.
    viewX := compactLayout ? 23 : 28
    viewY := compactLayout ? 168 + topExtra : 158 + topExtra
    viewWidth := compactLayout ? 554 : 744
    viewHeight := compactLayout ? (fixedEarlier ? 141 : 326) + bottomExtra : 367 + bottomExtra - topExtra
    viewport := panel.Add("Text", "x" px(viewX) " y" px(viewY)
        . " w" px(viewWidth) " h" px(viewHeight)
        . (compactLayout ? " Background171008" : " BackgroundC5A45C"))
    ; The preview already has one continuous outer gold changelog frame.
    ; A second frame directly beneath Latest Patch looked like a separate
    ; box and stole vertical space; Version Status retains its old frame.
    if !compactLayout
        panel.Add("Text", "x" px(viewX + 2) " y" px(viewY + 2)
            . " w" px(viewWidth - 4) " h" px(viewHeight - 4) " Background171008")
    firstY := px(compactLayout ? 178 + topExtra : 170 + topExtra)
    bottomY := px(compactLayout ? (fixedEarlier ? 309 : 480) + topExtra + bottomExtra : 516 + bottomExtra)
    left := px(compactLayout ? 40 : 42)
    width := px(compactLayout ? 507 : 686)
    SetAccessibleTextFont(panel, UpdateNoteFont("body", premium, compactLayout, scale), UpdateNoteFontFace("body", premium))
    sample := panel.Add("Text", "Hidden x" left " y" firstY " w" width " h1 Background171008 +0x80", "")
    bodyHeight := ReleaseNoteLineHeight(sample)
    SetAccessibleTextFont(sample, UpdateNoteFont("heading", premium, compactLayout, scale), UpdateNoteFontFace("heading", premium))
    rowHeight := Max(bodyHeight, ReleaseNoteLineHeight(sample)) + 1
    ; The measurement row becomes the first displayed row. Restore its body
    ; style after measuring the heading font, including on empty history tabs.
    SetAccessibleTextFont(sample, UpdateNoteFont("body", premium, compactLayout, scale), UpdateNoteFontFace("body", premium))
    spacing := ReleaseNoteSpacing(scale, compactLayout)
    lineGap := spacing.Line
    stride := rowHeight + lineGap
    lines := BuildStyledReleaseNoteRows(notes, sample, width - Max(2, px(10)), premium, compactLayout, scale)
    capacity := Max(1, (bottomY - firstY + lineGap) // stride)
    ; Find the first row of the last page so the final notes fill the viewport.
    page := {Offset: 1, Lines: lines,
        MaxOffset: ReleaseNoteLastOffset(lines, rowHeight, bottomY - firstY, spacing), Closed: false}
    noteRows := [sample]
    rowStyles := ["body"]
    ; Allocate the whole viewport so switching from short to long notes fills it.
    Loop capacity - 1 {
        noteRows.Push(panel.Add("Text", "Hidden x" left " y" firstY " w" width " h" rowHeight " Background171008 +0x80", ""))
        rowStyles.Push("body")
    }
    ; Paint each native row atomically, without changing any measured layout.
    for row in noteRows
        AttachUpdateNoteRowPainter(row, premium, compactLayout)
    ; Keep the track between the two arrow buttons at every menu scale.
    ; Previously the compact track began at 176 while the top arrow ran
    ; from 169 to 191, painting a duplicate-looking arrow over the thumb.
    arrowTopY := compactLayout ? 169 + topExtra : 163 + topExtra
    arrowBottomY := compactLayout ? (fixedEarlier ? 284 : 470) + topExtra + bottomExtra : 500 + bottomExtra
    trackY := px(arrowTopY + 25)
    trackHeight := Max(1, px(arrowBottomY - 3) - trackY)
    thumbX := px(compactLayout ? 565 : 750)
    thumbWidth := px(8)
    track := panel.Add("Text", "x" px(compactLayout ? 561 : 746) " y" trackY
        . " w" px(16) " h" trackHeight " Background704C27")
    thumb := panel.Add("Text", "x" thumbX " y" trackY " w" thumbWidth " h" px(32) " +0x100 BackgroundC69951")
    drag := {Active: false, StartY: 0, StartOffset: 1, Timer: 0, PanelHwnd: panel.Hwnd}
    refresh(*) {
        page.Offset := Min(page.MaxOffset, Max(1, page.Offset))
        y := firstY
        for index, row in noteRows {
            rowIndex := index + page.Offset - 1
            if rowIndex > page.Lines.Length {
                row.Visible := false
                continue
            }
            entry := page.Lines[rowIndex]
            if index > 1
                y += ReleaseNoteRowGap(entry, spacing)
            if y + rowHeight > bottomY {
                row.Visible := false
                continue
            }
            if rowStyles[index] != entry.Kind {
                UpdateNoteRowPaintState[row.Hwnd].Kind := entry.Kind
                SetAccessibleTextFont(row, UpdateNoteFont(entry.Kind, premium, compactLayout, scale), UpdateNoteFontFace(entry.Kind, premium))
                rowStyles[index] := entry.Kind
            }
            row.Move(left + entry.Indent, y, width - entry.Indent, rowHeight)
            row.Text := entry.Text
            row.Visible := true
            y += stride
        }
        thumbHeight := Max(px(22), Round(trackHeight * Min(1, capacity / page.Lines.Length)))
        thumbY := trackY + Round((trackHeight - thumbHeight) * (page.Offset - 1) / Max(1, page.MaxOffset - 1))
        thumb.Move(thumbX, thumbY, thumbWidth, thumbHeight)
        track.Visible := page.MaxOffset > 1
        thumb.Visible := page.MaxOffset > 1
        ; The compact preview must not show orphan arrow buttons on short
        ; latest-version notes that fit without scrolling.
        if compactLayout
        {
            up.Visible := page.MaxOffset > 1
            down.Visible := page.MaxOffset > 1
        }
    }
    updateNotes(newNotes)
    {
        page.Lines := BuildStyledReleaseNoteRows(newNotes, sample, width - Max(2, px(10)), premium, compactLayout, scale)
        ; Measurement restores the first reusable row to the body font.
        ; Synchronize its style cache and painter before the next refresh.
        rowStyles[1] := "body"
        UpdateNoteRowPaintState[sample.Hwnd].Kind := "body"
        page.Offset := 1
        page.MaxOffset := ReleaseNoteLastOffset(page.Lines, rowHeight, bottomY - firstY, spacing)
        refresh()
    }
    if IsObject(switcher)
        switcher.Update := updateNotes
    dragStartCallback := StartUpdateNotesDrag.Bind(panel.Hwnd, thumb.Hwnd, track.Hwnd, drag, page, refresh)
    arrowX := px(compactLayout ? 558 : 744)
    arrowTop := px(arrowTopY)
    arrowBottom := px(arrowBottomY)
    up := AddStyledButton(panel, arrowX, arrowTop, px(20), px(22), "↑", (*) => (page.Offset -= 1, refresh()))
    down := AddStyledButton(panel, arrowX, arrowBottom, px(20), px(22), "↓", (*) => (page.Offset += 1, refresh()))
    for arrow in [up, down]
        SetAccessibleTextFont(arrow, UpdateNoteFont("heading", premium, compactLayout, scale), LauncherThemeFont())
    refresh()
    wheelCallback := UpdateNotesMouseWheel.Bind(viewport.Hwnd, page, refresh)
    OnMessage(0x0201, dragStartCallback, 1)
    try OnMessage(0x020A, wheelCallback, 1)
    catch {
        OnMessage(0x0201, dragStartCallback, 0)
        throw
    }
    unregister() {
        page.Closed := true
        OnMessage(0x020A, wheelCallback, 0)
        OnMessage(0x0201, dragStartCallback, 0)
        if drag.Active {
            drag.Active := false
            SetTimer(drag.Timer, 0)
            DllCall("user32\ReleaseCapture")
        }
    }
    return unregister
}
