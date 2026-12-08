# Build the checked-out development revision with the approved console client.
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[0-9a-f]{40}$')]
    [string]$ExpectedRevision,
    [switch]$NoLaunch
)
$ErrorActionPreference = 'Stop'
$releaseZipHash = '1fb8b349d465e4e41ff71d54755a63410b891ea2e6530409294585fd421f78d2'
$approvedExeHash = '9028acd49dd6d87df54daa1fd4c3ea393e5e80f3680d0b4ef01d364a0d28d50b'
$root = Split-Path -Parent $PSScriptRoot
$temporary = $null
$oldExe = $env:TES3NP_MARKERLESS_CONSOLE_EXE
$oldDlls = $env:TES3NP_MARKERLESS_CONSOLE_DLLS

function Assert-ClientFiles($manifestPath, $exe, $dlls) {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if (@($manifest.files).Count -ne 46) { throw 'Expected exactly 46 console-client manifest entries.' }
    $seen = @{}
    foreach ($entry in $manifest.files) {
        $relative = [string]$entry.path
        if (!$relative -or $seen.ContainsKey($relative) -or $relative -match '(^/|\\|:|(^|/)\.\.(/|$))') {
            throw 'Invalid or duplicate console-client manifest path.'
        }
        if ([string]$entry.sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid console-client hash.' }
        $seen[$relative] = $true
        if ($relative -eq 'tes3mp.exe') {
            if ($entry.sha256 -ine $approvedExeHash) { throw 'Unapproved console-client executable.' }
            $file = $exe
        } else {
            if ($relative -notmatch '\.dll$') { throw 'Unexpected console-client payload.' }
            $file = Join-Path $dlls $relative
        }
        if (!(Test-Path -LiteralPath $file -PathType Leaf) -or
            (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ine $entry.sha256) {
            throw "Console-client verification failed: $relative"
        }
    }
    if (!$seen.ContainsKey('tes3mp.exe')) { throw 'Verified client executable missing.' }
    $dllFiles = @(Get-ChildItem -LiteralPath $dlls -Recurse -File -Force)
    if ($dllFiles.Count -ne 45 -or @($dllFiles | Where-Object { $_.Extension -ine '.dll' }).Count) {
        throw 'Expected exactly 45 matching DLL files.'
    }
}

function Assert-MatchingFile($source, $installed) {
    if (!(Test-Path -LiteralPath $installed -PathType Leaf) -or
        (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne
        (Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash) {
        throw "Installed file missing or hash mismatch: $installed"
    }
}

Push-Location -LiteralPath $root
try {
    if (Get-Process -Name 'tes3np','tes3mp','tes3np.ChatHost' -ErrorAction SilentlyContinue) {
        throw 'Close the launcher, Chat Host and all TES3MP game clients before rebuilding.'
    }
    $currentBranch = git branch --show-current
    if ($LASTEXITCODE -ne 0 -or $currentBranch -ne 'Update/v0.1.22-alpha') { throw 'Incorrect development branch.' }
    $dirty = git status --porcelain --untracked-files=no
    if ($LASTEXITCODE -ne 0 -or $dirty) { throw 'Tracked working tree is not clean.' }
    $localHead = git rev-parse HEAD
    if ($LASTEXITCODE -ne 0 -or $localHead -ne $ExpectedRevision) { throw 'Unexpected local development revision.' }
    Write-Host 'PASS: Exact development revision verified.' -ForegroundColor Green

    $cache = Join-Path $root 'build\verified-client'
    $exe = Join-Path $cache 'tes3mp.exe'
    $dlls = Join-Path $cache 'dlls'
    $manifestPath = Join-Path $cache 'original\licenses\TES3MP\markerless-source\client-files.json'
    try {
        Assert-ClientFiles $manifestPath $exe $dlls
    } catch {
        Write-Host 'Local verified payload unavailable. Recovering from the hash-pinned published release.'
        $temporary = Join-Path $env:TEMP ('tes3np-integration-client-' + [Guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $temporary
        $zip = Join-Path $temporary 'published.zip'
        Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/IAmShawn98/tes3np/releases/download/v0.1.21-alpha.2/tes3np-v0.1.21-alpha.2-windows.zip' -OutFile $zip
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ine $releaseZipHash) { throw 'Published ZIP hash mismatch.' }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $extract = Join-Path $temporary 'original'
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $extract)
        $manifestPath = Join-Path $extract 'licenses\TES3MP\markerless-source\client-files.json'
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        if (@($manifest.files).Count -ne 46) { throw 'Published console-client manifest is incomplete.' }
        $dlls = Join-Path $temporary 'dlls'
        $null = New-Item -ItemType Directory -Path $dlls
        $exe = Join-Path $extract 'client\tes3mp.exe'
        $seen = @{}
        foreach ($entry in $manifest.files) {
            $relative = [string]$entry.path
            if (!$relative -or $seen.ContainsKey($relative) -or $relative -match '(^/|\\|:|(^|/)\.\.(/|$))') { throw 'Invalid manifest path.' }
            $seen[$relative] = $true
            if ($relative -eq 'tes3mp.exe') { continue }
            if ($relative -notmatch '\.dll$') { throw 'Unexpected manifest entry.' }
            $source = Join-Path (Join-Path $extract 'client') $relative
            $target = Join-Path $dlls $relative
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force
            Copy-Item -LiteralPath $source -Destination $target
        }
        Assert-ClientFiles $manifestPath $exe $dlls
    }
    $env:TES3NP_MARKERLESS_CONSOLE_EXE = $exe
    $env:TES3NP_MARKERLESS_CONSOLE_DLLS = $dlls
    Write-Host 'PASS: All 46 approved console-client files verified.' -ForegroundColor Green

    cmd.exe /c 'call "Build tes3np.bat" /noninteractive'
    if ($LASTEXITCODE -ne 0) { throw 'Launcher build failed. Do not launch the old executable.' }
    python scripts/check-windows-package.py dist/tes3np-windows.zip --require-console-client
    if ($LASTEXITCODE -ne 0) { throw 'Strict package validation failed.' }

    $dist = Join-Path $root 'dist\local-build'
    Assert-MatchingFile (Join-Path $dist 'tes3np.exe') (Join-Path $root 'tes3np.exe')
    foreach ($folder in @('client','runtime','licenses','chat-host')) {
        $sourceFolder = Join-Path $dist $folder
        if (!(Test-Path -LiteralPath $sourceFolder -PathType Container)) { throw "Missing extracted folder: $folder" }
        foreach ($file in Get-ChildItem -LiteralPath $sourceFolder -Recurse -File -Force) {
            $relative = $file.FullName.Substring($dist.Length + 1)
            Assert-MatchingFile $file.FullName (Join-Path $root $relative)
        }
    }
    Write-Host 'PASS: Fresh canonical launcher installation verified.' -ForegroundColor Green
    if (!$NoLaunch) { Start-Process -FilePath (Join-Path $root 'tes3np.exe') -WorkingDirectory $root }
} finally {
    $env:TES3NP_MARKERLESS_CONSOLE_EXE = $oldExe
    $env:TES3NP_MARKERLESS_CONSOLE_DLLS = $oldDlls
    if ($temporary -and (Test-Path -LiteralPath $temporary -PathType Container)) {
        Remove-Item -LiteralPath $temporary -Recurse -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
}
