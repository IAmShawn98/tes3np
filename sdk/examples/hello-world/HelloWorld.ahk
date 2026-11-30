#Requires AutoHotkey v2.0
#SingleInstance Off
#Include lib\TES3NP.ahk

app := TES3NP()
app.UI.SetValue("title", "Hello, world!")
app.UI.SetStatus("Ready")
app.UI.On("save", SaveGreeting)
app.Start()

SaveGreeting(panel, command) {
    panel.SetValue("title", command.Values["title"])
    panel.SetMessage("Saved")
}
