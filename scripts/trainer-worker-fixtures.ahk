; Synthetic source fixtures only. No real processes, hotkeys or input.
CTWorkerFixtureReject(callback)
{
    try callback.Call()
    catch
        return
    throw Error("Invalid Trainer worker operation succeeded.")
}

CheckNativeTrainerWorker()
{
    identity := CTWorkerIdentity("0123456789ABCDEF0123456789ABCDEF", 123, 1000, 456, 2000, 789, 3000, 4096)
    other := CTWorkerIdentity("0123456789ABCDEF0123456789ABCDEF", 123, 1000, 456, 2000, 789, 3001, 4096)
    ready := CTWorkerFrame(identity, 1, "ready")
    if CTWorkerParseFrame(ready, identity, 1, CTWorkerNotices()).Kind != "ready"
        throw Error("Trainer ready message did not round-trip.")
    lease := CTWorkerFrame(identity, 1, "lease")
    if CTWorkerParseFrame(lease, identity, 1, CTWorkerHostCommands()).Kind != "lease"
        throw Error("Trainer lease message did not round-trip.")
    CTWorkerFixtureReject(() => CTWorkerParseFrame(lease, identity, 1, CTWorkerNotices()))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 1, "lease", 7))
    progress := CTWorkerFrame(identity, 2, "progress", 7, "prep|2|1|4|500|0")
    parsedProgress := CTWorkerParseFrame(progress, identity, 2, CTWorkerNotices())
    details := CTWorkerParseProgress(parsedProgress.Payload)
    if details.Index != 2 || details.Done != 1 || details.WaitMs != 500
        throw Error("Trainer bounded progress round-trip failed.")
    CTWorkerFixtureReject(() => CTWorkerParseFrame(progress, identity, 2, CTWorkerHostCommands()))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 2, "progress", 7, "prep|3|1|4|500|0"))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 2, "progress", 7, "prep|2|1|101|500|0"))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 2, "progress", 7, "prep|02|1|4|500|0"))
    resume := CTWorkerFrame(identity, 3, "resume", 7)
    if CTWorkerParseFrame(resume, identity, 3, CTWorkerHostCommands()).Kind != "resume"
        throw Error("Trainer recovery resume direction failed.")
    CTWorkerFixtureReject(() => CTWorkerParseFrame(resume, identity, 3, CTWorkerNotices()))
    defer := CTWorkerFrame(identity, 4, "defer", 7)
    if CTWorkerParseFrame(defer, identity, 4, CTWorkerHostCommands()).Kind != "defer"
        throw Error("Trainer maintenance deferral direction failed.")
    CTWorkerFixtureReject(() => CTWorkerParseFrame(defer, identity, 4, CTWorkerNotices()))

    CTWorkerFixtureReject(() => CTWorkerParseFrame(ready, other, 1, CTWorkerNotices()))
    CTWorkerFixtureReject(() => CTWorkerParseFrame(ready, identity, 2, CTWorkerNotices()))
    CTWorkerFixtureReject(() => CTWorkerParseFrame(ready, identity, 1, CTWorkerHostCommands()))
    CTWorkerFixtureReject(() => CTWorkerParseFrame(ready "extra", identity, 1, CTWorkerNotices()))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 1, "launch", 0, "anything"))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 1, "stop", 0))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 1, "start", 1, "invalid"))
    record := CTRecord(7, "Fixture", "LCtrl", ParseMacroQuickKeyPlan("1|-,-,-"), [], AFSequenceParse("fish"), CTTimingDefaults())
    snapshot := CTLibraryFormat([record], "F8", "F9")
    requested := CTWorkerFrame(identity, 5, "start-run", 7, snapshot)
    if CTWorkerParseFrame(requested, identity, 5, CTWorkerHostCommands()).Payload != snapshot
        throw Error("Trainer full-start snapshot round-trip failed.")
    CTWorkerFixtureReject(() => CTWorkerParseFrame(requested, identity, 5, CTWorkerNotices()))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 5, "start-run", 8, snapshot))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 5, "start-run", 7, "invalid"))
    state := CTWorkerNewState(identity), prep := AFSequenceParse("camera,pole")
    if !CTWorkerArm(state, 7) || CTWorkerBeginRun(state, state.Generation, true)
        throw Error("Trainer implicitly started on arm.")
    if !CTWorkerInitialResumeAllowed(state, 7, "full", true)
        || !CTWorkerInitialResumeAllowed(state, 7, "prepared", true)
        || CTWorkerInitialResumeAllowed(state, 7, "", true)
        || CTWorkerInitialResumeAllowed(state, 7, "unknown", true)
        || CTWorkerInitialResumeAllowed(state, 8, "full", true)
        || CTWorkerInitialResumeAllowed(state, 7, "full", false)
        throw Error("Trainer initial authorization gate failed.")
    stoppedArm := CTWorkerNewState(identity)
    CTWorkerArm(stoppedArm, 7), CTWorkerStop(stoppedArm, 7)
    if CTWorkerInitialResumeAllowed(stoppedArm, 7, "full", true)
        throw Error("Trainer initial authorization survived cancellation.")
    if CTWorkerIntent(state, "toggle", false, prep) || !CTWorkerIntent(state, "restart", true, prep)
        throw Error("Trainer intent gate failed.")
    generation := state.Generation
    if !CTWorkerBeginRun(state, generation, false) || !CTWorkerCanDispatch(state, identity, generation, false, true)
        throw Error("Trainer preparation did not start.")
    if CTWorkerCanDispatch(state, other, generation, false, true) || CTWorkerCanDispatch(state, identity, generation, false, false)
        throw Error("Trainer dispatched across a lifetime boundary.")
    if !CTWorkerIntent(state, "toggle", true, prep) || CTWorkerCanDispatch(state, identity, generation, false, true)
        || CTWorkerIntent(state, "toggle", true, prep)
        throw Error("Trainer cancellation/unwind gate failed.")
    if !CTWorkerEndRun(state, generation) || !CTWorkerIntent(state, "toggle", true, prep)
        throw Error("Trainer quick resume failed.")
    generation := state.Generation
    if !CTWorkerBeginRun(state, generation, true) || !CTWorkerStop(state, 7)
        || CTWorkerCanDispatch(state, identity, generation, true, true) || CTWorkerStopped(state, 7, true)
        throw Error("Trainer stop did not invalidate an active run.")
    if !CTWorkerEndRun(state, generation) || CTWorkerStopped(state, 7, false) || !CTWorkerStopped(state, 7, true)
        throw Error("Trainer stop acknowledgement was premature.")
    if !CTWorkerArm(state, 7) || !CTWorkerIntent(state, "toggle", true, prep)
        || !CTWorkerRequestRecovery(state, true) || CTWorkerRequestRecovery(state, true)
        throw Error("Trainer recovery intent was not single-use.")

    if CTWorkerDeferRecovery(state, false) || !CTWorkerDeferRecovery(state, true)
        || !state.Prepared || state.Phase != "running" || CTWorkerDeferRecovery(state, true)
        || !CTWorkerRequestRecovery(state, true)
        throw Error("Trainer maintenance deferral failed.")
    if !LegacyExtensionsRetired() || BundledWorkerPath("import-macro.ps1") != ""
        || BundledWorkerPath("extension-catalog.ps1") != ""
        throw Error("Retired extension worker available.")
    if PortableBackupImportKind("trainers-v1.txt", false, 6) != "trainer"
        || PortableBackupImportKind("other.txt", true, 0) != ""
        throw Error("Trainer legacy import selection failed.")
    record := {CharacterKey: "A", State: "LoggingIn"}
    otherRecord := {CharacterKey: "A", State: "LoggingIn"}
    wrongRecord := {CharacterKey: "B", State: "LoggingIn"}
    ticket := {Character: "A", Record: 0}
    if !CTLauncherWaitingMatches(ticket, record) || CTLauncherWaitingMatches(ticket, wrongRecord)
        throw Error("Trainer waiting character selection failed.")
    ticket.Record := record
    if CTLauncherWaitingMatches(ticket, otherRecord) || !CTLauncherWaitingMatches(ticket, record)
        throw Error("Trainer waiting lifetime claim failed.")
    record.State := "Failed"
    if !CTLauncherWaitingMatches(ticket, otherRecord)
        throw Error("Trainer waiting retry failed.")

    timings := CTTimingDefaults(), timings["FirstPotionMs"] := 1234
    wait := CTWorkerActionOps(AFSequenceInstance(1, "wait", "100"), 0, timings, false)
    if wait.Length != 1 || wait[1].Ms != 100
        throw Error("Trainer wait operation changed.")
    chat := CTWorkerActionOps(AFSequenceInstance(1, "chat", "/fixture"), 0, timings, false)
    if chat.Length != 5 || chat[1].Kind != "chat-open" || chat[3].Kind != "chat-text" || chat[4].Kind != "chat-submit"
        throw Error("Trainer chat operation ordering changed.")
    fish := CTWorkerActionOps(AFSequenceInstance(1, "fish"), 0, timings, true)
    if fish[1].Role != "fish" || fish[1].Hold != timings["FishingHoldMs"]
        throw Error("Trainer fishing hold changed.")
    roles := AFBindingDefaults(), bindings := CTWorkerBindingSnapshot(identity, roles)
    changed := roles.Clone(), changed["camera"] := ""
    if !CTWorkerReconcileBindings(bindings, identity, changed, true)
        || !bindings.Blocked.Has("camera") || bindings.Effective["camera"] != ""
        throw Error("Trainer changed binding was not blocked.")
    if !CTWorkerReconcileBindings(bindings, identity, roles, true)
        || bindings.Effective["camera"] != ""
        || CTWorkerReconcileBindings(bindings, other, roles, true)
        throw Error("Trainer binding was restored or accepted across a lifetime.")
    token := CTWorkerContinuationToken(state, bindings)
    info := CTWorkerParseContinuation(token)
    if StrLen(token) != 58 || !info.Blocked.Has("camera") || !info.Camera || !info.Pole
        throw Error("Trainer continuation state was not preserved.")
    recover := CTWorkerFrame(identity, 5, "recover", 7, token)
    replacement := CTWorkerIdentity("FEDCBA9876543210FEDCBA9876543210", 123, 1000, 457, 2001, 789, 3000, 4096)
    restore := CTWorkerFrame(replacement, 1, "restore-prepared", 7, token)
    if CTWorkerParseFrame(recover, identity, 5, CTWorkerNotices()).Payload != token
        || CTWorkerParseFrame(restore, replacement, 1, CTWorkerHostCommands()).Payload != token
        throw Error("Trainer continuation protocol failed.")
    CTWorkerFixtureReject(() => CTWorkerParseFrame(recover, identity, 5, CTWorkerHostCommands()))
    CTWorkerFixtureReject(() => CTWorkerParseFrame(restore, replacement, 1, CTWorkerNotices()))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 5, "recover", 7, token "X"))
    CTWorkerFixtureReject(() => CTWorkerFrame(identity, 5, "recover", 7))
    changed := roles.Clone(), changed["pole"] := ""
    retained := CTWorkerRestoreContinuation(replacement, info, changed, true)
    if !retained.Blocked.Has("camera") || !retained.Blocked.Has("pole")
        || retained.Effective["camera"] != "" || retained.Effective["pole"] != ""
        throw Error("Trainer continuation revived changed bindings.")
    next := CTWorkerNewState(replacement)
    if !CTWorkerArm(next, 7) || CTWorkerContinuePrepared(next, info, false)
        || !CTWorkerContinuePrepared(next, info, true) || !next.Prepared
        || CTWorkerContinuePrepared(next, info, true)
        throw Error("Trainer prepared continuation transition failed.")
    generation := next.Generation, simple := [AFSequenceInstance(1, "fish")]
    if !CTWorkerBeginRun(next, generation, true)
        || !CTWorkerMayRetryFish(next, replacement, generation, simple, true, true, true)
        || CTWorkerMayRetryFish(next, replacement, generation, simple, false, true, true)
        || CTWorkerMayRetryFish(next, replacement, generation, simple, true, false, true)
        || CTWorkerMayRetryFish(next, identity, generation, simple, true, true, true)
        || CTWorkerMayRetryFish(next, replacement, generation, [simple[1], simple[1]], true, true, true)
        throw Error("Trainer simple retry gate failed.")
    if !CTWorkerStop(next, 7) || CTWorkerMayRetryFish(next, replacement, generation, simple, true, true, true)
        throw Error("Trainer retried after explicit cancellation.")
    game := {PID: 789, Birth: 3000, HWND: 4096}
    ticket := {Record: game, Birth: 3000, Identity: identity}
    if !CTLauncherSameGameLifetime(ticket, game) || CTLauncherSameGameLifetime(ticket, game.Clone())
        throw Error("Trainer continuation record identity gate failed.")
    game.HWND := 4097
    if CTLauncherSameGameLifetime(ticket, game)
        throw Error("Trainer continuation accepted a replacement HWND.")
    CTWorkerFixtureReject(() => CTWorkerLogEntry("personal arbitrary message"))
    if CTWorkerLogEntry("binding").Category != "error"
        throw Error("Trainer diagnostic category changed.")
}

