; Native Trainer model regression fixtures. No game or production profile access.

AFSequenceCheckIntegration()
{
    plan := ParseMacroQuickKeyPlan("1|-,9,12|8,-,3")
    prep := AFSequenceParse("camera,afk,quick,pole,a1,w250"), loopEvents := AFSequenceParse("fish")
    prep[2].Name := "Command café 雪, a:b"
    text := AFSequenceWireSnapshot(7, plan, prep, loopEvents, "Tab", "F", "Left Ctrl")
    view := ListV2ParseView(text, 7, 2, true)
    if !IsObject(view) || view.Groups.Length != 3 || view.Choices.Length != 16 || view.Lists[1][6].Value != "0.25"
        throw Error("Sequence view lost catalog or legacy wait.")
    if IsObject(ListV2ParseView(text, 8, 2, true)) || IsObject(ListV2ParseView(text "extra" Chr(10), 7, 2, true))
        throw Error("Stale or extra list records accepted.")
    rows := view.Lists[1], route := view.Routes["quick"]
    rows[2].Value := "/foo a:b,café", rows[2].Name := "New name", rows[2].Numeric := "open=321;after=0"
    rows[1].Numeric := "hold=100;after=1250"
    rows[6].Value := "1.25"
    rows[3].Value := ListV2OrderValue(["p1k2~0", "p1k1", "p1n9~1250", "p2k3", "p2n8"], route)
    rows.Push(ListV2NewRow(rows, "waitcustom", "45", "Custom wait"))
    rows.Push(ListV2NewRow(rows, "presskey", "F3", ""))
    view.Lists[2].Push(ListV2NewRow(view.Lists[2], "presskey", "Space", "Jump"))
    command := ListV2CommandText(8, view.Lists), parsed := ListV2ParseCommand(command, 8, 2)
    if !IsObject(parsed) || IsObject(ListV2ParseCommand(command, 9, 2))
        throw Error("List command serial validation failed.")
    nextPrep := AFSequenceFromWireRows(parsed[1], prep, plan)
    nextLoop := AFSequenceFromWireRows(parsed[2], loopEvents, plan)
    if AFSequenceListsProblem(nextPrep, nextLoop, plan) != "" || nextPrep[7].Value != "45000"
        || nextPrep[8].Kind != "presskey" || nextPrep[8].Value != "F3"
        || nextLoop[2].Value != "Space" || nextLoop[2].Name != "Jump"
        || nextPrep[6].Value != "1250" || nextPrep[2].Value != "/foo a:b,café" || prep[2].Value != "/afk"
        || AFSequenceTiming(nextPrep[1], "after") != 1250 || AFSequenceTiming(nextPrep[2], "open") != 321
        || AFSequenceTiming(nextPrep[2], "after") != 0 || AFSequenceTiming(prep[2], "after") != 1000
        throw Error("Wire conversion or independent draft failed.")
    resolved := AFSequenceResolveRoute(nextPrep[3], plan, true)
    if !IsObject(resolved) || resolved.Tokens[1] != "p1k2" || resolved.Delays[1] != 0 || resolved.Delays[3] != 1250
        || resolved.Delays.Has(2) || AFSequenceFormat(AFSequenceParse(AFSequenceFormat(nextPrep))) != AFSequenceFormat(nextPrep)
        throw Error("Step override did not survive transport or storage.")
    for invalid in ["p1k2~-1", "p1k2~3600001", "p1k2~01", "p1k2~", "p1k2~0~1"]
        if AFSequenceInstanceValid(AFSequenceInstance(1, "quick", FormatMacroQuickKeyPlan(plan) "#" invalid))
            throw Error("Invalid step delay accepted.")
    subset := ListV2OrderValue(["p1k2~0", "p1n9~1250", "p2k3", "p2n8"], route)
    rows[3].Value := subset
    selected := AFSequenceFromWireRows(rows, prep, plan)
    resolved := AFSequenceResolveRoute(selected[3], plan, true)
    if !IsObject(resolved) || resolved.Tokens.Length != 4 || resolved.Tokens[1] != "p1k2"
        || resolved.Delays[1] != 0 || resolved.Delays[2] != 1250
        || !IsObject(ListV2OrderTokens(rows[3], view))
        || ListV2OrderMatches(["p1k2", "p1k2"], route) || ListV2OrderMatches([], route)
        throw Error("Quick Keys subset did not survive validation and timing transport.")
    wrong := AFSequenceInstance(1, "quick", FormatMacroQuickKeyPlan(plan) "#p2k3")
    noReturn := AFSequenceInstance(1, "quick", FormatMacroQuickKeyPlan(plan) "#p1n9,p2k3")
    if IsObject(AFSequenceResolveRoute(wrong, plan, false)) || IsObject(AFSequenceResolveRoute(noReturn, plan, true))
        || !IsObject(AFSequenceResolveRoute(noReturn, plan, false))
        throw Error("Subset bypassed page or repeated-loop return validation.")
    AFSequencePageCheck(plan)
    changed := ParseMacroQuickKeyPlan("1|-,9,12|8,-,4")
    if AFSequenceListsProblem(nextPrep, nextLoop, changed) = ""
        throw Error("Changed quick-key configuration accepted stale order.")
    emptyPlan := ParseMacroQuickKeyPlan("1|-,-,-")
    emptyView := ListV2ParseView(AFSequenceWireSnapshot(0, emptyPlan, prep, loopEvents, "Tab", "F", "Left Ctrl"), 0, 2, true)
    if !IsObject(emptyView) || emptyView.Groups.Length != 2 || emptyView.Choices.Length != 15
        throw Error("Unassigned Quick Keys catalog was not hidden.")
    for invalid in ["", "-1", "0", "0.099", "3600.001", "1.0001", "01", "1e2", "45 sec"]
    {
        rejected := false
        try AFSequenceMilliseconds(invalid)
        catch
            rejected := true
        if !rejected
            throw Error("Invalid custom wait accepted.")
    }
    if FishingSequenceProblem(AFSequenceParse("a1"), loopEvents, emptyPlan) = ""
        throw Error("Missing saved Quick Key assignment was accepted.")
    AFSequenceMouseCheck(plan)
}

