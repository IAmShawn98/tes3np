; Native Character Trainer model. No startup, GUI, persistence, or game input.
; The launcher and fixed worker can share these bounded data formats.
; Timing defaults are call-local; profile-specific defaults are passed explicitly.

CTTimingDefaults()
{
    return Map("LoginCharMs", 75, "CameraPauseMs", 500, "ChatPauseMs", 500,
        "AfkPauseMs", 1000, "UnsheathMs", 1000, "KeyHoldMs", 75, "FishingHoldMs", 50,
        "FishingSeconds", 6, "FirstPotionMs", 3000, "PotionGapMs", 500, "MaintenanceMinutes", 30)
}

CTProfileTimings(record)
{
    timings := CTTimingDefaults()
    timings["FishingSeconds"] := record.Interval, timings["FirstPotionMs"] := record.First
    timings["PotionGapMs"] := record.Gap, timings["MaintenanceMinutes"] := record.Reboot
    return timings
}

ParseFishingSequence(value)
{
    if value = "-"
        return []
    if StrLen(value) > 1200 || value = ""
        return 0
    events := StrSplit(value, ",")
    if events.Length > 100
        return 0
    for event in events
    {
        if RegExMatch(event, "^(camera|afk|quick|pole|fish|[kan][0-9])$")
            continue
        if !RegExMatch(event, "^w([1-9][0-9]{0,4})$", &m) || m[1] + 0 < 100 || m[1] + 0 > 30000
            return 0
    }
    return events
}

FormatFishingSequence(events)
{
    value := ""
    for event in events
        value .= (value = "" ? "" : ",") event
    return value = "" ? "-" : value
}

FishingSequenceHas(events, kind)
{
    for event in events
        if event.Kind == kind
            return true
    return false
}

FishingSequenceProblem(prep, loopEvents, plan, planValid := true)
{
    if !IsObject(prep) || !IsObject(loopEvents) || !loopEvents.Length
        return "Add at least one repeating action to the Action List."
    ; These arrays were parsed and validated at load or save. Avoid encoding
    ; the entire settings payload on each timer tick.
    for index, items in [prep, loopEvents]
        for event in items
        {
            if event.Kind = "quick" && (!planValid || !IsObject(AFSequenceResolveRoute(event, plan, index = 2)))
                return "Review the Quick Keys route before applying this sequence."
            if RegExMatch(event.Kind, "^legacy(first|key|nav)$") && !AFSavedSlotPresent(event, plan)
                return "Review the saved Quick Key " event.Value " event; its assignment is missing."
        }
    return AFSequencePageProblem(prep, loopEvents, plan)
}

; Validate modeled page context across structured routes, including the next
; loop iteration. Raw legacy events are user-directed; a known navigation
; changes the modeled page, an unresolvable one leaves it unknown. This is
; not a measurement of the live game page or an automatic navigation policy.
AFSequencePageProblem(prep, loopEvents, plan)
{
    if !FishingSequenceHas(prep, "quick") && !FishingSequenceHas(loopEvents, "quick")
        return ""
    if !IsObject(plan)
        return "Review the Quick Keys configuration before applying this sequence."
    current := plan.Start
    passes := [prep, loopEvents]
    if FishingSequenceHas(loopEvents, "quick")
        passes.Push(loopEvents)
    for passIndex, items in passes
    {
        for eventIndex, event in items
        {
            if event.Kind = "quick"
            {
                route := AFSequenceResolveRoute(event, plan, passIndex != 1)
                if !IsObject(route)
                    return "Review the Quick Keys route before applying this sequence."
                if !route.Tokens.Length
                    continue
                if current != plan.Start
                {
                    listName := passIndex = 1 ? "Run Once at Start" : "Repeat Until Stopped"
                    cycle := passIndex = 3 ? " (next cycle)" : ""
                    return listName " event " eventIndex cycle ": Quick Keys must start on the configured page. Review earlier page switches."
                }
                current := route.End
            }
            else if current && RegExMatch(event.Kind, "^legacy(first|key|nav)$")
            {
                page := plan.Pages[current]
                if event.Value == page.Next
                    current += 1
                else if event.Value == page.Prev
                    current -= 1
                else if event.Kind = "legacynav" || page.Keys == "-" || !InStr(page.Keys, event.Value, true)
                    current := 0
            }
        }
    }
    return ""
}

MacroQuickKeyEmptyPage()
{
    return {Prev: "-", Next: "-", Keys: "-"}
}

