; CP385 action ordering expressed as internal typed operations. No arbitrary
; executable action or Send expression can appear on the wire. The worker
; runtime resolves roles against the current exact game binding snapshot.
; Every operation (including zero waits and chat characters) needs a fresh
; identity/generation check in the eventual Windows dispatcher.

CTWorkerActionOps(event, plan, timings, loopMode)
{
    if !AFSequenceInstanceValid(event)
        throw Error("Invalid Trainer action.")
    if event.Kind = "wait" || event.Kind = "waitcustom"
        return [{Kind: "wait", Ms: Integer(event.Value)}]
    after := AFSequenceTiming(event, "after", timings)
    if event.Kind = "wheelup" || event.Kind = "wheeldown"
        return [{Kind: "mouse", Button: event.Kind, Hold: 0}, {Kind: "wait", Ms: after}]
    hold := AFSequenceTiming(event, "hold", timings)
    switch event.Kind
    {
        case "mouseleft", "mouseright":
            return [{Kind: "mouse", Button: event.Kind, Hold: hold}, {Kind: "wait", Ms: after}]
        case "camera", "pole", "fish":
            return [{Kind: "role", Role: event.Kind, Hold: hold}, {Kind: "wait", Ms: after}]
        case "presskey":
            key := AFSequenceCustomKey(event.Value)
            if key = ""
                throw Error("Invalid Trainer custom key.")
            return [{Kind: "custom", Key: key, Hold: hold}, {Kind: "wait", Ms: after}]
        case "legacyfirst", "legacykey", "legacynav":
            return [{Kind: "role", Role: event.Value, Hold: hold}, {Kind: "wait", Ms: after}]
        case "chat":
            ; Track a potentially unfinished draft BEFORE dispatching opener.
            ; Never submit a partial message or synthesize Escape on stop.
            return [{Kind: "chat-open", Hold: hold},
                {Kind: "wait", Ms: AFSequenceTiming(event, "open", timings)},
                {Kind: "chat-text", Text: event.Value, Delay: AFSequenceTiming(event, "typing", timings)},
                {Kind: "chat-submit", Hold: hold}, {Kind: "wait", Ms: after}]
        case "quick":
            route := AFSequenceResolveRoute(event, plan, loopMode)
            if !IsObject(route)
                throw Error("Invalid Trainer Quick Keys route.")
            ops := [], actions := 0
            first := AFSequenceTiming(event, "first", timings), gap := AFSequenceTiming(event, "gap", timings)
            for index, token in route.Tokens
            {
                if !RegExMatch(token, "^p([1-9][0-9]{0,2})([kn])([0-9])$", &m)
                    throw Error("Invalid Trainer route token.")
                delay := gap
                if m[2] == "k"
                {
                    actions += 1
                    delay := actions = 1 ? first : gap
                }
                if route.Delays.Has(index)
                    delay := route.Delays[index]
                ops.Push({Kind: "role", Role: m[3], Hold: hold}, {Kind: "wait", Ms: delay})
            }
            ops.Push({Kind: "wait", Ms: after})
            return ops
    }
    throw Error("Unrecognized Trainer action.")
}

CTWorkerSnapshot(payload)
{
    library := CTLibraryParse(payload)
    if library.Profiles.Length != 1
        throw Error("Expected one Trainer snapshot.")
    record := library.Profiles[1], plan := ParseMacroQuickKeyPlan(record.Plan)
    prep := AFSequenceParse(record.Prep), repeat := AFSequenceParse(record.LoopText)
    timings := CTProfileTimings(record)
    ; Preflight all typed operations before arming. No messages or input
    ; dispatch from preflight, even for a valid profile.
    for i, list in [prep, repeat]
        for event in list
            CTWorkerActionOps(event, plan, timings, i = 2)
    return {Id: record.Id, Key: record.Key, Toggle: library.Toggle, Restart: library.Restart,
        Plan: plan, Prep: prep, Repeat: repeat, Timings: timings}
}

