$ErrorActionPreference='Stop'
$pwsh = (Get-Process -Id $PID).Path
$updater = Join-Path $PSScriptRoot 'tes3np-updater.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('tes3np-transaction-test-' + [guid]::NewGuid().ToString('N'))
$savedAppData = $env:APPDATA
$fixtureAppData = $root + '-appdata'
function New-Fixture([switch]$Compatibility) {
    if (Test-Path $root) { Remove-Item $root -Recurse -Force }
    $install=Join-Path $root 'live'; $stage=Join-Path $root 'stage\tes3np'; $state=Join-Path $root 'state.ini'
    New-Item $install,$stage -ItemType Directory -Force | Out-Null
    Set-Content (Join-Path $install 'tes3np.exe') 'OLD'; Set-Content (Join-Path $install 'owned.txt') 'OLD OWNED'; Set-Content (Join-Path $install 'user-note.txt') 'KEEP ME'
    Set-Content (Join-Path $stage 'tes3np-trainer-worker.exe') 'NEW TRAINER WORKER'
    Set-Content (Join-Path $stage 'tes3np.exe') 'NEW'; Set-Content (Join-Path $stage 'owned.txt') 'NEW OWNED'; Set-Content (Join-Path $stage 'new-only.txt') 'REMOVE ON ROLLBACK'
    foreach($relative in @('RELEASE_NOTES.md','client\tes3mp.exe','client\tes3mp-client-default.cfg','client\defaults.bin','client\openmw.cfg','chat-host\tes3np.ChatHost.exe','chat-host\chat.ini','chat-host\chat.css','licenses\AutoHotkey\license.txt','licenses\AutoHotkey\REDISTRIBUTION-NOTICE.txt','licenses\TES3MP\LICENSE','licenses\TES3MP\REDISTRIBUTION-NOTICE.txt')){
        $target=Join-Path $stage $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        Set-Content -LiteralPath $target -Value 'TEST PAYLOAD'
    }
    if ($Compatibility) {
        $compatibilityPath = Join-Path $stage 'runtime\AutoHotkey64.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $compatibilityPath) -Force | Out-Null
        Set-Content -LiteralPath $compatibilityPath 'COMPATIBILITY INPUT'
    }
    Set-Content -LiteralPath (Join-Path $install 'User Guide.html') -Value '<h1>Old guide</h1>'
    Set-Content -LiteralPath (Join-Path $stage 'User Guide.html') -Value '<h1>New guide</h1>'
    $existingChat=Join-Path $install 'chat-host'
    foreach ($rootFolder in @($stage, $install)) {
        $assets = Join-Path $rootFolder 'chat-host/assets'
        New-Item -ItemType Directory -Path $assets -Force | Out-Null
        Set-Content (Join-Path $assets 'DiscordInt.png') $(if ($rootFolder -eq $stage) { 'NEW LOGO' } else { 'OLD LOGO' })
    }
    New-Item -ItemType Directory -Path $existingChat -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $existingChat 'chat.ini') -Value 'CUSTOM USER CHAT SIZE'
    Set-Content -LiteralPath (Join-Path $existingChat 'chat.css') -Value 'CUSTOM USER CHAT STYLE'
    return @($install,(Join-Path $root 'stage'),$state)
}
function Invoke-UpdaterExpectedFailure($fixture,[string]$failAt) {
    $workerArgs = @(
        '-NoProfile', '-NonInteractive', '-File', $updater,
        '-InstallDir', $fixture[0],
        '-StageDir', $fixture[1],
        '-StateFile', $fixture[2],
        '-Version', '9.9.9-alpha', '-TestMode'
    )
    if ($failAt -ne '') {
        $workerArgs += @('-FailAt', $failAt)
    }
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $pwsh @workerArgs *> $null
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    $code=$LASTEXITCODE
    # A nonzero child status is the expected test result, not the harness result.
    $global:LASTEXITCODE = 0
    return $code
}
try {
    $env:APPDATA = $fixtureAppData
    $f=New-Fixture; & $updater -InstallDir ($f[0] + [IO.Path]::DirectorySeparatorChar) -StageDir $f[1] -StateFile $f[2] -Version '9.9.9-alpha' -TestMode
    if ($LASTEXITCODE -ne 0) { throw 'Successful transaction fixture failed.' }
    if ((Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'NEW') { throw 'New launcher not installed.' }
    if ((Get-Content (Join-Path $f[0] 'tes3np-trainer-worker.exe') -Raw).Trim() -ne 'NEW TRAINER WORKER') { throw 'Native worker not installed.' }
    if ((Get-Content (Join-Path $f[0] 'user-note.txt') -Raw).Trim() -ne 'KEEP ME') { throw 'Unrelated install file was destroyed.' }
    if ((Get-Content (Join-Path $f[0] 'chat-host\chat.ini') -Raw).Trim() -ne 'CUSTOM USER CHAT SIZE') { throw 'Update overwrote saved chat layout.' }
    if ((Get-Content (Join-Path $f[0] 'chat-host\chat.css') -Raw).Trim() -ne 'CUSTOM USER CHAT STYLE') { throw 'Update overwrote saved chat theme.' }
    if ((Get-Content (Join-Path $f[0] 'chat-host/assets/DiscordInt.png') -Raw).Trim() -ne 'NEW LOGO' -or
        (Test-Path (Join-Path $f[0] 'chat-host/assets/assets'))) {
        throw 'Update nested an existing Chat Host directory instead of replacing its assets.'
    }
    if ((Get-Content $f[2] -Raw) -notmatch 'State=LAUNCHED') { throw 'Successful state not recorded.' }
    if (Test-Path -LiteralPath ($f[0] + '.tes3np-recovery')) {
        throw 'The rollback backup was created inside the install directory.'
    }
    if ((Get-Content -LiteralPath (Join-Path $f[0] 'User Guide.html') -Raw).Trim() -cne '<h1>New guide</h1>') {
        throw 'Update did not install the new user guide beside the launcher.'
    }
    if (Test-Path -LiteralPath (Join-Path $f[0] 'runtime')) { throw 'Native update installed a standalone runtime.' }
    Write-Host 'PASS: successful native transaction replaces the user guide and preserves unrelated files.'

    # New updater must not create or replace the retired interpreter even
    # when staged by a compatibility-only package for earlier versions.
    foreach ($compatibility in @($false, $true)) {
        $f = New-Fixture -Compatibility:$compatibility
        $oldInterpreter = Join-Path $f[0] 'runtime\AutoHotkey64.exe'
        New-Item -ItemType Directory -Path (Split-Path -Parent $oldInterpreter) -Force | Out-Null
        Set-Content -LiteralPath $oldInterpreter 'KEEP OLD INTERPRETER'
        $oldHash = (Get-FileHash -LiteralPath $oldInterpreter -Algorithm SHA256).Hash
        & $updater -InstallDir $f[0] -StageDir $f[1] -StateFile $f[2] -Version '9.9.9-alpha' -TestMode
        if ($LASTEXITCODE -ne 0 -or (Get-FileHash -LiteralPath $oldInterpreter -Algorithm SHA256).Hash -cne $oldHash) {
            throw 'Native update modified a retained legacy interpreter.'
        }
    }
    $f = New-Fixture -Compatibility
    & $updater -InstallDir $f[0] -StageDir $f[1] -StateFile $f[2] -Version '9.9.9-alpha' -TestMode
    if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath (Join-Path $f[0] 'runtime'))) {
        throw 'Compatibility ZIP created a runtime tree with the native updater.'
    }
    $f = New-Fixture -Compatibility
    Set-Content -LiteralPath (Join-Path $f[1] 'tes3np\runtime\unexpected.exe') 'INERT EXTRA'
    $code = Invoke-UpdaterExpectedFailure $f ''
    if ($code -eq 0 -or (Get-Content -LiteralPath (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') {
        throw 'Unexpected compatibility member was accepted.'
    }
    $f = New-Fixture -Compatibility
    $oldInterpreter = Join-Path $f[0] 'runtime\AutoHotkey64.exe'
    New-Item -ItemType Directory -Path (Split-Path -Parent $oldInterpreter) -Force | Out-Null
    Set-Content -LiteralPath $oldInterpreter 'KEEP OLD INTERPRETER'
    $oldHash = (Get-FileHash -LiteralPath $oldInterpreter -Algorithm SHA256).Hash
    $code = Invoke-UpdaterExpectedFailure $f 'after-install'
    if ($code -eq 0 -or (Get-FileHash -LiteralPath $oldInterpreter -Algorithm SHA256).Hash -cne $oldHash -or
        (Get-Content -LiteralPath (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') {
        throw 'Rollback altered the retained interpreter.'
    }
    Write-Host 'PASS: native and compatibility staging preserve the old interpreter, forbid extras and do not create runtime trees.'

    # Simulate an existing v0.1.20-alpha directory upgrading to the new
    # self-contained v0.1.21 layout. Never modify a real player profile.
    $f=New-Fixture
    $legacy=Join-Path $f[0] 'tes3np'
    New-Item -ItemType Directory -Path $legacy -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $legacy 'old-version-note.txt') -Value 'PRESERVE LEGACY FILE'
    $ini=Join-Path $f[0] 'launcher-data.ini'
    Set-Content -LiteralPath $ini -Value '[Characters] ORIGINAL TEST PROFILES'
    & $updater -InstallDir $f[0] -StageDir $f[1] -StateFile $f[2] -Version '0.1.21-alpha' -TestMode
    if ($LASTEXITCODE -ne 0) { throw 'Legacy upgrade layout fixture failed.' }
    if ((Get-Content -LiteralPath (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'NEW') { throw 'Legacy upgrade did not install new launcher.' }
    if ((Get-Content -LiteralPath $ini -Raw).Trim() -ne '[Characters] ORIGINAL TEST PROFILES') { throw 'Legacy upgrade overwrote user data.' }
    if ((Get-Content -LiteralPath (Join-Path $legacy 'old-version-note.txt') -Raw).Trim() -ne 'PRESERVE LEGACY FILE') { throw 'Legacy upgrade destroyed an unrelated directory.' }
    Write-Host 'PASS: legacy alpha layout upgrades without deleting unrelated files or test character data.'

    $f=New-Fixture
    Remove-Item -LiteralPath (Join-Path $root 'stage\tes3np\client\defaults.bin') -Force
    $code=Invoke-UpdaterExpectedFailure $f ''
    if ($code -eq 0) { throw 'Incomplete staged payload was incorrectly accepted.' }
    if ((Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') { throw 'Rejected payload modified live launcher.' }
    if ((Get-Content (Join-Path $f[0] 'user-note.txt') -Raw).Trim() -ne 'KEEP ME') { throw 'Rejected payload damaged unrelated file.' }
    if (Test-Path (Join-Path $f[0] 'new-only.txt')) { throw 'Rejected payload installed a new file.' }
    Write-Host 'PASS: incomplete staged payload rejected without modifying installed files.'

    # A nested install/staging pair must be rejected before backup or copy.
    $f=New-Fixture
    $nestedInstall=Join-Path $f[1] 'tes3np'
    $code=Invoke-UpdaterExpectedFailure @($nestedInstall,$f[1],$f[2]) ''
    if($code -eq 0){throw 'Updater accepted an install folder inside its staging folder.'}
    if((Get-Content (Join-Path $nestedInstall 'tes3np.exe') -Raw).Trim() -ne 'NEW'){
        throw 'Overlapping paths altered staged/live content.'
    }
    Write-Host 'PASS: overlapping staging and installation paths are rejected.'
    # Incomplete built-in worker payload must fail before changing live bytes.
    $f=New-Fixture
    Remove-Item -LiteralPath (Join-Path $f[1] 'tes3np/tes3np-trainer-worker.exe')
    $code=Invoke-UpdaterExpectedFailure $f ''
    if ($code -eq 0 -or (Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') {
        throw 'Missing Trainer worker payload was accepted or changed live bytes.'
    }
    Write-Host 'PASS: missing Trainer worker is rejected before installation.'


    # Ensure the updater cannot accept a payload root buried in arbitrary subfolders.
    $f=New-Fixture
    $buried=Join-Path $f[1] 'unexpected'
    New-Item -ItemType Directory -Path $buried -Force | Out-Null
    Move-Item -LiteralPath (Join-Path $f[1] 'tes3np') -Destination (Join-Path $buried 'tes3np')
    $code=Invoke-UpdaterExpectedFailure $f ''
    if($code -eq 0){throw 'Updater accepted an unexpected nested payload root.'}
    if((Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD'){
        throw 'Unexpected payload root changed existing launcher.'
    }
    Write-Host 'PASS: unexpected payload nesting rejected before touching installation.'

    $f=New-Fixture; $code=Invoke-UpdaterExpectedFailure $f 'after-backup'
    if ($code -eq 0) { throw 'Injected backup failure unexpectedly succeeded.' }
    if ((Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') { throw 'Backup failure did not preserve old launcher.' }
    if ((Get-Content $f[2] -Raw) -notmatch 'State=ROLLED_BACK') { throw 'Rollback state not recorded after backup failure.' }
    Write-Host 'PASS: failure after backup rolls back.'

    $f=New-Fixture; $code=Invoke-UpdaterExpectedFailure $f 'after-install'
    if ($code -eq 0) { throw 'Injected install failure unexpectedly succeeded.' }
    if ((Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') { throw 'Install failure did not restore old launcher.' }
    if ((Get-Content (Join-Path $f[0] 'user-note.txt') -Raw).Trim() -ne 'KEEP ME') { throw 'Rollback damaged unrelated file.' }
    if ((Get-Content $f[2] -Raw) -notmatch 'State=ROLLED_BACK') { throw 'Rollback state not recorded after install failure.' }
    if (Test-Path (Join-Path $f[0] 'new-only.txt')) { throw 'New file from failed update was not removed.' }
    if ((Get-Content (Join-Path $f[0] 'owned.txt') -Raw).Trim() -ne 'OLD OWNED') { throw 'Updated owned file was not rolled back.' }
    if ((Get-Content (Join-Path $f[0] 'chat-host/assets/DiscordInt.png') -Raw).Trim() -ne 'OLD LOGO' -or
        (Test-Path (Join-Path $f[0] 'chat-host/assets/assets'))) {
        throw 'Rollback did not restore the original Chat Host asset path and contents.'
    }
    if ((Get-Content -LiteralPath (Join-Path $f[0] 'User Guide.html') -Raw).Trim() -cne '<h1>Old guide</h1>') {
        throw 'Rollback did not restore the previous user guide.'
    }
    Write-Host 'PASS: failure after installation restores the launcher and previous user guide.'
    $f = New-Fixture
    $code = Invoke-UpdaterExpectedFailure $f 'after-first-file'
    if ($code -eq 0 -or (Get-Content $f[2] -Raw) -notmatch 'State=ROLLED_BACK' -or
        (Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD' -or
        (Get-Content (Join-Path $f[0] 'chat-host/assets/DiscordInt.png') -Raw).Trim() -ne 'OLD LOGO') {
        throw 'Partial file transaction did not restore its original bytes.'
    }
    Write-Host 'PASS: partial file publication rolls back.'

    # Force an interrupted journal, then edit both unrelated files and one
    # transaction-owned file. Recovery must not overwrite either edit.
    $f = New-Fixture
    $code = Invoke-UpdaterExpectedFailure $f 'after-install-interrupt'
    $pending = Join-Path ($f[0] + '.tes3np-recovery') 'pending.txt'
    if ($code -ne 88 -or !(Test-Path -LiteralPath $pending)) { throw 'Interrupted exact journal not retained.' }
    Set-Content -LiteralPath (Join-Path $f[0] 'user-note.txt') 'CHANGED UNRELATED'
    Set-Content -LiteralPath (Join-Path $f[0] 'chat-host/chat.css') 'CHANGED PRESERVED CSS'
    Set-Content -LiteralPath (Join-Path $f[0] 'owned.txt') 'CHANGED OWNED'
    Set-Content -LiteralPath (Join-Path $f[0] 'new-only.txt') 'CHANGED NEW'
    Remove-Item -LiteralPath $f[1] -Recurse
    $oldPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $pwsh -NoProfile -NonInteractive -File $updater -InstallDir $f[0] -Version '9.9.9-alpha' -RecoverOnly -TestMode *> $null
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $oldPreference }
    if ($code -eq 0 -or !(Test-Path -LiteralPath $pending) -or
        (Get-Content (Join-Path $f[0] 'user-note.txt') -Raw).Trim() -ne 'CHANGED UNRELATED' -or
        (Get-Content (Join-Path $f[0] 'chat-host/chat.css') -Raw).Trim() -ne 'CHANGED PRESERVED CSS' -or
        (Get-Content (Join-Path $f[0] 'owned.txt') -Raw).Trim() -ne 'CHANGED OWNED' -or
        (Get-Content (Join-Path $f[0] 'new-only.txt') -Raw).Trim() -ne 'CHANGED NEW' -or
        (Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') {
        throw 'Exact rollback lost a concurrent modification, failed to restore safe files, or discarded its conflict journal.'
    }
    # Resolve both conflicts to the recorded pre-install state, then retry.
    Set-Content -LiteralPath (Join-Path $f[0] 'owned.txt') 'OLD OWNED'
    Remove-Item -LiteralPath (Join-Path $f[0] 'new-only.txt')
    & $updater -InstallDir $f[0] -Version '9.9.9-alpha' -RecoverOnly -TestMode
    if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $pending)) { throw 'Idempotent exact recovery did not complete.' }
    Write-Host 'PASS: interrupted exact recovery preserves concurrent changes, retains conflicts and retries without staging.'

    # Local mode installs only the three active dependency trees and fixed root executables,
    # including packaged editable configuration, but leaves source notes alone.
    $f = New-Fixture
    Set-Content -LiteralPath (Join-Path $f[0] 'RELEASE_NOTES.md') 'SOURCE NOTES'
    Set-Content -LiteralPath (Join-Path $f[0] 'tes3np-trainer-worker.exe') 'OLD TRAINER WORKER'
    & $updater -InstallDir $f[0] -StageDir $f[1] -StateFile $f[2] -Version 'local-build' -LocalBuild -TestMode
    if ($LASTEXITCODE -ne 0 -or
        (Get-Content (Join-Path $f[0] 'RELEASE_NOTES.md') -Raw).Trim() -ne 'SOURCE NOTES' -or
        (Get-Content (Join-Path $f[0] 'chat-host/chat.css') -Raw).Trim() -ne 'TEST PAYLOAD' -or
        (Get-Content (Join-Path $f[0] 'owned.txt') -Raw).Trim() -ne 'OLD OWNED' -or
        (Get-Content (Join-Path $f[0] 'tes3np-trainer-worker.exe') -Raw).Trim() -ne 'NEW TRAINER WORKER' -or
        (Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'NEW') { throw 'Local install scope was incorrect.' }
    $f = New-Fixture
    Set-Content -LiteralPath (Join-Path $f[0] 'tes3np-trainer-worker.exe') 'OLD TRAINER WORKER'
    $oldPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $pwsh -NoProfile -NonInteractive -File $updater -InstallDir $f[0] -StageDir $f[1] -StateFile $f[2] -Version 'local-build' -LocalBuild -TestMode -FailAt after-install *> $null
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $oldPreference }
    if ($code -eq 0 -or (Get-Content $f[2] -Raw) -notmatch 'State=ROLLED_BACK' -or
        (Get-Content (Join-Path $f[0] 'chat-host/chat.css') -Raw).Trim() -ne 'CUSTOM USER CHAT STYLE' -or
        (Get-Content (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD' -or
        (Get-Content (Join-Path $f[0] 'tes3np-trainer-worker.exe') -Raw).Trim() -ne 'OLD TRAINER WORKER' -or
        (Test-Path -LiteralPath (Join-Path $f[0] 'runtime/AutoHotkey64.exe'))) { throw 'Local installation failure left mixed dependency bytes.' }
    $global:LASTEXITCODE = 0
    Write-Host 'PASS: local root installation has bounded scope and rolls back dependency changes.'
    $f = New-Fixture
    $conflict = Join-Path $f[0] 'owned.txt'
    Remove-Item -LiteralPath $conflict
    New-Item -ItemType Directory -Path $conflict | Out-Null
    Set-Content -LiteralPath (Join-Path $conflict 'user.txt') 'KEEP THIS DIRECTORY'
    $code = Invoke-UpdaterExpectedFailure $f ''
    if ($code -eq 0 -or (Get-Content $f[2] -Raw) -notmatch 'State=ROLLED_BACK') {
        throw 'A staged file was accepted at an existing directory path.'
    }
    if (Test-Path -LiteralPath (Join-Path $conflict 'owned.txt')) {
        throw 'A staged file was copied into the existing directory.'
    }
    if ((Get-Content -LiteralPath (Join-Path $conflict 'user.txt') -Raw).Trim() -ne 'KEEP THIS DIRECTORY') {
        throw 'Rollback changed user data in the existing directory.'
    }
    if ((Get-Content -LiteralPath (Join-Path $f[0] 'chat-host/assets/DiscordInt.png') -Raw).Trim() -ne 'OLD LOGO') {
        throw 'A partial update was not restored after a file/directory conflict.'
    }
    Write-Host 'PASS: a file/directory conflict rolls back files already copied.'
    $f = New-Fixture
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [BitConverter]::ToString($sha256.ComputeHash(
            [Text.Encoding]::UTF8.GetBytes($f[0].ToUpperInvariant()))).Replace('-', '')
    } finally { $sha256.Dispose() }

    Set-Content -LiteralPath $f[2] 'OTHER WORKER OWNS STATE'
    $held = New-Object Threading.Mutex($false, "tes3np-update-$key")
    if (!$held.WaitOne(0)) { throw 'Could not reserve fixture installation lock.' }
    try {
        $code = Invoke-UpdaterExpectedFailure $f ''
        if ($code -eq 0 -or (Get-Content -LiteralPath $f[2] -Raw).Trim() -ne 'OTHER WORKER OWNS STATE') {
            throw 'A competing updater ran or overwrote the active worker state.'
        }
        if ((Get-Content -LiteralPath (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD') {
            throw 'The competing updater modified the installed executable.'
        }
    } finally {
        $held.ReleaseMutex()
        $held.Dispose()
    }
    Write-Host 'PASS: overlapping updater workers leave the active transaction alone.'

    $transaction = $f[0] + '.tes3np-recovery'
    New-Item -ItemType Directory -Path $transaction | Out-Null
    Set-Content -LiteralPath (Join-Path $transaction 'user.txt') 'PRESERVE UNOWNED DIRECTORY'
    $code = Invoke-UpdaterExpectedFailure $f ''
    if ($code -eq 0 -or !(Test-Path -LiteralPath (Join-Path $transaction 'user.txt'))) {
        throw 'Updater claimed or removed an unrelated recovery directory.'
    }
    Remove-Item -LiteralPath $transaction -Recurse
    Write-Host 'PASS: an unrelated directory at the recovery path is preserved.'

    New-Item -ItemType Directory -Path $transaction | Out-Null
    [IO.File]::WriteAllText((Join-Path $transaction 'owner.txt'), $key)
    Copy-Item -LiteralPath $f[0] -Destination (Join-Path $transaction 'backup') -Recurse
    Set-Content -LiteralPath (Join-Path $transaction 'pending.txt') @('keep-during-recovery.txt', '../invalid.txt')
    $retained = Join-Path $f[0] 'keep-during-recovery.txt'
    Set-Content -LiteralPath $retained 'KEEP UNTIL JOURNAL VALIDATES'
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $pwsh -NoProfile -NonInteractive -File $updater -InstallDir $f[0] -Version '9.9.9-alpha' -RecoverOnly -TestMode *> $null
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    if ($LASTEXITCODE -eq 0 -or !(Test-Path -LiteralPath $retained) -or
        !(Test-Path -LiteralPath (Join-Path $transaction 'pending.txt'))) {
        throw 'An invalid recovery journal caused a partial cleanup or lost recovery data.'
    }
    $global:LASTEXITCODE = 0
    Remove-Item -LiteralPath $transaction -Recurse
    Write-Host 'PASS: recovery validates the complete journal before removing any files.'

    New-Item -ItemType Directory -Path $transaction | Out-Null
    [IO.File]::WriteAllText((Join-Path $transaction 'owner.txt'), $key)
    Copy-Item -LiteralPath $f[0] -Destination (Join-Path $transaction 'backup') -Recurse
    Set-Content -LiteralPath (Join-Path $transaction 'pending.txt') 'new-only.txt'
    Set-Content -LiteralPath (Join-Path $f[0] 'tes3np.exe') 'INTERRUPTED UPDATE'
    Set-Content -LiteralPath (Join-Path $f[0] 'new-only.txt') 'INTERRUPTED FILE'
    Remove-Item -LiteralPath $f[1] -Recurse
    & $updater -InstallDir $f[0] -Version '9.9.9-alpha' -RecoverOnly -TestMode
    if ($LASTEXITCODE -ne 0 -or (Get-Content -LiteralPath (Join-Path $f[0] 'tes3np.exe') -Raw).Trim() -ne 'OLD' -or
        (Test-Path -LiteralPath (Join-Path $f[0] 'new-only.txt')) -or
        (Test-Path -LiteralPath $transaction)) {
        throw 'Startup recovery failed to restore the interrupted transaction without its staging folder.'
    }
    Write-Host 'PASS: startup recovery restores an interrupted installation without its staging folder.'

    # Legacy-only preflight fixtures. All paths and executables are inert
    # under the disposable test root; no installed program is launched.
    function New-LegacyPreflightFixture {
        $fixture = New-Fixture
        $live = $fixture[0]
        $recovery = $live + '.tes3np-recovery'
        $oldBackup = Join-Path $recovery 'backup'
        $journal = Join-Path $recovery 'pending.txt'
        Set-Content -LiteralPath (Join-Path $live 'zz-final.txt') 'ORIGINAL FINAL'
        New-Item -ItemType Directory -Path $recovery | Out-Null
        [IO.File]::WriteAllText((Join-Path $recovery 'owner.txt'), $key)
        Copy-Item -LiteralPath $live -Destination $oldBackup -Recurse
        Set-Content -LiteralPath $journal 'new-only.txt'
        Set-Content -LiteralPath (Join-Path $live 'tes3np.exe') 'INTERRUPTED EXE'
        Set-Content -LiteralPath (Join-Path $live 'owned.txt') 'INTERRUPTED OWNED'
        Set-Content -LiteralPath (Join-Path $live 'zz-final.txt') 'INTERRUPTED FINAL'
        Set-Content -LiteralPath (Join-Path $live 'new-only.txt') 'KEEP UNTIL FULL PREFLIGHT'
        Set-Content -LiteralPath (Join-Path $live 'unrelated.txt') 'UNRELATED SENTINEL'
        return [pscustomobject]@{ Live=$live; Recovery=$recovery; Backup=$oldBackup; Journal=$journal }
    }
    function Invoke-LegacyPreflight($Fixture,[string]$Worker=$updater) {
        $previous = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & $pwsh -NoProfile -NonInteractive -File $Worker -InstallDir $Fixture.Live -Version '9.9.9-alpha' -RecoverOnly -TestMode *> $null
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previous }
        $global:LASTEXITCODE = 0
        return $code
    }
    function Assert-LegacyUntouched($Fixture) {
        $live = $Fixture.Live
        if (!(Test-Path -LiteralPath $Fixture.Journal -PathType Leaf) -or
            !(Test-Path -LiteralPath $Fixture.Backup -PathType Container) -or
            (Get-Content -LiteralPath (Join-Path $live 'tes3np.exe') -Raw).Trim() -ne 'INTERRUPTED EXE' -or
            (Get-Content -LiteralPath (Join-Path $live 'owned.txt') -Raw).Trim() -ne 'INTERRUPTED OWNED' -or
            (Get-Content -LiteralPath (Join-Path $live 'zz-final.txt') -Raw).Trim() -ne 'INTERRUPTED FINAL' -or
            (Get-Content -LiteralPath (Join-Path $live 'new-only.txt') -Raw).Trim() -ne 'KEEP UNTIL FULL PREFLIGHT' -or
            (Get-Content -LiteralPath (Join-Path $live 'unrelated.txt') -Raw).Trim() -ne 'UNRELATED SENTINEL') {
            throw 'Legacy preflight failure modified installation or discarded recovery evidence.'
        }
    }
    $legacy = New-LegacyPreflightFixture
    $finalBackup = Join-Path $legacy.Backup 'zz-final.txt'
    $locked = [IO.File]::Open($finalBackup,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    try {
        if ((Invoke-LegacyPreflight $legacy) -eq 0) { throw 'Unreadable legacy backup unexpectedly accepted.' }
        Assert-LegacyUntouched $legacy
    } finally { $locked.Dispose() }
    if ((Get-Content -LiteralPath $finalBackup -Raw).Trim() -ne 'ORIGINAL FINAL') {
        throw 'Locked backup was modified.'
    }
    Write-Host 'PASS: locked final legacy backup refuses before any installed file changes.'
    if ((Invoke-LegacyPreflight $legacy) -ne 0 -or
        (Test-Path -LiteralPath $legacy.Recovery) -or
        (Test-Path -LiteralPath (Join-Path $legacy.Live 'new-only.txt')) -or
        (Get-Content -LiteralPath (Join-Path $legacy.Live 'tes3np.exe') -Raw).Trim() -ne 'OLD' -or
        (Get-Content -LiteralPath (Join-Path $legacy.Live 'zz-final.txt') -Raw).Trim() -ne 'ORIGINAL FINAL' -or
        (Get-Content -LiteralPath (Join-Path $legacy.Live 'unrelated.txt') -Raw).Trim() -ne 'UNRELATED SENTINEL') {
        throw 'Legacy retry failed or touched an unrelated file.'
    }
    Write-Host 'PASS: after releasing locked backup, legacy retry restores bytes and preserves unrelated files.'

    foreach ($kind in @('backup','destination')) {
        $legacy = New-LegacyPreflightFixture
        $outside = Join-Path $root 'outside-sentinel'
        New-Item -ItemType Directory -Path $outside | Out-Null
        $sentinel = Join-Path $outside 'sentinel.txt'
        Set-Content -LiteralPath $sentinel 'OUTSIDE SENTINEL'
        $linkBase = if ($kind -eq 'backup') { $legacy.Backup } else { $legacy.Live }
        $junction = Join-Path $linkBase 'linked'
        try {
            New-Item -ItemType Junction -Path $junction -Target $outside -ErrorAction Stop | Out-Null
        } catch {
            Write-Host "SKIP: legacy $kind junction unavailable in disposable fixture."
            continue
        }
        try {
            if ($kind -eq 'destination') { Add-Content -LiteralPath $legacy.Journal 'linked\sentinel.txt' }
            if ((Invoke-LegacyPreflight $legacy) -eq 0) { throw "Legacy $kind junction unexpectedly accepted." }
            Assert-LegacyUntouched $legacy
            if ((Get-Content -LiteralPath $sentinel -Raw).Trim() -ne 'OUTSIDE SENTINEL') {
                throw 'Legacy recovery changed outside sentinel.'
            }
            Write-Host "PASS: legacy $kind junction refused before any installed file changes."
        } finally { [IO.Directory]::Delete($junction) }
    }

    # Mutate a disposable copy of the worker after creating the snapshot:
    # production has no test switch and none of the saved originals are edited.
    $workerText = [IO.File]::ReadAllText($updater)
    $anchor = '    # Compare exact captured names and digests again, including new/missing'
    if (!$workerText.Contains($anchor)) { throw 'Legacy snapshot fixture anchor missing.' }
    $mutations = @{
        'backup' = '[IO.File]::AppendAllText((Join-Path $Backup "owned.txt"), "EXTERNAL CHANGE")'
        'snapshot' = '[IO.File]::AppendAllText((Join-Path $snapshot "owned.txt"), "EXTERNAL CHANGE")'
        'destination' = '[IO.File]::AppendAllText((Join-Path $Destination "user-note.txt"), "EXTERNAL CHANGE")'
    }
    foreach ($kind in $mutations.Keys) {
        $legacy = New-LegacyPreflightFixture
        $fixtureWorker = Join-Path $root ('legacy-' + $kind + '-worker.ps1')
        $injected = $workerText.Replace($anchor, ('    ' + $mutations[$kind] + [Environment]::NewLine + $anchor))
        [IO.File]::WriteAllText($fixtureWorker,$injected,[Text.Encoding]::UTF8)
        if ((Invoke-LegacyPreflight $legacy $fixtureWorker) -eq 0) { throw "Modified legacy $kind unexpectedly accepted." }
        Assert-LegacyUntouched $legacy
        if ($kind -eq 'destination' -and !(Get-Content -LiteralPath (Join-Path $legacy.Live 'user-note.txt') -Raw).Contains('EXTERNAL CHANGE')) {
            throw 'Legacy preflight overwrote a concurrent destination edit.'
        }
        Write-Host "PASS: changed legacy $kind refused before rollback mutation."
    }

    Write-Host 'All updater transaction tests passed.'
    exit 0
} finally {
    $env:APPDATA = $savedAppData
    Remove-Item -LiteralPath $root, $fixtureAppData -Recurse -Force -ErrorAction SilentlyContinue
}