ParseMacroQuickKeyPlan(value)
{
    if StrLen(value) > 2000 || !RegExMatch(value, "^[1-9][0-9]*\|[-0-9,|]+$")
        return 0
    parts := StrSplit(value, "|")
    start := parts.RemoveAt(1) + 0
    if start < 1 || start > parts.Length
        return 0
    pages := []
    for index, part in parts
    {
        bits := StrSplit(part, ",")
        if bits.Length != 3
            return 0
        prevKey := bits[1], nextKey := bits[2], keys := bits[3]
        if !RegExMatch(prevKey, "^[-0-9]$") || !RegExMatch(nextKey, "^[-0-9]$")
            || !RegExMatch(keys, "^(-|[0-9]{1,10})$")
            || (prevKey != "-" && prevKey == nextKey)
            || (index = 1 && prevKey != "-") || (index = parts.Length && nextKey != "-")
            return 0
        if keys != "-"
        {
            seen := Map()
            for digit in StrSplit(keys)
            {
                if seen.Has(digit) || digit == prevKey || digit == nextKey
                    return 0
                seen[digit] := true
            }
        }
        pages.Push({Prev: prevKey, Next: nextKey, Keys: keys})
    }
    return {Start: start, Pages: pages}
}

FormatMacroQuickKeyPlan(plan)
{
    value := String(plan.Start)
    for page in plan.Pages
        value .= "|" page.Prev "," page.Next "," page.Keys
    return value
}

MacroQuickKeyPageLabel(plan, pageIndex)
{
    number := pageIndex - plan.Start + 1
    return number < 1 ? "Legacy prior page " (1 - number) : "Page " number (pageIndex = plan.Start ? " (start)" : "")
}

; Toggle action digits or assign a direction, creating an adjacent page only
; when the user supplies its navigation key. A digit cannot play two roles.
EditMacroQuickKeyPlan(plan, index, digit, direction := 0)
{
    if !RegExMatch(digit, "^[0-9]$") || index < 1 || index > plan.Pages.Length
        return 0
    page := plan.Pages[index]
    if !direction
    {
        if digit == page.Prev || digit == page.Next
            return 0
        keys := page.Keys = "-" ? "" : page.Keys
        keys := InStr(keys, digit, true) ? StrReplace(keys, digit, "", true) : keys digit
        page.Keys := keys == "" ? "-" : keys
        return index
    }
    if (direction != -1 && direction != 1) || (direction < 0 && index <= plan.Start)
        return 0
    if digit == (direction < 0 ? page.Next : page.Prev)
        return 0
    if page.Keys != "-"
    {
        keys := StrReplace(page.Keys, digit, "", true)
        page.Keys := keys == "" ? "-" : keys
    }
    if direction < 0
    {
        page.Prev := digit
        return index - 1
    }
    page.Next := digit
    if index = plan.Pages.Length
        plan.Pages.Push(MacroQuickKeyEmptyPage())
    return index + 1
}

; Construct a complete, deterministic traversal before sending any input.
; Begin at the start page, visit each selected page once, and return to start
; when the configured reverse links permit it. Try either direction first.
MacroQuickKeyRoute(plan)
{
    low := plan.Start, high := plan.Start
    for index, page in plan.Pages
        if page.Keys != "-"
            low := Min(low, index), high := Max(high, index)
    for targets in [low = plan.Start ? [high] : high = plan.Start ? [low] : [high, low],
        low = plan.Start ? [high] : high = plan.Start ? [low] : [low, high]]
    {
        steps := [], visited := Map(), current := plan.Start, valid := true
        AppendMacroQuickKeyActions(plan, current, steps, visited)
        for target in targets
        {
            while current != target
            {
                direction := target > current ? 1 : -1
                key := direction > 0 ? plan.Pages[current].Next : plan.Pages[current].Prev
                if key = "-"
                {
                    valid := false
                    break
                }
                steps.Push({Page: current, Key: key, Navigation: true})
                current += direction
                AppendMacroQuickKeyActions(plan, current, steps, visited)
            }
            if !valid
                break
        }
        if !valid
            continue
        ; Only append a return leg if the whole return is available.
        returnSteps := [], finalPage := current
        while current != plan.Start
        {
            direction := current < plan.Start ? 1 : -1
            key := direction > 0 ? plan.Pages[current].Next : plan.Pages[current].Prev
            if key = "-"
                break
            returnSteps.Push({Page: current, Key: key, Navigation: true})
            current += direction
        }
        if current = plan.Start
            for step in returnSteps
                steps.Push(step)
        return {Steps: steps, End: current = plan.Start ? current : finalPage}
    }
    return 0
}

