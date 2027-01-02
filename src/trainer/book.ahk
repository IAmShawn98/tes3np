; Native Character Trainer book view. The controller supplies the library
; snapshot, selection and verified worker state. This view never starts input
; or writes a profile. This is the launcher-owned right page.

CTBookPagePlan(snapshot, pageNumber, selectedId, activeId, idle)
{
    total := snapshot.Profiles.Length
    pages := Max(1, Ceil(total / 5))
    pageNumber := Max(1, Min(pageNumber, pages))
    activeIndex := CTStorageFind(snapshot, activeId)
    if !idle && activeIndex
        selectedId := activeId, pageNumber := Ceil(activeIndex / 5)
    first := (pageNumber - 1) * 5 + 1
    rows := []
    Loop Min(5, Max(0, total - first + 1))
    {
        record := snapshot.Profiles[first + A_Index - 1]
        selected := record.Id = selectedId
        stopping := selected && !idle && record.Id = activeId
        rows.Push({Id: record.Id, Name: record.Name, Selected: selected,
            CanSelect: idle, CanRun: selected && idle, CanStop: stopping,
            CanEdit: selected && idle, CanDelete: selected && idle})
    }
    return {Rows: rows, Page: pageNumber, Pages: pages, Selected: selectedId,
        Previous: idle && pageNumber > 1, Next: idle && pageNumber < pages,
        CanCreate: idle && total < 20, CanSettings: idle}
}

; Bind only typed view commands and stable record IDs, never source paths or
; row indices as identity. The controller must recheck idle/storage state.
CTBookDispatch(panel, action, position, *)
{
    if !IsObject(panel.State)
        return
    state := panel.State
    switch action
    {
        case "previous":
            if state.Previous
                panel.Command.Call("page", state.Page - 1)
        case "next":
            if state.Next
                panel.Command.Call("page", state.Page + 1)
        case "create":
            if state.CanCreate
                panel.Command.Call("create", 0)
        case "settings":
            if state.CanSettings
                panel.Command.Call("settings", 0)
        default:
            if position < 1 || position > state.Rows.Length
                return
            row := state.Rows[position]
            switch action
            {
                case "select":
                    if row.CanSelect
                        panel.Command.Call("select", row.Id)
                case "run":
                    if row.CanStop
                        panel.Command.Call("stop", row.Id)
                    else if row.CanRun
                        panel.Command.Call("run", row.Id)
                case "edit":
                    if row.CanEdit
                        panel.Command.Call("edit", row.Id)
                case "delete":
                    if row.CanDelete
                        panel.Command.Call("delete", row.Id)
            }
    }
}

