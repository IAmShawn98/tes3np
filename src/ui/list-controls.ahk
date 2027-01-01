; Shared launcher-owned ordered-list control helpers. Historical names are
; retained where both native and old fixture presentations use them. No
; extension file, session, panel-command or macro dispatch dependency.

; A repeated launcher refresh must not needlessly repaint a
; stationary text control. Positions are already in GUI pixels.
MoveMacroTextIfChanged(control, x, y, width, height)
{
    control.GetPos(&oldX, &oldY, &oldWidth, &oldHeight)
    if oldX != x || oldY != y || oldWidth != width || oldHeight != height
        control.Move(x, y, width, height)
}

NativeMacroListMove(items, from, target)
{
    if from < 1 || from > items.Length || target < 1 || target > items.Length || from = target
        return false
    item := items.RemoveAt(from)
    items.InsertAt(target, item)
    return true
}

NativeListV2DefaultPropertyContent()
{
    copy := Map("Title", "Edit event", "Help", "Properties - double-click to edit",
        "NameLabel", "Display name", "NameDefault", "Original event name",
        "DefaultSuffix", "(default)", "RouteHelp", "Double-click a step to edit its delay. * = custom delay.",
        "DefaultOnly", "The current route can use its default order only.", "Stale", "The saved order needs review. Restore its default order to continue.",
        "OpenFailed", "Could not open event properties.", "Required", "Enter the required property value.",
        "RestoreFirst", "Restore the default order before applying.", "InvalidOrder", "The ordered property is invalid.",
        "InvalidText", "Use single-line values within the field limits.", "DataLimit", "The list exceeds its data limit. Shorten this property.",
        "EditProperty", "Edit selected property", "MoveUp", "Move up",
        "MoveDown", "Move down", "EditStep", "Edit step",
        "RemoveStep", "Remove selected step", "ResetTimed", "Restore default route and step delays",
        "ResetOrder", "Restore default order", "Apply", "Apply event",
        "Cancel", "Cancel")
    return {Copy: copy, RouteOrder: ["route-up", "route-down", "edit-step"], FooterOrder: ["ok", "cancel"]}
}

NativeListV2PropertyButtons(content, keys, timed := true)
{
    captions := Map("edit-property", "EditProperty", "route-up", "MoveUp", "route-down", "MoveDown",
        "edit-step", "EditStep", "route-remove", "RemoveStep", "reset-timed", "ResetTimed",
        "reset-route", "ResetOrder", "ok", "Apply", "cancel", "Cancel")
    definitions := []
    for key in keys
    {
        if key = "edit-step" && !timed
            continue
        definitions.Push([key = "reset-timed" ? "reset-route" : key, content.Copy[captions[key]]])
    }
    return definitions
}

NativeListV2DefaultComposition()
{
    return {Copy: Map("DetailTitle", "Edit property", "DefaultPrefix", "Default:",
        "RestoreDefault", "Restore default", "RestoreName", "Restore original name",
        "DetailApply", "Apply", "DetailCancel", "Cancel",
        "DetailRange", "Enter a value within the allowed range.", "DetailInvalid", "Enter a valid value within the allowed range.",
        "DetailOpenFailed", "Could not open the property editor.", "StepLabel", "Delay after step (ms)",
        "ListHint", "Changes are not saved. Check the selected list and its events before applying.", "ListDataLimit", "The list exceeds its data limit. Shorten a property or remove an event.",
        "ListNotReady", "The list is not ready. Try opening it again.", "ListOpenFailed", "Could not open the list editor. Close and reopen the extension.",
        "BoundInvalid", "Use a single-line value.", "Applying", "Applying...",
        "SendFailed", "Could not send the request. Try again.", "Waiting", "Waiting for extension status. Close and reopen if needed.",
        "Pending", "Request pending. Close and reopen, or Stop and Run if needed.", "Applied", "Lists updated. Save settings to apply."),
        ListOrder: ["title", "overview", "shortcuts", "lists", "choice", "actions", "field", "feedback", "footer"],
        PropertyOrder: ["title", "summary", "help", "properties", "property-actions", "route", "feedback", "footer"],
        DetailOrder: ["title", "context", "label", "default", "input", "restore", "feedback", "footer"],
        DetailFooter: ["ok", "cancel"],
        RowActions: ["edit", "remove"]}
}

NativeListV2Composition(spec)
{
    return spec.HasOwnProp("Composition") ? spec.Composition : NativeListV2DefaultComposition()
}

NativeListV2ContentCopy(editor, key, fallback)
{
    if editor.HasOwnProp("Spec") && editor.Spec.HasOwnProp("Composition")
        return editor.Spec.Composition.Copy[key]
    return fallback
}

