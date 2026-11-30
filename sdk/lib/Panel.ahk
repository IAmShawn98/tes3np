#Requires AutoHotkey v2.0

class TES3NPPanel {
    __New(connection) {
        this.Connection := connection
        this.Values := Map()
        this.Grids := Map()
        this.Handlers := Map()
        this.Ack := 0
        this.Status := ""
        this.Message := ""
        this.Dirty := true
    }
    SetValue(id, value) {
        if !TES3NPWire.Id(id)
            throw ValueError("Invalid field ID.")
        this.Values[id] := TES3NPWire.Text(value, 80)
        this.Dirty := true
    }
    SetStatus(value) {
        this.Status := TES3NPWire.Text(value, 120)
        this.Dirty := true
    }
    SetMessage(value) {
        this.Message := TES3NPWire.Text(value, 120)
        this.Dirty := true
    }
    ; Callbacks receive the panel and a validated command object.
    On(action, callback) {
        if !RegExMatch(action, "^(save|extra|button|event)$") || !HasMethod(callback, "Call")
            throw ValueError("Invalid panel callback.")
        this.Handlers[action] := callback
    }
    ; Grid is an explicit domain-owned snapshot of all declared controls.
    SetGrid(id, heading, help, detail, controls) {
        if !TES3NPWire.Id(id) || !(controls is Map) || controls.Count > 24
            throw ValueError("Invalid grid.")
        grid := {Heading: TES3NPWire.Text(heading,64), Help: TES3NPWire.Text(help,280),
            Detail: TES3NPWire.Text(detail,120), Controls: Map()}
        for key, item in controls {
            slot := RegExMatch(key, "^slot([1-9]|1[0-9]|20)$")
            if !slot && !RegExMatch(key, "^(left|right|footer1|footer2)$")
                throw ValueError("Invalid grid control.")
            if (item.Selected != 0 && item.Selected != 1) || (item.Enabled != 0 && item.Enabled != 1)
                || (item.Visible != 0 && item.Visible != 1)
                throw ValueError("Invalid grid flags.")
            grid.Controls[key] := Map("Caption", TES3NPWire.Text(item.Caption,slot ? 12 : 32),
                "Detail", TES3NPWire.Text(item.Detail,slot ? 12 : 0),
                "Selected", item.Selected, "Enabled", item.Enabled, "Visible", item.Visible)
        }
        this.Grids[id] := grid
        this.SetValue(id, "")
    }
    Poll() {
        ; Do not read another command until the previous acknowledgement is published.
        if this.Dirty && !this.Publish()
            return
        raw := this.Connection.Read("panel-command.ini", 8192)
        if raw = ""
            return
        try {
            sections := TES3NPWire.ParseIni(raw)
            command := sections["Command"]
            serial := TES3NPWire.UInt(command["Serial"], 999999999)
            if serial != this.Ack + 1
                return
        } catch {
            return
        }
        ; Reject a well-framed next serial with feedback rather than leaving the host waiting.
        try {
            action := command["Action"]
            if !RegExMatch(action, "^(save|extra|button|event)$")
                throw ValueError("Unsupported action.")
            eventId := command.Get("Event", "")
            field := command.Get("Field", "")
            drafts := Map()
            if action = "save" || action = "button" {
                incoming := sections.Get("Values", Map())
                for key, value in incoming {
                    if !this.Values.Has(key)
                        throw ValueError("Unknown field.")
                    drafts[key] := TES3NPWire.Text(value, 80)
                }
                for key, value in this.Values {
                    if !this.Grids.Has(key) && !drafts.Has(key)
                        throw ValueError("Missing field.")
                }
            }
            if action = "button" && !TES3NPWire.Id(eventId)
                throw ValueError("Invalid button.")
            if action = "event" {
                control := this.Grids[field].Controls[eventId]
                if !control["Visible"] || !control["Enabled"]
                    throw ValueError("Inactive grid control.")
            }
        } catch {
            this.Ack := serial
            this.SetMessage("Invalid extension command.")
            this.Publish()
            return
        }
        ; Record the serial before calling extension code, even on callback failure.
        this.Ack := serial
        this.Dirty := true
        this.Message := "Unsupported action."
        try {
            if this.Handlers.Has(action)
                this.Handlers[action].Call(this, {Action: action, Event: eventId, Field: field, Values: drafts})
        } catch {
            this.Message := "Extension action failed."
        }
        this.Publish()
    }
    Publish() {
        if this.Values.Count < 1 || this.Values.Count > 8
            return false
        out := TES3NPWire.IniSection("Panel", Map("Ack", this.Ack, "Status", this.Status, "Message", this.Message))
        out .= TES3NPWire.IniSection("Values", this.Values)
        for id, grid in this.Grids {
            out .= TES3NPWire.IniSection("Grid." id, Map("Heading", grid.Heading, "Help", grid.Help, "Detail", grid.Detail))
            for key, entries in grid.Controls
                out .= TES3NPWire.IniSection("Grid." id "." key, entries)
        }
        if !this.Connection.Write("panel-view.ini", out, 8192, "UTF-16")
            return false
        this.Dirty := false
        return true
    }
}
