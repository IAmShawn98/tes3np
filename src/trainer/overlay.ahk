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
    DestroyNativeMacroOverlay(NativeTrainerOverlay)
}

CTLauncherOverlayReady(host)
{
    return IsObject(host) && IsObject(host.Snapshot) && host.ActiveId
        && !host.Closing && (host.Phase = "armed" || host.Phase = "preparing" || host.Phase = "running"
            || host.Phase = "paused" || host.Phase = "failed")
        && CTHostTrackedReady(host.Record) && CTWorkerExactLive(host.Identity, -1, host.Process, host.Game)
}

CTLauncherOverlayTick()
{
    global NativeTrainerOwner, NativeTrainerOverlay, AccessibilityTextSize
    host := IsObject(NativeTrainerOwner) ? NativeTrainerOwner.Host : 0
    candidate := 0
    try
    {
        if !CTLauncherOverlayReady(host)
        {
            CTLauncherDestroyOverlay()
            return
        }
        record := host.Record, old := NativeTrainerOverlay.Overlay
        if IsObject(old) && (old.Birth != record.Birth || old.GameHwnd != record.HWND)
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
        view := CTLauncherOverlayView(host), spec := CTLauncherOverlaySpec()
        layoutKey := record.Birth "|" w "|" h "|" A_ScreenDPI "|" AccessibilityTextSize
        if !IsObject(old) || old.LayoutKey != layoutKey || !UpdateNativeMacroOverlayCells(old, view, record)
        {
            scale := Min(A_ScreenDPI / 96, (w - 24) / spec.Width)
            Loop 5
            {
                if scale < 0.35
                    return
                candidate := CreateNativeMacroOverlay(spec, view, record, scale, h - 24)
                if candidate.Fits
                    break
                scale *= Min(0.92, (h - 24) / candidate.Height * 0.96)
            }
            if !candidate.Fits || !CTLauncherOverlayReady(host) || !PositionNativeMacroOverlay(candidate, record.HWND)
                return
            candidate.LayoutKey := layoutKey
            NativeTrainerOverlay.Overlay := candidate, candidate := 0
            TrackNativeMacroOverlay(NativeTrainerOverlay.Overlay, record.HWND)
            if IsObject(old)
            {
                StopNativeMacroOverlayTracking(old)
                try old.Window.Destroy()
            }
        }
        else if !PositionNativeMacroOverlay(old, record.HWND)
            HideNativeMacroOverlay(NativeTrainerOverlay)
    }
    catch
        CTLauncherDestroyOverlay()
    finally
    {
        if IsObject(candidate)
            try candidate.Window.Destroy()
    }
}

CTLauncherOverlayLocation(hook, hwnd)
{
    global NativeTrainerOverlay, NativeTrainerOwner
    overlay := NativeTrainerOverlay.Overlay
    if !IsObject(overlay) || !overlay.Shown || !overlay.HasOwnProp("Tracking")
        || !IsObject(overlay.Tracking) || overlay.Tracking.Hook != hook || overlay.Tracking.Hwnd != hwnd
        return false
    host := IsObject(NativeTrainerOwner) ? NativeTrainerOwner.Host : 0
    if !CTLauncherOverlayReady(host) || host.Record.HWND != hwnd || host.Record.Birth != overlay.Birth
        || !NativeMacroOverlayWindowVisible(hwnd)
        HideNativeMacroOverlay(NativeTrainerOverlay)
    else
        try PositionNativeMacroOverlay(overlay, hwnd)
    return true
}