CheckNativeTrainerHost()
{
    identity := CTWorkerIdentity("0123456789ABCDEF0123456789ABCDEF", 123, 1000, 456, 2000, 789, 3000, 4096)
    host := {Identity: identity, Phase: "starting", Ready: false, ActiveId: 0,
        Recovery: false, StoppedAck: false, ChatPending: false, Closing: false,
        Sent: 0, Queued: [], Deadline: 0, ExitCode: -1, LastActiveId: 7}
    log := (*) => true
    CTHostNotice(host, {Kind: "ready", Id: 0}, log)
    if host.Phase != "ready" || !CTHostStatus(host).Idle
        throw Error("Trainer host ready transition failed.")
    CTWorkerFixtureReject(() => CTHostNotice(host, {Kind: "ready", Id: 0}, log))
    host.Phase := "arming", host.ActiveId := 7
    CTWorkerFixtureReject(() => CTHostNotice(host, {Kind: "armed", Id: 8}, log))
    CTWorkerFixtureReject(() => CTHostNotice(host, {Kind: "running", Id: 7}, log))
    host.Resume := true, host.PreparedContinuation := "fixture"
    CTHostNotice(host, {Kind: "armed", Id: 7}, log)
    if host.Resume || host.PreparedContinuation != "" || host.Queued.Length != 1
        || host.Queued[1].Kind != "resume"
        || CTWorkerParseFrame(StrGet(host.Queued[1].Bytes.Ptr + 4, "UTF-8"), identity, host.Sent, CTWorkerHostCommands()).Id != 7
        throw Error("Trainer host failed to authorize the first run after arm.")
    host.Queued := []
    CTHostNotice(host, {Kind: "preparing", Id: 7}, log)
    if host.Phase != "preparing"
        throw Error("Trainer host preparation transition failed.")
    CTHostNotice(host, {Kind: "running", Id: 7}, log)
    CTHostNotice(host, {Kind: "paused", Id: 7}, log)
    if host.Phase != "paused" || CTHostStatus(host).Idle || !CTHostStop(host, 7)
        throw Error("Trainer host stop transition failed.")
    if host.Queued.Length != 1 || host.Queued[1].Kind != "stop" || CTHostStatus(host).CleanStop
        throw Error("Trainer host falsely acknowledged stop.")
    CTHostNotice(host, {Kind: "chat-pending", Id: 7}, log)
    CTHostNotice(host, {Kind: "stopped", Id: 7}, log)
    if !host.StoppedAck || !host.ChatPending || host.Queued.Length != 2 || host.Queued[2].Kind != "shutdown"
        || CTHostStatus(host).Idle || CTHostStatus(host).CleanStop
        throw Error("Trainer host failed to wait for process exit.")
    owner := {Host: host, Pending: 0}
    host.Recovery := true, host.LostWhileRunning := true
    if CTHostStatus(host).ActiveId != 7 || !CTHostControllerStop(owner, 7) || host.Recovery || host.LostWhileRunning
        throw Error("Trainer explicit stop after worker acknowledgement failed.")
    host.Phase := "exited", host.ExitCode := 0
    if !CTHostStatus(host).CleanStop || !CTHostStatus(host).Idle
        throw Error("Trainer host clean stop transition failed.")
}
