; Shared read-only CP385 binding configuration reader. No input dispatch.

CTWorkerReadSavedBindings(clientFolder := "")
{
    static lastXML := "", lastInput := 0
    attributes := DllCall("GetFileAttributesW", "WStr", A_MyDocuments "\My Games\OpenMW\input_v3.xml", "UInt")
    attributeError := A_LastError
    input := AFReadGameConfig(attributes, attributeError, 1048576, () => FileOpen(A_MyDocuments "\My Games\OpenMW\input_v3.xml", "r", "UTF-8"))
    if input.State = "missing"
    {
        attributes := DllCall("GetFileAttributesW", "WStr", A_MyDocuments "\My Games\OpenMW\input_v2.xml", "UInt")
        attributeError := A_LastError
        input := AFReadGameConfig(attributes, attributeError, 1048576, () => FileOpen(A_MyDocuments "\My Games\OpenMW\input_v2.xml", "r", "UTF-8"))
    }
    if input.State = "missing"
        resolved := AFBindingDefaults()
    else if input.State = "ok"
    {
        if !IsObject(lastInput) || input.Text != lastXML
            lastInput := AFParseGameInput(input.Text), lastXML := input.Text
        resolved := lastInput.Clone()
    }
    else
        resolved := AFBindingEmpty()
    ; Match the engine's local-default/global-default and user override order.
    ; Missing overrides differ from explicitly invalid or unassigned values.
    ; Never log or retain the complete client configuration (it can contain a password).
    resolved["chat"] := "", resolved["chatmode"] := ""
    attributes := DllCall("GetFileAttributesW", "WStr", A_MyDocuments "\My Games\OpenMW\tes3mp-client.cfg", "UInt")
    attributeError := A_LastError
    user := AFReadGameConfig(attributes, attributeError, 262144, () => FileOpen(A_MyDocuments "\My Games\OpenMW\tes3mp-client.cfg", "r", "UTF-8"))
    if user.State = "invalid"
        return resolved
    parsed := user.State = "ok" ? AFParseChatBinding(user.Text) : AFParseChatBinding("")
    if !parsed.Valid
        return resolved
    if clientFolder = ""
        defaults := AFParseChatBinding("[Chat]`nkeySay=Y`nkeyChatMode=F2`n")
    else
    {
        attributes := DllCall("GetFileAttributesW", "WStr", clientFolder "\tes3mp-client-default.cfg", "UInt")
        attributeError := A_LastError
        source := AFReadGameConfig(attributes, attributeError, 262144, () => FileOpen(clientFolder "\tes3mp-client-default.cfg", "r", "UTF-8"))
        if source.State = "missing"
        {
            attributes := DllCall("GetFileAttributesW", "WStr", A_ProgramFiles "\OpenMW\tes3mp-client-default.cfg", "UInt")
            attributeError := A_LastError
            source := AFReadGameConfig(attributes, attributeError, 262144, () => FileOpen(A_ProgramFiles "\OpenMW\tes3mp-client-default.cfg", "r", "UTF-8"))
        }
        if source.State != "ok"
            return resolved
        defaults := AFParseChatBinding(source.Text)
        if !defaults.Valid
            return resolved
    }
    resolved["chat"] := parsed.Found ? parsed.Key : defaults.Key
    resolved["chatmode"] := parsed.ModeFound ? parsed.ModeKey : defaults.ModeKey
    return resolved
}

; A saved binding file is not proof of the engine's live state. Keep the
; first exact-lifetime snapshot, block changed roles until a new lifetime,
; and never switch a running game to a newly saved assignment blindly.
