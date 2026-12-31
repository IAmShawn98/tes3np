# Build the checked-out development revision with the approved console client.
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[0-9a-f]{40}$')]
    [string]$ExpectedRevision,
    [switch]$NoLaunch
)
$ErrorActionPreference = 'Stop'
$releaseZipHash = '1fb8b349d465e4e41ff71d54755a63410b891ea2e6530409294585fd421f78d2'
$root = Split-Path -Parent $PSScriptRoot
$temporary = $null
$oldExe = $env:TES3NP_MARKERLESS_CONSOLE_EXE
$oldDlls = $env:TES3NP_MARKERLESS_CONSOLE_DLLS

. (Join-Path $PSScriptRoot 'approved-console-client.ps1')
$approvedCandidate = Get-Content -LiteralPath (Join-Path $root 'research\markerless\console-candidate.json') -Raw | ConvertFrom-Json

function Assert-ClientFiles($manifestPath, $exe, $dlls) {
    Assert-ConsolePath $manifestPath $false
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    Assert-ConsoleManifest $manifest $approvedCandidate
    Assert-ApprovedConsoleInputs $exe $dlls $approvedCandidate
}

function Assert-MatchingFile($source, $installed) {
    if (!(Test-Path -LiteralPath $installed -PathType Leaf) -or
        (GetTes3npSha256 $source) -ne
        (GetTes3npSha256 $installed)) {
        throw "Installed file missing or hash mismatch: $installed"
    }
}

Push-Location -LiteralPath $root
try {
    if (Get-Process -Name 'tes3np','tes3mp','tes3np.ChatHost','tes3np-trainer-worker' -ErrorAction SilentlyContinue) {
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
        if ((GetTes3npSha256 $zip) -ine $releaseZipHash) { throw 'Published ZIP hash mismatch.' }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $extract = Join-Path $temporary 'original'
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $extract)
        $manifestPath = Join-Path $extract 'licenses\TES3MP\markerless-source\client-files.json'
        Assert-ConsolePath $manifestPath $false
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        Assert-ConsoleManifest $manifest $approvedCandidate
        $dlls = Join-Path $temporary 'dlls'
        $null = New-Item -ItemType Directory -Path $dlls
        $exe = Join-Path $extract 'client\tes3mp.exe'
        foreach ($entry in $approvedCandidate.files) {
            $relative = [string]$entry.path
            if ($relative -ceq 'tes3mp.exe') { continue }
            $source = Join-Path (Join-Path $extract 'client') $relative
            Assert-ConsoleFile $source $entry.sha256
            $target = Join-Path $dlls $relative
            New-ConsoleFileParent $dlls $relative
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
    Assert-MatchingFile (Join-Path $dist 'tes3np-trainer-worker.exe') (Join-Path $root 'tes3np-trainer-worker.exe')
    # The development ZIP is native-only. Existing old installed interpreters
    # are retained untouched; an extracted native ZIP must not contain one.
    if (Test-Path -LiteralPath (Join-Path $dist 'runtime')) {
        throw 'Unexpected standalone runtime in native development package.'
    }
    foreach ($folder in @('client','licenses','chat-host')) {
        $sourceFolder = Join-Path $dist $folder
        if (!(Test-Path -LiteralPath $sourceFolder -PathType Container)) { throw "Missing extracted folder: $folder" }
        foreach ($file in Get-ChildItem -LiteralPath $sourceFolder -Recurse -File -Force) {
            $relative = $file.FullName.Substring($dist.Length + 1)
            Assert-MatchingFile $file.FullName (Join-Path $root $relative)
        }
    }
    Write-Host 'PASS: Fresh development launcher and Trainer worker installation verified.' -ForegroundColor Green
    if (!$NoLaunch) { Start-Process -FilePath (Join-Path $root 'tes3np.exe') -WorkingDirectory $root }
} finally {
    $env:TES3NP_MARKERLESS_CONSOLE_EXE = $oldExe
    $env:TES3NP_MARKERLESS_CONSOLE_DLLS = $oldDlls
    if ($temporary -and (Test-Path -LiteralPath $temporary -PathType Container)) {
        Remove-Item -LiteralPath $temporary -Recurse -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
}