AFSequencePageCheck(plan)
{
    prefix := FormatMacroQuickKeyPlan(plan) "#"
    oneWay := AFSequenceInstance(1, "quick", prefix "p1n9,p2k3")
    complete := AFSequenceInstance(2, "quick")
    waitEvent := AFSequenceInstance(3, "wait", "1000")
    returnEvent := AFSequenceInstance(4, "legacynav", "8")
    leaveEvent := AFSequenceInstance(5, "legacynav", "9")
    fish := AFSequenceInstance(6, "fish")
    for fixture in [
        {Prep: [oneWay], LoopEvents: [fish], Valid: true},
        {Prep: [oneWay, waitEvent, complete], LoopEvents: [fish], Valid: false},
        {Prep: [oneWay], LoopEvents: [fish, complete], Valid: false},
        {Prep: [oneWay, returnEvent, complete], LoopEvents: [fish, complete], Valid: true},
        {Prep: [complete, oneWay], LoopEvents: [fish], Valid: true},
        {Prep: [complete], LoopEvents: [fish, complete, leaveEvent], Valid: false},
        {Prep: [complete], LoopEvents: [fish, complete, leaveEvent, returnEvent], Valid: true},
        {Prep: [leaveEvent, returnEvent, complete], LoopEvents: [fish], Valid: true},
        {Prep: [leaveEvent, complete], LoopEvents: [fish], Valid: false},
        {Prep: [returnEvent, complete], LoopEvents: [fish], Valid: false},
        {Prep: [leaveEvent, returnEvent], LoopEvents: [fish], Valid: true},
        {Prep: [complete], LoopEvents: [fish, oneWay], Valid: false}]
    {
        problem := FishingSequenceProblem(fixture.Prep, fixture.LoopEvents, plan)
        if (problem = "") != fixture.Valid
            || AFSequenceListsProblem(fixture.Prep, fixture.LoopEvents, plan) != problem
            throw Error("Cross-event Quick Keys page validation failed.")
    }
    emptyPlan := ParseMacroQuickKeyPlan("1|-,-,-")
    if FishingSequenceProblem([complete], [fish, complete], emptyPlan) != ""
        throw Error("Empty Quick Keys group must remain a no-op.")
}
AFSequenceMouseCheck(plan)
{
    kinds := ["mouseright", "mouseleft", "wheelup", "wheeldown"]
    captions := ["Click Right Mouse", "Click Left Mouse", "Scroll Mouse Wheel (up)", "Scroll Mouse Wheel (down)"]
    prep := [], loopEvents := AFSequenceParse("fish")
    groups := AFSequenceCatalog(plan, "Tab", "F", "LCtrl")
    for index, kind in kinds
    {
        numeric := index <= 2 ? "hold=100;after=1250" : "after=0"
        item := AFSequenceInstance(index, kind, "", "", numeric)
        if !AFSequenceInstanceValid(item)
            || AFSequenceCaption(item, "Tab", "F", "LCtrl") != captions[index]
            || groups[1].Choices[index + 5].Caption != captions[index]
            || AFSequenceInstanceValid(AFSequenceInstance(index, kind, "unexpected"))
            throw Error("Mouse action validation failed.")
        if AFSequenceTiming(item, "after") != (index <= 2 ? 1250 : 0)
            throw Error("Mouse action delay changed.")
        if index <= 2 && (AFSequenceTiming(item, "hold") != 100
            || AFSequenceTiming(AFSequenceInstance(index, kind), "hold") != 75)
            throw Error("Mouse hold default or override changed.")
        for invalid in ["after=-1", "after=3600001", "after=1;after=2"]
            if AFSequenceInstanceValid(AFSequenceInstance(index, kind, "", "", invalid))
                throw Error("Invalid mouse delay accepted.")
        if index > 2 && AFSequenceInstanceValid(AFSequenceInstance(index, kind, "", "", "hold=75"))
            throw Error("Wheel action accepted a button hold.")
        prep.Push(item), loopEvents.Push(AFSequenceInstance(index + 1, kind))
    }
    view := ListV2ParseView(AFSequenceWireSnapshot(17, plan, prep, loopEvents, "Tab", "F", "LCtrl"), 17, 2, true)
    if !IsObject(view) || view.Types.Count != 15 || view.Choices.Length != 16
        throw Error("Mouse action types missing from native view.")
    parsed := ListV2ParseCommand(ListV2CommandText(18, view.Lists), 18, 2)
    if !IsObject(parsed)
        throw Error("Mouse action command lost.")
    newPrep := AFSequenceFromWireRows(parsed[1], prep, plan), newLoop := AFSequenceFromWireRows(parsed[2], loopEvents, plan)
    if AFSequenceFormat(newPrep) != AFSequenceFormat(prep) || AFSequenceFormat(newLoop) != AFSequenceFormat(loopEvents)
        || AFSequenceFormat(AFSequenceParse(AFSequenceFormat(newPrep))) != AFSequenceFormat(prep)
        || AFSequenceListsProblem(newPrep, newLoop, plan) != ""
        throw Error("Mouse actions did not survive native Apply or saved sequence round trip.")
}
AFSequenceCheckModel()
{
    source := "camera,afk,quick,pole,a1,k2,n9,w100,w250,w30000,fish"
    items := AFSequenceParse(source)
    if !IsObject(items) || items.Length != 11 || items[2].Kind != "chat" || items[2].Value != "/afk"
        || items[8].Value != "100" || items[9].Value != "250" || items[10].Value != "30000"
        throw Error("Legacy sequence migration lost an action or timing.")
    items[2].Name := "Command: /afk, café 雪"
    items[2].Value := "/test arg:1,2"
    clone := AFSequenceDuplicate(items, 2)
    if !IsObject(clone) || clone.Id = items[2].Id || clone.Name != items[2].Name
        throw Error("Duplicate instance identity failed.")
    clone.Name := "Other"
    items.Push(clone)
    encoded := AFSequenceFormat(items), parsed := AFSequenceParse(encoded)
    if !IsObject(parsed) || AFSequenceFormat(parsed) != encoded || parsed[2].Name = parsed[12].Name
        throw Error("Independent Unicode instance round trip failed.")
    for invalid in ["", "v2|1:fish::,1:fish::", "v2|1:chat:2F:", "v2|1:chat:2F780A:", "v2|1:chat:GG:", "v2|1:fish:00:", "v2|1:fish::FF", "v2|01:fish::"]
        if IsObject(AFSequenceParse(invalid))
            throw Error("Malformed sequence accepted.")
    for invalid in ["", "/", "//", "/ foo", "hello", "/x" Chr(10) "hello", "/x" Chr(0x2028) "hello"]
        if AFSequenceCommandValid(invalid)
            throw Error("Unsafe command accepted.")
    if !AFSequenceCommandValid("/x hello") || !AFSequenceInstanceValid(AFSequenceInstance(1, "waitcustom", "45000"))
        throw Error("Custom command or wait rejected.")
    for key in ["X", "F3", "Space", "Left Ctrl", "RCtrl", "Page Up", "Numpad1", "/"]
        if AFSequenceCustomKey(key) = ""
            throw Error("Supported single key rejected.")
    for invalid in ["", "{F3}", "F3 down", "Ctrl+X", "^x", "LButton", "WheelUp", "Joy1", "F99", "x y", "sc001"]
        if AFSequenceCustomKey(invalid) != ""
            throw Error("Invalid single key accepted.")
    keyEvents := [AFSequenceInstance(1, "presskey", "F3"), AFSequenceInstance(2, "presskey", "Space", "Jump")]
    parsedKeys := AFSequenceParse(AFSequenceFormat(keyEvents))
    if !IsObject(parsedKeys) || parsedKeys[2].Name != "Jump" || AFSequenceCaption(parsedKeys[1], "Tab", "F", "LCtrl") != "Press F3 key"
        throw Error("Custom key sequence round trip failed.")
    plan := ParseMacroQuickKeyPlan("1|-,9,12|8,-,3")
    groups := AFSequenceCatalog(plan, "Tab", "F", "Left Ctrl")
    if groups.Length != 3 || groups[1].Caption != "General Actions" || groups[2].Caption != "Quick Keys"
        || groups[3].Caption != "Delay" || groups[1].Choices.Length != 9 || groups[1].Choices[5].Caption != "Press x key" || groups[2].Choices.Length != 1
        || groups[3].Choices.Length != 6 || groups[3].Choices[3].Caption != "Wait 20 seconds"
        || groups[3].Choices[4].Caption != "Wait 25 seconds" || groups[3].Choices[6].Caption != "Wait x (Custom)"
        throw Error("Approved choice catalog changed.")
    emptyGroups := AFSequenceCatalog(ParseMacroQuickKeyPlan("1|-,-,-"), "C", "R", "Left Ctrl")
    if emptyGroups.Length != 2 || emptyGroups[2].Caption != "Delay"
        || emptyGroups[1].Choices[1].Caption != "Switch camera (C)"
        throw Error("Empty Quick Keys or binding caption policy failed.")
    renamed := AFSequenceInstance(1, "waitcustom", "45000", "Pause for setup")
    if AFSequenceCaption(renamed, "Tab", "F", "Left Ctrl") != "Pause for setup"
        || AFSequenceCaption(renamed, "Tab", "F", "Left Ctrl", false) != "Wait 45 seconds (Custom)"
        || AFSequenceWaitLabel(250) != "Wait 0.25 seconds"
        throw Error("Instance name or exact delay label changed.")
    if AFSequenceListsProblem(AFSequenceParse("camera,afk,quick,pole"), AFSequenceParse("fish"), plan) != ""
        || AFSequenceListsProblem(AFSequenceParse("camera"), AFSequenceParse("pole"), plan) != ""
        || AFSequenceListsProblem([], [], plan) = ""
        throw Error("Sequence pair validation failed.")
    for invalid in ["hold=0", "hold=1001", "after=-1", "after=3600001", "other=1", "after=01", "after=1;after=2"]
        if AFSequenceInstanceValid(AFSequenceInstance(1, "camera", "", "", invalid))
            throw Error("Invalid event timing accepted.")
    if AFSequenceFormat(AFSequenceParse("v2|1:fish::")) != "v2|1:fish::"
        || AFSequenceTiming(AFSequenceInstance(1, "chat", "/x", "", "typing=0"), "typing") != 0
        || AFSequenceTiming(AFSequenceInstance(1, "quick", "", "", "first=4321;gap=10"), "first") != 4321
        || AFSequenceTiming(AFSequenceInstance(1, "presskey", "x", "", "after=250"), "after") != 250
        throw Error("Legacy representation or explicit event timing failed.")
    timed := AFSequenceInstance(1, "camera", "", "", "after=0;hold=1000")
    timedCopy := AFSequenceParse(AFSequenceFormat([timed]))
    if !IsObject(timedCopy) || AFSequenceTiming(timedCopy[1], "after") != 0
        || AFSequenceTiming(timedCopy[1], "hold") != 1000 || AFSequenceDuplicate(timedCopy, 1).Numeric != timed.Numeric
        || AFSequenceTiming(AFSequenceInstance(1, "fish"), "hold") != 50
        || AFSequenceTiming(AFSequenceInstance(1, "camera"), "after") != 500
        || AFSequenceTiming(AFSequenceInstance(1, "pole"), "after") != 1000
        || AFSequenceTiming(AFSequenceInstance(1, "quick"), "first") != 3000
        || AFSequenceTiming(AFSequenceInstance(1, "quick"), "gap") != 500
        throw Error("Event timing defaults or roundtrip failed.")
    item := AFSequenceInstance(1, "quick", FormatMacroQuickKeyPlan(plan) "#p1k2,p1k1,p1n9,p2k3,p2n8")
    route := AFSequenceResolveRoute(item, plan, true)
    if !IsObject(route) || route.End != plan.Start
        throw Error("Valid custom route rejected.")
    otherPlan := ParseMacroQuickKeyPlan("1|-,9,12|8,-,4")
    if IsObject(AFSequenceResolveRoute(item, otherPlan, true))
        throw Error("Changed assignment silently retargeted custom route.")
    item.Value := FormatMacroQuickKeyPlan(plan) "#p2k3,p1k1,p1n9,p1k2,p2n8"
    if IsObject(AFSequenceResolveRoute(item, plan, true))
        throw Error("Wrong-page custom route accepted.")
}

