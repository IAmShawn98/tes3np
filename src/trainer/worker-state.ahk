; Fixed worker lifetime and CP385 intent/cancellation model. No process or
; input operations here. The Windows host must supply fresh exact-identity
; checks at every dispatch, including immediately before a key/button pair.

CTWorkerNewState(identity)
{
    parts := StrSplit(identity, "|")
    if parts.Length != 8 || !(CTWorkerIdentity(parts*) == identity)
        throw Error("Invalid Trainer session identity.")
    return {Identity: identity, Birth: Integer(parts[7]), ActiveId: 0,
        Phase: "idle", Generation: 0, RunGeneration: 0, Prepared: false, ChatPending: false,
        Camera: false, Pole: false, RecoverRequested: false}
}

CTWorkerAdvance(state)
{
    if state.Generation >= 999999999
        throw Error("Trainer generation exhausted.")
    state.Generation += 1
    return state.Generation
}

CTWorkerArm(state, id)
{
    if state.Phase != "idle" || state.ActiveId || state.RunGeneration || !RegExMatch(String(id), "^[1-9][0-9]{0,8}\z")
        return false
    CTWorkerAdvance(state)
    state.ActiveId := id, state.Phase := "armed", state.Prepared := false
    state.ChatPending := false, state.Camera := false, state.Pole := false
    state.RecoverRequested := false
    return true
}

; A typed initial host authorization is valid only on a pristine arm.
CTWorkerInitialResumeAllowed(state, id, mode, exactLive)
{
    return exactLive && id && state.ActiveId = id && state.Phase = "armed"
        && !state.RunGeneration && !state.Prepared && !state.ChatPending
        && (mode = "full" || mode = "prepared")
}

; Explicit F8 quick-start assumes the player restored the intended setup;
; F9 runs prep. Neither action is an implicit start on selection/attachment.
CTWorkerIntent(state, kind, exactActive, prep)
{
    if !exactActive || !state.ActiveId || state.Phase = "stopping" || state.Phase = "recovering"
        return false
    if kind == "toggle"
    {
        if state.Phase = "preparing" || state.Phase = "running"
        {
            CTWorkerAdvance(state)
            state.Phase := "paused"
            return true
        }
        if state.RunGeneration || (state.Phase != "armed" && state.Phase != "paused" && state.Phase != "failed")
            return false
        CTWorkerAdvance(state)
        state.ChatPending := false
        if !state.Prepared
            state.Camera := FishingSequenceHas(prep, "camera"), state.Pole := FishingSequenceHas(prep, "pole")
        state.Prepared := true, state.Phase := "running"
        return true
    }
    if kind == "restart" && (state.Phase = "armed" || state.Phase = "paused" || state.Phase = "running" || state.Phase = "failed")
    {
        CTWorkerAdvance(state)
        state.Prepared := false, state.ChatPending := false, state.Phase := "preparing"
        return true
    }
    return false
}

CTWorkerBeginRun(state, generation, loopMode)
{
    if state.RunGeneration || state.Generation != generation || !state.ActiveId
        return false
    if loopMode ? (state.Phase != "running" || !state.Prepared) : state.Phase != "preparing"
        return false
    state.RunGeneration := generation
    return true
}

CTWorkerEndRun(state, generation)
{
    if !state.RunGeneration || state.RunGeneration != generation
        return false
    state.RunGeneration := 0
    return true
}

CTWorkerCanDispatch(state, identity, generation, loopMode, exactLive)
{
    if !exactLive || !(state.Identity == identity) || state.Generation != generation || state.RunGeneration != generation || !state.ActiveId
        return false
    return loopMode ? state.Phase = "running" && state.Prepared : state.Phase = "preparing"
}

CTWorkerPrepared(state, identity, generation, exactLive)
{
    if !CTWorkerCanDispatch(state, identity, generation, false, exactLive)
        return false
    state.Prepared := true, state.Phase := "running"
    return true
}

CTWorkerStop(state, id)
{
    if !id || state.ActiveId != id
        return false
    if state.Phase = "stopping"
        return true
    CTWorkerAdvance(state)
    state.Phase := "stopping", state.Prepared := false
    return true
}

; The caller must prove the execution thread unwound, owned hotkeys were
; removed and held input was released before reporting a completed stop.
CTWorkerStopped(state, id, quiescent)
{
    if !quiescent || state.RunGeneration || state.Phase != "stopping" || state.ActiveId != id
        return false
    state.ActiveId := 0, state.Phase := "idle", state.Prepared := false
    state.ChatPending := false, state.Camera := false, state.Pole := false
    state.RecoverRequested := false
    return true
}

CTWorkerFail(state)
{
    if !state.ActiveId || state.Phase = "stopping" || state.Phase = "failed"
        return false
    CTWorkerAdvance(state)
    state.Phase := "failed", state.Prepared := false
    return true
}

; Worker requests recovery exactly once. Only launcher may restart the game.
; A new process lifetime requires a completely new identity and session.
CTWorkerRequestRecovery(state, exactLive)
{
    if !exactLive || state.RunGeneration || state.Phase != "running" || !state.Prepared || state.ChatPending || state.RecoverRequested
        return false
    CTWorkerAdvance(state)
    state.Phase := "recovering", state.Prepared := false, state.RecoverRequested := true
    return true
}

; The launcher can decline a periodic restart without changing the game
; lifetime. Restore only the previously prepared run, never a new arm.
CTWorkerDeferRecovery(state, exactLive)
{
    if !exactLive || state.RunGeneration || state.Phase != "recovering"
        || !state.RecoverRequested || state.ChatPending
        return false
    CTWorkerAdvance(state)
    state.Phase := "running", state.Prepared := true, state.RecoverRequested := false
    return true
}

; Restore a clean, prepared same-birth run after the original worker exited.
; The launcher proves the old game PID, birth and HWND, and the runtime
; reconciles bindings before hotkeys or dispatch can become available.
CTWorkerContinuePrepared(state, continuation, exactLive)
{
    if !exactLive || state.Phase != "armed" || !state.ActiveId || state.RunGeneration
        || state.Prepared || state.ChatPending || !IsObject(continuation)
        return false
    CTWorkerAdvance(state)
    state.Prepared := true, state.Phase := "running"
    state.Camera := continuation.Camera, state.Pole := continuation.Pole
    return true
}

CTWorkerMayRetryFish(state, identity, generation, events, inputFailure, quiescent, exactLive)
{
    return inputFailure && quiescent && !state.ChatPending && events.Length = 1 && events[1].Kind = "fish"
        && CTWorkerCanDispatch(state, identity, generation, true, exactLive)
}
