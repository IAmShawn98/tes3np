; Fixed executable runtime. The launcher owns all UI, persistence and game
; recovery. Worker only consumes its authenticated immutable profile and
; emits bounded notices. No extension API, script runner, or game launch.
CTWorkerHotkeyName(value)
{
    parts := StrSplit(value, "+"), result := ""
    Loop parts.Length - 1
        result .= Map("ctrl", "^", "alt", "!", "shift", "+", "win", "#")[StrLower(parts[A_Index])]
    return result parts[parts.Length] " Up"
}

CTWorkerHotkeyScope(runtime, *)
{
    try return !runtime.Closing && runtime.AwaitInitialResume = "" && runtime.State.ActiveId && runtime.State.Phase != "recovering" && runtime.State.Phase != "stopping"
        && CTWorkerLive(runtime.Channel, true)
    catch
        return false
}

CTWorkerRemoveHotkeys(runtime)
{
    remaining := []
    HotIf(runtime.Scope)
    try
    {
        for key in runtime.Hotkeys
        {
            try Hotkey(key, "Off")
            catch
                remaining.Push(key)
        }
    }
    finally HotIf()
    runtime.Hotkeys := remaining
    return !remaining.Length
}

CTWorkerInstallHotkeys(runtime)
{
    if runtime.Hotkeys.Length || !ValidFishingBindings(runtime.Snapshot.Toggle, runtime.Snapshot.Restart, runtime.Snapshot.Key)
        return false
    HotIf(runtime.Scope)
    try
    {
        for index, value in [runtime.Snapshot.Toggle, runtime.Snapshot.Restart]
        {
            key := CTWorkerHotkeyName(value)
            ; Record before registration, so a partial failure is rolled back.
            runtime.Hotkeys.Push(key)
            Hotkey(key, CTWorkerHotkeyIntent.Bind(runtime, index = 1 ? "toggle" : "restart"), "On T1")
        }
        return true
    }
    catch
    {
        CTWorkerRemoveHotkeys(runtime)
        return false
    }
    finally HotIf()
}

CTWorkerHotkeyIntent(runtime, intent, *)
{
    old := Critical("On")
    try
    {
        wasPrepared := runtime.State.Prepared
        if !CTWorkerHotkeyScope(runtime) || !CTWorkerIntent(runtime.State, intent, true, runtime.Snapshot.Prep)
            return
        runtime.NextRun := CTWorkerTick()
        if runtime.State.Phase = "running"
            runtime.Started := CTWorkerTick()
        else
            runtime.Started := 0
        ; Notices are emitted by the poll timer, not inside the key callback.
        runtime.PendingNotice := runtime.State.Phase
        if runtime.State.Phase = "running" && !wasPrepared && !runtime.State.RunGeneration
            runtime.Progress := {Mode: "skip", Index: 0, Done: runtime.Snapshot.Prep.Length, Total: runtime.Snapshot.Prep.Length}
    }
    finally Critical(old)
}

CTWorkerRuntimeNew(channel)
{
    runtime := {Channel: channel, State: CTWorkerNewState(channel.Identity),
        Snapshot: 0, Bindings: 0, BindingTick: 0, Hotkeys: [], MouseHeld: "", KeyHeld: "", BackgroundHeld: 0,
        Closing: false, PendingNotice: "", Continuation: 0, AwaitInitialResume: "", RunFailure: "", NextRun: 0, Started: 0, MaintenanceRetryAt: 0, Scope: 0,
        Progress: {Mode: "idle", Index: 0, Done: 0, Total: 0}, WaitUntil: 0, ProgressTick: 0, LastProgress: ""}
    runtime.Scope := CTWorkerHotkeyScope.Bind(runtime)
    return runtime
}

CTWorkerPreflight(runtime, events, loopMode)
{
    snapshot := runtime.Snapshot
    for event in events
        for op in CTWorkerActionOps(event, snapshot.Plan, snapshot.Timings, loopMode)
        {
            if op.Kind = "role" && CTWorkerInputRole(runtime, op.Role) = ""
                return false
            if op.Kind = "custom" && CTWorkerSafeCustom(runtime, op.Key) = ""
                return false
            if op.Kind = "chat-open" && CTWorkerInputRole(runtime, "chat") = ""
                return false
        }
    return true
}

