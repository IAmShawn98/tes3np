; Launcher-owned bounded ordered-list view codecs. Used by native Trainer
; and retained legacy read-only presentation fixtures. No file or GUI I/O.

ListV2Hex(value)
{
    bytes := StrPut(value, "UTF-8"), data := Buffer(bytes, 0)
    StrPut(value, data, "UTF-8")
    result := ""
    Loop bytes - 1
        result .= Format("{:02X}", NumGet(data, A_Index - 1, "UChar"))
    return result
}

ListV2Unhex(value, limit)
{
    if StrLen(value) > limit * 8 || Mod(StrLen(value), 2) || !RegExMatch(value, "^[0-9A-F]*$")
        throw Error("Invalid list text encoding.")
    count := StrLen(value) // 2
    if !count
        return ""
    data := Buffer(count + 1, 0)
    Loop count
    {
        byte := Integer("0x" SubStr(value, A_Index * 2 - 1, 2))
        if !byte
            throw Error("Invalid null in list text.")
        NumPut("UChar", byte, data, A_Index - 1)
    }
    decoded := StrGet(data, count, "UTF-8")
    if !ListV2Text(decoded, limit) || ListV2Hex(decoded) != value
        throw Error("Invalid list text.")
    return decoded
}

; Optional extension-declared bounded numeric properties. Old rows and types
; retain their exact wire representation when no overrides are present.
; Generic row values are UI properties, not domain-specific storage values.
ListV2RowText(rows)
{
    if !(rows is Array) || rows.Length > 100
        throw Error("Too many list rows.")
    seen := Map(), result := "v2|"
    for index, row in rows
    {
        if !IsObject(row) || Type(row.Id) != "Integer" || row.Id < 1 || row.Id > 999999999
            || seen.Has(row.Id) || !ListV2Id(row.Kind) || !ListV2Text(row.Name, 64) || !ListV2Text(row.Value, 3000)
            throw Error("Invalid list row.")
        seen[row.Id] := true
        numeric := ListV2NumericRow(row)
        ListV2NumericValues(numeric)
        result .= (index = 1 ? "" : ",") row.Id ":" row.Kind ":" ListV2Hex(row.Value) ":" ListV2Hex(row.Name)
        if numeric != ""
            result .= ":" ListV2Hex(numeric)
    }
    if StrLen(result) > 30000
        throw Error("List row data exceeds limit.")
    return result
}

ListV2ParseRows(value)
{
    if StrLen(value) > 30000 || SubStr(value, 1, 3) != "v2|"
        throw Error("Invalid row format.")
    rows := [], body := SubStr(value, 4)
    if body != ""
        for record in StrSplit(body, ",")
        {
            bits := StrSplit(record, ":")
            if (bits.Length != 4 && bits.Length != 5) || rows.Length >= 100 || !ListV2Id(bits[2])
                throw Error("Invalid row record.")
            row := {Id: ListV2Number(bits[1], 1, 999999999), Kind: bits[2],
                Value: ListV2Unhex(bits[3], 3000), Name: ListV2Unhex(bits[4], 64)}
            if bits.Length = 5
                row.Numeric := ListV2Unhex(bits[5], 128)
            rows.Push(row)
        }
    if !(ListV2RowText(rows) == value)
        throw Error("Noncanonical list rows.")
    return rows
}

; Wire values are length-bounded and record-separated; no IniRead truncation
; or quote/whitespace interpretation for user-entered names or properties.
ListV2Line(fields*)
{
    result := ""
    for index, field in fields
        result .= (index = 1 ? "" : Chr(9)) field
    return result Chr(10)
}

ListV2Lines(text, limit)
{
    if StrLen(text) > limit || !RegExMatch(text, "^[\x09\x0A\x20-\x7E]*$") || StrLen(text) = 0 || SubStr(text, StrLen(text), 1) != Chr(10)
        throw Error("Invalid list wire text.")
    lines := StrSplit(SubStr(text, 1, StrLen(text) - 1), Chr(10))
    return lines
}

