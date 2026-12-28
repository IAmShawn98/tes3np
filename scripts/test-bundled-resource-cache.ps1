# Invoked by the canonical build against its exact compiled EXE.
# All mutations are confined to its fresh GUID-named TEMP resource fixture.
param(
    [Parameter(Mandatory=$true)][string]$Executable,
    [Parameter(Mandatory=$true)][string]$StageRoot,
    [Parameter(Mandatory=$true)][string]$FixtureRoot
)
$ErrorActionPreference = 'Stop'
$token = $env:TES3NP_RESOURCE_FIXTURE
if ($token -cnotmatch '^[0-9a-f]{32}$') { throw 'Invalid resource fixture token.' }
$expectedRoot = Join-Path ([IO.Path]::GetTempPath()) ("tes3np-build-$token\resource-fixture")
if ([IO.Path]::GetFullPath($FixtureRoot) -ine [IO.Path]::GetFullPath($expectedRoot)) {
    throw 'Resource fixture must be the exact disposable build directory.'
}
function Assert-PlainDirectory([string]$Path) {
    $directory = Get-Item -LiteralPath $Path -Force
    while ($null -ne $directory) {
        if (!(($directory.Attributes -band [IO.FileAttributes]::Directory)) -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Resource fixture directory is unsafe.'
        }
        $directory = $directory.Parent
    }
}
Assert-PlainDirectory $FixtureRoot
$ownership = Get-Item -LiteralPath (Join-Path $FixtureRoot 'fixture-owner.txt') -Force
if (@(Get-ChildItem -LiteralPath $FixtureRoot -Force).Count -ne 1 -or $ownership.PSIsContainer -or
    ($ownership.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
    [IO.File]::ReadAllText($ownership.FullName) -cne $token) { throw 'Resource fixture must start with only its ownership token.' }
$manifest = Get-Content -LiteralPath (Join-Path $StageRoot 'bundled-resource-manifest.json') -Raw | ConvertFrom-Json
if ($manifest.version -cnotmatch '^[0-9a-f]{64}$') { throw 'Invalid resource build manifest.' }
$identity = 'v-' + $manifest.version
$cache = Join-Path $FixtureRoot ('resources-v2\' + $identity)
$expected = @{}
foreach ($entry in $manifest.files) {
    if ($entry.path -cnotmatch '^(assets|scripts)/[A-Za-z0-9/_\.-]+$' -or $entry.path -match '(^|/)\.\.?(/|$)') {
        throw 'Unsafe resource manifest path.'
    }
    $relative = $entry.path.Replace('/', '\')
    if ($expected.ContainsKey($relative)) { throw 'Duplicate resource manifest path.' }
    $source = Join-Path $StageRoot $relative
    if ((Get-Item -LiteralPath $source).Length -ne $entry.size -or
        (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ine $entry.sha256) {
        throw 'Resource build manifest does not match source bytes.'
    }
    $expected[$relative] = $entry
}
# Three required PR02 resources extend the original 23 mandatory / 10 optional inventory.
if ($expected.Count -lt 26 -or $expected.Count -gt 36) { throw 'Unexpected bundled resource inventory count.' }
foreach ($seasonal in @('background.png','jiub.png','jiub-happy-hour.png')) {
    if (!$expected.ContainsKey('assets\christmas\' + $seasonal)) { throw 'Missing required Christmas bundled artwork.' }
}
$expectedWorkers = @('import-macro.ps1','extension-catalog.ps1','toggle-expansion-pack.ps1',
    'import-expansion-pack.ps1','select-expansion-package.ps1','tes3np-updater.ps1','fetch-release-notes.ps1')
foreach ($worker in $expectedWorkers) {
    if (!$expected.ContainsKey('scripts\' + $worker)) { throw 'Missing required bundled worker.' }
}
if (@($expected.Keys | Where-Object { $_ -like 'scripts\*' }).Count -ne 7) { throw 'Unexpected bundled worker.' }

function Start-ResourceProbe([string]$Path, [string]$Worker = '') {
    $si = New-Object Diagnostics.ProcessStartInfo
    $si.FileName = $Path
    $si.Arguments = '--check-resources' + $(if ($Worker) { ' ' + $Worker } else { '' })
    $si.WorkingDirectory = Split-Path $Path -Parent
    $si.UseShellExecute = $false
    $si.CreateNoWindow = $true
    $si.RedirectStandardOutput = $true
    $si.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($si)
    return $p
}
function Stop-Probe($Process) {
    if ($null -ne $Process) {
        try { if (!$Process.HasExited) { $Process.Kill(); $null = $Process.WaitForExit(5000) } }
        finally { $Process.Dispose() }
    }
}
function Finish-Probe($Process, [int]$ExpectedCode = 0) {
    $out = $Process.StandardOutput.ReadToEndAsync()
    $err = $Process.StandardError.ReadToEndAsync()
    if (!$Process.WaitForExit(30000) -or !$out.Wait(2000) -or !$err.Wait(2000)) { throw 'Resource probe timed out.' }
    if ($Process.ExitCode -ne $ExpectedCode) { throw "Resource probe unexpected exit $($Process.ExitCode)." }
    return $out.Result
}
function Get-Generation([string]$Output) {
    $match = [regex]::Match($Output, '(?m)^RESOURCE CACHE \| (v-[0-9a-f]{64})/(g-[0-9a-f]{32})\r?$')
    if (!$match.Success -or $match.Groups[1].Value -cne $identity) { throw 'Resource probe identity receipt invalid.' }
    return Join-Path $cache $match.Groups[2].Value
}
function Assert-Generation([string]$Root) {
    Assert-PlainDirectory $Root
    if ((Split-Path $Root -Parent) -ine $cache) { throw 'Unexpected resource generation parent.' }
    $marker = Join-Path $Root 'resource-version.txt'
    if ([IO.File]::ReadAllText($marker) -cne $manifest.version) { throw 'Resource marker is incorrect.' }
    $files = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force)
    if ($files.Count -ne ($expected.Count + 1)) { throw 'Resource extraction inventory differs.' }
    foreach ($relative in $expected.Keys) {
        $file = Get-Item -LiteralPath (Join-Path $Root $relative) -Force
        $entry = $expected[$relative]
        if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $file.Length -ne $entry.size -or (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ine $entry.sha256) {
            throw 'Resource file integrity differs.'
        }
    }
}
function Invoke-Probe([int]$ExpectedCode = 0) {
    $p = $null
    try {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $p = Start-ResourceProbe $Executable
        $output = Finish-Probe $p $ExpectedCode
        $timer.Stop()
        Write-Host "RESOURCE FIXTURE | probe exit $ExpectedCode | $($timer.ElapsedMilliseconds) ms"
        if ($ExpectedCode -eq 0) {
            $root = Get-Generation $output
            Assert-Generation $root
            return $root
        }
        if ($output -match 'RESOURCE CACHE \| v-') { throw 'Failed probe advertised a generation.' }
    }
    finally { Stop-Probe $p }
}
function Corrupt-File([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if (!$bytes.Length) { throw 'Cannot mutate empty resource.' }
    $bytes[0] = $bytes[0] -bxor 1
    [IO.File]::WriteAllBytes($Path, $bytes)
}
function Assert-Repair([string]$Previous) {
    $next = Invoke-Probe
    if ($next -ieq $Previous -or !(Test-Path -LiteralPath $Previous -PathType Container)) {
        throw 'Repair overwrote or removed an older resource generation.'
    }
    return $next
}
# Different executable paths defeat #SingleInstance Force as a false concurrency test.
$peer = Join-Path $FixtureRoot 'resource-probe-peer.exe'
Copy-Item -LiteralPath $Executable -Destination $peer
$p1 = $null; $p2 = $null
try {
    $p1 = Start-ResourceProbe $Executable
    $p2 = Start-ResourceProbe $peer
    $root1 = Get-Generation (Finish-Probe $p1)
    $root2 = Get-Generation (Finish-Probe $p2)
    if ($root1 -ine $root2 -or @(Get-ChildItem -LiteralPath $cache -Directory -Force).Count -ne 1) {
        throw 'Concurrent cold extraction did not converge.'
    }
    Assert-Generation $root1
    $root = $root1
    Write-Host 'PASS | concurrent cold resource extraction'
}
finally { Stop-Probe $p1; Stop-Probe $p2 }
$stamp = (Get-Item -LiteralPath (Join-Path $root 'resource-version.txt')).LastWriteTimeUtc
if ((Invoke-Probe) -ine $root -or (Get-Item -LiteralPath (Join-Path $root 'resource-version.txt')).LastWriteTimeUtc -ne $stamp) {
    throw 'Warm resource cache was rewritten.'
}
Write-Host 'PASS | warm resource reuse'
# Another content generation and the legacy namespace must remain untouched.
$legacy = Join-Path $FixtureRoot 'resources\v-00000000000000000000'
$other = Join-Path (Split-Path $cache -Parent) ('v-' + ('0' * 64))
$null = New-Item -Path $legacy -ItemType Directory -Force
$null = New-Item -Path $other -ItemType Directory
$legacySentinel = Join-Path $legacy 'sentinel.txt'
$otherSentinel = Join-Path $other 'sentinel.txt'
[IO.File]::WriteAllText($legacySentinel, 'LEGACY READERS')
[IO.File]::WriteAllText($otherSentinel, 'OTHER CONTENT READERS')
# Incomplete unpublished generation is deliberately ignored (not a killed-process receipt).
$stage = Join-Path $cache ('s-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -Path $stage -ItemType Directory
[IO.File]::WriteAllText((Join-Path $stage 'partial.txt'), 'inert incomplete staging')
if ((Invoke-Probe) -ine $root) { throw 'Incomplete stage changed selected generation.' }
Remove-Item -LiteralPath (Join-Path $root 'assets\backgrounds\launcher.png')
$old = $root; $root = Assert-Repair $old
if (Test-Path -LiteralPath (Join-Path $old 'assets\backgrounds\launcher.png')) { throw 'Repair modified previous generation.' }
Corrupt-File (Join-Path $root 'assets\backgrounds\character-book.png')
$old = $root; $root = Assert-Repair $old
Write-Host 'PASS | marker-preserving missing and same-size altered artwork'
$optional = $expected.Keys | Where-Object { $_ -like 'assets\icons\species\*' } | Select-Object -First 1
if ($optional) {
    Remove-Item -LiteralPath (Join-Path $root $optional)
    $root = Assert-Repair $root
    Write-Host 'PASS | bundled optional icon deletion repaired'
}
# Post-start corruption check: the live fixture checks, but never executes, a worker.
$signal = Join-Path (Split-Path $cache -Parent) 'worker-check-go'
foreach ($worker in $expectedWorkers) {
    $p = $null
    try {
        Write-Host "RESOURCE FIXTURE | worker $worker | START"
        $p = Start-ResourceProbe $Executable $worker
        $line1 = $p.StandardOutput.ReadLineAsync()
        if (!$line1.Wait(15000)) { throw 'Resource worker fixture did not initialize.' }
        $selected = Get-Generation $line1.Result
        if ($selected -ine $root) { throw 'Worker fixture selected unexpected generation.' }
        $line2 = $p.StandardOutput.ReadLineAsync()
        if (!$line2.Wait(5000)) { throw "Resource worker $worker readiness timed out." }
        if ($line2.Result -cne 'RESOURCE WORKER | READY') {
            $state = if ($null -eq $line2.Result) { 'EOF' } else { 'unexpected output' }
            $exit = if ($p.WaitForExit(1000)) { [string]$p.ExitCode } else { 'still running' }
            throw "Resource worker $worker readiness failed ($state; exit $exit)."
        }
        $target = Join-Path $selected ('scripts\' + $worker)
        if ($worker -eq 'import-macro.ps1') { Remove-Item -LiteralPath $target } else { Corrupt-File $target }
        [IO.File]::WriteAllText($signal, 'go')
        if ((Finish-Probe $p) -notmatch 'RESOURCE WORKER \| DENIED') { throw 'Altered worker not denied.' }
        Write-Host "RESOURCE FIXTURE | worker $worker | DENIED"
    }
    finally {
        Stop-Probe $p
        if (Test-Path -LiteralPath $signal) { Remove-Item -LiteralPath $signal }
    }
    $old = $root; $root = Assert-Repair $old
}
Write-Host 'PASS | all seven post-start worker integrity denials and repairs (no dispatch)'
[IO.File]::WriteAllText((Join-Path $root 'resource-version.txt'), ('0' * 64))
$root = Assert-Repair $root
[IO.File]::WriteAllText((Join-Path $root 'unexpected.txt'), 'inert-extra')
$root = Assert-Repair $root
Write-Host 'PASS | wrong marker and extra entry reject generation'
# A held publication lock must fail boundedly without changes.
$lock = [IO.File]::Open((Join-Path $cache 'publish.lock'), 'Open', 'ReadWrite', 'None')
try { Invoke-Probe 240 }
finally { $lock.Dispose() }
if ((Invoke-Probe) -ine $root) { throw 'Lock failure changed selected generation.' }
Write-Host 'PASS | bounded publication lock contention'
# Hardlink and junction targets stay outside the resource tree, inside the
# disposable build fixture. Remove only links after verifying the sentinel.
$outside = Join-Path $FixtureRoot 'outside-cache'
$null = New-Item -Path $outside -ItemType Directory
$sentinel = Join-Path $outside 'sentinel.txt'
Copy-Item -LiteralPath (Join-Path $StageRoot 'assets\controls\map-frame.png') -Destination $sentinel
$hash = (Get-FileHash -LiteralPath $sentinel).Hash
$target = Join-Path $root 'assets\controls\map-frame.png'
Remove-Item -LiteralPath $target
$linked = $false
try {
    try { $null = New-Item -ItemType HardLink -Path $target -Target $sentinel; $linked = $true }
    catch { Write-Host 'SKIP | hardlink fixture unavailable' }
    $root = Assert-Repair $root
    if ((Get-FileHash -LiteralPath $sentinel).Hash -ne $hash) { throw 'Hardlink outside sentinel changed.' }
    if ($linked) { Write-Host 'PASS | hardlink generation rejected' }
}
finally { if ($linked) { [IO.File]::Delete($target) } }
# Link an expected directory containing exact expected bytes, not an extra name.
$link = Join-Path $root 'assets\fonts'
$fontSentinel = Join-Path $outside 'fonts'
Copy-Item -LiteralPath $link -Destination $fontSentinel -Recurse
$fontHashes = @(Get-ChildItem -LiteralPath $fontSentinel -File | Sort-Object Name | Get-FileHash | Select-Object -ExpandProperty Hash)
Remove-Item -LiteralPath $link -Recurse
$linked = $false
try {
    try { $null = New-Item -ItemType Junction -Path $link -Target $fontSentinel; $linked = $true }
    catch { Write-Host 'SKIP | junction fixture unavailable' }
    $root = Assert-Repair $root
    $after = @(Get-ChildItem -LiteralPath $fontSentinel -File | Sort-Object Name | Get-FileHash | Select-Object -ExpandProperty Hash)
    if (($fontHashes -join ',') -cne ($after -join ',')) { throw 'Junction outside sentinel changed.' }
    if ($linked) { Write-Host 'PASS | junction generation rejected' }
}
finally { if ($linked) { [IO.Directory]::Delete($link, $false) } }
# A blocked version root must refuse rather than fall back. Retain the
# original cache under a temporary fixture-only name and restore it afterward.
$blocked = $cache + '-held'
[IO.Directory]::Move($cache, $blocked)
try {
    [IO.File]::WriteAllText($cache, 'blocked version root')
    Invoke-Probe 240
    if ([IO.File]::ReadAllText($cache) -cne 'blocked version root') { throw 'Blocked root was changed.' }
}
finally {
    if ([IO.File]::Exists($cache)) { [IO.File]::Delete($cache) }
    [IO.Directory]::Move($blocked, $cache)
}
if ((Invoke-Probe) -ine $root) { throw 'Blocked-root test changed selected generation.' }
Assert-Generation $root
Write-Host 'PASS | blocked resource root fails closed'
# Fill the bounded repair capacity with inert abandoned stages. A sharing
# violation on a valid generation must deny startup, never rewrite bytes.
while (@(Get-ChildItem -LiteralPath $cache -Directory -Force).Count -lt 16) {
    $null = New-Item -Path (Join-Path $cache ('s-' + [guid]::NewGuid().ToString('N'))) -ItemType Directory
}
$lockedPath = Join-Path $root 'assets\backgrounds\launcher.png'
$before = (Get-FileHash -LiteralPath $lockedPath).Hash
$lockedFile = [IO.File]::Open($lockedPath, 'Open', 'Read', 'None')
try { Invoke-Probe 240 }
finally { $lockedFile.Dispose() }
if ((Get-FileHash -LiteralPath $lockedPath).Hash -ne $before -or (Invoke-Probe) -ine $root) {
    throw 'Locked resource or cache capacity changed verified generation.'
}
if ([IO.File]::ReadAllText($legacySentinel) -cne 'LEGACY READERS' -or
    [IO.File]::ReadAllText($otherSentinel) -cne 'OTHER CONTENT READERS') {
    throw 'An older resource generation was changed.'
}
Write-Host 'PASS | locked resource, bounded capacity and legacy/other content preservation'
Assert-Generation $root
Write-Host 'COMPLETE | Compiled resource cache fixture'
return $root