BuildNativeTrainerBookPanel(page, command)
{
    global LauncherMorrowindFont, ButtonFaces
    panel := {Page: page, Command: command, State: 0, Controls: [], Rows: []}
    SetAccessibleTextFont(page, "s19 Norm c241408", LauncherMorrowindFont)
    panel.Heading := page.Add("Text", "x525 y45 w355 h30 Center BackgroundTrans", "Character Trainer")
    SetAccessibleTextFont(page, "s11 Norm c241408", LauncherMorrowindFont)
    panel.Description := page.Add("Text", "x525 y80 w355 h57 Center BackgroundTrans",
        "Create and run custom character training routines with configurable actions, hotkeys, and timing, alongside automatic crash recovery and an in-game activity overlay.")
    SetAccessibleTextFont(page, "s16 Norm c241408", LauncherMorrowindFont)
    panel.ListHeading := page.Add("Text", "x525 y145 w355 h28 Center BackgroundTrans", "My Trainers")
    panel.ListRules := CTDecorativeRulePair(page)
    for control in panel.ListRules.Left
        panel.Controls.Push(control)
    for control in panel.ListRules.Right
        panel.Controls.Push(control)
    SetAccessibleTextFont(page, "s11 Norm c241408", LauncherMorrowindFont)
    panel.Help := page.Add("Text", "x525 y177 w355 h24 Center BackgroundTrans", "Select a Trainer below.")
    panel.Detail := page.Add("Text", "x525 y201 w355 h24 Center BackgroundTrans", "")
    seed := A_ScriptDir "\assets\controls\map-frame.png"
    panel.EmptyFrame := CreateGameLoginProgressPicture(page, seed, 525, 231, 355, 174, "trainer empty frame")
    panel.EmptyIcon := CreateGameLoginProgressPicture(page, seed, 663, 241, 80, 56, "trainer empty icon")
    SetAccessibleTextFont(page, "s16 Norm cEDE1C9", LauncherMorrowindFont)
    panel.EmptyTitle := page.Add("Text", "x535 y303 w335 h28 Center Background211A12", "No Trainers Found")
    SetAccessibleTextFont(page, "s11 Norm cEDE1C9", LauncherMorrowindFont)
    panel.Empty := page.Add("Text", "x535 y335 w335 h48 Center Background211A12", CTBookEmptyCopy())
    panel.Controls.Push(panel.Heading, panel.Description, panel.ListHeading, panel.Help, panel.Detail,
        panel.EmptyFrame, panel.EmptyIcon, panel.EmptyTitle, panel.Empty)
    Loop 5
    {
        position := A_Index, y := 231 + (position - 1) * 35
        frame := CreateGameLoginProgressPicture(page, A_ScriptDir "\assets\controls\map-frame.png",
            525, y, 355, 34, "trainer row")
        tick := AddBookTick(page, 531, y + 8, CTBookDispatch.Bind(panel, "select", position))
        name := AddStyledButton(page, 552, y + 4, 321, 26, "", CTBookDispatch.Bind(panel, "select", position))
        SetAccessibleTextFont(name, "s12 Bold", LauncherThemeFont())
        ButtonFaces[name.Hwnd].CharacterName := true
        ButtonFaces[name.Hwnd].CharacterNameOffset := 0
        ButtonFaces[name.Hwnd].CharacterNameStart := 0
        ButtonFaces[name.Hwnd].CharacterNameOverflow := 0
        ButtonFaces[name.Hwnd].TextColor := 0xD0E4F2
        run := AddStyledButton(page, 697, y + 4, 52, 26, "Run", CTBookDispatch.Bind(panel, "run", position))
        edit := AddStyledButton(page, 753, y + 4, 53, 26, "Edit", CTBookDispatch.Bind(panel, "edit", position))
        remove := AddStyledButton(page, 810, y + 4, 64, 26, "Delete", CTBookDispatch.Bind(panel, "delete", position))
        for control in [tick, name, run, edit, remove]
            ButtonFaces[control.Hwnd].SolidBackground := 0xFF211A12
        for control in [run, edit, remove]
            ButtonFaces[control.Hwnd].DeferredAction := true
        panel.Rows.Push({Frame: frame, Tick: tick, Name: name, Run: run, Edit: edit, Delete: remove})
        panel.Controls.Push(frame, tick, name, run, edit, remove)
    }
    panel.Previous := AddStyledButton(page, 568, 419, 44, 30, "<", CTBookDispatch.Bind(panel, "previous", 0))
    panel.Next := AddStyledButton(page, 793, 419, 44, 30, ">", CTBookDispatch.Bind(panel, "next", 0))
    SetAccessibleTextFont(page, "s12 Norm c241408", LauncherMorrowindFont)
    panel.PageLabel := page.Add("Text", "x615 y419 w175 h30 Center BackgroundTrans", "")
    panel.Create := AddStyledButton(page, 596, 466, 213, 31, "Create Trainer", CTBookDispatch.Bind(panel, "create", 0))
    panel.Settings := AddStyledButton(page, 596, 511, 213, 31, "Trainer Settings", CTBookDispatch.Bind(panel, "settings", 0))
    ButtonFaces[panel.Create.Hwnd].DeferredAction := true
    ButtonFaces[panel.Settings.Hwnd].DeferredAction := true
    panel.Controls.Push(panel.Previous, panel.Next, panel.PageLabel, panel.Create, panel.Settings)
    HideNativeTrainerBookPanel(panel)
    return panel
}

HideNativeTrainerBookPanel(panel)
{
    panel.State := 0
    for control in panel.Controls
        SetBookControlVisible(control, false)
}

CTBookEmptyCopy()
{
    return "You don't have any custom trainers yet." Chr(10) 'Click "Create Trainer" below to add your first one.'
}

CTBookScale(panel)
{
    return panel.Page.HasOwnProp("OwnedContentScale") ? panel.Page.OwnedContentScale : 1.0
}

CTBookTextHeight(panel, control, width, minimum)
{
    scale := CTBookScale(panel)
    return Max(minimum, Ceil((MeasureAccessibleWrappedText(control, control.Text,
        Max(1, Round((width - 4) * scale))) + Max(2, Round(4 * scale))) / scale))
}

