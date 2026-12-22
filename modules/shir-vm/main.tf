locals {
  effective_computer_name = coalesce(
    var.computer_name,
    substr(replace(upper(var.vm_name), "/[^A-Z0-9-]/", ""), 0, 15)
  )

  effective_admin_password = coalesce(
    var.admin_password,
    random_password.admin[0].result
  )

  file_uris = compact([
    var.install_script_blob_uri,
    var.validation_script_blob_uri
  ])

  validation_endpoints_csv = join(",", var.validation_endpoints)
  run_validation_flag      = var.validation_script_blob_uri != null ? "-RunValidation" : ""
  auto_update_flag         = var.shir_auto_update_enabled ? "true" : "false"

  install_command = join(" ", compact([
    "powershell.exe -NoProfile -ExecutionPolicy Bypass -File install-shir.ps1",
    "-AuthKey '${azurerm_data_factory_integration_runtime_self_hosted.this.primary_authorization_key}'",
    "-DownloadUrl '${var.shir_download_url}'",
    "-NodeName '${local.effective_computer_name}'",
    "-RemoteAccessPort ${var.shir_remote_access_port}",
    "-AutoUpdateEnabled '${local.auto_update_flag}'",
    var.proxy_server != "" ? "-ProxyServer '${var.proxy_server}'" : "",
    var.proxy_bypass_list != "" ? "-ProxyBypassList '${var.proxy_bypass_list}'" : "",
    local.validation_endpoints_csv != "" ? "-ValidationEndpoints '${local.validation_endpoints_csv}'" : "",
    local.run_validation_flag
  ]))
}

# Generate a strong break-glass local admin password when none is supplied
resource "random_password" "admin" {
  count            = var.admin_password == null ? 1 : 0
  length           = 24
  special          = true
  override_special = "!#$%&*()-_=+[]{}?"
  min_lower        = 4
  min_upper        = 4
  min_numeric      = 4
  min_special      = 2
}

# Self-Hosted Integration Runtime registered to the target Azure Data Factory
resource "azurerm_data_factory_integration_runtime_self_hosted" "this" {
  name            = var.shir_name
  data_factory_id = var.data_factory_id
  description     = var.shir_description
}

# Persist break-glass password and SHIR authorization keys in Key Vault (when enabled)
resource "azurerm_key_vault_secret" "vm_admin_password" {
  count        = var.enable_key_vault_secrets ? 1 : 0
  name         = "${var.name_prefix}-vm-admin-password"
  value        = local.effective_admin_password
  key_vault_id = var.key_vault_id
  content_type = "text/plain"
  tags         = var.tags
}

resource "azurerm_key_vault_secret" "shir_primary_key" {
  count        = var.enable_key_vault_secrets ? 1 : 0
  name         = "${var.name_prefix}-shir-primary-auth-key"
  value        = azurerm_data_factory_integration_runtime_self_hosted.this.primary_authorization_key
  key_vault_id = var.key_vault_id
  content_type = "text/plain"
  tags         = var.tags
}

resource "azurerm_key_vault_secret" "shir_secondary_key" {
  count        = var.enable_key_vault_secrets ? 1 : 0
  name         = "${var.name_prefix}-shir-secondary-auth-key"
  value        = azurerm_data_factory_integration_runtime_self_hosted.this.secondary_authorization_key
  key_vault_id = var.key_vault_id
  content_type = "text/plain"
  tags         = var.tags
}

# Private-only NIC (no public IP allowed)
resource "azurerm_network_interface" "this" {
  name                           = "nic-${var.vm_name}"
  location                       = var.location
  resource_group_name            = var.resource_group_name
  accelerated_networking_enabled = var.enable_accelerated_networking

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = var.private_ip_address != null ? "Static" : "Dynamic"
    private_ip_address            = var.private_ip_address
  }

  tags = var.tags
}

