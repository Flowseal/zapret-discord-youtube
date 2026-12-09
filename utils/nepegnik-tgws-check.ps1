<#
.SYNOPSIS
  NEPEGNIK VERSION - checks the Telegram WebSocket path that tg-ws-proxy depends on.

.DESCRIPTION
  1. Is the local proxy listening? Host and port come from the proxy's config.json
     (defaults: 127.0.0.1:1443).
  2. For every data center the proxy tunnels, the same steps the proxy takes: TCP 443,
     TLS with the name kwsN.web.telegram.org, then a WebSocket upgrade on /apiws.
     HTTP 101 means the proxy can carry Telegram traffic through that data center.
     When the direct attempt fails, the proxy's second method is tried as well:
     "fronting", a TLS handshake with another server name and the same upgrade request.
  3. For reference, a plain TCP connection to a Telegram data center on port 443. Many
     providers block it, which is exactly why the WebSocket path exists.

  Only a WebSocket upgrade request is sent; no account data or secrets are involved.
  Data centers and addresses mirror proxy\utils.py and utils\default_config.py of
  tg-ws-proxy: without a dc_ip list in config.json, data centers 2 and 4 are used.

.PARAMETER TimeoutMs
  Timeout of every network step in milliseconds.

.LINK
  https://github.com/Flowseal/tg-ws-proxy
#>
[CmdletBinding()]
param(
  [ValidateRange(1000, 60000)]
  [int]$TimeoutMs = 8000
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# The proxy asks the server with this TLS name when the direct attempt fails (proxy\pool.py).
$script:FrontingSni = 'sprinthost.ru'
# Telegram's own data center 2 address, only used for the plain TCP reference test.
$script:ReferenceAddress = '149.154.167.51'

function Get-ProxyConfig {
  [OutputType([pscustomobject])]
  param([string]$TgwsDir)
  $defaults = [ordered]@{
    # String keys on purpose: an ordered dictionary treats integer indexes as positions, not keys.
    '2' = '149.154.167.220'
    '4' = '149.154.167.220'
  }
  $result = [pscustomobject]@{
    Host   = '127.0.0.1'
    Port   = 1443
    DcIps  = $defaults
    Source = 'defaults'
  }
  # Portable mode keeps the config next to the executable, otherwise it lives in %APPDATA%.
  $candidates = @(
    (Join-Path $TgwsDir 'TgWsProxy_data\config.json'),
    (Join-Path $env:APPDATA 'TgWsProxy\config.json')
  )
  foreach ($path in $candidates) {
    if (-not (Test-Path -LiteralPath $path)) { continue }
    try {
      $json = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    } catch {
      continue
    }
    $props = $json.PSObject.Properties
    if ($props['host'] -and "$($json.host)".Trim().Length -gt 0) {
      $result.Host = "$($json.host)".Trim()
    }
    if ($props['port'] -and "$($json.port)" -match '^[0-9]{1,5}$') {
      $result.Port = [int]"$($json.port)"
    }
    if ($props['dc_ip']) {
      # Like the proxy, a dc_ip list replaces the defaults entirely. Entries look like "2:149.154.167.220".
      $configured = [ordered]@{}
      foreach ($entry in @($json.dc_ip)) {
        if ("$entry" -match '^\s*([0-9]{1,3}):([0-9]{1,3}(\.[0-9]{1,3}){3})\s*$') {
          $configured[[string][int]$Matches[1]] = $Matches[2]
        }
      }
      if ($configured.Count -gt 0) { $result.DcIps = $configured }
    }
    $result.Source = $path
    break
  }
  if ($result.Host -eq '0.0.0.0') { $result.Host = '127.0.0.1' }
  return $result
}

function Test-TcpPort {
  [OutputType([bool])]
  param([string]$Address, [int]$Port, [int]$TimeoutMs)
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $async = $client.BeginConnect($Address, $Port, $null, $null)
    if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { return $false }
    $client.EndConnect($async)
    return $true
  } catch {
    return $false
  } finally {
    $client.Close()
  }
}