AppendMacroQuickKeyActions(plan, index, steps, visited)
{
    if visited.Has(index)
        return
    visited[index] := true
    keys := plan.Pages[index].Keys
    if keys != "-"
        for digit in StrSplit(keys)
            steps.Push({Page: index, Key: digit, Navigation: false})
}


; Extension-owned grid state. The host only displays captions, flags and emits events.

AFBindingLabel(key)
{
    labels := Map("LCtrl", "Left Ctrl", "RCtrl", "Right Ctrl", "LShift", "Left Shift", "RShift", "Right Shift",
        "LAlt", "Left Alt", "RAlt", "Right Alt", "Ctrl", "Ctrl", "Space", "Space")
    display := AFBindingDisplay(key)
    return display != "" ? display : (labels.Has(key) ? labels[key] : (StrLen(key) = 1 ? StrUpper(key) : key))
}

AFSequenceSeconds(milliseconds)
{
    whole := milliseconds // 1000, remainder := Mod(milliseconds, 1000)
    return remainder ? whole "." RTrim(Format("{:03}", remainder), "0") : String(whole)
}

AFSequenceMilliseconds(seconds)
{
    ; Exact decimal conversion. Retain historical millisecond precision;
    ; the custom editor's provisional range is 0.100 through 3600 seconds.
    if !RegExMatch(seconds, "^(0|[1-9][0-9]{0,3})(?:\.([0-9]{1,3}))?$", &m)
        throw Error("Enter seconds with up to three decimal places.")
    result := (m[1] + 0) * 1000 + (m[2] = "" ? 0 : SubStr(m[2] "000", 1, 3) + 0)
    if result < 100 || result > 3600000
        throw Error("Wait must be between 0.1 and 3600 seconds.")
    return String(result)
}

AFSequenceNumericSpec(kind, timings := 0)
{
    if !IsObject(timings)
        timings := CTTimingDefaults()
    if kind = "wait" || kind = "waitcustom"
        return ""
    hold := "hold|Key hold (ms)|" (kind = "fish" ? timings["FishingHoldMs"] : timings["KeyHoldMs"]) "|1|1000"
    after := ";after|Delay after action (ms)|"
    switch kind
    {
        case "camera": return hold after timings["CameraPauseMs"] "|0|3600000"
        case "pole": return hold after timings["UnsheathMs"] "|0|3600000"
        case "chat": return hold ";open|Chat opening delay (ms)|" timings["ChatPauseMs"] "|0|5000"
            . ";typing|Delay per character (ms)|" timings["LoginCharMs"] "|0|250" after timings["AfkPauseMs"] "|0|3600000"
        case "quick": return hold ";first|First quick key wait (ms)|" timings["FirstPotionMs"] "|0|3600000"
            . ";gap|Later keys and page switch (ms)|" timings["PotionGapMs"] "|0|3600000" after "0|0|3600000"
        case "legacyfirst": return hold after timings["FirstPotionMs"] "|0|3600000"
        case "legacykey", "legacynav": return hold after timings["PotionGapMs"] "|0|3600000"
        case "fish", "presskey": return hold after "0|0|3600000"
        case "mouseright", "mouseleft": return "hold|Mouse hold (ms)|75|1|1000" after "0|0|3600000"
        case "wheelup", "wheeldown": return "after|Delay after action (ms)|0|0|3600000"
    }
    return ""
}

AFSequenceTiming(event, id, timings := 0)
{
    fields := ListV2NumericFields(AFSequenceNumericSpec(event.Kind, timings))
    values := ListV2NumericValues(ListV2NumericRow(event), fields)
    for field in fields
        if field.Id == id
            return values.Has(id) ? values[id] : field.Default
    throw Error("Unknown event timing.")
}

AFSequenceTextValid(value, limit)
{
    return Type(value) = "String" && StrLen(value) <= limit
        && !RegExMatch(value, "[\x00-\x1F\x7F-\x9F\x{2028}\x{2029}]")
}

AFSequenceCommandValid(value)
{
    return AFSequenceTextValid(value, 80) && !!RegExMatch(value, "^/[^\s/].*$")
}

