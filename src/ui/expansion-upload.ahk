; User-initiated import of an official NP download after a plugin mismatch.
; The file picker does not imply that Discord or the server was verified.
UploadExpansionFromFile(args*)
{
    if PatchInProgress()
        return
    if ProcessExist("tes3mp.exe") || ProcessExist("openmw.exe") || ProcessExist("openmw-launcher.exe")
    {
        MsgBox("Close all TES3MP/OpenMW games before uploading the Expansion Pack.", "Expansion Pack", "Icon!")
        return
    }
    ; This trusted auto path is validated a second time after the native
    ; sender-PID and private ZIP-path checks in expansion-mismatch.ahk.
    ; Ordinary button/event callbacks still use the unchanged file picker.
    if args.Length = 3 && Type(args[1]) = "String" && args[2] = true
    {
        package := args[1]
        SplitPath(package, &filename, &folder)
        if StrLower(folder) != StrLower(A_AppData "\tes3np\expansion-downloads")
            || !RegExMatch(filename, "i)^tes3np-[0-9a-f]{32}\.zip$")
            || !FileExist(package)
        {
            LogLauncherEvent("EXPANSION | Rejected invalid automatic import source.")
            return
        }
        InstallSelectedExpansionPackage(package, true, args[3])
        return
    }
    ; One native Explorer-style picker handles ZIPs, extracted folders,
    ; and existing installed ESPs. ESP recovery never invokes the importer.
    ShowLauncherWindow(true)
    package := SelectExpansionPackagePath()
    if package != ""
        InstallSelectedExpansionPackage(package)
}

SelectExpansionPackagePath()
{
    global LauncherGui
    helper := BundledWorkerPath("select-expansion-package.ps1")
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    if helper = "" || !FileExist(helper) || !FileExist(powershell)
    {
        MsgBox("The Expansion Pack browser is unavailable. Rebuild TES3NP.",
            "Upload Expansion", "Icon!")
        return ""
    }
    resultPath := A_Temp "\tes3np-expansion-source-" DllCall("GetCurrentProcessId", "UInt") "-" A_TickCount ".txt"
    errorPath := resultPath ".error"
    package := ""
    try
    {
        command := '"' powershell '" -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File "'
            . helper '" -ResultFile "' resultPath '" -OwnerHwnd ' LauncherGui.Hwnd
        exitCode := RunWait(command, , "Hide")
        if exitCode != 0
        {
            detail := FileExist(errorPath) ? FileRead(errorPath, "UTF-8") : "The native browser could not be opened."
            throw Error(detail)
        }
        if FileExist(resultPath)
        {
            package := Trim(FileRead(resultPath, "UTF-8"), Chr(13) Chr(10))
            SplitPath(package, , , &extension)
            if !DirExist(package) && !(FileExist(package) && (StrLower(extension) = "zip"
                || ExpansionPackIsEspSelection(package)))
                throw Error("Choose an existing Expansion Pack ZIP, ESP or extracted folder.")
        }
    }
    catch Error as err
    {
        LogLauncherEvent("EXPANSION | Native package picker failed (" Type(err) ").")
        reason := SanitizeDiagnosticText(err.Message)
        if reason = ""
            reason := "The native browser could not be opened."
        MsgBox("Could not choose the Expansion Pack: " reason,
            "Upload Expansion", "Icon!")
        package := ""
    }
    finally
    {
        try FileDelete(resultPath)
        try FileDelete(errorPath)
    }
    return package
}

ExpansionPackIsEspSelection(package)
{
    SplitPath(package, &name)
    return StrLower(name) = "np expansion pack.esp" && FileExist(package) && !DirExist(package)
}

