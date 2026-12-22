<#
.SYNOPSIS
  Idempotently installs, hardens, configures proxy settings, registers, and optionally validates
  Azure Data Factory Self-Hosted Integration Runtime (SHIR) on a Windows staging VM.

.PARAMETER AuthKey
  Primary authorization key for the target Azure Data Factory Self-Hosted IR.

.PARAMETER DownloadUrl
  Official Microsoft SHIR MSI download URL or approved internal artifact mirror.

.PARAMETER NodeName
  Desired SHIR node name registered inside Azure Data Factory.

.PARAMETER RemoteAccessPort
  TCP port used for internal SHIR node communication (default 8060).

.PARAMETER AutoUpdateEnabled
  String boolean ("true" / "false") controlling SHIR automatic updates.

.PARAMETER ProxyServer
  Optional corporate proxy server URL (e.g. http://proxy.corp.local:8080).

.PARAMETER ProxyBypassList
  Optional semicolon-separated list of proxy bypass hosts.

.PARAMETER ValidationEndpoints
  Optional comma-separated list of FQDNs checked for DNS and TCP 443 reachability.

.PARAMETER RunValidation
  When specified, executes validate-shir-connectivity.ps1 after registration.
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$AuthKey,

  [Parameter(Mandatory = $false)]
  [string]$DownloadUrl = "https://go.microsoft.com/fwlink/?linkid=839822",

  [Parameter(Mandatory = $false)]
  [string]$NodeName = $env:COMPUTERNAME,

  [Parameter(Mandatory = $false)]
  [int]$RemoteAccessPort = 8060,

  [Parameter(Mandatory = $false)]
  [string]$AutoUpdateEnabled = "true",

  [Parameter(Mandatory = $false)]
  [string]$ProxyServer = "",

  [Parameter(Mandatory = $false)]
  [string]$ProxyBypassList = "localhost;127.0.0.1;169.254.169.254;*.internal.cloudapp.net",

  [Parameter(Mandatory = $false)]
  [string]$ValidationEndpoints = "",

  [Parameter(Mandatory = $false)]
  [switch]$RunValidation
)

$ErrorActionPreference = "Stop"
$LogDir  = "C:\Logs"
$LogFile = Join-Path $LogDir "shir-bootstrap.log"
$WorkDir = "C:\Temp\SHIR"

New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null

function Write-Log {
  param([string]$Message, [string]$Level = "INFO")
  $timestamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
  $line = "[$timestamp] [$Level] $Message"
  Add-Content -Path $LogFile -Value $line
  Write-Output $line
}

function Initialize-DataDisk {
  try {
    $rawDisks = Get-Disk | Where-Object { $_.PartitionStyle -eq "RAW" -and $_.OperationalStatus -eq "Online" }
    foreach ($disk in $rawDisks) {
      Write-Log "Initializing RAW data disk #$($disk.Number) for SHIR logs/staging..."
      Initialize-Disk -Number $disk.Number -PartitionStyle GPT -PassThru |
        New-Partition -UseMaximumSize -DriveLetter F |
        Format-Volume -FileSystem NTFS -NewFileSystemLabel "SHIRDATA" -Confirm:$false | Out-Null
      New-Item -ItemType Directory -Path "F:\SHIR\Logs" -Force | Out-Null
      New-Item -ItemType Directory -Path "F:\SHIR\Temp" -Force | Out-Null
    }
  } catch {
    Write-Log "Data disk initialization skipped or already completed: $($_.Exception.Message)" "WARN"
  }
}