AFSequenceHex(value)
{
    bytes := StrPut(value, "UTF-8")
    data := Buffer(bytes, 0)
    StrPut(value, data, "UTF-8")
    result := ""
    Loop bytes - 1
        result .= Format("{:02X}", NumGet(data, A_Index - 1, "UChar"))
    return result
}

AFSequenceUnhex(value)
{
    if Mod(StrLen(value), 2) || !RegExMatch(value, "^[0-9A-F]*$")
        throw Error("Malformed sequence text encoding.")
    count := StrLen(value) // 2
    if !count
        return ""
    data := Buffer(count + 1, 0)
    Loop count
    {
        byte := Integer("0x" SubStr(value, A_Index * 2 - 1, 2))
        if !byte
            throw Error("Null byte in sequence text.")
        NumPut("UChar", byte, data, A_Index - 1)
    }
    decoded := StrGet(data, count, "UTF-8")
    if AFSequenceHex(decoded) != value
        throw Error("Invalid UTF-8 in sequence text.")
    return decoded
}

AFSequenceInstance(id, kind, value := "", name := "", numeric := "")
{
    return {Id: id, Kind: kind, Value: value, Name: name, Numeric: numeric}
}

AFSequenceInstanceValid(item)
{
    if !IsObject(item) || !item.HasOwnProp("Id") || !item.HasOwnProp("Kind")
        || !item.HasOwnProp("Value") || !item.HasOwnProp("Name")
        return false
    if Type(item.Id) != "Integer" || item.Id < 1 || item.Id > 999999999
        || Type(item.Kind) != "String" || !RegExMatch(item.Kind, "^(camera|pole|fish|chat|presskey|mouseright|mouseleft|wheelup|wheeldown|wait|waitcustom|legacyfirst|legacykey|legacynav|quick)$")
        || !AFSequenceTextValid(item.Name, 64) || Type(item.Value) != "String"
        return false
    try ListV2NumericValues(ListV2NumericRow(item), ListV2NumericFields(AFSequenceNumericSpec(item.Kind)))
    catch
        return false
    switch item.Kind
    {
        case "camera", "pole", "fish", "mouseright", "mouseleft", "wheelup", "wheeldown": return item.Value == ""
        case "chat": return AFSequenceCommandValid(item.Value)
        case "presskey": return AFSequenceCustomKey(item.Value) != ""
        ; Preserve historical millisecond values, including retired presets.
        ; 3600000 ms is a provisional ceiling for the new model, not a UI policy.
        case "wait", "waitcustom": return !!RegExMatch(item.Value, "^[1-9][0-9]{0,6}\z")
            && item.Value + 0 >= 100 && item.Value + 0 <= 3600000
        case "legacyfirst", "legacykey", "legacynav": return !!RegExMatch(item.Value, "^[0-9]\z")
        case "quick":
            if item.Value == ""
                return true
            if !AFSequenceTextValid(item.Value, 3000)
                return false
            parts := StrSplit(item.Value, "#")
            if parts.Length != 2 || !IsObject(ParseMacroQuickKeyPlan(parts[1]))
                return false
            entries := StrSplit(parts[2], ",")
            if entries.Length > 100
                return false
            for entry in entries
            {
                try step := ListV2StepParts(entry)
                catch
                    return false
                if !RegExMatch(step.Token, "^p[1-9][0-9]{0,2}[kn][0-9]$")
                    return false
            }
            return true
    }
    return false
}

AFSequenceFormat(items)
{
    if !(items is Array) || items.Length > 100
        throw Error("Sequence exceeds 100 events.")
    result := "v2|", seen := Map()
    for index, item in items
    {
        if !AFSequenceInstanceValid(item) || seen.Has(item.Id)
            throw Error("Invalid or duplicate sequence instance.")
        seen[item.Id] := true
        result .= (index = 1 ? "" : ",") item.Id ":" item.Kind ":" AFSequenceHex(item.Value) ":" AFSequenceHex(item.Name)
        if ListV2NumericRow(item) != ""
            result .= ":" AFSequenceHex(item.Numeric)
    }
    if StrLen(result) > 30000
        throw Error("Sequence exceeds the storage limit.")
    return result
}

