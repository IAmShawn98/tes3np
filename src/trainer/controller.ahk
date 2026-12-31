; Native Trainer book/controller. The fixed worker supplies three typed
; callbacks (state, start, stop) and a validated binding-label snapshot.
; Normal navigation mounts this controller without opening a worker.
; No extension script path or arbitrary dispatch is accepted.

CTCreateBookController(page, worker, render := true)
{
    unavailable := false
    try snapshot := CTStorageLoad()
    catch
    {
        snapshot := CTStorageEmpty()
        unavailable := true
    }
    controller := {Page: page, Worker: worker, Snapshot: snapshot, PageNumber: 1,
        Selected: 0, Panel: 0, Modal: 0, Busy: false, Unavailable: unavailable}
    controller.Panel := BuildNativeTrainerBookPanel(page, CTBookControllerCommand.Bind(controller))
    if render
        CTBookControllerRefresh(controller)
    return controller
}

CTBookWorkerState(controller)
{
    state := controller.Worker.State.Call()
    if !IsObject(state) || !state.HasOwnProp("Idle") || !state.HasOwnProp("ActiveId")
        throw Error("Trainer worker status is unavailable.")
    return state
}

CTBookControllerCanEdit(controller)
{
    global LauncherDataResetting
    if LauncherDataResetting || controller.Unavailable
        return false
    try return !!CTBookWorkerState(controller).Idle
    catch
        return false
}

CTBookControllerRefresh(controller)
{
    state := CTBookWorkerState(controller)
    waiting := state.HasOwnProp("Phase") && state.Phase = "waiting"
    view := RenderNativeTrainerBookPanel(controller.Panel, controller.Snapshot,
        controller.PageNumber, controller.Selected, state.ActiveId, state.Idle, waiting, controller.Unavailable)
    controller.PageNumber := view.Page
    controller.Selected := view.Selected
    if controller.Unavailable
    {
        controller.Panel.Create.Enabled := false
        controller.Panel.Settings.Enabled := false
        controller.Panel.State.CanCreate := false
        controller.Panel.State.CanSettings := false
    }
}

CTBookControllerChanged(controller, saved, id)
{
    controller.Snapshot := saved
    if id
    {
        index := CTStorageFind(saved, id)
        controller.Selected := id, controller.PageNumber := Ceil(index / 5)
    }
    controller.Modal := 0
    CTBookControllerRefresh(controller)
}

CTBookControllerCommand(controller, action, id)
{
    global LauncherDataResetting
    if controller.Busy || (controller.Unavailable && action != "stop") || (LauncherDataResetting && action != "stop") || (IsObject(controller.Modal) && !controller.Modal.Closed)
        return
    controller.Busy := true
    try
    {
        ; Stop is a lifetime command, not a data mutation. Never make it
        ; depend on a successful library read or current on-disk contents.
        if action = "stop"
        {
            state := CTBookWorkerState(controller)
            if state.Idle || state.ActiveId != id
                throw Error("This Trainer is not active.")
            controller.Worker.Stop.Call(id)
            CTBookControllerRefresh(controller)
            return
        }
        current := CTStorageLoad()
        if !CTStorageSame(current, controller.Snapshot)
        {
            controller.Snapshot := current, controller.Selected := 0
            CTBookControllerRefresh(controller)
            throw Error("Trainer library changed. Select a Trainer again.")
        }
        state := CTBookWorkerState(controller)
        if !state.Idle
            throw Error("Stop the active Trainer before changing the library.")
        if action = "page"
        {
            controller.PageNumber := id, controller.Selected := 0
            CTBookControllerRefresh(controller)
            return
        }
        if action = "settings"
        {
            controller.Modal := CTOpenTrainerSettings(controller.Page, current,
                CTBookControllerCanEdit.Bind(controller), CTBookControllerChanged.Bind(controller))
            return
        }
        if action = "create"
        {
            controller.Modal := CTOpenTrainerEditor(controller.Page, current, 0,
                CTBookControllerCanEdit.Bind(controller), CTBookControllerChanged.Bind(controller),
                controller.Worker.Labels.Call())
            return
        }
        index := CTStorageFind(current, id)
        if !index
            throw Error("Trainer no longer exists.")
        if action = "select"
        {
            controller.Selected := controller.Selected = id ? 0 : id
            CTBookControllerRefresh(controller)
            return
        }
        if controller.Selected != id
            throw Error("Select the Trainer first.")
        else if action = "run"
        {
            ; The controller passes only a canonical validated record/library
            ; to the fixed worker. The worker must independently authorize input.
            record := current.Profiles[index]
            if !CTRecordValid(record, current.Toggle, current.Restart)
                throw Error("Review the Trainer configuration before running.")
            controller.Worker.Start.Call(record, current.Toggle, current.Restart)
        }
        else if action = "edit"
        {
            controller.Modal := CTOpenTrainerEditor(controller.Page, current, id,
                CTBookControllerCanEdit.Bind(controller), CTBookControllerChanged.Bind(controller),
                controller.Worker.Labels.Call())
            return
        }
        else if action = "delete"
        {
            controller.Page.Opt("+OwnDialogs")
            if MsgBox("Delete Trainer " current.Profiles[index].Name "?", "Character Trainer", "YesNo Icon?") != "Yes"
                return
            if !CTBookControllerCanEdit(controller)
                throw Error("Trainer is no longer idle.")
            controller.Snapshot := CTStorageDeleteRecord(current, id), controller.Selected := 0
        }
        else
            throw Error("Unsupported Trainer action.")
        CTBookControllerRefresh(controller)
    }
    catch as err
    {
        controller.Page.Opt("+OwnDialogs")
        MsgBox(err.Message, "Character Trainer", "Icon!")
    }
    finally controller.Busy := false
}

CTHideBookController(controller)
{
    if IsObject(controller.Modal) && !controller.Modal.Closed
        CTDialogClose(controller.Modal)
    controller.Modal := 0
    HideNativeTrainerBookPanel(controller.Panel)
}
