#Requires AutoHotkey v2.0

class TES3NPConnection {
    __New(args) {
        this.Handle := 0
        this.Panel := false
        this.PanelOnly := false
        this.Overlay := false
        this.Maintenance := false
        this.ExistingChoice := ""
        this.ExistingBirth := 0
        if args.Length < 4 || args[1] != "--tes3np-session-v1"
            throw Error("Run this extension from TES3NP Extensions.")
        if !RegExMatch(args[2], "i)^[a-z]:\\") || !InStr(FileExist(args[2]), "D")
            throw Error("Invalid session directory.")
        this.Folder := args[2]
        pid := TES3NPWire.UInt(args[3], 4294967295)
        birth := TES3NPWire.UInt(args[4])
        if !pid || !birth
            throw Error("Invalid launcher identity.")
        i := 5
        if args.Length >= i && args[i] = "--tes3np-panel-v1" {
            this.Panel := true
            i += 1
        }
        if args.Length >= i && args[i] = "--tes3np-panel-only-v1" {
            if !this.Panel
                throw Error("Panel-only connection requires panel opt-in.")
            this.PanelOnly := true
            i += 1
        }
        if args.Length >= i && args[i] = "--tes3np-existing-v1" {
            if !this.Panel || this.PanelOnly || args.Length < i + 2 || !TES3NPWire.Id(args[i+1])
                throw Error("Invalid existing session arguments.")
            this.ExistingChoice := args[i+1]
            this.ExistingBirth := TES3NPWire.UInt(args[i+2])
            i += 3
        }
        if args.Length >= i && args[i] = "--tes3np-overlay-v1" {
            if !this.Panel || this.PanelOnly
                throw Error("Overlay requires a game-session connection.")
            this.Overlay := true
            i += 1
        }
        if args.Length >= i && args[i] = "--tes3np-maintenance-v1" {
            if !this.Panel || this.PanelOnly
                throw Error("Maintenance requires a game-session connection.")
            this.Maintenance := true
            i += 1
        }
        if args.Length != i - 1
            throw Error("Unsupported TES3NP protocol arguments.")
        this.Handle := DllCall("OpenProcess", "UInt", 0x101000, "Int", 0, "UInt", pid, "Ptr")
        if !this.Alive() || TES3NPWire.Birth(this.Handle) != birth {
            this.Close()
            throw Error("Launcher identity could not be verified.")
        }
    }
    Alive() {
        return this.Handle && DllCall("WaitForSingleObject", "Ptr", this.Handle, "UInt", 0, "UInt") = 258
    }
    Close() {
        if this.Handle {
            DllCall("CloseHandle", "Ptr", this.Handle)
            this.Handle := 0
        }
    }
    __Delete() {
        this.Close()
    }
    Read(name, limit) {
        if !this.Alive()
            return ""
        try {
            path := this.Folder "\" name
            if InStr(FileExist(path), "L")
                return ""
            stream := FileOpen(path, "r", "UTF-8")
            try {
                if stream.Length > limit
                    return ""
                return stream.Read()
            } finally stream.Close()
        } catch {
            return ""
        }
    }
    Write(name, payload, limit, encoding := "UTF-8-RAW") {
        if !this.Alive()
            return false
        path := this.Folder "\" name
        temp := this.Folder "\" RegExReplace(name, "\.(ini|txt)$", ".tmp")
        try {
            if FileExist(temp)
                FileDelete(temp)
            stream := FileOpen(temp, "w", encoding)
            try stream.Write(payload)
            finally stream.Close()
            if FileGetSize(temp) > limit || !this.Alive()
                return false
            FileMove(temp, path, true)
            return true
        } catch {
            return false
        } finally {
            if FileExist(temp)
                try FileDelete(temp)
        }
    }
}

class TES3NPWire {
    static UInt(value, limit := 9223372036854775807) {
        value := String(value)
        if !RegExMatch(value, "^(0|[1-9][0-9]{0,18})\z")
            throw ValueError("Invalid unsigned protocol integer.")
        if StrLen(value) = 19 && StrCompare(value, "9223372036854775807", true) > 0
            throw ValueError("Protocol integer overflow.")
        number := Integer(value)
        if number > limit
            throw ValueError("Protocol integer out of range.")
        return number
    }
    static Id(value) {
        return RegExMatch(value, "^[a-z][a-z0-9_]{0,23}\z")
    }
    static Text(value, limit) {
        value := String(value)
        if StrLen(value) > limit || RegExMatch(value, "[\x00-\x1F\x7F]")
            throw ValueError("Invalid single-line protocol text.")
        return value
    }
    static Birth(handle) {
        if !handle
            return 0
        times := Buffer(32, 0)
        if !DllCall("GetProcessTimes", "Ptr", handle, "Ptr", times.Ptr,
            "Ptr", times.Ptr+8, "Ptr", times.Ptr+16, "Ptr", times.Ptr+24)
            return 0
        return NumGet(times, 0, "Int64")
    }
    static ParseIni(raw) {
        sections := Map()
        sections.CaseSense := "Off"
        section := ""
        for line in StrSplit(raw, Chr(10)) {
            line := Trim(line, " " Chr(9) Chr(13) Chr(0xFEFF))
            if line = ""
                continue
            if RegExMatch(line, "^\[([A-Za-z][A-Za-z0-9_.]{0,63})\]$", &match) {
                section := match[1]
                if sections.Has(section)
                    throw ValueError("Duplicate INI section.")
                entries := Map()
                entries.CaseSense := "Off"
                sections[section] := entries
            } else {
                if section = "" || !RegExMatch(line, "^([A-Za-z][A-Za-z0-9_]{0,23})=(.*)$", &match)
                    throw ValueError("Invalid INI line.")
                entries := sections[section]
                if entries.Has(match[1])
                    throw ValueError("Duplicate INI key.")
                value := Trim(match[2], " " Chr(9))
                first := SubStr(value, 1, 1)
                if StrLen(value) >= 2 && (first = Chr(34) || first = "'") && SubStr(value, -1) = first
                    value := SubStr(value, 2, StrLen(value)-2)
                entries[match[1]] := this.Text(value, 280)
            }
        }
        return sections
    }
    static IniSection(name, entries, quoted := true) {
        out := "[" name "]" Chr(13) Chr(10)
        for key, value in entries {
            value := this.Text(value, 280)
            if quoted
                value := Chr(34) value Chr(34)
            else if value != Trim(value)
                throw ValueError("Raw overlay text cannot have edge whitespace.")
            out .= key "=" value Chr(13) Chr(10)
        }
        return out Chr(13) Chr(10)
    }
}
