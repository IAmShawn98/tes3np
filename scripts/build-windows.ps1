# Normal development output has only the compiled launcher and fixed Trainer
# worker. An explicit compatibility build is reserved for a separately
# approved transition from installed updaters that require the old file.
param([switch]$LegacyUpdateCompatibility)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Local build diagnostics contain only fixed test labels, outcomes and timings.
# They are never copied into the distribution or uploaded.
$script:RegressionResults = [System.Collections.Generic.List[string]]::new()
$buildStarted = [DateTime]::UtcNow.ToString('o')
$buildCompleted = $false
$resourceFixtureSet = $false
$menuReceipt = $null
$trainerGuiReceipt = $null

function Step([string]$Message) { Write-Host "BUILD CHECKPOINT | $Message" }

. (Join-Path $PSScriptRoot 'approved-console-client.ps1')

function Invoke-BuildProcess(
    [string]$Executable, [string]$Arguments, [string]$Label, [int]$TimeoutMs,
    [string]$WorkingDirectory = $projectRoot, [switch]$ShowOutput, [string]$RequiredReceipt, [switch]$RejectWarnings, [int]$ExpectedExitCode = 0
) {
    Step "Starting $Label"
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $Executable
    $start.Arguments = $Arguments
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $process = $null
    $result = 'FAILED'
    try {
        $process = [Diagnostics.Process]::Start($start)
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit($TimeoutMs)) {
            $result = 'TIMEOUT'
            try { $process.Kill() } catch {}
            throw "$Label timed out after $TimeoutMs ms."
        }
        if (!$output.Wait(2000) -or !$errors.Wait(2000)) {
            throw "$Label closed without completing its output."
        }
        $exitCode = $process.ExitCode
        if ($ShowOutput -or $exitCode -ne 0) {
            if ($output.Result) { Write-Host $output.Result }
            if ($errors.Result) { Write-Host $errors.Result }
        }
        if ($RejectWarnings -and ($output.Result + $errors.Result) -match '(?i)Warning:|This line will never execute|appears to never be assigned') {
            throw "$Label produced AutoHotkey warnings."
        }
        if ($RequiredReceipt -and ($output.Result -notmatch $RequiredReceipt -or
            ($output.Result + $errors.Result) -match '(?i)Warning:|This line will never execute|appears to never be assigned')) {
            throw "$Label did not produce a clean completion receipt."
        }
        $result = if ($exitCode -eq $ExpectedExitCode) { 'PASS' } else { "FAIL (exit $exitCode)" }
        Step "$Label exited with code $exitCode"
        return $exitCode
    } finally {
        $timer.Stop()
        $elapsed = $timer.ElapsedMilliseconds
        $entry = "PROCESS | $Label | $result | $elapsed ms"
        $script:RegressionResults.Add($entry)
        Write-Host $entry
        if ($null -ne $process) { $process.Dispose() }
    }
}

function Save-RegressionReport {
    # Keep the last report even when a required gate fails. Do not include
    # arbitrary process output, desktop content, machine paths or diagnostics.
    try {
        $reportFolder = Join-Path $projectRoot 'build'
        $null = New-Item -ItemType Directory -Path $reportFolder -Force
        $status = if ($buildCompleted) { 'PASS' } else { 'FAILED OR INCOMPLETE' }
        $lines = @("Build started UTC: $buildStarted", "Distribution build: $status")
        $lines += @($script:RegressionResults.ToArray())
        foreach ($receipt in @($trainerGuiReceipt, $menuReceipt)) {
            if ($receipt -and (Test-Path -LiteralPath $receipt -PathType Leaf)) {
                $lines += @(Get-Content -LiteralPath $receipt -Encoding UTF8 |
                    Where-Object { $_ -match '^(PHASE \| [A-Za-z0-9 /-]+|TEST \| [A-Za-z0-9 /-]+ \| (START|(?:PASS|FAIL) \| [0-9]+ ms)|COMPLETE \| Compiled menu smoke test|COMPLETE \| Native Trainer GUI smoke test \| 6)$' })
            }
        }
        Set-Content -LiteralPath (Join-Path $reportFolder 'regression-summary.txt') -Value $lines -Encoding UTF8
        Step 'Local regression timing report: build/regression-summary.txt'
    } catch {
        Write-Warning 'Could not save the optional local regression timing report.'
    }
}

# Public GitHub downloads occasionally return 502/503/504 during an otherwise
# healthy Windows build. Retry with bounded delays, rejecting partial files.
# The whole build continues to fail closed after three attempts.
function GetOfficialRelease([string]$Uri, [hashtable]$Headers, [string]$Label) {
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            return (Invoke-RestMethod -Uri $Uri -Headers $Headers -TimeoutSec 90 -ErrorAction Stop)
        }
        catch {
            if ($attempt -ge 3) {
                throw "Could not retrieve $Label release metadata after 3 attempts: $($_.Exception.Message)"
            }
            Step "$Label metadata request failed; retrying ($attempt/3)"
            Start-Sleep -Seconds (2 * $attempt)
        }
    }
}
function SaveOfficialDownload(
    [string]$Uri, [string]$Destination, [hashtable]$Headers, [string]$Label,
    [string]$MirrorUri = '', [string]$ExpectedSha256 = '',
    [hashtable]$MirrorHeaders = $null
) {
    # A release mirrored on another official host must match the SHA-256 from
    # GitHub's release metadata. No hash, no mirror and no unverified bypass.
    if ($MirrorUri -and $ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$') {
        throw "$Label mirror requires an official release SHA-256 digest."
    }
    $endpoints = @($Uri)
    if ($MirrorUri) { $endpoints += $MirrorUri }
    $lastError = 'no response'
    foreach ($endpoint in $endpoints) {
        if (!$endpoint.StartsWith('https://', [StringComparison]::OrdinalIgnoreCase)) {
            throw "$Label download was not HTTPS."
        }
        # Move to the independently hosted archive promptly after persistent
        # GitHub release-asset 504s, but still retry temporary mirror outages.
        $maxAttempts = if ($MirrorUri -and $endpoint -eq $Uri) { 2 } else { 3 }
        for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
            try {
                if ([IO.File]::Exists($Destination)) { [IO.File]::Delete($Destination) }
                $requestHeaders = if ($endpoint -eq $MirrorUri -and $null -ne $MirrorHeaders) { $MirrorHeaders } else { $Headers }
                Invoke-WebRequest -Uri $endpoint -OutFile $Destination -Headers $requestHeaders -TimeoutSec 120 -UseBasicParsing -ErrorAction Stop
                if (![IO.File]::Exists($Destination) -or (Get-Item -LiteralPath $Destination).Length -le 0) {
                    throw "The $Label download was empty."
                }
                if ($ExpectedSha256 -and (GetTes3npSha256 $Destination) -ine $ExpectedSha256) {
                    throw "$Label SHA-256 did not match GitHub release metadata."
                }
                return
            }
            catch {
                $lastError = $_.Exception.Message
                if ([IO.File]::Exists($Destination)) {
                    try { [IO.File]::Delete($Destination) } catch {}
                }
                if ($attempt -lt $maxAttempts) {
                    Step "$Label download unavailable; retrying ($attempt/$maxAttempts)"
                    Start-Sleep -Seconds (2 * $attempt)
                }
            }
        }
        if ($endpoint -eq $Uri -and $MirrorUri) {
            Step "GitHub download unavailable; trying verified official $Label mirror"
        }
    }
    throw "Could not download $Label from official sources: $lastError"
}
function CheckOfficialZip([string]$Path, [string]$Label) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        if ($archive.Entries.Count -lt 1) { throw "$Label release ZIP contains no files." }
    }
    finally { $archive.Dispose() }
}