AFSequenceParse(value)
{
    if Type(value) != "String" || StrLen(value) > 30000
        return 0
    if SubStr(value, 1, 3) != "v2|"
        return AFSequenceMigrate(value)
    result := [], seen := Map(), payload := SubStr(value, 4)
    if payload == ""
        return result
    records := StrSplit(payload, ",")
    if records.Length > 100
        return 0
    try
    {
        for record in records
        {
            fields := StrSplit(record, ":")
            if (fields.Length != 4 && fields.Length != 5) || !RegExMatch(fields[1], "^[1-9][0-9]{0,8}$")
                return 0
            item := AFSequenceInstance(Integer(fields[1]), fields[2], AFSequenceUnhex(fields[3]), AFSequenceUnhex(fields[4]),
                fields.Length = 5 ? AFSequenceUnhex(fields[5]) : "")
            if !AFSequenceInstanceValid(item) || seen.Has(item.Id)
                return 0
            seen[item.Id] := true
            result.Push(item)
        }
        return AFSequenceFormat(result) == value ? result : 0
    }
    catch
        return 0
}

AFSequenceMigrate(value)
{
    legacy := ParseFishingSequence(value)
    if !IsObject(legacy)
        return 0
    result := []
    for id, token in legacy
    {
        switch token
        {
            case "camera", "pole", "fish", "quick": result.Push(AFSequenceInstance(id, token))
            case "afk": result.Push(AFSequenceInstance(id, "chat", "/afk"))
            default:
                prefix := SubStr(token, 1, 1), value := SubStr(token, 2)
                kind := Map("a", "legacyfirst", "k", "legacykey", "n", "legacynav", "w", "wait")[prefix]
                result.Push(AFSequenceInstance(id, kind, value))
        }
    }
    return result
}

; New instances and duplicates receive a fresh list-local identity. The input
; array and source instance are never mutated by duplication or validation.
AFSequenceNextId(items)
{
    highest := 0
    for item in items
        highest := Max(highest, item.Id)
    if highest >= 999999999
        throw Error("No available sequence instance identity.")
    return highest + 1
}

AFSequenceDuplicate(items, index)
{
    if items.Length >= 100 || index < 1 || index > items.Length
        return 0
    source := items[index]
    return AFSequenceInstance(AFSequenceNextId(items), source.Kind, source.Value, source.Name, ListV2NumericRow(source))
}

AFSequenceRouteToken(step)
{
    return "p" step.Page (step.Navigation ? "n" : "k") step.Key
}

AFSequenceDefaultRoute(plan)
{
    route := MacroQuickKeyRoute(plan)
    if !IsObject(route)
        return 0
    tokens := []
    for step in route.Steps
        tokens.Push(AFSequenceRouteToken(step))
    return {Tokens: tokens, End: route.End, Delays: Map()}
}

; An explicit route is tied to the configuration used to create it. An
; assignment change must be reviewed, not silently retargeted to another page.
; Validate reordered steps against the existing default multiset and page
; transitions; preserve the original first-action versus navigation delays.
AFSequenceResolveRoute(item, plan, requireReturn := false)
{
    if !AFSequenceInstanceValid(item) || item.Kind != "quick" || !IsObject(plan)
        return 0
    defaultRoute := AFSequenceDefaultRoute(plan)
    if !IsObject(defaultRoute)
        return 0
    if item.Value == ""
        return (!requireReturn || defaultRoute.End = plan.Start) ? defaultRoute : 0
    parts := StrSplit(item.Value, "#")
    if parts[1] != FormatMacroQuickKeyPlan(plan)
        return 0
    entries := StrSplit(parts[2], ","), tokens := [], delays := Map()
    if !entries.Length || entries.Length > defaultRoute.Tokens.Length
        return 0
    for index, entry in entries
    {
        try step := ListV2StepParts(entry)
        catch
            return 0
        tokens.Push(step.Token)
        if step.Delay != ""
            delays[index] := step.Delay + 0
    }
    remaining := Map()
    for token in defaultRoute.Tokens
        remaining[token] := remaining.Has(token) ? remaining[token] + 1 : 1
    current := plan.Start
    for token in tokens
    {
        if !remaining.Has(token) || remaining[token] <= 0
            return 0
        remaining[token] -= 1
        if !RegExMatch(token, "^p([1-9][0-9]{0,2})([kn])([0-9])$", &m) || m[1] + 0 != current
            return 0
        page := plan.Pages[current]
        if m[2] = "n"
        {
            if m[3] == page.Next
                current += 1
            else if m[3] == page.Prev
                current -= 1
            else
                return 0
            if current < 1 || current > plan.Pages.Length
                return 0
        }
        else if page.Keys == "-" || !InStr(page.Keys, m[3], true)
            return 0
    }
    if requireReturn && current != plan.Start
        return 0
    return {Tokens: tokens, End: current, Delays: delays}
}

