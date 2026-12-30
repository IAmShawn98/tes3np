; Bounded shared list values. No launcher UI or runtime dependencies.

ListV2Text(value, limit)
{
    return Type(value) = "String" && StrLen(value) <= limit
        && !RegExMatch(value, "[\x00-\x1F\x7F-\x9F\x{2028}\x{2029}]")
}

ListV2Id(value)
{
    return !!RegExMatch(value, "^[a-z][a-z0-9_]{0,23}$")
}

ListV2Number(value, low, high)
{
    if !RegExMatch(value, "^(0|[1-9][0-9]{0,8})$") || value + 0 < low || value + 0 > high
        throw Error("Invalid list number.")
    return value + 0
}

ListV2NumericFields(value)
{
    fields := [], seen := Map()
    if value = ""
        return fields
    if !ListV2Text(value, 512)
        throw Error("Invalid numeric property definitions.")
    for record in StrSplit(value, ";")
    {
        bits := StrSplit(record, "|")
        if bits.Length != 5 || fields.Length >= 4 || !ListV2Id(bits[1]) || seen.Has(bits[1])
            || bits[2] = "" || !ListV2Text(bits[2], 64)
            throw Error("Invalid numeric property definition.")
        low := ListV2Number(bits[4], 0, 3600000), high := ListV2Number(bits[5], low, 3600000)
        fields.Push({Id: bits[1], Label: bits[2], Default: ListV2Number(bits[3], low, high), Low: low, High: high})
        seen[bits[1]] := true
    }
    return fields
}

ListV2NumericValues(value, fields := 0)
{
    values := Map()
    if value = ""
        return values
    if !ListV2Text(value, 128)
        throw Error("Invalid numeric property values.")
    for record in StrSplit(value, ";")
    {
        bits := StrSplit(record, "=")
        if bits.Length != 2 || values.Count >= 4 || !ListV2Id(bits[1]) || values.Has(bits[1])
            throw Error("Invalid numeric property value.")
        number := ListV2Number(bits[2], 0, 3600000)
        if IsObject(fields)
        {
            valid := false
            for field in fields
                if field.Id == bits[1] && number >= field.Low && number <= field.High
                    valid := true
            if !valid
                throw Error("Numeric property is outside its allowed range.")
        }
        values[bits[1]] := number
    }
    return values
}

ListV2NumericRow(row)
{
    return row.HasOwnProp("Numeric") ? row.Numeric : ""
}

ListV2StepParts(value)
{
    bits := StrSplit(value, "~")
    if (bits.Length != 1 && bits.Length != 2) || !ListV2Id(bits[1])
        throw Error("Invalid ordered step.")
    return {Token: bits[1], Delay: bits.Length = 2 ? String(ListV2Number(bits[2], 0, 3600000)) : ""}
}