NativeListV2DetailButtons(composition, keys, timing)
{
    definitions := []
    for key in keys
    {
        caption := key = "default" ? (timing ? "RestoreDefault" : "RestoreName")
            : (key = "ok" ? "DetailApply" : "DetailCancel")
        definitions.Push([key, composition.Copy[caption]])
    }
    return definitions
}

NativeMacroStatusHeight(control, caption)
{
    control.GetPos(, , &width)
    scale := control.Gui.HasOwnProp("OwnedContentScale") ? control.Gui.OwnedContentScale : 1.0
    lineHeight := MeasureAccessibleSingleLineText(control, "Ag").Height
    return Max(lineHeight, MeasureAccessibleWrappedText(control, caption, width)) + Max(4, Round(6 * scale))
}

; Shared native themed input: enlarge the theme font independently of
; label size and reserve room for its actual accessible glyph height.
AddNativeMacroPanelEdit(panel, y, minHeight, readOnly := false, contentWidth := 624)
{
    columnWidth := contentWidth // 2
    edit := AddThemedEdit(panel, "x" (28 + columnWidth) " y" y " w" (contentWidth - columnWidth) " h" minHeight " Limit80 -Multi"
        (readOnly ? " +ReadOnly" : ""))
    SetAccessibleTextFont(edit, "s14 Norm c382314", LauncherThemeFont())
    height := Max(minHeight, MeasureAccessibleSingleLineText(edit, "Ag").Height + 10)
    edit.Move(, , , height)
    return edit
}

; Optional fixed suffix: native static text shares the input's parchment
; palette, but is not editable, serialized, or included in panel requests.
NativeMacroFieldSuffixMetrics(panel, captions)
{
    ; Measure with the same font and native static control used by the
    ; shared attached suffix. No hard-coded text width for translations or DPI.
    SetAccessibleTextFont(panel, "s10 Norm c382314", LauncherThemeFont())
    probe := AddGoldPromptText(panel, "x0 y0 w1 h1 Hidden BackgroundE2CEA2 +0x200 +Border", "", true)
    width := 0, height := 0
    for caption in captions
    {
        extent := MeasureAccessibleSingleLineText(probe, caption)
        width := Max(width, extent.Width + 16)
        height := Max(height, extent.Height + 10)
    }
    return {Width: width, Height: height}
}

AddNativeMacroFieldSuffix(panel, edit, caption, metrics := 0)
{
    edit.GetPos(&x, &y, &width, &height)
    SetAccessibleTextFont(panel, "s10 Norm c382314", LauncherThemeFont())
    suffix := AddGoldPromptText(panel, "x" x " y" y " w" width " h" height " BackgroundE2CEA2 +0x200 +Border", caption, true)
    extent := MeasureAccessibleSingleLineText(suffix, caption)
    suffixWidth := IsObject(metrics) ? metrics.Width : extent.Width + 16
    minEditWidth := Max(MeasureAccessibleSingleLineText(edit, "0000").Width,
        MeasureAccessibleSingleLineText(edit, "1440").Width) + 20
    if width >= suffixWidth + minEditWidth
    {
        height := Max(height, IsObject(metrics) ? metrics.Height : extent.Height + 10)
        edit.Move(x, y, width - suffixWidth, height)
        suffix.Move(x + width - suffixWidth, y, suffixWidth, height)
    }
    else
    {
        ; Very large accessibility fonts may need a second, attached row.
        ; Keep the edit's full width rather than clipping either caption.
        suffixHeight := Max(IsObject(metrics) ? metrics.Height : extent.Height + 10, MeasureAccessibleWrappedText(suffix, caption, Max(1, width - 12)) + 10)
        ; SS_CENTERIMAGE would force a single line; allow wrapping here.
        style := DllCall("GetWindowLongW", "Ptr", suffix.Hwnd, "Int", -16, "Int")
        DllCall("SetWindowLongW", "Ptr", suffix.Hwnd, "Int", -16, "Int", style & ~0x200)
        suffix.Move(x, y + height, width, suffixHeight)
        height += suffixHeight
    }
    edit.NativeMacroSuffixControl := suffix
    return height
}

NativeMacroPanelActionPlan(count, contentWidth, minWidth, buttonHeight, legacy := false, layout := "fill", preferredWidth := 96)
{
    if !count
        return {Positions: [], Height: 0}
    compact := !legacy && layout != "fill"
    if compact
        minWidth := Max(minWidth, preferredWidth)
    if legacy
        columns := minWidth > (contentWidth - 36) // 3 ? 1 : 3
    else
        columns := Max(1, Min(count, 3, Floor((contentWidth + 18) / (minWidth + 18))))
    width := compact ? Min(contentWidth, minWidth) : Floor((contentWidth - (columns - 1) * 18) / columns)
    positions := []
    Loop count
    {
        index := A_Index - 1
        row := index // columns
        column := Mod(index, columns)
        if legacy && columns = 3 && count = 2 && index = 1
            column := 2
        offset := 0
        if compact
        {
            rowCount := Min(columns, count - row * columns)
            remaining := contentWidth - rowCount * width - (rowCount - 1) * 18
            offset := layout = "center" ? remaining // 2 : layout = "right" ? remaining : 0
        }
        positions.Push({X: 28 + offset + column * (width + 18), Y: row * (buttonHeight + 8),
            Width: width, Height: buttonHeight})
    }
    return {Positions: positions, Height: Ceil(count / columns) * (buttonHeight + 8) - 8}
}

