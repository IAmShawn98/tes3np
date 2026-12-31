; Local adapter to the launcher's existing ordered-list controls. The outer
; dialog uses parchment; all nested edits use the unchanged gold property UI.

CTNativeListSpec(snapshot)
{
    composition := NativeListV2DefaultComposition()
    composition.Copy["ListHint"] := "Apply stages both lists. Save Trainer to keep the changes."
    composition.Copy["ListOpenFailed"] := "Could not open the Trainer Action List."
    composition.Copy["Applied"] := "Action List updated. Save Trainer to keep the changes."
    return {Title: "Action List", Names: ["Run Once At Start", "Repeat Until Stopped"],
        Description: "Arrange actions to build custom trainers.",
        ShortcutDescription: snapshot.Toggle " toggles repeating actions.",
        ShortcutDescription2: snapshot.Restart " restarts the entire trainer.",
        NumericProperties: true, RouteTiming: true, RouteSubset: true, ChoiceDefaults: true,
        TrainerParchment: true, Composition: composition,
        BoundField: {Id: "interval", Label: "Repeat until stopped intervals", Suffix: "seconds",
            Description: "Controls how often the repeating list runs."},
        Content: {Actions: [["add", "Add Selected Action"], ["duplicate", "Duplicate Action"]],
            Footer: [["apply", "Apply"], ["cancel", "Cancel"]], FocusCaption: "Focused List",
            BusyCloseCaption: "Close", CancelCaption: "Cancel", ActionAlignment: "center",
            FooterAlignment: "center", ContentAlignment: "center", ControlsHeading: "Action Controls",
            WideWidth: 1080, NarrowWidth: 740, ColumnThreshold: 800, WideRows: 7, NarrowRows: 4}}
}

CTNativeListView(draft, labels := 0)
{
    camera := IsObject(labels) && labels.Has("camera") ? labels["camera"] : "Unverified"
    rod := IsObject(labels) && labels.Has("pole") ? labels["pole"] : "Unverified"
    text := AFSequenceWireSnapshot(0, draft.Plan, draft.Prep, draft.LoopEvents,
        camera, rod, AFBindingLabel(draft.Key), draft.Timings, labels)
    view := ListV2ParseView(text, 0, 2, true)
    if !IsObject(view)
        throw Error("Could not prepare the Trainer Action List.")
    return view
}

CTOpenTrainerActionList(context, *)
{
    popup := 0
    try
    {
        CTDialogRequireIdle(context)
        if IsObject(context.ListEditor)
            return
        if context.Draft.Direction
            throw Error("Finish or cancel the page-key assignment first.")
        CTDialogReadFields(context)
        spec := CTNativeListSpec(context.Draft.Snapshot), view := CTNativeListView(context.Draft, context.Labels)
        width := CTParchmentWidth(context.Gui, spec.Content.NarrowWidth, spec.Content.WideWidth)
        popup := CTParchmentPrompt(context.Gui, spec.Title, width, 800)
        inset := popup.TrainerPaper.Inset
        editor := NativeListV2Content(popup, context, spec, view, width - 2 * inset,
            CTApplyTrainerActionList.Bind(context), CTCloseTrainerActionList.Bind(context))
        ; Shared list layout uses a 28px origin. Move the fully measured
        ; contents into the wider safe paper margins, keeping ownership and
        ; relative control geometry exactly as constructed.
        CTInsetTrainerActionList(popup, inset - 28)
        context.ListEditor := editor
        if !AttachNativeListV2Drag(editor) || !NativeListV2AttachControls(editor)
            throw Error("Could not initialize native Action List controls.")
        CTParchmentResize(popup, editor.Height)
        popup.OnEvent("Escape", CTCloseTrainerActionList.Bind(context, editor))
        popup.OnEvent("Close", CTCloseTrainerActionList.Bind(context, editor))
        editor.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", context.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", context.Gui.Hwnd, "Int", 0)
        scale := Min(GetOwnedMenuScale(), GetOwnedMenuFitScale(popup.NativePromptBackdrop, width, editor.Height))
        CTParchmentPrepare(popup, scale)
        NativeListV2SetItemHeights(editor)
        NativeListV2RefreshAll(editor)
        ShowGoldNativePrompt(popup, scale)
    }
    catch as err
    {
        if IsObject(context.ListEditor)
            CTCloseTrainerActionList(context)
        else if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        CTDialogError(context, err.Message)
    }
}

CTInsetTrainerActionList(popup, offset)
{
    global ButtonFaces
    for control in popup
    {
        if control = popup.TrainerParchment || control = popup.NativePromptBackground
            continue
        control.GetPos(&x, &y, &w, &h)
        if ButtonFaces.Has(control.Hwnd)
            MoveStyledButton(control, x + offset, y, w, h)
        else
            control.Move(x + offset, y)
    }
}

; Native close never visits the retired extension panel or pending command
; state. Only the current editor can detach itself from the Trainer draft.
CTCloseTrainerActionList(context, editor := 0, *)
{
    if !IsObject(context.ListEditor) || (IsObject(editor) && editor != context.ListEditor)
        return
    closing := context.ListEditor
    context.ListEditor := 0
    CloseNativeListV2Editor(closing)
}

CTApplyTrainerActionList(context, editor)
{
    ; The nested list controls own a disposable view; only successful Apply
    ; changes the parent draft, and only Save Trainer commits to disk.
    try
    {
        CTDialogRequireIdle(context)
        if context.ListEditor != editor || editor.Closed || !editor.HasOwnProp("BoundEdit")
            throw Error("The Action List is no longer current.")
        CTDraftApplyLists(context.Draft, editor.Lists, editor.BoundEdit.Value)
        context.Edits["interval"].Value := context.Draft.Timings["FishingSeconds"]
        CTCloseTrainerActionList(context, editor)
    }
    catch as err
        SetNativeGoldCaption(editor.Feedback, err.Message)
}