# Dedicated hardened Windows Server VM hosting SHIR
resource "azurerm_windows_virtual_machine" "this" {
  name                                                   = var.vm_name
  computer_name                                          = local.effective_computer_name
  resource_group_name                                    = var.resource_group_name
  location                                               = var.location
  size                                                   = var.vm_size
  zone                                                   = var.zone
  admin_username                                         = var.admin_username
  admin_password                                         = local.effective_admin_password
  network_interface_ids                                  = [azurerm_network_interface.this.id]
  provision_vm_agent                                     = true
  allow_extension_operations                             = true
  automatic_updates_enabled                              = true
  patch_mode                                             = "AutomaticByPlatform"
  patch_assessment_mode                                  = "AutomaticByPlatform"
  bypass_platform_safety_checks_on_user_schedule_enabled = false
  secure_boot_enabled                                    = true
  vtpm_enabled                                           = true
  encryption_at_host_enabled                             = var.enable_encryption_at_host

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    name                 = "osdisk-${var.vm_name}"
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_storage_account_type
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = var.source_image_reference.publisher
    offer     = var.source_image_reference.offer
    sku       = var.source_image_reference.sku
    version   = var.source_image_reference.version
  }

  # Managed boot diagnostics (zero unmanaged storage account required)
  boot_diagnostics {}

  tags = var.tags

  lifecycle {
    ignore_changes = [
      admin_password
    ]
  }
}

# Optional dedicated data disk for SHIR runtime logs, staging buffers, and diagnostics
resource "azurerm_managed_disk" "data" {
  count                = var.enable_data_disk ? 1 : 0
  name                 = "datadisk-${var.vm_name}-01"
  location             = var.location
  resource_group_name  = var.resource_group_name
  storage_account_type = "Premium_LRS"
  create_option        = "Empty"
  disk_size_gb         = var.data_disk_size_gb
  zone                 = var.zone
  tags                 = var.tags
}

resource "azurerm_virtual_machine_data_disk_attachment" "data" {
  count              = var.enable_data_disk ? 1 : 0
  managed_disk_id    = azurerm_managed_disk.data[0].id
  virtual_machine_id = azurerm_windows_virtual_machine.this.id
  lun                = 10
  caching            = "ReadWrite"
}

# Hardening: Microsoft Defender / IaaS Antimalware extension
resource "azurerm_virtual_machine_extension" "antimalware" {
  name                       = "IaaSAntimalware"
  virtual_machine_id         = azurerm_windows_virtual_machine.this.id
  publisher                  = "Microsoft.Azure.Security"
  type                       = "IaaSAntimalware"
  type_handler_version       = "1.3"
  auto_upgrade_minor_version = true

  settings = jsonencode({
    AntimalwareEnabled        = true
    RealtimeProtectionEnabled = true
    ScheduledScanSettings = {
      isEnabled = true
      day       = 7
      time      = 120
      scanType  = "Quick"
    }
    Exclusions = {
      Extensions = ""
      Paths      = "C:\\Program Files\\Microsoft Integration Runtime"
      Processes  = "diahost.exe;diawp.exe"
    }
  })

  tags = var.tags
}

# Access Control: Microsoft Entra ID login for Windows (RBAC-based RDP via Bastion)
resource "azurerm_virtual_machine_extension" "aad_login" {
  count                      = var.enable_entra_id_login ? 1 : 0
  name                       = "AADLoginForWindows"
  virtual_machine_id         = azurerm_windows_virtual_machine.this.id
  publisher                  = "Microsoft.Azure.ActiveDirectory"
  type                       = "AADLoginForWindows"
  type_handler_version       = "2.0"
  auto_upgrade_minor_version = true
  tags                       = var.tags
}

# Audit Logging & Telemetry: Azure Monitor Agent (AMA)
resource "azurerm_virtual_machine_extension" "ama" {
  name                       = "AzureMonitorWindowsAgent"
  virtual_machine_id         = azurerm_windows_virtual_machine.this.id
  publisher                  = "Microsoft.Azure.Monitor"
  type                       = "AzureMonitorWindowsAgent"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  automatic_upgrade_enabled  = true
  tags                       = var.tags
}

