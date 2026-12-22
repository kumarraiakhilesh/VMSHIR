variable "subscription_id" {
  description = "Target Azure Subscription ID for the staging environment."
  type        = string
  default     = null
}

variable "location" {
  description = "Azure region for staging resources."
  type        = string
  default     = "centralindia"
}

variable "project" {
  description = "Short project/platform identifier used in resource naming."
  type        = string
  default     = "dp"
}

variable "environment" {
  description = "Environment name (fixed to staging for this stack)."
  type        = string
  default     = "staging"
  validation {
    condition     = var.environment == "staging"
    error_message = "This root configuration is dedicated to the staging environment."
  }
}

variable "owner" {
  description = "Owning team email or DL for governance and support ownership."
  type        = string
  default     = "data-platform-team@company.com"
}

variable "cost_center" {
  description = "Cost center tag for staging environment chargeback."
  type        = string
  default     = "data-platform-staging"
}

variable "target_quarter" {
  description = "Delivery target quarter aligned with the user story."
  type        = string
  default     = "2026-Q3"
}

# ---------------------------------------------------------------------------
# Integration toggles for parallel task:
#   staging-environment-infra-setup-and-resource-provisioning
# Set to false and supply existing_* variables when provisioned separately.
# ---------------------------------------------------------------------------

variable "create_resource_group" {
  description = "Create a dedicated staging resource group (set false to use existing_resource_group_name)."
  type        = bool
  default     = true
}

variable "existing_resource_group_name" {
  description = "Name of pre-existing staging resource group when create_resource_group = false."
  type        = string
  default     = null
}

variable "create_networking" {
  description = "Create staging VNet, subnets, NSG, and optional route table."
  type        = bool
  default     = true
}

variable "existing_shir_subnet_id" {
  description = "Existing private SHIR subnet ID when create_networking = false."
  type        = string
  default     = null
}

variable "existing_private_endpoint_subnet_id" {
  description = "Existing Private Endpoint subnet ID when create_networking = false and enable_private_endpoints = true."
  type        = string
  default     = null
}

variable "existing_vnet_id" {
  description = "Existing VNet ID when create_networking = false (used for Private DNS Zone links)."
  type        = string
  default     = null
}

variable "create_bastion" {
  description = "Deploy Azure Bastion as the approved private management path (no Public IP on SHIR VM)."
  type        = bool
  default     = true
}

variable "create_data_factory" {
  description = "Create the staging Azure Data Factory instance (set false to use existing_data_factory_id)."
  type        = bool
  default     = true
}

variable "existing_data_factory_name" {
  description = "Name of existing staging ADF when create_data_factory = false."
  type        = string
  default     = null
}

variable "existing_data_factory_rg_name" {
  description = "Resource group name of existing staging ADF when create_data_factory = false."
  type        = string
  default     = null
}

variable "create_key_vault" {
  description = "Create the staging Key Vault with RBAC, soft delete, and purge protection."
  type        = bool
  default     = true
}

variable "existing_key_vault_id" {
  description = "Existing Key Vault ID when create_key_vault = false."
  type        = string
  default     = null
}

variable "create_monitoring" {
  description = "Create staging Log Analytics Workspace (set false to use existing_log_analytics_workspace_id)."
  type        = bool
  default     = true
}

variable "existing_log_analytics_workspace_id" {
  description = "Existing Log Analytics Workspace ID when create_monitoring = false."
  type        = string
  default     = null
}

variable "create_storage_account" {
  description = "Create staging Storage Account for scripts and validation targets."
  type        = bool
  default     = true
}

variable "existing_storage_account_name" {
  description = "Existing Storage Account name when create_storage_account = false."
  type        = string
  default     = null
}

variable "existing_storage_account_rg_name" {
  description = "Resource group of existing Storage Account when create_storage_account = false."
  type        = string
  default     = null
}

# ---------------------------------------------------------------------------
# Networking, DNS, Firewall & Proxy
# ---------------------------------------------------------------------------

variable "vnet_address_space" {
  description = "Address space for the staging virtual network."
  type        = list(string)
  default     = ["10.20.0.0/16"]
}

variable "shir_subnet_cidr" {
  description = "Dedicated subnet CIDR for the staging SHIR VM."
  type        = string
  default     = "10.20.1.0/24"
}

variable "private_endpoint_subnet_cidr" {
  description = "Dedicated subnet CIDR for Private Endpoints (ADF, Key Vault, Storage)."
  type        = string
  default     = "10.20.2.0/24"
}

variable "bastion_subnet_cidr" {
  description = "Dedicated CIDR for AzureBastionSubnet (minimum /26)."
  type        = string
  default     = "10.20.3.0/26"
}

variable "approved_management_cidrs" {
  description = "Additional approved management CIDRs allowed to reach RDP (3389) on the SHIR VM (e.g., corporate jumpbox/VPN). AzureBastionSubnet is included automatically when created."
  type        = list(string)
  default     = []
}

variable "dns_servers" {
  description = "Optional custom DNS server IPs for hybrid name resolution. Empty uses Azure-provided DNS."
  type        = list(string)
  default     = []
}

