# Install only the packaged root executables and three active dependency trees into the
# development checkout. Do not copy player guide/notes over source files.
param([string]$RepoRoot = (Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'distribution-transaction.ps1')
$RepoRoot = [IO.Path]::GetFullPath($RepoRoot)
$dist = Join-Path $RepoRoot 'dist'
Assert-DistributionPath $dist
$mutex = Enter-DistributionLock $dist
try {
    Complete-DistributionPublication $dist
    $zip = Join-Path $dist 'tes3np-windows.zip'
    $package = Join-Path $dist 'local-build'
    Assert-DistributionPath $package
    if (Test-Path -LiteralPath $package) {
        Assert-DistributionTree $package
        Remove-Item -LiteralPath $package -Recurse -Force
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip,$package)
    $state = Join-Path $dist 'local-install-state.ini'
    & (Join-Path $PSScriptRoot 'tes3np-updater.ps1') -InstallDir $RepoRoot -StageDir $package -StateFile $state -Version 'local-build' -LocalBuild
    if ($LASTEXITCODE -ne 0) { throw 'Local root installation failed. Review its transaction state before launching.' }
    Write-Host 'PASS: Transactional local launcher and dependency installation.'
} finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
