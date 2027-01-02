; Shared launcher-owned ordered-list rendering, interaction and property
; dialogs. Owner supplies callbacks; this module never publishes extension commands.

NativeListV2DrawRegistry()
{
    static entries := Map()
    return entries
}

NativeListV2SubclassRegistry()
{
    static entries := Map()
    return entries
}

NativeListV2IsChoice(editor, index)
{
    return index >= 1 && index <= editor.ChoiceRows.Length && !editor.ChoiceRows[index].Header
}

NativeListV2NextChoice(editor, start, direction)
{
    index := start + direction
    while index >= 1 && index <= editor.ChoiceRows.Length
    {
        if NativeListV2IsChoice(editor, index)
            return index
        index += direction
    }
    return NativeListV2IsChoice(editor, start) ? start : editor.LastChoice
}

NativeListV2ChoiceChanged(editor, *)
{
    if editor.Closed || editor.Choosing
        return
    index := editor.Choice.Value
    if NativeListV2IsChoice(editor, index)
        editor.LastChoice := index
    else
    {
        editor.Choosing := true
        try editor.Choice.Choose(editor.LastChoice)
        finally editor.Choosing := false
    }
    NativeListV2UpdateActions(editor)
}

NativeListV2Choose(editor, index)
{
    if !NativeListV2IsChoice(editor, index)
        return
    editor.Choosing := true
    try editor.Choice.Choose(index), editor.LastChoice := index
    finally editor.Choosing := false
    NativeListV2UpdateActions(editor)
}

; Draw into the supplied native DC; no extra windows or external assets.
NativeListV2Rect(left, top, right, bottom)
{
    rect := Buffer(16, 0)
    NumPut("Int", left, "Int", top, "Int", right, "Int", bottom, rect)
    return rect
}

NativeListV2LineDraw(dc, x1, y1, x2, y2)
{
    DllCall("gdi32\MoveToEx", "Ptr", dc, "Int", x1, "Int", y1, "Ptr", 0)
    DllCall("gdi32\LineTo", "Ptr", dc, "Int", x2, "Int", y2)
}

