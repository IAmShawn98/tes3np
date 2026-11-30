#Requires AutoHotkey v2.0
#Include ..\lib\TES3NP.ahk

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
FileAppend("SDK wire tests passed." Chr(10), "*")
ExitApp(0)