RecoverSelectedExpansionPack(package)
{
    if PatchInProgress() || !CanUseNPLauncher()
        return
    if ProcessExist("tes3mp.exe") || ProcessExist("openmw.exe") || ProcessExist("openmw-launcher.exe")
    {
        MsgBox("Close all TES3MP/OpenMW games before recovering the Expansion Pack.", "Expansion Pack", "Icon!")
        return
    }
    config := PatchConfigurationPath()
    if !ExpansionPackContainsPath(ExpansionPackEspPaths(FindMorrowindFolder(config), config), package)
    {
        MsgBox("The selected ESP is not in the detected Morrowind Data Files or an active OpenMW data folder."
            . "`n`nChoose the installed ESP, or configure its data folder in OpenMW first.", "Expansion Pack", "Icon!")
        return
    }
    enabled := ExpansionPackInLoadOrder(config)
    continuation := (*) => ApplyExpansionPackToggle(true)
    if enabled
        continuation := (*) => RefreshExpansionPackToggle()
    TES3MPCheckExpansionBeforeAction(config, continuation, false, enabled, package)
}

InstallSelectedExpansionPackage(package, autoApproved := false, officialPack := 0)
{
    ; Standalone ESPs selected by the user are recovery sources, not imports.
    if !autoApproved && !DirExist(package) && ExpansionPackIsEspSelection(package)
    {
        RecoverSelectedExpansionPack(package)
        return
    }
    ; Revalidate the approved automatic download after any deferred setup.
    if autoApproved
    {
        SplitPath(package, &downloadName, &downloadFolder)
        if StrLower(downloadFolder) != StrLower(A_AppData "\tes3np\expansion-downloads")
            || !RegExMatch(downloadName, "i)^tes3np-[0-9a-f]{32}\.zip$")
            || !FileExist(package) || !IsObject(officialPack) || officialPack.Package !== package
            || !RegExMatch(officialPack.Checksum, "i)^[0-9a-f]{8}$")
            || !RegExMatch(officialPack.ZipSHA256, "i)^[0-9a-f]{64}$")
        {
            LogLauncherEvent("EXPANSION | Deferred ZIP validation failed.")
            return
        }
    }
    if PatchInProgress()
        return
    if ProcessExist("tes3mp.exe") || ProcessExist("openmw.exe") || ProcessExist("openmw-launcher.exe")
    {
        MsgBox("Close all TES3MP/OpenMW games before uploading the Expansion Pack.", "Expansion Pack", "Icon!")
        return
    }
    config := PatchConfigurationPath()
    ; Morrowind may have been removed while Discord was downloading.
    morrowind := FindMorrowindFolder(config)
    if morrowind = ""
    {
        deferred := DeferExpansionInstallForMissingMorrowind(package, autoApproved, officialPack)
        if deferred = -1
            return false
        if deferred
            return true
        ; Setup may have discovered a valid installation since the first check.
        morrowind := FindMorrowindFolder(config)
        if morrowind = ""
            return false
    }
    if !autoApproved && MsgBox("Install the selected NP Expansion Pack into this Morrowind installation?"
        . Chr(10) Chr(10) "Existing files will be backed up before being replaced. "
        . "Choose only downloads from the official Nerevarine Prophecies Discord server. "
        . "TES3NP cannot guarantee the download matches the live server.", "Upload Expansion", "YesNo Icon?") != "Yes"
        return
    config := PrepareExpansionOpenMWConfiguration(config, morrowind)
    if config = ""
        return false
    ShowLauncherWindow(true)
    if autoApproved
    {
        return StartExpansionImportWorker(package, morrowind, config, package, officialPack)
    }
    else
        StartExpansionImportWorker(package, morrowind, config)
}

DeferExpansionInstallForMissingMorrowind(package, autoApproved, officialPack)
{
    LogLauncherEvent("EXPANSION | Missing Morrowind after ZIP download; opening setup prompt.")
    return CheckFirstRunMorrowind(false, {Package: package, Approved: autoApproved, OfficialPack: officialPack})
}

