<#
.SYNOPSIS
  NEPEGNIK VERSION - manages a marked block of "IP substitution" entries in the Windows hosts file.

.DESCRIPTION
  Downloads public hosts lists (lists\hosts-sources.txt), validates every entry and writes the result
  into a clearly marked block of the system hosts file. Nothing outside the block is ever modified.

  Safety rules applied to every entry:
    - HTTPS sources only, response size is capped
    - IPv4 only; private, loopback, link-local, multicast and 0.0.0.0 addresses are rejected
    - host names must be syntactically valid (no wildcards)
    - domains from lists\hosts-exclude.txt, lists\list-exclude.txt, lists\list-exclude-user.txt
      (banks, government, Microsoft, ...) and the sources' own hosts are never redirected
    - names already defined by the user outside the block are left alone (user entries win)
    - only domains listed in lists\hosts-scope.txt are substituted (an empty scope file removes this limit)
    - if no source is reachable, the current block is kept untouched
    - the hosts file is backed up to utils\hosts-backups before every change

.PARAMETER Mode
  update (default) | remove | status

.PARAMETER Quiet
  Print warnings and a single summary line only (used when a strategy starts).

.PARAMETER Force
  Ignore the update interval and refresh right now.

.LINK
  https://github.com/Flowseal/zapret-discord-youtube
#>
[CmdletBinding()]
param(
  [ValidateSet('update', 'remove', 'status')]
  [string]$Mode = 'update',
  [switch]$Quiet,
  [switch]$Force
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Write-Log {
  param(
    [string]$Message,
    [ValidateSet('Info', 'Warn', 'Error', 'Summary')]
    [string]$Level = 'Info'
  )
  # Info is hidden in quiet mode; everything else is always shown.
  if ($Level -eq 'Info' -and $script:Quiet) { return }
  $color = switch ($Level) {
    'Warn' { 'Yellow' }
    'Error' { 'Red' }
    'Summary' { 'Green' }
    default { 'Gray' }
  }
  Write-Host "[NEPEGNIK hosts] $Message" -ForegroundColor $color
}

function New-HostsConfig {
  [OutputType([hashtable])]
  param([string]$UtilsDir)
  $lists = Join-Path (Split-Path -Parent $UtilsDir) 'lists'
  return @{
    BlockBegin   = '# >>> NEPEGNIK VERSION hosts block (managed automatically, do not edit inside) >>>'
    BlockEnd     = '# <<< NEPEGNIK VERSION hosts block <<<'
    HostsFile    = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    SourcesFile  = Join-Path $lists 'hosts-sources.txt'
    ScopeFile    = Join-Path $lists 'hosts-scope.txt'
    ExcludeFiles = @(
      (Join-Path $lists 'hosts-exclude.txt'),
      (Join-Path $lists 'list-exclude.txt'),
      (Join-Path $lists 'list-exclude-user.txt')
    )
    StateFile    = Join-Path $UtilsDir 'nepegnik-hosts.state'
    BackupDir    = Join-Path $UtilsDir 'hosts-backups'
    BackupsKeep  = 10
    TtlHours     = 12
    MaxBytes     = [long]5242880
    MaxEntries   = 2000
    TimeoutMs    = 12000
  }
}

function Test-Admin {
  [OutputType([bool])]
  param()
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = New-Object Security.Principal.WindowsPrincipal($identity)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Enable-Tls12 {
  # 3072 = Tls12; the numeric form also works on .NET versions without the enum member.
  try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
  } catch {
    Write-Log 'could not enable TLS 1.2 explicitly, using system defaults' 'Warn'
  }
}

function Get-Latin1 {
  # ISO-8859-1 maps bytes 1:1, so non-ASCII content of the user's hosts file survives a read/write round trip.
  return [System.Text.Encoding]::GetEncoding(28591)
}

function Read-ListFile {
  [OutputType([string[]])]
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return @() }
  $result = New-Object 'System.Collections.Generic.List[string]'
  foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
    $text = $line.Trim()
    if ($text.Length -gt 0 -and -not $text.StartsWith('#')) { $result.Add($text) }
  }
  return $result.ToArray()
}

