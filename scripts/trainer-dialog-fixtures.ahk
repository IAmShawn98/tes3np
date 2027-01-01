; Model-only checks plus disposable native log fixtures. No live dialog,
; actual Trainer data, hotkey registration or game input.

CheckNativeTrainerDraft()
{
    snapshot := CTStorageEmpty()
    draft := CTDraftOpen(snapshot)
    if !draft.Creating || draft.Name != "My Awesome Macro" || draft.Prep.Length || draft.LoopEvents.Length
        throw Error("New Trainer draft lost its default name or gained seeded actions.")
    baseline := FormatMacroQuickKeyPlan(draft.Plan)
    CTDraftGridAction(draft, "left")
    if FormatMacroQuickKeyPlan(draft.Plan) != baseline || draft.Page != 0
        throw Error("Browsing modified the Quick Keys plan.")
    CTDraftGridAction(draft, "right")
    CTDraftGridAction(draft, "slot2")
    CTDraftGridAction(draft, "slot1")
    view := CTDraftGridState(draft)
    if view.Slots[2].Marker != "#1" || view.Slots[1].Marker != "#2"
        throw Error("Ordered Quick Key markers changed.")
    CTDraftGridAction(draft, "next")
    if CTDraftGridState(draft).Previous || CTDraftGridState(draft).Next
        throw Error("Assignment mode allowed browsing.")
    CTDraftGridAction(draft, "slot9")
    if draft.Page != 2 || draft.Plan.Pages[1].Next != "9" || draft.Direction
        throw Error("Page-key assignment did not browse the target.")
    CTDraftGridAction(draft, "previous")
    CTDraftGridAction(draft, "slot8")
    if draft.Page != 1 || draft.Plan.Pages[2].Prev != "8"
        throw Error("Previous page assignment did not return.")
    CTDraftGridAction(draft, "slot2")
    if CTDraftGridState(draft).Slots[1].Marker != "#1" || CTDraftGridState(draft).Slots[2].Marker != ""
        || CTDraftGridState(draft).Slots[9].Marker != ">"
        throw Error("Quick Key removal did not update marker order.")
    savedPlan := FormatMacroQuickKeyPlan(draft.Plan)
    CTDraftGridAction(draft, "previous")
    CTDraftGridAction(draft, "previous")
    if FormatMacroQuickKeyPlan(draft.Plan) != savedPlan
        throw Error("Cancel assignment changed the plan.")
    CTDraftSetFields(draft, "Fixture", "LCtrl", "6", "3000", "500", "30", true)
    CTFixtureRequireFailure(() => CTDraftRecord(draft))
    rows := [[{Id: 1, Kind: "quick", Value: "", Name: "", Numeric: ""}],
        [{Id: 1, Kind: "fish", Value: "", Name: "", Numeric: ""}]]
    CTDraftApplyLists(draft, rows, 9)
    record := CTDraftRecord(draft)
    if record.Interval != 9 || record.Name != "Fixture" || record.Prep != AFSequenceFormat(draft.Prep)
        throw Error("Native Trainer draft save lost settings.")
    CTFixtureRequireFailure(() => CTDraftApplyLists(draft, [rows[1], []], 11))
    if draft.Timings["FishingSeconds"] != 9 || draft.LoopEvents[1].Kind != "fish"
        throw Error("Rejected list changed the parent draft.")
    copied := CTLibraryParse(CTLibraryFormat([record], "F8", "F9"))
    edited := CTDraftOpen(copied, record.Id)
    CTDraftGridAction(edited, "slot1")
    if copied.Profiles[1].Plan != record.Plan
        throw Error("Edit draft modified saved Trainer data.")
    view := CTNativeListView(draft)
    spec := CTNativeListSpec(snapshot)
    if !IsObject(view) || view.Lists.Length != 2 || spec.Names[1] != "Run Once At Start"
        || spec.HasOwnProp("TrainerParchment") || spec.ShortcutDescription != "F8 toggles repeating actions."
        throw Error("Native Action List did not reuse the approved model.")
    CheckNativeTrainerListOwner()
    CheckNativeTrainerSharedControls()
}

