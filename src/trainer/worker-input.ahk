; CP385 saved binding resolution and fixed input dispatcher. No executable or arbitrary Send expression accepted.

CTWorkerReadSavedBindings(clientFolder := "")
{
    static lastXML := "", lastInput := 0
    attributes := DllCall("GetFileAttributesW", "WStr", A_MyDocuments "\My Games\OpenMW\input_v3.xml", "UInt")
    attributeError := A_LastError
    input := AFReadGameConfig(attributes, attributeError, 1048576, () => FileOpen(A_MyDocuments "\My Games\OpenMW\input_v3.xml", "r", "UTF-8"))
    if input.State = "missing"
    {
        attributes := DllCall("GetFileAttributesW", "WStr", A_MyDocuments "\My Games\OpenMW\input_v2.xml", "UInt")
        attributeError := A_LastError
        input := AFReadGameConfig(attributes, attributeError, 1048576, () => FileOpen(A_MyDocuments "\My Games\OpenMW\input_v2.xml", "r", "UTF-8"))
    }
    if input.State = "missing"
        resolved := AFBindingDefaults()
    else if input.State = "ok"
    {
        if !IsObject(lastInput) || input.Text != lastXML
            lastInput := AFParseGameInput(input.Text), lastXML := input.Text
        resolved := lastInput.Clone()
    }
    else
        resolved := AFBindingEmpty()
    ; Match the engine's local-default/global-default and user override order.
    ; Missing overrides differ from explicitly invalid or unassigned values.
    ; Never log or retain the complete client configuration (it can contain a password).
    resolved["chat"] := "", resolved["chatmode"] := ""
    attributes := DllCall("GetFileAttributesW", "WStr", A_MyDocuments "\My Games\OpenMW\tes3mp-client.cfg", "UInt")
    attributeError := A_LastError
    user := AFReadGameConfig(attributes, attributeError, 262144, () => FileOpen(A_MyDocuments "\My Games\OpenMW\tes3mp-client.cfg", "r", "UTF-8"))
    if user.State = "invalid"
        return resolved
    parsed := user.State = "ok" ? AFParseChatBinding(user.Text) : AFParseChatBinding("")
    if !parsed.Valid
        return resolved
    if clientFolder = ""
        defaults := AFParseChatBinding("[Chat]`nkeySay=Y`nkeyChatMode=F2`n")
    else
    {
        attributes := DllCall("GetFileAttributesW", "WStr", clientFolder "\tes3mp-client-default.cfg", "UInt")
        attributeError := A_LastError
        source := AFReadGameConfig(attributes, attributeError, 262144, () => FileOpen(clientFolder "\tes3mp-client-default.cfg", "r", "UTF-8"))
        if source.State = "missing"
        {
            attributes := DllCall("GetFileAttributesW", "WStr", A_ProgramFiles "\OpenMW\tes3mp-client-default.cfg", "UInt")
            attributeError := A_LastError
            source := AFReadGameConfig(attributes, attributeError, 262144, () => FileOpen(A_ProgramFiles "\OpenMW\tes3mp-client-default.cfg", "r", "UTF-8"))
        }
        if source.State != "ok"
            return resolved
        defaults := AFParseChatBinding(source.Text)
        if !defaults.Valid
            return resolved
    }
    resolved["chat"] := parsed.Found ? parsed.Key : defaults.Key
    resolved["chatmode"] := parsed.ModeFound ? parsed.ModeKey : defaults.ModeKey
    return resolved
}

; A saved binding file is not proof of the engine's live state. Keep the
; first exact-lifetime snapshot, block changed roles until a new lifetime,
; and never switch a running game to a newly saved assignment blindly.
CTWorkerGameExact(channel)
{
    parts := StrSplit(channel.Identity, "|"), pid := 0
    return CTWorkerProcessLive(channel.Game, Integer(parts[6]), Integer(parts[7]))
        && DllCall("User32\GetWindowThreadProcessId", "Ptr", channel.Hwnd, "UInt*", &pid, "UInt")
        && pid = Integer(parts[6])
}

