#Requires AutoHotkey v2.0

class TES3NPOverlay {
    __New(connection, session) {
        this.Connection := connection
        this.Session := session
        this.Values := Map()
        this.Tones := Map()
    }
    SetText(id, value, tone := "neutral") {
        if !TES3NPWire.Id(id) || id = "character_name" || id = "character_race"
            throw ValueError("Invalid overlay binding.")
        if !RegExMatch(tone, "^(neutral|active|complete|muted|skipped|warning)$")
            throw ValueError("Invalid overlay tone.")
        this.Values[id] := TES3NPWire.Text(value, 120)
        this.Tones[id] := tone
    }
    ; Publish the complete set of declared non-profile bindings for this lifetime.
    Publish() {
        state := this.Session.Ready()
        if !IsObject(state)
            return false
        out := TES3NPWire.IniSection("Overlay", Map("Serial",state.Serial,"Birth",state.Birth), false)
        out .= TES3NPWire.IniSection("Text", this.Values, false)
        out .= TES3NPWire.IniSection("Tone", this.Tones, false)
        return this.Connection.Write("overlay-view.ini", out, 16384)
    }
}