NativeListV2DrawIcon(dc, left, top, right, bottom, color, edit)
{
    size := Max(8, Min(right - left, bottom - top) - 10)
    x := left + (right - left - size) // 2, y := top + (bottom - top - size) // 2
    pen := DllCall("gdi32\CreatePen", "Int", 0, "Int", Max(1, size // 10), "UInt", color, "Ptr")
    if !pen
        return
    oldPen := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", pen, "Ptr")
    try
    {
        if edit
        {
            inset := Max(2, size // 4)
            NativeListV2LineDraw(dc, x, y + size, x + inset, y + size - inset)
            NativeListV2LineDraw(dc, x + inset, y + size - inset, x + size, y + inset)
            NativeListV2LineDraw(dc, x + size, y + inset, x + size - inset, y)
            NativeListV2LineDraw(dc, x + size - inset, y, x, y + size - inset)
            NativeListV2LineDraw(dc, x, y + size - inset, x, y + size)
        }
        else
        {
            inset := Max(2, size // 6)
            NativeListV2LineDraw(dc, x, y + inset, x + size, y + inset)
            NativeListV2LineDraw(dc, x + size // 3, y, x + 2 * size // 3, y)
            NativeListV2LineDraw(dc, x + inset, y + inset * 2, x + inset, y + size)
            NativeListV2LineDraw(dc, x + inset, y + size, x + size - inset, y + size)
            NativeListV2LineDraw(dc, x + size - inset, y + size, x + size - inset, y + inset * 2)
            NativeListV2LineDraw(dc, x + size // 2, y + inset * 2, x + size // 2, y + size - inset)
        }
    }
    finally
    {
        if oldPen
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldPen)
        DllCall("gdi32\DeleteObject", "Ptr", pen)
    }
}

PaintNativeListV2(wParam, lParam)
{
    if !lParam
        return false
    kind := NumGet(lParam, 0, "UInt")
    if kind != 2 && kind != 3
        return false
    handle := NumGet(lParam, A_PtrSize = 8 ? 24 : 20, "Ptr"), registry := NativeListV2DrawRegistry()
    if !registry.Has(handle)
        return false
    entry := registry[handle], editor := entry.Editor
    if editor.Closed
        return false
    index := NumGet(lParam, 8, "UInt") + 1, state := NumGet(lParam, 16, "UInt")
    dc := NumGet(lParam, A_PtrSize = 8 ? 32 : 24, "Ptr"), offset := A_PtrSize = 8 ? 40 : 28
    left := NumGet(lParam, offset, "Int"), top := NumGet(lParam, offset + 4, "Int")
    right := NumGet(lParam, offset + 8, "Int"), bottom := NumGet(lParam, offset + 12, "Int")
    if entry.Role = "icon-picker"
        return PaintNativeIconChoiceRow(editor, index, state, dc, handle, left, top, right, bottom)
    isChoice := entry.Role = "choice", heading := false, caption := ""
    if isChoice && index <= editor.ChoiceRows.Length
    {
        option := editor.ChoiceRows[index], heading := option.Header, caption := option.Caption
    }
    else if !isChoice
    {
        labels := entry.HasOwnProp("ListIndex") && editor.HasOwnProp("ListLabels")
            ? editor.ListLabels[entry.ListIndex] : editor.RowLabels
        if index <= labels.Length
            caption := labels[index]
    }
    active := isChoice || !entry.HasOwnProp("ListIndex") || editor.Index = entry.ListIndex
    selected := (state & 1) && !heading && active
    background := selected ? DllCall("user32\GetSysColor", "Int", 13, "UInt") : (isChoice ? 0x9DC9E0 : 0x121C24)
    foreground := selected ? DllCall("user32\GetSysColor", "Int", 14, "UInt") : (isChoice ? 0x142338 : 0xC9E1ED)
    area := NativeListV2Rect(left, top, right, bottom)
    brush := DllCall("gdi32\CreateSolidBrush", "UInt", background, "Ptr")
    if brush
    {
        DllCall("user32\FillRect", "Ptr", dc, "Ptr", area, "Ptr", brush)
        DllCall("gdi32\DeleteObject", "Ptr", brush)
    }
    saved := DllCall("gdi32\SaveDC", "Ptr", dc, "Int"), boldFont := 0
    if !saved
        return true
    try
    {
        font := DllCall("SendMessageW", "Ptr", handle, "UInt", 0x0031, "Ptr", 0, "Ptr", 0, "Ptr")
        if heading && font
        {
            definition := Buffer(92, 0)
            if DllCall("gdi32\GetObjectW", "Ptr", font, "Int", 92, "Ptr", definition, "Int") = 92
            {
                NumPut("Int", 700, definition, 16)
                boldFont := DllCall("gdi32\CreateFontIndirectW", "Ptr", definition, "Ptr")
            }
        }
        if font
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", boldFont ? boldFont : font)
        DllCall("gdi32\SetBkMode", "Ptr", dc, "Int", 1)
        DllCall("gdi32\SetTextColor", "Ptr", dc, "UInt", foreground)
        rowHeight := bottom - top, lane := Max(18, rowHeight)
        dragHint := !isChoice && editor.HasOwnProp("ListRows") && caption != ""
        inset := isChoice ? (heading ? 5 : Max(12, rowHeight // 2)) : 5
        if dragHint
        {
            number := Format("{:02}", index), extent := Buffer(8, 0)
            DllCall("gdi32\GetTextExtentPoint32W", "Ptr", dc, "WStr", number, "Int", StrLen(number), "Ptr", extent)
            numberWidth := Max(10, NumGet(extent, 0, "Int"))
            numberRect := NativeListV2Rect(left + 5, top, left + 5 + numberWidth, bottom)
            DllCall("user32\DrawTextW", "Ptr", dc, "WStr", number, "Int", -1, "Ptr", numberRect, "UInt", 0x0824)
            markWidth := Max(8, rowHeight // 2), markX := left + 5 + numberWidth + Max(3, rowHeight // 6)
            NativeListV2DrawCarets(dc, markX, top, markX + markWidth, bottom, foreground)
            inset := markX + markWidth + Max(4, rowHeight // 5) - left
            caption := SubStr(caption, StrLen(number) + 5)
        }
        end := !isChoice && caption != "" ? right - lane * 2 - 4 : right - 4
        textRect := NativeListV2Rect(left + inset, top, Max(left + inset, end), bottom)
        DllCall("user32\DrawTextW", "Ptr", dc, "WStr", caption, "Int", -1, "Ptr", textRect, "UInt", 0x8824)
        if !isChoice && caption != ""
        {
            rowActions := editor.RowActions
            for position, action in rowActions
                NativeListV2DrawIcon(dc, right - lane * (3 - position), top, right - lane * (2 - position), bottom, foreground, action = "edit")
        }
        if (state & 0x10) && !heading
            DllCall("user32\DrawFocusRect", "Ptr", dc, "Ptr", area)
    }
    finally
    {
        if saved
            DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", saved)
        if boldFont
            DllCall("gdi32\DeleteObject", "Ptr", boldFont)
    }
    return true
}

NativeListV2PointIndex(handle, lParam)
{
    hit := DllCall("SendMessageW", "Ptr", handle, "UInt", 0x01A9, "Ptr", 0, "Ptr", lParam, "UInt")
    return (hit >> 16) ? 0 : (hit & 0xFFFF) + 1
}

NativeListV2IconHit(editor, handle, lParam)
{
    listIndex := editor.Index
    if editor.HasOwnProp("ListRows")
        for candidate, control in editor.ListRows
            if control.Hwnd = handle
                listIndex := candidate
    index := NativeListV2PointIndex(handle, lParam), items := editor.Lists[listIndex]
    if index < 1 || index > items.Length
        return 0
    rect := Buffer(16, 0)
    if DllCall("SendMessageW", "Ptr", handle, "UInt", 0x0198, "Ptr", index - 1, "Ptr", rect, "Int") = -1
        return 0
    x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
    if x > 32767 || y > 32767 || y < NumGet(rect, 4, "Int") || y >= NumGet(rect, 12, "Int")
        return 0
    right := NumGet(rect, 8, "Int"), lane := Max(18, NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int"))
    if x < right - lane * 2 || x >= right
        return 0
    return {Index: index, Id: items[index].Id, List: listIndex, Action: editor.RowActions[x >= right - lane ? 2 : 1]}
}

NativeListV2ActivateIcon(editor, hit)
{
    if editor.Closed || editor.Busy || IsObject(editor.Child) || editor.Index != hit.List
        return
    items := editor.Lists[editor.Index]
    if hit.Index > items.Length || items[hit.Index].Id != hit.Id
        return
    editor.Rows.Choose(hit.Index)
    NativeListV2UpdateActions(editor)
    NativeListV2Action(editor, hit.Action)
}

; Native combo list headers are not selectable. Use the existing Win32 combo
; rather than a replacement menu. Only messages owned by this editor are
; intercepted. Icon clicks never become drag starts.
NativeListV2SubclassProc(handle, message, wParam, lParam, subclassId, data)
{
    try
    {
        result := NativeListV2HandleMessage(handle, message, wParam, lParam)
        if IsObject(result)
            return result.Value
    }
    catch
    {
        ; Unhandled native messages must still reach the original procedure.
    }
    result := DllCall("comctl32\DefSubclassProc", "Ptr", handle, "UInt", message, "Ptr", wParam, "Ptr", lParam, "Ptr")
    ; Selection, keyboard and native top-index changes remain native list
    ; operations. Synchronize the separate scrollbar, never repaint Windows.
    if message = 0x0100 || message = 0x0101 || message = 0x0201 || message = 0x0202
        || message = 0x020A || message = 0x0115 || message = 0x0197 || message = 0x0186
    {
        try
        {
            registry := NativeListV2SubclassRegistry()
            if registry.Has(handle)
            {
                entry := registry[handle], editor := entry.Editor
                if (entry.Role = "rows" || entry.Role = "icon-picker") && entry.HasOwnProp("ListIndex") && editor.HasOwnProp("ScrollBars")
                    NativeListScrollSync(editor.ScrollBars[entry.ListIndex])
            }
        }
    }
    return result
}

NativeListV2HandleMessage(handle, message, wParam, lParam)
{
    registry := NativeListV2SubclassRegistry()
    if registry.Has(handle)
    {
        entry := registry[handle], editor := entry.Editor
        if entry.HasOwnProp("ScrollBar")
            return NativeListScrollMessage(entry, handle, message, wParam, lParam)
        if (entry.Role = "rows" || entry.Role = "icon-picker") && entry.HasOwnProp("ListIndex") && editor.HasOwnProp("ScrollBars")
            && message = 0x020A && !editor.Closed && !editor.Busy && !IsObject(editor.Child)
        {
            bar := editor.ScrollBars[entry.ListIndex]
            NativeListScrollSync(bar)
            result := UpdateNotesMouseWheel(handle, bar.Page, bar.Refresh, wParam, lParam, message, handle)
            if Type(result) != "Integer" && bar.Page.MaxOffset > 1
                result := UpdateNotesMouseWheel(bar.Lane.Hwnd, bar.Page, bar.Refresh, wParam, lParam, message, handle)
            if Type(result) = "Integer"
                return {Value: result}
        }
        if entry.Role = "route-rows" && message = 0x0203
        {
            child := entry.Child
            index := NativeListV2PointIndex(handle, lParam)
            if !editor.Closed && !child.Closed && !child.Stale && !child.DragFrom && !IsObject(child.Detail)
                && index >= 1 && index <= child.Steps.Length && child.Route.Timing.Count
            {
                SetTimer(NativeListV2EditRouteAt.Bind(child, index, child.Steps[index]), -1)
                return {Value: 0}
            }
        }
        if !editor.Closed && !editor.Busy && !IsObject(editor.Child)
        {
            if entry.Role = "rows" && entry.HasOwnProp("ListIndex")
            {
                if message = 0x0007 || message = 0x0201 || message = 0x0203
                    NativeListV2SelectList(editor, entry.ListIndex)
                if message = 0x0100 && !NativeListV2SelectList(editor, entry.ListIndex)
                    return 0
            }
            if entry.Role = "rows" && (message = 0x001F || message = 0x0215)
                editor.IconPressed := 0
            if entry.Role = "rows" && (message = 0x0201 || message = 0x0202 || message = 0x0203)
            {
                hit := NativeListV2IconHit(editor, handle, lParam)
                if message = 0x0201 && IsObject(hit)
                {
                    DllCall("user32\SetCapture", "Ptr", handle, "Ptr")
                    editor.IconPressed := hit
                    return {Value: 0}
                }
                if message = 0x0203
                {
                    if IsObject(hit)
                        return {Value: 0}
                    index := NativeListV2PointIndex(handle, lParam), items := editor.Lists[editor.Index]
                    if !editor.DragFrom && !IsObject(editor.IconPressed) && index >= 1 && index <= items.Length
                    {
                        SetTimer(NativeListV2ActivateIcon.Bind(editor, {Index: index, Id: items[index].Id, List: editor.Index, Action: "edit"}), -1)
                        return {Value: 0}
                    }
                }
                if message = 0x0202 && IsObject(editor.IconPressed)
                {
                    prior := editor.IconPressed, editor.IconPressed := 0
                    if DllCall("user32\GetCapture", "Ptr") = handle
                        DllCall("user32\ReleaseCapture")
                    if IsObject(hit) && hit.Id = prior.Id && hit.List = prior.List && hit.Action = prior.Action
                        SetTimer(NativeListV2ActivateIcon.Bind(editor, hit), -1)
                    return {Value: 0}
                }
            }
            if entry.Role = "choice-list" && (message = 0x0201 || message = 0x0202 || message = 0x0203)
            {
                index := NativeListV2PointIndex(handle, lParam)
                if index && !NativeListV2IsChoice(editor, index)
                    return {Value: 0}
            }
            if (entry.Role = "choice" || entry.Role = "choice-list") && message = 0x0100
            {
                index := editor.Choice.Value
                switch wParam
                {
                    case 0x26, 0x25: target := NativeListV2NextChoice(editor, index, -1)
                    case 0x28, 0x27: target := NativeListV2NextChoice(editor, index, 1)
                    case 0x24: target := NativeListV2NextChoice(editor, 0, 1)
                    case 0x23: target := NativeListV2NextChoice(editor, editor.ChoiceRows.Length + 1, -1)
                    case 0x21, 0x22:
                        direction := wParam = 0x21 ? -1 : 1, target := index
                        Loop 8
                            target := NativeListV2NextChoice(editor, target, direction)
                    default: target := 0
                }
                if target
                {
                    NativeListV2Choose(editor, target)
                    return {Value: 0}
                }
            }
        }
    }
    return 0
}

; Synchronous owner-draw messages must not depend on the script message
; monitor being interruptible. Scope the native callback to this popup.
NativeListV2ParentDrawProc(handle, message, wParam, lParam, subclassId, data)
{
    if message = 0x002B ; WM_DRAWITEM
    {
        try
        {
            if PaintNativeListV2(wParam, lParam)
                return 1
        }
        catch
        {
            ; Preserve the original procedure for unhandled native messages.
        }
    }
    return DllCall("comctl32\DefSubclassProc", "Ptr", handle, "UInt", message, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

; Shared single native list with image-and-caption rows. The picker has
; no action-list drag/edit/remove semantics; native selection stays intact.
NativeIconChoiceAttach(editor)
{
    draw := NativeListV2DrawRegistry(), subclasses := NativeListV2SubclassRegistry()
    draw[editor.Rows.Hwnd] := {Editor: editor, Role: "icon-picker"}
    editor.DrawHandles := [editor.Rows.Hwnd]
    editor.ScrollTexture := NativeListScrollLoadTexture()
    entries := [[editor.Rows.Hwnd, "icon-picker"]]
    for part in ["Up", "Track", "Down"]
        entries.Push([editor.ScrollBars[1].%part%.Hwnd, "gold-" part])
    editor.SubclassCallback := CallbackCreate(NativeListV2SubclassProc, , 6)
    for item in entries
    {
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", item[1], "Ptr", editor.SubclassCallback,
            "UPtr", 0x4C32, "UPtr", 0, "Int")
            throw OSError()
        editor.Subclasses.Push(item[1])
        subclasses[item[1]] := {Editor: editor, Role: item[2], ListIndex: 1}
        if InStr(item[2], "gold-") = 1
            subclasses[item[1]].ScrollBar := editor.ScrollBars[1]
    }
    editor.ParentDrawCallback := CallbackCreate(NativeListV2ParentDrawProc, "Fast", 6)
    if !DllCall("comctl32\SetWindowSubclass", "Ptr", editor.Gui.Hwnd,
        "Ptr", editor.ParentDrawCallback, "UPtr", 0x4C33, "UPtr", 0, "Int")
        throw OSError()
    editor.ParentDrawHandle := editor.Gui.Hwnd
}

PaintNativeIconChoiceRow(editor, index, state, dc, handle, left, top, right, bottom)
{
    active := index >= 1 && index <= editor.Choices.Length, selected := active && (state & 1)
    NativeGoldScrollFill(dc, left, top, right, bottom, selected ? 0x244359 : 0x081017)
    if !active
        return true
    row := editor.Choices[index], h := bottom - top
    if selected
    {
        NativeGoldScrollFill(dc, left, top, right, top + 1, 0x5CA4C5)
        NativeGoldScrollFill(dc, left, bottom - 1, right, bottom, 0x5CA4C5)
        NativeGoldScrollFill(dc, left, top, left + 1, bottom, 0x5CA4C5)
        NativeGoldScrollFill(dc, right - 1, top, right, bottom, 0x5CA4C5)
    }
    size := Max(1, h - Max(6, h // 5)), x := left + Max(5, h // 7), y := top + (h - size) // 2
    saved := DllCall("gdi32\SaveDC", "Ptr", dc, "Int")
    if !saved
        return true
    graphics := 0
    try
    {
        font := DllCall("SendMessageW", "Ptr", handle, "UInt", 0x31, "Ptr", 0, "Ptr", 0, "Ptr")
        if font
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", font)
        DllCall("gdi32\SetBkMode", "Ptr", dc, "Int", 1)
        DllCall("gdi32\SetTextColor", "Ptr", dc, "UInt", 0xC9E1ED)
        if !DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
        {
            PaintTrainerIconArtwork(graphics, editor.Images, row.Id, x, y, size)
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics), graphics := 0
        }
        bounds := NativeListV2Rect(x + size + Max(8, h // 5), top, right - 4, bottom)
        DllCall("user32\DrawTextW", "Ptr", dc, "WStr", row.Caption, "Int", -1, "Ptr", bounds, "UInt", 0x8824)
        if state & 0x10
            DllCall("user32\DrawFocusRect", "Ptr", dc, "Ptr", NativeListV2Rect(left, top, right, bottom))
    }
    finally
    {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        DllCall("gdi32\RestoreDC", "Ptr", dc, "Int", saved)
    }
    return true
}

NativeListV2AttachControls(editor)
{
    draw := NativeListV2DrawRegistry(), subclasses := NativeListV2SubclassRegistry()
    editor.DrawHandles := [editor.Choice.Hwnd]
    draw[editor.Choice.Hwnd] := {Editor: editor, Role: "choice"}
    entries := []
    if editor.HasOwnProp("ListRows")
    {
        for index, rows in editor.ListRows
        {
            editor.DrawHandles.Push(rows.Hwnd)
            draw[rows.Hwnd] := {Editor: editor, Role: "rows", ListIndex: index}
            entries.Push([rows.Hwnd, "rows", index])
        }
    }
    else
    {
        editor.DrawHandles.Push(editor.Rows.Hwnd)
        draw[editor.Rows.Hwnd] := {Editor: editor, Role: "rows"}
        entries.Push([editor.Rows.Hwnd, "rows", 0])
    }
    info := Buffer(A_PtrSize = 8 ? 64 : 52, 0)
    NumPut("UInt", info.Size, info, 0)
    if !DllCall("user32\GetComboBoxInfo", "Ptr", editor.Choice.Hwnd, "Ptr", info, "Int")
        return false
    listHandle := NumGet(info, 40 + A_PtrSize * 2, "Ptr")
    if !listHandle
        return false
    if editor.HasOwnProp("ScrollBars")
    {
        editor.ScrollTexture := NativeListScrollLoadTexture()
        for index, bar in editor.ScrollBars
            for part in ["Up", "Track", "Down"]
                entries.Push([bar.%part%.Hwnd, "gold-" part, index])
    }
    editor.SubclassCallback := CallbackCreate(NativeListV2SubclassProc, , 6)
    entries.Push([editor.Choice.Hwnd, "choice", 0], [listHandle, "choice-list", 0])
    for entry in entries
    {
        handle := entry[1]
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", handle, "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "UPtr", 0, "Int")
            return false
        editor.Subclasses.Push(handle)
        subclasses[handle] := {Editor: editor, Role: entry[2]}
        if entry[3]
            subclasses[handle].ListIndex := entry[3]
        if InStr(entry[2], "gold-") = 1
            subclasses[handle].ScrollBar := editor.ScrollBars[entry[3]]
    }
    editor.ParentDrawCallback := CallbackCreate(NativeListV2ParentDrawProc, "Fast", 6)
    if !DllCall("comctl32\SetWindowSubclass", "Ptr", editor.Gui.Hwnd,
        "Ptr", editor.ParentDrawCallback, "UPtr", 0x4C33, "UPtr", 0, "Int")
        return false
    editor.ParentDrawHandle := editor.Gui.Hwnd
    return true
}

NativeListV2DetachControls(editor)
{
    if editor.HasOwnProp("ScrollBars")
        for bar in editor.ScrollBars
            NativeListScrollClose(bar)
    parent := editor.ParentDrawHandle
    if parent && (!DllCall("IsWindow", "Ptr", parent)
        || DllCall("comctl32\RemoveWindowSubclass", "Ptr", parent,
            "Ptr", editor.ParentDrawCallback, "UPtr", 0x4C33, "Int"))
        editor.ParentDrawHandle := 0
    draw := NativeListV2DrawRegistry(), subclasses := NativeListV2SubclassRegistry()
    for handle in editor.DrawHandles
        if draw.Has(handle)
            draw.Delete(handle)
    editor.DrawHandles := []
    retained := []
    for handle in editor.Subclasses
    {
        if subclasses.Has(handle)
            subclasses.Delete(handle)
        if DllCall("IsWindow", "Ptr", handle)
            && !DllCall("comctl32\RemoveWindowSubclass", "Ptr", handle, "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "Int")
            retained.Push(handle)
    }
    editor.Subclasses := retained
    ; Do not free a callback still installed on a live native control.
}

NativeListV2ReleaseCallback(editor)
{
    if !editor.ParentDrawHandle || !DllCall("IsWindow", "Ptr", editor.ParentDrawHandle)
    {
        editor.ParentDrawHandle := 0
        if editor.ParentDrawCallback
            CallbackFree(editor.ParentDrawCallback), editor.ParentDrawCallback := 0
    }
    for handle in editor.Subclasses
        if DllCall("IsWindow", "Ptr", handle)
            return
    editor.Subclasses := []
    if editor.HasOwnProp("ScrollTexture") && IsObject(editor.ScrollTexture)
    {
        DllCall("gdiplus\GdipDisposeImage", "Ptr", editor.ScrollTexture.Image)
        ObjRelease(editor.ScrollTexture.Stream)
        editor.ScrollTexture := 0
    }
    if editor.HasOwnProp("ScrollBars")
        editor.ScrollBars := []
    if editor.SubclassCallback
        CallbackFree(editor.SubclassCallback), editor.SubclassCallback := 0
}

NativeListV2SetItemHeights(editor)
{
    scale := editor.Gui.HasOwnProp("OwnedContentScale") ? editor.Gui.OwnedContentScale : 1
    rowHeight := Max(12, Round(editor.RowHeight * scale)), choiceHeight := Max(12, Round(editor.ChoiceHeight * scale))
    controls := editor.HasOwnProp("ListRows") ? editor.ListRows : [editor.Rows]
    for control in controls
        DllCall("SendMessageW", "Ptr", control.Hwnd, "UInt", 0x01A0, "Ptr", 0, "Ptr", rowHeight)
    DllCall("SendMessageW", "Ptr", editor.Choice.Hwnd, "UInt", 0x0153, "Ptr", 0, "Ptr", choiceHeight)
    DllCall("SendMessageW", "Ptr", editor.Choice.Hwnd, "UInt", 0x0153, "Ptr", -1, "Ptr", choiceHeight)
    if editor.HasOwnProp("ChoiceDropWidth")
        DllCall("SendMessageW", "Ptr", editor.Choice.Hwnd, "UInt", 0x0160, "Ptr", Max(1, Round(editor.ChoiceDropWidth * scale)), "Ptr", 0)
    if editor.HasOwnProp("ScrollBars")
        for bar in editor.ScrollBars
            NativeListScrollSync(bar)
}

; Generic modern-list layout: one list fills the window; two lists share
; columns at wide widths or stack at narrower widths. No package identity.
NativeBalancedCopy(control, copy, width)
{
    if InStr(copy, Chr(10)) || MeasureAccessibleSingleLineText(control, copy).Width <= width
        return copy
    words := StrSplit(copy, " "), lines := [], line := ""
    for word in words
    {
        candidate := line = "" ? word : line " " word
        if line != "" && MeasureAccessibleSingleLineText(control, candidate).Width > width
            lines.Push(line), line := word
        else
            line := candidate
    }
    lines.Push(line)
    if lines.Length > 1 && !InStr(lines[-1], " ")
    {
        prior := lines[-2], split := InStr(prior, " ", , -1)
        if split
        {
            last := SubStr(prior, split + 1) " " lines[-1]
            if MeasureAccessibleSingleLineText(control, last).Width <= width
                lines[-2] := SubStr(prior, 1, split - 1), lines[-1] := last
        }
    }
    result := ""
    for line in lines
        result .= (result = "" ? "" : Chr(10)) line
    return result
}

AddNativeBalancedCopy(popup, x, y, width, copy, centered := true)
{
    control := AddGoldPromptText(popup, "x" x " y" y " w" width " BackgroundTrans +Wrap", copy, centered)
    control.Text := NativeBalancedCopy(control, copy, Max(1, width - 8))
    height := Max(24, MeasureAccessibleWrappedText(control, control.Text, width) + 6)
    control.Move(, , , height)
    return y + height
}

NativeListV2FocusLabels(editor)
{
    caption := editor.Spec.HasOwnProp("Content") ? editor.Spec.Content.FocusCaption : "Focused List"
    for index, label in editor.ListFocus
    {
        copy := editor.ListFocus.Length > 1 && editor.Index = index ? caption : ""
        if label.Text != copy
        {
            if editor.HasOwnProp("FramedControls") && editor.FramedControls
                SetNativeGoldCaption(label, copy)
            else
                label.Text := copy
        }
    }
}

NativeListV2DrawCarets(dc, left, top, right, bottom, foreground)
{
    center := (left + right) // 2, middle := (top + bottom) // 2
    half := Max(2, (right - left - 2) // 2), rise := Max(2, (bottom - top) // 7)
    pen := DllCall("gdi32\CreatePen", "Int", 0, "Int", 1, "UInt", foreground, "Ptr")
    if !pen
        return
    oldPen := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", pen, "Ptr")
    try
    {
        NativeListV2LineDraw(dc, center - half, middle - 2, center, middle - 2 - rise)
        NativeListV2LineDraw(dc, center, middle - 2 - rise, center + half, middle - 2)
        NativeListV2LineDraw(dc, center - half, middle + 2, center, middle + 2 + rise)
        NativeListV2LineDraw(dc, center, middle + 2 + rise, center + half, middle + 2)
    }
    finally
    {
        if oldPen
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldPen)
        DllCall("gdi32\DeleteObject", "Ptr", pen)
    }
}

; Actual screen-coordinate hit testing: blank destination space appends.
NativeListV2DropTarget(editor, point, autoScroll := false)
{
    for index, rows in editor.ListRows
    {
        pt := Buffer(8, 0), rect := Buffer(16, 0)
        NumPut("Int64", point, pt)
        if !DllCall("user32\ScreenToClient", "Ptr", rows.Hwnd, "Ptr", pt)
            || !DllCall("user32\GetClientRect", "Ptr", rows.Hwnd, "Ptr", rect)
            continue
        x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")
        if x < 0 || y < 0 || x >= NumGet(rect, 8, "Int") || y >= NumGet(rect, 12, "Int")
            continue
        count := editor.Lists[index].Length
        if autoScroll && count
        {
            height := NumGet(rect, 12, "Int")
            itemHeight := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int")
            if itemHeight > 0
            {
                topIndex := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Int")
                page := Max(1, Floor(height / itemHeight))
                edge := Max(4, Min(itemHeight // 2, height // 4))
                direction := y < edge ? -1 : (y >= height - edge ? 1 : 0)
                nextTop := Max(0, Min(Max(0, count - page), topIndex + direction))
                if direction && nextTop != topIndex && A_TickCount - editor.DragScrollTick >= 120
                {
                    editor.DragScrollTick := A_TickCount
                    DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x0197, "Ptr", nextTop, "Ptr", 0)
                }
            }
        }
        row := DllCall("comctl32\LBItemFromPt", "Ptr", rows.Hwnd, "Int64", point, "Int", 0, "Int") + 1
        if row >= 1 && row <= count
        {
            itemRect := Buffer(16, 0)
            if DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x0198, "Ptr", row - 1, "Ptr", itemRect, "Int") = -1
                return 0
            mid := (NumGet(itemRect, 4, "Int") + NumGet(itemRect, 12, "Int")) // 2
            return {List: index, Row: row, Insert: row + (y >= mid ? 1 : 0), Blank: false}
        }
        if count
        {
            last := Buffer(16, 0)
            if DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x0198, "Ptr", count - 1, "Ptr", last, "Int") = -1
                || y < NumGet(last, 12, "Int")
                return 0
        }
        return {List: index, Row: count, Insert: count + 1, Blank: true}
    }
    return 0
}

NativeListV2MoveAcross(editor, source, from, expectedId, destination, insertAt)
{
    if source = destination || source < 1 || destination < 1
        || source > editor.Lists.Length || destination > editor.Lists.Length
        return false
    original := editor.Lists[source], target := editor.Lists[destination]
    if from < 1 || from > original.Length || original[from].Id != expectedId
        || insertAt < 1 || insertAt > target.Length + 1 || target.Length >= 100
        return false
    try
    {
        sourceDraft := original.Clone(), targetDraft := target.Clone()
        row := ListV2CloneRows([sourceDraft.RemoveAt(from)])[1], nextId := editor.NextIds[destination]
        for existing in targetDraft
            if existing.Id = row.Id
            {
                if nextId > 999999999
                    return false
                row.Id := nextId
                break
            }
        targetDraft.InsertAt(insertAt, row)
        listsDraft := editor.Lists.Clone()
        listsDraft[source] := sourceDraft, listsDraft[destination] := targetDraft
        ListV2CommandText(999999999, listsDraft)
        nextId := Max(nextId, row.Id + 1)
    }
    catch
        return false
    editor.Lists[source] := sourceDraft, editor.Lists[destination] := targetDraft
    editor.NextIds[destination] := nextId
    return true
}

NativeListV2Drag(editor, handle, notification, lParam)
{
    point := NumGet(lParam, A_PtrSize * 2, "Int64")
    if notification = 1157
    {
        source := 0
        for index, rows in editor.ListRows
            if rows.Hwnd = handle
                source := index
        if !source || !NativeListV2SelectList(editor, source)
            return 0
        hit := NativeListV2DropTarget(editor, point)
        if !IsObject(hit) || hit.List != source || hit.Blank
            return 0
        editor.DragFrom := hit.Row, editor.DragList := source, editor.DragId := editor.Lists[source][hit.Row].Id
        editor.DragScrollTick := A_TickCount
        return 1
    }
    if !editor.DragFrom || !editor.HasOwnProp("DragList") || !editor.DragList
        || editor.ListRows[editor.DragList].Hwnd != handle
        return 0
    source := editor.DragList, from := editor.DragFrom, id := editor.DragId
    if notification = 1158
    {
        hit := NativeListV2DropTarget(editor, point, true)
        if !IsObject(hit)
            return 1
        if hit.List = source
            return hit.Row >= 1 ? 3 : 1
        return editor.Lists[hit.List].Length < 100 ? 3 : 1
    }
    if notification != 1159 && notification != 1160
        return 0
    editor.DragFrom := 0, editor.DragList := 0, editor.DragId := 0
    if notification = 1159
    {
        hit := NativeListV2DropTarget(editor, point)
        if IsObject(hit) && from <= editor.Lists[source].Length && editor.Lists[source][from].Id = id
        {
            if hit.List = source
            {
                ; Preserve the previous same-list reorder behavior.
                if NativeMacroListMove(editor.Lists[source], from, hit.Row)
                    NativeListV2RefreshRows(editor, hit.Row)
                else
                    editor.Rows.Choose(from)
                NativeListV2UpdateActions(editor)
                return 0
            }
            if NativeListV2MoveAcross(editor, source, from, id, hit.List, hit.Insert)
            {
                NativeListV2SelectList(editor, source)
                NativeListV2RefreshRows(editor, Min(from, editor.Lists[source].Length))
                NativeListV2SelectList(editor, hit.List)
                NativeListV2RefreshRows(editor, hit.Insert)
                return 0
            }
        }
    }
    NativeListV2SelectList(editor, source)
    if from <= editor.Lists[source].Length
        editor.Rows.Choose(from)
    NativeListV2UpdateActions(editor)
    return 0
}

NativeGoldScrollFill(dc, left, top, right, bottom, color)
{
    if right <= left || bottom <= top
        return
    rect := NativeListV2Rect(left, top, right, bottom)
    brush := DllCall("gdi32\CreateSolidBrush", "UInt", color, "Ptr")
    if brush
    {
        DllCall("user32\FillRect", "Ptr", dc, "Ptr", rect, "Ptr", brush)
        DllCall("gdi32\DeleteObject", "Ptr", brush)
    }
}

; The Game Chat renderer is WinForms in a different process. Use its exact
; pinned artwork and geometry, and the existing AHK release-note scrollbar
; mouse-wheel, track jump and capture/drag handlers. No Windows bar underneath.
NativeListScrollTextureText()
{
    return "iVBORw0KGgoAAAANSUhEUgAAABQAAADUBAMAAABuTx6KAAAAMFBMVEXKtYKllGuNflt8a0tZSjNAOCkwJRgfGRMYFBASEQ8RDgwPDQsODAoNCwkMCgkJCAczH5RcAAAEpElEQVR42m2Vz24mVxHFf1W+WVpd1SZkEZHp/myZrT0THiBKsk8kBI8wLwQvAYIVCyQ2QQoL0GRsKZtI2P21R8kCKelbDUIChLtY3M+xF+xKpVt/zqlzq2Sy7XVd368XIvtffmYA/LDEzZQ4spUS8qJbO+H+XwXRny1Xp8OfPy9k/9N//+adj79CIeO30wqoEdvV8lWQmuR9zWkGBaYgrkEjuApbgmhe314lihEu9q1Y2cjVU7qg7MDpVoWyirwcXv3z8nefFyP/ANz8jRL56gbp1u28RD9mGCZejj8+nQHkReGk/8H77x11YYUYBUUsSr15BWKyvVWO/vJHQ7o1z8uKG2CblpTTAeD+m5LIR5WTD3/xpXqaOL2lqBDhtgAFEM81SO1gt7OcQQOSEUAJtjsjamiF7vYfhqOjwTKPHaYC5GtfW5jadjeAIoQtVwgKpNuWoJFsbyzWRAOGRToINbCEwLSCsLJEKJDAgum9yAyWgkqayCCeUpQI38VKqpMZunsOai3O2twgwNA58JxqZJSEStY30uZGRmLlXgiquFBOAGMhKEMSAImOgglkAzRgSKt2kTSiUpxAsikqEZpKIOgbO5AYptfCDOBoa1EAHdJT2KJKAe4MbkGDmmokqQDhlm1uSc9hhD7XXgkFGajri6QAA1VxU4OTju+uW79qsAdFMp4Hm1ACbDPy0GR/IRYoSawjnqhBVu30AKgKceB3WccwNAR5tt8diynpS0xvLqs0bBk9KFQnb6WhmHvL2dCAex2zgoIMgUWEWtBnL1uigyEuY4ppSAY4gs6NM2+sZxqSFBMsWBYokN5o1YCQ9IP69mSQaAdLCE7oJQx7wzE1GAk5wJQOAysI2J6/OzqnBBZZ0RnDMkE0CGJ1b9i6OQOjtGlXhaZqywzUIjGoGSrG3c5BTIFldQDdw/aFmIAeI0Ne2WLoC0nPabUVvQRhm2mAMCqJzoCQQuh8+AWYduDevAMwGoGVERHpZYMCVmVkRRTCADvojNVoMxY2aWbiw2GaEJKSoSCgY7R/gcXuGFM8r1jejE6hMpnVi9rWSlgeBPMMMgStsKu7rKCZeBdJogSzrcwRmkYF2zDtYbrLHkJXsMAdKyGQzuCUCq5igHbpq1W8io4RwAKoW1aI2bIA1aWrgc6QNWMCncFqVjIUsJzZgT4DqBUxHZFLSwlDgaORChSEvj+7PfsTBbaXAMcU+O+vAfmUEpkVkHpYTACh0RYMoEG7XpiGNEtQ2nohRbvv43R8sPIxGU/NeCxh8eg9VMCUxxL1McwfqvH0QfyfvE86Q/MBRTxNth3KGSp+SGbaP0HxiG14aPegXYAs7ZMj9nUJjj5CUqCQXxiespwXTsYE4aSX279e7QHkTG6kLpFxNoTO/e55rjaFya+26y4A3i7x+88e7qbX7++m+lsPd3NFdsM+9D9fFstumra7/l0psG6R+/Xd1HYj9t5EMGblBLQil4SegmZwaex2NdThxOg/cdSNMvantLsZH2hPy7Dp8/euo8noxy8v5WtKzW9/DnBPMaZbHMnz8qOfvN3YOZfvXnv4Nq1nF7o+q8sUkhP6+shJzLv1fz0bX3/jI3z6AAAAAElFTkSuQmCC"
}

NativeListScrollLoadTexture()
{
    encoded := NativeListScrollTextureText(), size := 0
    if !DllCall("crypt32\CryptStringToBinaryW", "WStr", encoded, "UInt", 0, "UInt", 1,
        "Ptr", 0, "UInt*", &size, "Ptr", 0, "Ptr", 0, "Int") || !size
        throw Error("Could not decode the shared scrollbar artwork.")
    bytes := Buffer(size)
    if !DllCall("crypt32\CryptStringToBinaryW", "WStr", encoded, "UInt", 0, "UInt", 1,
        "Ptr", bytes, "UInt*", &size, "Ptr", 0, "Ptr", 0, "Int")
        throw Error("Could not decode the shared scrollbar artwork.")
    stream := DllCall("shlwapi\SHCreateMemStream", "Ptr", bytes, "UInt", size, "Ptr")
    if !stream
        throw Error("Could not open the shared scrollbar artwork.")
    image := 0, width := 0, height := 0
    try
    {
        if DllCall("gdiplus\GdipCreateBitmapFromStream", "Ptr", stream, "Ptr*", &image)
            || DllCall("gdiplus\GdipGetImageWidth", "Ptr", image, "UInt*", &width)
            || DllCall("gdiplus\GdipGetImageHeight", "Ptr", image, "UInt*", &height)
            || !width || height < 54
            throw Error("Invalid shared scrollbar artwork.")
        return {Stream: stream, Image: image, Width: width, Height: height}
    }
    catch
    {
        if image
            DllCall("gdiplus\GdipDisposeImage", "Ptr", image)
        ObjRelease(stream)
        throw
    }
}

NativeListScrollCreate(editor, rows, x, y, height)
{
    popup := editor.Gui
    ; The invisible fixed bounds control participates in the existing DPI
    ; scaler; actual visible parts occupy the same lane only on overflow.
    lane := popup.Add("Text", "x" x " y" y " w20 h" height " Hidden", "")
    parts := []
    Loop 3
        parts.Push(popup.Add("Text", "x" x " y" y " w20 h20 +0x100 Hidden Background000000", ""))
    ; The thumb is geometry only. The track owns its pixels and input.
    ; Retain a hidden HWND for the shared screen-coordinate drag helper.
    parts.Push(popup.Add("Text", "x" x " y" y " w20 h20 Hidden", ""))
    bar := {Editor: editor, Rows: rows, Lane: lane, Up: parts[1], Track: parts[2], Down: parts[3], Thumb: parts[4],
        Page: {Closed: false, Offset: 1, MaxOffset: 1, VisibleRows: 1, Total: 0},
        Drag: {Active: false, StartY: 0, StartOffset: 1, Timer: 0, PanelHwnd: popup.Hwnd}, Syncing: false}
    bar.Refresh := NativeListScrollApply.Bind(bar)
    return bar
}

NativeListScrollClose(bar)
{
    bar.Page.Closed := true
    if bar.Drag.Active
    {
        bar.Drag.Active := false
        if IsObject(bar.Drag.Timer)
            SetTimer(bar.Drag.Timer, 0)
        if DllCall("user32\GetCapture", "Ptr") = bar.Drag.PanelHwnd
            DllCall("user32\ReleaseCapture")
    }
    bar.Drag.Timer := 0, bar.Refresh := 0
}

NativeListScrollApply(bar, *)
{
    if bar.Page.Closed || bar.Editor.Closed || bar.Syncing || !DllCall("IsWindow", "Ptr", bar.Rows.Hwnd)
        return
    page := bar.Page
    page.Offset := Max(1, Min(page.MaxOffset, page.Offset))
    if bar.HasOwnProp("ApplyViewport")
    {
        bar.ApplyViewport.Call(page.Offset)
        NativeListScrollSync(bar)
        return
    }
    DllCall("SendMessageW", "Ptr", bar.Rows.Hwnd, "UInt", 0x0197, "Ptr", page.Offset - 1, "Ptr", 0)
    NativeListScrollSync(bar)
}

NativeListScrollSync(bar)
{
    if bar.Page.Closed || bar.Editor.Closed || bar.Syncing || !DllCall("IsWindow", "Ptr", bar.Rows.Hwnd)
        return
    bar.Syncing := true
    try
    {
        if bar.HasOwnProp("SyncViewport")
        {
            bar.SyncViewport.Call(bar.Page)
            NativeListScrollLayout(bar)
            return
        }
        rows := bar.Rows, page := bar.Page
        ; The ListBox never owns a visible vertical scrollbar. Keep native
        ; row selection/top-index handling; the separate control scrolls it.
        if DllCall("user32\GetWindowLongW", "Ptr", rows.Hwnd, "Int", -16, "Int") & 0x200000
            DllCall("user32\ShowScrollBar", "Ptr", rows.Hwnd, "Int", 1, "Int", 0)
        rows.GetPos(&rx, &ry, &rw, &rh)
        bar.Lane.GetPos(&x, &y, &w, &h)
        client := Buffer(16, 0)
        DllCall("user32\GetClientRect", "Ptr", rows.Hwnd, "Ptr", client)
        itemH := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x01A1, "Ptr", 0, "Ptr", 0, "Int")
        count := DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x018B, "Ptr", 0, "Ptr", 0, "Int")
        page.Total := Max(0, count), page.VisibleRows := Max(1, Floor(NumGet(client, 12, "Int") / Max(1, itemH)))
        page.MaxOffset := Max(1, page.Total - page.VisibleRows + 1)
        page.Offset := Max(1, Min(page.MaxOffset, 1 + DllCall("SendMessageW", "Ptr", rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Int")))
        MoveMacroTextIfChanged(rows, rx, ry, x - rx + (page.MaxOffset > 1 ? 0 : w), rh)
        NativeListScrollLayout(bar)
    }
    finally
        bar.Syncing := false
}

; Shared artwork and geometry for native ListBox and recycled row viewports.
NativeListScrollLayout(bar)
{
    page := bar.Page
    bar.Lane.GetPos(&x, &y, &w, &h)
    if page.MaxOffset <= 1
    {
        for part in ["Up", "Track", "Down"]
            if bar.%part%.Visible
                bar.%part%.Visible := false
        return
    }
    ; The same dimensions and scroll ratio as Game Chat's
    ; PaintGoldScrollbar / GoldScrollbarThumbY (20 wide, 27px caps).
    cap := Min(Max(1, Round(w * 27 / 20)), Max(1, (h - 1) // 2))
    trackH := Max(1, h - cap * 2)
    thumbH := Min(trackH, Max(Min(w, trackH), Floor(trackH * Min(page.Total, page.VisibleRows) / Max(1, page.Total))))
    thumbY := y + cap + Floor((trackH - thumbH) * (page.Offset - 1) / Max(1, page.MaxOffset - 1))
    MoveMacroTextIfChanged(bar.Up, x, y, w, cap)
    MoveMacroTextIfChanged(bar.Track, x, y + cap, w, trackH)
    MoveMacroTextIfChanged(bar.Down, x, y + h - cap, w, cap)
    MoveMacroTextIfChanged(bar.Thumb, x + Round(w * 5 / 20), thumbY, Max(1, Round(w * 10 / 20)), thumbH)
    for part in ["Up", "Track", "Down"]
        if !bar.%part%.Visible
            bar.%part%.Visible := true
    ; A single buffered track paint includes the thumb. Do not expose
    ; an overlapping sibling window or change the prompt's z-order.
    DllCall("user32\InvalidateRect", "Ptr", bar.Track.Hwnd, "Ptr", 0, "Int", 0)
}

NativeListScrollMessage(entry, handle, message, wParam, lParam)
{
    bar := entry.ScrollBar, editor := bar.Editor
    part := SubStr(entry.Role, 6)
    if message = 0x0014
        return {Value: 1}
    if message = 0x000F || message = 0x0318
    {
        if message = 0x0318
            NativeListScrollPaint(bar, part, handle, wParam)
        else
        {
            paint := Buffer(A_PtrSize = 8 ? 72 : 64, 0)
            dc := DllCall("user32\BeginPaint", "Ptr", handle, "Ptr", paint, "Ptr")
            try NativeListScrollPaint(bar, part, handle, dc)
            finally DllCall("user32\EndPaint", "Ptr", handle, "Ptr", paint)
        }
        return {Value: 0}
    }
    if editor.Closed || editor.Busy || IsObject(editor.Child) || bar.Page.Closed
        return 0
    if message = 0x020A
    {
        NativeListScrollSync(bar)
        result := UpdateNotesMouseWheel(bar.Lane.Hwnd, bar.Page, bar.Refresh, wParam, lParam, message, handle)
        if Type(result) = "Integer"
            return {Value: result}
    }
    if message = 0x0201
    {
        NativeListScrollSync(bar)
        if part = "Up" || part = "Down"
        {
            step := bar.HasOwnProp("ArrowStep") ? bar.ArrowStep : 3
            bar.Page.Offset += part = "Up" ? -step : step
            NativeListScrollApply(bar)
        }
        else
        {
            ; Reuse the release-note scrollbar's proven capture and timer.
            StartUpdateNotesDrag(bar.Drag.PanelHwnd, bar.Thumb.Hwnd, bar.Track.Hwnd, bar.Drag,
                bar.Page, bar.Refresh, wParam, lParam, message, handle)
            if bar.Drag.Active && bar.HasOwnProp("PollDrag") && bar.PollDrag
                SetTimer(bar.Drag.Timer, 0)
            if !bar.Drag.Active
                JumpMissedUpdateList(bar.Page, bar.Track, bar.Refresh)
        }
        return {Value: 0}
    }
    return 0
}

NativeListScrollPaint(bar, part, handle, target)
{
    if !target || !bar.Editor.HasOwnProp("ScrollTexture") || !IsObject(bar.Editor.ScrollTexture)
        return
    bounds := Buffer(16, 0)
    if !DllCall("user32\GetClientRect", "Ptr", handle, "Ptr", bounds)
        return
    w := NumGet(bounds, 8, "Int"), h := NumGet(bounds, 12, "Int")
    if w < 1 || h < 1
        return
    dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", target, "Ptr")
    if !dc
        return
    bitmap := 0, oldBitmap := 0, graphics := 0
    try
    {
        bitmap := DllCall("gdi32\CreateCompatibleBitmap", "Ptr", target, "Int", w, "Int", h, "Ptr")
        if !bitmap
            return
        oldBitmap := DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", bitmap, "Ptr")
        ; GameChatWindow.Surface.cs PaintGoldScrollbar: exact artwork caps
        ; and the same recessed track, gold edge and parchment thumb colors.
        NativeGoldScrollFill(dc, 0, 0, w, h, 0x000000)
        if part = "Up" || part = "Down"
        {
            image := bar.Editor.ScrollTexture
            if !DllCall("gdiplus\GdipCreateFromHDC", "Ptr", dc, "Ptr*", &graphics)
            {
                DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", graphics, "Int", 5)
                DllCall("gdiplus\GdipDrawImageRectRectI", "Ptr", graphics, "Ptr", image.Image,
                    "Int", 0, "Int", 0, "Int", w, "Int", h, "Int", 0,
                    "Int", part = "Up" ? 0 : image.Height - 27, "Int", image.Width, "Int", 27,
                    "Int", 2, "Ptr", 0, "Ptr", 0, "Ptr", 0)
                DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics), graphics := 0
            }
        }
        else if part = "Track"
        {
            edge := Max(1, Round(w * 2 / 20)), inner := Max(edge + 1, Round(w * 4 / 20))
            NativeGoldScrollFill(dc, edge, 0, w - edge, h, 0x366580)
            NativeGoldScrollFill(dc, edge + 1, 1, w - edge - 1, h - 1, 0x070A0C)
            NativeGoldScrollFill(dc, inner, 2, w - inner, h - 2, 0x192A35)
            NativeGoldScrollFill(dc, inner + 1, 3, w - inner - 1, h - 3, 0x070A0C)
            bar.Track.GetPos(&tx, &ty)
            bar.Thumb.GetPos(&mx, &my, &mw, &mh)
            left := Max(0, mx - tx), top := Max(0, my - ty)
            right := Min(w, mx - tx + mw), bottom := Min(h, my - ty + mh)
            if right > left && bottom > top
            {
                NativeGoldScrollFill(dc, left, top, right, bottom, 0x6FA6BC)
                NativeGoldScrollFill(dc, left, top, right, top + 1, 0x97CBDF)
                NativeGoldScrollFill(dc, left, top, left + 1, bottom, 0x97CBDF)
                NativeGoldScrollFill(dc, right - 1, top + 1, right, bottom, 0x284557)
                NativeGoldScrollFill(dc, left + 1, bottom - 1, right, bottom, 0x284557)
            }
        }
        DllCall("gdi32\BitBlt", "Ptr", target, "Int", 0, "Int", 0, "Int", w, "Int", h,
            "Ptr", dc, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
    }
    finally
    {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        if oldBitmap && oldBitmap != -1
            DllCall("gdi32\SelectObject", "Ptr", dc, "Ptr", oldBitmap)
        if bitmap
            DllCall("gdi32\DeleteObject", "Ptr", bitmap)
        DllCall("gdi32\DeleteDC", "Ptr", dc)
    }
}

NativeListV2LayoutPlan(count, width)
{
    columns := count = 2 && width >= 800 ? 2 : 1
    rows := count = 2 && columns = 1 ? 4 : 7
    return {Columns: columns, VisibleRows: rows, Width: Floor((width - (columns - 1) * 16) / columns)}
}

NativeListV2BuildLists(editor, y, width)
{
    popup := editor.Gui, spec := editor.Spec
    parchment := spec.HasOwnProp("TrainerParchment") && spec.TrainerParchment
    plan := NativeListV2LayoutPlan(spec.Names.Length, width)
    if spec.HasOwnProp("Content")
    {
        content := spec.Content
        columns := spec.Names.Length = 2 && width >= content.ColumnThreshold ? 2 : 1
        rows := spec.Names.Length = 2 && columns = 1 ? content.NarrowRows : content.WideRows
        plan := {Columns: columns, VisibleRows: rows, Width: Floor((width - (columns - 1) * 16) / columns)}
    }
    editor.ListRows := [], editor.ListLabels := [], editor.ListHeadings := [], editor.ListFocus := [], editor.ScrollBars := []
    headingH := 24
    SetAccessibleTextFont(popup, parchment ? "s11 Bold c241408" : "s11 Bold cC5A45C", LauncherThemeFont())
    for index, caption in spec.Names
    {
        title := AddGoldPromptText(popup, "x28 y" y " w" plan.Width " BackgroundTrans +Wrap", caption, true)
        headingH := Max(headingH, MeasureAccessibleWrappedText(title, caption, plan.Width) + 6)
        editor.ListHeadings.Push(title)
    }
    ; Optional package-supplied explanatory copy uses measured wrapping.
    ; Reserve equal space for both headings so side-by-side lists align.
    editor.ListDescriptionControls := [], descriptionH := 0
    SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
    for index, caption in spec.Names
    {
        copy := spec.HasOwnProp("ListDescriptions") ? spec.ListDescriptions[index] : ""
        if copy = ""
        {
            editor.ListDescriptionControls.Push(0)
            continue
        }
        control := AddGoldPromptText(popup, "x28 y" y " w" plan.Width " BackgroundTrans +Wrap", copy)
        control.Text := NativeBalancedCopy(control, copy, Max(1, plan.Width - 8))
        descriptionH := Max(descriptionH, MeasureAccessibleWrappedText(control, control.Text, plan.Width) + 6)
        editor.ListDescriptionControls.Push(control)
    }
    descriptionSpace := descriptionH ? descriptionH + 4 : 0
    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
    for index, caption in spec.Names
    {
        rows := popup.Add("ListBox", "x28 y" y " w" plan.Width " h210 +0x0010 +0x0040 +0x0100 -0x200000 -0x100000 Background241C12 cEDE1C9", [])
        editor.ListRows.Push(rows), editor.ListLabels.Push([])
    }
    editor.RowHeight := Max(26, MeasureAccessibleSingleLineText(editor.ListRows[1], "Ag").Height + 10)
    rowH := editor.RowHeight * plan.VisibleRows + 4
    SetAccessibleTextFont(popup, parchment ? "s10 Norm c513419" : "s10 Norm cC5A45C", LauncherThemeFont())
    focusCaption := spec.HasOwnProp("Content") ? spec.Content.FocusCaption : "Focused List"
    framed := editor.HasOwnProp("FramedControls") && editor.FramedControls
    focusH := 24
    for rows in editor.ListRows
    {
        focus := AddGoldPromptText(popup, "x28 y" y " w" plan.Width
            (framed && !parchment ? " Background171008 +Wrap" : " BackgroundTrans +Wrap"), focusCaption, true)
        if parchment
            PrepareTrainerParchmentCaption(focus, popup)
        else if framed
            PrepareNativeGoldCaption(focus)
        focusH := Max(focusH, MeasureAccessibleWrappedText(focus, focusCaption, plan.Width) + 6)
        editor.ListFocus.Push(focus)
    }
    blockH := headingH + 4 + descriptionSpace + rowH + 4 + focusH + 10
    for index, rows in editor.ListRows
    {
        x := 28 + Mod(index - 1, plan.Columns) * (plan.Width + 16)
        top := y + ((index - 1) // plan.Columns) * blockH
        editor.ListHeadings[index].Move(x, top, plan.Width, headingH)
        descriptionControl := editor.ListDescriptionControls[index]
        if IsObject(descriptionControl)
            descriptionControl.Move(x, top + headingH + 4, plan.Width, descriptionH)
        rowTop := top + headingH + 4 + descriptionSpace
        rows.Move(x, rowTop, plan.Width, rowH)
        editor.ScrollBars.Push(NativeListScrollCreate(editor, rows, x + plan.Width - 20, rowTop, rowH))
        editor.ListFocus[index].Move(x, rowTop + rowH + 4, plan.Width, focusH)
    }
    y += Ceil(spec.Names.Length / plan.Columns) * blockH
    editor.Rows := editor.ListRows[1]
    NativeListV2FocusLabels(editor)
    return y
}

NativeListV2SelectList(editor, index)
{
    if !editor.HasOwnProp("ListRows") || editor.Closed || editor.Busy || IsObject(editor.Child)
        || index < 1 || index > editor.ListRows.Length || (editor.DragFrom && index != editor.Index)
        return false
    if editor.Index != index
    {
        previous := editor.Rows
        editor.Index := index, editor.Rows := editor.ListRows[index], editor.RowLabels := editor.ListLabels[index]
        editor.IconPressed := 0
        NativeListV2FocusLabels(editor)
        DllCall("user32\InvalidateRect", "Ptr", previous.Hwnd, "Ptr", 0, "Int", 1)
        DllCall("user32\InvalidateRect", "Ptr", editor.Rows.Hwnd, "Ptr", 0, "Int", 1)
    }
    NativeListV2UpdateActions(editor)
    return true
}

NativeListV2SelectionAt(editor, index, *)
{
    NativeListV2SelectList(editor, index)
}

NativeListV2RefreshAll(editor)
{
    if !editor.HasOwnProp("ListRows")
        return NativeListV2RefreshRows(editor, 1)
    active := editor.Index
    for index, rows in editor.ListRows
    {
        editor.Index := index, editor.Rows := rows
        NativeListV2RefreshRows(editor, rows.Value ? rows.Value : 1)
    }
    editor.Index := active, editor.Rows := editor.ListRows[active], editor.RowLabels := editor.ListLabels[active]
    NativeListV2FocusLabels(editor)
    NativeListV2UpdateActions(editor)
}

; Use the actual owner panel's native dimensions, normalized back to
; logical units before the usual modal DPI/fit scaling is applied.
NativeListV2ParentMetrics(parent)
{
    metrics := {ButtonWidth: 196, ButtonHeight: 44, InputWidth: 312, InputHeight: 34}
    if parent.HasOwnProp("Spec")
    {
        ownerSpec := parent.Spec
        if ownerSpec.HasOwnProp("WindowWidth")
            metrics.InputWidth := Max(1, (ownerSpec.WindowWidth - 56) - ((ownerSpec.WindowWidth - 56) // 2))
        if ownerSpec.HasOwnProp("ButtonWidth") && ownerSpec.ButtonLayout != "fill"
            metrics.ButtonWidth := ownerSpec.ButtonWidth
        if ownerSpec.HasOwnProp("ButtonHeight")
            metrics.ButtonHeight := ownerSpec.ButtonHeight
    }
    scale := parent.HasOwnProp("Gui") && parent.Gui.HasOwnProp("OwnedContentScale")
        ? parent.Gui.OwnedContentScale : 1.0
    if parent.HasOwnProp("Actions") && parent.Actions.Length
    {
        parent.Actions[1].GetPos(, , &w, &h)
        metrics.ButtonWidth := Max(1, Round(w / scale)), metrics.ButtonHeight := Max(1, Round(h / scale))
    }
    if parent.HasOwnProp("Spec") && parent.HasOwnProp("Edits")
    {
        for field in parent.Spec.Fields
        {
            if field.Kind != "text" || field.HasOwnProp("ListEditorField") || !parent.Edits.Has(field.Id)
                continue
            reference := parent.Edits[field.Id]
            reference.GetPos(, , &w, &h)
            if w <= 1 || h <= 1
                continue
            if reference.HasOwnProp("NativeMacroSuffixControl")
            {
                reference.GetPos(, &editY)
                reference.NativeMacroSuffixControl.GetPos(, &suffixY, &suffixW, &suffixH)
                if editY = suffixY
                    w += suffixW, h := Max(h, suffixH)
                else
                    continue
            }
            metrics.InputWidth := Max(1, Round(w / scale)), metrics.InputHeight := Max(34, Round(h / scale))
            break
        }
    }
    return metrics
}

; Optional framed composition: native controls retain their normal command
; bindings and keyboard behavior. Only contiguous choice/actions/field
; blocks participate, leaving other package-defined compositions unchanged.
NativeListV2UseControlsFrame(spec, composition)
{
    if !spec.HasOwnProp("Content") || !spec.Content.HasOwnProp("ControlsHeading")
        || spec.Content.ControlsHeading = "" || !spec.HasOwnProp("BoundField")
        || spec.Names.Length != 2 || spec.Content.Actions.Length != 2
        return false
    order := composition.ListOrder
    Loop Max(0, order.Length - 2)
        if order[A_Index] = "choice" && order[A_Index + 1] = "actions" && order[A_Index + 2] = "field"
            return true
    return false
}

NativeListV2GoldLine(popup, x, y, width, height)
{
    if width > 0 && height > 0
        popup.Add("Text", "x" x " y" y " w" width " h" height
            (popup.HasOwnProp("TrainerPaper") ? " Background79532A" : " BackgroundC5A45C"), "")
}

NativeListV2ChamferFrame(popup, x, y, width, height, gapLeft := 0, gapRight := 0)
{
    cut := 8, rim := 2, right := x + width, bottom := y + height
    if gapRight > gapLeft
    {
        NativeListV2GoldLine(popup, x + cut, y, gapLeft - x - cut, rim)
        NativeListV2GoldLine(popup, gapRight, y, right - cut - gapRight, rim)
    }
    else
        NativeListV2GoldLine(popup, x + cut, y, width - 2 * cut, rim)
    NativeListV2GoldLine(popup, x + cut, bottom - rim, width - 2 * cut, rim)
    NativeListV2GoldLine(popup, x, y + cut, rim, height - 2 * cut)
    NativeListV2GoldLine(popup, right - rim, y + cut, rim, height - 2 * cut)
    Loop 4
    {
        d := (A_Index - 1) * rim
        NativeListV2GoldLine(popup, x + cut - rim - d, y + d, rim, rim)
        NativeListV2GoldLine(popup, right - cut + d, y + d, rim, rim)
        NativeListV2GoldLine(popup, x + cut - rim - d, bottom - rim - d, rim, rim)
        NativeListV2GoldLine(popup, right - cut + d, bottom - rim - d, rim, rim)
    }
}

NativeListV2OpenControlsFrame(editor, y, width)
{
    popup := editor.Gui
    parchment := popup.HasOwnProp("TrainerPaper")
    SetAccessibleTextFont(popup, parchment ? "s13 Bold c241408" : "s13 Bold cC5A45C", LauncherThemeFont())
    heading := AddGoldPromptText(popup, "x28 y" y " w" width
        (parchment ? " BackgroundTrans +Wrap" : " Background171008 +Wrap"), editor.Spec.Content.ControlsHeading, true)
    headingW := Min(width - 32, Max(160, MeasureAccessibleSingleLineText(heading, heading.Text).Width + 48))
    headingH := Max(36, MeasureAccessibleWrappedText(heading, heading.Text, headingW - 16) + 12)
    headingX := 28 + (width - headingW) // 2
    heading.Move(headingX + 8, y + 6, headingW - 16, headingH - 12)
    editor.ControlFrame := {X: 28, Y: y + headingH // 2, Width: width,
        HeadingX: headingX, HeadingY: y, HeadingW: headingW, HeadingH: headingH, Heading: heading}
    return y + headingH + 16
}

; Measure each caption separately, then use the full inner row. The
; dropdown keeps its expanded width for longer option captions.
NativeListV2ControlsRowPlan(width, choice, first, second)
{
    gap := 18, inner := width - 32, available := inner - 2 * gap
    choiceMin := Min(choice, 220)
    if available < choiceMin + first + second
        return 0
    choiceW := Min(Max(choiceMin, Floor(available * 0.35)), available - first - second)
    ; Divide the remaining button lane proportionally to measured captions.
    ; A shorter second caption no longer receives the largest button.
    buttonSpace := available - choiceW
    firstW := Min(Max(first, Round(buttonSpace * first / Max(1, first + second))), buttonSpace - second)
    return {X: 44, Choice: choiceW, First: firstW, Second: available - choiceW - firstW, Gap: gap}
}

NativeListV2FramedActions(editor, y, width, metrics)
{
    popup := editor.Gui, definitions := editor.Spec.Content.Actions
    nextY := AddNativeListV2Buttons(popup, editor, definitions, y, width - 32, metrics, "center")
    first := editor.Buttons[definitions[1][1]], second := editor.Buttons[definitions[2][1]]
    editor.Choice.GetPos(, &choiceY, &choiceW, &choiceH)
    first.GetPos(&firstX), second.GetPos(&secondX)
    minFirst := MeasureAccessibleSingleLineText(first, first.Text).Width + 20
    minSecond := MeasureAccessibleSingleLineText(second, second.Text).Width + 20
    plan := NativeListV2ControlsRowPlan(width, choiceW, minFirst, minSecond)
    editor.ChoiceDropWidth := choiceW
    if IsObject(plan)
    {
        height := Max(choiceH, metrics.ButtonHeight,
            MeasureAccessibleSingleLineText(first, first.Text).Height + 12,
            MeasureAccessibleSingleLineText(second, second.Text).Height + 12)
        editor.Choice.Move(plan.X, choiceY + (height - choiceH) // 2, plan.Choice)
        MoveStyledButton(first, plan.X + plan.Choice + plan.Gap, choiceY, plan.First, height)
        MoveStyledButton(second, plan.X + plan.Choice + plan.Gap + plan.First + plan.Gap, choiceY, plan.Second, height)
        editor.ControlsInline := true
        return choiceY + height + 8
    }
    ; At narrow widths the measured centered buttons may occupy two rows.
    ; Preserve the same visual frame and do not clip longer accessibility text.
    first.GetPos(, &fy, &fw, &fh), second.GetPos(, &sy, &sw, &sh)
    MoveStyledButton(first, firstX + 16, fy, fw, fh)
    MoveStyledButton(second, secondX + 16, sy, sw, sh)
    choiceW := Min(choiceW, width - 32)
    editor.Choice.Move(28 + (width - choiceW) // 2, choiceY, choiceW)
    editor.ControlsInline := false
    return nextY
}

NativeListV2ControlsDivider(editor, y, width)
{
    popup := editor.Gui, center := 28 + width // 2, diamond := 18
    if popup.HasOwnProp("TrainerPaper")
        return y + 8 ; the approved parchment uses a simple paper outline
    SetAccessibleTextFont(popup, "s13 Norm cC5A45C", LauncherThemeFont())
    ornament := AddGoldPromptText(popup, "x" (center - diamond) " y" y " w" (2 * diamond) " Background171008", Chr(0x25C6), true)
    h := Max(24, MeasureAccessibleWrappedText(ornament, ornament.Text, 2 * diamond) + 2)
    ornament.Move(, , , h)
    NativeListV2GoldLine(popup, 58, y + h // 2, center - diamond - 58, 2)
    NativeListV2GoldLine(popup, center + diamond, y + h // 2, 28 + width - 30 - center - diamond, 2)
    return y + h + 8
}

NativeListV2CloseControlsFrame(editor, y)
{
    frame := editor.ControlFrame, popup := editor.Gui
    frame.Height := y + 8 - frame.Y
    NativeListV2ChamferFrame(popup, frame.X, frame.Y, frame.Width, frame.Height,
        frame.HeadingX, frame.HeadingX + frame.HeadingW)
    if !popup.HasOwnProp("TrainerPaper")
        NativeListV2ChamferFrame(popup, frame.HeadingX, frame.HeadingY, frame.HeadingW, frame.HeadingH)
    return frame.Y + frame.Height + 8
}

NativeListV2CenterLowerContent(spec)
{
    return spec.HasOwnProp("Content") && spec.Content.HasOwnProp("ContentAlignment")
        && spec.Content.ContentAlignment = "center"
}

NativeListV2BoundField(editor, parent, field, y, width, metrics)
{
    popup := editor.Gui
    parchment := editor.Spec.HasOwnProp("TrainerParchment") && editor.Spec.TrainerParchment
    if !parent.HasOwnProp("Edits") || !parent.Edits.Has(field.Id)
        throw Error("List editor field is unavailable")
    ; Use the same label/font and themed edit/suffix helpers as the main
    ; panel. The label's width never determines the input's height.
    SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
    framed := editor.HasOwnProp("FramedControls") && editor.FramedControls
    origin := framed ? 44 : 28
    if framed
        width -= 32
    label := AddGoldPromptText(popup, "x" origin " y" y " w" width " BackgroundTrans +Wrap", field.Label)
    labelExtent := MeasureAccessibleSingleLineText(label, field.Label)
    labelWidth := framed ? labelExtent.Width + 12 : Max(metrics.InputWidth - 12, labelExtent.Width + 12)
    inputWidth := framed ? Min(width, metrics.InputWidth, Max(180, Round(width * 0.29))) : Min(width, metrics.InputWidth)
    gap := framed ? 24 : 12
    centered := NativeListV2CenterLowerContent(editor.Spec)
    stacked := labelWidth + gap + inputWidth > width
    if stacked && labelExtent.Width + 12 + gap + inputWidth <= width
    {
        labelWidth := labelExtent.Width + 12
        stacked := false
    }
    labelX := origin
    if stacked
    {
        label.Text := NativeBalancedCopy(label, field.Label, Max(1, width - 8))
        labelH := Max(labelExtent.Height + 6, MeasureAccessibleWrappedText(label, label.Text, width) + 6)
        if centered
            label.Opt("+Center")
        label.Move(origin, y, width, labelH)
        inputX := centered ? origin + (width - inputWidth) // 2 : origin
        inputY := y + labelH + 4
    }
    else
    {
        if centered
            labelX += (width - labelWidth - gap - inputWidth) // 2
        inputX := labelX + labelWidth + gap, inputY := y
    }
    editor.BoundEdit := AddNativeMacroPanelEdit(popup, inputY, metrics.InputHeight, false, inputWidth * 2)
    editor.BoundEdit.Move(inputX, inputY, inputWidth)
    editor.BoundEdit.Value := parent.Edits[field.Id].Value
    if field.Suffix != ""
        height := AddNativeMacroFieldSuffix(popup, editor.BoundEdit, field.Suffix)
    else
        editor.BoundEdit.GetPos(, , , &height)
    if !stacked
    {
        ; Center the single-line label against the actual input, including
        ; the suffix's measured height, without expanding either control.
        editor.BoundEdit.GetPos(, , , &editHeight)
        labelH := labelExtent.Height + 4
        label.Move(labelX, inputY + Max(0, (editHeight - labelH) // 2), labelWidth, labelH)
    }
    y := inputY + height + 8
    if field.HasOwnProp("Description") && field.Description != ""
    {
        SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
        if framed
            y := AddNativeBalancedCopy(popup, origin, y, width, field.Description, true)
        else if centered
            y := AddNativeBalancedCopy(popup, inputX, y, inputWidth, field.Description, false)
        else
            y := AddNativeBalancedCopy(popup, 28, y, stacked ? width : Min(width, inputX + inputWidth - 28), field.Description, false)
    }
    return y + 8
}

NativeListV2Content(popup, parent, spec, view, width, applyAction := 0, closeAction := 0)
{
    editor := {Version: 2, Gui: popup, Parent: parent, Spec: spec, View: view, Lists: view.Lists,
        Index: 1, Buttons: Map(), Busy: false, Closed: false, Child: 0, DragFrom: 0, DragMessage: 0,
        ApplyAction: applyAction, CloseAction: closeAction,
        DragCallback: 0, ParentWasEnabled: false, ChoiceRows: [], RowLabels: [], LastChoice: 2, Choosing: false,
        Subclasses: [], DrawHandles: [], SubclassCallback: 0, ParentDrawCallback: 0,
        ParentDrawHandle: 0, IconPressed: 0, NextIds: []}
    for rows in editor.Lists
    {
        highest := 0
        for row in rows
            highest := Max(highest, row.Id)
        editor.NextIds.Push(highest + 1)
    }
    parchment := spec.HasOwnProp("TrainerParchment") && spec.TrainerParchment
    y := parchment ? popup.TrainerPaper.BodyTop : 18
    composition := NativeListV2Composition(spec)
    editor.RowActions := composition.RowActions
    editor.FramedControls := NativeListV2UseControlsFrame(spec, composition)
    modern := spec.Names.Length <= 2
    sharedMetrics := modern ? NativeListV2ParentMetrics(parent) : 0
    lowerWidth := modern ? Min(width, sharedMetrics.ButtonWidth * 2 + 18) : width
    for block in composition.ListOrder
    {
        switch block
        {
            case "title":
                SetAccessibleTextFont(popup, parchment ? "s17 Bold c241408" : "s17 Bold cC5A45C", LauncherThemeFont())
                y += 34 + AddGoldPromptCopy(popup, 28, y, width, 34, spec.Title, true) + 6
            case "overview":
                SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
                help := modern ? (spec.Names.Length = 2 ? "Drag actions to reorder them or move them between lists." : "Drag actions to reorder them.")
                    : "Drag to reorder. Edit or remove individual rows; Apply stages the changes."
                if modern && spec.HasOwnProp("Description") && spec.Description != ""
                    y := AddNativeBalancedCopy(popup, 28, y, width, spec.Description, editor.FramedControls)
                        + (editor.FramedControls ? 14 : 6)
                else if !spec.HasOwnProp("Content")
                    y := AddNativeBalancedCopy(popup, 28, y, width, help) + 6
            case "shortcuts":
                SetAccessibleTextFont(popup, parchment ? "s10 Norm c241408" : "s10 Norm cEDE1C9", LauncherThemeFont())
                if modern && spec.HasOwnProp("ShortcutDescription") && spec.ShortcutDescription != ""
                {
                    y := AddNativeBalancedCopy(popup, 28, y, width, spec.ShortcutDescription, editor.FramedControls)
                    if spec.HasOwnProp("ShortcutDescription2") && spec.ShortcutDescription2 != ""
                        y := AddNativeBalancedCopy(popup, 28, y, width, spec.ShortcutDescription2, editor.FramedControls)
                    y += 6
                }
            case "lists":
                if modern
                    y := NativeListV2BuildLists(editor, y, width)
                else
                {
                    SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
                    editor.Mode := popup.Add("DropDownList", "x28 y" y " w" width " Choose1 BackgroundE0C99D c382314", spec.Names)
                    editor.Mode.GetPos(, , , &height)
                    y += height + 10
                    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                    editor.Rows := popup.Add("ListBox", "x28 y" y " w" width " h210 +0x0010 +0x0040 +0x0100 +0x100000 Background241C12 cEDE1C9", [])
                    editor.RowHeight := Max(26, MeasureAccessibleSingleLineText(editor.Rows, "Ag").Height + 10)
                    height := editor.RowHeight * 7 + 4
                    editor.Rows.Move(, , , height)
                    y += height + 8
                    y := AddNativeListV2Buttons(popup, editor, [["up", "Move up"], ["down", "Move down"]], y, width)
                }
            case "choice":
                if editor.FramedControls
                    y := NativeListV2OpenControlsFrame(editor, y, width)
                ; Size action controls from their owning native panel, not a fixed
                ; percentage of the wider list window. The interval row measures its
                ; own label and field separately. Legacy list layouts are unchanged.
                labels := []
                for group in view.Groups
                {
                    editor.ChoiceRows.Push({Header: true, Caption: group.Caption}), labels.Push(group.Caption)
                    for choice in group.Choices
                    {
                        editor.ChoiceRows.Push({Header: false, Caption: choice.Caption, Choice: choice})
                        labels.Push(choice.Caption)
                    }
                }
                SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
                editor.Choice := popup.Add("DropDownList", "x28 y" y " w" lowerWidth " r10 Choose2 +0x0010 +0x0200 BackgroundE0C99D c382314", labels)
                if modern
                {
                    choiceWidth := Min(width, Max(sharedMetrics.InputWidth, sharedMetrics.ButtonWidth))
                    for caption in labels
                        choiceWidth := Max(choiceWidth, Min(width, MeasureAccessibleSingleLineText(editor.Choice, caption).Width + 48))
                    choiceX := NativeListV2CenterLowerContent(spec) ? 28 + (width - choiceWidth) // 2 : 28
                    editor.Choice.Move(choiceX, , choiceWidth)
                }
                editor.ChoiceHeight := Max(modern ? sharedMetrics.InputHeight - 4 : 23,
                    MeasureAccessibleSingleLineText(editor.Choice, "Ag").Height + 8)
                NativeListV2SetItemHeights(editor)
                editor.Choice.GetPos(, , , &height)
                y += Max(height, editor.ChoiceHeight + 4) + 8
            case "actions":
                definitions := modern ? [["add", "Add"], ["duplicate", "Duplicate"]]
                    : [["add", "Add"], ["replace", "Replace"], ["duplicate", "Duplicate"]]
                if editor.FramedControls
                    y := NativeListV2FramedActions(editor, y, width, sharedMetrics)
                else if spec.HasOwnProp("Content")
                    y := AddNativeListV2Buttons(popup, editor, spec.Content.Actions, y, width, sharedMetrics, spec.Content.ActionAlignment)
                else
                    y := AddNativeListV2Buttons(popup, editor, definitions, y, modern ? width : lowerWidth, sharedMetrics)
                if !modern
                    y := AddNativeListV2Buttons(popup, editor, [["edit", "Edit selected"], ["remove", "Remove selected"]], y, width)
            case "field":
                if editor.FramedControls
                {
                    y := NativeListV2ControlsDivider(editor, y + 4, width)
                    y := NativeListV2BoundField(editor, parent, spec.BoundField, y, width, sharedMetrics)
                    y := NativeListV2CloseControlsFrame(editor, y)
                }
                else if modern && spec.HasOwnProp("BoundField")
                    y := NativeListV2BoundField(editor, parent, spec.BoundField, y + 6, width, sharedMetrics)
                else if spec.HasOwnProp("BoundField")
                {
                    field := spec.BoundField
                    if !parent.HasOwnProp("Edits") || !parent.Edits.Has(field.Id)
                        throw Error("List editor field is unavailable")
                    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                    labelWidth := lowerWidth // 2 - 12
                    label := AddGoldPromptText(popup, "x28 y" (y + 4) " w" labelWidth " BackgroundTrans +Wrap", field.Label)
                    if modern
                        label.Text := NativeBalancedCopy(label, field.Label, Max(1, labelWidth - 8))
                    labelH := MeasureAccessibleWrappedText(label, label.Text, labelWidth) + 8
                    label.Move(, , , labelH)
                    editor.BoundEdit := AddNativeMacroPanelEdit(popup, y, Max(34, labelH + 4), false, lowerWidth)
                    editor.BoundEdit.Value := parent.Edits[field.Id].Value
                    if field.Suffix != ""
                        height := AddNativeMacroFieldSuffix(popup, editor.BoundEdit, field.Suffix)
                    else
                        editor.BoundEdit.GetPos(, , , &height)
                    y += height + 6
                    if field.HasOwnProp("Description") && field.Description != ""
                    {
                        SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                        y := AddNativeBalancedCopy(popup, 28, y, lowerWidth, field.Description, !modern)
                    }
                    y += 8
                }
            case "feedback":
                SetAccessibleTextFont(popup, parchment ? "s10 Norm c513419" : "s10 Norm cEDE1C9", LauncherThemeFont())
                if modern
                    lowerWidth := width
                editor.Feedback := AddGoldPromptText(popup, "x28 y" y " w" lowerWidth
                    (parchment ? " BackgroundTrans +Wrap" : " Background171008 +Wrap"), "", parchment || !modern)
                if parchment
                    PrepareTrainerParchmentCaption(editor.Feedback, popup)
                else
                    PrepareNativeGoldCaption(editor.Feedback)
                height := MeasureAccessibleSingleLineText(editor.Feedback, "Ag").Height * (editor.FramedControls ? 1 : 2)
                feedbackKeys := spec.HasOwnProp("Composition") ? ["ListHint", "ListDataLimit", "BoundInvalid", "Applying", "SendFailed", "Waiting", "Pending"] : ["ListHint"]
                for key in feedbackKeys
                    height := Max(height, MeasureAccessibleWrappedText(editor.Feedback, composition.Copy[key], lowerWidth))
                height += 6
                editor.Feedback.Move(, , , height), y += height + 6
            case "footer":
                if editor.FramedControls
                {
                    footerMetrics := {ButtonWidth: Max(sharedMetrics.ButtonWidth, Round(width * 0.25)),
                        ButtonHeight: sharedMetrics.ButtonHeight}
                    y := AddNativeListV2Buttons(popup, editor, spec.Content.Footer, y, lowerWidth, footerMetrics, spec.Content.FooterAlignment)
                }
                else if spec.HasOwnProp("Content")
                    y := AddNativeListV2Buttons(popup, editor, spec.Content.Footer, y, lowerWidth, sharedMetrics, spec.Content.FooterAlignment)
                else
                    y := AddNativeListV2Buttons(popup, editor, [["apply", "Apply"], ["cancel", "Cancel"]], y, lowerWidth, sharedMetrics, "center")
        }
    }
    editor.Height := parchment ? CTParchmentFinish(popup, y) : y + 16
    if modern
    {
        for index, rows in editor.ListRows
            rows.OnEvent("Change", NativeListV2SelectionAt.Bind(editor, index))
    }
    else
    {
        editor.Mode.OnEvent("Change", NativeListV2ModeSwitch.Bind(editor))
        editor.Rows.OnEvent("Change", NativeMacroListV2Selection.Bind(editor))
    }
    editor.Choice.OnEvent("Change", NativeListV2ChoiceChanged.Bind(editor))
    NativeListV2RefreshAll(editor)
    return editor
}

NativeMacroListV2Selection(editor, *)
{
    NativeListV2UpdateActions(editor)
}

NativeListV2RefreshRows(editor, selected := 0)
{
    if editor.Closed
        return
    labels := [], items := editor.Lists[editor.Index]
    for index, row in items
    {
        caption := Format("{:02}", index) "    " ListV2RowCaption(row, editor.View)
        if editor.View.Types[row.Kind].Editor = "order" && row.Value != "" && !IsObject(ListV2OrderTokens(row, editor.View))
            caption .= " (Review order)"
        labels.Push(caption)
    }
    top := DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x018E, "Ptr", 0, "Ptr", 0, "Ptr")
    editor.RowLabels := labels
    if editor.HasOwnProp("ListLabels")
        editor.ListLabels[editor.Index] := labels
    editor.Rows.Delete()
    if labels.Length
    {
        editor.Rows.Add(labels)
        DllCall("SendMessageW", "Ptr", editor.Rows.Hwnd, "UInt", 0x0197, "Ptr", Max(0, Min(top, labels.Length - 1)), "Ptr", 0)
        if selected
            editor.Rows.Choose(Min(selected, labels.Length))
    }
    if editor.HasOwnProp("ScrollBars")
        NativeListScrollSync(editor.ScrollBars[editor.Index])
    DllCall("user32\InvalidateRect", "Ptr", editor.Rows.Hwnd, "Ptr", 0, "Int", 1)
    NativeListV2UpdateActions(editor)
}

NativeListV2UpdateActions(editor)
{
    if editor.Closed || !DllCall("IsWindow", "Ptr", editor.Gui.Hwnd)
        return
    items := editor.Lists[editor.Index], index := editor.Rows.Value
    valid := index >= 1 && index <= items.Length, ready := !editor.Busy && !IsObject(editor.Child)
    if editor.HasOwnProp("ListRows")
    {
        for rows in editor.ListRows
            rows.Enabled := ready
        if editor.HasOwnProp("ScrollBars")
            for bar in editor.ScrollBars
                for part in ["Up", "Track", "Thumb", "Down"]
                    bar.%part%.Enabled := ready
    }
    else
        editor.Mode.Enabled := ready, editor.Rows.Enabled := ready
    editor.Choice.Enabled := ready
    if editor.HasOwnProp("BoundEdit")
        editor.BoundEdit.Enabled := ready
    for action, button in editor.Buttons
    {
        allowed := ready
        switch action
        {
            case "add": allowed := allowed && items.Length < 100 && editor.NextIds[editor.Index] <= 999999999 && NativeListV2IsChoice(editor, editor.Choice.Value)
            case "duplicate": allowed := allowed && valid && items.Length < 100 && editor.NextIds[editor.Index] <= 999999999
            case "replace": allowed := allowed && valid && NativeListV2IsChoice(editor, editor.Choice.Value)
            case "edit", "remove": allowed := allowed && valid
            case "up": allowed := allowed && valid && index > 1
            case "down": allowed := allowed && valid && index < items.Length
            case "cancel": allowed := true
        }
        button.Enabled := !!allowed
    }
    if editor.Spec.HasOwnProp("Content")
        editor.Buttons["cancel"].Text := editor.Busy ? editor.Spec.Content.BusyCloseCaption : editor.Spec.Content.CancelCaption
    else
        editor.Buttons["cancel"].Text := editor.Busy ? "Close" : "Cancel"
}

NativeListV2CommitRow(editor, mode, index, row)
{
    if editor.Closed || editor.Busy
        return false
    items := editor.Lists[editor.Index], candidate := items.Clone()
    if (mode = "add" && (index < 1 || index > items.Length + 1))
        || (mode != "add" && (index < 1 || index > items.Length || items[index].Id != row.Id))
        return false
    if mode = "add"
        candidate.InsertAt(index, row)
    else
        candidate[index] := row
    try ListV2RowText(candidate)
    catch
    {
        SetNativeGoldCaption(editor.Feedback, NativeListV2ContentCopy(editor, "ListDataLimit", "The list exceeds its data limit. Shorten a property or remove an event."))
        return false
    }
    editor.Lists[editor.Index] := candidate
    if mode = "add"
        editor.NextIds[editor.Index] += 1
    NativeListV2RefreshRows(editor, index)
    return true
}

; No implicit transport or global panel fallback. A live owner must provide
; its own bounded callbacks; passive presentation fixtures can omit them.
NativeListV2InvokeOwner(editor, action)
{
    if editor.Closed
        return false
    if action == "apply"
    {
        if editor.Busy || IsObject(editor.Child)
            return false
        handler := editor.ApplyAction
    }
    else if action == "cancel"
        handler := editor.CloseAction
    else
        return false
    if !IsObject(handler) || !HasMethod(handler, "Call")
        return false
    handler.Call(editor)
    return true
}

NativeListV2DispatchAction(editor, action, *)
{
    if editor.HasOwnProp("IsDetail") && editor.IsDetail
        return NativeListV2DetailAction(editor, action)
    if editor.HasOwnProp("IsChild") && editor.IsChild
        return NativeListV2PropertyAction(editor, action)
    return NativeListV2Action(editor, action)
}

NativeListV2Action(editor, action, *)
{
    if editor.Closed
        return
    if action = "cancel"
    {
        NativeListV2InvokeOwner(editor, "cancel")
        return
    }
    if editor.Busy || IsObject(editor.Child)
        return
    if editor.Buttons.Has(action)
    {
        if !editor.Buttons[action].Enabled
            return
    }
    else if !editor.HasOwnProp("ListRows") || (action != "edit" && action != "remove" && action != "up" && action != "down")
        return
    if action = "apply"
    {
        if !NativeListV2InvokeOwner(editor, "apply")
            SetNativeGoldCaption(editor.Feedback, "No active Action List owner.")
        return
    }
    items := editor.Lists[editor.Index], selected := editor.Rows.Value
    SetNativeGoldCaption(editor.Feedback, "")
    if action = "add" || action = "replace"
    {
        if !NativeListV2IsChoice(editor, editor.Choice.Value)
            return
        choice := editor.ChoiceRows[editor.Choice.Value].Choice
        index := action = "add" ? (selected ? selected + 1 : items.Length + 1) : selected
        id := action = "add" ? editor.NextIds[editor.Index] : items[selected].Id
        row := {Id: id, Kind: choice.Kind, Name: "", Value: choice.Value}
        type := editor.View.Types[row.Kind]
        defaults := editor.Spec.HasOwnProp("ChoiceDefaults") && editor.Spec.ChoiceDefaults
        if type.Editor != "none" && (!defaults || (type.Editor = "text" && row.Value == ""))
            OpenNativeListV2Property(editor, action, index, row, defaults)
        else
            NativeListV2CommitRow(editor, action, index, row)
        return
    }
    if selected < 1 || selected > items.Length
        return
    switch action
    {
        case "edit":
            source := items[selected]
            OpenNativeListV2Property(editor, "replace", selected, ListV2CloneRows([source])[1])
            return
        case "remove": items.RemoveAt(selected)
        case "duplicate":
            source := items[selected]
            copy := ListV2CloneRows([source])[1]
            copy.Id := editor.NextIds[editor.Index]
            NativeListV2CommitRow(editor, "add", selected + 1, copy)
            return
        case "up", "down":
            target := selected + (action = "up" ? -1 : 1)
            if NativeMacroListMove(items, selected, target)
                selected := target
    }
    NativeListV2RefreshRows(editor, selected)
}

CloseNativeListV2Editor(editor)
{
    if editor.Closed
        return
    editor.Closed := true
    if IsObject(editor.Child)
        CloseNativeListV2Property(editor.Child)
    try NativeListV2DetachControls(editor)
    try DetachNativeMacroListDrag(editor)
    ; Keep the settings owner eligible for activation during popup destruction.
    if editor.ParentWasEnabled && DllCall("IsWindow", "Ptr", editor.Parent.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", editor.Parent.Gui.Hwnd, "Int", 1)
    try CloseGoldNativePrompt(editor.Gui)
    try NativeListV2ReleaseCallback(editor)
}

; Per-instance properties are local to the nested draft. The host edits text
; or a bounded ordered multiset; semantic validation remains extension-owned.
OpenNativeListV2Property(editor, mode, index, row, requiredValueOnly := false)
{
    type := editor.View.Types[row.Kind], popup := 0, width := 504
    content := editor.Spec.HasOwnProp("PropertyContent") ? editor.Spec.PropertyContent : NativeListV2DefaultPropertyContent()
    copy := content.Copy, composition := NativeListV2Composition(editor.Spec)
    try
    {
        popup := CreateGoldNativePrompt(editor.Gui, "tes3np - " copy["Title"], 560, 400)
        child := {Version: 2, IsChild: true, Gui: popup, Editor: editor, Mode: mode, Index: index, Row: row,
            Type: type, Content: content, Closed: false, Buttons: Map(), Route: 0, Steps: [], UseDefault: row.Value = "", Stale: false,
            ParentWasEnabled: false, DragFrom: 0, DragMessage: 0, DragCallback: 0,
            Detail: 0, RouteHandle: 0, DraftName: row.Name, DraftValue: row.Value,
            RequiredValueOnly: requiredValueOnly,
            Numeric: ListV2NumericValues(ListV2NumericRow(row), type.NumericFields)}
        editor.Child := child
        y := 18
        for block in composition.PropertyOrder
        {
            switch block
            {
                case "title":
                    SetAccessibleTextFont(popup, "s17 Bold cC5A45C", LauncherThemeFont())
                    y += 34 + AddGoldPromptCopy(popup, 28, y, width, 34, copy["Title"], true) + 6
                case "summary":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    y += 22 + AddGoldPromptCopy(popup, 28, y, width, 22, ListV2RowCaption(row, editor.View, false), true) + 8
                case "help":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["Help"])
                case "properties":
                    SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                    propertyCount := requiredValueOnly ? 1 : 1 + (type.Editor = "text" ? 1 : 0) + type.NumericFields.Length
                    child.Properties := popup.Add("ListBox", "x28 y" y " w" width " r" propertyCount " +0x100000 Background241C12 cEDE1C9", [])
                    child.Properties.GetPos(, , , &height), y += height + 6
                    child.Properties.OnEvent("DoubleClick", (*) => NativeListV2PropertyAction(child, "edit-property"))
                case "property-actions":
                    y := AddNativeListV2Buttons(popup, child, NativeListV2PropertyButtons(content, ["edit-property"]), y, width)
                    NativeListV2PropertyRefresh(child, 1)
                case "route":
                    if type.Editor = "order"
                    {
                        SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                        y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, type.Label)
                        if editor.View.Routes.Has(row.Kind)
                        {
                            child.Route := editor.View.Routes[row.Kind], tokens := ListV2OrderTokens(row, editor.View)
                            child.Stale := !IsObject(tokens), child.Steps := child.Stale ? [] : tokens
                            SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                            if child.Route.Timing.Count
                            {
                                SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                                y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["RouteHelp"])
                                SetAccessibleTextFont(popup, "s11 Norm cEDE1C9", LauncherThemeFont())
                            }
                            child.Rows := popup.Add("ListBox", "x28 y" y " w" width " r5 +0x100000 Background241C12 cEDE1C9", [])
                            child.Rows.GetPos(, , , &height), y += height + 6
                            buttons := NativeListV2PropertyButtons(content, content.RouteOrder, !!child.Route.Timing.Count)
                            y := AddNativeListV2Buttons(popup, child, buttons, y, width)
                            child.Rows.OnEvent("Change", NativeListV2RouteSelection.Bind(child))
                            if !NativeListV2AttachRouteDrag(child)
                                throw Error("Could not initialize ordered property drag list.")
                        }
                        else
                        {
                            child.Stale := row.Value != ""
                            y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["DefaultOnly"])
                        }
                        if IsObject(child.Route) && child.Route.AllowSubset
                            y := AddNativeListV2Buttons(popup, child, NativeListV2PropertyButtons(content, ["route-remove"]), y, width)
                        resetKey := IsObject(child.Route) && child.Route.Timing.Count ? "reset-timed" : "reset-route"
                        y := AddNativeListV2Buttons(popup, child, NativeListV2PropertyButtons(content, [resetKey]), y, width)
                    }
                case "feedback":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    child.Feedback := AddGoldPromptText(popup, "x28 y" y " w" width " Background171008 +Wrap", "", true)
                    PrepareNativeGoldCaption(child.Feedback)
                    height := MeasureAccessibleSingleLineText(child.Feedback, "Ag").Height * 2
                    for key in ["Stale", "Required", "RestoreFirst", "InvalidOrder", "InvalidText", "DataLimit"]
                        height := Max(height, MeasureAccessibleWrappedText(child.Feedback, copy[key], width))
                    height += 6
                    child.Feedback.Move(, , , height), y += height + 6
                case "footer":
                    y := AddNativeListV2Buttons(popup, child, NativeListV2PropertyButtons(content, content.FooterOrder), y, width)
            }
        }
        if child.Stale
            SetNativeGoldCaption(child.Feedback, copy["Stale"])
        if child.HasOwnProp("Rows")
            NativeListV2RouteRefresh(child, 1)
        popup.NativePromptHeight := y + 16
        popup.NativePromptBackground.Move(, , , popup.NativePromptHeight - 4)
        popup.OnEvent("Close", CloseNativeListV2Property.Bind(child))
        popup.OnEvent("Escape", CloseNativeListV2Property.Bind(child))
        child.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", editor.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", editor.Gui.Hwnd, "Int", 0)
        ShowGoldNativePrompt(popup)
        if requiredValueOnly
            NativeListV2OpenPropertyAt(child, 1)
    }
    catch
    {
        if IsObject(editor.Child)
            CloseNativeListV2Property(editor.Child)
        else if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        SetNativeGoldCaption(editor.Feedback, copy["OpenFailed"])
    }
}

CloseNativeListV2Property(child, *)
{
    if child.Closed
        return
    child.Closed := true, editor := child.Editor, editor.Child := 0
    if IsObject(child.Detail)
        CloseNativeListV2Detail(child.Detail)
    NativeListV2DetachRouteDoubleClick(child)
    if child.DragMessage && IsObject(child.DragCallback)
        OnMessage(child.DragMessage, child.DragCallback, 0)
    if child.ParentWasEnabled && !editor.Closed && DllCall("IsWindow", "Ptr", editor.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", editor.Gui.Hwnd, "Int", 1)
    try CloseGoldNativePrompt(child.Gui)
    if !editor.Closed
        NativeListV2UpdateActions(editor)
}

NativeListV2PropertyAction(child, action, *)
{
    if child.Closed || IsObject(child.Detail)
        return
    switch action
    {
        case "cancel": CloseNativeListV2Property(child)
        case "edit-property": NativeListV2OpenPropertyAt(child, child.Properties.Value)
        case "edit-step":
            index := child.Rows.Value
            if index >= 1 && index <= child.Steps.Length
                NativeListV2EditRouteAt(child, index, child.Steps[index])
        case "reset-route":
            child.Steps := IsObject(child.Route) ? child.Route.Steps.Clone() : []
            child.Stale := false, child.UseDefault := true, SetNativeGoldCaption(child.Feedback, "")
            if child.HasOwnProp("Rows")
                NativeListV2RouteRefresh(child, 1)
        case "route-remove":
            if child.HasOwnProp("Rows") && IsObject(child.Route) && child.Route.AllowSubset && !child.Stale
            {
                index := child.Rows.Value
                if child.Steps.Length > 1 && index >= 1 && index <= child.Steps.Length
                {
                    child.Steps.RemoveAt(index)
                    child.UseDefault := false
                    NativeListV2RouteRefresh(child, Min(index, child.Steps.Length))
                }
            }
        case "route-up", "route-down":
            index := child.Rows.Value, target := index + (action = "route-up" ? -1 : 1)
            if !child.Stale && NativeMacroListMove(child.Steps, index, target)
            {
                child.UseDefault := false
                NativeListV2RouteRefresh(child, target)
            }
        case "ok":
            name := child.DraftName, value := child.DraftValue
            if child.RequiredValueOnly && value == ""
            {
                SetNativeGoldCaption(child.Feedback, child.Content.Copy["Required"])
                return
            }
            if child.Type.Editor = "order"
            {
                if child.Stale
                {
                    SetNativeGoldCaption(child.Feedback, child.Content.Copy["RestoreFirst"])
                    return
                }
                try value := child.UseDefault ? "" : ListV2OrderValue(child.Steps, child.Route)
                catch
                {
                    SetNativeGoldCaption(child.Feedback, child.Content.Copy["InvalidOrder"])
                    return
                }
            }
            if !ListV2Text(name, 64) || !ListV2Text(value, child.Type.MaxLength)
            {
                SetNativeGoldCaption(child.Feedback, child.Content.Copy["InvalidText"])
                return
            }
            numeric := ""
            for field in child.Type.NumericFields
            {
                if child.Numeric.Has(field.Id)
                    numeric .= (numeric = "" ? "" : ";") field.Id "=" child.Numeric[field.Id]
            }
            row := {Id: child.Row.Id, Kind: child.Row.Kind, Name: name, Value: value, Numeric: numeric}
            if !NativeListV2CommitRow(child.Editor, child.Mode, child.Index, row)
            {
                SetNativeGoldCaption(child.Feedback, child.Content.Copy["DataLimit"])
                return
            }
            CloseNativeListV2Property(child)
    }
}

NativeListV2RouteRefresh(child, selected := 0)
{
    labels := []
    extent := 0
    for index, entry in child.Steps
    {
        step := ListV2StepParts(entry), caption := Format("{:02}", index) "    "
        if child.Route.Timing.Count
        {
            timing := NativeListV2RouteTiming(child, index)
            caption .= ListV2SecondsText(timing.Effective) " s" (step.Delay = "" ? "" : "*") "  |  "
        }
        caption .= child.Route.ByToken[step.Token]
        labels.Push(caption)
        extent := Max(extent, MeasureAccessibleSingleLineText(child.Rows, caption).Width)
    }
    DllCall("SendMessageW", "Ptr", child.Rows.Hwnd, "UInt", 0x0194, "Ptr", extent + 16, "Ptr", 0)
    child.Rows.Delete()
    if labels.Length
    {
        child.Rows.Add(labels)
        if selected
            child.Rows.Choose(Min(selected, labels.Length))
    }
    NativeListV2RouteSelection(child)
}

NativeListV2RouteSelection(child, *)
{
    if child.Closed
        return
    index := child.Rows.Value
    child.Buttons["route-up"].Enabled := !child.Stale && index > 1
    child.Buttons["route-down"].Enabled := !child.Stale && index >= 1 && index < child.Steps.Length
    if child.Buttons.Has("edit-step")
        child.Buttons["edit-step"].Enabled := !child.Stale && index >= 1 && index <= child.Steps.Length
    if child.Buttons.Has("route-remove")
        child.Buttons["route-remove"].Enabled := !child.Stale && child.Steps.Length > 1
            && index >= 1 && index <= child.Steps.Length
}

NativeListV2AttachRouteDrag(child)
{
    if !DllCall("comctl32\MakeDragList", "Ptr", child.Rows.Hwnd, "Int")
        return false
    child.DragMessage := DllCall("user32\RegisterWindowMessageW", "WStr", "commctrl_DragListMsg", "UInt")
    if !child.DragMessage
        return false
    child.DragCallback := NativeListV2RouteDrag.Bind(child)
    OnMessage(child.DragMessage, child.DragCallback, 1)
    if child.Route.Timing.Count
    {
        handle := child.Rows.Hwnd, editor := child.Editor
        if !DllCall("comctl32\SetWindowSubclass", "Ptr", handle, "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "UPtr", 0, "Int")
            return false
        child.RouteHandle := handle
        NativeListV2SubclassRegistry()[handle] := {Editor: editor, Child: child, Role: "route-rows"}
        editor.Subclasses.Push(handle)
    }
    return true
}

NativeListV2RouteDrag(child, wParam, lParam, msg, hwnd)
{
    if child.Closed || child.Stale || IsObject(child.Detail) || !lParam || hwnd != child.Gui.Hwnd || NumGet(lParam, A_PtrSize, "Ptr") != child.Rows.Hwnd
        return
    notification := NumGet(lParam, 0, "UInt"), point := NumGet(lParam, A_PtrSize * 2, "Int64")
    index := DllCall("comctl32\LBItemFromPt", "Ptr", child.Rows.Hwnd, "Int64", point, "Int", notification = 1158, "Int") + 1
    switch notification
    {
        case 1157:
            child.DragFrom := index >= 1 && index <= child.Steps.Length ? index : 0
            return child.DragFrom ? 1 : 0
        case 1158:
            if child.DragFrom && index >= 1 && index <= child.Steps.Length
            {
                child.Rows.Choose(index)
                return 3
            }
            return 1
        case 1159:
            from := child.DragFrom, child.DragFrom := 0
            if NativeMacroListMove(child.Steps, from, index)
            {
                child.UseDefault := false
                NativeListV2RouteRefresh(child, index)
            }
            else if from
                child.Rows.Choose(from)
            NativeListV2RouteSelection(child)
            return 0
        case 1160:
            if child.DragFrom
                child.Rows.Choose(child.DragFrom)
            child.DragFrom := 0
            NativeListV2RouteSelection(child)
            return 0
    }
}

; Compact property list: edits are local until Apply event, then Apply, then
; the extension's ordinary Save Settings. A nested dialog never sends input.
NativeListV2PropertyRefresh(child, selected := 1)
{
    entries := [], labels := []
    if !child.RequiredValueOnly
        entries.Push({Kind: "name", Label: child.Content.Copy["NameLabel"], Value: child.DraftName,
            Default: child.Content.Copy["NameDefault"], Limit: 64})
    if child.Type.Editor = "text"
        entries.Push({Kind: "value", Label: child.Type.Label, Value: child.DraftValue, Limit: child.Type.MaxLength})
    if !child.RequiredValueOnly
        for field in child.Type.NumericFields
            entries.Push({Kind: "numeric", Label: field.Label, Field: field,
                Value: child.Numeric.Has(field.Id) ? String(child.Numeric[field.Id]) : "", Default: String(field.Default), Limit: 7,
                Seconds: RegExMatch(field.Label, " \(ms\)$") != 0})
    extent := 0
    for entry in entries
    {
        effective := entry.Value == "" && entry.HasOwnProp("Default") ? entry.Default : entry.Value
        caption := ListV2PropertyLabel(entry) ": " ListV2PropertyDisplay(entry, effective)
            . (entry.Value == "" && entry.HasOwnProp("Default") ? " " child.Content.Copy["DefaultSuffix"] : "")
        labels.Push(caption)
        extent := Max(extent, MeasureAccessibleSingleLineText(child.Properties, caption).Width)
    }
    child.PropertyEntries := entries
    child.Properties.Delete()
    child.Properties.Add(labels)
    child.Properties.Choose(Min(Max(selected, 1), labels.Length))
    DllCall("SendMessageW", "Ptr", child.Properties.Hwnd, "UInt", 0x0194, "Ptr", extent + 16, "Ptr", 0)
}

NativeListV2RouteTiming(child, index)
{
    seen := Map()
    for position, entry in child.Steps
    {
        step := ListV2StepParts(entry), timing := child.Route.Timing[step.Token]
        id := timing.Fallback
        if timing.First != "" && !seen.Has(timing.First)
        {
            id := timing.First
            seen[id] := true
        }
        if position = index
        {
            field := ListV2RouteField(child.Type, id)
            inherited := child.Numeric.Has(id) ? child.Numeric[id] : field.Default
            return {Default: inherited, Effective: step.Delay = "" ? inherited : step.Delay + 0, Step: step}
        }
    }
    throw Error("Unknown route step.")
}

NativeListV2OpenPropertyAt(child, index)
{
    if child.Closed || IsObject(child.Detail) || index < 1 || index > child.PropertyEntries.Length
        return
    NativeListV2OpenDetail(child, child.PropertyEntries[index], index)
}

NativeListV2EditRouteAt(child, index, expected)
{
    if child.Closed || child.Stale || IsObject(child.Detail) || index < 1 || index > child.Steps.Length
        || child.Steps[index] != expected || !child.Route.Timing.Count
        return
    child.Rows.Choose(index)
    timing := NativeListV2RouteTiming(child, index)
    entry := {Kind: "step", Label: NativeListV2ContentCopy(child.Editor, "StepLabel", "Delay after step (ms)"), Value: timing.Step.Delay,
        Default: String(timing.Default), Limit: 7, Seconds: true, StepCaption: child.Route.ByToken[timing.Step.Token], Expected: expected}
    NativeListV2OpenDetail(child, entry, index)
}

NativeListV2OpenDetail(child, entry, index)
{
    if child.Closed || IsObject(child.Detail)
        return
    popup := 0, width := 444
    composition := NativeListV2Composition(child.Editor.Spec), copy := composition.Copy
    timing := entry.Kind = "numeric" || entry.Kind = "step"
    try
    {
        popup := CreateGoldNativePrompt(child.Gui, "tes3np - " copy["DetailTitle"], 500, 260)
        detail := {Version: 2, IsDetail: true, Gui: popup, Parent: child, Entry: entry, Index: index,
            Closed: false, ParentWasEnabled: false, Buttons: Map(), RestoreDefault: false}
        child.Detail := detail
        y := 18
        for block in composition.DetailOrder
        {
            switch block
            {
                case "title":
                    SetAccessibleTextFont(popup, "s17 Bold cC5A45C", LauncherThemeFont())
                    y += 34 + AddGoldPromptCopy(popup, 28, y, width, 34, copy["DetailTitle"], true) + 6
                case "context":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    if entry.HasOwnProp("StepCaption")
                        y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, entry.StepCaption, true) + 4
                case "label":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, ListV2PropertyLabel(entry))
                case "default":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    if timing
                        y += 24 + AddGoldPromptCopy(popup, 28, y, width, 24, copy["DefaultPrefix"] " " ListV2PropertyDisplay(entry, entry.Default))
                case "input":
                    initial := ListV2PropertyDisplay(entry, timing && entry.Value == "" ? entry.Default : entry.Value)
                    SetAccessibleTextFont(popup, "s11 Norm c382314", LauncherThemeFont())
                    detail.Edit := popup.Add("Edit", "x28 y" y " w" width " Limit" ListV2PropertyLimit(entry) " BackgroundE0C99D c382314", initial)
                    detail.Edit.GetPos(, , , &height), y += height + 6
                case "restore":
                    if entry.HasOwnProp("Default")
                        y := AddNativeListV2Buttons(popup, detail, NativeListV2DetailButtons(composition, ["default"], timing), y, width)
                case "feedback":
                    SetAccessibleTextFont(popup, "s10 Norm cEDE1C9", LauncherThemeFont())
                    detail.Feedback := AddGoldPromptText(popup, "x28 y" y " w" width " Background171008 +Wrap", "", true)
                    PrepareNativeGoldCaption(detail.Feedback)
                    height := NativeMacroStatusHeight(detail.Feedback, copy["DetailRange"])
                    if child.Editor.Spec.HasOwnProp("Composition")
                        height := Max(height, NativeMacroStatusHeight(detail.Feedback, copy["DetailInvalid"]))
                    detail.Feedback.Move(, , , height), y += height + 6
                case "footer":
                    y := AddNativeListV2Buttons(popup, detail, NativeListV2DetailButtons(composition, composition.DetailFooter, timing), y, width)
            }
        }
        popup.NativePromptHeight := y + 12
        popup.NativePromptBackground.Move(, , , popup.NativePromptHeight - 4)
        popup.OnEvent("Close", CloseNativeListV2Detail.Bind(detail))
        popup.OnEvent("Escape", CloseNativeListV2Detail.Bind(detail))
        detail.ParentWasEnabled := !!DllCall("IsWindowEnabled", "Ptr", child.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", child.Gui.Hwnd, "Int", 0)
        ShowGoldNativePrompt(popup)
    }
    catch
    {
        if IsObject(child.Detail)
            CloseNativeListV2Detail(child.Detail)
        else if IsObject(popup)
            try CloseGoldNativePrompt(popup)
        SetNativeGoldCaption(child.Feedback, copy["DetailOpenFailed"])
    }
}

CloseNativeListV2Detail(detail, *)
{
    if detail.Closed
        return
    detail.Closed := true, child := detail.Parent, child.Detail := 0
    if detail.ParentWasEnabled && !child.Closed && DllCall("IsWindow", "Ptr", child.Gui.Hwnd)
        DllCall("EnableWindow", "Ptr", child.Gui.Hwnd, "Int", 1)
    try CloseGoldNativePrompt(detail.Gui)
}

; Show the effective default without pinning an inherited value just by
; opening and applying its editor. Explicit zero and existing overrides stay
; distinct from inheritance; only Restore default clears an existing override.
ListV2PropertySeconds(entry)
{
    return entry.HasOwnProp("Seconds") && entry.Seconds
}

ListV2PropertyLabel(entry)
{
    return ListV2PropertySeconds(entry) ? RegExReplace(entry.Label, " \(ms\)$", " (seconds)") : entry.Label
}

ListV2PropertyDisplay(entry, value)
{
    return ListV2PropertySeconds(entry) ? ListV2SecondsText(value + 0) : value
}

ListV2PropertyLimit(entry)
{
    return ListV2PropertySeconds(entry) ? 8 : entry.Limit
}

ListV2SecondsText(milliseconds)
{
    whole := milliseconds // 1000, fraction := Mod(milliseconds, 1000)
    return fraction ? whole "." RTrim(Format("{:03}", fraction), "0") : String(whole)
}

ListV2SecondsMilliseconds(value, low, high)
{
    if !RegExMatch(value, "^(0|[1-9][0-9]{0,3})(?:\.([0-9]{1,3}))?$", &parts)
        throw Error("Enter seconds with up to three decimal places.")
    fraction := parts[2]
    milliseconds := (parts[1] + 0) * 1000
    if fraction != ""
        milliseconds += SubStr(fraction "000", 1, 3) + 0
    return ListV2Number(String(milliseconds), low, high)
}

NativeListV2TimingOverride(detail, value, low, high)
{
    number := ListV2PropertySeconds(detail.Entry) ? ListV2SecondsMilliseconds(value, low, high) : ListV2Number(value, low, high)
    if number = detail.Entry.Default + 0 && (detail.RestoreDefault || detail.Entry.Value == "")
        return ""
    return String(number)
}

NativeListV2DetailAction(detail, action, *)
{
    if detail.Closed
        return
    if action = "cancel"
        return CloseNativeListV2Detail(detail)
    if action = "default"
    {
        detail.RestoreDefault := true
        detail.Edit.Value := detail.Entry.Kind = "name" ? "" : ListV2PropertyDisplay(detail.Entry, detail.Entry.Default)
        return
    }
    if action != "ok"
        return
    child := detail.Parent, entry := detail.Entry, value := detail.Edit.Value
    try
    {
        if !ListV2Text(value, ListV2PropertyLimit(entry))
            throw Error("Use a single-line value within the field limit.")
        switch entry.Kind
        {
            case "name": child.DraftName := value
            case "value":
                if child.RequiredValueOnly && value == ""
                    throw Error("Enter the required property value.")
                child.DraftValue := value
            case "numeric":
                field := entry.Field
                override := NativeListV2TimingOverride(detail, value, field.Low, field.High)
                if override == ""
                {
                    if child.Numeric.Has(field.Id)
                        child.Numeric.Delete(field.Id)
                }
                else
                    child.Numeric[field.Id] := override + 0
            case "step":
                index := detail.Index
                if child.Stale || index > child.Steps.Length || child.Steps[index] != entry.Expected
                    throw Error("The selected step has changed.")
                token := ListV2StepParts(entry.Expected).Token
                override := NativeListV2TimingOverride(detail, value, 0, 3600000)
                child.Steps[index] := override == "" ? token : token "~" override
                ; Returning every step to the advertised order and inherited
                ; timing should not pin a previously default-only route.
                child.UseDefault := child.Steps.Length = child.Route.Steps.Length
                for position, stepValue in child.Steps
                    if stepValue != child.Route.Steps[position]
                        child.UseDefault := false
        }
    }
    catch
    {
        SetNativeGoldCaption(detail.Feedback, NativeListV2ContentCopy(detail.Parent.Editor, "DetailInvalid", "Enter a valid value within the allowed range."))
        return
    }
    if entry.Kind != "step"
        NativeListV2PropertyRefresh(child, detail.Index)
    if child.HasOwnProp("Rows")
        NativeListV2RouteRefresh(child, entry.Kind = "step" ? detail.Index : child.Rows.Value)
    CloseNativeListV2Detail(detail)
}

NativeListV2DetachRouteDoubleClick(child)
{
    handle := child.RouteHandle
    if !handle
        return
    registry := NativeListV2SubclassRegistry(), editor := child.Editor
    if registry.Has(handle)
        registry.Delete(handle)
    if !DllCall("IsWindow", "Ptr", handle) || DllCall("comctl32\RemoveWindowSubclass", "Ptr", handle,
        "Ptr", editor.SubclassCallback, "UPtr", 0x4C32, "Int")
        for index, saved in editor.Subclasses
            if saved = handle
            {
                editor.Subclasses.RemoveAt(index)
                break
            }
    child.RouteHandle := 0
}

; Direct V2 bindings, including the stacked/single-list presentation used
; by shared layout fixtures. No fall-through to the retired V1 adapter.
AddNativeListV2Buttons(popup, editor, definitions, y, contentWidth, sharedMetrics := 0, alignment := "left")
{
    return AddNativeOrderedListButtons(popup, editor, definitions, y, contentWidth, NativeListV2DispatchAction, sharedMetrics, alignment)
}

NativeListV2ModeSwitch(editor, *)
{
    if editor.Closed || editor.Busy || editor.Mode.Value < 1 || editor.Mode.Value > editor.Lists.Length
        return
    editor.Index := editor.Mode.Value
    editor.DragFrom := 0
    SetNativeGoldCaption(editor.Feedback, "")
    NativeListV2RefreshRows(editor, 1)
}

AttachNativeListV2Drag(editor)
{
    return AttachOrderedListDrag(editor, NativeListV2DragMessage)
}

NativeListV2DragMessage(editor, wParam, lParam, msg, hwnd)
{
    if editor.Closed || !lParam || hwnd != editor.Gui.Hwnd || editor.Busy
        || (editor.HasOwnProp("Child") && IsObject(editor.Child))
        return
    handle := NumGet(lParam, A_PtrSize, "Ptr")
    notification := NumGet(lParam, 0, "UInt")
    if editor.HasOwnProp("ListRows")
        return NativeListV2Drag(editor, handle, notification, lParam)
    return NativeOrderedListSingleDrag(editor, handle, notification, lParam,
        NativeListV2RefreshRows, NativeListV2UpdateActions)
}