function Test-PublicIPv4 {
  [OutputType([bool])]
  param([string]$Address)
  if ($Address -notmatch '^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$') { return $false }
  $octets = @($Address.Split('.') | ForEach-Object { [int]$_ })
  foreach ($octet in $octets) {
    if ($octet -gt 255) { return $false }
  }
  $a = $octets[0]
  $b = $octets[1]
  if ($a -eq 0 -or $a -eq 10 -or $a -eq 127 -or $a -ge 224) { return $false }
  if ($a -eq 169 -and $b -eq 254) { return $false }
  if ($a -eq 172 -and $b -ge 16 -and $b -le 31) { return $false }
  if ($a -eq 192 -and $b -eq 168) { return $false }
  if ($a -eq 100 -and $b -ge 64 -and $b -le 127) { return $false }
  return $true
}

function Test-HostName {
  [OutputType([bool])]
  param([string]$Name)
  if ($Name.Length -gt 253) { return $false }
  return [bool]($Name -match '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+([a-z]{2,63}|xn--[a-z0-9-]{1,59})$')
}

function New-ProtectedSet {
  param([string[]]$ExcludeFiles, [string[]]$SourceUrls)
  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($file in $ExcludeFiles) {
    foreach ($entry in @(Read-ListFile $file)) {
      $domain = $entry.ToLowerInvariant().TrimStart('^')
      if ($domain.Length -gt 0) { [void]$set.Add($domain) }
    }
  }
  foreach ($url in $SourceUrls) {
    [void]$set.Add(([System.Uri]$url).Host.ToLowerInvariant())
  }
  foreach ($domain in @('localhost', 'github.com', 'githubusercontent.com')) {
    [void]$set.Add($domain)
  }
  # The unary comma stops PowerShell from unrolling the set into the pipeline.
  return ,$set
}

function Test-Protected {
  [OutputType([bool])]
  param($Set, [string]$HostName)
  # Walk up the parent domains (a.b.com -> b.com -> com) so subdomains of a protected domain are covered.
  $name = $HostName
  while ($true) {
    if ($Set.Contains($name)) { return $true }
    $dot = $name.IndexOf('.')
    if ($dot -lt 0) { return $false }
    $name = $name.Substring($dot + 1)
  }
}

function New-ScopeSet {
  param([string]$ScopeFile)
  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($entry in @(Read-ListFile $ScopeFile)) {
    $domain = $entry.ToLowerInvariant().TrimStart('^')
    if ($domain.Length -gt 0) { [void]$set.Add($domain) }
  }
  return ,$set
}

function Test-InScope {
  [OutputType([bool])]
  param($Set, [string]$HostName)
  # An empty scope means no restriction. Otherwise the same parent-domain walk as for the protected list applies.
  if ($Set.Count -eq 0) { return $true }
  return (Test-Protected $Set $HostName)
}

function ConvertFrom-HostsText {
  param([string]$Text, $ProtectedSet, $ScopeSet)
  $entries = New-Object 'System.Collections.Generic.List[object]'
  foreach ($raw in ($Text -split "`r?`n")) {
    $line = $raw
    $hash = $line.IndexOf('#')
    if ($hash -ge 0) { $line = $line.Substring(0, $hash) }
    $line = $line.Trim()
    if ($line.Length -eq 0 -or $line.Length -gt 2000) { continue }
    $parts = @($line -split '\s+')
    if ($parts.Count -lt 2) { continue }
    if (-not (Test-PublicIPv4 $parts[0])) { continue }
    for ($i = 1; $i -lt $parts.Count; $i++) {
      $name = $parts[$i].ToLowerInvariant()
      if ((Test-HostName $name) -and -not (Test-Protected $ProtectedSet $name) -and (Test-InScope $ScopeSet $name)) {
        $entries.Add([pscustomobject]@{ Ip = $parts[0]; Name = $name })
      }
    }
  }
  return ,$entries
}