; Pure parser fixtures, no files from the actual user and no game input.
AFBindingCheck()
{
    fixture := "<Controller><Control name='custom'><Channel number='30' direction='DIRECT' percentage='1'/><KeyBinder key='58' direction='INCREASE'/></Control>"
        . "<Control name='28'><KeyBinder direction='INCREASE' key='10'/><Channel direction='DIRECT' number='28' percentage='1'/></Control>"
        . "<Control name='31'><KeyBinder key='79' direction='INCREASE'/><Channel number='31' direction='DIRECT' percentage='1'/></Control></Controller>"
    result := AFParseGameInput(fixture)
    if result["camera"] != "sc03B" || result["pole"] != "sc022" || result["1"] != "sc14D" || result["2"] != ""
        throw Error("Game binding channel mapping failed.")
    duplicate := StrReplace(fixture, "</Controller>", "<Control><KeyBinder key='58' direction='INCREASE'/><Channel number='5' direction='DIRECT' percentage='1'/></Control></Controller>")
    if AFParseGameInput(duplicate)["camera"] != "" || AFParseGameInput("<!DOCTYPE Controller [<!ENTITY x SYSTEM 'file:///invalid'>]><Controller/>")["camera"] != ""
        || AFParseGameInput("<Controller>")["pole"] != ""
        throw Error("Unsafe game binding snapshot accepted.")
    chat := AFParseChatBinding("[General]`npassword = fixture`n[Chat]`n# comment`nkeySay = Right Ctrl`n")
    if !chat.Valid || !chat.Found || chat.Key != "sc11D"
        || AFParseChatBinding("[Chat]`nkeySay=Y`nkeySay=U`n").Valid
        || AFParseChatBinding("[Chat]`nkeySay=Unknown`n").Key != ""
        throw Error("Chat binding resolution failed.")
    defaults := AFBindingDefaults()
    if AFBindingDisplay(defaults["camera"]) != "Tab" || AFBindingDisplay(defaults["pole"]) != "F"
        || AFBindingDisplay(defaults["chat"]) != "Y" || AFBindingDisplay(defaults["0"]) != "0"
        throw Error("Default game binding mapping failed.")
    AFBindingConflictCheck()
}

