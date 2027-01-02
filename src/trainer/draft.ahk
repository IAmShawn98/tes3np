; Isolated native editor draft. No input, disk write or worker state changes.
CTDraftOpen(snapshot, id := 0)
{
    if id
    {
        index := CTStorageFind(snapshot, id)
        if !index
            throw Error("Trainer no longer exists.")
        record := snapshot.Profiles[index]
        plan := ParseMacroQuickKeyPlan(record.Plan)
        return {Snapshot: snapshot, Id: id, Creating: false, Name: record.Name,
            Key: record.Key, Plan: plan, Page: plan.Start, Direction: 0,
            Prep: AFSequenceParse(record.Prep), LoopEvents: AFSequenceParse(record.LoopText),
            Timings: CTProfileTimings(record), Decor: CTSlotDecorParse(record.HasOwnProp("Decor") ? record.Decor : "", plan)}
    }
    if snapshot.Profiles.Length >= 20
        throw Error("Trainer limit reached.")
    return {Snapshot: snapshot, Id: CTStorageNextId(snapshot), Creating: true, Name: "My Awesome Macro",
        Key: "LCtrl", Plan: ParseMacroQuickKeyPlan("1|-,-,-"), Page: 1, Direction: 0,
        Prep: [], LoopEvents: [], Timings: CTTimingDefaults(), Decor: Map()}
}

CTDraftCanBrowse(plan, index)
{
    if index < plan.Start
        return false
    if index <= plan.Pages.Length
        return true
    return StrLen(FormatMacroQuickKeyPlan(plan)) + 6 * (index - plan.Pages.Length) <= 2000
}

CTDraftMaterialize(plan, index)
{
    if !CTDraftCanBrowse(plan, index)
        return 0
    while index > plan.Pages.Length
        plan.Pages.Push(MacroQuickKeyEmptyPage())
    return index
}

CTDraftGridState(draft)
{
    plan := draft.Plan, cursor := draft.Page, direction := draft.Direction
    page := cursor >= 1 && cursor <= plan.Pages.Length ? plan.Pages[cursor] : MacroQuickKeyEmptyPage()
    number := cursor - plan.Start + 1
    heading := "Quick Keys - Page " number
    help := "Select the in-game Quick Keys you want the trainer to activate, in the order you want them used. Use arrows to browse pages, or right-click a key for more options."
    if plan.Start > 1
        help .= " Existing legacy pages before Page 1 are preserved."
    if direction
    {
        heading := direction < 0 ? "Previous Page Key" : "Next Page Key"
        help := "Select the key that switches from Page " number " to Page " (number + direction) "."
    }
    slots := []
    for digit in StrSplit("1234567890")
    {
        order := page.Keys = "-" ? 0 : InStr(page.Keys, digit, true)
        link := digit == page.Prev ? -1 : digit == page.Next ? 1 : 0
        marker := link ? (link < 0 ? "<" : ">") : (!direction && order ? "#" order : "")
        decoration := draft.Decor.Has(cursor ":" digit) ? draft.Decor[cursor ":" digit] : {Icon: "", Label: ""}
        slots.Push({Digit: digit, Marker: marker, Selected: direction ? link = direction : !!(order || link),
            Enabled: direction ? link != -direction : true, Link: link,
            Icon: decoration.Icon, Label: decoration.Label})
    }
    remove := direction && (direction < 0 ? page.Prev : page.Next) != "-"
    return {Heading: heading, Help: help, Slots: slots,
        Previous: !direction && CTDraftCanBrowse(plan, cursor - 1),
        Next: !direction && CTDraftCanBrowse(plan, cursor + 1),
        AssignPrevious: !!direction || CTDraftCanBrowse(plan, cursor - 1),
        AssignNext: direction ? !!remove : CTDraftCanBrowse(plan, cursor + 1),
        ShowNext: !direction || !!remove,
        PreviousCaption: direction ? "Cancel assignment" : "(<) Assign Previous",
        NextCaption: direction ? (direction < 0 ? "Remove previous key" : "Remove next key") : "Assign Next (>)"}
}

CTDraftGridAction(draft, action)
{
    state := CTDraftGridState(draft)
    if action = "left" || action = "right"
    {
        if !(action = "left" ? state.Previous : state.Next)
            throw Error("Page browsing is unavailable.")
        draft.Page += action = "left" ? -1 : 1
        return
    }
    if action = "previous"
    {
        if !state.AssignPrevious
            throw Error("Page assignment is unavailable.")
        draft.Direction := draft.Direction ? 0 : -1
        return
    }
    if action = "next"
    {
        if !state.AssignNext
            throw Error("Page assignment is unavailable.")
        if !draft.Direction
            draft.Direction := 1
        else
        {
            ; Removal can refer only to a real existing page/link.
            page := draft.Plan.Pages[draft.Page]
            if draft.Direction < 0
                page.Prev := "-"
            else
                page.Next := "-"
            draft.Direction := 0
        }
        return
    }
    if !RegExMatch(action, "^slot([1-9]|10)$", &m) || !state.Slots[Integer(m[1])].Enabled
        throw Error("Quick Key selection is unavailable.")
    digit := state.Slots[Integer(m[1])].Digit
    candidate := ParseMacroQuickKeyPlan(FormatMacroQuickKeyPlan(draft.Plan))
    index := CTDraftMaterialize(candidate, draft.Page)
    if !index
        throw Error("Quick Keys configuration is too large.")
    if !draft.Direction && state.Slots[Integer(m[1])].Link
        return ; ordinary click cannot toggle a navigation key
    target := EditMacroQuickKeyPlan(candidate, index, digit, draft.Direction)
    if !target || !IsObject(ParseMacroQuickKeyPlan(FormatMacroQuickKeyPlan(candidate)))
        throw Error("Quick Keys configuration is too large or invalid.")
    draft.Plan := candidate, draft.Page := index, draft.Direction := 0
}