CTWorkerStartProfile(runtime, frame)
{
    if runtime.State.ActiveId || runtime.Hotkeys.Length || !CTWorkerLive(runtime.Channel)
        throw Error("Trainer start unavailable.")
    runtime.Snapshot := CTWorkerSnapshot(frame.Payload)
    if !CTWorkerArm(runtime.State, frame.Id)
        throw Error("Trainer arm rejected.")
    ; Restore the old lifetime baseline before any hotkey becomes active.
    continuation := runtime.Continuation
    if IsObject(continuation) && (continuation.Id != frame.Id || frame.Kind = "start-run")
        throw Error("Trainer continuation profile mismatch.")
    ; Keep all hotkeys passive until the parent acknowledges the arm and
    ; explicitly authorizes the initial full/continuation run. Stop during
    ; the arm handshake cannot accidentally trigger preparation.
    runtime.AwaitInitialResume := IsObject(continuation) ? "prepared" : (frame.Kind = "start-run" ? "full" : "")
    valid := CTWorkerRefreshInput(runtime)
    if valid && IsObject(continuation)
        runtime.Bindings := CTWorkerRestoreContinuation(runtime.Channel.Identity, continuation.State,
            runtime.Bindings.AtAttach, CTWorkerLive(runtime.Channel))
    if !valid || !CTWorkerPreflight(runtime, runtime.Snapshot.Prep, false)
        || !CTWorkerPreflight(runtime, runtime.Snapshot.Repeat, true) || !CTWorkerInstallHotkeys(runtime)
    {
        CTWorkerFail(runtime.State)
        CTWorkerRemoveHotkeys(runtime)
        runtime.Continuation := 0, runtime.AwaitInitialResume := ""
        CTWorkerWriteNotice(runtime.Channel, "failed", frame.Id)
        return
    }
    CTWorkerWriteNotice(runtime.Channel, "armed", frame.Id)
}

CTWorkerInitialResume(runtime, id)
{
    mode := runtime.AwaitInitialResume
    if !CTWorkerInitialResumeAllowed(runtime.State, id, mode, CTWorkerLive(runtime.Channel))
        throw Error("Trainer initial resume rejected.")
    if mode = "prepared"
    {
        continuation := runtime.Continuation
        if !IsObject(continuation) || continuation.Id != id
            || !CTWorkerContinuePrepared(runtime.State, continuation.State, true)
            throw Error("Trainer prepared continuation rejected.")
        runtime.Started := CTWorkerTick(), runtime.NextRun := runtime.Started
        runtime.MaintenanceRetryAt := runtime.Started + 60000
        runtime.Progress := {Mode: "skip", Index: 0, Done: runtime.Snapshot.Prep.Length, Total: runtime.Snapshot.Prep.Length}
    }
    else if mode = "full"
    {
        if !CTWorkerIntent(runtime.State, "restart", true, runtime.Snapshot.Prep)
            throw Error("Trainer initial preparation rejected.")
        runtime.NextRun := CTWorkerTick(), runtime.Started := 0
    }
    else
        throw Error("Unexpected Trainer initial intent.")
    runtime.Continuation := 0, runtime.AwaitInitialResume := ""
    runtime.PendingNotice := runtime.State.Phase
}

CTWorkerClose(runtime)
{
    runtime.Closing := true
    if runtime.State.ActiveId
        CTWorkerStop(runtime.State, runtime.State.ActiveId)
}

