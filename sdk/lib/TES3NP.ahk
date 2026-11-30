#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\Core.ahk
#Include %A_LineFile%\..\Session.ahk
#Include %A_LineFile%\..\Panel.ahk
#Include %A_LineFile%\..\Overlay.ahk

; One connection owns the launcher handle and polling lifecycle.
class TES3NP {
    static Version := "0.1.0"
    __New() {
        this.Connection := TES3NPConnection(A_Args)
        this.Session := TES3NPSession(this.Connection)
        this.UI := this.Connection.Panel ? TES3NPPanel(this.Connection) : 0
        this.Overlay := this.Connection.Overlay ? TES3NPOverlay(this.Connection, this.Session) : 0
        this.Timer := ObjBindMethod(this, "Poll")
        this.ExitHandler := ObjBindMethod(this, "Close")
        this.Running := false
        this.Busy := false
        OnExit(this.ExitHandler)
    }
    Start() {
        if this.Running
            return
        if !this.Connection.Alive()
            throw Error("TES3NP connection closed.")
        this.Running := true
        Persistent()
        SetTimer(this.Timer, 250)
        this.Poll()
    }
    Poll(*) {
        if !this.Running || this.Busy
            return
        this.Busy := true
        try {
            if !this.Connection.Alive()
                ExitApp()
            state := this.Session.Read()
            if !IsObject(state)
                return
            if state.State = "Stopping"
                ExitApp()
            if IsObject(this.UI)
                this.UI.Poll()
        } catch {
            ; Transient snapshot or publication failures retry on the next tick.
        } finally {
            this.Busy := false
        }
    }
    Close(*) {
        this.Running := false
        SetTimer(this.Timer, 0)
        this.Connection.Close()
        OnExit(this.ExitHandler, 0)
    }
}
