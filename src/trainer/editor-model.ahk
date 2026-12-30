; Adapter from native Trainer actions to the existing launcher list model.
; This is in-process data; no extension request or file transport is used.

AFSequenceToWireRows(items)
{
    rows := []
    for item in items
    {
        value := (item.Kind = "wait" || item.Kind = "waitcustom") ? AFSequenceSeconds(item.Value + 0) : item.Value
        rows.Push({Id: item.Id, Kind: item.Kind, Value: value, Name: item.Name, Numeric: ListV2NumericRow(item)})
    }
    return rows
}

AFSequenceOldValue(items, kind, value)
{
    for item in items
        if item.Kind == kind && item.Value == value
            return true
    return false
}

AFSequencePreviousId(items, id, kind)
{
    for item in items
        if item.Id = id && item.Kind == kind
            return true
    return false
}

AFSequenceFromWireRows(rows, previous, plan)
{
    result := []
    for row in rows
    {
        value := row.Value
        if row.Kind = "wait" || row.Kind = "waitcustom"
            value := AFSequenceMilliseconds(value)
        ; Retired presets and raw legacy keys can be preserved or duplicated,
        ; but cannot be introduced by fabricating a new hidden action.
        if RegExMatch(row.Kind, "^legacy") && !AFSequenceOldValue(previous, row.Kind, value)
            throw Error("Saved legacy key is not present in this list.")
        if row.Kind = "quick" && !AFSequenceHasQuickAssignments(plan)
            && !AFSequenceOldValue(previous, row.Kind, value)
            && !(value = "" && AFSequencePreviousId(previous, row.Id, "quick"))
            throw Error("Configure Quick Keys before adding this event.")
        if row.Kind = "presskey" && AFSequenceCustomKey(value) = ""
            throw Error("Enter one valid keyboard key.")
        item := AFSequenceInstance(row.Id, row.Kind, value, row.Name, ListV2NumericRow(row))
        if !AFSequenceInstanceValid(item)
            throw Error("Review the event name or properties.")
        result.Push(item)
    }
    AFSequenceFormat(result)
    return result
}

AFSequenceTypeLine(kind, editor, addable, label, prefix, suffix, maxLength, timings := 0)
{
    numeric := AFSequenceNumericSpec(kind, timings)
    return numeric = "" ? ListV2Line("T", kind, editor, addable ? 1 : 0, ListV2Hex(label), ListV2Hex(prefix), ListV2Hex(suffix), maxLength)
        : ListV2Line("T", kind, editor, addable ? 1 : 0, ListV2Hex(label), ListV2Hex(prefix), ListV2Hex(suffix), maxLength, ListV2Hex(numeric))
}

AFSequenceWireSnapshot(ack, plan, prep, loopEvents, cameraLabel, rodLabel, fishLabel, timings := 0, routeLabels := 0)
{
    groups := AFSequenceCatalog(plan, cameraLabel, rodLabel, fishLabel)
    hasQuick := AFSequenceHasQuickAssignments(plan), route := AFSequenceDefaultRoute(plan)
    ; A long legacy default route still executes unchanged. The bounded order
    ; editor cannot represent it as a custom route; the default is retained.
    editableRoute := IsObject(route) && route.Tokens.Length <= 100
    choiceCount := 0, groupText := "", choiceText := ""
    for groupIndex, group in groups
    {
        groupId := "g" groupIndex
        groupText .= ListV2Line("G", groupId, ListV2Hex(group.Caption))
        for choice in group.Choices
        {
            value := choice.Kind = "wait" ? AFSequenceSeconds(choice.Value + 0) : choice.Value
            choiceText .= ListV2Line("C", groupId, choice.Kind, ListV2Hex(choice.Caption), ListV2Hex(value))
            choiceCount += 1
        }
    }
    text := ListV2Line("LIST2", ack, 2, groups.Length, 15, choiceCount, editableRoute ? 1 : 0) groupText
    text .= AFSequenceTypeLine("camera", "none", true, "", "Switch camera (" cameraLabel ")", "", 0, timings)
    text .= AFSequenceTypeLine("chat", "text", true, "Slash command", "Send ", " through chat (Custom)", 80, timings)
    text .= AFSequenceTypeLine("pole", "none", true, "", "Toggle Fishing Rod (" rodLabel ")", "", 0, timings)
    text .= AFSequenceTypeLine("fish", "none", true, "", "Press Fishing key (" fishLabel ")", "", 0, timings)
    text .= AFSequenceTypeLine("presskey", "text", true, "Key (e.g. X, F3, Space, Left Ctrl)", "Press ", " key", 32, timings)
    for kind in ["mouseright", "mouseleft", "wheelup", "wheeldown"]
        text .= AFSequenceTypeLine(kind, "none", true, "", AFSequenceMouseCaption(kind), "", 0, timings)
    text .= AFSequenceTypeLine("quick", "order", hasQuick, "Quick Keys order", "Run Quick Keys", "", 3000, timings)
    text .= AFSequenceTypeLine("wait", "text", true, "Seconds", "Wait ", " seconds", 12, timings)
    text .= AFSequenceTypeLine("waitcustom", "text", true, "Seconds", "Wait ", " seconds (Custom)", 12, timings)
    text .= AFSequenceTypeLine("legacyfirst", "none", false, "", "First quick key ", " (Saved)", 1, timings)
    text .= AFSequenceTypeLine("legacykey", "none", false, "", "Press quick key ", " (Saved)", 1, timings)
    text .= AFSequenceTypeLine("legacynav", "none", false, "", "Switch page with key ", " (Saved)", 1, timings)
    text .= choiceText
    if editableRoute
    {
        text .= ListV2Line("O", "quick", ListV2Hex(FormatMacroQuickKeyPlan(plan)), route.Tokens.Length)
        for token in route.Tokens
        {
            if !RegExMatch(token, "^p([1-9][0-9]{0,2})([kn])([0-9])$", &m)
                throw Error("Invalid route step.")
            caption := MacroQuickKeyPageLabel(plan, m[1] + 0) (m[2] = "n" ? " - Switch page with key " : " - Press key ") CTRouteLabel(m[3], routeLabels)
            text .= ListV2Line("S", token, ListV2Hex(caption), "gap", m[2] = "n" ? "" : "first")
        }
    }
    text .= ListV2Line("L", ListV2RowText(AFSequenceToWireRows(prep)))
    text .= ListV2Line("L", ListV2RowText(AFSequenceToWireRows(loopEvents)))
    if !IsObject(ListV2ParseView(text, ack, 2, true))
        throw Error("List snapshot exceeds the protocol limits.")
    return text
}

CTRouteLabel(digit, labels := 0)
{
    label := IsObject(labels) && labels.Has(digit) ? labels[digit] : digit
    return label == digit ? digit : label " (slot " digit ")"
}
