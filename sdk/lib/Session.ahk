#Requires AutoHotkey v2.0

class TES3NPSession {
    __New(connection) {
        this.Connection := connection
        this.Serial := 1
    }
    static Parse(raw) {
        if !RegExMatch(raw, "^1\|([1-9][0-9]{0,8})\|(Waiting|LoggingIn|Ready|Recovering|Ended|Failed|Stopped|Stopping)\|([0-9]+)\|([0-9]+)\|([0-9]+)\z", &m)
            return 0
        try {
            state := {Serial: TES3NPWire.UInt(m[1], 999999999), State: m[2],
                PID: TES3NPWire.UInt(m[3], 4294967295), HWND: TES3NPWire.UInt(m[4]), Birth: TES3NPWire.UInt(m[5])}
            if state.State = "Ready" {
                if !state.PID || !state.HWND || !state.Birth
                    return 0
            } else if state.PID || state.HWND || state.Birth
                return 0
            return state
        } catch {
            return 0
        }
    }
    Read() {
        return TES3NPSession.Parse(this.Connection.Read("state.txt", 256))
    }
    Ready() {
        state := this.Read()
        if !IsObject(state) || state.State != "Ready" || state.Serial != this.Serial
            return 0
        handle := DllCall("OpenProcess", "UInt", 0x101000, "Int", 0, "UInt", state.PID, "Ptr")
        if !handle
            return 0
        try {
            owner := 0
            DllCall("GetWindowThreadProcessId", "Ptr", state.HWND, "UInt*", &owner)
            if owner != state.PID || TES3NPWire.Birth(handle) != state.Birth
                || DllCall("WaitForSingleObject", "Ptr", handle, "UInt", 0, "UInt") != 258
                return 0
            current := this.Read()
            if !IsObject(current) || current.State != "Ready" || current.Serial != state.Serial
                || current.Birth != state.Birth || current.HWND != state.HWND || current.PID != state.PID
                return 0
            return state
        } finally DllCall("CloseHandle", "Ptr", handle)
    }
    ; Explicit request only. No automatic recovery or game input.
    Request(action) {
        if action != "arm" && action != "stop" && action != "restart"
            throw ValueError("Unknown session request.")
        if this.Connection.HasOwnProp("PanelOnly") && this.Connection.PanelOnly
            return false
        state := this.Read()
        if !IsObject(state) || state.Serial != this.Serial || state.State = "Stopping"
            return false
        if this.Serial >= 999999999
            return false
        if action = "arm" && this.Connection.ExistingChoice != "" && !this.Connection.ExistingBirth
            return false
        nextSerial := this.Serial + 1
        payload := nextSerial "|" action
        if action = "restart" {
            if !this.Connection.Maintenance
                return false
            state := this.Ready()
            if !IsObject(state)
                return false
            payload .= "|" state.Birth
        }
        ; Advance expected serial before publication; never authorize old Ready.
        this.Serial := nextSerial
        if !this.Connection.Write("request.txt", payload, 128) {
            this.Serial := nextSerial - 1
            return false
        }
        return true
    }
}
