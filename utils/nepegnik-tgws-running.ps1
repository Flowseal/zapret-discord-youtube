<#
.SYNOPSIS
  NEPEGNIK VERSION - exit code 0 if the tg-ws-proxy tray app is already running, 1 otherwise.
.PARAMETER Dir
  Path to the tg-ws-proxy folder.
#>
param(
  [Parameter(Mandatory = $true)]
  [string]$Dir
)

$ErrorActionPreference = 'SilentlyContinue'

$script = Join-Path $Dir 'windows.py'
# Get-WmiObject is used on purpose: it exists in every Windows PowerShell version, unlike Get-CimInstance.
$python = @(Get-WmiObject -Class Win32_Process | Where-Object {
    $_.CommandLine -and $_.CommandLine.Contains($script)
  })
$official = @(Get-Process -Name 'TgWsProxy*')

if ($python.Count -gt 0 -or $official.Count -gt 0) { exit 0 }
exit 1