function Test-TelegramWebSocket {
  <#
    Result.Stage tells where an attempt ended: tcp, tls, http (answer other than 101) or ws (success).
    Without -TlsName the certificate must match the Host name; with it (fronting) only the name check
    is skipped, the certificate chain is still validated, as in the proxy.
  #>
  [OutputType([pscustomobject])]
  param([string]$Address, [string]$Domain, [int]$TimeoutMs, [string]$TlsName = '')
  $timer = [System.Diagnostics.Stopwatch]::StartNew()
  $ok = $false
  $stage = 'tcp'
  $detail = ''
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $async = $client.BeginConnect($Address, 443, $null, $null)
    if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { throw 'TCP connect timed out' }
    $client.EndConnect($async)

    $stage = 'tls'
    $network = $client.GetStream()
    $network.ReadTimeout = $TimeoutMs
    $network.WriteTimeout = $TimeoutMs
    if ($TlsName) {
      # The delegate runs outside this function's scope chain, so it must not rely on local variables.
      $validate = [System.Net.Security.RemoteCertificateValidationCallback]{
        param($sender, $certificate, $chain, $errors)
        $allowed = [int][System.Net.Security.SslPolicyErrors]::RemoteCertificateNameMismatch
        return ((([int]$errors) -band (-bnot $allowed)) -eq 0)
      }
      $tls = New-Object System.Net.Security.SslStream($network, $false, $validate)
      $serverName = $TlsName
    } else {
      $tls = New-Object System.Net.Security.SslStream($network, $false)
      $serverName = $Domain
    }
    # 3072 = TLS 1.2; Windows PowerShell 5.1 does not offer it by default on every system.
    $tls.AuthenticateAsClient($serverName, $null, [System.Security.Authentication.SslProtocols]3072, $false)

    $stage = 'http'
    $key = [Convert]::ToBase64String([guid]::NewGuid().ToByteArray())
    $request = "GET /apiws HTTP/1.1`r`nHost: $Domain`r`nUpgrade: websocket`r`nConnection: Upgrade`r`n" +
      "Sec-WebSocket-Key: $key`r`nSec-WebSocket-Version: 13`r`nSec-WebSocket-Protocol: binary`r`n`r`n"
    $bytes = [System.Text.Encoding]::ASCII.GetBytes($request)
    $tls.Write($bytes, 0, $bytes.Length)
    $tls.Flush()

    $buffer = New-Object byte[] 1024
    $text = ''
    while ($text.IndexOf("`r`n`r`n") -lt 0 -and $text.Length -lt 8192) {
      $read = $tls.Read($buffer, 0, $buffer.Length)
      if ($read -le 0) { break }
      $text += [System.Text.Encoding]::ASCII.GetString($buffer, 0, $read)
    }
    $firstLine = ($text -split "`r`n")[0]
    if ($firstLine -match '^HTTP/[0-9.]+ ([0-9]{3})') {
      $status = [int]$Matches[1]
      $detail = "HTTP $status"
      if ($status -eq 101) {
        $ok = $true
        $stage = 'ws'
      }
    } else {
      $detail = 'no valid HTTP answer'
    }
  } catch {
    $detail = $_.Exception.Message
    if ($detail.Length -gt 90) { $detail = $detail.Substring(0, 90) + '...' }
  } finally {
    $client.Close()
  }
  $timer.Stop()
  return [pscustomobject]@{ Ok = $ok; Stage = $stage; Detail = $detail; Ms = [int]$timer.ElapsedMilliseconds }
}

function Write-Result {
  param([string]$Label, [string]$Target, [bool]$Ok, [string]$Detail)
  $mark = if ($Ok) { 'OK  ' } else { 'FAIL' }
  $color = if ($Ok) { 'Green' } else { 'Red' }
  Write-Host ('  {0,-9} {1,-38} ' -f $Label, $Target) -NoNewline
  Write-Host ("$mark $Detail") -ForegroundColor $color
}