; Right-click uses the very same draft assignment path, without entering a
; separate selection mode. Roll back transient direction on failure.
CTDraftAssignSlot(draft, slot, direction)
{
    state := CTDraftGridState(draft)
    if draft.Direction || slot < 1 || slot > 10 || (direction != -1 && direction != 1)
        || !(direction < 0 ? state.AssignPrevious : state.AssignNext)
        || state.Slots[slot].Link = -direction
        throw Error("Page assignment is unavailable.")
    draft.Direction := direction
    try CTDraftGridAction(draft, "slot" slot)
    finally draft.Direction := 0
}

CTDraftRemoveSlotLink(draft, slot)
{
    state := CTDraftGridState(draft)
    if draft.Direction || slot < 1 || slot > 10 || !state.Slots[slot].Link
        throw Error("Page assignment is unavailable.")
    if state.Slots[slot].Link < 0 && draft.Page <= draft.Plan.Start
        throw Error("Legacy previous page assignments are preserved.")
    page := draft.Plan.Pages[draft.Page]
    if state.Slots[slot].Link < 0
        page.Prev := "-"
    else
        page.Next := "-"
}

CTDraftSetSlotDecor(draft, slot, field, value)
{
    if slot < 1 || slot > 10 || (field != "Icon" && field != "Label")
        throw Error("Quick Key appearance is unavailable.")
    info := CTDraftGridState(draft).Slots[slot]
    CTDraftSetSlotAppearance(draft, slot, field = "Icon" ? value : info.Icon,
        field = "Label" ? value : info.Label)
}

; The chooser adopts both fields together, after the existing bounded wire
; validation. A rejected label cannot leave an icon partially applied.
CTDraftSetSlotAppearance(draft, slot, icon, label)
{
    if draft.Direction || slot < 1 || slot > 10
        throw Error("Quick Key appearance is unavailable.")
    digit := CTDraftGridState(draft).Slots[slot].Digit, key := draft.Page ":" digit
    candidate := ParseMacroQuickKeyPlan(FormatMacroQuickKeyPlan(draft.Plan))
    decor := draft.Decor.Clone()
    item := {Icon: icon, Label: label}
    if item.Icon = "" && item.Label = ""
    {
        if decor.Has(key)
            decor.Delete(key)
    }
    else
        decor[key] := item
    CTSlotDecorFormat(decor, candidate)
    draft.Decor := decor
}

CTDraftTiming(value, low, high)
{
    if !RegExMatch(String(value), "^\d{1,6}$") || Number(value) < low || Number(value) > high
        throw Error("Enter a timing value between " low " and " high ".")
    return Integer(value)
}

CTDraftSetFields(draft, name, key, interval, first, gap, reboot, requireName := false)
{
    name := Trim(name), key := Trim(key)
    if (requireName || name != "") && !CTNameValid(name)
        throw Error("Enter a valid Trainer name (up to 48 characters).")
    if !ValidAutoFishKey(key) || !ValidFishingBindings(draft.Snapshot.Toggle, draft.Snapshot.Restart, key)
        throw Error("Review the fishing key or conflicting global hotkeys.")
    timings := draft.Timings.Clone()
    timings["FishingSeconds"] := CTDraftTiming(interval, 1, 120)
    timings["FirstPotionMs"] := CTDraftTiming(first, 0, 30000)
    timings["PotionGapMs"] := CTDraftTiming(gap, 0, 10000)
    timings["MaintenanceMinutes"] := CTDraftTiming(reboot, 0, 1440)
    draft.Name := name, draft.Key := key, draft.Timings := timings
}

CTDraftApplyLists(draft, rows, interval)
{
    if draft.Direction || !(rows is Array) || rows.Length != 2
        throw Error("Finish or cancel the page-key assignment before applying actions.")
    seconds := CTDraftTiming(interval, 1, 120)
    ; Both lists and timing are adopted together, after validation.
    prep := AFSequenceFromWireRows(rows[1], draft.Prep, draft.Plan)
    loopEvents := AFSequenceFromWireRows(rows[2], draft.LoopEvents, draft.Plan)
    problem := AFSequenceListsProblem(prep, loopEvents, draft.Plan)
    if problem != ""
        throw Error(problem)
    draft.Prep := prep, draft.LoopEvents := loopEvents
    draft.Timings["FishingSeconds"] := seconds
}

CTDraftRecord(draft)
{
    if draft.Direction
        throw Error("Finish or cancel the page-key assignment before saving.")
    if !CTNameValid(draft.Name)
        throw Error("Enter a Trainer name.")
    problem := AFSequenceListsProblem(draft.Prep, draft.LoopEvents, draft.Plan, IsObject(MacroQuickKeyRoute(draft.Plan)))
    if problem != ""
        throw Error(problem)
    record := CTRecord(draft.Id, draft.Name, draft.Key, draft.Plan, draft.Prep, draft.LoopEvents, draft.Timings, CTSlotDecorFormat(draft.Decor, draft.Plan))
    if !CTRecordValid(record, draft.Snapshot.Toggle, draft.Snapshot.Restart)
        throw Error("Review the Trainer's name, keys and timings.")
    return record
}