ResumeDeferredExpansionInstall(package, autoApproved, officialPack)
{
    global ExpansionAutoImportStarting, PatchJob
    transferred := false
    try transferred := InstallSelectedExpansionPackage(package, autoApproved, officialPack)
    finally
    {
        if autoApproved
        {
            workerOwnsZip := IsObject(PatchJob) && PatchJob.HasOwnProp("AutoDownloadedZip")
                && PatchJob.AutoDownloadedZip = package
            if !transferred && !workerOwnsZip
            {
                SplitPath(package, &name, &folder)
                if StrLower(folder) = StrLower(A_AppData "\tes3np\expansion-downloads")
                    && RegExMatch(name, "i)^tes3np-[0-9a-f]{32}\.zip$")
                    try FileDelete(package)
            }
            officialPack.ResumePending := false
            ExpansionAutoImportStarting -= 1
        }
    }
}

StartExpansionImportWorker(package, morrowind, config, autoDownloadedZip := "", officialPack := 0)
{
    global AppDataDirectory, LauncherGui, PatchJob, PatchFrame, InterfaceLoadingText, Client
    if Client.Enabled || PatchInProgress()
        return false
    if !RecoverExpansionImports()
        return false
    helper := BundledWorkerPath("import-expansion-pack.ps1")
    powershell := A_WinDir "\System32\WindowsPowerShell\v1.0\powershell.exe"
    if helper = "" || !FileExist(helper) || !FileExist(powershell)
    {
        MsgBox("Expansion Pack import worker is unavailable. Rebuild TES3NP.", "Upload Expansion", "Icon!")
        return false
    }
    jobFolder := ""
    previousCritical := Critical("On")
    failure := 0
    try
    {
        ; Keep the launch check and worker registration together.
        if Client.Enabled || !CanUseNPLauncher(false)
            return false
        jobFolder := AppDataDirectory "\expansion-imports\" NewLauncherFileId()
        DirCreate(jobFolder)
        command := '"' powershell '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' helper '"'
            . ' -Package "' package '" -MorrowindFolder "' morrowind '" -ConfigFile "' config '" -JobFolder "' jobFolder '"'
        if autoDownloadedZip != ""
            command .= ' -ExpectedZipSHA256 ' officialPack.ZipSHA256 ' -ExpectedEspCRC32 ' officialPack.Checksum
        InterfaceLoadingText := "Waiting for Jiub..."
        PatchFrame := CaptureInterfaceFrame(LauncherGui, true)
        LauncherGui.Opt("+Disabled")
        if BundledWorkerPath("import-expansion-pack.ps1") != helper
            throw Error("Expansion Pack import worker could not be verified. Restart TES3NP.")
        Run(command, , "Hide", &pid)
        handle := DllCall("OpenProcess", "UInt", 0x101000, "Int", false, "UInt", pid, "Ptr")
        PatchJob := {PID: pid, Handle: handle, Folder: jobFolder,
            MorrowindFolder: morrowind, ConfigFile: config,
            AutoDownloadedZip: autoDownloadedZip}
        if autoDownloadedZip != ""
            PatchJob.OfficialPack := officialPack
        SetTimer(CheckPatchWorker, 50)
    }
    catch Error as err
    {
        if jobFolder != "" && !IsObject(PatchJob)
            try DirDelete(jobFolder)
        LauncherGui.Opt("-Disabled")
        if IsObject(PatchFrame)
            ReleaseCapturedInterfaceFrame(PatchFrame)
        PatchFrame := 0
        failure := err
    }
    finally Critical(previousCritical)
    if IsObject(failure)
    {
        LogLauncherEvent("EXPANSION | Import worker launch failed (" Type(failure) ").")
        reason := SanitizeDiagnosticText(failure.Message)
        MsgBox("Could not start Expansion Pack import: " (reason != "" ? reason : Type(failure)), "Upload Expansion", "Icon!")
        return false
    }
    LogLauncherEvent("EXPANSION | Local Expansion Pack import started.")
    return true
}