; The reusable row itself retains the complete name and native hover scroll.
; Keep the redundant state label on one line, even with a 48-character name.
CTBookDetailCaption(panel, prefix, name)
{
    width := Max(1, Round(351 * CTBookScale(panel)))
    caption := prefix name
    if MeasureAccessibleSingleLineText(panel.Detail, caption).Width <= width
        return caption
    while StrLen(name) && MeasureAccessibleSingleLineText(panel.Detail, prefix name Chr(0x2026)).Width > width
        name := SubStr(name, 1, -1)
    return prefix name Chr(0x2026)
}

CTBookButtonMetrics(panel, control, caption, width, height, padding := 8)
{
    scale := CTBookScale(panel)
    extent := MeasureAccessibleSingleLineText(control, caption)
    return {Width: Max(width, Ceil((extent.Width + Round(padding * scale)) / scale)),
        Height: Max(height, Ceil((extent.Height + Max(2, Round(4 * scale))) / scale))}
}

; Immutable logical geometry with five slots reserved on every page.
; Grow downward for the selected accessibility font rather than fitting it
; to a fixed box. The existing shared parchment/monitor gate owns expansion.
CTBookLayoutPlan(m)
{
    copyY := 45 + m.Heading + 5
    listY := Max(145, copyY + m.Copy + 8)
    helpY := Max(177, listY + m.ListHeading + 4)
    detailY := helpY + m.Help
    rowTop := detailY + m.Detail + 6
    rowH := Max(34, m.Row + 8), pitch := rowH + 1
    contentH := Max(5 * pitch - 1, 10 + 56 + 6 + m.EmptyTitle + 4 + m.EmptyCopy + 10)
    navY := Max(419, rowTop + contentH + 14)
    createY := Max(466, navY + m.Nav + 17)
    settingsY := Max(511, createY + m.Create + 14)
    runX := 874 - m.DeleteW - 4 - m.EditW - 4 - m.RunW
    return {CopyY: copyY, ListY: listY, HelpY: helpY, DetailY: detailY,
        RowTop: rowTop, RowH: rowH, Pitch: pitch, ContentH: contentH,
        NavY: navY, CreateY: createY, SettingsY: settingsY, RunX: runX,
        NameW: runX - 4 - 552, Extra: Max(0, settingsY + m.Settings + 14 - 575)}
}

CTBookMoveText(panel, control, x, y, w, h)
{
    scale := CTBookScale(panel)
    MoveMacroTextIfChanged(control, Round(x * scale), Round(y * scale), Round(w * scale), Round(h * scale))
}

CTBookMoveStyled(panel, control, x, y, w, h)
{
    global CharacterPage, ButtonFaces
    if IsObject(CharacterPage) && CharacterPage.Hwnd = panel.Page.Hwnd
        MoveMacroStyledIfChanged(control, x, y, w, h)
    else
    {
        scale := CTBookScale(panel)
        control.GetPos(&oldX, &oldY, &oldW, &oldH)
        x := Round(x * scale), y := Round(y * scale), w := Round(w * scale), h := Round(h * scale)
        if oldX != x || oldY != y || oldW != w || oldH != h
            MoveStyledButton(control, x, y, w, h)
    }
    ButtonFaces[control.Hwnd].NoAccessibleDownfit := true
}

CTBookFillPolygon(graphics, brush, points)
{
    coordinates := Buffer(points.Length * 8)
    for index, point in points
        NumPut("Int", point[1], "Int", point[2], coordinates, (index - 1) * 8)
    MapFrameCheck(DllCall("gdiplus\GdipFillPolygonI", "Ptr", graphics, "Ptr", brush,
        "Ptr", coordinates, "Int", points.Length, "Int", 0))
}

