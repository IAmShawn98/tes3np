#Requires AutoHotkey v2.0
#SingleInstance Off
; Native, inert files only. No game process, real AppData or network.
#Include ..\src\app\client-detection.ahk
#Include ..\src\app\bundled-resource-cache.ahk

global AppDataDirectory := ""
global FixtureCount := 0

FixtureAssert(ok, label)
{
    global FixtureCount
    if !ok
        throw Error(label)
    FixtureCount += 1
    FileAppend("PASS | " label "`n", "*", "UTF-8")
}

FixtureWrite(path, contents)
{
    file := FileOpen(path, "w", "UTF-8-RAW")
    try file.Write(contents)
    finally file.Close()
}

FixtureReject(action, label)
{
    failed := false
    try action.Call()
    catch
        failed := true
    FixtureAssert(failed, label)
}

; The production dependencies below have no launcher side effects in this
; standalone fixture. GUID allocation and path resolution match the launcher.
NewLauncherFileId()
{
    uuid := Buffer(16, 0)
    if DllCall("ole32\CoCreateGuid", "Ptr", uuid, "Int") != 0
        throw Error("Could not allocate a unique file identifier.")
    id := ""
    Loop 16
        id .= Format("{:02x}", NumGet(uuid, A_Index - 1, "UChar"))
    return id
}

