; Native Character Trainer book view. The controller supplies the library
; snapshot, selection and verified worker state. This view never starts input
; or writes a profile. It becomes the right page when the controller is wired.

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
    SetAccessibleTextFont(page, "s11 Norm c241408", LauncherMorrowindFont)
    panel.Help := page.Add("Text", "x525 y177 w355 h24 Center BackgroundTrans", "Click one of your custom trainers below to get started.")
    panel.Detail := page.Add("Text", "x525 y201 w355 h24 Center BackgroundTrans", "")
    panel.Empty := page.Add("Text", "x525 y280 w355 h48 Center BackgroundTrans", "No trainers found. Create a trainer to get started.")
    panel.Controls.Push(panel.Heading, panel.Description, panel.ListHeading, panel.Help, panel.Detail, panel.Empty)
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

RenderNativeTrainerBookPanel(panel, snapshot, pageNumber, selectedId, activeId, idle)
{
    state := CTBookPagePlan(snapshot, pageNumber, selectedId, activeId, idle)
    BeginInterfaceUpdate(0, "Refreshing Character Trainer...")
    try
    {
        panel.State := state
        for control in [panel.Heading, panel.Description, panel.ListHeading, panel.Help,
            panel.Detail, panel.Previous, panel.Next, panel.PageLabel, panel.Create, panel.Settings]
            SetBookControlVisible(control, true)
        SetBookControlVisible(panel.Empty, !snapshot.Profiles.Length)
        panel.Detail.Text := ""
        for index, controls in panel.Rows
        {
            visible := index <= state.Rows.Length
            for control in [controls.Frame, controls.Tick, controls.Name, controls.Run, controls.Edit, controls.Delete]
                SetBookControlVisible(control, false)
            if !visible
                continue
            row := state.Rows[index], y := 231 + (index - 1) * 35
            MoveStyledButton(controls.Name, 552, y + 4, row.Selected ? 141 : 321, 26)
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
            if row.Selected
                panel.Detail.Text := (row.CanStop ? "Running: " : "Selected: ") row.Name
        }
        panel.PageLabel.Text := "Page " state.Page " / " state.Pages
        panel.Previous.Enabled := state.Previous
        panel.Next.Enabled := state.Next
        panel.Create.Enabled := state.CanCreate
        panel.Settings.Enabled := state.CanSettings
    }
    finally EndInterfaceUpdate()
    return state
}