CheckNativeTrainerSharedControls()
{
    items := [{Id: 1}, {Id: 2}, {Id: 3}]
    first := items[1]
    if !NativeMacroListMove(items, 1, 3) || items[3] != first
        || NativeMacroListMove(items, 0, 2) || NativeMacroListMove(items, 1, 4)
        || !NativeMacroListMove(items, 3, 1) || items[1] != first
        throw Error("Shared ordered-list local move changed.")
    layout := NativeMacroPanelActionPlan(2, 424, 80, 40, false, "center", 100)
    if layout.Height != 40 || layout.Positions.Length != 2
        || layout.Positions[1].X != 131 || layout.Positions[2].X != 249
        || layout.Positions[1].Width != 100 || layout.Positions[2].Width != 100
        throw Error("Shared centered Action List button geometry changed.")
    propertySpec := NativeListV2DefaultPropertyContent()
    buttons := NativeListV2PropertyButtons(propertySpec, ["route-up", "route-down", "edit-step"], false)
    if buttons.Length != 2 || buttons[1][1] != "route-up" || buttons[2][1] != "route-down"
        throw Error("Shared untimed route actions changed.")
    firstSpec := CTNativeListSpec(CTStorageEmpty()), secondSpec := CTNativeListSpec(CTStorageEmpty())
    firstSpec.Composition.Copy["ListHint"] := "fixture"
    if secondSpec.Composition.Copy["ListHint"] != "Apply stages both lists. Save Trainer to keep the changes."
        throw Error("Independent Trainer modal compositions share mutable data.")
}

; Pure owner-routing fixture: no GUI, file publication, or live extension.
CheckNativeTrainerListOwner()
{
    calls := [], editor := {Closed: false, Busy: false, Child: 0,
        ApplyAction: (owned) => calls.Push({Kind: "apply", Editor: owned}),
        CloseAction: (owned) => calls.Push({Kind: "cancel", Editor: owned})}
    if !NativeListV2InvokeOwner(editor, "apply") || calls.Length != 1
        || calls[1].Kind != "apply" || calls[1].Editor != editor
        throw Error("Native Action List did not route apply to its own owner.")
    editor.Busy := true
    if NativeListV2InvokeOwner(editor, "apply") || calls.Length != 1
        throw Error("Busy Action List allowed apply.")
    editor.Busy := false, editor.Child := {}
    if NativeListV2InvokeOwner(editor, "apply") || calls.Length != 1
        throw Error("Nested property dialog allowed parent apply.")
    editor.Child := 0
    if NativeListV2InvokeOwner(editor, "external") || !NativeListV2InvokeOwner(editor, "cancel")
        || calls.Length != 2 || calls[2].Kind != "cancel" || calls[2].Editor != editor
        throw Error("Native Action List did not route cancel to its own owner.")
    editor.ApplyAction := 0, editor.CloseAction := 0
    if NativeListV2InvokeOwner(editor, "apply") || NativeListV2InvokeOwner(editor, "cancel")
        || calls.Length != 2
        throw Error("Passive list acquired an implicit owner.")
    editor.Closed := true, editor.ApplyAction := (owned) => calls.Push(owned)
    if NativeListV2InvokeOwner(editor, "apply") || calls.Length != 2
        throw Error("Closed Action List accepted a callback.")
    context := {ListEditor: editor}
    CTCloseTrainerActionList(context, {})
    if context.ListEditor != editor
        throw Error("Stale list callback disconnected the current editor.")
}

CheckNativeTrainerLogs()
{
    root := A_Temp "\tes3np-trainer-logs-check-" NewLauncherFileId()
    ResourceEnsureDirectory(root, true)
    try
    {
        folder := CTLogFolder(root, true)
        FileAppend("synthetic", folder "\Trainer-All-2026-01-01.log", "UTF-8-RAW")
        FileAppend("synthetic", folder "\Trainer-Activity-2026-01-01.log", "UTF-8-RAW")
        FileAppend("synthetic", folder "\AutoFish-All-2026-01-01.log", "UTF-8-RAW")
        FileAppend("synthetic", folder "\Trainer-other.log", "UTF-8-RAW")
        result := CTClearLogFiles(root)
        if result.Deleted != 2 || result.Failed || FileExist(folder "\Trainer-All-2026-01-01.log")
            || !FileExist(folder "\AutoFish-All-2026-01-01.log") || !FileExist(folder "\Trainer-other.log")
            throw Error("Trainer log deletion exceeded its own filename boundary.")
    }
    finally
        if LauncherPlainDirectoryPath(root)
            DirDelete(root, true)
}