; V2 snapshot records: header, ordered groups, types, choices, ordered-route
; context/default steps, then lists. Exact record order is significant.
ListV2ParseView(text, expectedAck, expectedLists, allowSubset := false)
{
    try
    {
        lines := ListV2Lines(text, 262144), head := StrSplit(lines[1], Chr(9))
        if head.Length != 7 || head[1] != "LIST2" || ListV2Number(head[2], 0, 999999999) != expectedAck
            return 0
        listCount := ListV2Number(head[3], 1, 4), groupCount := ListV2Number(head[4], 1, 16)
        typeCount := ListV2Number(head[5], 1, 64), choiceCount := ListV2Number(head[6], 1, 64)
        routeCount := ListV2Number(head[7], 0, 64)
        if listCount != expectedLists
            return 0
        offset := 2, groups := [], groupIds := Map(), types := Map(), choices := [], routes := Map(), lists := []
        Loop groupCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 3 || bits[1] != "G" || !ListV2Id(bits[2]) || groupIds.Has(bits[2])
                return 0
            caption := ListV2Unhex(bits[3], 64)
            if caption = ""
                return 0
            groups.Push({Id: bits[2], Caption: caption, Choices: []}), groupIds[bits[2]] := groups[groups.Length]
        }
        Loop typeCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if (bits.Length != 8 && bits.Length != 9) || bits[1] != "T" || !ListV2Id(bits[2]) || types.Has(bits[2])
                || !RegExMatch(bits[3], "^(none|text|order)$") || !RegExMatch(bits[4], "^[01]$")
                return 0
            ; Hidden/saved-only types remain displayable but cannot be added.
            types[bits[2]] := {Id: bits[2], Editor: bits[3], Addable: bits[4] = "1",
                Label: ListV2Unhex(bits[5], 64), Prefix: ListV2Unhex(bits[6], 120), Suffix: ListV2Unhex(bits[7], 120),
                MaxLength: ListV2Number(bits[8], 0, 3000),
                NumericFields: ListV2NumericFields(bits.Length = 9 ? ListV2Unhex(bits[9], 512) : "")}
        }
        Loop choiceCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 5 || bits[1] != "C" || !groupIds.Has(bits[2]) || !types.Has(bits[3]) || !types[bits[3]].Addable
                return 0
            caption := ListV2Unhex(bits[4], 120), value := ListV2Unhex(bits[5], types[bits[3]].MaxLength)
            if caption = ""
                return 0
            choice := {Group: bits[2], Kind: bits[3], Caption: caption, Value: value}
            choices.Push(choice), groupIds[bits[2]].Choices.Push(choice)
        }
        for group in groups
            if !group.Choices.Length
                return 0
        Loop routeCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 4 || bits[1] != "O" || !types.Has(bits[2]) || types[bits[2]].Editor != "order" || routes.Has(bits[2])
                return 0
            kind := bits[2], context := ListV2Unhex(bits[3], 2000), count := ListV2Number(bits[4], 0, 100)
            if InStr(context, "#")
                return 0
            route := {Context: context, Steps: [], ByToken: Map(), Timing: Map(), AllowSubset: allowSubset}
            Loop count
            {
                step := StrSplit(lines[offset++], Chr(9))
                if (step.Length != 3 && step.Length != 5) || step[1] != "S" || !ListV2Id(step[2])
                    return 0
                caption := ListV2Unhex(step[3], 120)
                if caption = "" || (route.ByToken.Has(step[2]) && route.ByToken[step[2]] != caption)
                    return 0
                if step.Length = 5
                {
                    fallback := step[4], first := step[5]
                    if !ListV2RouteField(types[kind], fallback) || (first != "" && !ListV2RouteField(types[kind], first))
                        return 0
                    if route.Timing.Has(step[2]) && (route.Timing[step[2]].Fallback != fallback || route.Timing[step[2]].First != first)
                        return 0
                    route.Timing[step[2]] := {Fallback: fallback, First: first}
                }
                route.ByToken[step[2]] := caption, route.Steps.Push(step[2])
            }
            if route.Timing.Count
                for token in route.Steps
                    if !route.Timing.Has(token)
                        return 0
            routes[kind] := route
        }
        Loop listCount
        {
            bits := StrSplit(lines[offset++], Chr(9))
            if bits.Length != 2 || bits[1] != "L"
                return 0
            rows := ListV2ParseRows(bits[2])
            for row in rows
            {
                if !types.Has(row.Kind) || StrLen(row.Value) > types[row.Kind].MaxLength
                    return 0
                ListV2NumericValues(ListV2NumericRow(row), types[row.Kind].NumericFields)
            }
            lists.Push(rows)
        }
        if offset != lines.Length + 1
            return 0
        return {Groups: groups, Types: types, Choices: choices, Routes: routes, Lists: lists, Ack: expectedAck}
    }
    catch
        return 0
}