variable "firewall_private_ip" {
  description = "Optional Azure Firewall or NVA private IP to route 0.0.0.0/0 egress via a User-Defined Route (UDR)."
  type        = string
  default     = null
}

variable "strict_egress_firewall" {
  description = "When true, adds a DenyAllOutbound NSG rule below the explicit SHIR Azure Service Tag allow rules."
  type        = bool
  default     = false
}

variable "enable_private_endpoints" {
  description = "Provision Private Endpoints and Private DNS Zones for ADF, Key Vault, and Blob Storage."
  type        = bool
  default     = true
}

variable "storage_public_network_access_enabled" {
  description = "Allow public endpoint access on the staging storage account (for initial Terraform blob upload from CI/local runner)."
  type        = bool
  default     = true
}

variable "key_vault_public_network_access_enabled" {
  description = "Allow public endpoint access on staging Key Vault (set false when Terraform runs from a private VNet agent)."
  type        = bool
  default     = true
}

variable "proxy_server" {
  description = "Optional corporate HTTP/HTTPS proxy URL for SHIR outbound traffic."
  type        = string
  default     = ""
}

variable "proxy_cidr" {
  description = "Optional proxy CIDR added to NSG outbound allow rule when proxy_server is used."
  type        = string
  default     = null
}

variable "proxy_bypass_list" {
  description = "Semicolon-separated proxy bypass list."
  type        = string
  default     = "localhost;127.0.0.1;169.254.169.254;*.internal.cloudapp.net"
}

variable "additional_outbound_rules" {
  description = "Optional custom NSG outbound rules for hybrid/on-premises data sources (e.g., SQL 1433, SFTP 22)."
  type = list(object({
    name                       = string
    priority                   = number
    protocol                   = string
    destination_port_range     = string
    destination_address_prefix = string
  }))
  default = []
}

# ---------------------------------------------------------------------------
# SHIR VM Sizing, Hardening & Access Control
# ---------------------------------------------------------------------------

variable "vm_size" {
  description = "Staging SHIR VM SKU aligned with production baseline."
  type        = string
  default     = "Standard_D4s_v5"
}

variable "vm_zone" {
  description = "Optional availability zone (1, 2, or 3)."
  type        = string
  default     = null
}

variable "os_disk_size_gb" {
  description = "OS disk size in GB."
  type        = number
  default     = 128
}

variable "enable_data_disk" {
  description = "Attach dedicated data disk for SHIR logs and staging buffers."
  type        = bool
  default     = true
}

variable "data_disk_size_gb" {
  description = "Dedicated data disk size in GB."
  type        = number
  default     = 128
}

variable "enable_encryption_at_host" {
  description = "Enable EncryptionAtHost (requires feature registration in subscription)."
  type        = bool
  default     = false
}

variable "enable_entra_id_login" {
  description = "Enable Microsoft Entra ID RBAC login for Windows."
  type        = bool
  default     = true
}

variable "shir_download_url" {
  description = "SHIR installer MSI URL (Microsoft official link or internal mirror)."
  type        = string
  default     = "https://go.microsoft.com/fwlink/?linkid=839822"
}

variable "shir_auto_update_enabled" {
  description = "Enable SHIR automatic updates."
  type        = bool
  default     = true
}

variable "authorized_admin_group_object_id" {
  description = "Microsoft Entra ID object ID of the authorized platform/support group granted VM admin access."
  type        = string
  default     = null
}

variable "authorized_reader_group_object_id" {
  description = "Microsoft Entra ID object ID of the authorized support/data engineering group granted read/monitoring access."
  type        = string
  default     = null
}

variable "enable_auto_shutdown" {
  description = "Enable daily scheduled auto-shutdown for staging cost control."
  type        = bool
  default     = false
}

variable "auto_shutdown_time" {
  description = "Daily auto-shutdown time in HHmm format."
  type        = string
  default     = "2000"
}

# ---------------------------------------------------------------------------
# Monitoring, Alerts & Validation Pipeline
# ---------------------------------------------------------------------------

variable "log_retention_days" {
  description = "Log Analytics Workspace retention period in days for staging audit logs."
  type        = number
  default     = 90
  validation {
    condition     = var.log_retention_days >= 30 && var.log_retention_days <= 730
    error_message = "Log retention must be between 30 and 730 days."
  }
}

variable "alert_email_receivers" {
  description = "Email addresses notified by staging SHIR VM health alerts."
  type        = list(string)
  default     = []
}

variable "create_validation_pipeline" {
  description = "Create a controlled ADF validation linked service, datasets, and pipeline (pl_stg_shir_validation) executed via SHIR."
  type        = bool
  default     = true
}

variable "extra_validation_endpoints" {
  description = "Additional FQDNs (e.g., on-prem source hosts or private endpoints) tested during SHIR connectivity validation."
  type        = list(string)
  default     = []
}

variable "extra_tags" {
  description = "Additional governance tags merged with common staging tags."
  type        = map(string)
  default     = {}
}