CTWorkerLive(channel, foreground := false)
{
    return CTWorkerTick() - channel.Lease <= 5000
        && CTWorkerExactLive(channel.Identity, channel.Launcher, -1, channel.Game, foreground)
}

CTWorkerDispatchReady(runtime, generation, loopMode)
{
    return CTWorkerCanDispatch(runtime.State, runtime.Channel.Identity, generation, loopMode,
        !runtime.Closing && CTWorkerLive(runtime.Channel))
}

CTWorkerWait(runtime, ms, generation, loopMode)
{
    deadline := CTWorkerTick() + ms
    Sleep(-1)
    while CTWorkerDispatchReady(runtime, generation, loopMode)
    {
        left := deadline - CTWorkerTick()
        if left <= 0
            return true
        Sleep(Min(left, 100))
    }
    return false
}

CTWorkerRefreshInput(runtime)
{
    if !CTWorkerLive(runtime.Channel)
        return false
    SplitPath(CTWorkerProcessPath(runtime.Channel.Game), , &folder)
    saved := CTWorkerReadSavedBindings(folder)
    if !CTWorkerLive(runtime.Channel)
        return false
    if !IsObject(runtime.Bindings)
        runtime.Bindings := CTWorkerBindingSnapshot(runtime.Channel.Identity, saved)
    else if !CTWorkerReconcileBindings(runtime.Bindings, runtime.Channel.Identity, saved, true)
        return false
    runtime.BindingTick := CTWorkerTick()
    return true
}

CTWorkerInputRole(runtime, role)
{
    if !IsObject(runtime.Bindings)
        return ""
    return CTWorkerResolveRole(runtime.Bindings.Effective, role, runtime.Snapshot, runtime.Bindings.Blocked)
}

CTWorkerSafeCustom(runtime, key)
{
    roles := runtime.Bindings.Effective
    if AFBindingPhysical(key) = "" || AFSafeBindingRole(roles, "fish", key, "Enter") = ""
        return ""
    for value in [runtime.Snapshot.Toggle, runtime.Snapshot.Restart]
    {
        parts := StrSplit(value, "+")
        if parts.Length = 1 && GetKeyVK(parts[1]) = GetKeyVK(key)
            return ""
    }
    return key
}

; Atomic pairs: cancellation may be delayed at most one bounded hold. A
; release is still attempted against the original live game if host dies.
CTWorkerKeyPair(runtime, key, hold, generation, loopMode)
{
    key := AFBindingPhysical(key)
    if !RegExMatch(key, "^sc[0-9A-F]{3}\z") || hold < 1 || hold > 1000 || runtime.KeyHeld != ""
        return false
    old := Critical("On"), down := false, channel := runtime.Channel
    try
    {
        if !CTWorkerDispatchReady(runtime, generation, loopMode)
            return false
        down := true, runtime.KeyHeld := key
        ControlSend("{" key " down}", , "ahk_id " channel.Hwnd)
        Sleep(hold)
        if !CTWorkerGameExact(channel)
            return false
        ControlSend("{" key " up}", , "ahk_id " channel.Hwnd)
        down := false, runtime.KeyHeld := ""
        return CTWorkerDispatchReady(runtime, generation, loopMode)
    }
    finally
    {
        try
        {
            if down && CTWorkerGameExact(channel)
            {
                try
                {
                    ControlSend("{" key " up}", , "ahk_id " channel.Hwnd)
                    runtime.KeyHeld := ""
                }
            }
        }
        finally Critical(old)
    }
}

CTWorkerCursorOnGame(hwnd)
{
    if !WinActive("ahk_id " hwnd)
        return false
    MouseGetPos(, , &under)
    return under = hwnd && !!WinActive("ahk_id " hwnd)
}

CTWorkerMouseBusy(physicalOnly := false)
{
    for key in ["LButton", "RButton", "MButton", "XButton1", "XButton2"]
        if GetKeyState(key, "P") || (!physicalOnly && GetKeyState(key))
            return true
    return false
}