function Configure-TlsAndProxy {
  # Enforce TLS 1.2 for outbound Microsoft endpoints
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Write-Log "TLS 1.2 enforced for PowerShell session."

  $tlsPaths = @(
    "HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS 1.2\Client",
    "HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\SCHANNEL\Protocols\TLS 1.2\Server"
  )
  foreach ($path in $tlsPaths) {
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
    Set-ItemProperty -Path $path -Name "Enabled" -Value 1 -Type DWord
    Set-ItemProperty -Path $path -Name "DisabledByDefault" -Value 0 -Type DWord
  }

  $dotNetPaths = @(
    "HKLM:\SOFTWARE\Microsoft\.NETFramework\v4.0.30319",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\.NETFramework\v4.0.30319"
  )
  foreach ($path in $dotNetPaths) {
    if (Test-Path $path) {
      Set-ItemProperty -Path $path -Name "SchUseStrongCrypto" -Value 1 -Type DWord
    }
  }

  if (-not [string]::IsNullOrWhiteSpace($ProxyServer)) {
    Write-Log "Configuring system WinHTTP and machine proxy: $ProxyServer"
    [System.Environment]::SetEnvironmentVariable("HTTP_PROXY", $ProxyServer, "Machine")
    [System.Environment]::SetEnvironmentVariable("HTTPS_PROXY", $ProxyServer, "Machine")
    [System.Environment]::SetEnvironmentVariable("NO_PROXY", ($ProxyBypassList -replace ";", ","), "Machine")
    netsh winhttp set proxy proxy-server="$ProxyServer" bypass-list="$ProxyBypassList" | Out-Null
  } else {
    Write-Log "No explicit proxy configured; using direct/UDR egress path."
  }
}

function Get-DmgCmdPath {
  $candidates = @(
    "C:\Program Files\Microsoft Integration Runtime\5.0\Shared\dmgcmd.exe",
    "C:\Program Files\Microsoft Integration Runtime\4.0\Shared\dmgcmd.exe"
  )
  foreach ($c in $candidates) {
    if (Test-Path $c) { return $c }
  }
  return $null
}