function Get-RemoteText {
  [OutputType([string])]
  param([string]$Url, [int]$TimeoutMs, [long]$MaxBytes)
  $request = [System.Net.HttpWebRequest]::Create($Url)
  $request.Timeout = $TimeoutMs
  $request.ReadWriteTimeout = $TimeoutMs
  $request.UserAgent = 'NEPEGNIK-VERSION-hosts/1.0 (+https://github.com/Flowseal/zapret-discord-youtube)'
  $response = $request.GetResponse()
  try {
    if ($response.ResponseUri.Scheme -ne 'https') { throw 'redirected to a non-HTTPS address' }
    $stream = $response.GetResponseStream()
    $buffer = New-Object byte[] 65536
    $memory = New-Object System.IO.MemoryStream
    while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
      $memory.Write($buffer, 0, $read)
      if ($memory.Length -gt $MaxBytes) { throw 'response is larger than the allowed limit' }
    }
    return [System.Text.Encoding]::UTF8.GetString($memory.ToArray())
  } finally {
    $response.Close()
  }
}

function Read-HostsFile {
  param([string]$Path)
  $text = (Get-Latin1).GetString([System.IO.File]::ReadAllBytes($Path))
  # Keep the file's own line ending so unrelated lines are not rewritten.
  $eol = "`r`n"
  if (-not $text.Contains("`r`n") -and $text.Contains("`n")) { $eol = "`n" }
  return [pscustomobject]@{
    Text  = $text
    Eol   = $eol
    Lines = @($text -split "`r?`n")
  }
}

function Split-HostsBlock {
  param([string[]]$Lines, [string]$Begin, [string]$End)
  $outside = New-Object 'System.Collections.Generic.List[string]'
  $inside = New-Object 'System.Collections.Generic.List[string]'
  $state = 'before'
  foreach ($line in $Lines) {
    $trimmed = $line.Trim()
    if ($state -eq 'before' -and $trimmed -eq $Begin) {
      $state = 'inside'
      continue
    }
    if ($state -eq 'inside') {
      if ($trimmed -eq $End) { $state = 'after' } else { $inside.Add($line) }
      continue
    }
    $outside.Add($line)
  }
  return [pscustomobject]@{
    Outside   = $outside.ToArray()
    Inside    = $inside.ToArray()
    HasBlock  = ($state -ne 'before')
    Malformed = ($state -eq 'inside')
  }
}

function Get-DefinedNames {
  param([string[]]$Lines)
  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($line in $Lines) {
    $text = $line
    $hash = $text.IndexOf('#')
    if ($hash -ge 0) { $text = $text.Substring(0, $hash) }
    $parts = @($text.Trim() -split '\s+')
    for ($i = 1; $i -lt $parts.Count; $i++) {
      [void]$set.Add($parts[$i].ToLowerInvariant())
    }
  }
  return ,$set
}

function Build-HostsText {
  [OutputType([string])]
  param([string[]]$Outside, [string[]]$BlockLines, [string]$Eol)
  $end = $Outside.Count
  while ($end -gt 0 -and $Outside[$end - 1].Trim().Length -eq 0) { $end-- }
  $result = New-Object 'System.Collections.Generic.List[string]'
  for ($i = 0; $i -lt $end; $i++) { $result.Add($Outside[$i]) }
  if ($BlockLines.Count -gt 0) {
    $result.Add('')
    $result.AddRange($BlockLines)
  }
  return ([string]::Join($Eol, $result.ToArray()) + $Eol)
}

function Backup-HostsFile {
  param([string]$HostsFile, [string]$BackupDir, [int]$Keep)
  if (-not (Test-Path -LiteralPath $BackupDir)) {
    [void](New-Item -ItemType Directory -Path $BackupDir -Force)
  }
  $stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss')
  Copy-Item -LiteralPath $HostsFile -Destination (Join-Path $BackupDir "hosts.$stamp.bak") -Force
  $stale = @(Get-ChildItem -LiteralPath $BackupDir -Filter 'hosts.*.bak' | Sort-Object Name -Descending | Select-Object -Skip $Keep)
  foreach ($file in $stale) { Remove-Item -LiteralPath $file.FullName -Force }
}