; Original native gold hammer-and-scroll glyph; the approved empty-state
; mockup is a visual reference, never a screenshot or shipped bitmap asset.
CTBookRenderEmptyIcon(width, height)
{
    InitButtonPainter()
    bitmap := 0, graphics := 0, handle := 0, brushes := [], pens := []
    try
    {
        MapFrameCheck(DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", width, "Int", height,
            "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bitmap))
        MapFrameCheck(DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bitmap, "Ptr*", &graphics))
        MapFrameCheck(DllCall("gdiplus\GdipSetPageUnit", "Ptr", graphics, "Int", 2))
        MapFrameCheck(DllCall("gdiplus\GdipGraphicsClear", "Ptr", graphics, "UInt", 0xFF211A12))
        MapFrameCheck(DllCall("gdiplus\GdipScaleWorldTransform", "Ptr", graphics,
            "Float", width / 80, "Float", height / 56, "Int", 0))
        MapFrameCheck(DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", graphics, "Int", 4))
        gold := MapFrameBrush(0xFFD2A65D, brushes)
        light := MapFrameBrush(0xFFE2C085, brushes)
        dark := MapFrameBrush(0xFF805D31, brushes)
        ink := MapFramePen(0xFF805D31, 1.5, pens)
        ; Hammer handle and beveled head.
        CTBookFillPolygon(graphics, dark, [[21,19],[39,36],[33,42],[16,25]])
        CTBookFillPolygon(graphics, gold, [[8,19],[17,6],[30,14],[20,28]])
        CTBookFillPolygon(graphics, light, [[8,19],[17,6],[21,9],[12,22]])
        ; Curled scroll and three engraved lines.
        CTBookFillPolygon(graphics, gold, [[41,13],[71,13],[76,17],[75,22],[69,24],
            [64,46],[60,50],[31,50],[26,46],[28,40],[36,40]])
        MapFrameCheck(DllCall("gdiplus\GdipFillEllipseI", "Ptr", graphics, "Ptr", light,
            "Int", 65, "Int", 13, "Int", 11, "Int", 11))
        MapFrameCheck(DllCall("gdiplus\GdipFillEllipseI", "Ptr", graphics, "Ptr", dark,
            "Int", 27, "Int", 40, "Int", 11, "Int", 10))
        for y in [26, 32, 38]
            MapFrameLine(graphics, ink, 44, y, 63 - (y - 26) // 3, y)
        MapFrameCheck(DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics))
        graphics := 0
        MapFrameCheck(DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", bitmap, "Ptr*", &handle, "UInt", 0xFF211A12))
        return handle
    }
    finally
    {
        if graphics
            DllCall("gdiplus\GdipDeleteGraphics", "Ptr", graphics)
        for brush in brushes
            DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
        for pen in pens
            DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
        if bitmap
            DllCall("gdiplus\GdipDisposeImage", "Ptr", bitmap)
    }
}

CTBookRefreshFrames(panel, layout)
{
    dpi := AccessibleLayoutDpi(panel.EmptyFrame), scale := CTBookScale(panel)
    width := Max(1, Round(Round(355 * scale) * dpi))
    height := Max(1, Round(Round(layout.RowH * scale) * dpi))
    emptyH := Max(1, Round(Round(layout.ContentH * scale) * dpi))
    iconW := Max(1, Round(Round(80 * scale) * dpi)), iconH := Max(1, Round(Round(56 * scale) * dpi))
    key := width "|" height "|" emptyH "|" iconW "|" iconH "|" scale "|" dpi
    if panel.HasOwnProp("FrameKey") && panel.FrameKey = key
        return
    path := A_ScriptDir "\assets\controls\map-frame.png"
    rowBitmap := 0, emptyBitmap := 0, iconBitmap := 0
    try
    {
        rowBitmap := RenderLauncherMapFrame(path, width, height, 0.38 * scale * dpi, 13, 0xFF211A12, true)
        emptyBitmap := RenderLauncherMapFrame(path, width, emptyH, 0.38 * scale * dpi, 13, 0xFF211A12, true)
        iconBitmap := CTBookRenderEmptyIcon(iconW, iconH)
        for row in panel.Rows
            row.Frame.Value := "*w0 *h0 HBITMAP:*" rowBitmap
        panel.EmptyFrame.Value := "*w0 *h0 HBITMAP:*" emptyBitmap
        panel.EmptyIcon.Value := "*w0 *h0 HBITMAP:*" iconBitmap
        panel.FrameKey := key
    }
    finally
        for bitmap in [rowBitmap, emptyBitmap, iconBitmap]
            if bitmap
                DllCall("gdi32\DeleteObject", "Ptr", bitmap)
}

CTBookReflow(panel, hasTrainers := true)
{
    global CharacterPage
    row := panel.Rows[1]
    run := CTBookButtonMetrics(panel, row.Run, "Run", 52, 26, 16)
    stop := CTBookButtonMetrics(panel, row.Run, "Stop", 52, 26, 16)
    edit := CTBookButtonMetrics(panel, row.Edit, "Edit", 53, 26, 16)
    remove := CTBookButtonMetrics(panel, row.Delete, "Delete", 64, 26, 16)
    name := CTBookButtonMetrics(panel, row.Name, "Ag", 26, 26)
    previous := CTBookButtonMetrics(panel, panel.Previous, "<", 44, 30)
    next := CTBookButtonMetrics(panel, panel.Next, ">", 44, 30)
    create := CTBookButtonMetrics(panel, panel.Create, "Create Trainer", 213, 31, 16)
    settings := CTBookButtonMetrics(panel, panel.Settings, "Trainer Settings", 213, 31, 16)
    m := {Heading: CTBookTextHeight(panel, panel.Heading, 355, 30),
        Copy: CTBookTextHeight(panel, panel.Description, 355, 57),
        ListHeading: CTBookTextHeight(panel, panel.ListHeading, 355, 28),
        Help: hasTrainers ? CTBookTextHeight(panel, panel.Help, 355, 24) : 0,
        Detail: panel.Detail.Text != "" ? CTBookTextHeight(panel, panel.Detail, 355, 24) : 0,
        EmptyTitle: CTBookTextHeight(panel, panel.EmptyTitle, 335, 28),
        EmptyCopy: CTBookTextHeight(panel, panel.Empty, 335, 48),
        Row: Max(run.Height, stop.Height, edit.Height, remove.Height, name.Height),
        RunW: Max(run.Width, stop.Width), EditW: edit.Width, DeleteW: remove.Width,
        Nav: Max(previous.Height, next.Height, CTBookTextHeight(panel, panel.PageLabel, 175, 30)),
        Create: create.Height, Settings: settings.Height}
    layout := CTBookLayoutPlan(m)
    if layout.NameW < 70 || previous.Width > 44 || next.Width > 44 || create.Width > 355 || settings.Width > 355
        throw Error("Trainer book captions exceed the available width.")
    if IsObject(CharacterPage) && CharacterPage.Hwnd = panel.Page.Hwnd
    {
        ; State-only worker updates must not repeat monitor allocation or
        ; leave the old Run/Stop state visible when geometry is unchanged.
        scale := CTBookScale(panel)
        needsAllocation := !panel.HasOwnProp("LayoutScale") || panel.LayoutScale != scale
            || !panel.HasOwnProp("Layout") || panel.Layout.Extra != layout.Extra
            || CharacterPage.BookMacroExtra != layout.Extra
            || CharacterPage.HasOwnProp("BookRestoringListArtwork")
        if needsAllocation && !SetCharacterBookLayoutExtra("Macros", layout.Extra)
            throw Error("Trainer book geometry could not fit the available Character Book. Choose a smaller Launcher Scale.")
        panel.LayoutScale := scale
    }
    CTBookRefreshFrames(panel, layout)
    for part in [[panel.Heading,45,m.Heading],[panel.Description,layout.CopyY,m.Copy],
        [panel.ListHeading,layout.ListY,m.ListHeading],[panel.Help,layout.HelpY,Max(1,m.Help)],
        [panel.Detail,layout.DetailY,Max(1,m.Detail)]]
        CTBookMoveText(panel, part[1], 525, part[2], 355, part[3])
    ruleScale := CTBookScale(panel)
    titleExtent := MeasureAccessibleSingleLineText(panel.ListHeading, panel.ListHeading.Text)
    CTDecorativeRuleMove(panel.ListRules, 525, layout.ListY, 355, m.ListHeading,
        Ceil(titleExtent.Width / ruleScale), ruleScale)
    CTBookMoveText(panel, panel.EmptyFrame, 525, layout.RowTop, 355, layout.ContentH)
    emptyTop := layout.RowTop + (layout.ContentH - 56 - 6 - m.EmptyTitle - 4 - m.EmptyCopy) // 2
    CTBookMoveText(panel, panel.EmptyIcon, 663, emptyTop, 80, 56)
    CTBookMoveText(panel, panel.EmptyTitle, 535, emptyTop + 62, 335, m.EmptyTitle)
    CTBookMoveText(panel, panel.Empty, 535, emptyTop + 66 + m.EmptyTitle, 335, m.EmptyCopy)
    CTBookMoveStyled(panel, panel.Previous, 568, layout.NavY, 44, m.Nav)
    CTBookMoveStyled(panel, panel.Next, 793, layout.NavY, 44, m.Nav)
    CTBookMoveText(panel, panel.PageLabel, 615, layout.NavY, 175, m.Nav)
    CTBookMoveStyled(panel, panel.Create, 703 - create.Width // 2, layout.CreateY, create.Width, m.Create)
    CTBookMoveStyled(panel, panel.Settings, 703 - settings.Width // 2, layout.SettingsY, settings.Width, m.Settings)
    panel.Layout := layout
    return {Geometry: layout, Metrics: m}
}

RenderNativeTrainerBookPanel(panel, snapshot, pageNumber, selectedId, activeId, idle, waiting := false, unavailable := false)
{
    global ButtonFaces
    state := CTBookPagePlan(snapshot, pageNumber, selectedId, activeId, idle)
    BeginInterfaceUpdate(0, "Refreshing Character Trainer...")
    try
    {
        panel.EmptyTitle.Text := unavailable ? "Trainer data unavailable" : "No Trainers Found"
        panel.Empty.Text := unavailable ? "Trainer data could not be read. Existing data was not changed." : CTBookEmptyCopy()
        panel.Detail.Text := ""
        ; The tick and inline controls identify the selection. Only actual
        ; worker status is retained, not the redundant selected-name caption.
        for row in state.Rows
            if row.CanStop
                panel.Detail.Text := waiting ? "Waiting for game session" : ""
        panel.PageLabel.Text := "Page " state.Page " / " state.Pages
        reflow := CTBookReflow(panel, !!snapshot.Profiles.Length), layout := reflow.Geometry, m := reflow.Metrics
        panel.State := state
        for control in [panel.Heading, panel.Description, panel.ListHeading,
            panel.Previous, panel.Next, panel.PageLabel, panel.Create, panel.Settings]
            SetBookControlVisible(control, true)
        SetBookControlVisible(panel.Help, !!snapshot.Profiles.Length)
        SetBookControlVisible(panel.Detail, panel.Detail.Text != "")
        for control in [panel.EmptyFrame, panel.EmptyIcon, panel.EmptyTitle, panel.Empty]
            SetBookControlVisible(control, !snapshot.Profiles.Length)
        for index, controls in panel.Rows
        {
            visible := index <= state.Rows.Length
            for control in [controls.Frame, controls.Tick, controls.Name, controls.Run, controls.Edit, controls.Delete]
                SetBookControlVisible(control, false)
            if !visible
                continue
            row := state.Rows[index], y := layout.RowTop + (index - 1) * layout.Pitch
            CTBookMoveText(panel, controls.Frame, 525, y, 355, layout.RowH)
            CTBookMoveStyled(panel, controls.Tick, 531, y + (layout.RowH - 18) // 2, 18, 18)
            nameW := row.Selected ? layout.NameW : 321
            CTBookMoveStyled(panel, controls.Name, 552, y + 4, nameW, m.Row)
            CTBookMoveStyled(panel, controls.Run, layout.RunX, y + 4, m.RunW, m.Row)
            CTBookMoveStyled(panel, controls.Edit, layout.RunX + m.RunW + 4, y + 4, m.EditW, m.Row)
            CTBookMoveStyled(panel, controls.Delete, 874 - m.DeleteW, y + 4, m.DeleteW, m.Row)
            face := ButtonFaces[controls.Name.Hwnd]
            extent := MeasureAccessibleSingleLineText(controls.Name, row.Name)
            overflow := Max(0, extent.Width - Round(nameW * CTBookScale(panel)) + 4)
            if controls.Name.Text != row.Name || face.CharacterNameOverflow != overflow
            {
                face.CharacterNameOverflow := overflow
                face.CharacterNameOffset := 0
                face.CharacterNameStart := 0
            }
            SetPaintedLabelText(controls.Name, row.Name)
            SetBookTick(controls.Tick, row.Selected)
            controls.Tick.Enabled := row.CanSelect
            controls.Name.Enabled := row.CanSelect
            SetPaintedLabelText(controls.Run, row.CanStop ? "Stop" : "Run")
            controls.Run.Enabled := row.CanRun || row.CanStop
            controls.Edit.Enabled := row.CanEdit
            controls.Delete.Enabled := row.CanDelete
            for control in [controls.Frame, controls.Tick, controls.Name]
                SetBookControlVisible(control, true)
            for control in [controls.Run, controls.Edit, controls.Delete]
                SetBookControlVisible(control, row.Selected)
        }
        panel.Previous.Enabled := state.Previous
        panel.Next.Enabled := state.Next
        panel.Create.Enabled := state.CanCreate
        panel.Settings.Enabled := state.CanSettings
    }
    finally EndInterfaceUpdate()
    return state
}