try {
  Write-Log "Starting SHIR staging bootstrap on host $env:COMPUTERNAME (target node: $NodeName)."

  Initialize-DataDisk
  Configure-TlsAndProxy

  # Install SHIR if not already installed
  $dmgCmd = Get-DmgCmdPath
  if (-not $dmgCmd) {
    $msiPath = Join-Path $WorkDir "IntegrationRuntime.msi"
    Write-Log "Downloading SHIR installer from $DownloadUrl"
    if (-not [string]::IsNullOrWhiteSpace($ProxyServer)) {
      Invoke-WebRequest -Uri $DownloadUrl -OutFile $msiPath -Proxy $ProxyServer -UseBasicParsing
    } else {
      Invoke-WebRequest -Uri $DownloadUrl -OutFile $msiPath -UseBasicParsing
    }

    Write-Log "Installing SHIR silently..."
    $installArgs = "/i `"$msiPath`" /qn /norestart /L*v `"$LogDir\shir-msi-install.log`""
    $proc = Start-Process -FilePath "msiexec.exe" -ArgumentList $installArgs -Wait -PassThru
    if ($proc.ExitCode -ne 0 -and $proc.ExitCode -ne 3010) {
      throw "SHIR MSI installation failed with exit code $($proc.ExitCode). Check $LogDir\shir-msi-install.log."
    }

    $dmgCmd = Get-DmgCmdPath
    if (-not $dmgCmd) {
      throw "dmgcmd.exe was not found after MSI installation."
    }
    Write-Log "SHIR installed successfully at $dmgCmd"
  } else {
    Write-Log "SHIR already installed at $dmgCmd (skipping MSI install)."
  }

  # Configure proxy inside SHIR agent config files (diahost.exe.config & diawp.exe.config) if specified
  if (-not [string]::IsNullOrWhiteSpace($ProxyServer)) {
    Write-Log "Configuring proxy setting in SHIR config files (diahost.exe.config / diawp.exe.config)..."
    $sharedDir = Split-Path -Path $dmgCmd -Parent
    foreach ($cfgName in @("diahost.exe.config", "diawp.exe.config")) {
      $cfgPath = Join-Path $sharedDir $cfgName
      if (Test-Path $cfgPath) {
        [xml]$xml = Get-Content -Path $cfgPath
        $configNode = $xml.configuration
        $systemNet = $configNode.SelectSingleNode("system.net")
        if (-not $systemNet) {
          $systemNet = $xml.CreateElement("system.net")
          $configNode.AppendChild($systemNet) | Out-Null
        }
        $defaultProxy = $systemNet.SelectSingleNode("defaultProxy")
        if (-not $defaultProxy) {
          $defaultProxy = $xml.CreateElement("defaultProxy")
          $systemNet.AppendChild($defaultProxy) | Out-Null
        } else {
          $defaultProxy.RemoveAll()
        }
        $defaultProxy.SetAttribute("enabled", "true")
        $defaultProxy.SetAttribute("useDefaultCredentials", "true")
        $proxyEl = $xml.CreateElement("proxy")
        $proxyEl.SetAttribute("proxyaddress", $ProxyServer)
        $proxyEl.SetAttribute("bypassonlocal", "true")
        $defaultProxy.AppendChild($proxyEl) | Out-Null
        $xml.Save($cfgPath)
        Write-Log "Updated proxy configuration in $cfgPath"
      }
    }
    Restart-Service -Name "DIAHostService" -Force -ErrorAction SilentlyContinue
  }

  # Configure Remote Access port (internal VNet only) and Auto-Update
  Write-Log "Configuring SHIR remote access port ($RemoteAccessPort) and auto-update ($AutoUpdateEnabled)..."
  & $dmgCmd -EnableRemoteAccess $RemoteAccessPort | Out-Null
  if ($AutoUpdateEnabled.ToLower() -eq "true") {
    & $dmgCmd -EnableAutoUpdate | Out-Null
  } else {
    & $dmgCmd -DisableAutoUpdate | Out-Null
  }

  # Register SHIR node idempotently using the ADF authorization key
  $statusOutput = (& $dmgCmd -Status 2>&1) | Out-String
  if ($statusOutput -match "Connected" -or $statusOutput -match "Online") {
    Write-Log "SHIR node is already registered and connected (skipping re-registration)."
  } else {
    Write-Log "Registering SHIR node '$NodeName' with staging Azure Data Factory..."
    # Note: Do not log the raw authorization key!
    & $dmgCmd -RegisterNewNode $AuthKey $NodeName | Out-Null
    Start-Sleep -Seconds 10
  }

  # Confirm Windows service health
  $service = Get-Service -Name "DIAHostService" -ErrorAction Stop
  if ($service.Status -ne "Running") {
    Start-Service -Name "DIAHostService"
    Start-Sleep -Seconds 5
    $service.Refresh()
  }
  Write-Log "DIAHostService status: $($service.Status)"

  # Enable local firewall rule only for internal SHIR node remote access port (optional HA)
  if (-not (Get-NetFirewallRule -DisplayName "SHIR-RemoteAccess-Internal" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "SHIR-RemoteAccess-Internal" `
      -Direction Inbound -Protocol TCP -LocalPort $RemoteAccessPort `
      -RemoteAddress LocalSubnet -Action Allow | Out-Null
    Write-Log "Created local firewall rule restricting port $RemoteAccessPort to LocalSubnet."
  }

  # Optionally run connectivity validation script for Definition of Done evidence
  if ($RunValidation) {
    $validatorPath = Join-Path $PSScriptRoot "validate-shir-connectivity.ps1"
    if (Test-Path $validatorPath) {
      Write-Log "Running SHIR connectivity and health validation script..."
      & $validatorPath -EndpointsCsv $ValidationEndpoints -ProxyServer $ProxyServer
    } else {
      Write-Log "Validation script not found at $validatorPath; skipping automated check." "WARN"
    }
  }

  Write-Log "SHIR staging bootstrap completed successfully."
} catch {
  Write-Log "Bootstrap failed: $($_.Exception.Message)" "ERROR"
  throw
}
