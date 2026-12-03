param(
    [Parameter(Mandatory)]
    [ValidateSet('Menu', 'Launch', 'InstallService')]
    [string]$Action,
    [string]$Strategy
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$selectionPath = Join-Path $PSScriptRoot 'app-filter.selected'
$disabledFlag = Join-Path $PSScriptRoot 'app-filter.disabled'

function Get-SelectedApplications {
    if (Test-Path -LiteralPath $selectionPath) {
        [IO.File]::ReadAllLines($selectionPath) | Where-Object { $_ -and [IO.File]::Exists($_) }
    }
}

function Save-Selection([string[]]$paths) {
    $pending = "$selectionPath.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllLines($pending, @($paths | Sort-Object -Unique), [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($selectionPath)) {
            [IO.File]::Replace($pending, $selectionPath, [NullString]::Value)
        } else {
            [IO.File]::Move($pending, $selectionPath)
        }
    } finally {
        [IO.File]::Delete($pending)
    }
}

function Add-Application($items, [string]$name, [string]$path, [string]$source) {
    $path = [Environment]::ExpandEnvironmentVariables($path.Trim('"'))
    if ($path -notlike '*.exe' -or ![IO.File]::Exists($path) -or $items.ContainsKey($path)) { return }
    $items[$path] = [pscustomobject]@{ Application = $name; Executable = $path; Source = $source }
}

