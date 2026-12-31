; Fixed CP385 overlay layout: same 15 controls, width, fonts, tones and portrait.
CTLauncherOverlaySpec()
{
    blocks := []
    blocks.Push({Kind: "text", Gap: 4, Style: "title", Centered: true, Cells: [{Bind: "", Copy: "Character Trainer", Sample: ""}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "heading", Centered: true, Cells: [{Bind: "status", Copy: "", Sample: "Waiting for game session..."}]})
    blocks.Push({Kind: "keypair", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "toggle", Copy: "Start / Pause", Sample: "F12"}, {Bind: "restart", Copy: "Full Restart", Sample: "F12"}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "heading", Centered: true, Cells: [{Bind: "", Copy: "Current Character", Sample: ""}]})
    blocks.Push({Kind: "portrait", Gap: 4, Size: 72})
    blocks.Push({Kind: "text", Gap: 4, Style: "heading", Centered: true, Cells: [{Bind: "character_name", Copy: "", Sample: "Character name"}]})
    blocks.Push({Kind: "divider", Gap: 4})
    blocks.Push({Kind: "text", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "stage1", Copy: "", Sample: "100. Run selected Quick Keys"}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "stage2", Copy: "", Sample: "100. Run selected Quick Keys"}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "stage3", Copy: "", Sample: "100. Run selected Quick Keys"}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "stage4", Copy: "", Sample: "100. Run selected Quick Keys"}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "stage5", Copy: "", Sample: "100. Run selected Quick Keys"}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "detail", Copy: "", Sample: "Waiting for game reboot eligibility"}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "heading", Centered: true, Cells: [{Bind: "fishing", Copy: "", Sample: "Reboot pending..."}]})
    blocks.Push({Kind: "text", Gap: 4, Style: "body", Centered: true, Cells: [{Bind: "fishkey", Copy: "", Sample: "Action List: 100 actions"}]})
    return {Width: 460, Blocks: blocks}
}

CTLauncherOverlayCell(copy, tone)
{
    return {Copy: SubStr(copy, 1, 120), Color: NativeMacroOverlayTone(tone)}
}