GetFullPath(path)
{
    size := DllCall("Kernel32\GetFullPathNameW", "Str", path, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt")
    if !size
        throw Error("Unable to resolve the full file path.")
    pathBuffer := Buffer(size * 2, 0)
    if !DllCall("Kernel32\GetFullPathNameW", "Str", path, "UInt", size, "Ptr", pathBuffer, "Ptr", 0, "UInt")
        throw Error("Unable to resolve the full file path.")
    return StrGet(pathBuffer)
}

LogLauncherEvent(message)
{
    ; No real diagnostic files.
}

root := "", owned := false, operation := 0, result := 1
try
{
    root := GetFullPath(A_Temp "\tes3np-client-fixture-" NewLauncherFileId())
    ResourceEnsureDirectory(root, true)
    owned := true
    AppDataDirectory := root "\profile"
    ResourceEnsureDirectory(AppDataDirectory, true)
    bundled := root "\bundled", selected := root "\selected", overrides := root "\overrides"
    for folder in [bundled, selected, overrides]
        ResourceEnsureDirectory(folder, true)
    for name in ["tes3mp.exe", "tes3mp-client-default.cfg", "defaults.bin", "openmw.cfg", "one.dll"]
        FixtureWrite(bundled "\" name, "bundled-" name)
    FixtureWrite(selected "\tes3mp.exe", "custom-exe")
    FixtureWrite(overrides "\tes3mp.exe", "override-exe")
    FixtureWrite(overrides "\one.dll", "AAAA")
    source := selected "\tes3mp.exe"
    operation := ClientCacheEnter()
    FixtureReject(ClientCacheEnter, "Reentrant transaction refused")
    tick := A_TickCount
    initial := ClientSelectVerifiedGeneration(operation.Root, bundled, "", source)
    cold := A_TickCount - tick
    FixtureAssert(FileRead(initial.Folder "\tes3mp.exe") = "custom-exe", "EXE only precedence")
    tick := A_TickCount
    reuse := ClientSelectVerifiedGeneration(operation.Root, bundled, "", source)
    warm := A_TickCount - tick
    FixtureAssert(reuse.Folder = initial.Folder, "Verified generation reuse")
    FileAppend("TIMING | inert cold " cold " ms | warm " warm " ms`n", "*", "UTF-8")
    merged := ClientSelectVerifiedGeneration(operation.Root, bundled, overrides, "")
    FixtureAssert(FileRead(merged.Folder "\one.dll") = "AAAA"
        && FileRead(merged.Folder "\tes3mp.exe") = "override-exe", "Merged override precedence")
    snapshot := ClientBuildManifest(bundled, overrides, "")
    stamp := FileGetTime(overrides "\one.dll", "M")
    FixtureWrite(overrides "\one.dll", "BBBB")
    FileSetTime(stamp, overrides "\one.dll")
    stage := root "\mutation-stage"
    ResourceEnsureDirectory(stage, true)
    FixtureReject(ClientCopySnapshot.Bind(snapshot, stage), "Same-size timestamp mutation rejects staging")
    changed := ClientSelectVerifiedGeneration(operation.Root, bundled, overrides, "")
    FixtureAssert(changed.Version != merged.Version && changed.Folder != merged.Folder
        && FileRead(merged.Folder "\one.dll") = "AAAA", "Changed source preserves previous generation")
    FixtureWrite(changed.Folder "\tes3mp.exe", "tampered")
    FixtureAssert(!ValidateManagedClientDispatch(changed.Folder "\tes3mp.exe", changed),
        "Delayed dispatch rejects modified executable")
    repaired := ClientSelectVerifiedGeneration(operation.Root, bundled, overrides, "")
    FixtureAssert(repaired.Folder != changed.Folder && FileRead(changed.Folder "\tes3mp.exe") = "tampered",
        "Corrupt generation replaced only by sibling")
    FileDelete(repaired.Folder "\one.dll")
    FixtureAssert(!ValidateManagedClientDispatch(repaired.Folder "\tes3mp.exe", repaired),
        "Missing dependency rejects dispatch")
    repaired2 := ClientSelectVerifiedGeneration(operation.Root, bundled, overrides, "")
    FixtureWrite(repaired2.Folder "\unexpected.dll", "extra")
    FixtureAssert(!ValidateManagedClientDispatch(repaired2.Folder "\tes3mp.exe", repaired2),
        "Unexpected file rejects dispatch")
    repaired3 := ClientSelectVerifiedGeneration(operation.Root, bundled, overrides, "")
    FixtureAssert(ValidateManagedClientDispatch(repaired3.Folder "\tes3mp.exe", repaired3),
        "Fresh complete generation accepts dispatch")
    FixtureWrite(repaired3.Folder "\resource-version.txt", "wrong-marker")
    FixtureAssert(!ValidateManagedClientDispatch(repaired3.Folder "\tes3mp.exe", repaired3),
        "Modified marker rejects dispatch")
    newer := ClientBuildManifest(bundled, overrides, "")
    version := ClientManifestVersion(newer)
    stage2 := root "\membership-stage"
    ResourceEnsureDirectory(stage2, true)
    FixtureWrite(overrides "\new.dll", "new")
    FixtureReject(ClientExtractSnapshot.Bind(newer, version, bundled, overrides, "", stage2),
        "Added source rejects captured publication")
    FileDelete(overrides "\new.dll")
    stage3 := root "\missing-stage"
    ResourceEnsureDirectory(stage3, true)
    FileDelete(overrides "\one.dll")
    FixtureReject(ClientCopySnapshot.Bind(newer, stage3), "Disappearing source rejects staging")
    FixtureWrite(overrides "\one.dll", "BBBB")
    FixtureReject(ClientRelativeName.Bind("..\escape.dll"), "Traversal name rejects")
    held := DllCall("Kernel32\CreateFileW", "WStr", overrides "\one.dll", "UInt", 0x80000000,
        "UInt", 0, "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
    if held = -1
        throw Error("Cannot acquire fixture file lock.")
    try FixtureReject(ClientBuildManifest.Bind(bundled, overrides, ""), "Unreadable source fails closed")
    finally DllCall("Kernel32\CloseHandle", "Ptr", held)
    FileDelete(bundled "\defaults.bin")
    FixtureReject(ClientBuildManifest.Bind(bundled, overrides, ""), "Missing required runtime rejects")
    FixtureWrite(bundled "\defaults.bin", "bundled-defaults.bin")
    FixtureWrite(overrides "\resource-version.txt", "spoof")
    FixtureReject(ClientBuildManifest.Bind(bundled, overrides, ""), "Reserved marker rejects")
    FileDelete(overrides "\resource-version.txt")
    ClientCacheLeave(operation)
    operation := 0
    ; Exercise real override installer, prefix mapping and saved recovery.
    FixtureAssert(ClientOverrideManifest(source, overrides)["tes3mp.exe"].Hash = SHA256File(source),
        "Explicit executable wins dependency folder executable")
    mygui := root "\mygui"
    ResourceEnsureDirectory(mygui, true)
    FixtureWrite(mygui "\test.layout", "layout")
    FixtureAssert(InstallCustomClientOverrides(source, mygui), "Saved override install")
    active := GetCustomOverrideFolder()
    FixtureAssert(FileRead(active "\resources\mygui\test.layout") = "layout"
        && FileRead(source) = "custom-exe", "Mygui prefix and original preserved")
    FixtureWrite(source, "other-exe")
    FixtureAssert(InstallCustomClientOverrides(source), "Second saved override install")
    FixtureAssert(FileRead(AppDataDirectory "\custom-client\previous\tes3mp.exe") = "custom-exe",
        "Previous saved override retained")
    ; Simulate interruption after active was moved aside, using only fixture paths.
    ClientMoveDirectory(active, AppDataDirectory "\custom-client\fixture-retired")
    RecoverCustomClientOverrides()
    FixtureAssert(FileRead(active "\tes3mp.exe") = "custom-exe", "Interrupted override recovery")
    ; Match the failed representative benchmark's 105-character profile
    ; (97-character test root plus mode), with its 61-character relative file.
    AppDataDirectory := root "\"
    Loop Max(1, 105 - StrLen(AppDataDirectory))
        AppDataDirectory .= "p"
    ResourceEnsureDirectory(AppDataDirectory, true)
    ResourceEnsureDirectory(bundled "\resources", true)
    ResourceEnsureDirectory(bundled "\resources\mygui", true)
    longName := "resources\mygui\openmw_interactive_messagebox_longtest.layout"
    FixtureWrite(bundled "\" longName, "representative-layout")
    operation := ClientCacheEnter()
    manifest := ClientBuildManifest(bundled, "", source)
    version := ClientManifestVersion(manifest)
    legacy := operation.Root "\v-" version
    ResourceEnsureDirectory(legacy, true)
    FixtureWrite(legacy "\retained.txt", "legacy")
    ; Force two distinct complete identities into the same compact bucket.
    wrongVersion := SubStr(version, 1, 24) . (SubStr(version, 25, 1) = "a" ? "b" : "a") . SubStr(version, 26)
    falseGeneration := ResourceSelectGeneration(operation.Root, manifest, wrongVersion,
        ClientCopySnapshot.Bind(manifest), true)
    compact := ClientSelectVerifiedGeneration(operation.Root, bundled, "", source)
    FixtureAssert(compact.Folder != falseGeneration && ResourceMarkerMatches(falseGeneration, wrongVersion)
        && ResourceMarkerMatches(compact.Folder, version), "Compact bucket collision rejected by full marker")
    FixtureAssert(FileRead(legacy "\retained.txt") = "legacy", "Legacy full-name cache retained")
    FixtureAssert(StrLen(legacy "\g-00000000000000000000000000000000\" longName) > 259
        && StrLen(compact.Folder "\" longName) <= 259
        && ValidateManagedClientDispatch(compact.Folder "\tes3mp.exe", compact),
        "Representative long profile EXE-only generation")
    warmLong := ClientSelectVerifiedGeneration(operation.Root, bundled, "", source)
    FixtureAssert(warmLong.Folder = compact.Folder, "Long profile warm reuse")
    tooLong := operation.Root "\"
    Loop 260
        tooLong .= "p"
    FixtureReject(ClientAssertPathBudget.Bind(manifest, tooLong), "Over-budget path rejected before staging")
    ClientCacheLeave(operation)
    operation := 0
    FixtureAssert(InstallCustomClientOverrides(source, mygui), "Long profile merged override install")
    operation := ClientCacheEnter()
    longMerged := ClientSelectVerifiedGeneration(operation.Root, bundled, GetCustomOverrideFolder(), "")
    FixtureAssert(FileRead(longMerged.Folder "\resources\mygui\test.layout") = "layout"
        && ValidateManagedClientDispatch(longMerged.Folder "\tes3mp.exe", longMerged),
        "Long profile merged dispatch")
    ClientCacheLeave(operation)
    operation := 0
    FileAppend("COMPLETE | Custom client cache fixtures | " FixtureCount "`n", "*", "UTF-8")
    result := 0
}
catch Error as err
    FileAppend("FAIL | Custom client cache fixtures: " err.Message "`n", "**", "UTF-8")
finally
{
    if IsObject(operation)
        ClientCacheLeave(operation)
    if owned && ResourcePlainDirectory(root)
        try DirDelete(root, true)
}
ExitApp(result)
