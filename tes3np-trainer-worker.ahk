#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include src\data\list-value-model.ahk
#Include src\trainer\bindings.ahk
#Include src\trainer\binding-config.ahk
#Include src\trainer\model.ahk
#Include src\trainer\worker-protocol.ahk
#Include src\trainer\worker-state.ahk
#Include src\trainer\worker-actions.ahk
#Include src\trainer\worker-lifetime.ahk
#Include src\trainer\worker-transport.ahk
#Include src\trainer\worker-input.ahk
#Include src\trainer\worker-runtime.ahk

; No standalone interactive mode, auto-run, or external script loading.
try CTWorkerMain(A_Args)
catch
    ExitApp(1)
