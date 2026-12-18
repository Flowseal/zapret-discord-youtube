param([ValidateSet('current','loaded','all')][string]$Mode = 'current')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$lists = Join-Path $root 'lists'
$flag = Join-Path $PSScriptRoot 'loaded_apps.enabled'
$base = Join-Path $lists 'list-app-general.txt'
$user = Join-Path $lists 'list-app-general-user.txt'
$exclude = Join-Path $lists 'list-app-exclude-user.txt'
$utf8 = New-Object Text.UTF8Encoding($false, $true)

function Read-Apps($path) {
    foreach ($line in [IO.File]::ReadAllLines($path, $utf8)) {
        $name = $line.Trim()
        if (!$name -or $name.StartsWith('#')) { continue }
        if ($name -notmatch '^[^\\/:*?"<>|\x00-\x1f]+\.exe$') {
            throw "Invalid entry in ${path}: $name. Use one executable name per line."
        }
        $name
    }
}

function Resolve-Copies($path) {
    $backup = "$path.backup"
    if (![IO.File]::Exists($backup)) { return }
    if (![IO.File]::Exists($path)) {
        [IO.File]::Move($backup, $path)
        return
    }
    # An update can supply a fresh base list alongside the inactive version.
    # Keep the distribution's list, but combine entries from both user copies.
    $previous = "$path.previous-$([guid]::NewGuid().ToString('N'))"
    $active = [IO.File]::ReadAllText($path, $utf8)
    $saved = [IO.File]::ReadAllText($backup, $utf8)
    if ($active -ceq $saved) {
        [IO.File]::Delete($backup)
        return
    }
    if ($path -ne $base) {
        $names = @(Read-Apps $path)
        $missing = @(Read-Apps $backup | Where-Object { $_ -notin $names } | Select-Object -Unique)
        if ($missing.Count) {
            $temp = "$path.$([guid]::NewGuid().ToString('N')).tmp"
            try {
                [IO.File]::WriteAllText($temp, ($active + "`r`n" + ($missing -join "`r`n") + "`r`n"), $utf8)
                [IO.File]::Replace($temp, $path, [System.Management.Automation.Language.NullString]::Value)
            } finally {
                if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
            }
        }
    } elseif (!(Read-Apps $path)) {
        throw "Empty base list: $path. Check the backup before switching."
    }
    [IO.File]::Move($backup, $previous)
    [Console]::Error.WriteLine("Previous copy saved: $previous")
}

function Ensure-UserFile($path) {
    if (![IO.File]::Exists($path)) {
        [IO.File]::Open($path, 'CreateNew', 'Write').Dispose()
    }
}

try {
    $loaded = if ($Mode -eq 'current') { [IO.File]::Exists($flag) } else { $Mode -eq 'loaded' }
    Resolve-Copies $exclude
    Ensure-UserFile $exclude
    $excluded = @(Read-Apps $exclude)

    # An installed service keeps its original command until reinstalled.
    # Never move files out from under that command, even when it is stopped.
    $key = 'HKLM:\SYSTEM\CurrentControlSet\Services\zapret'
    $image = if (Test-Path -LiteralPath $key) { (Get-ItemProperty -LiteralPath $key -Name ImagePath).ImagePath }
    $keepActive = $loaded -or ($image -match 'list-app-general(-user)?\.txt')
    if ($keepActive) {
        Resolve-Copies $base
        Resolve-Copies $user
        if (![IO.File]::Exists($base) -or !(Read-Apps $base)) {
            throw "Missing or empty base list: $base. Restore it before using Loaded apps."
        }
        Ensure-UserFile $user
        $null = Read-Apps $user
    } else {
        foreach ($path in $base,$user) {
            if (![IO.File]::Exists($path)) { continue }
            Resolve-Copies $path
            [IO.File]::Move($path, "$path.backup")
        }
    }

    if ($Mode -eq 'loaded') { Ensure-UserFile $flag }
    if ($Mode -eq 'all') { [IO.File]::Delete($flag) }
    if ($image -and (($loaded -ne ($image -match 'list-app-general\.txt')) -or
        (($loaded -or $excluded.Count -gt 0) -ne ($image -match '--name=AppUnknown\b')))) {
        [Console]::Error.WriteLine('Installed service uses different filters. Reinstall via option 1.')
    }
    # Only this explicit result permits running without process filters.
    if (!$loaded -and !$excluded.Count) { exit 10 }
    exit 0
} catch {
    [Console]::Error.WriteLine("App Filter: $($_.Exception.Message)")
    exit 1
}
