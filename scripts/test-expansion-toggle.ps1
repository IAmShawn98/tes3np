# Disposable Windows regression for the user-installed NP Expansion Pack toggle.
# Never touches the real game, player config, old packs or rollback journals.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Join-Path $env:TEMP ('tes3np-toggle-fixture-' + [guid]::NewGuid().ToString('N'))
$game = Join-Path $root 'Morrowind'
$data = Join-Path $game 'Data Files'
$config = Join-Path $root 'openmw.cfg'
$backups = Join-Path $root 'backups'
$worker = Join-Path $PSScriptRoot 'toggle-expansion-pack.ps1'
$windowsPowerShell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
function AssertToggle([bool]$Condition, [string]$Message) {
    if (!$Condition) { throw ('Expansion toggle fixture: ' + $Message) }
}
function RunToggle([string]$Action, [string]$Name, [bool]$ExpectedSuccess, [string]$WorkerPath = $worker, [string]$ConfigPath = $config) {
    $result = Join-Path $root ($Name + '.txt')
    $arguments = @('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass',
        '-File', ('"' + $WorkerPath + '"'),
        '-Action', $Action,
        '-MorrowindFolder', ('"' + $game + '"'),
        '-ConfigFile', ('"' + $ConfigPath + '"'),
        '-BackupFolder', ('"' + $backups + '"'),
        '-ResultFile', ('"' + $result + '"'))
    $process = Start-Process -FilePath $windowsPowerShell -ArgumentList $arguments -PassThru -Wait -WindowStyle Hidden
    $success = ($process.ExitCode -eq 0)
    $details = if (Test-Path -LiteralPath $result) { [IO.File]::ReadAllText($result) } else { 'result missing' }
    AssertToggle ($success -eq $ExpectedSuccess) ("$Name expected success=$ExpectedSuccess; code=$($process.ExitCode); result=$details")
    AssertToggle (Test-Path -LiteralPath $result -PathType Leaf) "$Name result file missing"
}
try {
    [IO.Directory]::CreateDirectory($data) | Out-Null
    foreach ($master in @('Morrowind.esm','Tribunal.esm','Bloodmoon.esm')) {
        [IO.File]::WriteAllText((Join-Path $data $master), 'synthetic fixture', [Text.Encoding]::ASCII)
    }
    $original = 'data="' + $data.Replace('\','/') + '"' + "`r`n" + 'content=Morrowind.esm' + "`r`n" + 'content=OtherMod.esp' + "`r`n"
    [IO.File]::WriteAllText($config, $original, [Text.Encoding]::UTF8)
    # No user-supplied ESP: enabling must fail, change nothing, and never fall
    # back to bundled v0.1 art.
    RunToggle 'Enable' 'missing-pack' $false
    AssertToggle ([IO.File]::ReadAllText($config) -eq $original) 'missing pack changed configuration'
    $esp = Join-Path $data 'NP Expansion Pack.esp'
    [IO.File]::WriteAllText($esp, '', [Text.Encoding]::ASCII)
    RunToggle 'Enable' 'empty-pack' $false
    AssertToggle ([IO.File]::ReadAllText($config) -eq $original) 'empty pack changed configuration'
    # A player may install the ESP in a separate data= directory.
    $alternate = Join-Path $root 'custom-expansion-data'
    [IO.Directory]::CreateDirectory($alternate) | Out-Null
    $alternateEsp = Join-Path $alternate 'NP Expansion Pack.esp'
    [IO.File]::WriteAllText($alternateEsp, 'synthetic separately installed pack', [Text.Encoding]::ASCII)
    $alternateConfig = $original + 'data="' + $alternate.Replace('\','/') + '"' + "`r`n"
    [IO.File]::WriteAllText($config, $alternateConfig, [Text.Encoding]::UTF8)
    RunToggle 'Enable' 'alternate-data-folder' $true
    $afterAlternateEnable = [IO.File]::ReadAllText($config)
    AssertToggle ($afterAlternateEnable.Contains('content=NP Expansion Pack.esp')) 'separately installed pack was not enabled'
    AssertToggle ($afterAlternateEnable.Contains('content=OtherMod.esp')) 'alternate enable lost unrelated mod'
    RunToggle 'Disable' 'alternate-disabled' $true
    AssertToggle ([IO.File]::ReadAllText($alternateEsp) -eq 'synthetic separately installed pack') 'alternate pack changed on toggle'
    AssertToggle (-not ([IO.File]::ReadAllText($config).Contains('content=NP Expansion Pack.esp'))) 'alternate disable left content enabled'
    [IO.File]::WriteAllText($config, $original, [Text.Encoding]::UTF8)
    # Original game-folder case must work independently as well.
    [IO.File]::WriteAllText($esp, 'synthetic installed Expansion Pack', [Text.Encoding]::ASCII)
    $beforeEsp = [IO.File]::ReadAllText($esp)
    RunToggle 'Enable' 'installed-pack' $true
    $enabled = [IO.File]::ReadAllText($config)
    AssertToggle ($enabled.Contains('content=NP Expansion Pack.esp')) 'installed pack not enabled'
    AssertToggle ($enabled.Contains('content=OtherMod.esp')) 'unrelated mod entry lost'
    AssertToggle ([IO.File]::ReadAllText($esp) -eq $beforeEsp) 'installed ESP was changed by toggle'
    RunToggle 'Disable' 'disable-pack' $true
    $disabled = [IO.File]::ReadAllText($config)
    AssertToggle (!$disabled.Contains('content=NP Expansion Pack.esp')) 'disable left the pack enabled'
    AssertToggle ($disabled.Contains('content=OtherMod.esp')) 'disable removed unrelated mod'
    AssertToggle ([IO.File]::ReadAllText($esp) -eq $beforeEsp) 'disable deleted or changed installed ESP'
    AssertToggle (@(Get-ChildItem -LiteralPath $backups -Filter '*.cfg').Count -ge 2) 'config backups not retained'
    # Each test-only worker is a disposable copy, never a production test switch.
    $workerText = [IO.File]::ReadAllText($worker)
    $anchor = ' # All checks are repeated immediately before the one-file atomic commit.'
    $mutations = @{
        'stale-config' = '[IO.File]::AppendAllText($ConfigFile, "external-edit")'
        'stale-backup' = '[IO.File]::AppendAllText($backup, "external-edit")'
        'stale-stage' = '[IO.File]::AppendAllText($temp, "external-edit")'
        'game-before-commit' = 'function Get-Process { [pscustomobject]@{Name="tes3mp"} }'
    }
    AssertToggle ($workerText.Contains($anchor)) 'precommit injection anchor missing'
    foreach ($case in $mutations.Keys) {
        [IO.File]::WriteAllText($config, $original, [Text.Encoding]::UTF8)
        $fixtureWorker = Join-Path $root ($case + '.ps1')
        $injected = $workerText.Replace($anchor, (' ' + $mutations[$case] + [Environment]::NewLine + $anchor))
        [IO.File]::WriteAllText($fixtureWorker, $injected, [Text.Encoding]::UTF8)
        RunToggle 'Enable' $case $false $fixtureWorker
        $expected = if ($case -eq 'stale-config') { $original + 'external-edit' } else { $original }
        AssertToggle ([IO.File]::ReadAllText($config) -ceq $expected) "$case changed live configuration"
    }
    [IO.File]::WriteAllText($config, $original, [Text.Encoding]::UTF8)
    $beforeResult = Join-Path $root 'result-collision.txt'
    [IO.File]::WriteAllText($beforeResult, 'unowned status sentinel')
    RunToggle 'Enable' 'result-collision' $true
    AssertToggle ([IO.File]::ReadAllText($beforeResult) -ceq 'unowned status sentinel') 'result collision overwrote unrelated file'
    AssertToggle ([IO.File]::ReadAllText($config).Contains('content=NP Expansion Pack.esp')) 'verified result collision lost commit'
    AssertToggle ([IO.File]::ReadAllText($esp) -eq $beforeEsp) 'fixture altered installed ESP'
    $junctionTarget = Join-Path $root 'junction-target'
    [IO.Directory]::CreateDirectory($junctionTarget) | Out-Null
    $junctionConfig = Join-Path $junctionTarget 'openmw.cfg'
    [IO.File]::Copy($config, $junctionConfig)
    $junction = Join-Path $root 'linked-config'
    $linkCreated = $false
    try {
        New-Item -ItemType Junction -Path $junction -Target $junctionTarget -ErrorAction Stop | Out-Null
        $linkCreated = $true
    } catch { Write-Host 'SKIP: junction unavailable in disposable fixture.' }
    if ($linkCreated) {
        try {
            $beforeLink = [IO.File]::ReadAllText($junctionConfig)
            RunToggle 'Disable' 'linked-parent' $false $worker (Join-Path $junction 'openmw.cfg')
            AssertToggle ([IO.File]::ReadAllText($junctionConfig) -ceq $beforeLink) 'linked config was changed'
        } finally { [IO.Directory]::Delete($junction) }
    }
    Write-Host 'PASS: missing/empty rejects; installed enable/disable preserves existing assets, other mods and config backups.'
}
finally {
    if (Test-Path -LiteralPath $root -PathType Container) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