CTWorkerReleaseMouse(runtime)
{
    if runtime.MouseHeld != ""
    {
        SendEvent("{Blind}{" runtime.MouseHeld " up}")
        runtime.MouseHeld := ""
    }
}

CTWorkerPostLeft(hwnd, down, position)
{
    if !DllCall("User32\PostMessageW", "Ptr", hwnd, "UInt", down ? 0x0201 : 0x0202,
        "UPtr", down ? 1 : 0, "Ptr", position, "Int")
        throw Error("Trainer mouse message unavailable.")
}

CTWorkerMousePair(runtime, operation, generation, loopMode)
{
    buttons := Map("mouseleft", "Left", "mouseright", "Right", "wheelup", "WheelUp", "wheeldown", "WheelDown")
    if !buttons.Has(operation.Button) || operation.Hold < 0 || operation.Hold > 1000 || IsObject(runtime.BackgroundHeld)
        return false
    button := buttons[operation.Button], wheel := button = "WheelUp" || button = "WheelDown"
    if !wheel && operation.Hold < 1
        return false
    old := Critical("On"), channel := runtime.Channel, hwnd := channel.Hwnd, down := false, position := 0
    target := "ahk_id " hwnd
    try
    {
        if !CTWorkerDispatchReady(runtime, generation, loopMode)
            return false
        if WinActive(target)
        {
            if runtime.MouseHeld != "" || CTWorkerMouseBusy() || !CTWorkerCursorOnGame(hwnd)
                return false
            key := wheel ? button : (button = "Left" ? "LButton" : "RButton")
            if wheel
            {
                SendEvent("{Blind}{" key "}")
                return CTWorkerDispatchReady(runtime, generation, loopMode) && CTWorkerCursorOnGame(hwnd)
            }
            runtime.MouseHeld := key
            try
            {
                SendEvent("{Blind}{" key " down}")
                finish := CTWorkerTick() + operation.Hold
                loop
                {
                    if !CTWorkerGameExact(channel) || !CTWorkerLive(channel, true)
                        || CTWorkerMouseBusy(true) || !CTWorkerCursorOnGame(hwnd)
                        return false
                    remaining := finish - CTWorkerTick()
                    if remaining <= 0
                        break
                    Sleep(Min(remaining, 15))
                }
            }
            finally CTWorkerReleaseMouse(runtime)
            return CTWorkerDispatchReady(runtime, generation, loopMode) && CTWorkerCursorOnGame(hwnd)
        }
        if wheel
            ControlClick(, target, , button, 1, "NA")
        else
        {
            if button = "Left"
            {
                rect := Buffer(16, 0)
                if DllCall("User32\IsIconic", "Ptr", hwnd, "Int")
                    || !DllCall("User32\GetClientRect", "Ptr", hwnd, "Ptr", rect, "Int")
                    return false
                w := NumGet(rect, 8, "Int"), h := NumGet(rect, 12, "Int")
                if w < 1 || h < 1 || w > 65535 || h > 65535
                    return false
                position := ((h // 2) << 16) | (w // 2)
                if !CTWorkerDispatchReady(runtime, generation, loopMode)
                    return false
                down := true, runtime.BackgroundHeld := {Button: button, Position: position}
                CTWorkerPostLeft(hwnd, true, position)
            }
            else
            {
                down := true, runtime.BackgroundHeld := {Button: button, Position: 0}
                ControlClick(, target, , button, 1, "NA D")
            }
            Sleep(operation.Hold)
            if !CTWorkerGameExact(channel)
                return false
            if button = "Left"
                CTWorkerPostLeft(hwnd, false, position)
            else
                ControlClick(, target, , button, 1, "NA U")
            down := false, runtime.BackgroundHeld := 0
        }
        return CTWorkerDispatchReady(runtime, generation, loopMode)
    }
    finally
    {
        try
        {
            if down && CTWorkerGameExact(channel)
            {
                try
                {
                    if button = "Left"
                        CTWorkerPostLeft(hwnd, false, position)
                    else
                        ControlClick(, target, , button, 1, "NA U")
                    runtime.BackgroundHeld := 0
                }
            }
        }
        finally Critical(old)
    }
}

CTWorkerDispatchOperation(runtime, op, generation, loopMode)
{
    if !CTWorkerDispatchReady(runtime, generation, loopMode) || runtime.KeyHeld != ""
        || IsObject(runtime.BackgroundHeld) || runtime.MouseHeld != ""
        return false
    if op.Kind = "wait"
        return CTWorkerWait(runtime, op.Ms, generation, loopMode)
    if CTWorkerTick() - runtime.BindingTick >= 2000 && !CTWorkerRefreshInput(runtime)
        return false
    if op.Kind = "mouse"
        return CTWorkerMousePair(runtime, op, generation, loopMode)
    if op.Kind = "chat-text"
    {
        if !runtime.State.ChatPending || CTWorkerInputRole(runtime, "chat") = ""
            return false
        for char in StrSplit(op.Text)
        {
            old := Critical("On")
            try
            {
                if !CTWorkerDispatchReady(runtime, generation, loopMode)
                    return false
                ControlSend("{Text}" char, , "ahk_id " runtime.Channel.Hwnd)
            }
            finally Critical(old)
            if !CTWorkerWait(runtime, op.Delay, generation, loopMode)
                return false
            if CTWorkerTick() - runtime.BindingTick >= 2000
                if !CTWorkerRefreshInput(runtime) || CTWorkerInputRole(runtime, "chat") = ""
                    return false
        }
        return true
    }
    ; Keep intent, chat state, physical key resolution and key pair atomic.
    old := Critical("On"), role := ""
    try
    {
        if !CTWorkerDispatchReady(runtime, generation, loopMode)
            return false
        switch op.Kind
        {
            case "role": role := op.Role, key := CTWorkerInputRole(runtime, role)
            case "custom":
                key := CTWorkerSafeCustom(runtime, op.Key)
                for tracked in ["camera", "pole"]
                    if AFBindingSameKey(key, CTWorkerInputRole(runtime, tracked))
                        role := tracked
            case "chat-open":
                key := CTWorkerInputRole(runtime, "chat")
                if key = "" || runtime.State.ChatPending
                    return false
                runtime.State.ChatPending := true
            case "chat-submit":
                if !runtime.State.ChatPending || CTWorkerInputRole(runtime, "chat") = ""
                    return false
                key := "Enter"
            default: return false
        }
        if key = "" || !CTWorkerKeyPair(runtime, key, op.Hold, generation, loopMode)
            return false
        if role = "camera"
            runtime.State.Camera := !runtime.State.Camera
        else if role = "pole"
            runtime.State.Pole := !runtime.State.Pole
        if op.Kind = "chat-submit"
            runtime.State.ChatPending := false
        return true
    }
    finally Critical(old)
}


; Retry only input actually owned by this worker. If the original window
; disappears while the game is still alive, do not send to another HWND
; and do not acknowledge a successful stop.
CTWorkerReleaseOwned(runtime)
{
    CTWorkerReleaseMouse(runtime)
    if runtime.KeyHeld = "" && !IsObject(runtime.BackgroundHeld)
        return true
    channel := runtime.Channel
    if DllCall("Kernel32\WaitForSingleObject", "Ptr", channel.Game, "UInt", 0, "UInt") = 0
    {
        runtime.KeyHeld := "", runtime.BackgroundHeld := 0
        return true
    }
    if !CTWorkerGameExact(channel)
        return false
    target := "ahk_id " channel.Hwnd
    if runtime.KeyHeld != ""
    {
        ControlSend("{" runtime.KeyHeld " up}", , target)
        runtime.KeyHeld := ""
    }
    if IsObject(runtime.BackgroundHeld)
    {
        held := runtime.BackgroundHeld
        if held.Button = "Left"
            CTWorkerPostLeft(channel.Hwnd, false, held.Position)
        else
            ControlClick(, target, , held.Button, 1, "NA U")
        runtime.BackgroundHeld := 0
    }
    return true
}