; The native Trainer owns the choice catalog. Legacy raw events and retired waits
; remain valid saved instances but cannot be added through this catalog.
AFSequenceHasQuickAssignments(plan)
{
    if !IsObject(plan)
        return false
    for page in plan.Pages
        if page.Keys != "-" || page.Prev != "-" || page.Next != "-"
            return true
    return false
}

AFSequenceChoice(kind, caption, value := "", editor := "")
{
    return {Kind: kind, Caption: caption, Value: value, Editor: editor}
}

AFSequenceCatalog(plan, cameraLabel, rodLabel, fishLabel)
{
    groups := [{Caption: "General Actions", Choices: [
        AFSequenceChoice("camera", "Switch camera (" cameraLabel ")"),
        AFSequenceChoice("chat", "Send /x through chat (Custom)", "", "command"),
        AFSequenceChoice("pole", "Toggle Fishing Rod (" rodLabel ")"),
        AFSequenceChoice("fish", "Press Fishing key (" fishLabel ")"),
        AFSequenceChoice("presskey", "Press x key", "x", "key")]}]
    for kind in ["mouseright", "mouseleft", "wheelup", "wheeldown"]
        groups[1].Choices.Push(AFSequenceChoice(kind, AFSequenceMouseCaption(kind)))
    if AFSequenceHasQuickAssignments(plan)
        groups.Push({Caption: "Quick Keys", Choices: [AFSequenceChoice("quick", "Run Quick Keys", "", "route")]})
    waits := []
    for seconds in [10, 15, 20, 25, 30]
        waits.Push(AFSequenceChoice("wait", "Wait " seconds " seconds", String(seconds * 1000)))
    waits.Push(AFSequenceChoice("waitcustom", "Wait x (Custom)", "", "seconds"))
    groups.Push({Caption: "Delay", Choices: waits})
    return groups
}

; Internal milliseconds preserve retired values and avoid floating-point
; conversion during migration. Custom instances retain their own display type
; even if their configured duration matches one of the offered presets.
AFSequenceWaitLabel(milliseconds)
{
    whole := milliseconds // 1000, remainder := Mod(milliseconds, 1000)
    seconds := remainder ? whole "." RTrim(Format("{:03}", remainder), "0") : String(whole)
    return "Wait " seconds (milliseconds = 1000 ? " second" : " seconds")
}

AFSequenceMouseCaption(kind)
{
    switch kind
    {
        case "mouseright": return "Click Right Mouse"
        case "mouseleft": return "Click Left Mouse"
        case "wheelup": return "Scroll Mouse Wheel (up)"
        case "wheeldown": return "Scroll Mouse Wheel (down)"
    }
    return ""
}

AFSequenceCaption(item, cameraLabel, rodLabel, fishLabel, honorName := true)
{
    if honorName && item.Name != ""
        return item.Name
    switch item.Kind
    {
        case "camera": return "Switch camera (" cameraLabel ")"
        case "chat": return "Send " item.Value " through chat (Custom)"
        case "pole": return "Toggle Fishing Rod (" rodLabel ")"
        case "fish": return "Press Fishing key (" fishLabel ")"
        case "presskey": return "Press " item.Value " key"
        case "mouseright", "mouseleft", "wheelup", "wheeldown": return AFSequenceMouseCaption(item.Kind)
        case "quick": return "Run Quick Keys"
        case "wait": return AFSequenceWaitLabel(item.Value + 0)
        case "waitcustom": return AFSequenceWaitLabel(item.Value + 0) " (Custom)"
        case "legacyfirst": return "First quick key " item.Value " (Saved)"
        case "legacykey": return "Press quick key " item.Value " (Saved)"
        case "legacynav": return "Switch page with key " item.Value " (Saved)"
    }
    return "Unknown event"
}

; The editor must stage a complete pair of lists. Reject invalid model data or
; stale custom routes before adopting either list. Empty legacy Quick Keys
; groups are preserved as no-ops; only the add catalog hides unassigned keys.
AFSequenceListsProblem(prep, loopEvents, plan, planValid := true)
{
    try
    {
        AFSequenceFormat(prep)
        AFSequenceFormat(loopEvents)
    }
    catch
        return "Invalid sequence instance or storage limit."
    return FishingSequenceProblem(prep, loopEvents, plan, planValid)
}


