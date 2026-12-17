# Disposable, inert fixture. Never launches the fixture executable or DLLs.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'approved-console-client.ps1')
. (Join-Path $PSScriptRoot 'stage-markerless-console.ps1')
$root = Join-Path $env:TEMP ('tes3np-approved-console-fixture-' + [Guid]::NewGuid().ToString('N'))
function Expect-Rejected([scriptblock]$Action, [string]$Label) {
    $rejected = $false
    try { & $Action } catch { $rejected = $true }
    if (!$rejected) { throw "Accepted invalid console-client fixture: $Label" }
}
try {
    $null = New-Item -ItemType Directory -Path $root
    $dlls = Join-Path $root 'dlls'
    $null = New-Item -ItemType Directory -Path (Join-Path $dlls 'plugins') -Force
    $exe = Join-Path $root 'tes3mp.exe'
    [IO.File]::WriteAllText($exe, 'inert executable fixture')
    $entries = @(@{path = 'tes3mp.exe'; sha256 = GetTes3npSha256 $exe})
    foreach ($i in 0..44) {
        $relative = "plugins/test-$i.dll"
        $file = Join-Path $dlls $relative
        [IO.File]::WriteAllText($file, "inert DLL fixture $i")
        $entries += @{path = $relative; sha256 = GetTes3npSha256 $file}
    }
    $candidate = @{files = $entries; executableSha256 = $entries[0].sha256; dllCount = 45; requiredDlls = @('plugins/test-0.dll')}
    $manifest = @{ files = $entries }
    Assert-ConsoleManifest $manifest $candidate
    Assert-ApprovedConsoleInputs $exe $dlls $candidate
    $stage = Join-Path $root 'staged'
    $staged = Stage-MarkerlessConsole $exe $dlls $stage $candidate
    Assert-ConsoleManifest $staged $candidate
    [IO.File]::WriteAllText((Join-Path $stage 'upstream-only.dll'), 'inert extra upstream dependency')
    Assert-ApprovedConsoleFiles $stage $candidate

    $file = Join-Path $dlls 'plugins/test-0.dll'
    [IO.File]::WriteAllText($file, 'changed fixture')
    $edited = ($manifest | ConvertTo-Json -Depth 5 | ConvertFrom-Json)
    $edited.files[1].sha256 = GetTes3npSha256 $file
    Expect-Rejected { Assert-ConsoleManifest $edited $candidate } 'changed DLL and edited manifest'
    Expect-Rejected { Assert-ApprovedConsoleInputs $exe $dlls $candidate } 'changed input DLL'
    Expect-Rejected { Stage-MarkerlessConsole $exe $dlls (Join-Path $root 'bad-stage') $candidate } 'changed input staging'
    [IO.File]::WriteAllText($file, 'inert DLL fixture 0')
    Assert-ApprovedConsoleInputs $exe $dlls $candidate

    $extra = Join-Path $dlls 'extra.dll'
    [IO.File]::WriteAllText($extra, 'extra')
    Expect-Rejected { Assert-ApprovedConsoleInputs $exe $dlls $candidate } 'extra source DLL'
    Remove-Item -LiteralPath $extra
    Remove-Item -LiteralPath $file
    Expect-Rejected { Assert-ApprovedConsoleInputs $exe $dlls $candidate } 'missing source DLL'
    [IO.File]::WriteAllText($file, 'inert DLL fixture 0')
    [IO.File]::WriteAllText((Join-Path $stage 'plugins/test-0.dll'), 'changed staged bytes')
    Expect-Rejected { Assert-ApprovedConsoleFiles $stage $candidate } 'changed final DLL'

    foreach ($name in @('../outside.dll', 'plugins/TEST-1.dll', 'plugins/CON.dll', 'plugins/unknown.dll')) {
        $wrong = ($manifest | ConvertTo-Json -Depth 5 | ConvertFrom-Json)
        $wrong.files[1].path = $name
        Expect-Rejected { Assert-ConsoleManifest $wrong $candidate } "invalid manifest path $name"
    }
    Assert-ApprovedConsoleInputs $exe $dlls $candidate
    Write-Host 'PASS: approved console inventory, local input, staging and final subset fixtures.'
    exit 0
}
catch {
    Write-Host ('Approved console fixture FAILED: ' + $_.Exception.Message)
    exit 1
}
finally {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
