<#
.SYNOPSIS
  Validates DNS resolution, TCP 443 dependency connectivity, proxy settings,
  and Self-Hosted Integration Runtime (SHIR) health on the staging VM.
  Writes JSON evidence to C:\Logs\shir-validation-report.json.
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory = $false)]
  [string]$EndpointsCsv = "",

  [Parameter(Mandatory = $false)]
  [string]$ProxyServer = "",

  [Parameter(Mandatory = $false)]
  [string]$OutputPath = "C:\Logs\shir-validation-report.json"
)

$ErrorActionPreference = "Continue"
$LogDir = Split-Path -Path $OutputPath -Parent
if (-not (Test-Path $LogDir)) {
  New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
}

# Default baseline Azure endpoints required for SHIR operation
$defaultEndpoints = @(
  "login.microsoftonline.com",
  "management.azure.com",
  "dc.services.visualstudio.com",
  "go.microsoft.com"
)

$customEndpoints = @()
if (-not [string]::IsNullOrWhiteSpace($EndpointsCsv)) {
  $customEndpoints = $EndpointsCsv.Split(",") | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
}

$allEndpoints = ($defaultEndpoints + $customEndpoints) | Select-Object -Unique

$dnsResults = @()
$tcpResults = @()

foreach ($ep in $allEndpoints) {
  # DNS resolution check
  try {
    $resolved = Resolve-DnsName -Name $ep -ErrorAction Stop | Select-Object -First 3
    $addresses = ($resolved | Where-Object { $_.IPAddress } | Select-Object -ExpandProperty IPAddress) -join ", "
    $dnsResults += [PSCustomObject]@{
      endpoint  = $ep
      resolved  = $true
      addresses = $addresses
      error     = $null
    }
  } catch {
    $dnsResults += [PSCustomObject]@{
      endpoint  = $ep
      resolved  = $false
      addresses = $null
      error     = $_.Exception.Message
    }
  }

  # TCP 443 reachability check (skip direct check only if strict proxy blocks direct egress)
  try {
    $conn = Test-NetConnection -ComputerName $ep -Port 443 -WarningAction SilentlyContinue
    $tcpResults += [PSCustomObject]@{
      endpoint      = $ep
      port          = 443
      tcp_succeeded = [bool]$conn.TcpTestSucceeded
      remote_ip     = "$($conn.RemoteAddress)"
    }
  } catch {
    $tcpResults += [PSCustomObject]@{
      endpoint      = $ep
      port          = 443
      tcp_succeeded = $false
      remote_ip     = $null
    }
  }
}

# SHIR service and registration status
$service = Get-Service -Name "DIAHostService" -ErrorAction SilentlyContinue
$dmgCmdCandidates = @(
  "C:\Program Files\Microsoft Integration Runtime\5.0\Shared\dmgcmd.exe",
  "C:\Program Files\Microsoft Integration Runtime\4.0\Shared\dmgcmd.exe"
)
$dmgCmd = $dmgCmdCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1

$shirStatusText = "dmgcmd.exe not found"
if ($dmgCmd) {
  $shirStatusText = ((& $dmgCmd -Status 2>&1) | Out-String).Trim()
}

# WinHTTP proxy check
$winHttpProxy = (netsh winhttp show proxy | Out-String).Trim()

$report = [PSCustomObject]@{
  timestamp_utc          = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
  hostname               = $env:COMPUTERNAME
  os_caption             = (Get-CimInstance Win32_OperatingSystem).Caption
  configured_proxy_param = $ProxyServer
  winhttp_proxy          = $winHttpProxy
  dia_host_service       = if ($service) { "$($service.Status)" } else { "NotInstalled" }
  shir_dmgcmd_path       = $dmgCmd
  shir_status_output     = $shirStatusText
  dns_checks             = $dnsResults
  tcp_443_checks         = $tcpResults
}

$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputPath -Encoding UTF8
Write-Output "Validation report written to $OutputPath"
$report | ConvertTo-Json -Depth 4
