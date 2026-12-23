# Offline catalog, package, and manual-import fixtures. No network or AppData.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('tes3np-extension-catalog-test-' + [guid]::NewGuid().ToString('N'))
$worker = Join-Path $PSScriptRoot 'extension-catalog.ps1'
$importer = Join-Path $PSScriptRoot 'import-macro.ps1'
$hashIndependentWorker = Join-Path $root 'without-hash-cmdlet.ps1'
$ps51 = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$checks = 0
function New-Stage {
    $path = Join-Path $root ([guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $path)
    return $path
}
function Write-Index($Entries, [string]$Path, [int]$Schema = 2) {
    $data = @{schema=$Schema; extensions=@($Entries)}
    [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $data -Depth 8), [Text.Encoding]::UTF8)
}
function Copy-Entry($Entry) {
    return (ConvertTo-Json -InputObject $Entry -Depth 8 | ConvertFrom-Json)
}
function Invoke-Fixture([string]$Label, [string]$Index, [bool]$Accept, [string]$Archive = '', $Entry = $null, [switch]$WithoutHashCmdlet) {
    $stage = New-Stage
    $fixtureWorker = if ($WithoutHashCmdlet) { $hashIndependentWorker } else { $worker }
    $arguments = @('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',$fixtureWorker,
        '-Destination',$stage,'-Fixture',$Index)
    if ($WithoutHashCmdlet) { $arguments += @('-Worker',$worker) }
    if ($Archive) {
        $arguments += @('-Mode','ValidateDownload','-FixtureArchive',$Archive,'-Id',$Entry.id,
            '-Revision',$Entry.revision,'-Sha256',$Entry.sha256)
    } else {
        $arguments += @('-Mode','Validate')
    }
    & $ps51 @arguments
    $exitCode = $LASTEXITCODE
    $success = Test-Path -LiteralPath (Join-Path $stage '.import-success') -PathType Leaf
    if ($Accept) {
        if ($exitCode -ne 0 -or !$success -or !(Test-Path -LiteralPath (Join-Path $stage 'catalog.ini'))) {
            throw "Expected success: $Label"
        }
        if ($Archive -and !(Test-Path -LiteralPath (Join-Path $stage 'package\example.ahk'))) { throw "Missing extracted fixture: $Label" }
    } elseif ($exitCode -eq 0 -or $success) {
        throw "Expected rejection: $Label"
    }
    $script:checks++
    Write-Host ('PASS | ' + $Label)
}
try {
    [void](New-Item -ItemType Directory -Path $root)
    # Simulate the native worker's missing hash cmdlet without changing the
    # machine or removing modules. Only this disposable child shadows it.
    $hashIndependentSource = @'
param([string]$Worker, [string]$Destination, [string]$Fixture,
      [string]$Mode, [string]$FixtureArchive, [string]$Id,
      [string]$Revision, [string]$Sha256)
$ErrorActionPreference = 'Stop'
function Get-FileHash { throw 'Hash cmdlet deliberately unavailable in fixture.' }
$global:LASTEXITCODE = 0
& $Worker -Mode $Mode -Destination $Destination -Fixture $Fixture `
    -FixtureArchive $FixtureArchive -Id $Id -Revision $Revision -Sha256 $Sha256
exit $LASTEXITCODE
'@
    [IO.File]::WriteAllText($hashIndependentWorker, $hashIndependentSource)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $payload = New-Stage
    [IO.File]::WriteAllText((Join-Path $payload 'macro.ini'), "[Macro]" + [Environment]::NewLine + "Name=Example" + [Environment]::NewLine + "Entry=example.ahk")
    [IO.File]::WriteAllText((Join-Path $payload 'example.ahk'), '; synthetic fixture; never run')
    $archive = Join-Path $root 'example.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($payload, $archive)
    $files = @(Get-ChildItem -LiteralPath $payload -File | ForEach-Object {
        @{path=$_.Name; bytes=$_.Length; sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
    })
    $entry = @{
        id='example'; name='Example'; description='A fixture extension.'; type='Macro'; revision=1
        minimumLauncher='0.1.22-alpha'; protocol=1; path='packages/example/1/example.zip'
        bytes=(Get-Item -LiteralPath $archive).Length
        sha256=(Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        files=$files
    }
    $index = Join-Path $root 'index.json'
    Write-Index @() $index
    Invoke-Fixture 'Empty catalog' $index $true
    Write-Index @($entry) $index
    Invoke-Fixture 'Valid catalog' $index $true
    Invoke-Fixture 'Verified package extraction' $index $true $archive $entry
    Invoke-Fixture 'Verified package extraction without hash cmdlet' $index $true $archive $entry -WithoutHashCmdlet
    Write-Index @() $index 1
    Invoke-Fixture 'Original empty catalog accepted' $index $true
    Write-Index @($entry) $index 1
    Invoke-Fixture 'Nonempty obsolete schema rejected' $index $false
    Write-Index @($entry) $index 3
    Invoke-Fixture 'Unknown schema rejected' $index $false
    $labeled = Copy-Entry $entry
    $labeled | Add-Member -NotePropertyName version -NotePropertyValue 'My own release label'
    Write-Index @($labeled) $index
    Invoke-Fixture 'Developer version label does not gate install' $index $true $archive $labeled
    $labeled.version = 'older label'
    $labeled.revision = 2
    $labeled.path = 'packages/example/2/example.zip'
    Write-Index @($labeled) $index
    Invoke-Fixture 'Revision independent of developer label' $index $true $archive $labeled
    $missing = Copy-Entry $entry
    $missing.PSObject.Properties.Remove('revision')
    Write-Index @($missing) $index
    Invoke-Fixture 'Missing internal revision rejected' $index $false
    Write-Index @($entry,$entry) $index
    Invoke-Fixture 'Duplicate official ID rejected' $index $false
    foreach ($case in @(
        @{key='id'; value='../example'}, @{key='revision'; value='01'}, @{key='revision'; value=0},
        @{key='revision'; value=-1}, @{key='revision'; value=2147483648}, @{key='revision'; value=1.5},
        @{key='path'; value='https://example.invalid/evil.zip'},
        @{key='sha256'; value='bad'}, @{key='bytes'; value=26214401},
        @{key='minimumLauncher'; value='invalid'}, @{key='protocol'; value=2}
    )) {
        $bad = Copy-Entry $entry
        $bad.($case.key) = $case.value
        Write-Index @($bad) $index
        Invoke-Fixture ('Invalid ' + $case.key + ' rejected') $index $false
    }
    foreach ($name in @('../example.ahk','.tes3np-package.ini','.tes3np-update-journal.ini','CON.txt','settings.ini')) {
        $bad = Copy-Entry $entry
        $bad.files[0].path = $name
        Write-Index @($bad) $index
        Invoke-Fixture ('Invalid inventory path: ' + $name) $index $false
    }
    $bad = Copy-Entry $entry
    $bad.files = @($bad.files[0],$bad.files[0])
    Write-Index @($bad) $index
    Invoke-Fixture 'Duplicate inventory path rejected' $index $false
    $bad = Copy-Entry $entry
    $bad.sha256 = ('0' * 64)
    Write-Index @($bad) $index
    Invoke-Fixture 'Incorrect archive hash rejected' $index $false $archive $bad
    Invoke-Fixture 'Incorrect archive hash rejected without hash cmdlet' $index $false $archive $bad -WithoutHashCmdlet
    $bad = Copy-Entry $entry
    $bad.bytes += 1
    Write-Index @($bad) $index
    Invoke-Fixture 'Incorrect archive size rejected' $index $false $archive $bad
    $bad = Copy-Entry $entry
    $bad.files[0].sha256 = ('0' * 64)
    Write-Index @($bad) $index
    Invoke-Fixture 'Incorrect extracted file hash rejected' $index $false $archive $bad
    Invoke-Fixture 'Incorrect extracted file hash rejected without hash cmdlet' $index $false $archive $bad -WithoutHashCmdlet
    $bad = Copy-Entry $entry
    $bad.files = @($bad.files | Where-Object {$_.path -eq 'macro.ini'})
    Write-Index @($bad) $index
    Invoke-Fixture 'Unexpected extra archive entry rejected' $index $false $archive $bad
    Write-Index @($entry) $index
    $bad = Copy-Entry $entry
    $bad.revision = 2
    Invoke-Fixture 'Changed catalog selection rejected' $index $false $archive $bad
    foreach ($reserved in @('.tes3np-package.ini','.tes3np-update-journal.ini')) {
        $forged = New-Stage
        [IO.File]::WriteAllText((Join-Path $forged $reserved), '[Official]')
        $forgedZip = Join-Path $root ([guid]::NewGuid().ToString('N') + '.zip')
        [IO.Compression.ZipFile]::CreateFromDirectory($forged, $forgedZip)
        $stage = New-Stage
        & $ps51 -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $importer -Archive $forgedZip -Destination $stage
        if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath (Join-Path $stage '.import-success'))) { throw 'Manual archive supplied reserved metadata.' }
        $checks++
        Write-Host ('PASS | Manual archive reserved metadata rejected: ' + $reserved)
    }
    Write-Host ("PASS | Extension catalog offline fixtures: " + $checks) -ForegroundColor Green
    exit 0
} catch {
    Write-Error $_
    exit 1
} finally {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