DetachNativeMacroListDrag(editor)
{
    if editor.DragMessage && IsObject(editor.DragCallback)
        OnMessage(editor.DragMessage, editor.DragCallback, 0)
    editor.DragMessage := 0, editor.DragCallback := 0, editor.DragFrom := 0
    if editor.HasOwnProp("DragList")
        editor.DragList := 0, editor.DragId := 0
}

AddNativeOrderedListButtons(popup, editor, definitions, y, contentWidth, handler, sharedMetrics := 0, alignment := "left")
{
    global ButtonFaces
    controls := [], minWidth := 0, height := IsObject(sharedMetrics) ? sharedMetrics.ButtonHeight : 36
    if !IsObject(handler) || !HasMethod(handler, "Bind")
        throw Error("An ordered-list action owner is required.")
    for definition in definitions
    {
        button := AddStyledButton(popup, 28, y, 100, height, definition[2],
            handler.Bind(editor, definition[1]))
        editor.Buttons[definition[1]] := button
        controls.Push(button)
        extent := MeasureAccessibleSingleLineText(button, button.Text)
        minWidth := Max(minWidth, extent.Width + 20)
        height := Max(height, extent.Height + 12)
    }
    layout := IsObject(sharedMetrics) ? alignment : (editor.HasOwnProp("ListRows") ? "left" : "fill")
    preferred := IsObject(sharedMetrics) ? sharedMetrics.ButtonWidth
        : (layout = "left" ? Max(96, Floor((contentWidth - 18) / Max(2, controls.Length))) : 96)
    plan := NativeMacroPanelActionPlan(controls.Length, contentWidth, minWidth, height, false, layout, preferred)
    for index, button in controls
    {
        position := plan.Positions[index]
        if minWidth > position.Width
            ButtonFaces[button.Hwnd].AccessibleWrappedButton := true
        height := Max(height, MeasureAccessibleWrappedText(button, button.Text, Max(1, position.Width - 20)) + 12)
    }
    plan := NativeMacroPanelActionPlan(controls.Length, contentWidth, minWidth, height, false, layout, preferred)
    for index, button in controls
    {
        position := plan.Positions[index]
        MoveStyledButton(button, position.X, y + position.Y, position.Width, position.Height)
    }
    return y + plan.Height + 8
}

; Shared single-list native drag path; caller owns row and action updates.
NativeOrderedListSingleDrag(editor, handle, notification, lParam, refresh, update)
{
    if handle != editor.Rows.Hwnd
        return
    point := NumGet(lParam, A_PtrSize * 2, "Int64")
    index := DllCall("comctl32\LBItemFromPt", "Ptr", editor.Rows.Hwnd,
        "Int64", point, "Int", notification = 1158, "Int") + 1
    items := editor.Lists[editor.Index]
    switch notification
    {
        case 1157: ; DL_BEGINDRAG
            editor.DragFrom := index >= 1 && index <= items.Length ? index : 0
            return editor.DragFrom ? 1 : 0
        case 1158: ; DL_DRAGGING
            if editor.DragFrom && index >= 1 && index <= items.Length
            {
                editor.Rows.Choose(index)
                return 3 ; DL_MOVECURSOR
            }
            return 1 ; DL_STOPCURSOR
        case 1159: ; DL_DROPPED
            from := editor.DragFrom, editor.DragFrom := 0
            if NativeMacroListMove(items, from, index)
                refresh.Call(editor, index)
            else if from
                editor.Rows.Choose(from)
            update.Call(editor)
            return 0
        case 1160: ; DL_CANCELDRAG
            if editor.DragFrom
                editor.Rows.Choose(editor.DragFrom)
            editor.DragFrom := 0
            update.Call(editor)
            return 0
    }
}

AttachOrderedListDrag(editor, handler)
{
    if !IsObject(handler) || !HasMethod(handler, "Bind")
        return false
    controls := editor.HasOwnProp("ListRows") ? editor.ListRows : [editor.Rows]
    for control in controls
        if !DllCall("comctl32\MakeDragList", "Ptr", control.Hwnd, "Int")
            return false
    editor.DragMessage := DllCall("user32\RegisterWindowMessageW", "WStr", "commctrl_DragListMsg", "UInt")
    if !editor.DragMessage
        return false
    editor.DragCallback := handler.Bind(editor)
    OnMessage(editor.DragMessage, editor.DragCallback, 1)
    return true
}