function Save-HostsText {
  param([string]$Path, [string]$Text)
  $bytes = (Get-Latin1).GetBytes($Text)
  # Antivirus or the DNS client can hold the file for a moment, so retry a few times.
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    try {
      [System.IO.File]::WriteAllBytes($Path, $bytes)
      return
    } catch {
      if ($attempt -eq 3) { throw }
      Start-Sleep -Seconds 1
    }
  }
}

function Clear-DnsCache {
  try { & ipconfig.exe /flushdns | Out-Null } catch { Write-Log 'could not flush the DNS cache' 'Warn' }
}

function Get-LastUpdateTicks {
  [OutputType([long])]
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return [long]0 }
  try { return [long]([System.IO.File]::ReadAllText($Path).Trim()) } catch { return [long]0 }
}

function Invoke-Status {
  [OutputType([int])]
  param([hashtable]$Cfg)
  $hosts = Read-HostsFile $Cfg.HostsFile
  $parts = Split-HostsBlock $hosts.Lines $Cfg.BlockBegin $Cfg.BlockEnd
  $count = @($parts.Inside | Where-Object { $_.Trim().Length -gt 0 -and -not $_.Trim().StartsWith('#') }).Count
  $ticks = Get-LastUpdateTicks $Cfg.StateFile
  Write-Log "administrator rights: $(Test-Admin)" 'Summary'
  Write-Log "block present: $($parts.HasBlock), entries: $count" 'Summary'
  if ($ticks -gt 0) {
    $when = (New-Object DateTime($ticks, [DateTimeKind]::Utc)).ToLocalTime()
    Write-Log "last update: $($when.ToString('yyyy-MM-dd HH:mm'))" 'Summary'
  }
  foreach ($url in @(Read-ListFile $Cfg.SourcesFile)) { Write-Log "source: $url" 'Summary' }
  return 0
}

function Invoke-Remove {
  [OutputType([int])]
  param([hashtable]$Cfg)
  if (-not (Test-Admin)) {
    Write-Log 'administrator rights are required to edit the hosts file' 'Warn'
    return 1
  }
  $hosts = Read-HostsFile $Cfg.HostsFile
  $parts = Split-HostsBlock $hosts.Lines $Cfg.BlockBegin $Cfg.BlockEnd
  if ($parts.Malformed) {
    Write-Log 'the NEPEGNIK block in hosts has no end marker, please fix the file manually' 'Error'
    return 2
  }
  if (-not $parts.HasBlock) {
    Write-Log 'nothing to remove, the NEPEGNIK block is not present' 'Summary'
    return 0
  }
  Backup-HostsFile $Cfg.HostsFile $Cfg.BackupDir $Cfg.BackupsKeep
  Save-HostsText $Cfg.HostsFile (Build-HostsText $parts.Outside @() $hosts.Eol)
  Clear-DnsCache
  if (Test-Path -LiteralPath $Cfg.StateFile) { Remove-Item -LiteralPath $Cfg.StateFile -Force }
  Write-Log 'the NEPEGNIK block was removed from hosts' 'Summary'
  return 0
}

