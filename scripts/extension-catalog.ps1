# Fetch and verify official extension catalog and packages.
param(
    [Parameter(Mandatory=$true)][ValidateSet('Catalog','Download','Validate','ValidateDownload')][string]$Mode,
    [Parameter(Mandatory=$true)][string]$Destination,
    [string]$Id, [string]$Revision, [string]$Sha256, [string]$Fixture, [string]$FixtureArchive
)
$ErrorActionPreference = 'Stop'
$base = 'https://raw.githubusercontent.com/IAmShawn98/tes3np/extension-feed/'
$maxZip = 25MB
$maxCatalog = 1MB
$utf8 = [Text.UTF8Encoding]::new($false, $true)
# Native Windows PowerShell workers may inherit a different module search path.
# Use the same SHA256 algorithm without depending on cmdlet auto-discovery.
function Get-CatalogSha256([string]$Path) {
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try {
        $stream = [IO.File]::OpenRead($Path)
        try {
            return [BitConverter]::ToString(
                $algorithm.ComputeHash($stream)
            ).Replace('-', '')
        } finally {
            $stream.Dispose()
        }
    } finally {
        $algorithm.Dispose()
    }
}
function Assert-PlainDirectory([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    if (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid staging directory.' }
}
function Read-BoundedUrl([string]$Relative, [long]$Limit, [string]$Output) {
    # Relative paths are constructed from validated ID/revision, never an arbitrary URL.
    $request = [Net.HttpWebRequest]::Create($base + $Relative)
    $request.AllowAutoRedirect = $false
    $request.Timeout = 15000
    $request.ReadWriteTimeout = 15000
    $request.UserAgent = 'TES3NP-Extensions'
    $request.CachePolicy = [Net.Cache.RequestCachePolicy]::new([Net.Cache.RequestCacheLevel]::NoCacheNoStore)
    $request.AutomaticDecompression = [Net.DecompressionMethods]::None
    $response = $request.GetResponse()
    try {
        if ([int]$response.StatusCode -ne 200 -or $response.ContentLength -gt $Limit) { throw 'Invalid download response.' }
        $stream = $response.GetResponseStream()
        try {
            $out = [IO.File]::Open($Output, [IO.FileMode]::CreateNew)
            try {
                $buffer = New-Object byte[] 65536
                $total = 0L
                while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $total += $read
                    if ($total -gt $Limit) { throw 'Download exceeds size limit.' }
                    $out.Write($buffer, 0, $read)
                }
                if ($total -eq 0 -or ($response.ContentLength -ge 0 -and $total -ne $response.ContentLength)) { throw 'Incomplete download.' }
            } finally { $out.Dispose() }
        } finally { $stream.Dispose() }
    } finally { $response.Dispose() }
}
function Assert-Text($Value, [int]$Limit) {
    if ($Value -isnot [string] -or $Value.Length -lt 1 -or $Value.Length -gt $Limit -or
        $Value -ne $Value.Trim() -or $Value -match '[\x00-\x1F\x7F]' -or $Value -match '^[\x22\x27]|[\x22\x27]$') {
        throw 'Invalid catalog text.'
    }
}
function Assert-Number($Value, [long]$Min, [long]$Max) {
    if (($Value -isnot [int] -and $Value -isnot [long]) -or $Value -lt $Min -or $Value -gt $Max) { throw 'Invalid catalog number.' }
}
function Read-ExtensionIndex([string]$Path) {
    if ((Get-Item -LiteralPath $Path).Length -gt $maxCatalog) { throw 'Catalog exceeds size limit.' }
    $json = $utf8.GetString([IO.File]::ReadAllBytes($Path)).TrimStart([char]0xFEFF) | ConvertFrom-Json
    if ($json -isnot [pscustomobject] -or $json.extensions -isnot [array] -or $json.extensions.Count -gt 200) { throw 'Unsupported catalog.' }
    # The original empty feed is accepted until its first revision-based publication.
    Assert-Number $json.schema 1 2
    if ($json.schema -eq 1 -and $json.extensions.Count -ne 0) { throw 'Unsupported catalog.' }
    $ids = @{}
    foreach ($entry in $json.extensions) {
        if ($entry -isnot [pscustomobject]) { throw 'Invalid catalog entry.' }
        Assert-Text $entry.id 48
        Assert-Text $entry.name 100
        Assert-Text $entry.description 280
        Assert-Text $entry.type 24
        Assert-Number $entry.revision 1 2147483647
        Assert-Text $entry.minimumLauncher 48
        Assert-Text $entry.sha256 64
        Assert-Text $entry.path 180
        if ($entry.id -cnotmatch '^[a-z][a-z0-9-]{0,47}$' -or $ids.ContainsKey($entry.id) -or
            $entry.minimumLauncher -cnotmatch '^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})(-(alpha|beta|live)(\.[1-9][0-9]{0,8})?|\.[1-9][0-9]{0,8})?$' -or
            $entry.sha256 -cnotmatch '^[0-9a-f]{64}$' -or $entry.type -cne 'Macro' -or
            $entry.path -cne ('packages/{0}/{1}/{0}.zip' -f $entry.id,$entry.revision)) { throw 'Invalid catalog identity or path.' }
        Assert-Number $entry.protocol 1 1
        Assert-Number $entry.bytes 1 $maxZip
        if ($entry.files -isnot [array] -or $entry.files.Count -lt 1 -or $entry.files.Count -gt 500) { throw 'Invalid file inventory.' }
        $paths = @{}
        $expanded = 0L
        foreach ($file in $entry.files) {
            if ($file -isnot [pscustomobject]) { throw 'Invalid file entry.' }
            Assert-Text $file.path 100
            Assert-Text $file.sha256 64
            if ($file.path -cnotmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$' -or
                $file.path.EndsWith('.') -or $file.path -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)' -or
                $file.path -in @('settings.ini','trainers.ini','trainers-v1.txt') -or
                $paths.ContainsKey($file.path) -or $file.sha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'Invalid package file path.' }
            Assert-Number $file.bytes 0 $maxZip
            $expanded += $file.bytes
            if ($expanded -gt 50MB) { throw 'Expanded package exceeds size limit.' }
            $paths[$file.path] = $true
        }
        if (!$paths.ContainsKey('macro.ini')) { throw 'Missing macro manifest.' }
        $ids[$entry.id] = $true
    }
    return ,@($json.extensions)
}
function Write-CatalogIni($Entries, [string]$Path) {
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('[Catalog]')
    $lines.Add('Schema=2')
    $lines.Add('Count=' + $Entries.Count)
    for ($i=0; $i -lt $Entries.Count; $i++) {
        $e = $Entries[$i]
        $section = 'Extension' + ($i+1)
        $lines.Add('[' + $section + ']')
        foreach ($key in @('id','name','description','type','revision','minimumLauncher','protocol','bytes','sha256','path')) {
            $lines.Add($key + '=' + $e.$key)
        }
        $lines.Add('FileCount=' + $e.files.Count)
        for ($j=0; $j -lt $e.files.Count; $j++) {
            $f = $e.files[$j]
            $lines.Add('[' + $section + 'File' + ($j+1) + ']')
            $lines.Add('path=' + $f.path)
            $lines.Add('bytes=' + $f.bytes)
            $lines.Add('sha256=' + $f.sha256)
        }
    }
    [IO.File]::WriteAllLines($Path, $lines, [Text.Encoding]::Unicode)
}
$root = $null
try {
    $stage = [IO.Path]::GetFullPath($Destination)
    Assert-PlainDirectory $stage
    if (Get-ChildItem -LiteralPath $stage -Force | Select-Object -First 1) { throw 'Staging directory is not empty.' }
    $root = $stage
    $index = Join-Path $root 'catalog.json'
    if ($Mode -eq 'Validate' -or $Mode -eq 'ValidateDownload') {
        # Offline parser fixture only; never used by launcher download calls.
        $entries = Read-ExtensionIndex $Fixture
    } else {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Read-BoundedUrl 'catalog.json' $maxCatalog $index
        $entries = Read-ExtensionIndex $index
    }
    if ($Mode -eq 'Download' -or $Mode -eq 'ValidateDownload') {
        if ($Revision -cnotmatch '^[1-9][0-9]{0,9}$' -or [long]$Revision -gt 2147483647) { throw 'Invalid revision.' }
        $entry = @($entries | Where-Object { $_.id -ceq $Id -and [string]$_.revision -ceq $Revision -and $_.sha256 -ceq $Sha256 })
        if ($entry.Count -ne 1) { throw 'Catalog changed; refresh before installing.' }
        $entry = $entry[0]
        $archive = Join-Path $root 'payload.zip'
        if ($Mode -eq 'ValidateDownload') {
            # Disposable offline fixture only; the launcher always uses Download.
            $fixtureItem = Get-Item -LiteralPath $FixtureArchive -Force
            if ($fixtureItem.PSIsContainer -or ($fixtureItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $fixtureItem.Length -gt $maxZip) { throw 'Invalid fixture archive.' }
            [IO.File]::Copy($fixtureItem.FullName, $archive, $false)
        } else {
            Read-BoundedUrl $entry.path $entry.bytes $archive
        }
        if ((Get-Item -LiteralPath $archive).Length -ne $entry.bytes -or
            (Get-CatalogSha256 $archive) -ine $entry.sha256) { throw 'Package hash or size mismatch.' }
        $package = Join-Path $root 'package'
        [void](New-Item -ItemType Directory -Path $package)
        & (Join-Path $PSScriptRoot 'import-macro.ps1') -Archive $archive -Destination $package
        if (!(Test-Path -LiteralPath (Join-Path $package '.import-success') -PathType Leaf) -or
            (Test-Path -LiteralPath (Join-Path $package '.import-error'))) { throw 'Package extraction failed.' }
        Remove-Item -LiteralPath (Join-Path $package '.import-success')
        $actual = @(Get-ChildItem -LiteralPath $package -Force)
        if ($actual.Count -ne $entry.files.Count -or @($actual | Where-Object { $_.PSIsContainer -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }).Count) {
            throw 'Unexpected extracted package files.'
        }
        foreach ($file in $entry.files) {
            $path = Join-Path $package $file.path
            if (!(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -ne $file.bytes -or
                (Get-CatalogSha256 $path) -ine $file.sha256) { throw 'Extracted file integrity check failed.' }
        }
        Write-CatalogIni @($entry) (Join-Path $root 'catalog.ini')
        Remove-Item -LiteralPath $archive
    } else {
        Write-CatalogIni $entries (Join-Path $root 'catalog.ini')
    }
    [IO.File]::WriteAllText((Join-Path $root '.import-success'), 'OK')
} catch {
    if ($root) {
        try { [IO.File]::WriteAllText((Join-Path $root '.import-error'), 'Extension catalog or package verification failed.') } catch {}
    }
    exit 1
}