; Command is kept in a dedicated atomically published file. The ordinary
; panel command serial remains the single acknowledgement authority.
ListV2CommandText(serial, lists)
{
    if !(lists is Array) || lists.Length < 1 || lists.Length > 4
        throw Error("Invalid list count.")
    result := ListV2Line("APPLY2", ListV2Number(String(serial), 1, 999999999), lists.Length)
    for rows in lists
        result .= ListV2Line("L", ListV2RowText(rows))
    if StrLen(result) > 131072
        throw Error("List command exceeds limit.")
    return result
}

ListV2ParseCommand(text, serial, expectedLists)
{
    try
    {
        lines := ListV2Lines(text, 131072), head := StrSplit(lines[1], Chr(9))
        if head.Length != 3 || head[1] != "APPLY2" || ListV2Number(head[2], 1, 999999999) != serial
            || ListV2Number(head[3], 1, 4) != expectedLists || lines.Length != expectedLists + 1
            return 0
        lists := []
        Loop expectedLists
        {
            bits := StrSplit(lines[A_Index + 1], Chr(9))
            if bits.Length != 2 || bits[1] != "L"
                return 0
            lists.Push(ListV2ParseRows(bits[2]))
        }
        return ListV2CommandText(serial, lists) == text ? lists : 0
    }
    catch
        return 0
}

ListV2CloneRows(rows)
{
    return ListV2ParseRows(ListV2RowText(rows))
}

ListV2NewRow(rows, kind, value := "", name := "")
{
    if rows.Length >= 100
        return 0
    highest := 0
    for row in rows
        highest := Max(highest, row.Id)
    if highest >= 999999999
        return 0
    return {Id: highest + 1, Kind: kind, Value: value, Name: name}
}

ListV2RowCaption(row, view, honorName := true)
{
    if honorName && row.Name != ""
        return row.Name
    type := view.Types[row.Kind]
    return type.Editor = "order" ? type.Prefix : type.Prefix row.Value type.Suffix
}

; A stale route remains in the draft unchanged. Only an explicit restore or
; successful property edit adopts the currently advertised context.
ListV2OrderTokens(row, view)
{
    if !view.Routes.Has(row.Kind)
        return 0
    route := view.Routes[row.Kind]
    if row.Value == ""
        return route.Steps.Clone()
    parts := StrSplit(row.Value, "#")
    if parts.Length != 2 || parts[1] != route.Context || parts[2] = ""
        return 0
    tokens := StrSplit(parts[2], ",")
    return ListV2OrderMatches(tokens, route) ? tokens : 0
}

; Step overrides stay attached to their ordered token occurrence, not a page.
ListV2RouteField(type, id)
{
    for field in type.NumericFields
        if field.Id == id && field.Low = 0 && field.High = 3600000
            return field
    return 0
}

ListV2OrderMatches(tokens, route)
{
    subset := route.HasOwnProp("AllowSubset") && route.AllowSubset
    if tokens.Length > route.Steps.Length || (!tokens.Length && route.Steps.Length)
        || (!subset && tokens.Length != route.Steps.Length)
        return false
    remaining := Map()
    for token in route.Steps
        remaining[token] := remaining.Has(token) ? remaining[token] + 1 : 1
    for entry in tokens
    {
        try step := ListV2StepParts(entry)
        catch
            return false
        token := step.Token
        if step.Delay != "" && (!route.HasOwnProp("Timing") || !route.Timing.Has(token))
            return false
        if !remaining.Has(token) || remaining[token] = 0
            return false
        remaining[token] -= 1
    }
    return true
}

ListV2OrderValue(tokens, route)
{
    if !ListV2OrderMatches(tokens, route)
        throw Error("Invalid ordered properties.")
    if !tokens.Length
        return ""
    value := route.Context "#"
    for index, token in tokens
        value .= (index = 1 ? "" : ",") token
    if !ListV2Text(value, 3000)
        throw Error("Ordered property exceeds limit.")
    return value
}
