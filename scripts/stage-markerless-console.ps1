function Stage-MarkerlessConsole([string]$Executable, [string]$Dependencies, [string]$Destination, $Candidate) {
    Assert-ApprovedConsoleInputs $Executable $Dependencies $Candidate
    Assert-ConsolePath (Split-Path -Parent $Destination) $true
    $null = New-Item -ItemType Directory -Path $Destination -Force
    Assert-ConsolePath $Destination $true
    foreach ($entry in $Candidate.files) {
        $relative = [string]$entry.path
        $source = if ($relative -ceq 'tes3mp.exe') { $Executable } else { Join-Path $Dependencies $relative }
        Assert-ConsoleFile $source $entry.sha256
        $target = Join-Path $Destination $relative
        New-ConsoleFileParent $Destination $relative
        if (Test-Path -LiteralPath $target) { Assert-ConsolePath $target $false }
        Copy-Item -LiteralPath $source -Destination $target -Force
        Assert-ConsoleFile $target $entry.sha256
    }
    Assert-ApprovedConsoleFiles $Destination $Candidate
    return @{ files = @($Candidate.files) }
}

function Test-PackagedMarkerlessConsole([string]$Executable) {
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $Executable
    $info.Arguments = '--help'
    $info.WorkingDirectory = Split-Path -Parent $Executable
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($info)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit(15000)) {
            $process.Kill()
            throw 'Packaged markerless client --help timed out.'
        }
        if (!$stdout.Wait(2000) -or !$stderr.Wait(2000) -or $process.ExitCode -ne 0 -or
            $stdout.Result -notmatch 'Allowed options') {
            $code = '0x{0:X8}' -f $process.ExitCode
            throw "Packaged markerless client did not print --help (exit $code)."
        }
    }
    finally {
        $process.Dispose()
    }
}