CTLauncherOverlayView(host)
{
    snapshot := host.Snapshot, phase := host.Phase
    view := Map("status", CTLauncherOverlayCell(phase = "preparing" ? "Preparing trainer..." : phase = "running"
        ? "Trainer running..." : phase = "failed" ? "Trainer interrupted." : "Ready to train...", "neutral"),
        "toggle", CTLauncherOverlayCell(snapshot.Toggle, "active"),
        "restart", CTLauncherOverlayCell(snapshot.Restart, "active"))
    progress := host.Progress
    events := IsObject(progress) && progress.Mode = "loop" ? snapshot.Repeat : snapshot.Prep
    index := IsObject(progress) ? progress.Index : 0, done := IsObject(progress) ? progress.Done : 0
    first := Max(1, Min(Max(1, (index ? index : done) - 2), events.Length - 4))
    if !host.HasOwnProp("OverlayLabels")
    {
        host.OverlayLabels := Map()
        try
        {
            SplitPath(TrackedGameProcessImage(host.Game), , &folder)
            for role, key in CTWorkerReadSavedBindings(folder)
                host.OverlayLabels[role] := key = "" ? "Unverified" : AFBindingLabel(key)
        }
    }
    labels := host.OverlayLabels
    camera := labels.Has("camera") ? labels["camera"] : "Unverified"
    pole := labels.Has("pole") ? labels["pole"] : "Unverified"
    active := phase = "running" || phase = "preparing"
    detail := host.ChatPending ? "Clear unfinished chat before resuming." : ""
    Loop 5
    {
        row := first + A_Index - 1, caption := "", tone := "muted"
        if row <= events.Length
        {
            caption := row ". " AFSequenceCaption(events[row], camera, pole, AFBindingLabel(snapshot.Key), true)
            skipped := IsObject(progress) && progress.Mode = "skip"
            if skipped
                caption .= " (skipped)"
            tone := skipped ? "skipped" : active && row = index ? "active" : row <= done ? "complete" : "muted"
            if active && row = index && !host.ChatPending
                detail := AFSequenceCaption(events[row], camera, pole, AFBindingLabel(snapshot.Key), true)
        }
        view["stage" A_Index] := CTLauncherOverlayCell(caption, tone)
    }
    if detail != "" && active && IsObject(progress) && progress.WaitMs
        detail .= " — " Ceil(progress.WaitMs / 1000) "s"
    view["detail"] := CTLauncherOverlayCell(detail, active ? "active" : "muted")
    seconds := IsObject(progress) ? Ceil(progress.RebootMs / 1000) : 0
    remaining := Format("{:02}:{:02}:{:02}", seconds // 3600, Mod(seconds // 60, 60), Mod(seconds, 60))
    view["fishing"] := CTLauncherOverlayCell(phase = "running" ? (!snapshot.Timings["MaintenanceMinutes"]
        ? "Reboot off" : seconds ? "Reboot in " remaining : "Reboot pending...") : "Trainer", active ? "active" : "muted")
    view["fishkey"] := CTLauncherOverlayCell(phase = "running" ? (snapshot.Repeat.Length = 1
        && snapshot.Repeat[1].Kind = "fish" ? "Fishing with " snapshot.Key : "Action List: " snapshot.Repeat.Length " actions") : "", active ? "active" : "muted")
    return view
}

CTLauncherDestroyOverlay()
{
    global NativeTrainerOverlay
    previous := Critical("On")
    try DestroyNativeMacroOverlay(NativeTrainerOverlay)
    finally Critical(previous)
}

; Overlay presentation is tied to the exact host identity, not merely a
; matching game window. The game record and worker tuple must agree.
CTLauncherOverlayIdentityMatchesRecord(identity, record)
{
    if !IsObject(record)
        return false
    parts := StrSplit(identity, "|")
    return parts.Length = 8 && parts[6] == String(record.PID)
        && parts[7] == String(record.Birth) && parts[8] == String(record.HWND)
}

CTLauncherOverlayReady(host)
{
    return IsObject(host) && IsObject(host.Snapshot) && host.ActiveId
        && !host.Closing && (host.Phase = "armed" || host.Phase = "preparing" || host.Phase = "running"
            || host.Phase = "paused" || host.Phase = "failed")
        && CTLauncherOverlayIdentityMatchesRecord(host.Identity, host.Record)
        && CTHostTrackedReady(host.Record) && CTWorkerExactLive(host.Identity, -1, host.Process, host.Game)
}

CTLauncherOverlayTag(overlay, host, record)
{
    if !IsObject(host) || host.Record != record || !CTLauncherOverlayIdentityMatchesRecord(host.Identity, record)
        return false
    overlay.OwnerHost := host, overlay.OwnerRecord := record
    overlay.OwnerIdentity := host.Identity, overlay.TrainerId := host.ActiveId
    overlay.GamePid := record.PID
    return CTLauncherOverlayOwnerMatches(overlay, host)
}

CTLauncherOverlayOwnerMatches(overlay, host)
{
    return IsObject(overlay) && IsObject(host) && IsObject(host.Record)
        && overlay.HasOwnProp("OwnerHost") && overlay.OwnerHost == host
        && overlay.OwnerRecord == host.Record && overlay.OwnerIdentity == host.Identity
        && overlay.TrainerId = host.ActiveId && overlay.GamePid = host.Record.PID
        && overlay.Birth = host.Record.Birth && overlay.GameHwnd = host.Record.HWND
        && CTLauncherOverlayIdentityMatchesRecord(host.Identity, host.Record)
}

; Called in a short critical section before changing a painted card. A
; hidden replacement may finish after Stop or recovery switched the owner.
CTLauncherOverlayCurrent(host, expectedOverlay)
{
    global NativeTrainerOwner, NativeTrainerOverlay
    return IsObject(NativeTrainerOwner) && NativeTrainerOwner.Host == host
        && NativeTrainerOverlay.Overlay == expectedOverlay && CTLauncherOverlayReady(host)
        && (!IsObject(expectedOverlay) || CTLauncherOverlayOwnerMatches(expectedOverlay, host))
}

CTLauncherTrackOverlay(overlay, host)
{
    static callback := 0
    if !CTLauncherOverlayOwnerMatches(overlay, host)
        return false
    if !callback
        callback := CallbackCreate(CTLauncherOverlayLocationChange)
    return TrackSessionOverlay(overlay, host.Record.HWND, callback, host.Record.PID)
}

CTLauncherOverlayTick()
{
    global NativeTrainerOwner, NativeTrainerOverlay, AccessibilityTextSize
    host := 0, old := 0, candidate := 0
    try
    {
        previous := Critical("On")
        try
        {
            host := IsObject(NativeTrainerOwner) ? NativeTrainerOwner.Host : 0
            if !CTLauncherOverlayReady(host)
            {
                CTLauncherDestroyOverlay()
                return
            }
            record := host.Record, old := NativeTrainerOverlay.Overlay
            if IsObject(old) && !CTLauncherOverlayOwnerMatches(old, host)
            {
                CTLauncherDestroyOverlay()
                old := 0
            }
            if !NativeMacroOverlayWindowVisible(record.HWND)
            {
                HideNativeMacroOverlay(NativeTrainerOverlay)
                return
            }
            WinGetClientPos(&x, &y, &w, &h, "ahk_id " record.HWND)
            if w < 320 || h < 240
            {
                HideNativeMacroOverlay(NativeTrainerOverlay)
                return
            }
            if IsObject(old) && (old.Width + 24 > w || old.Height + 24 > h)
                HideNativeMacroOverlay(NativeTrainerOverlay)
        }
        finally Critical(previous)

        view := CTLauncherOverlayView(host), spec := CTLauncherOverlaySpec()
        portrait := GetCharacterLoginIconPath(record.CharacterSpecies, record.CharacterPortrait)
        layoutKey := record.Birth "|" w "|" h "|" A_ScreenDPI "|" AccessibilityTextSize "|" portrait
        previous := Critical("On")
        try
        {
            if !CTLauncherOverlayCurrent(host, old)
                return
            if IsObject(old) && old.LayoutKey == layoutKey && UpdateNativeMacroOverlayCells(old, view, record)
            {
                if !PositionNativeMacroOverlay(old, record.HWND)
                    HideNativeMacroOverlay(NativeTrainerOverlay)
                return
            }
        }
        finally Critical(previous)

        ; Build and measure hidden outside the critical section. Recheck
        ; the exact owner, worker, game and currently installed card before
        ; revealing a replacement; do not deliberately hide a still-fit card.
        scale := Min(A_ScreenDPI / 96, (w - 24) / spec.Width)
        Loop 5
        {
            if scale < 0.35
                return
            candidate := CreateNativeMacroOverlay(spec, view, record, scale, h - 24, "tes3np Character Trainer Overlay")
            if candidate.Fits
                break
            scale *= Min(0.92, (h - 24) / candidate.Height * 0.96)
        }
        if !candidate.Fits
            return
        candidate.LayoutKey := layoutKey
        previous := Critical("On")
        try
        {
            if !CTLauncherOverlayCurrent(host, old) || !CTLauncherOverlayTag(candidate, host, record)
                || !PositionNativeMacroOverlay(candidate, record.HWND)
                || !CTLauncherOverlayCurrent(host, old)
                return
            NativeTrainerOverlay.Overlay := candidate, candidate := 0
            ; A failed WinEvent hook remains safe: the 250 ms poll still
            ; checks exact identity and window visibility before presentation.
            try CTLauncherTrackOverlay(NativeTrainerOverlay.Overlay, host)
            if IsObject(old)
            {
                StopNativeMacroOverlayTracking(old)
                try old.Window.Destroy()
            }
        }
        finally Critical(previous)
    }
    catch
    {
        previous := Critical("On")
        try
        {
            ; An interrupted render must not destroy a successor's card.
            if IsObject(NativeTrainerOwner) && NativeTrainerOwner.Host == host
                CTLauncherDestroyOverlay()
        }
        finally Critical(previous)
    }
    finally
    {
        if IsObject(candidate) && candidate.HasOwnProp("Window")
        {
            StopNativeMacroOverlayTracking(candidate)
            try candidate.Window.Destroy()
        }
    }
}

; Pure filter for the native WinEvent callback. Ignore stale hook handles,
; wrong window/thread, child accessibility objects and hidden cards.
CTLauncherOverlayEventMatches(overlay, hook, event, hwnd, objectId, childId, threadId)
{
    return IsObject(overlay) && overlay.Shown && event = 0x800B && !objectId && !childId
        && hook && hwnd && threadId && overlay.HasOwnProp("Tracking") && IsObject(overlay.Tracking)
        && overlay.Tracking.Hook = hook && overlay.Tracking.Hwnd = hwnd
        && overlay.Tracking.ThreadId = threadId && overlay.Tracking.PID = overlay.GamePid
        && overlay.GameHwnd = hwnd
}

CTLauncherOverlayLocationChange(hook, event, hwnd, objectId, childId, threadId, eventTime)
{
    global NativeTrainerOverlay, NativeTrainerOwner
    previous := Critical("On")
    try
    {
        overlay := NativeTrainerOverlay.Overlay
        if !CTLauncherOverlayEventMatches(overlay, hook, event, hwnd, objectId, childId, threadId)
            return
        host := IsObject(NativeTrainerOwner) ? NativeTrainerOwner.Host : 0
        if !CTLauncherOverlayOwnerMatches(overlay, host) || !CTLauncherOverlayReady(host)
            CTLauncherDestroyOverlay()
        else if !NativeMacroOverlayWindowVisible(hwnd) || !PositionNativeMacroOverlay(overlay, hwnd)
            HideNativeMacroOverlay(NativeTrainerOverlay)
    }
    catch
    {
        ; No exception may escape a WinEvent callback or act on a stale card.
        if IsSet(overlay) && IsObject(overlay) && NativeTrainerOverlay.Overlay == overlay
            try CTLauncherDestroyOverlay()
    }
    finally Critical(previous)
}
