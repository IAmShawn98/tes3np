; Native Trainer keyboard binding resolution and bounded configuration parsing.
; No game input or live session state is accessed here.

ValidAutoFishKey(key)
{
    key := Trim(key)
    if key = ""
        return false
    try
        return GetKeyVK(key) != 0 || GetKeySC(key) != 0
    catch
        return false
}

ValidFishingBindings(toggle, restart, fish, submitKey := "Enter")
{
    ; Simple named keys and optional standard modifier prefixes. Compare
    ; physical virtual-key aliases and reserve preparation keys/digits.
    keys := []
    for value in [toggle, restart]
    {
        if !RegExMatch(value, "i)^(?:(?:Ctrl|Alt|Shift|Win)\+){0,4}(?:[A-Z0-9]+)$")
            return false
        parts := StrSplit(value, "+"), base := parts[parts.Length]
        if !ValidAutoFishKey(base) || RegExMatch(base, "i)^(?:[0-9]|Tab|Enter|Return|f|y|Ctrl|Control|Shift|Alt|LWin|RWin|LCtrl|RCtrl|LShift|RShift|LAlt|RAlt|Escape|Esc)$")
            return false
        try vk := GetKeyVK(base)
        catch
            return false
        if vk < 8 || vk = GetKeyVK(fish) || (vk >= 0x30 && vk <= 0x39) || vk = GetKeyVK(submitKey)
            return false
        mods := 0
        Loop parts.Length - 1
        {
            bit := Map("ctrl",1,"alt",2,"shift",4,"win",8)[StrLower(parts[A_Index])]
            if mods & bit
                return false
            mods |= bit
        }
        keys.Push(vk "|" mods)
    }
    return keys[1] != keys[2]
}


