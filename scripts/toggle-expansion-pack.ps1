param([ValidateSet('Enable','Disable')][string]$Action,[string]$MorrowindFolder,[string]$ConfigFile,[string]$BackupFolder,[string]$ResultFile='')
$ErrorActionPreference='Stop'
# This result file is shown by the launcher when the toggle fails.
function CleanToggleError([string]$Message) {
 $safe=[regex]::Replace($Message,'(?i)\b(?:Password|Token|Secret|Authorization|Cookie|Api[-_]?Key|Account|User)\s*[:=][^|\r\n]*','')
 $safe=[regex]::Replace($safe,'(?i)\b(?:https?|wss?)://[^\s|]+','')
 $safe=[regex]::Replace($safe,'(?i)["''](?:[A-Z]:[\\/]|\\\\)[^"'']*["'']','')
 $safe=[regex]::Replace($safe,'(?i)\b[A-Z]:[\\/][^|;\r\n]+','')
 $safe=[regex]::Replace($safe,'(?i)\\\\[^|;\r\n]+','')
 $safe=[regex]::Replace($safe,'(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b','')
 $safe=[regex]::Replace($safe,'\b(?:\d{1,3}\.){3}\d{1,3}\b','')
 $safe=[regex]::Replace($safe,'\b\d{16,21}\b','')
 $user=[Environment]::UserName
 if($user -and $user.Length -ge 3) {
  $safe=[regex]::Replace($safe,'(?i)(?<![\p{L}\p{N}_])'+[regex]::Escape($user)+'(?![\p{L}\p{N}_])','')
 }
 $safe=[regex]::Replace($safe,'[\r\n]+',' ')
 $safe=[regex]::Replace($safe,'\s{2,}',' ').Trim()
 if(!$safe){return 'Expansion Pack toggle could not be completed.'}
 return $safe
}
# Match the importer's plain-ancestry and game-closed checks without
# changing its separate multi-file journal/recovery contract.
function AssertTogglePlain([string]$Path) {
 $cursor=[IO.Path]::GetFullPath($Path)
 while($cursor){
  try{$attributes=[IO.File]::GetAttributes($cursor)}
  catch [IO.FileNotFoundException]{$attributes=$null}
  catch [IO.DirectoryNotFoundException]{$attributes=$null}
  if($null -ne $attributes -and ($attributes -band [IO.FileAttributes]::ReparsePoint)){
   throw 'Linked files or folders cannot be used for an Expansion Pack toggle.'
  }
  $parent=[IO.Path]::GetDirectoryName($cursor)
  if(!$parent -or $parent -eq $cursor){break}
  $cursor=$parent
 }
}
function AssertToggleGameClosed {
 if(Get-Process -Name 'tes3mp','openmw','openmw-launcher' -ErrorAction SilentlyContinue){
  throw 'Close all game clients before changing the Expansion Pack.'
 }
}
function ToggleBytesHash([byte[]]$Bytes){
 $sha=[Security.Cryptography.SHA256]::Create()
 try{return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','')}
 finally{$sha.Dispose()}
}
function ToggleFileHash([string]$Path){
 AssertTogglePlain $Path
 $stream=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
 $sha=[Security.Cryptography.SHA256]::Create()
 try{return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','')}
 finally{$sha.Dispose();$stream.Dispose()}
}
function WriteToggleNewFile([string]$Path,[byte[]]$Bytes){
 AssertTogglePlain $Path
 $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
 try{$stream.Write($Bytes,0,$Bytes.Length);$stream.Flush($true)}
 finally{$stream.Dispose()}
}
function WriteToggleResult([string]$Message){
 if($ResultFile){WriteToggleNewFile $ResultFile ([Text.Encoding]::UTF8.GetBytes($Message))}
}
$committed=$false
$verified=$false
$temp=''
$tempHash=''
try{
 # Include preflight in the guarded section so errors always reach the launcher.
 AssertToggleGameClosed
 AssertTogglePlain $ConfigFile
 AssertTogglePlain $BackupFolder
 if($ResultFile){AssertTogglePlain $ResultFile}
 if([IO.Path]::GetFileName($ConfigFile) -ine 'openmw.cfg' -or !(Test-Path -LiteralPath $ConfigFile -PathType Leaf)){throw 'The active user openmw.cfg is missing.'}
 $stream=[IO.File]::Open($ConfigFile,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
 try{
  if($stream.Length -gt 4MB){throw 'The OpenMW configuration exceeds the safe toggle size limit.'}
  $memory=New-Object IO.MemoryStream
  try{$stream.CopyTo($memory);$originalBytes=$memory.ToArray()}
  finally{$memory.Dispose()}
 }finally{$stream.Dispose()}
 $originalHash=ToggleBytesHash $originalBytes
 $reader=[IO.StreamReader]::new([IO.MemoryStream]::new($originalBytes),[Text.UTF8Encoding]::new($false,$true),$true)
 try{$old=$reader.ReadToEnd()}finally{$reader.Dispose()}
 if($old -match '(?m)^\s*config\s*='){throw 'Nested OpenMW configurations are not supported by this toggle.'}
 $pattern='^\s*content\s*=\s*"?NP Expansion Pack\.esp"?\s*$'
 $lines=@($old -split '\r?\n' | Where-Object {$_ -notmatch $pattern})
 if($Action -eq 'Enable'){
  $data=Join-Path $MorrowindFolder 'Data Files'
  foreach($master in @('Morrowind.esm','Tribunal.esm','Bloodmoon.esm')){if(!(Test-Path (Join-Path $data $master))){throw ('Missing game master: '+$master)}}
  # Pack contents may be in the base game or a separately configured OpenMW
  # data directory. This action edits load order only; it never copies assets.
  $candidateFolders=@($data)
  foreach ($line in $lines) {
   if ($line -match '^\s*data\s*=\s*(.+?)\s*$') {
    $configured = $matches[1].Trim().Trim('"')
    if ($configured -and [IO.Path]::IsPathRooted($configured)) {
     $candidateFolders += $configured
    }
   }
  }
  $foundInstalled = $false
  foreach ($folder in $candidateFolders) {
   try {
    $esp = Join-Path $folder 'NP Expansion Pack.esp'
    if ((Test-Path -LiteralPath $esp -PathType Leaf) -and
        (Get-Item -LiteralPath $esp).Length -gt 0) {
     $foundInstalled = $true
     break
    }
   } catch {}
  }
  if (!$foundInstalled) {
   throw 'NP Expansion Pack is not installed in the configured OpenMW data folders. Download it from official Discord and import it first.'
  }
  $existsData=$false
  foreach($line in $lines){
   if($line -match '^\s*data\s*=\s*(.+?)\s*$'){
    $v=$matches[1].Trim('"').Replace('/','\')
    try{if([IO.Path]::GetFullPath($v).TrimEnd('\') -ieq [IO.Path]::GetFullPath($data).TrimEnd('\')){$existsData=$true}}catch{}
   }
  }
  if(!$existsData){$lines+=('data="'+$data.Replace('\','/')+'"')}
  $lines+='content=NP Expansion Pack.esp'
 }
 [IO.Directory]::CreateDirectory($BackupFolder)|Out-Null
 AssertTogglePlain $BackupFolder
 $backup=Join-Path $BackupFolder ('openmw-'+[datetime]::UtcNow.ToString('yyyyMMddHHmmssfff')+'.cfg')
 # Preserve a separately verified, write-once backup of the original bytes.
 WriteToggleNewFile $backup $originalBytes
 if((ToggleFileHash $backup) -cne $originalHash){throw 'Expansion toggle backup verification failed.'}
 $new=($lines -join [Environment]::NewLine).TrimEnd()+[Environment]::NewLine
 $replacementBytes=[Text.UTF8Encoding]::new($false).GetBytes($new)
 $temp=$ConfigFile+'.tes3np-'+[Guid]::NewGuid().ToString('N')+'.tmp'
 WriteToggleNewFile $temp $replacementBytes
 $tempHash=ToggleBytesHash $replacementBytes
 # All checks are repeated immediately before the one-file atomic commit.
 # No guarantee against a noncooperating external writer at the OS boundary.
 if((ToggleFileHash $temp) -cne $tempHash -or (ToggleFileHash $backup) -cne $originalHash){
  throw 'Expansion toggle staging or backup changed.'
 }
 if((ToggleFileHash $ConfigFile) -cne $originalHash){
  throw 'The OpenMW configuration changed while TES3NP was preparing the toggle. Try again.'
 }
 AssertToggleGameClosed
 [IO.File]::Replace($temp,$ConfigFile,[NullString]::Value)
 $committed=$true
 if((ToggleFileHash $ConfigFile) -cne $tempHash -or (ToggleFileHash $backup) -cne $originalHash){
  throw 'Configuration was replaced but final verification failed.'
 }
 $verified=$true
 # Once verified, a status file failure cannot turn a committed change into
 # a claimed rollback or cause a second mutation.
 try{WriteToggleResult ('Expansion Pack '+$Action+' complete.')}catch{}
 exit 0
}catch{
 if($verified){exit 0}
 $message=CleanToggleError $_.Exception.Message
 if($committed){$message='Configuration replacement occurred, but verification failed. '+$message}
 try{WriteToggleResult $message}catch{}
 exit 1
}finally{
 if($tempHash -and [IO.File]::Exists($temp)){
  try{
   if((ToggleFileHash $temp) -ceq $tempHash){[IO.File]::Delete($temp)}
  }catch{}
 }
}