; The CP385 saved/live binding reconciliation remains a prerequisite.
; This helper applies the final role and hotkey safety check to an already
; authenticated snapshot. No default key fallback for unresolved bindings.
CTWorkerResolveRole(roles, role, snapshot, blocked)
{
    if blocked.Has(role)
        return ""
    key := AFSafeBindingRole(roles, role, snapshot.Key, "Enter")
    if key = ""
        return ""
    try
    {
        vk := GetKeyVK(key)
        if !vk
            return ""
        for value in [snapshot.Toggle, snapshot.Restart]
        {
            parts := StrSplit(value, "+")
            if parts.Length = 1 && GetKeyVK(parts[1]) = vk
                return ""
        }
    }
    catch
        return ""
    return key
}

; An exact game lifetime captures the original saved configuration once.
; Any later changed role remains blocked until a new session, even if the
; file is edited back to its initial value. Preserve CP385 fail-closed
; behavior without storing game configuration text or personal paths.
CTWorkerBindingSnapshot(identity, saved)
{
    roles := AFBindingEmpty()
    for role, key in roles
        if !saved.Has(role)
            throw Error("Incomplete Trainer binding snapshot.")
        else
            roles[role] := saved[role]
    return {Identity: identity, AtAttach: roles.Clone(), Effective: roles, Blocked: Map()}
}

CTWorkerReconcileBindings(bindings, identity, saved, exactLive)
{
    if !exactLive || !(bindings.Identity == identity)
        return false
    effective := AFBindingEmpty()
    for role, key in effective
    {
        current := saved.Has(role) ? saved[role] : ""
        if !(current == bindings.AtAttach[role])
            bindings.Blocked[role] := true
        if !bindings.Blocked.Has(role)
            effective[role] := current
    }
    bindings.Effective := effective
    return true
}

; Fixed diagnostic vocabulary: no exception strings, profiles, keys, raw
; commands, credentials, paths, supplied text or identifiers can be logged.
CTWorkerLogEntry(code)
{
    switch code
    {
        case "armed": return {Category: "activity", Message: "Trainer armed."}
        case "preparing": return {Category: "activity", Message: "Trainer preparing."}
        case "running": return {Category: "activity", Message: "Trainer running."}
        case "paused": return {Category: "activity", Message: "Trainer paused."}
        case "stopped": return {Category: "activity", Message: "Trainer stopped."}
        case "defer": return {Category: "activity", Message: "Trainer maintenance deferred; continuing this game."}
        case "recover": return {Category: "activity", Message: "Trainer requested launcher recovery."}
        case "chat-pending": return {Category: "activity", Message: "Clear unfinished game chat before resuming."}
        case "lifetime": return {Category: "error", Message: "Trainer session lifetime changed."}
        case "worker-exit": return {Category: "error", Message: "Trainer worker stopped unexpectedly. Review Trainer logs before restarting."}
        case "input": return {Category: "error", Message: "Trainer input operation failed."}
        case "binding": return {Category: "error", Message: "Trainer binding unavailable or changed."}
        case "hotkey": return {Category: "error", Message: "Trainer hotkey registration failed."}
        case "protocol": return {Category: "error", Message: "Trainer session message rejected."}
        default: throw Error("Unknown Trainer diagnostic event.")
    }
}

CTWorkerContinuationToken(state, bindings)
{
    if state.Phase != "recovering" || !state.RecoverRequested || state.RunGeneration
        || state.ChatPending || !(state.Identity == bindings.Identity)
        throw Error("Trainer continuation state unavailable.")
    token := (state.Camera ? "1" : "0") (state.Pole ? "1" : "0")
    for role in CTWorkerContinuationRoles()
    {
        key := bindings.AtAttach[role]
        if key != "" && !RegExMatch(key, "^sc[0-9A-F]{3}\z")
            throw Error("Trainer continuation binding unavailable.")
        token .= (bindings.Blocked.Has(role) ? "1" : "0") (key = "" ? "---" : SubStr(key, 3))
    }
    CTWorkerParseContinuation(token)
    return token
}

; A same-game replacement worker must never establish an unrelated fresh
; binding baseline. Use current saved values only after reconciling against
; the old snapshot and permanent blocked-role flags.
CTWorkerRestoreContinuation(identity, continuation, current, exactLive)
{
    if !exactLive
        throw Error("Trainer continuation lifetime unavailable.")
    bindings := CTWorkerBindingSnapshot(identity, continuation.Baseline)
    bindings.Blocked := continuation.Blocked.Clone()
    if !CTWorkerReconcileBindings(bindings, identity, current, exactLive)
        throw Error("Trainer continuation binding reconciliation failed.")
    return bindings
}