function Get-SteamApplications($items) {
    $steam = foreach ($key in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
        $settings = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        if ($settings.InstallPath) { $settings.InstallPath }
        if ($settings.SteamPath) { $settings.SteamPath }
    }
    $libraries = foreach ($directory in ($steam | Sort-Object -Unique)) {
        $directory
        $file = Join-Path $directory 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $file) {
            foreach ($line in (Get-Content -LiteralPath $file -Encoding UTF8)) {
                if ($line -match '^\s*"path"\s+"(.+)"') { $Matches[1].Replace('\\', '\') }
            }
        }
    }
    foreach ($directory in ($libraries | Sort-Object -Unique)) {
        $steamApps = Join-Path $directory 'steamapps'
        foreach ($manifest in (Get-ChildItem -LiteralPath $steamApps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)) {
            $data = Get-Content -Raw -LiteralPath $manifest.FullName -Encoding UTF8
            if ($data -notmatch '(?m)^\s*"name"\s+"([^"]+)"') { continue }
            $name = $Matches[1]
            if ($data -notmatch '(?m)^\s*"installdir"\s+"([^"]+)"') { continue }
            $folder = Join-Path (Join-Path $steamApps 'common') $Matches[1]
            Get-ChildItem -LiteralPath $folder -Filter '*.exe' -File -Recurse -Depth 3 -ErrorAction SilentlyContinue |
                ForEach-Object { Add-Application $items "$name / $($_.Name)" $_.FullName 'Steam' }
        }
    }
}

function Get-Applications {
    $items = @{}
    foreach ($path in (Get-SelectedApplications)) {
        Add-Application $items ([IO.Path]::GetFileNameWithoutExtension($path)) $path 'Selected'
    }

    $shell = New-Object -ComObject WScript.Shell
    foreach ($folder in @('Programs', 'CommonPrograms', 'DesktopDirectory', 'CommonDesktopDirectory')) {
        $directory = [Environment]::GetFolderPath($folder)
        if (!$directory) { continue }
        foreach ($link in (Get-ChildItem -LiteralPath $directory -Filter '*.lnk' -File -Recurse -ErrorAction SilentlyContinue)) {
            try { $target = $shell.CreateShortcut($link.FullName).TargetPath } catch { continue }
            if ($target) { Add-Application $items $link.BaseName $target 'Shortcut' }
        }
    }

    foreach ($registryRoot in @('HKCU:\Software', 'HKLM:\SOFTWARE', 'HKLM:\SOFTWARE\WOW6432Node')) {
        $registered = Join-Path $registryRoot 'Microsoft\Windows\CurrentVersion\App Paths'
        foreach ($key in (Get-ChildItem -LiteralPath $registered -ErrorAction SilentlyContinue)) {
            $path = $key.GetValue('')
            if ($path -is [string]) { Add-Application $items $key.PSChildName $path 'Windows' }
        }
    }

    Get-SteamApplications $items
    foreach ($process in (Get-Process -ErrorAction SilentlyContinue)) {
        if ($process.Path) { Add-Application $items $process.ProcessName $process.Path 'Running' }
    }
    $items.Values | Sort-Object Application, Executable
}

function Select-Applications([string[]]$current) {
    $apps = @(Get-Applications)
    $selected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($path in $current) { [void]$selected.Add($path) }
    $visibleApps = $apps
    $pageSize = 12
    $start = 0
    $message = $null

    while ($true) {
        Clear-Host
        $end = [Math]::Min($start + $pageSize, $visibleApps.Count)
        Write-Host "`nApplications ($($selected.Count) selected)"
        if ($visibleApps.Count) {
            Write-Host "Showing $($start + 1)-$end of $($visibleApps.Count)"
            for ($i = $start; $i -lt $end; $i++) {
                $app = $visibleApps[$i]
                $mark = if ($selected.Contains($app.Executable)) { 'x' } else { ' ' }
                Write-Host ('  {0}. [{1}] {2}  {3}' -f ($i + 1), $mark, $app.Application, $app.Executable)
            }
        } else {
            Write-Host 'No matching applications.'
        }
        Write-Host 'Enter numbers to toggle (e.g. 1,3), /name to search, / to reset, N/P for next/previous page.'
        Write-Host 'S. Save selection    0. Back without saving'
        if ($message) { Write-Host $message }
        $message = $null
        $answer = Read-Host 'Choose an option'
        if ($null -eq $answer) { return $false }
        $answer = $answer.Trim()

        if ($answer -eq '0') { return $false }
        if ($answer -eq 's') {
            Save-Selection @($selected)
            return $true
        }
        if ($answer -eq 'n') {
            if ($end -lt $visibleApps.Count) { $start = $end }
        } elseif ($answer -eq 'p') {
            $start = [Math]::Max(0, $start - $pageSize)
        } elseif ($answer.StartsWith('/')) {
            $query = '*' + [WildcardPattern]::Escape($answer.Substring(1).Trim()) + '*'
            $visibleApps = @($apps | Where-Object { $_.Application -like $query -or $_.Executable -like $query })
            $start = 0
        } elseif ($answer) {
            $numbers = $answer -split '\s*,\s*'
            $invalid = @($numbers | Where-Object { $_ -notmatch '^[0-9]{1,9}$' -or [int]$_ -le $start -or [int]$_ -gt $end })
            if ($invalid.Count) {
                $message = 'Enter the numbers displayed on this page.'
                continue
            }
            foreach ($number in ($numbers | ForEach-Object { [int]$_ } | Sort-Object -Unique)) {
                $path = $visibleApps[$number - 1].Executable
                if (!$selected.Add($path)) { [void]$selected.Remove($path) }
            }
        }
    }
}

function Add-Executable([string[]]$current) {
    $message = $null
    while ($true) {
        Clear-Host
        if ($message) { Write-Host $message }
        $message = $null
        $answer = Read-Host 'Enter the path to an .exe, or 0 to go back'
        if ($null -eq $answer -or $answer.Trim() -eq '0') { return $false }
        $path = [Environment]::ExpandEnvironmentVariables($answer.Trim().Trim('"'))
        if (!$path) { continue }
        $file = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($file -is [IO.FileInfo] -and $file.Extension -eq '.exe') {
            Save-Selection ($current + $file.FullName)
            return $true
        }
        $message = 'File not found. Enter the path to an existing .exe.'
    }
}

function Edit-Selection {
    $message = $null
    while ($true) {
        Clear-Host
        $current = @(Get-SelectedApplications)
        $disabled = [IO.File]::Exists($disabledFlag)
        $status = if ($disabled) { 'disabled' } else { 'enabled' }
        $toggle = if ($disabled) { 'Enable' } else { 'Disable' }
        Write-Host "`nApplication Filter [$status]"
        if ($disabled) { Write-Host 'IPSet and Game Filter are paused. The selection is saved.' }
        Write-Host 'Selected applications:'
        if ($current) { $current | ForEach-Object { Write-Host "  $_" } } else { Write-Host '  (none)' }
        Write-Host '  1. Select from installed or running applications'
        Write-Host '  2. Enter an executable path'
        Write-Host '  3. Clear the selection'
        Write-Host "  4. $toggle application filter"
        Write-Host '  0. Back to main menu'

        if ($message) { Write-Host $message }
        $message = $null
        $answer = Read-Host 'Choose an option (0-4)'
        if ($null -eq $answer) { return }
        $changed = $false
        switch ($answer.Trim()) {
            '0' { return }
            '1' { $changed = Select-Applications $current }
            '2' { $changed = Add-Executable $current }
            '3' { Save-Selection @(); $changed = $true }
            '4' {
                if ($disabled) { [IO.File]::Delete($disabledFlag) }
                else { [IO.File]::WriteAllText($disabledFlag, '') }
                $changed = $true
            }
        }
        if ($changed) {
            $message = 'Saved. Restart a running general profile. If using the Windows service, reinstall the profile through Install Service.'
        }
    }
}

function Get-LaunchSettings {
    $bin = Join-Path $root 'bin'
    $lists = (Join-Path $root 'lists') + '\'
    $lua = (Join-Path $root 'lua') + '\'
    $selected = @()
    if (![IO.File]::Exists($disabledFlag)) { $selected = @(Get-SelectedApplications) }
    $appBin = if ($selected) { Join-Path $bin 'app-filter' } else { $bin }
    $executable = Join-Path $appBin 'winws2.exe'
    if (![IO.File]::Exists($executable)) { throw "Could not find '$executable'." }

    $lines = @(Get-Content -LiteralPath $Strategy | Where-Object { $_ -match '^start .*winws2\.exe"\s|^--|^%YoutubeWSProfile%' })
    if ($lines.Count -lt 2 -or $lines[0] -notmatch 'winws2\.exe"\s+(.+?)\s+\^$') {
        throw "Could not read the winws2 command in $Strategy."
    }
    $capture = $Matches[1]
    $ports = @{ TCP = $env:GameFilterTCP; UDP = $env:GameFilterUDP }
    foreach ($protocol in @('TCP', 'UDP')) {
        $from = ",%GameFilter$protocol%"
        $allowed = $selected -and $ports[$protocol] -match '^[0-9,-]+$' -and
            ($env:GameFilterMode -in @('all', $protocol))
        $to = if ($allowed) { ',' + $ports[$protocol] } else { '' }
        $capture = $capture.Replace($from, [string]$to)
        if (!$allowed) { $ports[$protocol] = $null }
    }

    # Keep template imports and profile ordering from the 2.0 strategy.
    $body = ($lines[1..($lines.Count - 1)] -replace '\s+\^$', '') -join ' '
    $profiles = foreach ($profile in ($body -split '(?:^|\s)--new(?=\s|$)')) {
        $profile = $profile.Trim()
        if ($profile -match '(?:^| )--filter-(tcp|udp)=%GameFilter(?:TCP|UDP)%(?: |$)') {
            $protocol = $Matches[1].ToUpperInvariant()
            if ($ports[$protocol]) { $profile.Replace("%GameFilter$protocol%", $ports[$protocol]) + ' --filter-app' }
        } elseif ($profile -match '(?:^| )--ipset="%LISTS%ipset-all\.txt"(?: |$)') {
            if ($selected) { $profile + ' --filter-app' }
        } elseif ($profile) {
            $profile
        }
    }

    $arguments = '--chdir="{0}" {1} {2}' -f $bin, $capture, ($profiles -join ' --new ')
    $arguments = $arguments.Replace('%YoutubeWSOptions%', [string]$env:YoutubeWSOptions).
        Replace('%YoutubeWSProfile%', [string]$env:YoutubeWSProfile)
    $arguments = $arguments.Replace('%BIN%', $bin + '\').Replace('%LISTS%', $lists).
        Replace('%LUA%', $lua).Replace('..\lua\', $lua)
    if ($selected) { $arguments = '--app-filter-file="{0}" {1}' -f $selectionPath, $arguments }
    [pscustomobject]@{ Executable = $executable; WorkingDirectory = $bin; Arguments = $arguments }
}

switch ($Action) {
    'Menu' { Edit-Selection }
    'Launch' {
        $launch = Get-LaunchSettings
        Start-Process -FilePath $launch.Executable -ArgumentList $launch.Arguments -WorkingDirectory $launch.WorkingDirectory -WindowStyle Minimized
    }
    'InstallService' {
        $launch = Get-LaunchSettings
        $command = '"{0}" {1}' -f $launch.Executable, $launch.Arguments
        if (Get-Service -Name 'zapret' -ErrorAction SilentlyContinue) {
            Stop-Service -Name 'zapret' -ErrorAction Stop
            & sc.exe delete zapret | Out-Host
            if ($LASTEXITCODE -ne 0) { throw 'Could not remove the previous zapret service.' }
        }
        New-Service -Name 'zapret' -DisplayName 'zapret' -BinaryPathName $command -StartupType Automatic | Out-Null
    }
}