CTWorkerPoll(runtime)
{
    old := Critical("On")
    try
    {
        if !CTWorkerLive(runtime.Channel)
            CTWorkerClose(runtime)
        if !runtime.Closing
        {
            ; Bound work per tick to keep cancellation/lease checks responsive.
            Loop 16
            {
                frame := CTWorkerReadFrame(runtime.Channel)
                if !IsObject(frame)
                    break
                if frame.Kind = "lease"
                    runtime.Channel.Lease := CTWorkerTick()
                else if frame.Kind = "restore-prepared"
                {
                    if runtime.State.Phase != "idle" || runtime.State.ActiveId || IsObject(runtime.Continuation)
                        throw Error("Trainer continuation already assigned.")
                    runtime.Continuation := {Id: frame.Id, State: CTWorkerParseContinuation(frame.Payload)}
                }
                else if frame.Kind = "start" || frame.Kind = "start-run"
                    CTWorkerStartProfile(runtime, frame)
                else if frame.Kind = "resume"
                    CTWorkerInitialResume(runtime, frame.Id)
                else if frame.Kind = "defer"
                {
                    if runtime.State.ActiveId != frame.Id || !CTWorkerDeferRecovery(runtime.State, CTWorkerLive(runtime.Channel))
                        throw Error("Trainer maintenance deferral rejected.")
                    runtime.Started := CTWorkerTick(), runtime.NextRun := runtime.Started
                    runtime.MaintenanceRetryAt := runtime.Started + 60000
                    runtime.PendingNotice := "running"
                }
                else if frame.Kind = "stop"
                {
                    if !CTWorkerStop(runtime.State, frame.Id)
                        throw Error("Trainer stop ID mismatch.")
                    runtime.PendingNotice := ""
                }
                else if frame.Kind = "shutdown"
                {
                    CTWorkerClose(runtime)
                    break
                }
            }
            if runtime.PendingNotice != "" && runtime.State.ActiveId && runtime.State.Phase != "stopping"
            {
                payload := runtime.PendingNotice = "recover" ? CTWorkerContinuationToken(runtime.State, runtime.Bindings) : ""
                CTWorkerWriteNotice(runtime.Channel, runtime.PendingNotice, runtime.State.ActiveId, payload)
                if runtime.State.ChatPending && runtime.State.Phase != "running"
                    CTWorkerWriteNotice(runtime.Channel, "chat-pending", runtime.State.ActiveId)
                runtime.PendingNotice := ""
            }
            CTWorkerPublishProgress(runtime)
        }
        if runtime.State.Phase = "stopping" && !runtime.State.RunGeneration
        {
            id := runtime.State.ActiveId
            released := CTWorkerReleaseOwned(runtime)
            if runtime.State.ChatPending && !runtime.Closing
                CTWorkerWriteNotice(runtime.Channel, "chat-pending", id)
            if CTWorkerRemoveHotkeys(runtime) && CTWorkerStopped(runtime.State, id, released)
            {
                runtime.Snapshot := 0, runtime.Continuation := 0, runtime.AwaitInitialResume := ""
                if !runtime.Closing
                    CTWorkerWriteNotice(runtime.Channel, "stopped", id)
            }
            else
            {
                CTWorkerClose(runtime)
                ExitApp(1)
            }
        }
        if runtime.Closing && !runtime.State.RunGeneration
            ExitApp()
    }
    catch
    {
        CTWorkerClose(runtime)
        if !runtime.State.RunGeneration
            ExitApp(1)
    }
    finally Critical(old)
}

CTWorkerRunList(runtime, generation, loopMode)
{
    snapshot := runtime.Snapshot, events := loopMode ? snapshot.Repeat : snapshot.Prep
    runtime.RunFailure := "binding"
    if !CTWorkerRefreshInput(runtime) || !CTWorkerPreflight(runtime, events, loopMode)
        return false
    runtime.RunFailure := "input"
    resetCamera := !loopMode && runtime.State.Camera && FishingSequenceHas(events, "camera")
    resetPole := !loopMode && runtime.State.Pole && FishingSequenceHas(events, "pole")
    display := !loopMode || events.Length != 1 || events[1].Kind != "fish"
    if display
        runtime.Progress := {Mode: loopMode ? "loop" : "prep", Index: 0, Done: 0, Total: events.Length}
    for index, event in events
    {
        if display
            runtime.Progress := {Mode: loopMode ? "loop" : "prep", Index: index, Done: index - 1, Total: events.Length}
        Sleep(-1)
        if !CTWorkerDispatchReady(runtime, generation, loopMode)
            return false
        if resetCamera && event.Kind = "camera"
        {
            if !CTWorkerDispatchOperation(runtime, {Kind: "role", Role: "camera", Hold: snapshot.Timings["KeyHoldMs"]}, generation, false)
                || !CTWorkerWait(runtime, snapshot.Timings["CameraPauseMs"], generation, false)
                return false
            resetCamera := false
        }
        if resetPole && (event.Kind = "pole" || event.Kind = "quick" || RegExMatch(event.Kind, "^legacy(first|key|nav)$"))
        {
            if !CTWorkerDispatchOperation(runtime, {Kind: "role", Role: "pole", Hold: snapshot.Timings["KeyHoldMs"]}, generation, false)
                || !CTWorkerWait(runtime, snapshot.Timings["UnsheathMs"], generation, false)
                return false
            resetPole := false
        }
        for op in CTWorkerActionOps(event, snapshot.Plan, snapshot.Timings, loopMode)
            if !CTWorkerDispatchOperation(runtime, op, generation, loopMode)
                return false
        if display
            runtime.Progress := {Mode: loopMode ? "loop" : "prep", Index: 0, Done: index, Total: events.Length}
    }
    return CTWorkerDispatchReady(runtime, generation, loopMode)
}