function Invoke-Update {
  [OutputType([int])]
  param([hashtable]$Cfg, [bool]$ForceUpdate)
  if (-not (Test-Admin)) {
    Write-Log 'skipped: administrator rights are required to edit the hosts file' 'Warn'
    return 1
  }
  if ((Get-Item -LiteralPath $Cfg.HostsFile).IsReadOnly) {
    Write-Log 'skipped: the hosts file is read-only' 'Warn'
    return 2
  }

  $hosts = Read-HostsFile $Cfg.HostsFile
  $parts = Split-HostsBlock $hosts.Lines $Cfg.BlockBegin $Cfg.BlockEnd
  if ($parts.Malformed) {
    Write-Log 'the NEPEGNIK block in hosts has no end marker, please fix the file manually' 'Error'
    return 2
  }

  if (-not $ForceUpdate -and $parts.HasBlock) {
    $age = [DateTime]::UtcNow.Ticks - (Get-LastUpdateTicks $Cfg.StateFile)
    if ($age -ge 0 -and $age -lt ([TimeSpan]::FromHours($Cfg.TtlHours)).Ticks) {
      Write-Log "hosts block is fresh (updated less than $($Cfg.TtlHours) h ago)"
      return 0
    }
  }

  $urls = @(Read-ListFile $Cfg.SourcesFile | Where-Object { $_ -match '^https://' })
  if ($urls.Count -eq 0) {
    Write-Log "no HTTPS sources found in $($Cfg.SourcesFile)" 'Warn'
    return 2
  }

  $protected = New-ProtectedSet $Cfg.ExcludeFiles $urls
  $scope = New-ScopeSet $Cfg.ScopeFile
  Write-Log "scope: $($scope.Count) domains (0 = no limit)"
  $userNames = Get-DefinedNames $parts.Outside
  $seen = New-Object 'System.Collections.Generic.HashSet[string]'
  $blockLines = New-Object 'System.Collections.Generic.List[string]'
  $blockLines.Add($Cfg.BlockBegin)
  $total = 0
  $okSources = 0

  foreach ($url in $urls) {
    try {
      $text = Get-RemoteText $url $Cfg.TimeoutMs $Cfg.MaxBytes
      $accepted = New-Object 'System.Collections.Generic.List[string]'
      foreach ($entry in (ConvertFrom-HostsText $text $protected $scope)) {
        if ($total + $accepted.Count -ge $Cfg.MaxEntries) { break }
        if ($userNames.Contains($entry.Name)) { continue }
        if (-not $seen.Add($entry.Name)) { continue }
        $accepted.Add("$($entry.Ip) $($entry.Name)")
      }
      $okSources++
      $total += $accepted.Count
      $blockLines.Add("# source: $url ($($accepted.Count) entries)")
      $blockLines.AddRange($accepted)
      Write-Log "$($accepted.Count) entries from $url"
    } catch {
      Write-Log "source skipped ($url): $($_.Exception.Message)" 'Warn'
    }
  }

  if ($okSources -eq 0 -or $total -eq 0) {
    Write-Log 'no usable data received, the hosts file was left untouched' 'Warn'
    return 2
  }
  $blockLines.Add($Cfg.BlockEnd)

  $newText = Build-HostsText $parts.Outside $blockLines.ToArray() $hosts.Eol
  if ($newText -ceq $hosts.Text) {
    Write-Log "hosts block is already up to date ($total entries)" 'Summary'
  } else {
    Backup-HostsFile $Cfg.HostsFile $Cfg.BackupDir $Cfg.BackupsKeep
    Save-HostsText $Cfg.HostsFile $newText
    Clear-DnsCache
    Write-Log "hosts updated: $total entries from $okSources source(s)" 'Summary'
  }
  [System.IO.File]::WriteAllText($Cfg.StateFile, [DateTime]::UtcNow.Ticks.ToString())
  return 0
}

function Invoke-Main {
  [OutputType([int])]
  param([string]$RunMode, [bool]$ForceUpdate, [string]$UtilsDir)
  $cfg = New-HostsConfig -UtilsDir $UtilsDir
  Enable-Tls12
  switch ($RunMode) {
    'status' { return (Invoke-Status $cfg) }
    'remove' { return (Invoke-Remove $cfg) }
    default { return (Invoke-Update $cfg $ForceUpdate) }
  }
}

try {
  if ($PSVersionTable.PSVersion.Major -lt 3) {
    Write-Log 'PowerShell 3.0 or newer is required, hosts step skipped' 'Warn'
    exit 0
  }
  # Select-Object -Last 1 guards against stray pipeline output ahead of the exit code.
  $exitCode = [int](@(Invoke-Main -RunMode $Mode -ForceUpdate $Force.IsPresent -UtilsDir $PSScriptRoot) | Select-Object -Last 1)
  exit $exitCode
} catch {
  Write-Log "failed: $($_.Exception.Message)" 'Error'
  exit 2
}