; Resolve only saved keyboard assignments from the supported TES3MP engine.
; SDL scancodes are physical keys, not Win32 virtual keys or decimal AHK SCs.
; Unresolved, conflicting, mouse/controller-only, and changed-live bindings
; never become guessed key sends. Fishing itself remains manually assigned.

AFSavedSlotPresent(event, plan)
{
    if !IsObject(plan)
        return false
    for page in plan.Pages
    {
        if event.Kind = "legacynav" && (page.Prev == event.Value || page.Next == event.Value)
            return true
        if event.Kind != "legacynav" && page.Keys != "-" && InStr(page.Keys, event.Value, true)
            return true
    }
    return false
}

CTNameValid(name)
{
    return AFSequenceTextValid(name, 48) && name != "" && name == Trim(name) && !InStr(name, Chr(34))
}

; Optional presentation metadata, separate from the executable plan.
; Physical page indexes are stable: new drafts never prepend pages.
CTSlotChoices()
{
    return [{Id: "potion", Caption: "Potion"}, {Id: "water-breathing", Caption: "Water Breathing"},
        {Id: "previous-page", Caption: "Previous Page"}, {Id: "next-page", Caption: "Next Page"}]
}

CTSlotIcons()
{
    ; Old saved prototype identifiers remain valid and round-trip unchanged.
    icons := Map("potion-red", "Potion", "potion-blue", "Potion", "potion-green", "Potion")
    for item in CTSlotChoices()
        icons[item.Id] := item.Caption
    return icons
}

CTSlotArtworkId(id)
{
    if id = "potion-red" || id = "potion-blue" || id = "potion-green"
        return "potion"
    return id
}

CTSlotDisplayIcon(info)
{
    ; A real page link has priority over optional visual decoration.
    return info.Link < 0 ? "previous-page" : info.Link > 0 ? "next-page" : CTSlotArtworkId(info.Icon)
}

CTSlotDisplayName(info)
{
    id := CTSlotDisplayIcon(info), icons := CTSlotIcons()
    return info.Label != "" ? info.Label : (icons.Has(id) ? icons[id] : "")
}

CTSlotDecorFormat(decor, plan)
{
    if !(decor is Map)
        throw Error("Invalid Quick Key appearance.")
    result := "", count := 0, icons := CTSlotIcons()
    if !decor.Count
        return ""
    ; Appearance on a browsed empty future page does not create a gameplay page.
    Loop 333
    {
        pageIndex := A_Index
        for digit in StrSplit("1234567890")
        {
            key := pageIndex ":" digit
            if !decor.Has(key)
                continue
            item := decor[key]
            if pageIndex < plan.Start || (item.Icon != "" && !icons.Has(item.Icon))
                || !AFSequenceTextValid(item.Label, 32) || Trim(item.Label) != item.Label
                || (item.Icon = "" && item.Label = "")
                throw Error("Invalid Quick Key appearance.")
            result .= (count ? "," : "") key ":" item.Icon ":" AFSequenceHex(item.Label)
            count += 1
        }
    }
    if count != decor.Count || StrLen(result) > 60000
        throw Error("Quick Key appearance exceeds its storage limit.")
    return result
}

CTSlotDecorParse(value, plan)
{
    decor := Map()
    if StrLen(value) > 60000
        throw Error("Quick Key appearance exceeds its storage limit.")
    if value != ""
    {
        for entry in StrSplit(value, ",")
        {
            if !RegExMatch(entry, "^([1-9][0-9]{0,3}):([0-9]):([a-z-]*):([0-9A-F]*)$", &m)
                throw Error("Malformed Quick Key appearance.")
            key := m[1] ":" m[2]
            if decor.Has(key)
                throw Error("Duplicate Quick Key appearance.")
            decor[key] := {Icon: m[3], Label: AFSequenceUnhex(m[4])}
        }
    }
    if !(CTSlotDecorFormat(decor, plan) == value)
        throw Error("Noncanonical Quick Key appearance.")
    return decor
}

CTRecord(id, name, key, plan, prep, loopEvents, timings, decor := "")
{
    return {Id: id, Name: name, Key: key, Plan: FormatMacroQuickKeyPlan(plan),
        Prep: AFSequenceFormat(prep), LoopText: AFSequenceFormat(loopEvents),
        Interval: timings["FishingSeconds"], First: timings["FirstPotionMs"],
        Gap: timings["PotionGapMs"], Reboot: timings["MaintenanceMinutes"], Decor: decor}
}

