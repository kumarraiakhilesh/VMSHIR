# Staging VM & Self-Hosted Integration Runtime (SHIR) — Terraform

Infrastructure-as-Code for provisioning, hardening, registering, monitoring, and validating the **Staging Azure VM and Self-Hosted Integration Runtime (SHIR)** for Azure Data Factory hybrid data ingestion workloads.

- **Target Quarter:** `2026-Q3`
- **Parallel Story:** `staging-environment-infra-setup-and-resource-provisioning`
- **Environment:** `staging` (built on a reusable `modules/shir-vm` module ready to promote directly to production)

---

## Architecture

```mermaid
flowchart LR
  subgraph Mgmt["Approved Management Path"]
    Admin["Authorized Platform Engineers<br/>(Entra ID RBAC)"]
    Bastion["Azure Bastion<br/>(AzureBastionSubnet)"]
  end

  subgraph VNet["Staging VNet (vnet-dp-data-stg)"]
    subgraph ShirSubnet["SHIR Subnet (snet-shir-stg + NSG + optional UDR)"]
      VM["Hardened Windows Server 2022 VM<br/>Trusted Launch | No Public IP<br/>Defender + AMA + SHIR Agent"]
    end
    subgraph PeSubnet["Private Endpoint Subnet (snet-pe-stg)"]
      PE_ADF["ADF Private Endpoint"]
      PE_KV["Key Vault Private Endpoint"]
      PE_SA["Blob Storage Private Endpoint"]
    end
  end

  subgraph Services["Azure Platform Services"]
    ADF["Azure Data Factory (Staging)<br/>SHIR + pl_stg_shir_validation"]
    KV["Azure Key Vault<br/>(Secrets + RBAC + Audit)"]
    SA["Staging Storage Account<br/>(scripts + validation container)"]
    LAW["Log Analytics Workspace<br/>(Audit Logs, DCR & Alerts)"]
  end

  Admin --> Bastion -->|RDP 3389 only| VM
  VM --> PE_ADF --> ADF
  VM --> PE_KV --> KV
  VM --> PE_SA --> SA
  VM -->|AMA / DCR HTTPS 443| LAW
  ADF --> LAW
  KV --> LAW
  Bastion --> LAW
```

---

## Repository Structure

```text
.
├── README.md
├── docs/
│   ├── RUNBOOK.md                              # Operational support, recovery & KQL queries
│   └── VALIDATION_EVIDENCE.md                  # Definition of Done evidence capture sheet
├── modules/
│   └── shir-vm/                                # Reusable SHIR VM module (staging & prod)
│       ├── main.tf
│       ├── outputs.tf
│       ├── variables.tf
│       ├── versions.tf
│       └── scripts/
│           ├── install-shir.ps1                # Idempotent download, proxy, install & register
│           └── validate-shir-connectivity.ps1  # DNS, TCP 443, service & dmgcmd JSON report
└── environments/
    └── staging/
        ├── backend.hcl.example
        ├── bastion.tf                          # Optional Azure Bastion + diagnostics
        ├── data.tf                             # Optional lookups for parallel-task resources
        ├── data_factory.tf                     # Staging ADF, SHIR module, validation pipeline
        ├── locals.tf                           # Naming, tags & dependency merge logic
        ├── monitoring.tf                       # Log Analytics, diagnostic settings & alerts
        ├── networking.tf                       # VNet, subnets, NSG, UDR, Private DNS links
        ├── outputs.tf                          # Outputs & ready-to-run Azure CLI checks
        ├── providers.tf
        ├── security.tf                         # Key Vault, RBAC roles & private endpoint
        ├── staging.tfvars.example
        ├── storage.tf                          # Scripts & validation blob containers
        ├── variables.tf
        └── versions.tf
```

---

## Acceptance Criteria Mapping

| # | Acceptance Criterion | Implemented By |
|---|---|---|
| 1 | Dedicated staging VM with approved OS baseline, sizing, network placement & hardening | `modules/shir-vm/main.tf` (`Windows Server 2022 Azure Edition`, `Standard_D4s_v5`, Trusted Launch, Secure Boot, vTPM, no Public IP, Premium OS + data disk, `IaaSAntimalware`, auto-patching) |
| 2 | SHIR installed & registered to staging Azure Data Factory | `modules/shir-vm/main.tf` (`azurerm_data_factory_integration_runtime_self_hosted`, `CustomScriptExtension`) + `install-shir.ps1` |
| 3 | Connectivity to ADF control plane, Key Vault, Monitoring & approved Storage | `environments/staging/networking.tf` (NSG Service Tags + optional Private Endpoints & Private DNS Zones) |
| 4 | Routes, DNS, firewall/NSG rules & proxy configured and validated | `networking.tf` (UDR, custom DNS, proxy CIDR, additional rules) + `install-shir.ps1` (`diahost.exe.config` / `diawp.exe.config` + WinHTTP proxy) + `validate-shir-connectivity.ps1` |
| 5 | Restricted access & audit logging for administrative activity | `bastion.tf` + `security.tf` (Entra ID login, RBAC groups, Key Vault audit) + `monitoring.tf` (AMA + DCR Security/SHIR event logs, diagnostic settings) |
| 6 | Health validation confirms online, stable & executes a controlled task | `data_factory.tf` (`pl_stg_shir_validation` copy pipeline via SHIR) + `monitoring.tf` (CPU/Memory/Availability alerts) + `outputs.tf` (`validation_commands`) |
| 7 | Installation, configuration, recovery & ownership documented in repo | `README.md`, `docs/RUNBOOK.md`, `docs/VALIDATION_EVIDENCE.md` |

---

## Deployment Steps (Staging)

1. **Authenticate to Azure**
   ```powershell
   az login
   az account set --subscription "<STAGING_SUBSCRIPTION_ID>"
   ```

2. **Prepare configuration files**
   ```powershell
   cd environments/staging
   Copy-Item staging.tfvars.example staging.tfvars
   # Edit staging.tfvars with real subscription_id, Entra ID group object IDs,
   # alert emails, proxy/firewall settings, and any existing_* resource IDs.
   ```
   *(Optional)* Configure remote state:
   ```powershell
   Copy-Item backend.hcl.example backend.hcl
   # Uncomment `backend "azurerm" {}` in versions.tf
   ```

3. **Initialize, Validate & Plan**
   ```powershell
   terraform init
   terraform validate
   terraform plan -var-file="staging.tfvars" -out=staging.tfplan
   ```

4. **Apply**
   ```powershell
   terraform apply staging.tfplan
   ```

5. **Run Post-Deployment Validation & Capture Evidence**
   Use the commands printed by `terraform output validation_commands` and record results in [docs/VALIDATION_EVIDENCE.md](docs/VALIDATION_EVIDENCE.md).

---

## Working With Parallel Task (`staging-environment-infra-setup-and-resource-provisioning`)

This stack works in **two modes**:
- **Standalone Mode (default):** All `create_*` flags are `true`, provisioning a complete isolated staging stack.
- **Integrated Mode:** Set any `create_resource_group`, `create_networking`, `create_data_factory`, `create_key_vault`, `create_monitoring`, or `create_storage_account` flag to `false` and supply the matching `existing_*` values from the parallel task.

> **Important Security Note:** When `storage_public_network_access_enabled = false` or `key_vault_public_network_access_enabled = false`, run Terraform from a self-hosted CI/CD agent inside the staging VNet (or peered hub VNet) so blob uploads and Key Vault secret provisioning succeed over Private Endpoints.
