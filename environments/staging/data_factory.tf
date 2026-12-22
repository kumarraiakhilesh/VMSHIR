resource "azurerm_data_factory" "staging" {
  count                           = var.create_data_factory ? 1 : 0
  name                            = local.names.adf
  location                        = local.location
  resource_group_name             = local.resource_group_name
  managed_virtual_network_enabled = true
  public_network_enabled          = !var.enable_private_endpoints

  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}

resource "azurerm_private_endpoint" "adf" {
  count               = var.enable_private_endpoints && var.create_data_factory && local.has_private_endpoint_subnet ? 1 : 0
  name                = "pe-${local.names.adf}"
  location            = local.location
  resource_group_name = local.resource_group_name
  subnet_id           = local.private_endpoint_subnet_id
  tags                = local.common_tags

  private_service_connection {
    name                           = "psc-${local.names.adf}"
    private_connection_resource_id = azurerm_data_factory.staging[0].id
    is_manual_connection           = false
    subresource_names              = ["dataFactory"]
  }

  private_dns_zone_group {
    name                 = "pdzg-adf"
    private_dns_zone_ids = [azurerm_private_dns_zone.this["adf"].id]
  }
}

resource "azurerm_private_endpoint" "adf_portal" {
  count               = var.enable_private_endpoints && var.create_data_factory && local.has_private_endpoint_subnet ? 1 : 0
  name                = "pe-${local.names.adf}-portal"
  location            = local.location
  resource_group_name = local.resource_group_name
  subnet_id           = local.private_endpoint_subnet_id
  tags                = local.common_tags

  private_service_connection {
    name                           = "psc-${local.names.adf}-portal"
    private_connection_resource_id = azurerm_data_factory.staging[0].id
    is_manual_connection           = false
    subresource_names              = ["portal"]
  }

  private_dns_zone_group {
    name                 = "pdzg-adf-portal"
    private_dns_zone_ids = [azurerm_private_dns_zone.this["adf_portal"].id]
  }
}

# Deploy the dedicated hardened staging VM + Self-Hosted Integration Runtime
module "shir_vm" {
  source = "../../modules/shir-vm"

  name_prefix                 = "${var.project}-stg"
  environment                 = var.environment
  location                    = local.location
  resource_group_name         = local.resource_group_name
  subnet_id                   = local.shir_subnet_id
  data_factory_id             = local.data_factory_id
  shir_name                   = local.names.shir
  shir_description            = "Staging Self-Hosted Integration Runtime for pre-production hybrid data ingestion validation."
  vm_name                     = local.names.vm
  computer_name               = local.names.vm_computer
  vm_size                     = var.vm_size
  zone                        = var.vm_zone
  os_disk_size_gb             = var.os_disk_size_gb
  enable_data_disk            = var.enable_data_disk
  data_disk_size_gb           = var.data_disk_size_gb
  enable_encryption_at_host   = var.enable_encryption_at_host
  enable_entra_id_login       = var.enable_entra_id_login
  enable_key_vault_secrets    = local.has_key_vault
  key_vault_id                = local.key_vault_id
  log_analytics_workspace_id  = local.log_analytics_workspace_id
  enable_script_storage_rbac  = true
  script_storage_container_id = azurerm_storage_container.scripts.id
  install_script_blob_uri     = azurerm_storage_blob.install_shir.url
  validation_script_blob_uri  = azurerm_storage_blob.validate_shir.url
  shir_download_url           = var.shir_download_url
  shir_auto_update_enabled    = var.shir_auto_update_enabled
  proxy_server                = var.proxy_server
  proxy_bypass_list           = var.proxy_bypass_list
  validation_endpoints        = local.validation_endpoints
  enable_auto_shutdown        = var.enable_auto_shutdown
  auto_shutdown_time          = var.auto_shutdown_time
  tags                        = local.common_tags

  depends_on = [
    azurerm_role_assignment.deployer_kv_secrets_officer,
    azurerm_subnet_network_security_group_association.shir
  ]
}

# ---------------------------------------------------------------------------
# Controlled Connectivity & Pipeline Validation Task (executes over SHIR)
# ---------------------------------------------------------------------------

resource "azurerm_data_factory_linked_service_azure_blob_storage" "validation_shir" {
  count                    = var.create_validation_pipeline ? 1 : 0
  name                     = "ls_blob_shir_validation_${local.env_short}"
  data_factory_id          = local.data_factory_id
  integration_runtime_name = module.shir_vm.shir_name
  service_endpoint         = local.storage_primary_blob_ep
  use_managed_identity     = true
  description              = "Validation Blob Storage linked service routed through the staging SHIR."

  depends_on = [azurerm_role_assignment.adf_validation_blob_contributor]
}

resource "azurerm_data_factory_dataset_binary" "validation_source" {
  count               = var.create_validation_pipeline ? 1 : 0
  name                = "ds_shir_validation_input_${local.env_short}"
  data_factory_id     = local.data_factory_id
  linked_service_name = azurerm_data_factory_linked_service_azure_blob_storage.validation_shir[0].name

  azure_blob_storage_location {
    container = azurerm_storage_container.validation[0].name
    path      = "input"
    filename  = "shir-healthcheck.txt"
  }
}

resource "azurerm_data_factory_dataset_binary" "validation_sink" {
  count               = var.create_validation_pipeline ? 1 : 0
  name                = "ds_shir_validation_output_${local.env_short}"
  data_factory_id     = local.data_factory_id
  linked_service_name = azurerm_data_factory_linked_service_azure_blob_storage.validation_shir[0].name

  azure_blob_storage_location {
    container = azurerm_storage_container.validation[0].name
    path      = "output"
    filename  = "shir-healthcheck.txt"
  }
}

resource "azurerm_data_factory_pipeline" "shir_validation" {
  count           = var.create_validation_pipeline ? 1 : 0
  name            = "pl_stg_shir_validation"
  data_factory_id = local.data_factory_id
  description     = "Controlled staging validation pipeline confirming SHIR connectivity and copy execution."

  activities_json = jsonencode([
    {
      name = "CopyHealthcheckViaSHIR"
      type = "Copy"
      typeProperties = {
        source = {
          type = "BinarySource"
          storeSettings = {
            type      = "AzureBlobStorageReadSettings"
            recursive = false
          }
        }
        sink = {
          type = "BinarySink"
          storeSettings = {
            type = "AzureBlobStorageWriteSettings"
          }
        }
      }
      inputs = [
        {
          referenceName = azurerm_data_factory_dataset_binary.validation_source[0].name
          type          = "DatasetReference"
        }
      ]
      outputs = [
        {
          referenceName = azurerm_data_factory_dataset_binary.validation_sink[0].name
          type          = "DatasetReference"
        }
      ]
    }
  ])
}
