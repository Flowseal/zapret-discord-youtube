<#
.SYNOPSIS
  NEPEGNIK VERSION - quick download speed check.
.DESCRIPTION
  Downloads a test file from the public Cloudflare speed endpoint and prints the throughput.
  Run it once with the bypass stopped and once with it running, then compare the numbers.
  The result depends on the test server and your provider, so treat it as a rough indicator.
.PARAMETER SizeMB
  Size of the test download in megabytes (1-100).
.PARAMETER Runs
  How many downloads to average (1-5).
#>
[CmdletBinding()]
param(
  [ValidateRange(1, 100)]
  [int]$SizeMB = 25,
  [ValidateRange(1, 5)]
  [int]$Runs = 3
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Measure-Download {
  [OutputType([double])]
  param([string]$Url, [int]$TimeoutMs)
  $request = [System.Net.HttpWebRequest]::Create($Url)
  $request.Timeout = $TimeoutMs
  $request.ReadWriteTimeout = $TimeoutMs
  $request.UserAgent = 'NEPEGNIK-VERSION-speedtest/1.0'
  $timer = [System.Diagnostics.Stopwatch]::StartNew()
  $response = $request.GetResponse()
  try {
    $stream = $response.GetResponseStream()
    $buffer = New-Object byte[] 262144
    [long]$total = 0
    while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) { $total += $read }
  } finally {
    $response.Close()
  }
  $timer.Stop()
  return ($total * 8.0) / $timer.Elapsed.TotalSeconds / 1000000.0
}

try {
  [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
} catch {
  Write-Host 'Could not enable TLS 1.2 explicitly, using system defaults.' -ForegroundColor Yellow
}

$bytes = [long]$SizeMB * 1024 * 1024
$url = "https://speed.cloudflare.com/__down?bytes=$bytes"
$running = @(Get-Process -Name 'winws2' -ErrorAction SilentlyContinue).Count -gt 0

Write-Host "NEPEGNIK VERSION speed check: $SizeMB MB x $Runs run(s)" -ForegroundColor Cyan
Write-Host "Bypass (winws2.exe) is running: $running"
Write-Host ''

$results = New-Object 'System.Collections.Generic.List[double]'
for ($i = 1; $i -le $Runs; $i++) {
  try {
    $mbps = Measure-Download -Url $url -TimeoutMs 60000
    $results.Add($mbps)
    Write-Host ("Run {0}: {1:N1} Mbit/s" -f $i, $mbps)
  } catch {
    Write-Host "Run ${i} failed: $($_.Exception.Message)" -ForegroundColor Yellow
  }
}

Write-Host ''
if ($results.Count -eq 0) {
  Write-Host 'No successful runs. The test server may be unreachable from your network.' -ForegroundColor Red
  exit 1
}
$average = ($results | Measure-Object -Average).Average
Write-Host ("Average: {0:N1} Mbit/s" -f $average) -ForegroundColor Green
exit 0
