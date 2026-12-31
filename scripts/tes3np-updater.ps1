param(
    [Parameter(Mandatory=$true)][string]$InstallDir,
    [string]$StageDir,
    [string]$StateFile,
    [Parameter(Mandatory=$true)][string]$Version,
    [int]$ParentPid = 0,
    [switch]$ManagedStage,
    [switch]$RecoverOnly,
    [switch]$TestMode,
    [switch]$LocalBuild,
    [ValidateSet('', 'after-backup', 'after-install', 'after-first-file', 'after-install-interrupt')][string]$FailAt = ''
)
$ErrorActionPreference='Stop'
$LogFile=Join-Path $env:APPDATA 'tes3np\launcher.log'
if ($LocalBuild -and $StateFile) { $LogFile = $StateFile + '.log' }
$ProgressForm=$null;$ProgressStatus=$null;$ProgressBar=$null
$ProgressThemeCollection=$null;$ProgressThemeMemory=[IntPtr]::Zero;$ProgressThemeTitleFont=$null
$ProgressThemeBodyFont=$null;$ProgressThemeStatusFont=$null
function Write-UpdaterLog([string]$Message) {
    try {
        # A standalone worker must remove sensitive fields before writing the
        # shared launcher log. Preserve useful update and rollback milestones.
        $safe = [regex]::Replace($Message, '(?i)\[(?:credential|user|identity|secret|url|path|network path|email|IP|identifier|Discord ID) omitted\]', '')
        $safe = [regex]::Replace($safe, '(?i)\b(?:Account|User|Windows\s+User(?:name)?|Password|Token|Secret|Authorization|Cookie|Api[-_]?Key)\s*[:=][^|\r\n]*', '')
        $safe = [regex]::Replace($safe, '(?i)%(?:LOCALAPPDATA|APPDATA|USERPROFILE)%(?:[\\/][^|\r\n]*)?', '')
        $safe = [regex]::Replace($safe, '(?i)\b(?:https?|wss?)://[^\s|]+', '')
        $safe = [regex]::Replace($safe, '(?i)\b[A-Z]:[\\/][^|\r\n]*', '')
        $safe = [regex]::Replace($safe, '(?i)\\\\[^|\r\n]*', '')
        $safe = [regex]::Replace($safe, '(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b', '')
        $safe = [regex]::Replace($safe, '\b(?:\d{1,3}\.){3}\d{1,3}\b', '')
        $safe = [regex]::Replace($safe, '\b\d{16,21}\b', '')
        $windowsUser = [Environment]::UserName
        if($windowsUser -and $windowsUser.Length -ge 3) {
            $safe = [regex]::Replace($safe, '(?i)(?<![\p{L}\p{N}_])' + [regex]::Escape($windowsUser) + '(?![\p{L}\p{N}_])', '')
        }
        $safe = [regex]::Replace($safe, '[\r\n]+', ' ')
        $parts = [Collections.Generic.List[string]]::new()
        foreach ($piece in ($safe -split '\|')) {
            $item = [regex]::Replace($piece, '(?i)\b(?:Executable(?:\s+path)?|Source\s+path|Destination|Install|Stage|Path|Folder|File|URL|Mail|Email)\s*[:=]\s*$', '')
            $item = $item.Trim([char[]]@(' ', [char]9, ':', '='))
            if(-not [string]::IsNullOrWhiteSpace($item)) { [void]$parts.Add($item) }
        }
        $safe = [string]::Join(' | ', $parts)
        if(-not $safe) { return }
        $dir = Split-Path -Parent $LogFile
        if($dir -and -not(Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        Add-Content -LiteralPath $LogFile -Value (
            (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' | UPDATE WORKER | ' + $safe
        ) -Encoding UTF8
    } catch {
        # Never interrupt update/rollback when diagnostics are unavailable.
    }
}
# Load a private, in-memory copy so updating the installed font cannot be blocked.
function New-ProgressThemeFont([float]$Size, $RequestedStyle) {
    try {
        $fontPath = Join-Path $PSScriptRoot '..\assets\fonts\MysticCards.ttf'
        if (!(Test-Path -LiteralPath $fontPath -PathType Leaf)) {
            return [Drawing.Font]::new('Georgia', $Size, $RequestedStyle)
        }
        if (!$ProgressThemeCollection) {
            $fontBytes = [IO.File]::ReadAllBytes($fontPath)
            $script:ProgressThemeMemory = [Runtime.InteropServices.Marshal]::AllocHGlobal($fontBytes.Length)
            [Runtime.InteropServices.Marshal]::Copy($fontBytes, 0, $ProgressThemeMemory, $fontBytes.Length)
            $script:ProgressThemeCollection = [Drawing.Text.PrivateFontCollection]::new()
            $ProgressThemeCollection.AddMemoryFont($ProgressThemeMemory, $fontBytes.Length)
        }
        $family = $ProgressThemeCollection.Families | Where-Object Name -eq 'Mystic Cards' | Select-Object -First 1
        if (!$family) { throw 'Theme face unavailable.' }
        $style = if ($family.IsStyleAvailable($RequestedStyle)) {
            $RequestedStyle
        } else { [Drawing.FontStyle]::Regular }
        return [Drawing.Font]::new($family, $Size, $style)
    } catch {
        return [Drawing.Font]::new('Georgia', $Size, $RequestedStyle)
    }
}

function Show-ProgressWindow {
    if ($TestMode -or $LocalBuild) { return }
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object Windows.Forms.Form
    $script:ProgressForm = $form
    $form.Text = 'tes3np — Updating'
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.ControlBox = $false
    $form.TopMost = $true

    $workArea = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $clientWidth = [Math]::Min(430, [Math]::Max(140, $workArea.Width - 32))
    $textWidth = $clientWidth - 48
    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.AutoSize = $true
    $layout.AutoSizeMode = 'GrowAndShrink'
    $layout.Dock = 'Top'
    $layout.Padding = [Windows.Forms.Padding]::new(24, 18, 24, 18)
    $layout.MinimumSize = [Drawing.Size]::new($clientWidth, 0)
    $layout.ColumnCount = 1
    $layout.RowCount = 4
    [void]$layout.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new(
        [Windows.Forms.SizeType]::Absolute, $textWidth))

    $title = New-Object Windows.Forms.Label
    $title.Text = 'Updating tes3np...'
    $script:ProgressThemeTitleFont = New-ProgressThemeFont 14 ([Drawing.FontStyle]::Bold)
    $title.Font = $ProgressThemeTitleFont
    $title.UseCompatibleTextRendering = $true
    $message = New-Object Windows.Forms.Label
    $message.Text = "Installing v$Version. The launcher will restart automatically when finished.`r`nPlease don't reopen tes3np manually."
    $script:ProgressThemeBodyFont = New-ProgressThemeFont 9 ([Drawing.FontStyle]::Regular)
    $message.Font = $ProgressThemeBodyFont
    $script:ProgressStatus = New-Object Windows.Forms.Label
    $ProgressStatus.Text = 'Preparing update...'
    $script:ProgressThemeStatusFont = New-ProgressThemeFont 9 ([Drawing.FontStyle]::Bold)
    $ProgressStatus.Font = $ProgressThemeStatusFont

    foreach ($label in @($title, $message, $ProgressStatus)) {
        $label.UseCompatibleTextRendering = $true
        $label.AutoSize = $true
        $label.MaximumSize = [Drawing.Size]::new($textWidth, 0)
        $label.Margin = [Windows.Forms.Padding]::new(0, 0, 0, 10)
        $layout.Controls.Add($label)
    }
    $script:ProgressBar = New-Object Windows.Forms.ProgressBar
    $ProgressBar.Dock = 'Top'
    $ProgressBar.Height = 18
    $ProgressBar.Value = 5
    $ProgressBar.Margin = [Windows.Forms.Padding]::new(0)
    $layout.Controls.Add($ProgressBar)

    $form.Controls.Add($layout)
    $form.ClientSize = [Drawing.Size]::new($clientWidth, 170)
    $form.AutoSize = $true
    $form.AutoSizeMode = 'GrowAndShrink'
    $form.Show()
    [Windows.Forms.Application]::DoEvents()
}

function Update-Progress([string]$Text, [int]$Percent) {
    if ($TestMode -or $LocalBuild -or -not $ProgressForm) { return }
    $ProgressStatus.Text = $Text
    $ProgressBar.Value = [Math]::Max(0, [Math]::Min(100, $Percent))
    [Windows.Forms.Application]::DoEvents()
}

function Close-ProgressWindow {
    if (!$ProgressForm) { return }
    try { $ProgressForm.Close() } catch {}
    try { $ProgressForm.Dispose() } catch {}
    $script:ProgressForm = $null
    $script:ProgressStatus = $null
    $script:ProgressBar = $null
    if ($ProgressThemeTitleFont) { $ProgressThemeTitleFont.Dispose(); $script:ProgressThemeTitleFont = $null }
    if ($ProgressThemeBodyFont) { $ProgressThemeBodyFont.Dispose(); $script:ProgressThemeBodyFont = $null }
    if ($ProgressThemeStatusFont) { $ProgressThemeStatusFont.Dispose(); $script:ProgressThemeStatusFont = $null }
    if ($ProgressThemeCollection) { $ProgressThemeCollection.Dispose(); $script:ProgressThemeCollection = $null }
    if ($ProgressThemeMemory -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::FreeHGlobal($ProgressThemeMemory)
        $script:ProgressThemeMemory = [IntPtr]::Zero
    }
}

function Set-State([string]$State){$dir=Split-Path -Parent $StateFile;if($dir -and -not(Test-Path -LiteralPath $dir)){New-Item -ItemType Directory -Path $dir -Force|Out-Null};@('[Update]',"State=$State","Version=$Version","UpdatedUtc=$([DateTime]::UtcNow.ToString('o'))")|Set-Content -LiteralPath $StateFile -Encoding UTF8;Write-UpdaterLog("STATE | $State")}
function Test-LauncherConfirmation {
    try {
        $lines = Get-Content -LiteralPath $StateFile -Encoding UTF8 -ErrorAction Stop
        return ($lines -contains 'State=CONFIRMED') -and ($lines -contains "Version=$Version")
    } catch {
        # The launcher or a scanner may briefly hold the state file open.
        # The startup deadline still bounds retries if it stays unavailable.
        return $false
    }
}
function Wait-Parent{if($ParentPid -le 0){Write-UpdaterLog 'No parent PID supplied; continuing.';return};Update-Progress 'Closing the launcher...' 10;Write-UpdaterLog("Waiting for launcher PID $ParentPid to exit.");try{Wait-Process -Id $ParentPid -Timeout 30 -ErrorAction Stop;Write-UpdaterLog 'Original launcher exited.'}catch{if(Get-Process -Id $ParentPid -ErrorAction SilentlyContinue){throw 'Launcher did not exit in time.'};Write-UpdaterLog 'Original launcher was already closed.'}}
function Assert-SafePaths {
    $separator = [IO.Path]::DirectorySeparatorChar
    $install = [IO.Path]::GetFullPath($InstallDir).TrimEnd($separator, [IO.Path]::AltDirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $InstallDir -PathType Container)) { throw 'Install directory does not exist.' }
    if ((Get-Item -LiteralPath $InstallDir -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'The installation directory is a linked folder.'
    }
    Assert-PlainPath $install
    if ($RecoverOnly) { return }

    $stage = [IO.Path]::GetFullPath($StageDir).TrimEnd($separator, [IO.Path]::AltDirectorySeparatorChar)
    Write-UpdaterLog("Validating paths. Install=$install | Stage=$stage")
    if (-not (Test-Path -LiteralPath $StageDir -PathType Container)) { throw 'Staged update directory does not exist.' }
    if (!$StateFile) { throw 'Update state file was not supplied.' }
    if ($install -eq $stage -or
        ($stage.StartsWith($install + $separator, [StringComparison]::OrdinalIgnoreCase) -and
         !($LocalBuild -and $stage -ieq (Join-Path $install 'dist\local-build'))) -or
        $install.StartsWith($stage + $separator, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Staging and installation directories must not contain one another.'
    }
    Assert-PlainPath $stage
    Write-UpdaterLog 'Safe path validation passed.'
}
function Get-PayloadRoot{
    # Accept only the documented ZIP layouts, never an arbitrary nested EXE.
    $direct=Join-Path $StageDir 'tes3np.exe'
    $nested=Join-Path (Join-Path $StageDir 'tes3np') 'tes3np.exe'
    if(Test-Path -LiteralPath $direct -PathType Leaf){
        if(Test-Path -LiteralPath $nested -PathType Leaf){throw 'Ambiguous staged update: two launcher roots.'}
        return [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($direct))
    }
    if(Test-Path -LiteralPath $nested -PathType Leaf){return [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($nested))}
    throw 'Staged update does not have a launcher at the expected package root.'
}
function Assert-CompletePayload([string]$Root){
    # Validate before backing up or writing anything to the live install.
    $required=@(
        'tes3np.exe',
        'tes3np-trainer-worker.exe',
        'RELEASE_NOTES.md',
        'client\tes3mp.exe',
        'client\tes3mp-client-default.cfg',
        'client\defaults.bin',
        'client\openmw.cfg',
        'chat-host\tes3np.ChatHost.exe',
        'chat-host\chat.ini',
        'chat-host\chat.css',
        'chat-host\assets\DiscordInt.png',
        'licenses\AutoHotkey\license.txt',
        'licenses\AutoHotkey\REDISTRIBUTION-NOTICE.txt',
        'licenses\TES3MP\LICENSE',
        'licenses\TES3MP\REDISTRIBUTION-NOTICE.txt'
    )
    foreach($relative in $required){
        $file=Join-Path $Root $relative
        if(-not(Test-Path -LiteralPath $file -PathType Leaf)){throw "Incomplete staged update; missing $relative"}
        if((Get-Item -LiteralPath $file).Length -le 0){throw "Incomplete staged update; empty $relative"}
    }
    foreach($folder in @($StageDir,$Root)){
        $folderEntry=Get-Item -LiteralPath $folder -Force
        if(($folderEntry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
            throw "Staged update directory is a reparse point: $folder"
        }
    }
    # Inspect each directory before descending: do not follow junctions or
    # symbolic links, even when they point outside the staging directory.
    $pending=New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($Root)
    while($pending.Count -gt 0){
        $current=$pending.Pop()
        foreach($entry in (Get-ChildItem -LiteralPath $current -Force)){
            if(($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
                throw "Staged update contains a reparse point: $($entry.FullName)"
            }
            if($entry.PSIsContainer){$pending.Push($entry.FullName)}
        }
    }
    # Compatibility ZIPs can contain exactly one inert interpreter for older
    # installed updaters. The native updater never installs or executes it.
    $compatibility = Join-Path $Root 'runtime'
    if (Test-Path -LiteralPath $compatibility) {
        if (!(Test-Path -LiteralPath $compatibility -PathType Container)) {
            throw 'Legacy compatibility runtime is not a directory.'
        }
        $entries = @(Get-ChildItem -LiteralPath $compatibility -Force)
        if ($entries.Count -ne 1 -or $entries[0].Name -ine 'AutoHotkey64.exe' -or
            $entries[0].PSIsContainer -or $entries[0].Length -le 0) {
            throw 'Invalid legacy updater compatibility payload.'
        }
    }
    Write-UpdaterLog 'Required staged update payload files verified before installation.'
}
# Check physical ancestry before inspecting or modifying transaction paths.
function Assert-PlainPath([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($full)
    $current = $root
    foreach ($part in ($full.Substring($root.Length) -split '[\\/]')) {
        if (!$part) { continue }
        $current = Join-Path $current $part
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Transaction path contains a linked component.'
        }
        if ($item -and !$item.PSIsContainer -and $current -ine $full) {
            throw 'Transaction path has a file in its directory ancestry.'
        }
    }
}
function Resolve-TransactionFile([string]$Root, [string]$Relative) {
    if (!$Relative -or [IO.Path]::IsPathRooted($Relative) -or
        $Relative -match '[:*?"<>|]' -or
        @($Relative -split '[\\/]' | Where-Object { !$_ -or $_ -match '^\.{1,2}$|[. ]$|^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)' }).Count) {
        throw 'Invalid path in the update rollback journal.'
    }
    $path = [IO.Path]::GetFullPath((Join-Path $Root $Relative))
    Assert-PlainPath $path
    if (Test-Path -LiteralPath $path -PathType Container) {
        throw 'Transaction file conflicts with a directory.'
    }
    return $path
}
function Get-TransactionHash([string]$Path) {
    Assert-PlainPath $Path
    if (Test-Path -LiteralPath $Path -PathType Container) { throw 'Expected a transaction file.' }
    if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Copy-TransactionBytes([string]$Source, [string]$Target, [string]$Hash) {
    if ((Get-TransactionHash $Source) -cne $Hash) { throw 'Transaction source bytes changed.' }
    [IO.Directory]::CreateDirectory((Split-Path -Parent $Target)) | Out-Null
    [IO.File]::Copy($Source, $Target, $false)
    $stream = [IO.File]::Open($Target, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $stream.Flush($true) } finally { $stream.Dispose() }
    if ((Get-TransactionHash $Target) -cne $Hash) { throw 'Transaction copy failed byte verification.' }
}
function Write-DurableJournal([string]$Path, [string]$Text) {
    $stream = [IO.FileStream]::new(($Path + '.tmp'), [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
    [IO.File]::Move(($Path + '.tmp'), $Path)
}
function Set-TransactionFile([string]$Source, [string]$Target, [string]$Expected, [string]$Desired) {
    # Stage complete bytes on the destination volume, never truncate a live file.
    $replacement = Join-Path $transaction 'replacement.tmp'
    Assert-PlainPath $replacement
    if (Test-Path -LiteralPath $replacement -PathType Leaf) { [IO.File]::Delete($replacement) }
    Copy-TransactionBytes $Source $replacement $Desired
    if ((Get-TransactionHash $Target) -cne $Expected) { throw 'Installed bytes changed during transaction.' }
    [IO.Directory]::CreateDirectory((Split-Path -Parent $Target)) | Out-Null
    Assert-PlainPath $Target
    if ($Expected) {
        [IO.File]::Replace($replacement, $Target, [NullString]::Value)
    } else {
        [IO.File]::Move($replacement, $Target)
    }
}
function New-InstallPlan([string]$Payload, [string]$Destination, [string]$Backup) {
    $plan = New-Object 'System.Collections.Generic.List[object]'
    $next = Join-Path $transaction 'next'
    $files = Get-ChildItem -LiteralPath $Payload -Recurse -File -Force |
        Sort-Object { $_.FullName -ieq (Join-Path $Payload 'tes3np.exe') }, FullName
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($Payload.Length).TrimStart([char[]]@('\','/'))
        # Old installed interpreter bytes are intentionally outside the new
        # install plan. Preserve them and unrelated legacy files on success,
        # failure and recovery; no new runtime tree is created.
        if ($relative -match '^runtime[\\/]') { continue }
        if ($LocalBuild -and $relative -notin @('tes3np.exe','tes3np-trainer-worker.exe') -and
            $relative -notmatch '^(client|licenses|chat-host)[\\/]') { continue }
        $target = Resolve-TransactionFile $Destination $relative
        $old = Get-TransactionHash $target
        if (!$LocalBuild -and $old -and $relative -in @('chat-host\chat.ini','chat-host\chat.css')) { continue }
        $new = Get-TransactionHash $file.FullName
        if ($old -ceq $new) { continue }
        if ($old) { Copy-TransactionBytes $target (Resolve-TransactionFile $Backup $relative) $old }
        Copy-TransactionBytes $file.FullName (Resolve-TransactionFile $next $relative) $new
        $plan.Add([pscustomobject]@{ path=$relative; before=$old; after=$new })
    }
    return $plan.ToArray()
}
function Restore-ExactRollback([string]$Backup, [string]$Destination, [string]$Content) {
    $plan = ConvertFrom-Json -InputObject $Content
    if ($null -eq $plan -or $plan.version -ne 2 -or $null -eq $plan.files) { throw 'Invalid exact rollback journal.' }
    $seen = @{}
    # Validate the entire journal and backup before the first mutation.
    foreach ($row in $plan.files) {
        if ($row.path -isnot [string] -or $row.before -isnot [string] -or $row.after -isnot [string] -or
            $row.before -notmatch '^(?:[0-9A-F]{64})?$' -or $row.after -notmatch '^[0-9A-F]{64}$' -or
            $row.before -ceq $row.after) { throw 'Invalid exact rollback entry.' }
        $target = Resolve-TransactionFile $Destination $row.path
        if ($seen.ContainsKey($target)) { throw 'Duplicate rollback path.' }
        $seen[$target] = $true
        if ($row.before -and (Get-TransactionHash (Resolve-TransactionFile $Backup $row.path)) -cne $row.before) {
            throw 'Rollback backup bytes are missing or changed.'
        }
    }
    $conflict = $false
    foreach ($row in $plan.files) {
        $target = Resolve-TransactionFile $Destination $row.path
        $current = Get-TransactionHash $target
        if ($current -ceq $row.before) { continue } # already restored / never modified
        if ($current -cne $row.after) { $conflict = $true; continue }
        if ($row.before) {
            Set-TransactionFile (Resolve-TransactionFile $Backup $row.path) $target $row.after $row.before
        } else {
            if ((Get-TransactionHash $target) -cne $row.after) { $conflict = $true; continue }
            [IO.File]::Delete($target)
        }
    }
    if ($conflict) { throw 'Rollback retained concurrently modified files; recovery remains pending.' }
    Write-UpdaterLog 'Exact rollback restored only transaction-owned bytes.'
}

function Stop-LaunchedProcessForRollback($Process) {
    if (!$Process -or $Process.HasExited) { return }
    Write-UpdaterLog("Stopping updated launcher PID $($Process.Id) before rollback.")
    try { $Process.Kill() } catch {
        if (!$Process.HasExited) { throw }
    }
    if (!$Process.WaitForExit(10000)) {
        throw 'Updated launcher is still running; rollback cannot safely continue.'
    }
    Write-UpdaterLog 'Updated launcher stopped; rollback may proceed.'
}
# Legacy backups have no historical digests. Capture the bytes that are
# actually available now, without claiming they match an earlier installation.
function Get-LegacyBackupInventory([string]$Root) {
    Assert-PlainPath $Root
    if (!(Test-Path -LiteralPath $Root -PathType Container)) { throw 'Legacy rollback backup is missing.' }
    $directories = New-Object 'System.Collections.Generic.List[string]'
    $files = New-Object 'System.Collections.Generic.List[object]'
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($Root)
    while ($pending.Count) {
        $current = $pending.Pop()
        Assert-PlainPath $current
        foreach ($entry in (Get-ChildItem -LiteralPath $current -Force)) {
            Assert-PlainPath $entry.FullName
            $relative = $entry.FullName.Substring($Root.Length + 1)
            if ($entry.PSIsContainer) {
                $directories.Add($relative)
                $pending.Push($entry.FullName)
            } else {
                $source = Resolve-TransactionFile $Root $relative
                $hash = Get-TransactionHash $source
                if (!$hash) { throw 'Legacy rollback backup disappeared during preflight.' }
                $files.Add([pscustomobject]@{ path=$relative; hash=$hash })
            }
        }
    }
    return [pscustomobject]@{
        directories=@($directories.ToArray() | Sort-Object)
        files=@($files.ToArray() | Sort-Object path)
    }
}

function Assert-LegacyDestinationDirectories([string]$Destination, $Inventory) {
    foreach ($relative in $Inventory.directories) {
        $target = Join-Path $Destination $relative
        Assert-PlainPath $target
        if (Test-Path -LiteralPath $target -PathType Leaf) {
            throw 'Legacy backup directory conflicts with a file.'
        }
    }
}

function Restore-LegacyRollback([string]$Backup, [string]$Destination, [string]$Journal) {
    Assert-PlainPath $Backup
    Assert-PlainPath $Journal
    $journalHash = Get-TransactionHash $Journal
    if (!$journalHash) { throw 'Legacy recovery journal is missing.' }
    $newFiles = @(Get-Content -LiteralPath $Journal -Encoding UTF8)
    $targets = @{}
    $deleteTargets = @{}
    foreach ($relative in $newFiles) {
        $target = Resolve-TransactionFile $Destination $relative
        if ($deleteTargets.ContainsKey($target)) { throw 'Duplicate legacy rollback path.' }
        $deleteTargets[$target] = $true
        $targets[$target] = Get-TransactionHash $target
    }

    # Fully read every original backup byte and preflight every destination
    # before creating a private snapshot. No installed file is touched here.
    $inventory = Get-LegacyBackupInventory $Backup
    if (!(Test-Path -LiteralPath (Join-Path $Backup 'tes3np.exe') -PathType Leaf)) {
        throw 'The previous launcher backup is missing.'
    }
    Assert-LegacyDestinationDirectories $Destination $inventory
    $restoreTargets = @{}
    foreach ($row in $inventory.files) {
        $target = Resolve-TransactionFile $Destination $row.path
        $restoreTargets[$target] = $true
        if (!$targets.ContainsKey($target)) { $targets[$target] = Get-TransactionHash $target }
    }
    foreach ($relative in $inventory.directories) {
        if ($deleteTargets.ContainsKey((Join-Path $Destination $relative))) {
            throw 'Legacy rollback journal conflicts with a backup directory.'
        }
    }

    # Copy exclusively into a unique transaction-owned sibling. Failed attempts
    # retain their evidence with the pending journal; successful recovery uses
    # the existing transaction cleanup. Never overwrite a previous snapshot.
    $snapshot = Join-Path $transaction ('legacy-snapshot-' + [Guid]::NewGuid().ToString('N'))
    Assert-PlainPath $snapshot
    New-Item -ItemType Directory -Path $snapshot -ErrorAction Stop | Out-Null
    Assert-PlainPath $snapshot
    foreach ($relative in $inventory.directories) {
        $directory = Join-Path $snapshot $relative
        Assert-PlainPath $directory
        [IO.Directory]::CreateDirectory($directory) | Out-Null
    }
    foreach ($row in $inventory.files) {
        Copy-TransactionBytes (Resolve-TransactionFile $Backup $row.path) (Resolve-TransactionFile $snapshot $row.path) $row.hash
    }

    # Compare exact captured names and digests again, including new/missing
    # entries and empty directories. A later noncooperating writer can still
    # race the OS boundary; this is not a historical ownership proof.
    $expected = ConvertTo-Json -InputObject $inventory -Depth 5 -Compress
    if ((ConvertTo-Json -InputObject (Get-LegacyBackupInventory $snapshot) -Depth 5 -Compress) -cne $expected -or
        (ConvertTo-Json -InputObject (Get-LegacyBackupInventory $Backup) -Depth 5 -Compress) -cne $expected -or
        (Get-TransactionHash $Journal) -cne $journalHash) {
        throw 'Legacy rollback backup or journal changed during preflight.'
    }
    Assert-LegacyDestinationDirectories $Destination $inventory
    foreach ($target in $targets.Keys) {
        if ((Get-TransactionHash $target) -cne $targets[$target]) {
            throw 'Legacy rollback destination changed during preflight.'
        }
    }
    Write-UpdaterLog 'Legacy rollback full backup snapshot and destination preflight verified.'

    # Restore verified complete bytes first, preserving the existing last-EXE
    # order. Journal entries also present in the backup are restored, not
    # deleted. Only recorded new-only files are removed, after restore.
    foreach ($relative in $inventory.directories) {
        $directory = Join-Path $Destination $relative
        Assert-PlainPath $directory
        [IO.Directory]::CreateDirectory($directory) | Out-Null
    }
    foreach ($row in ($inventory.files | Sort-Object @{Expression={ $_.path -ieq 'tes3np.exe' }}, path)) {
        $target = Resolve-TransactionFile $Destination $row.path
        if ((Get-TransactionHash $target) -cne $targets[$target]) {
            throw 'Legacy rollback destination changed before restore.'
        }
        if ($targets[$target] -cne $row.hash) {
            Set-TransactionFile (Resolve-TransactionFile $snapshot $row.path) $target $targets[$target] $row.hash
        }
        if ((Get-TransactionHash $target) -cne $row.hash) { throw 'Legacy rollback restore bytes did not verify.' }
    }
    foreach ($target in $deleteTargets.Keys) {
        if ($restoreTargets.ContainsKey($target)) { continue }
        if ((Get-TransactionHash $target) -cne $targets[$target]) {
            throw 'Legacy rollback new-file bytes changed before removal.'
        }
        if ($targets[$target]) { [IO.File]::Delete($target) }
        if (Get-TransactionHash $target) { throw 'Legacy rollback new file remains.' }
    }
    foreach ($row in $inventory.files) {
        if ((Get-TransactionHash (Resolve-TransactionFile $Destination $row.path)) -cne $row.hash) {
            throw 'Legacy rollback final restore bytes did not verify.'
        }
    }
    Write-UpdaterLog 'Rollback restored existing files and preserved unrelated files.'
}

function Restore-Rollback([string]$Backup, [string]$Destination, [string]$Journal) {
    foreach ($path in @($Backup, $Journal)) {
        $entry = Get-Item -LiteralPath $path -Force
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw 'Update recovery contains a linked path.'
        }
    }
    $raw = [IO.File]::ReadAllText($Journal)
    if ($raw.StartsWith("TES3NP-ROLLBACK-V2`n")) {
        Restore-ExactRollback $Backup $Destination $raw.Substring("TES3NP-ROLLBACK-V2`n".Length)
        return
    }
    Restore-LegacyRollback $Backup $Destination $Journal
}

$transaction = $null
$journal = $null
$ownerMarker = $null
$rollback = $null
$installLock = $null
$ownsInstall = $false
$mayWriteState = $false
$ownsRecoveryDirectory = $false
$managedRoot = $null
$launched = $null
$backupCompleted = $false
$installStarted = $false
$payload = $null
Write-UpdaterLog("START | Transactional updater started for v$Version. ParentPid=$ParentPid")
try {
    if ($FailAt -and !$TestMode) { throw 'Fault injection requires test mode.' }
    Show-ProgressWindow
    Update-Progress 'Preparing update...' 5
    Assert-SafePaths
    $installPath = [IO.Path]::GetFullPath($InstallDir).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    $installParent = [IO.Path]::GetDirectoryName($installPath)
    if (-not $installParent) { throw 'Install the launcher in its own directory before updating.' }
    $digest = [Security.Cryptography.SHA256]::Create()
    try {
        $installKey = [BitConverter]::ToString($digest.ComputeHash(
            [Text.Encoding]::UTF8.GetBytes($installPath.ToUpperInvariant()))).Replace('-', '')
    } finally { $digest.Dispose() }
    $installLock = New-Object Threading.Mutex($false, "tes3np-update-$installKey")
    try {
        $ownsInstall = $installLock.WaitOne(0)
    } catch [Threading.AbandonedMutexException] {
        $ownsInstall = $true
    }
    if (!$ownsInstall) { throw 'Another update is active for this installation.' }

    if ($ManagedStage) {
        $root = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($StateFile))
        $tempRoot = Join-Path ([IO.Path]::GetTempPath()) 'tes3np-update'
        if ((Split-Path -Leaf $root) -notmatch '^[0-9a-f]{32}$' -or
            [IO.Path]::GetDirectoryName($root) -ine $tempRoot -or
            [IO.Path]::GetFileName($StateFile) -ine 'update-state.ini' -or
            [IO.Path]::GetFullPath($StageDir) -ine (Join-Path $root 'staged') -or
            ((Get-Item -LiteralPath $root -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Invalid managed update staging directory.'
        }
        $managedRoot = $root
    }
    $mayWriteState = !$RecoverOnly
    $transaction = $installPath + '.tes3np-recovery'
    $rollback = Join-Path $transaction 'backup'
    $journal = Join-Path $transaction 'pending.txt'
    $ownerMarker = Join-Path $transaction 'owner.txt'
    $existingTransaction = Get-Item -LiteralPath $transaction -Force -ErrorAction SilentlyContinue
    if ($existingTransaction) {
        $marker = Get-Item -LiteralPath $ownerMarker -Force -ErrorAction SilentlyContinue
        if (!$existingTransaction.PSIsContainer -or
            ($existingTransaction.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            !$marker -or $marker.PSIsContainer -or
            ($marker.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            [IO.File]::ReadAllText($ownerMarker) -cne $installKey) {
            throw 'Existing recovery path does not belong to this installation.'
        }
    }

    Wait-Parent
    Assert-PlainPath $journal
    if ((Test-Path -LiteralPath $journal) -and !(Test-Path -LiteralPath $journal -PathType Leaf)) {
        throw 'Pending recovery marker is not a file.'
    }
    $ownsRecoveryDirectory = $true
    if (Test-Path -LiteralPath $journal -PathType Leaf) {
        Restore-Rollback $rollback $InstallDir $journal
        Remove-Item -LiteralPath $journal -Force
    }
    Assert-PlainPath $rollback
    if (Test-Path -LiteralPath $rollback -PathType Container) {
        Remove-Item -LiteralPath $rollback -Recurse -Force
    }
    if (Test-Path -LiteralPath ($journal + '.tmp') -PathType Leaf) {
        Remove-Item -LiteralPath ($journal + '.tmp') -Force
    }

    if ($RecoverOnly) {
        if (!$TestMode -and !$LocalBuild) {
            $restoredLauncher = Join-Path $InstallDir 'tes3np.exe'
            Start-Process -FilePath $restoredLauncher -WorkingDirectory $InstallDir
        }
        exit 0
    }
    $payload = Get-PayloadRoot
    Assert-CompletePayload $payload
    Set-State 'PREPARING'
    [IO.Directory]::CreateDirectory($transaction) | Out-Null
    [IO.File]::WriteAllText($ownerMarker, $installKey)
    [IO.Directory]::CreateDirectory($rollback) | Out-Null
    Write-UpdaterLog("Rollback directory created: $rollback")

    Update-Progress 'Backing up your current version...' 25
    Set-State 'BACKING_UP'
    $backupCompleted = $true
    $plan = @(New-InstallPlan $payload $InstallDir $rollback)
    Set-State 'BACKED_UP'
    Write-UpdaterLog 'Transaction-owned backup completed.'
    if ($FailAt -eq 'after-backup') { throw 'Injected failure after backup.' }

    Update-Progress 'Installing the update...' 55
    Set-State 'INSTALLING'
    $record = @{ version=2; files=$plan } | ConvertTo-Json -Depth 4 -Compress
    Write-DurableJournal $journal ("TES3NP-ROLLBACK-V2`n" + $record)
    $installStarted = $true
    foreach ($row in $plan) {
        Set-TransactionFile (Resolve-TransactionFile (Join-Path $transaction 'next') $row.path) (Resolve-TransactionFile $InstallDir $row.path) $row.before $row.after
        if ($FailAt -eq 'after-first-file') { throw 'Injected failure after first installed file.' }
    }
    foreach ($row in $plan) {
        if ((Get-TransactionHash (Resolve-TransactionFile $InstallDir $row.path)) -cne $row.after) {
            throw 'Installed transaction bytes changed before commit.'
        }
    }
    if ($FailAt -eq 'after-install-interrupt') { exit 88 }
    Set-State 'AWAITING_CONFIRMATION'
    Write-UpdaterLog 'New files installed; awaiting launcher confirmation.'
    if ($FailAt -eq 'after-install') { throw 'Injected failure after install.' }

    if ($TestMode -or $LocalBuild) {
        Remove-Item -LiteralPath $journal -Force
        Set-State 'LAUNCHED'
        Write-UpdaterLog 'Test mode complete.'
        exit 0
    }

    $newExe = Join-Path $InstallDir 'tes3np.exe'
    if (-not (Test-Path -LiteralPath $newExe -PathType Leaf)) {
        throw 'Updated launcher is missing after installation.'
    }
    Update-Progress 'Restarting tes3np...' 80
    $launched = Start-Process -FilePath $newExe -ArgumentList @('--update-confirm', $Version, ('"' + $StateFile + '"')) -WorkingDirectory $InstallDir -PassThru
    Write-UpdaterLog("Updated launcher process started. PID=$($launched.Id)")
    Update-Progress 'Confirming successful startup...' 90

    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    while ([DateTime]::UtcNow -lt $deadline) {
        if (Test-LauncherConfirmation) {
            Remove-Item -LiteralPath $journal -Force
            try { Set-State 'SUCCESS' } catch { Write-UpdaterLog 'Could not record successful update state.' }
            Write-UpdaterLog 'SUCCESS | Updated launcher confirmed startup.'
            try { Update-Progress 'Update complete!' 100 } catch {}
            Start-Sleep -Milliseconds 700
            exit 0
        }
        if ($launched.HasExited) {
            Write-UpdaterLog("Updated launcher exited before startup completed. ExitCode=$($launched.ExitCode)")
            break
        }
        [Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 250
    }
    throw 'Updated launcher did not confirm successful startup in time.'
} catch {
    Write-UpdaterLog("ERROR | $($_.Exception.Message)")
    if (!$mayWriteState) {
        if ($RecoverOnly -and !$TestMode -and !$LocalBuild -and $ownsInstall) {
            [Windows.Forms.MessageBox]::Show(
                'TES3NP could not restore the previous version. Review launcher.log for details.',
                'tes3np Recovery') | Out-Null
        }
        throw
    }
    try {
        Update-Progress 'Update failed. Restoring your previous version...' 70
        try { Set-State 'ROLLING_BACK' } catch { Write-UpdaterLog 'Could not record rollback start.' }
        if ($backupCompleted -and (Test-Path -LiteralPath $rollback)) {
            Stop-LaunchedProcessForRollback $launched
            if ($installStarted) {
                Restore-Rollback $rollback $InstallDir $journal
                Remove-Item -LiteralPath $journal -Force
            }
            try { Set-State 'ROLLED_BACK' } catch { Write-UpdaterLog 'Could not record completed rollback state.' }
            Write-UpdaterLog 'Rollback completed.'
            Update-Progress 'Previous version restored. Restarting tes3np...' 95
            $oldExe = Join-Path $InstallDir 'tes3np.exe'
            if (-not $TestMode -and -not $LocalBuild -and (Test-Path -LiteralPath $oldExe -PathType Leaf)) {
                Start-Process -FilePath $oldExe -WorkingDirectory $InstallDir
                Start-Sleep -Milliseconds 700
            }
        } else {
            Set-State 'FAILED'
            Write-UpdaterLog 'Rollback backup was unavailable.'
        }
    } catch {
        Write-UpdaterLog("ROLLBACK ERROR | $($_.Exception.Message)")
        Set-State 'ROLLBACK_FAILED'
    }
    Write-Error 'TES3NP update failed. Review launcher.log for the cleaned error details.'
    exit 1
} finally {
    Close-ProgressWindow
    if ($ownsInstall) {
        if ($ownsRecoveryDirectory -and (Test-Path -LiteralPath $transaction -PathType Container) -and
            !(Test-Path -LiteralPath $journal)) {
            Remove-Item -LiteralPath $transaction -Recurse -Force -ErrorAction SilentlyContinue
        }
        $installLock.ReleaseMutex()
    }
    if ($installLock) { $installLock.Dispose() }
    if ($launched) { $launched.Dispose() }
    if ($managedRoot) {
        Remove-Item -LiteralPath (Join-Path $managedRoot 'staged') -Recurse -Force -ErrorAction SilentlyContinue
    }
}