# Data Collection Rule for Windows Security Audit Logs, SHIR Event Logs & Performance Counters
resource "azurerm_monitor_data_collection_rule" "this" {
  name                = "dcr-${var.vm_name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  description         = "Collects Security audit events, SHIR operational logs, and VM performance metrics."

  destinations {
    log_analytics {
      workspace_resource_id = var.log_analytics_workspace_id
      name                  = "law-destination"
    }
  }

  data_sources {
    windows_event_log {
      name    = "shir-and-security-events"
      streams = ["Microsoft-Event"]
      x_path_queries = [
        # Administrative & logon audit events
        "Security!*[System[(EventID=4624 or EventID=4625 or EventID=4634 or EventID=4648 or EventID=4672 or EventID=4720 or EventID=4726 or EventID=4728 or EventID=4732 or EventID=4740)]]",
        # Application & System warnings/errors
        "Application!*[System[(Level=1 or Level=2 or Level=3)]]",
        "System!*[System[(Level=1 or Level=2 or Level=3)]]",
        # Self-Hosted Integration Runtime dedicated Windows Event channel
        "Connectors - Integration Runtime!*[System[(Level=1 or Level=2 or Level=3 or Level=4)]]"
      ]
    }

    performance_counter {
      name                          = "shir-perf-counters"
      streams                       = ["Microsoft-Perf"]
      sampling_frequency_in_seconds = 60
      counter_specifiers = [
        "\\Processor(_Total)\\% Processor Time",
        "\\Memory\\Available MBytes",
        "\\Memory\\% Committed Bytes In Use",
        "\\LogicalDisk(C:)\\% Free Space",
        "\\LogicalDisk(_Total)\\Avg. Disk sec/Transfer",
        "\\Network Interface(*)\\Bytes Total/sec"
      ]
    }
  }

  data_flow {
    streams      = ["Microsoft-Event", "Microsoft-Perf"]
    destinations = ["law-destination"]
  }

  tags = var.tags
}

resource "azurerm_monitor_data_collection_rule_association" "this" {
  name                    = "dcra-${var.vm_name}"
  target_resource_id      = azurerm_windows_virtual_machine.this.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.this.id
  description             = "Associates SHIR VM with audit logging and performance monitoring DCR."

  depends_on = [azurerm_virtual_machine_extension.ama]
}

# Least-privilege RBAC for VM Managed Identity to fetch bootstrap scripts without SAS tokens
resource "azurerm_role_assignment" "script_blob_reader" {
  count                = var.enable_script_storage_rbac ? 1 : 0
  scope                = var.script_storage_container_id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_windows_virtual_machine.this.identity[0].principal_id
}

# Automated SHIR installation, proxy setup, registration & connectivity validation
resource "azurerm_virtual_machine_extension" "install_shir" {
  name                       = "InstallAndRegisterSHIR"
  virtual_machine_id         = azurerm_windows_virtual_machine.this.id
  publisher                  = "Microsoft.Compute"
  type                       = "CustomScriptExtension"
  type_handler_version       = "1.10"
  auto_upgrade_minor_version = true

  protected_settings = jsonencode({
    fileUris         = local.file_uris
    managedIdentity  = {}
    commandToExecute = local.install_command
  })

  # Ensure monitoring, antimalware baseline, and script blob RBAC exist before SHIR registration
  depends_on = [
    azurerm_virtual_machine_extension.antimalware,
    azurerm_virtual_machine_extension.ama,
    azurerm_data_factory_integration_runtime_self_hosted.this,
    azurerm_role_assignment.script_blob_reader
  ]

  tags = var.tags
}

# Optional scheduled auto-shutdown for staging cost optimization
resource "azurerm_dev_test_global_vm_shutdown_schedule" "this" {
  count              = var.enable_auto_shutdown ? 1 : 0
  virtual_machine_id = azurerm_windows_virtual_machine.this.id
  location           = var.location
  enabled            = true

  daily_recurrence_time = var.auto_shutdown_time
  timezone              = var.auto_shutdown_timezone

  notification_settings {
    enabled         = var.auto_shutdown_notification_email != null
    time_in_minutes = 30
    email           = var.auto_shutdown_notification_email
  }

  tags = var.tags
}