$projectRoot = Split-Path $PSScriptRoot -Parent
# Every build gets a separate scratch tree. A stale Windows file lock from a
# previous run must never block a new build or collide with active tools.
$buildRoot = Join-Path $env:TEMP ('tes3np-build-' + [guid]::NewGuid().ToString('N'))
$tools = Join-Path $buildRoot 'tools'
$dist = Join-Path $projectRoot 'dist'
$package = Join-Path $buildRoot 'tes3np-windows'
$zip = Join-Path $buildRoot 'tes3np-windows.zip'
try {
    . (Join-Path $PSScriptRoot 'distribution-transaction.ps1')
    if (Test-Path -LiteralPath (Join-Path $dist '.tes3np-publish-pending.json')) {
        Step 'Recovering interrupted distribution publication'
        $distributionLock = Enter-DistributionLock $dist
        try { Complete-DistributionPublication $dist }
        finally { $distributionLock.ReleaseMutex(); $distributionLock.Dispose() }
    }
    # Validate before removing dist or downloading build tools. A broken
    # PowerShell helper must never replace the last good local build.
    Step 'Validating PowerShell helper syntax before packaging'
    & (Join-Path $PSScriptRoot 'check-powershell.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'PowerShell syntax validation failed. Previous build artifacts were not removed.' }
    Step 'Validating source tree and patch manifest before packaging'
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (!$python) { throw 'Python is required to generate embedded resources and validate the source tree.' }
    Step 'Testing release evidence validation with inert fixtures'
    & python (Join-Path $PSScriptRoot 'test-release-gates.py')
    if ($LASTEXITCODE -ne 0) { throw 'Release evidence fixture failed. Previous build artifacts were not removed.' }
    Step 'Validating deterministic bundled-resource manifest and extraction generation'
    & python (Join-Path $PSScriptRoot 'test-bundled-resource-generator.py')
    if ($LASTEXITCODE -ne 0) { throw 'Bundled resource generator fixture failed.' }
    & python (Join-Path $PSScriptRoot 'project.py') check
    if ($LASTEXITCODE -ne 0) { throw 'Source validation failed. Previous build artifacts were not removed.' }
    Step 'Checking embedded Chat Host architecture before packaging'
    & python (Join-Path $PSScriptRoot 'check-chat-architecture.py')
    if ($LASTEXITCODE -ne 0) { throw 'Chat Host architecture validation failed. Previous build artifacts were not removed.' }
    Step 'Checking privacy of diagnostic output and log-copy paths'
    & python (Join-Path $PSScriptRoot 'check-diagnostic-privacy.py')
    if ($LASTEXITCODE -ne 0) { throw 'Diagnostic privacy validation failed. Previous build artifacts were not removed.' }
    Step 'Checking independent approved console-client integrity with inert fixtures'
    & (Join-Path $PSScriptRoot 'test-approved-console-client.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Approved console input fixture failed. Previous build artifacts were not removed.' }
    & python (Join-Path $PSScriptRoot 'test-approved-console-package.py')
    if ($LASTEXITCODE -ne 0) { throw 'Approved console package fixture failed. Previous build artifacts were not removed.' }
    & python (Join-Path $PSScriptRoot 'test-trainer-package.py')
    if ($LASTEXITCODE -ne 0) { throw 'Native Trainer package and retired extension fixture failed.' }
    Step 'Testing ZIP and extracted-folder Expansion Pack imports using disposable fixture files'
    & (Join-Path $PSScriptRoot 'test-import-expansion-folder.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Expansion Pack folder/ZIP importer fixture failed. Previous build artifacts were not removed.' }
    Step 'Testing installed-only Expansion Pack toggle in a disposable game directory'
    & (Join-Path $PSScriptRoot 'test-expansion-toggle.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Installed Expansion Pack toggle fixture failed. Previous build artifacts were not removed.' }
    Step 'Checking native Windows Expansion Pack picker COM interfaces (no dialog shown)'
    $powershell51 = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $powershell51 -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'select-expansion-package.ps1') -SmokeTest
    if ($LASTEXITCODE -ne 0) { throw 'Native Expansion Pack picker COM smoke test failed. Previous build artifacts were not removed.' }
    Step 'Testing updater and local installation transaction recovery'
    & (Join-Path $PSScriptRoot 'test-updater-transaction.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Updater transaction fixture failed. Previous build artifacts were not removed.' }
    Step 'Testing durable distribution pair promotion at each interruption boundary'
    & (Join-Path $PSScriptRoot 'test-distribution-transaction.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Distribution publication fixture failed. Previous build artifacts were not removed.' }
    Step 'Preflight compiling Chat Host before downloading tools'
    $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
    if (!$dotnet) { throw 'Building embedded chat requires .NET 8 SDK. Install the .NET 8 SDK and rerun the build.' }
    $hostProject = Join-Path $projectRoot 'game-chat\tes3np.GameChat.csproj'
    & dotnet build $hostProject -c Release -r win-x64 --no-self-contained
    if ($LASTEXITCODE -ne 0) { throw 'Chat Host preflight compilation failed. Previous build artifacts were not removed.' }
    Step 'Starting Windows launcher build'
    if (Test-Path $buildRoot) { Remove-Item $buildRoot -Recurse -Force }
    $null = New-Item $tools -ItemType Directory

    $consoleExe = $env:TES3NP_MARKERLESS_CONSOLE_EXE
    $consoleDlls = $env:TES3NP_MARKERLESS_CONSOLE_DLLS
    $consolePayload = $null
    if ($consoleExe -or $consoleDlls) {
        if (!$consoleExe -or !$consoleDlls) {
            throw 'Set both TES3NP_MARKERLESS_CONSOLE_EXE and TES3NP_MARKERLESS_CONSOLE_DLLS to build the source-built candidate.'
        }
        $markerlessResearch = Join-Path $projectRoot 'research\markerless'
        $consoleCandidate = Get-Content -LiteralPath (Join-Path $markerlessResearch 'console-candidate.json') -Raw | ConvertFrom-Json
        . (Join-Path $PSScriptRoot 'stage-markerless-console.ps1')
        $consoleStage = Join-Path $tools 'markerless-console'
        $consolePayload = Stage-MarkerlessConsole $consoleExe $consoleDlls $consoleStage $consoleCandidate
        Step 'Verified the tested console EXE and staged its 45 matching DLLs'
    }

    $headers = @{ 'User-Agent' = 'tes3np-build'; 'Accept' = 'application/vnd.github+json' }
    if ($env:GITHUB_TOKEN) {
        $headers['Authorization'] = "Bearer $($env:GITHUB_TOKEN)"
        $headers['X-GitHub-Api-Version'] = '2022-11-28'
    }
    # Fetch and inspect all upstream artifacts BEFORE clearing the last good
    # dist build. An intermittent GitHub gateway timeout must not destroy it.
    Step 'Querying AutoHotkey/AutoHotkey release metadata'
    $ahkRelease = GetOfficialRelease 'https://api.github.com/repos/AutoHotkey/AutoHotkey/releases/latest' $headers 'AutoHotkey'
    $ahkAsset = $ahkRelease.assets | Where-Object name -match '^AutoHotkey_2\.0\.\d+\.zip$' | Select-Object -First 1
    if (!$ahkAsset) { throw 'Could not find an official AutoHotkey v2.0 release ZIP.' }
    if ($ahkAsset.browser_download_url -notmatch '^https://github\.com/AutoHotkey/AutoHotkey/releases/download/') {
        throw 'Unexpected AutoHotkey release download source.'
    }
    if ($ahkAsset.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') {
        throw 'Official AutoHotkey release SHA-256 digest is unavailable; refusing unverified archive.'
    }
    $expectedAhkHash = $Matches[1]
    $ahkMirror = 'https://docs.autohotkey.com/download/2.0/' + $ahkAsset.name
    Step "Downloading AutoHotkey/AutoHotkey $($ahkRelease.tag_name): $($ahkAsset.name)"
    $ahkZip = Join-Path $tools 'autohotkey.zip'
    # GitHub and AutoHotkey's own download directory publish the same version.
    # Verify every source against the release metadata, including local cache.
    $ahkCacheDir = Join-Path $env:LOCALAPPDATA 'tes3np\build-download-cache'
    $cachedAhkZip = Join-Path $ahkCacheDir $ahkAsset.name
    $cachedAhkValid = $false
    if ([IO.File]::Exists($cachedAhkZip)) {
        try { $cachedAhkValid = (GetTes3npSha256 $cachedAhkZip) -ieq $expectedAhkHash }
        catch { $cachedAhkValid = $false }
    }
    if ($cachedAhkValid) {
        Step 'Using cached official AutoHotkey ZIP (SHA-256 verified)'
        Copy-Item -LiteralPath $cachedAhkZip -Destination $ahkZip -Force
    }
    else {
        SaveOfficialDownload $ahkAsset.browser_download_url $ahkZip $headers 'AutoHotkey' $ahkMirror $expectedAhkHash
    }
    CheckOfficialZip $ahkZip 'AutoHotkey'
    if ((GetTes3npSha256 $ahkZip) -ine $expectedAhkHash) {
        throw 'AutoHotkey ZIP SHA-256 does not match GitHub release metadata.'
    }
    if (!$cachedAhkValid) {
        # A failed cache write must not invalidate a verified downloaded ZIP.
        try {
            [IO.Directory]::CreateDirectory($ahkCacheDir) | Out-Null
            Copy-Item -LiteralPath $ahkZip -Destination $cachedAhkZip -Force
        }
        catch {
            Step 'AutoHotkey cache write unavailable; build can still continue.'
        }
    }
    Step 'Downloaded and checked AutoHotkey release ZIP'

    Step 'Querying AutoHotkey/Ahk2Exe release metadata'
    $compilerRelease = GetOfficialRelease 'https://api.github.com/repos/AutoHotkey/Ahk2Exe/releases/latest' $headers 'Ahk2Exe'
    $compilerAsset = $compilerRelease.assets | Where-Object name -match '^Ahk2Exe[0-9A-Za-z.]+\.zip$' | Select-Object -First 1
    if (!$compilerAsset) { throw 'Could not find the official Ahk2Exe release ZIP.' }
    if ($compilerAsset.browser_download_url -notmatch '^https://github\.com/AutoHotkey/Ahk2Exe/releases/download/') {
        throw 'Unexpected Ahk2Exe release download source.'
    }
    if ($compilerAsset.url -notmatch '^https://api\.github\.com/repos/AutoHotkey/Ahk2Exe/releases/assets/[0-9]+$') {
        throw 'Unexpected Ahk2Exe GitHub API asset URL.'
    }
    if ($compilerAsset.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') {
        throw 'Official Ahk2Exe release SHA-256 digest is unavailable; refusing unverified archive.'
    }
    $expectedCompilerHash = $Matches[1]
    Step "Obtaining verified AutoHotkey/Ahk2Exe $($compilerRelease.tag_name): $($compilerAsset.name)"
    $compilerZip = Join-Path $tools 'compiler.zip'
    $compilerCacheDir = Join-Path $env:LOCALAPPDATA 'tes3np\build-download-cache'
    $cachedCompilerZip = Join-Path $compilerCacheDir $compilerAsset.name
    # A manually downloaded official ZIP is also accepted, but only when its
    # complete SHA-256 matches the actual latest GitHub release metadata.
    $downloadsCompilerZip = Join-Path (Join-Path $env:USERPROFILE 'Downloads') $compilerAsset.name
    $verifiedLocalCompiler = ''
    foreach ($candidate in @($cachedCompilerZip, $downloadsCompilerZip)) {
        if (![IO.File]::Exists($candidate)) { continue }
        try {
            if ((GetTes3npSha256 $candidate) -ieq $expectedCompilerHash) {
                $verifiedLocalCompiler = $candidate
                break
            }
        }
        catch {
            # An unreadable candidate cannot satisfy the verified-file rule.
        }
    }
    if ($verifiedLocalCompiler) {
        Step 'Using verified local official Ahk2Exe ZIP'
        Copy-Item -LiteralPath $verifiedLocalCompiler -Destination $compilerZip -Force
    }
    else {
        # API asset endpoint may bypass transient failures at the browser
        # release URL; GitHub's official metadata binds both to one asset.
        $apiHeaders = @{}
        foreach ($key in $headers.Keys) { $apiHeaders[$key] = $headers[$key] }
        $apiHeaders['Accept'] = 'application/octet-stream'
        SaveOfficialDownload $compilerAsset.browser_download_url $compilerZip $headers 'Ahk2Exe' $compilerAsset.url $expectedCompilerHash $apiHeaders
    }
    CheckOfficialZip $compilerZip 'Ahk2Exe'
    if ((GetTes3npSha256 $compilerZip) -ine $expectedCompilerHash) {
        throw 'Ahk2Exe ZIP SHA-256 does not match GitHub release metadata.'
    }
    if ($verifiedLocalCompiler -ne $cachedCompilerZip) {
        try {
            [IO.Directory]::CreateDirectory($compilerCacheDir) | Out-Null
            Copy-Item -LiteralPath $compilerZip -Destination $cachedCompilerZip -Force
        }
        catch {
            Step 'Ahk2Exe cache write unavailable; build can still continue.'
        }
    }
    Step 'Downloaded or found and checked Ahk2Exe release ZIP'
    try {
        $cacheFolder = Get-Item -LiteralPath $ahkCacheDir -ErrorAction Stop
        if (!($cacheFolder.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $staleBefore = [DateTime]::UtcNow.AddDays(-30)
            Get-ChildItem -LiteralPath $ahkCacheDir -File | Where-Object {
                $_.Name -match '^(AutoHotkey_2\.0\.\d+|Ahk2Exe[0-9A-Za-z.]+)\.zip$' -and
                $_.Name -notin @($ahkAsset.name, $compilerAsset.name) -and
                $_.LastWriteTimeUtc -lt $staleBefore -and
                !($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
            } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
        }
    } catch {
        # Cache maintenance must not prevent a build.
    }

    $tes3mpArchive = Join-Path $tools 'tes3mp-0.8.1.zip'
    $officialTES3MP = 'https://github.com/TES3MP/TES3MP/releases/download/tes3mp-0.8.1/tes3mp.Win64.release.0.8.1.zip'
    $officialTes3mpHash = '72d35d574689e698196855c80e27bf79a86a591c2a7d42dddd03de0c597e2bad'
    $reuseTes3mp = $false
    $archiveHash = ''
    Step 'Downloading official TES3MP 0.8.1 Win64 runtime for distribution'
    try {
        SaveOfficialDownload $officialTES3MP $tes3mpArchive $headers 'TES3MP 0.8.1' -ExpectedSha256 $officialTes3mpHash
        CheckOfficialZip $tes3mpArchive 'TES3MP 0.8.1'
    }
    catch {
        if ($consoleExe -or $consoleDlls) { throw }
        # Use an older TES3NP distribution only when the exact markerless
        # executable and original official release provenance are verified.
        # Snapshot before dist is replaced; never alter the candidate.
        $manifest = Get-Content -LiteralPath (Join-Path $projectRoot 'patches\manifest.json') -Raw | ConvertFrom-Json
        $expectedOld = ($manifest.Files | Where-Object Path -eq 'markerless/tes3mp.exe' | Select-Object -First 1).SHA256
        $candidates = @(
            (Join-Path $projectRoot 'dist\tes3np-windows'),
            (Join-Path $env:USERPROFILE 'Documents\tes3np\dist\tes3np-windows'),
            (Join-Path $env:USERPROFILE 'Documents\tes3np\dist\local-build')
        )
        $requiredClient = @('tes3mp.exe', 'tes3mp-client-default.cfg', 'defaults.bin', 'openmw.cfg')
        $requiredLicenses = @('LICENSE', 'DejaVuFontLicense.txt', 'REDISTRIBUTION-NOTICE.txt')
        $verifiedCandidate = $null
        foreach ($candidate in $candidates) {
            $candidateClient = Join-Path $candidate 'client'
            $candidateLicenses = Join-Path $candidate 'licenses\TES3MP'
            $valid = ($expectedOld -match '^[a-fA-F0-9]{64}$')
            foreach ($name in $requiredClient) {
                if (!(Test-Path -LiteralPath (Join-Path $candidateClient $name) -PathType Leaf)) { $valid = $false }
            }
            foreach ($name in $requiredLicenses) {
                if (!(Test-Path -LiteralPath (Join-Path $candidateLicenses $name) -PathType Leaf)) { $valid = $false }
            }
            if (!$valid) { continue }
            if ((GetTes3npSha256 (Join-Path $candidateClient 'tes3mp.exe')) -ine $expectedOld) { continue }
            $notice = Get-Content -LiteralPath (Join-Path $candidateLicenses 'REDISTRIBUTION-NOTICE.txt') -Raw
            if ($notice -notmatch 'TES3MP runtime 0\.8\.1' -or
                $notice -notmatch [regex]::Escape($officialTES3MP) -or
                $notice -notmatch 'Original release archive SHA256: ([a-fA-F0-9]{64})' -or
                $notice -notmatch ('Markerless executable SHA256: ' + [regex]::Escape($expectedOld))) { continue }
            $archiveHash = [regex]::Match($notice, 'Original release archive SHA256: ([a-fA-F0-9]{64})').Groups[1].Value
            if ($archiveHash -ine $officialTes3mpHash) { continue }
            $verifiedCandidate = $candidate
            break
        }
        if (!$verifiedCandidate) {
            throw 'Official TES3MP download failed and no verified prior TES3NP distribution was found. Existing dist was preserved.'
        }
        $oldClientSnapshot = Join-Path $tools 'previous-verified-client'
        $oldLicenseSnapshot = Join-Path $tools 'previous-verified-licenses'
        Copy-Item -LiteralPath (Join-Path $verifiedCandidate 'client') -Destination $oldClientSnapshot -Recurse -Force
        Copy-Item -LiteralPath (Join-Path $verifiedCandidate 'licenses\TES3MP') -Destination $oldLicenseSnapshot -Recurse -Force
        if ((GetTes3npSha256 (Join-Path $oldClientSnapshot 'tes3mp.exe')) -ine $expectedOld) {
            throw 'Verified TES3MP snapshot changed during copy.'
        }
        $reuseTes3mp = $true
        Step "Official download unavailable; using verified TES3MP runtime from $verifiedCandidate"
    }

    $upstreamLicense = 'https://raw.githubusercontent.com/TES3MP/TES3MP/tes3mp-0.8.1/LICENSE'
    $upstreamFontLicense = 'https://raw.githubusercontent.com/TES3MP/TES3MP/tes3mp-0.8.1/files/mygui/DejaVuFontLicense.txt'
    if (!$reuseTes3mp) {
        SaveOfficialDownload $upstreamLicense (Join-Path $tools 'tes3mp-license.txt') $headers 'TES3MP license'
        SaveOfficialDownload $upstreamFontLicense (Join-Path $tools 'tes3mp-font-license.txt') $headers 'TES3MP font license'
    }

    Step 'Official downloads verified; preparing new distribution'
    $null = New-Item $package -ItemType Directory

    Step 'Extracting AutoHotkey runtime'
    # The Windows PowerShell archive module can bind to an unavailable
    # overwrite overload. All build extraction targets are fresh directories.
    [IO.Compression.ZipFile]::ExtractToDirectory($ahkZip, (Join-Path $tools 'autohotkey'))
    Step 'Extracting Ahk2Exe compiler'
    [IO.Compression.ZipFile]::ExtractToDirectory($compilerZip, (Join-Path $tools 'compiler'))
    $base = Get-ChildItem (Join-Path $tools 'autohotkey') -Filter 'AutoHotkey64.exe' -Recurse | Select-Object -First 1 -ExpandProperty FullName
    $compiler = Get-ChildItem (Join-Path $tools 'compiler') -Filter 'Ahk2Exe.exe' -Recurse | Select-Object -First 1 -ExpandProperty FullName
    if (!$base -or !$compiler) { throw 'Required AutoHotkey build tools were not found.' }

    # Execute the same parser and report code as the launcher, with synthetic
    # inputs and NO game files, personal settings, network or clipboard.
    Step 'Testing plugin-mismatch diagnostics with isolated AutoHotkey fixtures'
    $mismatchFixture = Join-Path $projectRoot 'scripts\test-expansion-diagnostics.ahk'
    # AHK can emit #Warn diagnostics while exiting successfully. Keep their
    # output visible and fail the package rather than shipping a truncated
    # diagnostic report or an unresolved fixture-only dependency.
    $fixtureOutput = @(& $base /ErrorStdOut $mismatchFixture 2>&1)
    $fixtureExit = $LASTEXITCODE
    $fixtureOutput | ForEach-Object { Write-Host $_ }
    if ($null -eq $fixtureExit -or $fixtureExit -ne 0) {
        throw 'Plugin-mismatch diagnostic fixture tests failed; packaging stopped.'
    }
    if ($fixtureOutput -match '(?i)Warning:|This line will never execute|appears to never be assigned') {
        throw 'AutoHotkey fixture warnings detected; packaging stopped.'
    }
    Step 'Testing diagnostic privacy with disposable AutoHotkey fixtures'
    $privacyFixture = Join-Path $projectRoot 'scripts\test-diagnostic-privacy.ahk'
    $privacyOutput = @(& $base /ErrorStdOut $privacyFixture 2>&1)
    $privacyExit = $LASTEXITCODE
    $privacyOutput | ForEach-Object { Write-Host $_ }
    if ($null -eq $privacyExit -or $privacyExit -ne 0 -or
        $privacyOutput -match '(?i)Warning:|This line will never execute|appears to never be assigned') {
        throw 'Diagnostic privacy runtime fixture failed; packaging stopped.'
    }


    Step 'Testing custom client cache with disposable AutoHotkey fixtures'
    $clientCacheFixture = Join-Path $projectRoot 'scripts\test-custom-client-cache.ahk'
    $clientCacheExit = Invoke-BuildProcess $base ('/ErrorStdOut "' + $clientCacheFixture + '"') 'Custom client cache fixtures' 60000 -ShowOutput -RequiredReceipt '(?m)^COMPLETE \| Custom client cache fixtures \| 32\r?$'
    if ($clientCacheExit -ne 0) {
        throw 'Custom client cache runtime fixture failed; packaging stopped.'
    }

    # Check the COMPLETE launcher source before staging/embed compilation.
    # #Warn issues such as an undeclared AHK built-in can fail Ahk2Exe
    # without a useful error line in its compiler transcript.
    $launcherCheckNames = @{
        226 = 'Expansion recovery and session lease reset gate'
        236 = 'Tracked game process dispatch and client capacity'
        239 = 'Full-page event date and fade state'
        240 = 'Official extension catalog and transaction'
        241 = 'Macro panel text validation'
        242 = 'Native macro panel protocol'
        243 = 'Native macro status and feedback spacing'
        244 = 'Native macro event grid'
        245 = 'Native macro custom actions'
        246 = 'Installed macro source refresh'
        247 = 'Native macro body composition'
        248 = 'Crash exit classification'
        249 = 'Game recovery status and backoff'
        250 = 'Macro session command protocol'
        251 = 'Launch approval, session journal or disabled recovery session (see fixture output)'
        252 = 'Native macro copy alignment'
        256 = 'Portable launcher snapshot and restore normalization'
        257 = 'Disposable launcher check profile initialization'
    }
    Step 'Preflighting full AutoHotkey launcher source and warning diagnostics'
    $launcherSource = Join-Path $projectRoot 'tes3np.ahk'
    $launcherExit = Invoke-BuildProcess $base ('/ErrorStdOut "' + $launcherSource + '" --check') 'Launcher source preflight' 45000 -ShowOutput -RejectWarnings
    if ($launcherExit -ne 0) {
        $detail = $launcherCheckNames[[int]$launcherExit]
        if (!$detail) { $detail = 'Unknown check' }
        throw "Launcher source preflight failed: $detail (exit $launcherExit)."
    }

    # Full --check retains historical and shared recovery/UI coverage.
    # The additional no-theme source preflight now targets native Trainer
    # plus shared list and accessible-control regression fixtures.
    Step 'Checking resource-free native Trainer fixtures before compilation'
    $trainerCheckExit = Invoke-BuildProcess $base ('/ErrorStdOut "' + $launcherSource + '" --check-trainer-regressions') 'Resource-free Trainer validation' 45000 -ShowOutput -RejectWarnings `
        -RequiredReceipt '(?m)^COMPLETE \| Native Trainer regressions \| 10\r?$'
    if ($trainerCheckExit -ne 0) {
        $detail = $launcherCheckNames[[int]$trainerCheckExit]
        if (!$detail) { $detail = 'Native Trainer fixture' }
        throw "Resource-free Trainer validation failed: $detail (exit $trainerCheckExit)."
    }

    $smokeSource = Join-Path $buildRoot 'compiler-smoke.ahk'; $smokeExe = Join-Path $buildRoot 'compiler-smoke.exe'
    Set-Content $smokeSource "#Requires AutoHotkey v2.0`nExitApp(0)`n" -Encoding UTF8
    $smokeArgs = '/in "' + $smokeSource + '" /out "' + $smokeExe + '" /base "' + $base + '" /compress 0 /silent verbose'
    $smokeCode = Invoke-BuildProcess $compiler $smokeArgs 'Ahk2Exe smoke compilation' 45000
    if ($smokeCode -ne 0 -or !(Test-Path $smokeExe)) { throw 'Ahk2Exe smoke compilation failed.' }

    if ($LegacyUpdateCompatibility) {
        Step 'Packaging inert interpreter for legacy updater compatibility only'
        $compatRuntimeFolder = Join-Path $package 'runtime'
        $null = New-Item -ItemType Directory -Path $compatRuntimeFolder -Force
        $compatRuntime = Join-Path $compatRuntimeFolder 'AutoHotkey64.exe'
        Copy-Item -LiteralPath $base -Destination $compatRuntime -Force
        if (!(Test-Path -LiteralPath $compatRuntime -PathType Leaf) -or
            (GetTes3npSha256 $compatRuntime) -ine (GetTes3npSha256 $base)) {
            throw 'Legacy update compatibility file differs from the verified build interpreter.'
        }
    }
    # Compiled launcher and Trainer still embed AutoHotkey. Preserve licenses
    # in both package profiles, regardless of the standalone interpreter.
    $ahkLicenseFolder = Join-Path $package 'licenses\AutoHotkey'
    $null = New-Item -ItemType Directory -Path $ahkLicenseFolder -Force
    $ahkLicense = Get-ChildItem -LiteralPath (Join-Path $tools 'autohotkey') -Recurse -File -Filter 'license.txt' |
        Select-Object -First 1
    if ($ahkLicense) {
        Copy-Item -LiteralPath $ahkLicense.FullName -Destination (Join-Path $ahkLicenseFolder 'license.txt') -Force
    }
    @"
AutoHotkey v2 is used to compile the TES3NP launcher and fixed Character Trainer worker.
The optional standalone interpreter is solely a legacy updater compatibility file; TES3NP does not execute user-provided extensions.
Official upstream: https://github.com/AutoHotkey/AutoHotkey
Release: $($ahkRelease.tag_name)
Original archive: $($ahkAsset.name)
Original archive URL: $($ahkAsset.browser_download_url)
The official AutoHotkey repository publishes its license and corresponding source.
Public redistribution/licensing review remains a separate release gate.
"@ | Set-Content -LiteralPath (Join-Path $ahkLicenseFolder 'REDISTRIBUTION-NOTICE.txt') -Encoding UTF8
    Step 'Prepared AutoHotkey compiled-runtime license and redistribution notice'

    # Build an isolated standalone source tree; leave developer source paths untouched.
    $stageRoot = Join-Path $buildRoot 'standalone-source'
    $null = New-Item $stageRoot -ItemType Directory
    foreach ($item in @('tes3np.ahk','src','assets','scripts')) {
        Copy-Item (Join-Path $projectRoot $item) $stageRoot -Recurse
    }
    Copy-Item (Join-Path $projectRoot 'tes3np-trainer-worker.ahk') $stageRoot
    & python (Join-Path $projectRoot 'scripts/generate-bundled-resources.py') $stageRoot
    if ($LASTEXITCODE -ne 0) { throw 'Resource embedding generation failed.' }
    $resourceIdentityPath = Join-Path $stageRoot 'bundled-resource-id.txt'
    if (!(Test-Path -LiteralPath $resourceIdentityPath -PathType Leaf)) { throw 'Missing bundled resource identity.' }
    $resourceIdentity = (Get-Content -LiteralPath $resourceIdentityPath -Raw -Encoding ASCII).Trim()
    if ($resourceIdentity -notmatch '^v-[a-f0-9]{64}$') { throw 'Invalid bundled resource identity.' }
    $stageEntry = Join-Path $stageRoot 'tes3np.ahk'
    $entryText = [IO.File]::ReadAllText($stageEntry)
    $resourceSetupMarker = '; @bundled-resource-setup@'
    $markerLine = '(?m)^' + [regex]::Escape($resourceSetupMarker) + '(?=\r?$)'
    if ([regex]::Matches($entryText, $markerLine).Count -ne 1) {
        throw "Expected exactly one bundled resource setup marker in tes3np.ahk: $resourceSetupMarker"
    }
    $resourceSetup = @'
#Include src\app\bundled-resources.generated.ahk
PrepareBundledResources()
'@
    $entryText = [regex]::Replace($entryText, $markerLine, $resourceSetup)
    # The staged source and compiled UI probes need assets before font/painter initialization.
    $launcherChecksLine = '(?m)^RunLauncherChecks\(A_Args\)(?=\r?$)'
    if ([regex]::Matches($entryText, $launcherChecksLine).Count -ne 1) {
        throw 'Expected exactly one launcher check dispatch in tes3np.ahk.'
    }
    $resourceProbeSetup = @'
if A_Args.Length && A_Args[1] = "--check-resources"
{
    PrepareBundledResources(true)
    ReportBundledResourceProbe(A_Args)
}
if LauncherCheckUsesThemeFont(A_Args)
    PrepareBundledResources(true)
RunLauncherChecks(A_Args)
'@
    $entryText = [regex]::Replace($entryText, $launcherChecksLine, $resourceProbeSetup)
    [IO.File]::WriteAllText($stageEntry, $entryText)
    Get-ChildItem (Join-Path $stageRoot 'src') -Filter '*.ahk' -Recurse | Where-Object { $_.Name -ne 'bundled-resources.generated.ahk' } | ForEach-Object {
        $text = [IO.File]::ReadAllText($_.FullName)
        foreach ($folder in @('assets','patches','scripts')) {
            $text = $text.Replace(('A_ScriptDir "\' + $folder + '\'), ('BundledResourceRoot "\' + $folder + '\'))
            $text = $text.Replace(('A_ScriptDir "\' + $folder + '"'), ('BundledResourceRoot "\' + $folder + '"'))
            # Some AHK sources use doubled backslashes inside quoted paths.
            # Rewrite those too: otherwise the compiled EXE looks for assets beside itself.
            $text = $text.Replace(('A_ScriptDir "\\' + $folder + '\\'), ('BundledResourceRoot "\\' + $folder + '\\'))
            $text = $text.Replace(('A_ScriptDir "\\' + $folder + '"'), ('BundledResourceRoot "\\' + $folder + '"'))
        }
        [IO.File]::WriteAllText($_.FullName, $text)
    }
    # Verify all staged references after conversion, not before it.
    $stagedSources = Get-ChildItem (Join-Path $stageRoot 'src') -Filter '*.ahk' -Recurse | Where-Object { $_.Name -ne 'bundled-resources.generated.ahk' }
    foreach ($stagedFile in $stagedSources) {
        if ([IO.File]::ReadAllText($stagedFile.FullName) -match 'A_ScriptDir\s+"\\+(assets|patches|scripts)(\\|")') { throw "Unconverted resource path in $($stagedFile.FullName)" }
    }
    # Check the exact rewritten entry and includes which Ahk2Exe is about to
    # compile, not only the original source. A warning from an otherwise valid
    # compiled startup must fail preflight instead of surprising the user.
    Step 'Preflighting generated standalone AutoHotkey source and warning diagnostics'
    $stageExit = Invoke-BuildProcess $base ('/ErrorStdOut "' + $stageEntry + '" --check') 'Staged launcher source preflight' 45000 -ShowOutput -RejectWarnings
    if ($stageExit -ne 0) {
        $detail = $launcherCheckNames[[int]$stageExit]
        if (!$detail) { $detail = 'Unknown check' }
        throw "Staged launcher source preflight failed: $detail (exit $stageExit)."
    }
    # Fixed worker compiled from the exact staged source; pin its bytes in
    # the launcher before compilation. No worker session or input is started.
    $trainerSource = Join-Path $stageRoot 'tes3np-trainer-worker.ahk'
    $trainerExe = Join-Path $package 'tes3np-trainer-worker.exe'
    Step 'Compiling fixed native Trainer worker'
    $trainerArguments = '/in "' + $trainerSource + '" /out "' + $trainerExe + '" /base "' + $base + '" /compress 0 /silent verbose'
    $trainerCode = Invoke-BuildProcess $compiler $trainerArguments 'Native Trainer worker compilation' 120000 -RejectWarnings
    if ($trainerCode -ne 0 -or !(Test-Path -LiteralPath $trainerExe -PathType Leaf)) {
        throw 'Native Trainer worker compilation failed.'
    }
    $trainerHash = (Get-FileHash -LiteralPath $trainerExe -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($trainerHash -notmatch '^[0-9a-f]{64}$') { throw 'Invalid native Trainer worker identity.' }
    $trainerHostSource = Join-Path $stageRoot 'src\trainer\worker-host.ahk'
    $trainerHostText = [IO.File]::ReadAllText($trainerHostSource)
    $trainerHashMarker = '(?m)^    ; @trainer-worker-sha256@\r?\n    return ""(?=\r?$)'
    if ([regex]::Matches($trainerHostText, $trainerHashMarker).Count -ne 1) {
        throw 'Missing or duplicated native Trainer identity marker.'
    }
    $trainerHostText = [regex]::Replace($trainerHostText, $trainerHashMarker, ('    return "' + $trainerHash + '"'))
    [IO.File]::WriteAllText($trainerHostSource, $trainerHostText)
    $source = $stageEntry; $executable = Join-Path $package 'tes3np.exe'
    $arguments = '/in "' + $source + '" /out "' + $executable + '" /icon "' + (Join-Path $projectRoot 'assets\icons\tes3np.ico') + '" /base "' + $base + '" /compress 0 /silent verbose'
    $compileCode = Invoke-BuildProcess $compiler $arguments 'Current branch tes3np compilation' 120000
    if ($compileCode -ne 0 -or !(Test-Path $executable)) { throw 'Launcher compilation failed.' }
    $trainerProbeCode = Invoke-BuildProcess $executable '--check-trainer-worker' 'Compiled launcher worker identity probe' 15000
    if ($trainerProbeCode -ne 0) { throw 'Compiled launcher could not authenticate the packaged Trainer worker.' }
    $trainerDirectCode = Invoke-BuildProcess $trainerExe '' 'Unauthenticated Trainer worker rejection probe' 15000 -ExpectedExitCode 1 -RejectWarnings
    if ($trainerDirectCode -ne 1) { throw 'Native Trainer worker did not reject unauthenticated startup.' }
    $macroCheckReceipt = Join-Path $buildRoot 'compiled-macro-check.txt'
    $checkArguments = '--check "' + $macroCheckReceipt + '"'
    $checkCode = Invoke-BuildProcess $executable $checkArguments 'Compiled launcher --check' 30000
    if ($checkCode -ne 0) {
        if (Test-Path -LiteralPath $macroCheckReceipt -PathType Leaf) {
            Write-Host (Get-Content -LiteralPath $macroCheckReceipt -Raw -Encoding UTF8)
        }
        $detail = $launcherCheckNames[[int]$checkCode]
        if (!$detail) { $detail = 'Unknown check' }
        throw "Compiled launcher validation failed: $detail (exit $checkCode)."
    }
    # Exercise the exact compiled EXE in an isolated, GUID-named build cache.
    # Native UI probes below share the verified fixture, never the normal cache.
    Step 'Validating standalone runtime resource extraction and repair'
    $resourceFixture = Join-Path $buildRoot 'resource-fixture'
    $null = New-Item -Path $resourceFixture -ItemType Directory
    $oldResourceFixture = $env:TES3NP_RESOURCE_FIXTURE
    $env:TES3NP_RESOURCE_FIXTURE = (Split-Path $buildRoot -Leaf).Substring(13)
    $resourceFixtureSet = $true
    [IO.File]::WriteAllText((Join-Path $resourceFixture 'fixture-owner.txt'), $env:TES3NP_RESOURCE_FIXTURE)
    $resourceRoot = & (Join-Path $PSScriptRoot 'test-bundled-resource-cache.ps1') -Executable $executable -StageRoot $stageRoot -FixtureRoot $resourceFixture
    if (!$resourceRoot -or !(Test-Path -LiteralPath $resourceRoot -PathType Container)) {
        throw 'Compiled resource fixture did not return a verified generation.'
    }
    $marker = Join-Path $resourceRoot 'resource-version.txt'
    if (!(Test-Path -LiteralPath $marker -PathType Leaf)) { throw "Compiled launcher did not complete resource extraction." }
    $markerText = (Get-Content -LiteralPath $marker -Raw -Encoding UTF8).Trim()
    if ($markerText -cne $resourceIdentity.Substring(2)) {
        throw 'Compiled resource version marker mismatch.'
    }
    foreach ($asset in @('assets\backgrounds\character-book.png', 'assets\backgrounds\character-book-editor.png', 'assets\icons\tes3np.ico')) {
        if (!(Test-Path -LiteralPath (Join-Path $resourceRoot $asset) -PathType Leaf)) {
            throw "Missing extracted UI asset: $asset"
        }
    }
    # Verify the clean carousel backdrop separately from the assigned slides.
    $cleanBackdrop = 'assets\carousel\clean.png'
    $sourceBackdrop = Join-Path $projectRoot $cleanBackdrop
    $extractedBackdrop = Join-Path $resourceRoot $cleanBackdrop
    if (!(Test-Path -LiteralPath $extractedBackdrop -PathType Leaf) -or
        (GetTes3npSha256 $extractedBackdrop) -ine (GetTes3npSha256 $sourceBackdrop)) {
        throw "Bundled carousel backdrop differs from source."
    }
    # Verify the active default artwork and shared Book against source bytes.
    foreach ($relative in @('assets\backgrounds\launcher.png', 'assets\backgrounds\character-book.png', 'assets\backgrounds\character-book-editor.png', 'assets\controls\map-frame.png', 'assets\christmas\background.png', 'assets\christmas\jiub.png', 'assets\christmas\jiub-happy-hour.png')) {
        $sourceArtwork = Join-Path $projectRoot $relative
        $extractedArtwork = Join-Path $resourceRoot $relative
        if (!(Test-Path -LiteralPath $extractedArtwork -PathType Leaf) -or
            (GetTes3npSha256 $extractedArtwork) -ine (GetTes3npSha256 $sourceArtwork)) {
            throw "Bundled UI artwork differs from source: $relative"
        }
    }
    foreach ($retiredSlide in @('assets\carousel\default\07.png', 'assets\carousel\default\17.png')) {
        if (Test-Path -LiteralPath (Join-Path $resourceRoot $retiredSlide)) {
            throw "Retired carousel artwork was extracted: $retiredSlide"
        }
    }
    # Verify that all import helpers are truly available in the compiled
    # launcher's extracted resource directory, not only in the source checkout.
    # An omitted worker can pass COM/source checks yet fail on a real click.
    foreach ($helperName in @('select-expansion-package.ps1', 'import-expansion-pack.ps1')) {
        $sourceHelper = Join-Path $projectRoot ('scripts\' + $helperName)
        $extractedHelper = Join-Path $resourceRoot ('scripts\' + $helperName)
        if (!(Test-Path -LiteralPath $extractedHelper -PathType Leaf)) {
            throw "Missing extracted Expansion Pack helper: $helperName"
        }
        if ((GetTes3npSha256 $extractedHelper) -ine (GetTes3npSha256 $sourceHelper)) {
            throw "Bundled Expansion Pack helper differs from source: $helperName"
        }
    }
    Step 'Verified both extracted Expansion Pack helpers and source SHA-256 hashes'
    foreach ($helperName in @('import-macro.ps1', 'extension-catalog.ps1')) {
        if (Test-Path -LiteralPath (Join-Path $resourceRoot ('scripts\' + $helperName))) {
            throw "Retired extension helper was bundled: $helperName"
        }
    }
    Step 'Verified retired extension helpers are absent'
    # Check the optional race icons that the launcher actually uses.
    $speciesFolder = Join-Path $projectRoot 'assets\icons\species'
    if (Test-Path -LiteralPath $speciesFolder -PathType Container) {
        foreach ($icon in (Get-ChildItem -LiteralPath $speciesFolder -File -Filter '*.ico')) {
            if ($icon.BaseName -notin @('argonian','breton','dark-elf','high-elf','imperial',
                    'khajiit','nord','orc','redguard','wood-elf')) { continue }
            $path = Join-Path $resourceRoot ('assets\icons\species\' + $icon.Name)
            if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
                throw "Missing extracted race portrait: $($icon.Name)"
            }
        }
    }
    # Editable icon PNGs are source-only art masters; the compiled runtime
    # uses the matching ICOs. Verify they were not needlessly FileInstalled.
    if (Test-Path -LiteralPath (Join-Path $resourceRoot 'assets\icons\tes3np.png')) {
        throw 'Unused branding PNG was embedded in the runtime.'
    }
    $runtimeSpecies = Join-Path $resourceRoot 'assets\icons\species'
    if (Test-Path -LiteralPath $runtimeSpecies) {
        if (@(Get-ChildItem -LiteralPath $runtimeSpecies -File -Filter '*.png').Count -gt 0) {
            throw 'Unused race portrait PNG masters were embedded in the runtime.'
        }
    }
    Step 'Verified editable PNG icon masters are excluded from standalone resources'
    # Legacy Expansion Pack contents and the build-only markerless client must
    # not be FileInstalled into tes3np.exe. The verified client ships in client/.
    if (Test-Path -LiteralPath (Join-Path $resourceRoot 'patches')) {
        throw 'Patch payload was embedded into the launcher instead of kept separate.'
    }
    Step 'Verified no Expansion Pack or markerless client was embedded in launcher resources'
    # Package the pinned official non-VR runtime so startup can run offline.
    Step 'Using prechecked official TES3MP 0.8.1 Win64 release archive'
    if (!$reuseTes3mp) {
        $archiveHash = GetTes3npSha256 $tes3mpArchive
        $runtimeExtract = Join-Path $tools 'tes3mp-extracted'
        [IO.Compression.ZipFile]::ExtractToDirectory($tes3mpArchive, $runtimeExtract)
        $runtimeExecutable = Get-ChildItem -LiteralPath $runtimeExtract -Recurse -File -Filter 'tes3mp.exe' | Select-Object -First 1
        if (!$runtimeExecutable) { throw 'Official TES3MP archive has no tes3mp.exe.' }
        $runtimeRoot = $runtimeExecutable.Directory.FullName
    }
    else {
        $runtimeRoot = $oldClientSnapshot
    }
    Step "TES3MP 0.8.1 archive SHA256 (recorded): $archiveHash"
    foreach ($name in @('tes3mp-client-default.cfg','defaults.bin','openmw.cfg')) {
        if (!(Test-Path -LiteralPath (Join-Path $runtimeRoot $name) -PathType Leaf)) {
            throw "Official TES3MP archive is missing $name beside its client."
        }
    }
    $clientFolder = Join-Path $package 'client'
    $null = New-Item -ItemType Directory -Path $clientFolder -Force
    $nonClientEntries = @('tes3mp.exe', 'tes3mp-server.exe', 'tes3mp-server-autorestart.bat',
        'tes3mp-server-default.cfg', 'server', 'bsatool.exe', 'esmtool.exe',
        'openmw-cs.exe', 'openmw-cs.cfg', 'defaults-cs.bin', 'openmw-essimporter.exe',
        'openmw-iniimporter.exe', 'openmw-launcher.exe', 'openmw-wizard.exe', 'tes3mp-browser.exe')
    foreach ($entry in (Get-ChildItem -LiteralPath $runtimeRoot -Force)) {
        if ($entry.Name -in $nonClientEntries -or $entry.Extension -ieq '.pdb') { continue }
        Copy-Item -LiteralPath $entry.FullName -Destination (Join-Path $clientFolder $entry.Name) -Recurse -Force
    }

    $clientExe = Join-Path $clientFolder 'tes3mp.exe'
    if ($consolePayload) {
        foreach ($file in $consolePayload.files) {
            $destination = Join-Path $clientFolder $file.path
            New-ConsoleFileParent $clientFolder $file.path
            if (Test-Path -LiteralPath $destination) { Assert-ConsolePath $destination $false }
            Copy-Item -LiteralPath (Join-Path $consoleStage $file.path) -Destination $destination -Force
        }
        $expectedMarkerless = ($consolePayload.files | Where-Object Path -eq 'tes3mp.exe').SHA256
        Assert-ApprovedConsoleFiles $clientFolder $consoleCandidate
        Test-PackagedMarkerlessConsole $clientExe
        Step 'Packaged source-built console client printed --help with the bundled DLLs'
    }
    else {
        $markerlessSource = Join-Path $projectRoot 'patches\markerless\tes3mp.exe'
        if (!(Test-Path -LiteralPath $markerlessSource)) { throw 'Bundled markerless client missing.' }
        Copy-Item -LiteralPath $markerlessSource -Destination $clientExe -Force
        $markerlessManifest = Get-Content -LiteralPath (Join-Path $projectRoot 'patches\\manifest.json') -Raw | ConvertFrom-Json
        $expectedMarkerless = ($markerlessManifest.Files | Where-Object Path -eq 'markerless/tes3mp.exe' | Select-Object -First 1).SHA256
    }
    if ($expectedMarkerless -notmatch '^[0-9a-fA-F]{64}$') {
        throw 'Expected SHA256 is missing or invalid for the packaged markerless client.'
    }
    $actualMarkerless = GetTes3npSha256 $clientExe
    if ($actualMarkerless -ine $expectedMarkerless) {
        throw "Packaged markerless client SHA256 mismatch. Expected $expectedMarkerless, found $actualMarkerless."
    }
    foreach ($name in @('tes3mp.exe','tes3mp-client-default.cfg','defaults.bin','openmw.cfg')) {
        if (!(Test-Path -LiteralPath (Join-Path $clientFolder $name) -PathType Leaf)) {
            throw "Incomplete packaged TES3MP runtime: $name"
        }
    }

    # Include upstream GPLv3 and bundled font notices for redistribution.
    $licenseFolder = Join-Path $package 'licenses\TES3MP'
    $null = New-Item -ItemType Directory -Path $licenseFolder -Force
    if ($reuseTes3mp) {
        Copy-Item -LiteralPath (Join-Path $oldLicenseSnapshot 'LICENSE') -Destination (Join-Path $licenseFolder 'LICENSE') -Force
        Copy-Item -LiteralPath (Join-Path $oldLicenseSnapshot 'DejaVuFontLicense.txt') -Destination (Join-Path $licenseFolder 'DejaVuFontLicense.txt') -Force
    }
    else {
        Copy-Item -LiteralPath (Join-Path $tools 'tes3mp-license.txt') -Destination (Join-Path $licenseFolder 'LICENSE') -Force
        Copy-Item -LiteralPath (Join-Path $tools 'tes3mp-font-license.txt') -Destination (Join-Path $licenseFolder 'DejaVuFontLicense.txt') -Force
    }
    if ($consolePayload) {
        $sourceFolder = Join-Path $licenseFolder 'markerless-source'
        $null = New-Item -ItemType Directory -Path $sourceFolder -Force
        foreach ($name in @('README.md', 'build-markerless.ps1', 'Restore-Markerless-Console.ps1',
            'tes3mp-0.8.1-markerless-experimental.patch', 'tes3mp-release-console.patch', 'CrabNet-LICENSE.txt')) {
            Copy-Item -LiteralPath (Join-Path $markerlessResearch $name) -Destination $sourceFolder
        }
        $consolePayload | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $sourceFolder 'client-files.json') -Encoding UTF8
        $sourceNotice = 'See markerless-source/README.md for source revisions, patches, and Windows build instructions.'
    }
    else {
        $sourceNotice = 'Corresponding source and build instructions for the legacy executable are still required before redistribution.'
    }
    @"
TES3MP runtime 0.8.1 (GPLv3 with additional permitted terms)
Upstream project and source: https://github.com/TES3MP/TES3MP/tree/tes3mp-0.8.1
Release runtime: $officialTES3MP
Original release archive SHA256: $archiveHash
TES3NP ships a separately modified markerless tes3mp.exe rather than the upstream binary.
Markerless executable SHA256: $expectedMarkerless
$sourceNotice
Bethesda Morrowind game data is not bundled and must be supplied by users.
"@ | Set-Content -LiteralPath (Join-Path $licenseFolder 'REDISTRIBUTION-NOTICE.txt') -Encoding UTF8
    Step 'Verified complete bundled TES3MP runtime and included license notices'
    Step 'Publishing Game Chat'
    # Older packaged updaters validate this installed path before copying files.
    $hostOutput = Join-Path $package 'chat-host'
    & dotnet publish $hostProject -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:DebugType=None -o $hostOutput
    if ($LASTEXITCODE -ne 0 -or !(Test-Path (Join-Path $hostOutput 'tes3np.ChatHost.exe'))) {
        throw 'WebView2 chat host publishing failed.'
    }
    if (!(Test-Path -LiteralPath (Join-Path $hostOutput 'assets\DiscordInt.png') -PathType Leaf)) {
        throw 'Published Discord sign-in emblem is missing.'
    }
    if ((Invoke-BuildProcess (Join-Path $hostOutput 'tes3np.ChatHost.exe') '--check-launcher-backup' 'Portable launcher backup archive smoke test' 30000) -ne 0) {
        throw 'Portable launcher backup archive smoke test failed.'
    }
    if ((Invoke-BuildProcess (Join-Path $hostOutput 'tes3np.ChatHost.exe') '--check-expansion-transfer' 'Expansion transfer protocol smoke test' 30000) -ne 0) {
        throw 'Expansion transfer protocol smoke test failed.'
    }
    if ((Invoke-BuildProcess (Join-Path $hostOutput 'tes3np.ChatHost.exe') '--check-restart-notices' 'Scheduled restart countdown and precedence smoke test' 30000) -ne 0) {
        throw 'Scheduled restart countdown or precedence smoke test failed.'
    }
    if ((Invoke-BuildProcess (Join-Path $hostOutput 'tes3np.ChatHost.exe') '--check-server-status' 'Server status classification and fallback smoke test' 30000) -ne 0) {
        throw 'Server status classification or fallback smoke test failed.'
    }
    if ((Invoke-BuildProcess (Join-Path $hostOutput 'tes3np.ChatHost.exe') '--check-map-policy' 'Public map navigation policy smoke test' 30000) -ne 0) {
        throw 'Public map navigation policy smoke test failed.'
    }
    # Run the desktop-dependent launcher and Chat Host checks together after
    # compilation and logic validation. Preserve their actual visible windows,
    # z-order, foreground and pixel assertions rather than hiding the desktop.
    Step 'Desktop regression phase: temporary test windows may appear; avoid interacting with them.'
    # Keep both suites mandatory and independently bounded. The native Trainer
    # replaces the obsolete extension-upload review; the shared menu, modal
    # and recovery probes remain separate and mandatory.
    $trainerGuiReceipt = Join-Path $buildRoot 'trainer-gui-smoke-failure.txt'
    if (Test-Path -LiteralPath $trainerGuiReceipt) {
        throw 'Compiled Trainer GUI smoke receipt must start absent.'
    }
    $trainerGuiArguments = '--check-trainer-gui "' + $trainerGuiReceipt + '"'
    $trainerGuiCode = Invoke-BuildProcess $executable $trainerGuiArguments 'Compiled Trainer GUI smoke test' 45000 `
        -WorkingDirectory $package -ShowOutput -RejectWarnings
    if ($trainerGuiCode -ne 0) {
        if (Test-Path -LiteralPath $trainerGuiReceipt -PathType Leaf) {
            Write-Host (Get-Content -LiteralPath $trainerGuiReceipt -Raw -Encoding UTF8)
        }
        throw "Compiled Trainer GUI smoke test failed with code $trainerGuiCode."
    }
    if (!(Test-Path -LiteralPath $trainerGuiReceipt -PathType Leaf)) {
        throw 'Compiled Trainer GUI smoke test did not produce a completion receipt.'
    }
    $trainerGuiLines = @(Get-Content -LiteralPath $trainerGuiReceipt -Encoding UTF8)
    $trainerGuiCases = @('Themed input isolation', 'Trainer native book navigation', 'Trainer book inline controls', 'Trainer editor and nested dialogs',
        'Trainer settings and logs', 'Trainer overlay presentation')
    if ($trainerGuiLines.Count -eq 0 -or $trainerGuiLines[-1] -cne 'COMPLETE | Native Trainer GUI smoke test | 6' -or
        @($trainerGuiLines | Where-Object { $_ -match '^(FAIL:|TEST \| .+ \| FAIL \|)' }).Count -ne 0) {
        throw 'Compiled Trainer GUI smoke test exited without successful completion of all checks.'
    }
    foreach ($case in $trainerGuiCases) {
        if (@($trainerGuiLines | Where-Object { $_ -ceq "TEST | $case | START" }).Count -ne 1 -or
            @($trainerGuiLines | Where-Object { $_ -cmatch ('^TEST \| ' + [regex]::Escape($case) + ' \| PASS \| [0-9]+ ms$') }).Count -ne 1) {
            throw "Compiled Trainer GUI smoke test missing a complete case: $case"
        }
    }
    Step 'Compiled Trainer GUI smoke completion receipt verified.'
    $menuReceipt = Join-Path $buildRoot 'menu-smoke-failure.txt'
    if (Test-Path -LiteralPath $menuReceipt) {
        throw 'Compiled menu smoke receipt must start absent.'
    }
    $menuArguments = '--check-owned-menu-scaling "' + $menuReceipt + '"'
    $menuCode = Invoke-BuildProcess $executable $menuArguments 'Compiled menu smoke test' 30000 `
        -WorkingDirectory $package -ShowOutput
    if ($menuCode -ne 0) {
        if (Test-Path -LiteralPath $menuReceipt -PathType Leaf) {
            Write-Host (Get-Content -LiteralPath $menuReceipt -Raw -Encoding UTF8)
        }
        throw "Compiled menu smoke test failed with code $menuCode."
    }
    # A native GUI can exit with code zero after an unhandled callback error.
    # Require a fresh positive completion receipt, not just a process exit.
    if (!(Test-Path -LiteralPath $menuReceipt -PathType Leaf)) {
        throw 'Compiled menu smoke test did not produce a completion receipt.'
    }
    $menuLines = @(Get-Content -LiteralPath $menuReceipt -Encoding UTF8)
    if ($menuLines.Count -eq 0 -or $menuLines[-1] -cne 'COMPLETE | Compiled menu smoke test' -or
        @($menuLines | Where-Object { $_ -match '^(FAIL:|TEST \| .+ \| FAIL \|)' }).Count -ne 0) {
        throw 'Compiled menu smoke test exited without successful completion of all checks.'
    }
    Step 'Compiled menu smoke completion receipt verified.'
    if ((Invoke-BuildProcess (Join-Path $hostOutput 'tes3np.ChatHost.exe') '--check-chat-owner-visibility' 'Game Chat native owner visibility smoke test' 30000) -ne 0) {
        throw 'Game Chat native owner visibility smoke test failed.'
    }
    if ((Invoke-BuildProcess (Join-Path $hostOutput 'tes3np.ChatHost.exe') '--check-chat-placement' 'Chat placement smoke test' 30000) -ne 0) {
        throw 'Chat placement smoke test failed.'
    }
    Step 'Desktop regression phase completed.'
    # Keep editable CSS and layout files beside the published chat host.
    Copy-Item (Join-Path $projectRoot 'game-chat\chat.css') (Join-Path $hostOutput 'chat.css') -Force
    Copy-Item (Join-Path $projectRoot 'game-chat\chat.ini') (Join-Path $hostOutput 'chat.ini') -Force
    # Keep the installed version's release notes available offline.
    Copy-Item (Join-Path $projectRoot 'RELEASE_NOTES.md') (Join-Path $package 'RELEASE_NOTES.md') -Force
    Step 'Generating the offline player guide'
    & python (Join-Path $PSScriptRoot 'render_user_guide.py') (Join-Path $projectRoot 'docs\USER-GUIDE.md') (Join-Path $package 'User Guide.html')
    if ($LASTEXITCODE -ne 0) { throw 'Offline player guide generation failed.' }
    Step 'Packaging standalone executable'
    [IO.Compression.ZipFile]::CreateFromDirectory($package, $zip, [IO.Compression.CompressionLevel]::Optimal, $false)
    Step 'Validating final downloadable Windows ZIP'
    $packageCheck = @($zip, '--trainer-worker-sha256', $trainerHash)
    if ($consolePayload) { $packageCheck += '--require-console-client' }
    if ($LegacyUpdateCompatibility) { $packageCheck += '--legacy-update-compatibility' }
    & python (Join-Path $PSScriptRoot 'check-windows-package.py') @packageCheck
    if ($LASTEXITCODE -ne 0) { throw 'Final Windows ZIP integrity validation failed.' }
    Step 'Installing the verified distribution into dist'
    Publish-VerifiedDistribution $dist $zip
    Step 'Windows launcher build completed successfully'
    $buildCompleted = $true
}
finally {
    if ($resourceFixtureSet) { $env:TES3NP_RESOURCE_FIXTURE = $oldResourceFixture }
    Save-RegressionReport
    Step 'Cleaning temporary build directory (best effort)'
    # Windows may temporarily lock the downloaded compiler or build interpreter.
    # Use managed filesystem cleanup: unlike native cmd/rmdir, its failures
    # cannot leak a nonzero process status to Build tes3np.bat after a
    # successfully checked ZIP. Never touch dist or an installed launcher.
    $cleaned = $false
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            if (-not [IO.Directory]::Exists($buildRoot)) {
                $cleaned = $true
                break
            }
            [IO.Directory]::Delete($buildRoot, $true)
            $cleaned = $true
            break
        }
        catch {
            # Retry only this build's GUID-named scratch directory; the
            # original packaging exception, if any, remains authoritative.
        }
        if ($attempt -lt 3) { Start-Sleep -Milliseconds 750 }
    }
    if (-not $cleaned) {
        Write-Warning 'Some temporary build tools remain locked. The verified distribution ZIP is unaffected.'
    }
}

# External commands used during the diagnostic/control build can leave LASTEXITCODE
# non-zero even after the complete launcher build succeeds. Explicitly return success
# once every build/validation/package checkpoint above has completed.
exit 0
