variable "name_prefix" {
  description = "Naming prefix for SHIR VM module resources (for example: stg-shir)."
  type        = string
}

variable "environment" {
  description = "Deployment environment label (for example: staging, production)."
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod", "production"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod, production."
  }
}

variable "location" {
  description = "Azure region for the SHIR virtual machine and supporting resources."
  type        = string
}

variable "resource_group_name" {
  description = "Name of the resource group where the SHIR VM and related resources are deployed."
  type        = string
}

variable "subnet_id" {
  description = "Subnet ID for the SHIR VM NIC (must be a private subnet with approved egress paths)."
  type        = string
}

variable "data_factory_id" {
  description = "Resource ID of the target Azure Data Factory instance."
  type        = string
}

variable "shir_name" {
  description = "Name of the Self-Hosted Integration Runtime in Azure Data Factory."
  type        = string
}

variable "shir_description" {
  description = "Description of the Self-Hosted Integration Runtime."
  type        = string
  default     = "Managed Self-Hosted Integration Runtime for hybrid data ingestion."
}

variable "vm_name" {
  description = "Azure resource name for the dedicated SHIR VM."
  type        = string
}

variable "computer_name" {
  description = "Windows NetBIOS computer name (max 15 characters). Defaults to a sanitized prefix of vm_name if omitted."
  type        = string
  default     = null
  validation {
    condition     = var.computer_name == null ? true : can(regex("^[A-Za-z0-9-]{1,15}$", var.computer_name))
    error_message = "Windows computer_name must be 1 to 15 alphanumeric characters or hyphens."
  }
}

variable "vm_size" {
  description = "VM SKU sizing aligned with production baseline (recommended minimum Standard_D4s_v5 for staging)."
  type        = string
  default     = "Standard_D4s_v5"
}

variable "zone" {
  description = "Optional Availability Zone (1, 2, or 3). Leave null if regional placement is required."
  type        = string
  default     = null
}

variable "admin_username" {
  description = "Local administrator username for break-glass/initial provisioning."
  type        = string
  default     = "shiradmin"
}

variable "admin_password" {
  description = "Optional explicit local admin password. When null, a cryptographically strong password is generated and stored in Key Vault."
  type        = string
  default     = null
  sensitive   = true
}

variable "source_image_reference" {
  description = "Approved Windows Server OS baseline image reference."
  type = object({
    publisher = string
    offer     = string
    sku       = string
    version   = string
  })
  default = {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-azure-edition"
    version   = "latest"
  }
}

variable "os_disk_size_gb" {
  description = "OS disk size in GB."
  type        = number
  default     = 128
  validation {
    condition     = var.os_disk_size_gb >= 127
    error_message = "Windows Server OS disk size must be at least 127 GB."
  }
}

variable "os_disk_storage_account_type" {
  description = "Managed OS disk SKU."
  type        = string
  default     = "Premium_LRS"
}

variable "enable_data_disk" {
  description = "Attach a dedicated managed data disk for SHIR logs, staging buffers, and diagnostics."
  type        = bool
  default     = true
}

variable "data_disk_size_gb" {
  description = "Size of the dedicated data disk in GB."
  type        = number
  default     = 128
}

variable "enable_encryption_at_host" {
  description = "Enable Azure EncryptionAtHost (requires the Microsoft.Compute/EncryptionAtHost subscription feature)."
  type        = bool
  default     = false
}

variable "enable_entra_id_login" {
  description = "Install AADLoginForWindows extension for centralized Microsoft Entra ID RBAC RDP logins."
  type        = bool
  default     = true
}

variable "private_ip_address" {
  description = "Optional static private IP address for the VM NIC within subnet_id."
  type        = string
  default     = null
}

variable "enable_accelerated_networking" {
  description = "Enable Accelerated Networking on the VM NIC for improved hybrid throughput."
  type        = bool
  default     = true
}

variable "enable_key_vault_secrets" {
  description = "Store break-glass VM admin password and SHIR authorization keys in Key Vault. Must be known at plan time."
  type        = bool
  default     = false
}

variable "key_vault_id" {
  description = "Optional Key Vault ID to store break-glass VM admin password and SHIR authorization keys."
  type        = string
  default     = null
}

variable "log_analytics_workspace_id" {
  description = "Resource ID of the Log Analytics Workspace for Azure Monitor Agent (audit logs & metrics)."
  type        = string
}

variable "install_script_blob_uri" {
  description = "Private Azure Blob URI for scripts/install-shir.ps1 (accessed via VM Managed Identity)."
  type        = string
}

variable "validation_script_blob_uri" {
  description = "Optional private Azure Blob URI for scripts/validate-shir-connectivity.ps1."
  type        = string
  default     = null
}

variable "enable_script_storage_rbac" {
  description = "Grant the VM Managed Identity least-privilege Storage Blob Data Reader on script_storage_container_id. Must be known at plan time."
  type        = bool
  default     = false
}

variable "script_storage_container_id" {
  description = "Optional Azure Storage container ID hosting bootstrap scripts."
  type        = string
  default     = null
}

variable "shir_download_url" {
  description = "SHIR installer MSI download URL (official Microsoft evergreen link or approved internal mirror)."
  type        = string
  default     = "https://go.microsoft.com/fwlink/?linkid=839822"
}

variable "shir_auto_update_enabled" {
  description = "Enable SHIR automatic updates aligned to the scheduled maintenance window."
  type        = bool
  default     = true
}

variable "shir_remote_access_port" {
  description = "Remote access port for SHIR high-availability nodes (kept internal to VNet)."
  type        = number
  default     = 8060
}

variable "proxy_server" {
  description = "Optional corporate HTTP/HTTPS proxy URL for SHIR egress (for example: http://proxy.corp.local:8080)."
  type        = string
  default     = ""
}

variable "proxy_bypass_list" {
  description = "Optional semicolon-separated proxy bypass list."
  type        = string
  default     = "localhost;127.0.0.1;169.254.169.254;*.internal.cloudapp.net"
}

variable "validation_endpoints" {
  description = "Optional list of hostnames (FQDNs) checked by validate-shir-connectivity.ps1 over TCP 443."
  type        = list(string)
  default     = []
}

variable "enable_auto_shutdown" {
  description = "Enable daily scheduled VM auto-shutdown for cost control (recommended false during continuous validation)."
  type        = bool
  default     = false
}

variable "auto_shutdown_time" {
  description = "Daily auto-shutdown time in HHmm format when enable_auto_shutdown is true."
  type        = string
  default     = "2000"
}

variable "auto_shutdown_timezone" {
  description = "Windows timezone ID for auto-shutdown schedule."
  type        = string
  default     = "India Standard Time"
}

variable "auto_shutdown_notification_email" {
  description = "Email address notified before scheduled auto-shutdown."
  type        = string
  default     = null
}

variable "tags" {
  description = "Common tags applied to all resources."
  type        = map(string)
  default     = {}
}
