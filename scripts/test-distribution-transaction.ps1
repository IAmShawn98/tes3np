$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'distribution-transaction.ps1')
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = Join-Path ([IO.Path]::GetTempPath()) ('tes3np-publish-test-' + [Guid]::NewGuid().ToString('N'))
try {
    [IO.Directory]::CreateDirectory($root) | Out-Null
    $old = Join-Path $root 'old'
    $new = Join-Path $root 'new'
    foreach ($dir in @($old,$new)) { [IO.Directory]::CreateDirectory($dir) | Out-Null }
    Set-Content -LiteralPath (Join-Path $old 'tes3np.exe') 'OLD EXE'
    Set-Content -LiteralPath (Join-Path $old 'old-only.txt') 'OLD ONLY'
    Set-Content -LiteralPath (Join-Path $new 'tes3np.exe') 'NEW EXE'
    Set-Content -LiteralPath (Join-Path $new 'new-only.txt') 'NEW ONLY'
    $oldZip = Join-Path $root 'old.zip'
    $newZip = Join-Path $root 'new.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($old,$oldZip)
    [IO.Compression.ZipFile]::CreateFromDirectory($new,$newZip)
    foreach ($phase in @('after-intent','after-old-directory','after-new-directory','after-zip')) {
        $dist = Join-Path $root $phase
        Publish-VerifiedDistribution $dist $oldZip
        $failed = $false
        try { Publish-VerifiedDistribution $dist $newZip $phase }
        catch {
            if ($_.Exception.Message -notmatch '^Injected interruption') { throw }
            $failed = $true
        }
        $pending = Join-Path $dist '.tes3np-publish-pending.json'
        if (!$failed -or !(Test-Path -LiteralPath $pending -PathType Leaf)) { throw 'Expected interrupted publication intent.' }
        $lock = Enter-DistributionLock $dist
        try { Complete-DistributionPublication $dist; Complete-DistributionPublication $dist }
        finally { $lock.ReleaseMutex(); $lock.Dispose() }
        if ((Test-Path -LiteralPath $pending) -or
            (Get-DistributionHash (Join-Path $dist 'tes3np-windows.zip')) -cne (Get-DistributionHash $newZip) -or
            !(Test-DistributionTreeMatch (Join-Path $dist 'tes3np-windows') $new)) { throw "Recovery failed at $phase." }
        Write-Host "PASS: distribution publication recovery at $phase."
    }
    $local = Join-Path $root 'local'
    $localDist = Join-Path $local 'dist'
    $localPayload = Join-Path $root 'local-payload'
    [IO.Directory]::CreateDirectory($localPayload) | Out-Null
    foreach ($relative in @('tes3np.exe','tes3np-trainer-worker.exe','RELEASE_NOTES.md','client/tes3mp.exe','client/tes3mp-client-default.cfg','client/defaults.bin','client/openmw.cfg','chat-host/tes3np.ChatHost.exe','chat-host/chat.ini','chat-host/chat.css','chat-host/assets/DiscordInt.png','licenses/AutoHotkey/license.txt','licenses/AutoHotkey/REDISTRIBUTION-NOTICE.txt','licenses/TES3MP/LICENSE','licenses/TES3MP/REDISTRIBUTION-NOTICE.txt')) {
        $target = Join-Path $localPayload $relative
        [IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null
        Set-Content -LiteralPath $target 'FIXTURE'
    }
    $localZip = Join-Path $root 'local.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($localPayload,$localZip)
    Publish-VerifiedDistribution $localDist $localZip
    Set-Content -LiteralPath (Join-Path $local 'RELEASE_NOTES.md') 'SOURCE'
    & (Join-Path $PSScriptRoot 'install-local-build.ps1') -RepoRoot $local
    if ((Get-Content -LiteralPath (Join-Path $local 'tes3np.exe') -Raw).Trim() -ne 'FIXTURE' -or
        (Get-Content -LiteralPath (Join-Path $local 'RELEASE_NOTES.md') -Raw).Trim() -ne 'SOURCE' -or
        !(Test-Path -LiteralPath (Join-Path $local 'tes3np-trainer-worker.exe')) -or
        (Test-Path -LiteralPath (Join-Path $local 'runtime')) -or
        !(Test-DistributionTreeMatch (Join-Path $localDist 'local-build') $localPayload)) {
        throw 'Actual local build installer failed its fresh installation fixture.'
    }
    Write-Host 'PASS: local build installer installs from the canonical ZIP without overwriting source notes.'
    exit 0
} finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
