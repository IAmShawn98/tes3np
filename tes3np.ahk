#Requires AutoHotkey v2.0
#SingleInstance Force

; Shared state is initialized before the modules and launcher lifecycle.
#Include src\state.ahk
#Include src\data\file-identity.ahk
#Include src\data\settings-transaction.ahk
#Include src\data\settings.ahk
#Include src\data\backup.ahk
#Include src\data\portable-backup.ahk
#Include src\game\session.ahk
#Include src\game\expansion-mismatch.ahk
#Include src\ui\renderer.ahk
#Include src\ui\windows.ahk
#Include src\ui\gold-prompts.ahk
#Include src\ui\controls.ahk
#Include src\ui\loading.ahk
#Include src\ui\login-progress.ahk
#Include src\ui\launcher-event-artwork.ahk
#Include src\ui\launcher-carousel.ahk
#Include src\ui\front-page.ahk
#Include src\ui\actions.ahk
#Include src\ui\embedded-chat.ahk
#Include src\ui\server-map.ahk
#Include src\ui\happy-hour.ahk
#Include src\ui\characters.ahk
#Include src\data\list-value-model.ahk
#Include src\data\list-view-model.ahk
#Include src\ui\ordered-list.ahk
#Include src\ui\session-overlay.ahk
#Include src\ui\macros.ahk
#Include src\trainer\bindings.ahk
#Include src\trainer\binding-config.ahk
#Include src\trainer\model.ahk
#Include src\trainer\worker-protocol.ahk
#Include src\trainer\worker-state.ahk
#Include src\trainer\worker-actions.ahk
#Include src\trainer\worker-lifetime.ahk
#Include src\trainer\worker-transport.ahk
#Include src\trainer\worker-host.ahk
#Include src\trainer\launcher.ahk
#Include src\trainer\overlay.ahk
#Include src\trainer\storage.ahk
#Include src\trainer\book.ahk
#Include src\trainer\draft.ahk
#Include src\trainer\logs.ahk
#Include src\trainer\dialogs.ahk
#Include src\trainer\action-list.ahk
#Include src\trainer\controller.ahk
#Include src\trainer\editor-model.ahk
#Include src\ui\extension-catalog.ahk
#Include src\ui\extension-environment.ahk
#Include src\ui\patcher.ahk
#Include src\ui\expansion-upload.ahk
#Include src\ui\launcher-settings.ahk
#Include src\ui\launcher-layout.ahk
#Include src\ui\update-notes.ahk
#Include src\ui\update-dialogs.ahk
#Include src\ui\v016-refinements.ahk
#Include src\ui\bug-report.ahk
#Include src\app\client-detection.ahk
#Include src\app\bundled-resource-cache.ahk
#Include src\app\update-metadata.ahk
#Include src\app\update-check.ahk
#Include src\app\update-install.ahk
#Include src\app\diagnostics.ahk
#Include src\data\cleanup.ahk
#Include src\app\bootstrap.ahk
#Include scripts\trainer-model-fixtures.ahk
#Include scripts\trainer-storage-fixtures.ahk
#Include scripts\trainer-dialog-fixtures.ahk
#Include scripts\trainer-worker-fixtures.ahk
#Include scripts\launcher-smoke-tests.ahk

; Native paint notifications must remain eligible inside timer callbacks.
Thread("Interrupt", 0)
CoordMode("Mouse", "Screen")
if A_Args.Length && A_Args[1] = "--check"
{
    CheckNativeTrainerModel()
    CheckNativeTrainerStorage()
    CheckNativeTrainerDraft()
    CheckNativeTrainerLogs()
    CheckNativeTrainerWorker()
    CheckNativeTrainerHost()
    CheckNativeTrainerOverlay()
}
if A_Args.Length = 1 && A_Args[1] == "--check-trainer-worker"
    ExitApp(CTHostVerifyWorkerFile() ? 0 : 1)
RunLauncherChecks(A_Args)

; An updater restart validates its pending state and confirms only after startup.
updateStatePath := GetPendingUpdateStatePath()

; The Windows packager replaces this marker with bundled resource initialization.
; @bundled-resource-setup@

if updateStatePath = ""
    RecoverInterruptedLauncherUpdate()
StartLauncher()
if updateStatePath != ""
    ConfirmUpdatedLauncherStartup(updateStatePath)