AFBindingConflictCheck()
{
    defaults := AFBindingDefaults()
    if AFSafeBindingRole(defaults, "chat", "LCtrl", "Enter") != "sc015"
        || AFSafeBindingRole(defaults, "fish", "LCtrl", "Enter") != "LCtrl"
        throw Error("Default chat/fishing bindings rejected.")
    for field in ["chat", "chatmode"]
    {
        changed := defaults.Clone(), changed[field] := "sc01C"
        if AFSafeBindingRole(changed, "chat", "LCtrl", "Enter") != ""
            throw Error("Conflicting chat submit accepted.")
        changed[field] := ""
        if AFSafeBindingRole(changed, "fish", "LCtrl", "Enter") != ""
            throw Error("Unresolved chat binding allowed input.")
    }
    changed := defaults.Clone(), changed["chatmode"] := changed["camera"]
    if AFSafeBindingRole(changed, "camera", "LCtrl", "Enter") != ""
        throw Error("Chat mode collision accepted.")
    changed := defaults.Clone(), changed["1"] := "sc01C"
    if AFSafeBindingRole(changed, "chat", "LCtrl", "Enter") != ""
        throw Error("Chat submit collides with Quick Keys.")
    if !AFBindingSameKey("Enter", "sc01C") || !AFBindingSameKey("Ctrl", "sc11D")
        || AFBindingSameKey("LCtrl", "sc11D")
        throw Error("Physical key alias comparison failed.")
    partial := AFParseChatBinding("[Chat]`nkeyChatMode=F3`n")
    if !partial.Valid || partial.Found || !partial.ModeFound || partial.ModeKey != "sc03D"
        || AFParseChatBinding("[Chat]`nkeyChatMode=F2`nkeyChatMode=F3`n").Valid
        throw Error("Chat mode override parsing failed.")
}

