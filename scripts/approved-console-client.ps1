# Shared build-time contract. Approval comes only from the checked-in candidate,
# never from a manifest beside a cached or supplied executable.
function GetTes3npSha256([string]$FilePath) {
    $algorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($FilePath)
        try { return [System.BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '') }
        finally { $stream.Dispose() }
    }
    finally { $algorithm.Dispose() }
}

function Get-ConsoleFileMap($Entries) {
    $map = @{}
    foreach ($entry in @($Entries)) {
        $name = [string]$entry.path
        $hash = [string]$entry.sha256
        # Canonical portable paths: no empty, dot, device, absolute, ADS or
        # trailing-dot segments. Only the root EXE and DLLs are allowed.
        if ($name -cnotmatch '\A[A-Za-z0-9_-]+(?:[.][A-Za-z0-9_-]+)*(?:/[A-Za-z0-9_-]+(?:[.][A-Za-z0-9_-]+)*)*\z' -or
            $name -match '(^|/)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])([.]|/|$)' -or
            ($name -cne 'tes3mp.exe' -and $name -notmatch '[.]dll\z') -or
            $hash -notmatch '\A[0-9a-fA-F]{64}\z' -or $map.ContainsKey($name)) {
            throw 'Invalid or duplicate console-client inventory entry.'
        }
        $map[$name] = $hash.ToLowerInvariant()
    }
    return $map
}

function Get-ApprovedConsoleMap($Candidate) {
    $map = Get-ConsoleFileMap $Candidate.files
    if ($Candidate.dllCount -ne 45 -or $map.Count -ne 46 -or
        !$map.ContainsKey('tes3mp.exe') -or $map['tes3mp.exe'] -ine $Candidate.executableSha256) {
        throw 'Incomplete or inconsistent approved console-client inventory.'
    }
    foreach ($name in $Candidate.requiredDlls) {
        if (!$map.ContainsKey([string]$name)) { throw 'Required approved DLL missing from inventory.' }
    }
    return $map
}

function Assert-ConsoleManifest($Manifest, $Candidate) {
    $approved = Get-ApprovedConsoleMap $Candidate
    $listed = Get-ConsoleFileMap $Manifest.files
    if ($listed.Count -ne $approved.Count) { throw 'Console-client manifest does not match approved inventory.' }
    foreach ($name in $approved.Keys) {
        if (!$listed.ContainsKey($name) -or $listed[$name] -cne $approved[$name]) {
            throw "Console-client manifest differs from approved inventory: $name"
        }
    }
}

function Assert-ConsolePath([string]$Path, [bool]$Directory) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.PSIsContainer -ne $Directory) { throw "Unexpected console-client path type: $Path" }
    # Check the path and all physical ancestors; do not intentionally traverse
    # a junction/symlink to access an approved file.
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Linked console-client path: $Path"
    }
    $parent = if ($Directory) { $item.Parent } else { $item.Directory }
    while ($null -ne $parent) {
        if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Linked console-client ancestor: $Path"
        }
        $parent = $parent.Parent
    }
}

function New-ConsoleFileParent([string]$Directory, [string]$RelativeFile) {
    # Call only with an already validated approved inventory path.
    Assert-ConsolePath $Directory $true
    $parent = $Directory
    $segments = $RelativeFile.Split('/')
    for ($i = 0; $i -lt $segments.Length - 1; $i++) {
        $parent = Join-Path $parent $segments[$i]
        if (!(Test-Path -LiteralPath $parent)) {
            $null = New-Item -ItemType Directory -Path $parent
        }
        Assert-ConsolePath $parent $true
    }
}

function Assert-ConsoleFile([string]$Path, [string]$ExpectedHash) {
    Assert-ConsolePath $Path $false
    if ((GetTes3npSha256 $Path) -ine $ExpectedHash) {
        throw "Console-client file differs from approved inventory: $Path"
    }
}

function Get-ConsoleDirectoryFiles([string]$Directory) {
    Assert-ConsolePath $Directory $true
    foreach ($item in Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Linked console-client directory entry: $($item.FullName)"
        }
        if ($item.PSIsContainer) { Get-ConsoleDirectoryFiles $item.FullName }
        else { $item }
    }
}

function Assert-ApprovedConsoleInputs([string]$Executable, [string]$Dependencies, $Candidate) {
    $approved = Get-ApprovedConsoleMap $Candidate
    Assert-ConsoleFile $Executable $approved['tes3mp.exe']
    Assert-ConsolePath $Dependencies $true
    $root = (Get-Item -LiteralPath $Dependencies).FullName.TrimEnd('\', '/')
    $seen = @{}
    foreach ($file in @(Get-ConsoleDirectoryFiles $root)) {
        $relative = $file.FullName.Substring($root.Length + 1).Replace('\', '/')
        if ($relative -ieq 'tes3mp.exe' -or !$approved.ContainsKey($relative) -or $seen.ContainsKey($relative)) {
            throw "Unexpected or duplicate console-client dependency: $relative"
        }
        $seen[$relative] = $true
        Assert-ConsoleFile $file.FullName $approved[$relative]
    }
    if ($seen.Count -ne $Candidate.dllCount) { throw 'Approved console-client dependency inventory is incomplete.' }
}

function Assert-ApprovedConsoleFiles([string]$Directory, $Candidate) {
    # An installed runtime has additional legitimate upstream files. Verify
    # the approved subset exactly, without rejecting the rest of that runtime.
    $approved = Get-ApprovedConsoleMap $Candidate
    Assert-ConsolePath $Directory $true
    foreach ($name in $approved.Keys) {
        Assert-ConsoleFile (Join-Path $Directory $name) $approved[$name]
    }
}
