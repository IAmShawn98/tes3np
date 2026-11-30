#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\lib\TES3NP.ahk

Check(condition, label) {
    if !condition
        throw Error(label)
}
Check(TES3NPSession.Parse("1|1|Waiting|0|0|0").Serial = 1, "Waiting")
Check(!TES3NPSession.Parse("1|1|Ready|0|0|0"), "Ready requires identity")
Check(!TES3NPSession.Parse("1|1|Waiting|4|0|0"), "Non-ready identity")
Check(!TES3NPSession.Parse("1|1000000000|Waiting|0|0|0"), "Serial bound")
Check(!TES3NPSession.Parse("1|1|Ready|1|2|9999999999999999999"), "Overflow")
raw := "[Command]" Chr(10) "Serial=1" Chr(10) "Action=save" Chr(10)
raw .= "[Values]" Chr(10) "title=" Chr(34) " hello " Chr(34)
Check(TES3NPWire.ParseIni(raw)["Values"]["title"] = " hello ", "Quoted text")
rejected := false
try TES3NPWire.ParseIni(raw Chr(10) "TITLE=again")
catch ValueError
    rejected := true
Check(rejected, "Duplicate case-insensitive key")
; A session-only client does not require a panel.
class SDKTestConnection {
    __New() {
        this.Raw := "1|1|Waiting|0|0|0"
        this.Command := ""
        this.Fail := false
        this.Writes := 0
        this.ExistingChoice := ""
        this.ExistingBirth := 0
        this.Maintenance := false
        this.PanelOnly := false
    }
    Read(name, limit) {
        return name = "state.txt" ? this.Raw : this.Command
    }
    Write(name, payload, limit, encoding := "UTF-8-RAW") {
        this.Writes += 1
        this.Payload := payload
        return !this.Fail
    }
}
fixture := SDKTestConnection()
observer := TES3NPSession(fixture)
Check(observer.Read().State = "Waiting", "Session-only observer")
Check(!observer.Ready(), "Waiting not ready")
Check(!observer.Request("restart"), "Maintenance requires opt-in")
Check(observer.Request("arm") && observer.Serial = 2, "Explicit request")
Check(!observer.Request("stop"), "Pending serial blocks request")

fixturePanel := TES3NPPanel(fixture)
fixturePanel.SetValue("title", "initial")
fixturePanel.On("save", SDKTestSave.Bind(fixture))
fixturePanel.Poll()
fixture.Command := "[Command]" Chr(10) "Serial=1" Chr(10) "Action=save" Chr(10) "[Values]" Chr(10) "title=updated"
fixturePanel.Poll()
Check(fixturePanel.Ack = 1 && fixturePanel.Values["title"] = "updated", "Save applied")
Check(fixturePanel.Dirty, "Failed publication remains pending")
fixture.Fail := false
fixturePanel.Poll()
Check(!fixturePanel.Dirty && fixture.Calls = 1, "Callback not repeated on retry")
fixture.Command := "[Command]" Chr(10) "Serial=2" Chr(10) "Action=save"
fixturePanel.Poll()
Check(fixturePanel.Ack = 2 && fixturePanel.Message = "Invalid extension command.", "Missing draft rejected")
fixture := SDKTestConnection()
fixture.PanelOnly := true
fixture.Raw := "1|1|Stopped|0|0|0"
observer := TES3NPSession(fixture)
Check(!observer.Ready() && !observer.Request("arm") && fixture.Writes = 0, "Standalone panel cannot arm")
fixturePanel := TES3NPPanel(fixture)
Check(fixturePanel.Publish(), "Empty panel publishes")
Check(TES3NPWire.ParseIni(fixture.Payload)["Values"].Count = 0, "No dummy field")
fixturePanel.On("button", SDKTestButton.Bind(fixture))
fixture.Command := "[Command]" Chr(10) "Serial=1" Chr(10) "Action=button" Chr(10) "Event=preview"
fixturePanel.Poll()
Check(fixturePanel.Ack = 1 && fixture.Calls = 1 && fixturePanel.Message = "Previewed", "Field-free command")
fixturePanel.Poll()
Check(fixture.Calls = 1, "Field-free command applied once")
fixture.Command := "[Command]" Chr(10) "Serial=2" Chr(10) "Action=button" Chr(10) "Event=preview" Chr(10) "[Values]" Chr(10) "unknown=value"
fixturePanel.Poll()
Check(fixturePanel.Ack = 2 && fixture.Calls = 1 && fixturePanel.Message = "Invalid extension command.", "Unknown field rejected")
Loop 9
    fixturePanel.SetValue("value" A_Index, "")
Check(!fixturePanel.Publish(), "Maximum fields preserved")
FileAppend("SDK wire tests passed." Chr(10), "*")
SDKTestButton(fixture, panel, command) {
    if command.Event != "preview" || command.Values.Count
        throw Error("Unexpected command")
    fixture.Calls := fixture.HasOwnProp("Calls") ? fixture.Calls + 1 : 1
    panel.SetMessage("Previewed")
}
SDKTestSave(fixture, panel, command) {
    fixture.Calls := fixture.HasOwnProp("Calls") ? fixture.Calls + 1 : 1
    fixture.Fail := true
    panel.SetValue("title", command.Values["title"])
    panel.SetMessage("Saved")
}
ExitApp(0)