; Preserve exact original settings before the first v2 save. Do not proceed
; if a backup cannot be read back byte-for-byte or the source changed.
CTCheckLibrary()
{
    plan := ParseMacroQuickKeyPlan("1|-,9,12|8,-,3")
    timings := Map("FishingSeconds", 6, "FirstPotionMs", 3000, "PotionGapMs", 500, "MaintenanceMinutes", 30)
    one := CTRecord(1, "Fishing", "c", plan, AFSequenceParse("camera,quick"), AFSequenceParse("fish"), timings)
    two := CTRecord(2, "Spell Trainer café", "c", plan, [], [AFSequenceInstance(1, "presskey", "F3")], timings)
    text := CTLibraryFormat([one, two], "F8", "F9"), copy := CTLibraryParse(text)
    if copy.Profiles.Length != 2 || copy.Profiles[2].Name != two.Name || copy.Profiles[2].LoopText != two.LoopText
        || CTLibraryFormat(copy.Profiles, copy.Toggle, copy.Restart) != text
        throw Error("Trainer library round-trip failed.")
    if !CTRecordValid(two, "F8", "F9") || CTLibraryParse(CTLibraryFormat([], "F8", "F9")).Profiles.Length
        throw Error("Non-fishing or empty library rejected.")
    for bad in [text "`n", StrReplace(text, "ct-v1", "ct-v2"), text "`n" StrSplit(text, "`n")[2]]
    {
        rejected := false
        try CTLibraryParse(bad)
        catch
            rejected := true
        if !rejected
            throw Error("Malformed or duplicate trainer record accepted.")
    }
    two.Name := "fishing"
    rejected := false
    try CTLibraryFormat([one, two], "F8", "F9")
    catch
        rejected := true
    if !rejected
        throw Error("Duplicate trainer name accepted.")
    two.Name := "Spell Trainer", two.LoopText := "v2|"
    if CTRecordValid(two, "F8", "F9")
        throw Error("Empty repeating Action List accepted.")
}


CheckNativeTrainerModel()
{
    AFSequenceCheckModel()
    AFSequenceCheckIntegration()
    AFBindingCheck()
    CTCheckLibrary()
    timings := CTTimingDefaults()
    timings["FirstPotionMs"] := 4321
    event := AFSequenceInstance(1, "quick")
    if AFSequenceTiming(event, "first", timings) != 4321 || AFSequenceTiming(event, "first") != 3000
        throw Error("Trainer profile timing leaked across calls.")
    plan := ParseMacroQuickKeyPlan("1|-,-,1")
    view := ListV2ParseView(AFSequenceWireSnapshot(0, plan, [], [event], "Tab", "F", "LCtrl", timings), 0, 2, true)
    if !IsObject(view)
        throw Error("Native Trainer editor setup failed.")
}