function Invoke-Check {
  [OutputType([int])]
  param([int]$TimeoutMs, [string]$TgwsDir)
  $config = Get-ProxyConfig -TgwsDir $TgwsDir

  Write-Host 'NEPEGNIK VERSION - Telegram WS check' -ForegroundColor Cyan
  Write-Host "Proxy settings: $($config.Source)"
  Write-Host ''

  $listening = Test-TcpPort -Address $config.Host -Port $config.Port -TimeoutMs 2000
  Write-Host '1. Local proxy'
  Write-Result 'proxy' ("$($config.Host):$($config.Port)") $listening $(if ($listening) { 'listening' } else { 'nothing is listening' })
  Write-Host ''

  Write-Host '2. WebSocket path to the data centers the proxy tunnels'
  $total = 0
  $passed = 0
  $failed = New-Object 'System.Collections.Generic.List[string]'
  $stages = New-Object 'System.Collections.Generic.List[string]'
  foreach ($dc in $config.DcIps.Keys) {
    # Data center 203 shares the kws2 name, exactly like the proxy does.
    $nameDc = if ($dc -eq '203') { '2' } else { $dc }
    $domain = "kws$nameDc.web.telegram.org"
    $address = $config.DcIps[$dc]
    $total++
    $r = Test-TelegramWebSocket -Address $address -Domain $domain -TimeoutMs $TimeoutMs
    Write-Result "DC$dc" "$address $domain" $r.Ok "$($r.Detail) ($($r.Ms) ms)"
    if (-not $r.Ok) {
      $front = Test-TelegramWebSocket -Address $address -Domain $domain -TimeoutMs $TimeoutMs -TlsName $script:FrontingSni
      Write-Result '  fronting' "TLS name $($script:FrontingSni)" $front.Ok "$($front.Detail) ($($front.Ms) ms)"
      if ($front.Ok) { $r = $front } else { $stages.Add($r.Stage); $stages.Add($front.Stage) }
    }
    if ($r.Ok) { $passed++ } else { $failed.Add("DC$dc") }
  }
  Write-Host ''

  Write-Host '3. For reference: plain TCP to a Telegram data center, the path Telegram itself uses'
  $direct = Test-TcpPort -Address $script:ReferenceAddress -Port 443 -TimeoutMs $TimeoutMs
  Write-Result 'direct' "$($script:ReferenceAddress):443" $direct $(if ($direct) { 'reachable' } else { 'blocked or filtered' })
  Write-Host ''

  Write-Host 'Verdict' -ForegroundColor Cyan
  if ($passed -eq $total) {
    Write-Host '  The WebSocket path is open for every data center the proxy uses.' -ForegroundColor Green
  } elseif ($passed -gt 0) {
    Write-Host ('  The path is open only partly. Failing: ' + ($failed -join ', ') + '.') -ForegroundColor Yellow
    Write-Host '  Chats, media or accounts on those data centers may not load. Enable the Cloudflare proxy option'
    Write-Host '  in the proxy settings (tg-ws-proxy\docs\EN\CfProxy.md).'
  } elseif ($stages.Contains('http')) {
    Write-Host '  A server answers on the Telegram address but refuses the WebSocket upgrade (not HTTP 101).' -ForegroundColor Red
    Write-Host '  This is typically a provider stub, a filtering proxy or a VPN gateway in between. Try another strategy,'
    Write-Host '  or enable the Cloudflare proxy option in the proxy settings.'
  } elseif ($stages.Contains('tls')) {
    Write-Host '  TCP connects, but the TLS handshake is cut or the certificate is wrong: DPI interferes.' -ForegroundColor Red
    Write-Host '  Make sure the bypass is running (a strategy window or the zapret service), try another strategy,'
    Write-Host '  or enable the Cloudflare proxy option in the proxy settings.'
  } else {
    Write-Host '  The Telegram addresses do not answer at all from this network.' -ForegroundColor Red
    Write-Host '  Check the internet connection and the bypass, or enable the Cloudflare proxy option in the proxy settings.'
  }
  if ($passed -gt 0 -and -not $direct) {
    Write-Host '  Plain TCP is blocked while the WebSocket path works: Telegram itself will not connect, only through the proxy.'
  }
  if (-not $listening) {
    Write-Host '  The local proxy is not running: start it from the menu (Telegram WS Proxy, Start now).' -ForegroundColor Yellow
  } elseif ($passed -gt 0) {
    Write-Host ("  Proxy is up. In Telegram use MTProto proxy $($config.Host), port $($config.Port) with the secret from the proxy settings.")
  }

  if ($listening -and $passed -gt 0) { return 0 }
  return 1
}

try {
  $tgwsDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'tg-ws-proxy'
  # Select-Object -Last 1 guards against stray pipeline output ahead of the exit code.
  $code = [int](@(Invoke-Check -TimeoutMs $TimeoutMs -TgwsDir $tgwsDir) | Select-Object -Last 1)
  exit $code
} catch {
  Write-Host "[NEPEGNIK tgws check] failed: $($_.Exception.Message)" -ForegroundColor Red
  exit 2
}