AFBindingTable()
{
    static result := 0
    if IsObject(result)
        return result
    result := Map()
    letters := [0x01E,0x030,0x02E,0x020,0x012,0x021,0x022,0x023,0x017,0x024,0x025,0x026,0x032,
        0x031,0x018,0x019,0x010,0x013,0x01F,0x014,0x016,0x02F,0x011,0x02D,0x015,0x02C]
    for index, sc in letters
        result[index + 3] := {Key: Format("sc{:03X}", sc), Label: Chr(64 + index)}
    Loop 10
        result[29 + A_Index] := {Key: Format("sc{:03X}", 1 + A_Index), Label: String(Mod(A_Index, 10))}
    ; Standard Windows set-1 codes (0x100 indicates an extended key).
    entries := [[40,0x01C,"Return","Enter"],[41,0x001,"Escape","Escape"],[42,0x00E,"Backspace","Backspace"],
        [43,0x00F,"Tab","Tab"],[44,0x039,"Space","Space"],[45,0x00C,"-","-"],
        [46,0x00D,"=","="],[47,0x01A,"[","["],[48,0x01B,"]","]"],[49,0x02B,"\","\"],
        [51,0x027,";",";"],[52,0x028,"'","'"],[53,0x029,"``","``"],[54,0x033,",",","],
        [55,0x034,".","."],[56,0x035,"/","/"],[57,0x03A,"CapsLock","Caps Lock"],
        [73,0x152,"Insert","Insert"],[74,0x147,"Home","Home"],[75,0x149,"PageUp","Page Up"],
        [76,0x153,"Delete","Delete"],[77,0x14F,"End","End"],[78,0x151,"PageDown","Page Down"],
        [79,0x14D,"Right","Right"],[80,0x14B,"Left","Left"],[81,0x150,"Down","Down"],[82,0x148,"Up","Up"],
        [84,0x135,"Keypad /","Keypad /"],[85,0x037,"Keypad *","Keypad *"],
        [86,0x04A,"Keypad -","Keypad -"],[87,0x04E,"Keypad +","Keypad +"],[88,0x11C,"Keypad Enter","Keypad Enter"],
        [89,0x04F,"Keypad 1","Keypad 1"],[90,0x050,"Keypad 2","Keypad 2"],[91,0x051,"Keypad 3","Keypad 3"],
        [92,0x04B,"Keypad 4","Keypad 4"],[93,0x04C,"Keypad 5","Keypad 5"],[94,0x04D,"Keypad 6","Keypad 6"],
        [95,0x047,"Keypad 7","Keypad 7"],[96,0x048,"Keypad 8","Keypad 8"],[97,0x049,"Keypad 9","Keypad 9"],
        [98,0x052,"Keypad 0","Keypad 0"],[99,0x053,"Keypad .","Keypad ."],
        [224,0x01D,"Left Ctrl","Left Ctrl"],[225,0x02A,"Left Shift","Left Shift"],[226,0x038,"Left Alt","Left Alt"],
        [228,0x11D,"Right Ctrl","Right Ctrl"],[229,0x036,"Right Shift","Right Shift"],[230,0x138,"Right Alt","Right Alt"]]
    for entry in entries
        result[entry[1]] := {Key: Format("sc{:03X}", entry[2]), Label: entry[4], SDLName: entry[3]}
    Loop 12
    {
        sc := A_Index <= 10 ? 0x03A + A_Index : (A_Index = 11 ? 0x057 : 0x058)
        result[57 + A_Index] := {Key: Format("sc{:03X}", sc), Label: "F" A_Index}
    }
    return result
}

AFBindingFromSDL(code)
{
    table := AFBindingTable()
    return table.Has(code) ? table[code].Key : ""
}

AFBindingFromSDLName(name)
{
    for code, binding in AFBindingTable()
        if StrLower(name) == StrLower(binding.HasOwnProp("SDLName") ? binding.SDLName : binding.Label)
            return binding.Key
    return ""
}

AFBindingDisplay(key)
{
    if key == ""
        return "Unavailable"
    for code, binding in AFBindingTable()
        if key == binding.Key
            return binding.Label
    return ""
}

AFBindingRoles()
{
    return Map("camera",30,"pole",28,"1",31,"2",32,"3",33,"4",34,"5",35,
        "6",36,"7",37,"8",38,"9",39,"0",40)
}

AFBindingEmpty()
{
    roles := Map("chat", "", "chatmode", "")
    for role, channel in AFBindingRoles()
        roles[role] := ""
    return roles
}

AFBindingDefaults()
{
    roles := AFBindingEmpty()
    roles["camera"] := AFBindingFromSDL(43), roles["pole"] := AFBindingFromSDL(9)
    roles["chat"] := AFBindingFromSDL(28), roles["chatmode"] := AFBindingFromSDL(59)
    Loop 10
        roles[String(Mod(A_Index, 10))] := AFBindingFromSDL(29 + A_Index)
    return roles
}

; MSXML validates the entire snapshot, with all external access disabled.
; Do not infer bindings from Control.name or match XML attributes by regex.
AFParseGameInput(text)
{
    result := AFBindingEmpty(), roles := AFBindingRoles(), byChannel := Map(), claimed := Map(), collisions := Map()
    for role, number in roles
        byChannel[number] := role
    if StrLen(text) > 1048576 || text = "" || RegExMatch(text, "i)<!\s*(DOCTYPE|ENTITY)")
        return result
    try
    {
        doc := ComObject("Msxml2.DOMDocument.6.0")
        doc.async := false, doc.validateOnParse := false, doc.resolveExternals := false
        doc.setProperty("ProhibitDTD", true)
        if !doc.loadXML(text) || doc.documentElement.nodeName != "Controller"
            return result
        controls := doc.selectNodes("/Controller/Control"), found := Map(), bad := Map()
        if controls.length > 4096
            return result
        Loop controls.length
        {
            control := controls.item(A_Index - 1)
            channels := control.selectNodes("Channel"), binders := control.selectNodes("KeyBinder")
            keys := []
            Loop binders.length
            {
                binder := binders.item(A_Index - 1), number := String(binder.getAttribute("key"))
                if !RegExMatch(number, "^(0|[1-9][0-9]{0,2})$") || number + 0 > 511
                    return AFBindingEmpty()
                ; Track all key claims, even on non-fishing controls/directions.
                code := number + 0
                if claimed.Has(code)
                    collisions[code] := true
                else
                    claimed[code] := true
                if String(binder.getAttribute("direction")) == "INCREASE"
                    keys.Push(code)
            }
            Loop channels.length
            {
                channel := channels.item(A_Index - 1), number := String(channel.getAttribute("number"))
                if !RegExMatch(number, "^(0|[1-9][0-9]{0,4})$")
                    return AFBindingEmpty()
                if !byChannel.Has(number + 0)
                    continue
                role := byChannel[number + 0]
                ; One direct, full-strength control with one keyboard assignment.
                ; Other device-only or blended controls are not guessed.
                percentage := String(channel.getAttribute("percentage"))
                if found.Has(role) || channels.length != 1 || keys.Length != 1 || binders.length != 1
                    || String(channel.getAttribute("direction")) != "DIRECT"
                    || !RegExMatch(percentage, "^1(?:\.0+)?$")
                {
                    bad[role] := true
                    continue
                }
                found[role] := keys[1]
            }
        }
        for role, code in found
            if !bad.Has(role) && !collisions.Has(code)
                result[role] := AFBindingFromSDL(code)
        return result
    }
    catch
        return AFBindingEmpty()
}

; Match the engine's case-sensitive section/key and # comment handling.
; Values other than Chat/keySay and Chat/keyChatMode are never returned or logged.
AFParseChatBinding(text)
{
    section := "", seen := Map(), found := false, value := "", modeFound := false, mode := ""
    seen.CaseSense := true
    invalid := {Valid: false, Found: false, Key: "", ModeFound: false, ModeKey: ""}
    for raw in StrSplit(text, "`n", "`r")
    {
        line := Trim(raw, " `t`r")
        if line = "" || SubStr(line, 1, 1) = "#"
            continue
        if SubStr(line, 1, 1) = "["
        {
            if !RegExMatch(line, "^\[([^\]]+)\](.*)$", &match)
                return invalid
            section := Trim(match[1], " `t"), line := Trim(match[2], " `t")
            if line = ""
                continue
        }
        if section = "" || !InStr(line, "=")
            return invalid
        position := InStr(line, "="), name := Trim(SubStr(line, 1, position - 1), " `t")
        if name = "" || InStr(name, Chr(1)) || InStr(section, Chr(1))
            return invalid
        identity := section Chr(1) name
        if seen.Has(identity)
            return invalid
        seen[identity] := true
        if section == "Chat" && name == "keySay"
            found := true, value := Trim(SubStr(line, position + 1), " `t")
        else if section == "Chat" && name == "keyChatMode"
            modeFound := true, mode := Trim(SubStr(line, position + 1), " `t")
    }
    return {Valid: true, Found: found, Key: found ? AFBindingFromSDLName(value) : "",
        ModeFound: modeFound, ModeKey: modeFound ? AFBindingFromSDLName(mode) : ""}
}

; Differentiate absent files from errors. Limit bytes before reading, and
; reject changed lengths; no persistent cache of credential-bearing text.
; Each caller performs the metadata check on the identical explicit path,
; captures its native error immediately, and provides the read-only callback.
AFReadGameConfig(attributes, attributeError, limit, openFile)
{
    if attributes = 0xFFFFFFFF
        return {State: (attributeError = 2 || attributeError = 3) ? "missing" : "invalid", Text: ""}
    if attributes & 0x10
        return {State: "invalid", Text: ""}
    try
    {
        handle := openFile.Call()
        try
        {
            length := handle.Length
            if length > limit
                return {State: "invalid", Text: ""}
            value := handle.Read()
            if handle.Length != length || handle.Pos != length || StrLen(value) > limit
                return {State: "invalid", Text: ""}
            return {State: "ok", Text: value}
        }
        finally handle.Close()
    }
    catch
        return {State: "invalid", Text: ""}
}

AFSequenceCustomKey(value)
{
    if !AFSequenceTextValid(value, 32) || value = "" || Trim(value) != value
        return ""
    for code, binding in AFBindingTable()
        if StrLower(value) == StrLower(binding.Label)
            || (binding.HasOwnProp("SDLName") && StrLower(value) == StrLower(binding.SDLName))
            return binding.Key
    ; Restrict fallback to known keyboard names; no mouse, joystick, raw
    ; virtual/scan codes, modifier expressions or multi-key sequences.
    if !RegExMatch(value, "i)^(Ctrl|Control|Shift|Alt|[LR](?:Ctrl|Control|Shift|Alt|Win)|Esc|Return|BS|Del|Ins|PgUp|PgDn|PrintScreen|ScrollLock|Pause|NumLock|AppsKey|F(?:1[3-9]|2[0-4])|Numpad(?:[0-9]|Dot|Div|Mult|Add|Sub|Enter|Ins|End|Down|PgDn|Left|Clear|Right|Home|Up|PgUp|Del))$")
        return ""
    return AFBindingPhysical(value)
}

AFBindingPhysical(key)
{
    if key = ""
        return ""
    try
    {
        code := GetKeySC(key)
        return code ? Format("sc{:03X}", code) : ""
    }
    catch
        return ""
}

AFBindingSameKey(left, right)
{
    if left = "" || right = ""
        return false
    a := AFBindingPhysical(left), b := AFBindingPhysical(right)
    if a != "" && a == b
        return true
    ; A generic modifier aliases both sides; do not guess which side is used.
    for aliases in [["Ctrl", "Control", "sc01D", "sc11D"], ["Shift", "sc02A", "sc036"], ["Alt", "sc038", "sc138"]]
    {
        generic := false, leftMatch := false, rightMatch := false
        for index, alias in aliases
        {
            if left = alias || (index >= aliases.Length - 1 && a = alias)
                leftMatch := true
            if right = alias || (index >= aliases.Length - 1 && b = alias)
                rightMatch := true
            if index < aliases.Length - 1 && (left = alias || right = alias)
                generic := true
        }
        if generic && leftMatch && rightMatch
            return true
    }
    return false
}

AFSafeBindingRole(roles, role, fishingKey, submitKey)
{
    if !roles.Has("chat") || !roles.Has("chatmode") || role = "chatmode"
        return ""
    opener := roles["chat"], mode := roles["chatmode"]
    ; An unresolved or changed chat assignment could intercept any intended
    ; key; fail closed rather than guessing the running game's GUI state.
    if opener = "" || mode = "" || AFBindingSameKey(opener, mode)
        return ""
    key := role = "fish" ? fishingKey : (roles.Has(role) ? roles[role] : "")
    if AFBindingPhysical(key) = "" || AFBindingSameKey(key, mode)
        return ""
    if role != "chat"
        return AFBindingSameKey(key, opener) ? "" : key
    if AFBindingSameKey(opener, submitKey) || AFBindingSameKey(mode, submitKey)
        || AFBindingSameKey(opener, fishingKey) || AFBindingSameKey(submitKey, fishingKey)
        return ""
    for other, otherKey in roles
        if other != "chat" && other != "chatmode"
            && (AFBindingSameKey(opener, otherKey) || AFBindingSameKey(submitKey, otherKey))
            return ""
    return key
}