CTWorkerRunTimer(runtime)
{
    old := Critical("On")
    try
    {
        state := runtime.State, loopMode := state.Phase = "running"
        if runtime.Closing || state.RunGeneration || runtime.PendingNotice != "" || !CTWorkerLive(runtime.Channel)
            || (state.Phase != "preparing" && !loopMode) || CTWorkerTick() < runtime.NextRun
            return
        reboot := runtime.Snapshot.Timings["MaintenanceMinutes"] * 60000
        if loopMode && reboot && runtime.Started && runtime.KeyHeld = "" && runtime.MouseHeld = ""
            && !IsObject(runtime.BackgroundHeld) && CTWorkerTick() >= runtime.MaintenanceRetryAt
            && CTWorkerTick() - runtime.Started >= reboot
            && CTWorkerRequestRecovery(state, true)
        {
            runtime.PendingNotice := "recover"
            return
        }
        generation := state.Generation
        if !CTWorkerBeginRun(state, generation, loopMode)
            return
    }
    finally Critical(old)
    ok := false
    try
        ok := CTWorkerRunList(runtime, generation, loopMode)
    catch
        ok := false
    finally
    {
        old := Critical("On")
        try
        {
            if state.Generation = generation
            {
                if !ok && !CTWorkerMayRetryFish(state, runtime.Channel.Identity, generation,
                    runtime.Snapshot.Repeat, loopMode && runtime.RunFailure = "input",
                    runtime.KeyHeld = "" && runtime.MouseHeld = "" && !IsObject(runtime.BackgroundHeld),
                    CTWorkerLive(runtime.Channel))
                {
                    CTWorkerFail(state)
                    runtime.PendingNotice := "failed"
                }
                else if !loopMode
                {
                    if CTWorkerPrepared(state, runtime.Channel.Identity, generation, CTWorkerLive(runtime.Channel))
                    {
                        runtime.Started := CTWorkerTick()
                        runtime.PendingNotice := "running"
                    }
                }
                runtime.NextRun := CTWorkerTick() + (loopMode ? runtime.Snapshot.Timings["FishingSeconds"] * 1000 : 0)
            }
            CTWorkerEndRun(state, generation)
        }
        finally Critical(old)
    }
}

CTWorkerExit(runtime, *)
{
    runtime.Closing := true
    try CTWorkerRemoveHotkeys(runtime)
    try CTWorkerReleaseOwned(runtime)
    ; OS closes inherited handles at exit. No game process termination here.
}

CTWorkerMain(args)
{
    channel := CTWorkerBootstrap(args), runtime := CTWorkerRuntimeNew(channel)
    OnExit(CTWorkerExit.Bind(runtime))
    InstallMouseHook()
    Thread("Interrupt", 0)
    CoordMode("Mouse", "Screen")
    CTWorkerWriteNotice(channel, "ready")
    SetTimer(CTWorkerPoll.Bind(runtime), 50)
    SetTimer(CTWorkerRunTimer.Bind(runtime), 50)
    Persistent()
}

CTWorkerPublishProgress(runtime)
{
    if !runtime.State.ActiveId || runtime.State.Phase = "stopping" || CTWorkerTick() - runtime.ProgressTick < 250
        return
    progress := runtime.Progress, now := CTWorkerTick()
    wait := Min(3600000, Max(0, runtime.WaitUntil - now))
    reboot := runtime.State.Phase = "running" && runtime.Snapshot.Timings["MaintenanceMinutes"]
        ? Min(86400000, Max(0, runtime.Snapshot.Timings["MaintenanceMinutes"] * 60000 - (now - runtime.Started))) : 0
    payload := progress.Mode "|" progress.Index "|" progress.Done "|" progress.Total "|" wait "|" reboot
    runtime.ProgressTick := now
    if payload == runtime.LastProgress
        return
    CTWorkerWriteNotice(runtime.Channel, "progress", runtime.State.ActiveId, payload)
    runtime.LastProgress := payload
}
