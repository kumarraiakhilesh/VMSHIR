# Staging VM & SHIR Operational Runbook

## 1. Support Ownership (RACI)

| Role | Owner / Team | Contact / DL | Responsibility |
|---|---|---|---|
| **Service Owner** | Data Platform Engineering | `data-platform-team@company.com` | SHIR configuration, ADF integration patterns, validation sign-off |
| **Platform / Cloud Ops** | Cloud Infrastructure Team | `cloud-ops@company.com` | VNet, NSG, UDR, Azure Firewall, DNS, Bastion, patching & VM availability |
| **Security & IAM** | Cloud Security Team | `cloud-sec@company.com` | Entra ID RBAC groups, Key Vault governance, audit log reviews |
| **On-Call Alerts** | Platform Alerting DL | `data-platform-alerts@company.com` | First-line response for CPU, memory, and availability alerts |

*(Update placeholder email addresses with your organization's real distribution lists and escalation channels prior to sign-off.)*

---

## 2. Accessing the Staging SHIR Host (Approved Path Only)

The staging SHIR VM has **no Public IP** and blocks all inbound traffic except RDP (`TCP 3389`) from `AzureBastionSubnet` and explicitly approved `approved_management_cidrs`.

1. Sign in to the Azure Portal with an account in `authorized_admin_group_object_id` (`Virtual Machine Administrator Login`).
2. Navigate to the VM (`vm-dp-shir-stg-01`) -> **Connect** -> **Bastion**.
3. Authenticate using Microsoft Entra ID (preferred) or retrieve the break-glass secret `dp-stg-vm-admin-password` from the staging Key Vault (all Key Vault reads are audited).

---

## 3. Verifying Installation & Registration

### From Azure CLI (No RDP Required)
```powershell
# 1. Confirm SHIR node status is Online
az datafactory integration-runtime get-status `
  --resource-group <rg-name> `
  --factory-name <adf-name> `
  --name <shir-name>

# 2. Retrieve automated connectivity & health JSON report
az vm run-command invoke `
  --resource-group <rg-name> `
  --name <vm-name> `
  --command-id RunPowerShellScript `
  --scripts "Get-Content C:\Logs\shir-validation-report.json"

# 3. Trigger controlled staging validation pipeline
az datafactory pipeline create-run `
  --resource-group <rg-name> `
  --factory-name <adf-name> `
  --name pl_stg_shir_validation
```

### On the Staging VM (PowerShell)
```powershell
# Check Windows Service
Get-Service DIAHostService

# Check SHIR CLI status
& "C:\Program Files\Microsoft Integration Runtime\5.0\Shared\dmgcmd.exe" -Status

# Review bootstrap log
Get-Content C:\Logs\shir-bootstrap.log -Tail 100

# Run built-in Microsoft diagnostics (optional)
& "C:\Program Files\Microsoft Integration Runtime\5.0\Shared\dmgcmd.exe" -ts
```

---

## 4. Network, DNS, Firewall & Proxy Verification

Re-run the validation script at any time after NSG, DNS, Firewall, or proxy changes:
```powershell
C:\Packages\Plugins\Microsoft.Compute.CustomScriptExtension\*\Downloads\0\validate-shir-connectivity.ps1 `
  -EndpointsCsv "<storage>.blob.core.windows.net,<kv>.vault.azure.net,<region>.datafactory.azure.net"
```

Required outbound endpoints/service tags:
- `DataFactory` (`TCP 443`)
- `ServiceBus` (`TCP 443`)
- `AzureKeyVault` (`TCP 443`)
- `Storage` (`TCP 443`)
- `AzureMonitor` (`TCP 443`)
- `AzureActiveDirectory` (`TCP 443`)
- `AzureResourceManager` (`TCP 443`)
- DNS (`UDP/TCP 53`)

### Updating Corporate Proxy Configuration
1. Update `proxy_server` (and `proxy_cidr` if applicable) in `staging.tfvars`.
2. Re-apply Terraform or update `diahost.exe.config` and `diawp.exe.config` in `C:\Program Files\Microsoft Integration Runtime\5.0\Shared\`.
3. Restart `DIAHostService` and re-run `validate-shir-connectivity.ps1`.

---

## 5. Monitoring & Audit Log Queries (KQL)

Run these queries in the staging **Log Analytics Workspace**:

### SHIR Windows Event Log Errors
```kql
Event
| where TimeGenerated > ago(24h)
| where EventLog == "Connectors - Integration Runtime"
| where EventLevelName in ("Error", "Warning")
| project TimeGenerated, Computer, EventID, EventLevelName, RenderedDescription
| order by TimeGenerated desc
```

### Administrative Logon & Privilege Audit Events
```kql
Event
| where TimeGenerated > ago(7d)
| where EventLog == "Security"
| where EventID in (4624, 4625, 4672, 4720, 4732)
| project TimeGenerated, Computer, EventID, Account, RenderedDescription
| order by TimeGenerated desc
```

### ADF Validation Pipeline Run History
```kql
ADFPipelineRun
| where TimeGenerated > ago(7d)
| where PipelineName == "pl_stg_shir_validation"
| project TimeGenerated, RunId, Status, Start, End, Message
| order by TimeGenerated desc
```

### Key Vault Secret Access Audit
```kql
AzureDiagnostics
| where TimeGenerated > ago(7d)
| where ResourceProvider == "MICROSOFT.KEYVAULT"
| where OperationName in ("SecretGet", "SecretSet", "SecretList")
| project TimeGenerated, OperationName, CallerIPAddress, identity_claim_upn_s, id_s, ResultType
| order by TimeGenerated desc
```

---

## 6. Recovery Procedures

### Scenario A: `DIAHostService` Stopped or Unresponsive
1. Connect via Bastion or use `az vm run-command invoke`.
2. Restart the service:
   ```powershell
   Restart-Service -Name DIAHostService -Force
   Get-Service -Name DIAHostService
   ```
3. Inspect `Event Viewer -> Applications and Services Logs -> Connectors - Integration Runtime`.
4. Confirm status returns to `Online` in ADF.

### Scenario B: SHIR Node Disconnected / Key Rotation Required
1. Retrieve the secondary key from Key Vault (`dp-stg-shir-secondary-auth-key`) — never commit keys to Git.
2. Re-register using `dmgcmd.exe`:
   ```powershell
   & "C:\Program Files\Microsoft Integration Runtime\5.0\Shared\dmgcmd.exe" -RegisterNewNode "<SECONDARY_AUTH_KEY>" "<NODE_NAME>"
   ```
3. Once verified `Online`, regenerate the rotated key in ADF and update the Key Vault secret via Terraform (`terraform apply`).

### Scenario C: Full Staging VM Rebuild
Because the VM and SHIR installation are fully codified in Terraform:
1. Taint/replace the VM resource cleanly in staging:
   ```powershell
   terraform apply -var-file="staging.tfvars" -replace="module.shir_vm.azurerm_windows_virtual_machine.this"
   ```
2. Terraform automatically re-attaches AMA, DCR, Antimalware, Entra ID Login, downloads `install-shir.ps1`, installs SHIR, and re-registers the node to staging ADF.
3. Re-run `pl_stg_shir_validation` and verify the JSON connectivity report.

---

## 7. Patching & Maintenance Window

- **OS Patching:** Managed automatically via Azure `AutomaticByPlatform` with `automatic_updates_enabled = true`.
- **SHIR Updates:** Managed via SHIR auto-update (`shir_auto_update_enabled = true`).
- **Pre-Production Rehearsal:** Always validate SHIR major version updates and OS patches in **staging** with `pl_stg_shir_validation` plus target workload rehearsals before promoting to production.
