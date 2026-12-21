# Distribution writers and the local installer cooperate on one dist lock.
# The durable intent points at a retained, verified ZIP. Recovery rolls forward
# rather than trying to reconstruct a directory/ZIP pair from a partial rename.
function Enter-DistributionLock([string]$Dist) {
    $path = [IO.Path]::GetFullPath($Dist).TrimEnd([char[]]@('\','/'))
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($path.ToUpperInvariant()))).Replace('-','') }
    finally { $sha.Dispose() }
    $mutex = New-Object Threading.Mutex($false, "tes3np-dist-$key")
    try {
        $held = $false
        try { $held = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (!$held) { throw 'Another distribution publication or local installation is active.' }
        return $mutex
    } catch { $mutex.Dispose(); throw }
}
function Assert-DistributionPath([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($full)
    $current = $root
    foreach ($part in ($full.Substring($root.Length) -split '[\\/]')) {
        if (!$part) { continue }
        $current = Join-Path $current $part
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Linked distribution path.' }
    }
}
function Get-DistributionHash([string]$Path) {
    Assert-DistributionPath $Path
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { throw 'Distribution ZIP missing.' }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Copy-DurableDistributionFile([string]$Source,[string]$Target) {
    [IO.File]::Copy($Source,$Target,$false)
    $stream = [IO.File]::Open($Target,[IO.FileMode]::Open,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Flush($true) } finally { $stream.Dispose() }
}
function Assert-DistributionTree([string]$Root) {
    Assert-DistributionPath $Root
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push($Root)
    while ($stack.Count) {
        foreach ($item in (Get-ChildItem -LiteralPath ($stack.Pop()) -Force)) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked distribution content.' }
            if ($item.PSIsContainer) { $stack.Push($item.FullName) }
        }
    }
}
function Test-DistributionTreeMatch([string]$Left,[string]$Right) {
    Assert-DistributionTree $Left
    Assert-DistributionTree $Right
    $leftFiles = @(Get-ChildItem -LiteralPath $Left -Recurse -File -Force)
    $rightFiles = @(Get-ChildItem -LiteralPath $Right -Recurse -File -Force)
    if ($leftFiles.Count -ne $rightFiles.Count) { return $false }
    foreach ($file in $leftFiles) {
        $other = Join-Path $Right ($file.FullName.Substring($Left.Length + 1))
        if (!(Test-Path -LiteralPath $other -PathType Leaf) -or
            (Get-DistributionHash $file.FullName) -cne (Get-DistributionHash $other)) { return $false }
    }
    return $true
}
function Complete-DistributionPublication([string]$Dist, [string]$FailAt = '') {
    $pending = Join-Path $Dist '.tes3np-publish-pending.json'
    Assert-DistributionPath $pending
    if (!(Test-Path -LiteralPath $pending)) { return }
    $intent = Get-Content -LiteralPath $pending -Raw | ConvertFrom-Json
    if ($intent.version -ne 1 -or $intent.id -notmatch '^[0-9a-f]{32}$' -or $intent.sha256 -notmatch '^[0-9A-F]{64}$') {
        throw 'Invalid distribution publication intent.'
    }
    $work = Join-Path $Dist ('.publish-' + $intent.id)
    $source = Join-Path $work 'verified.zip'
    $next = Join-Path $work 'next'
    $previous = Join-Path $work 'previous'
    $replacement = Join-Path $work 'replacement.zip'
    $targetDir = Join-Path $Dist 'tes3np-windows'
    $targetZip = Join-Path $Dist 'tes3np-windows.zip'
    foreach ($path in @($work,$next,$previous,$replacement,$targetDir,$targetZip)) { Assert-DistributionPath $path }
    if ((Get-DistributionHash $source) -cne $intent.sha256) { throw 'Pending publication ZIP bytes changed.' }

    # Recreate the next directory from the retained ZIP on every recovery.
    # A prior process may have stopped halfway through extracting it.
    if (Test-Path -LiteralPath $next) {
        Assert-DistributionTree $next
        Remove-Item -LiteralPath $next -Recurse -Force
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($source,$next)
    if (Test-Path -LiteralPath $targetDir) {
        if (!(Test-DistributionTreeMatch $targetDir $next)) {
            if (Test-Path -LiteralPath $previous) { throw 'Canonical directory changed during pending publication.' }
            [IO.Directory]::Move($targetDir,$previous)
        }
    }
    if ($FailAt -eq 'after-old-directory') { throw 'Injected interruption after previous directory move.' }
    if (!(Test-Path -LiteralPath $targetDir)) { [IO.Directory]::Move($next,$targetDir) }
    if ($FailAt -eq 'after-new-directory') { throw 'Injected interruption after new directory move.' }
    if (!(Test-Path -LiteralPath $targetZip -PathType Leaf) -or (Get-DistributionHash $targetZip) -cne $intent.sha256) {
        if (Test-Path -LiteralPath $replacement) { [IO.File]::Delete($replacement) }
        Copy-DurableDistributionFile $source $replacement
        if ((Get-DistributionHash $replacement) -cne $intent.sha256) { throw 'Distribution replacement ZIP hash mismatch.' }
        if ([IO.File]::Exists($targetZip)) { [IO.File]::Replace($replacement,$targetZip,[NullString]::Value) }
        else { [IO.File]::Move($replacement,$targetZip) }
    }
    if ($FailAt -eq 'after-zip') { throw 'Injected interruption after ZIP promotion.' }
    if ((Get-DistributionHash $targetZip) -cne $intent.sha256) { throw 'Canonical ZIP hash mismatch.' }
    # The canonical directory came from the exact ZIP or matched its file set.
    Remove-Item -LiteralPath $pending -Force
    try { Assert-DistributionTree $work; Remove-Item -LiteralPath $work -Recurse -Force } catch { Write-Warning 'Completed publication scratch retained.' }
}
function Publish-VerifiedDistribution([string]$Dist,[string]$Zip,[string]$FailAt = '') {
    Assert-DistributionPath $Dist
    [IO.Directory]::CreateDirectory($Dist) | Out-Null
    $mutex = Enter-DistributionLock $Dist
    try {
        Complete-DistributionPublication $Dist
        $id = [Guid]::NewGuid().ToString('N')
        $work = Join-Path $Dist ('.publish-' + $id)
        [IO.Directory]::CreateDirectory($work) | Out-Null
        $source = Join-Path $work 'verified.zip'
        $hash = Get-DistributionHash $Zip
        Copy-DurableDistributionFile $Zip $source
        if ((Get-DistributionHash $source) -cne $hash) { throw 'Publication copy hash mismatch.' }
        $pending = Join-Path $Dist '.tes3np-publish-pending.json'
        $temporary = Join-Path $work 'intent.tmp'
        $bytes = [Text.Encoding]::UTF8.GetBytes((@{version=1; id=$id; sha256=$hash} | ConvertTo-Json -Compress))
        $stream = [IO.FileStream]::new($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
        [IO.File]::Move($temporary,$pending)
        if ($FailAt -eq 'after-intent') { throw 'Injected interruption after publication intent.' }
        Complete-DistributionPublication $Dist $FailAt
    } finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
}