CTRecordValid(record, toggle, restart)
{
    if !RegExMatch(String(record.Id), "^[1-9][0-9]{0,8}$") || !CTNameValid(record.Name)
        || !ValidAutoFishKey(record.Key) || !ValidFishingBindings(toggle, restart, record.Key)
        return false
    plan := ParseMacroQuickKeyPlan(record.Plan), prep := AFSequenceParse(record.Prep), loopEvents := AFSequenceParse(record.LoopText)
    if !IsObject(plan) || !IsObject(prep) || !IsObject(loopEvents) || FormatMacroQuickKeyPlan(plan) != record.Plan
        || AFSequenceFormat(prep) != record.Prep || AFSequenceFormat(loopEvents) != record.LoopText
        || FishingSequenceProblem(prep, loopEvents, plan, IsObject(MacroQuickKeyRoute(plan))) != ""
        return false
    try CTSlotDecorParse(record.HasOwnProp("Decor") ? record.Decor : "", plan)
    catch
        return false
    for item in [[record.Interval, 1, 120], [record.First, 0, 30000], [record.Gap, 0, 10000], [record.Reboot, 0, 1440]]
        if !RegExMatch(String(item[1]), "^(0|[1-9][0-9]{0,5})$") || item[1] < item[2] || item[1] > item[3]
            return false
    return true
}

CTLibraryFormat(profiles, toggle, restart, includeDecor := true)
{
    if !(profiles is Array) || profiles.Length > 20 || !ValidFishingBindings(toggle, restart, "LCtrl")
        throw Error("Invalid trainer library or shared hotkeys.")
    ids := Map(), names := Map()
    names.CaseSense := "Off"
    result := "ct-v1`t" AFSequenceHex(toggle) "`t" AFSequenceHex(restart)
    for record in profiles
    {
        if !CTRecordValid(record, toggle, restart) || ids.Has(record.Id) || names.Has(record.Name)
            throw Error("Invalid trainer, duplicate name, or conflicting hotkeys.")
        ids[record.Id] := true, names[record.Name] := true
        result .= "`n" record.Id "`t" AFSequenceHex(record.Name) "`t" AFSequenceHex(record.Key)
            . "`t" record.Plan "`t" record.Prep "`t" record.LoopText "`t" record.Interval
            . "`t" record.First "`t" record.Gap "`t" record.Reboot
        if includeDecor && record.HasOwnProp("Decor") && record.Decor != ""
            result .= "`t" record.Decor
    }
    if StrLen(result) > 1300000
        throw Error("Trainer library exceeds the storage limit.")
    return result
}

CTLibraryParse(value)
{
    if Type(value) != "String" || StrLen(value) > 1300000
        throw Error("Trainer library is too large.")
    lines := StrSplit(value, "`n")
    if !lines.Length || lines.Length > 21
        throw Error("Invalid trainer count.")
    header := StrSplit(lines.RemoveAt(1), "`t")
    if header.Length != 3 || header[1] != "ct-v1"
        throw Error("Unrecognized trainer library format.")
    toggle := AFSequenceUnhex(header[2]), restart := AFSequenceUnhex(header[3]), profiles := []
    for line in lines
    {
        fields := StrSplit(line, "`t")
        if (fields.Length != 10 && fields.Length != 11) || !RegExMatch(fields[1], "^[1-9][0-9]{0,8}$")
            throw Error("Malformed trainer record.")
        for index in [7, 8, 9, 10]
            if !RegExMatch(fields[index], "^(0|[1-9][0-9]{0,5})$")
                throw Error("Invalid trainer timing.")
        profiles.Push({Id: Integer(fields[1]), Name: AFSequenceUnhex(fields[2]), Key: AFSequenceUnhex(fields[3]),
            Plan: fields[4], Prep: fields[5], LoopText: fields[6], Interval: Integer(fields[7]),
            First: Integer(fields[8]), Gap: Integer(fields[9]), Reboot: Integer(fields[10]),
            Decor: fields.Length = 11 ? fields[11] : ""})
    }
    if !(CTLibraryFormat(profiles, toggle, restart) == value)
        throw Error("Trainer library did not round-trip.")
    return {Profiles: profiles, Toggle: toggle, Restart: restart}
}
