resource "azurerm_storage_account" "staging" {
  count                            = var.create_storage_account ? 1 : 0
  name                             = local.names.sa
  resource_group_name              = local.resource_group_name
  location                         = local.location
  account_tier                     = "Standard"
  account_replication_type         = "LRS"
  min_tls_version                  = "TLS1_2"
  allow_nested_items_to_be_public  = false
  https_traffic_only_enabled       = true
  shared_access_key_enabled        = true
  public_network_access_enabled    = var.storage_public_network_access_enabled
  cross_tenant_replication_enabled = false

  blob_properties {
    versioning_enabled = true
    delete_retention_policy {
      days = 14
    }
  }

  tags = local.common_tags
}

resource "azurerm_private_endpoint" "storage_blob" {
  count               = var.enable_private_endpoints && var.create_storage_account && local.private_endpoint_subnet_id != null ? 1 : 0
  name                = "pe-${local.names.sa}-blob"
  location            = local.location
  resource_group_name = local.resource_group_name
  subnet_id           = local.private_endpoint_subnet_id
  tags                = local.common_tags

  private_service_connection {
    name                           = "psc-${local.names.sa}-blob"
    private_connection_resource_id = azurerm_storage_account.staging[0].id
    is_manual_connection           = false
    subresource_names              = ["blob"]
  }

  private_dns_zone_group {
    name                 = "pdzg-storage-blob"
    private_dns_zone_ids = [azurerm_private_dns_zone.this["blob"].id]
  }
}

# Private container for SHIR bootstrap and validation scripts (accessed via VM Managed Identity)
resource "azurerm_storage_container" "scripts" {
  name                  = "shir-scripts"
  storage_account_id    = local.storage_account_id
  container_access_type = "private"
}

resource "azurerm_storage_blob" "install_shir" {
  name                   = "install-shir.ps1"
  storage_account_name   = local.storage_account_name
  storage_container_name = azurerm_storage_container.scripts.name
  type                   = "Block"
  content_type           = "text/plain"
  source                 = "${path.module}/../../modules/shir-vm/scripts/install-shir.ps1"
  content_md5            = filemd5("${path.module}/../../modules/shir-vm/scripts/install-shir.ps1")
}

resource "azurerm_storage_blob" "validate_shir" {
  name                   = "validate-shir-connectivity.ps1"
  storage_account_name   = local.storage_account_name
  storage_container_name = azurerm_storage_container.scripts.name
  type                   = "Block"
  content_type           = "text/plain"
  source                 = "${path.module}/../../modules/shir-vm/scripts/validate-shir-connectivity.ps1"
  content_md5            = filemd5("${path.module}/../../modules/shir-vm/scripts/validate-shir-connectivity.ps1")
}

# Private container for controlled SHIR connectivity & pipeline validation task
resource "azurerm_storage_container" "validation" {
  count                 = var.create_validation_pipeline ? 1 : 0
  name                  = "shir-validation"
  storage_account_id    = local.storage_account_id
  container_access_type = "private"
}

resource "azurerm_storage_blob" "validation_marker" {
  count                  = var.create_validation_pipeline ? 1 : 0
  name                   = "input/shir-healthcheck.txt"
  storage_account_name   = local.storage_account_name
  storage_container_name = azurerm_storage_container.validation[0].name
  type                   = "Block"
  content_type           = "text/plain"
  source_content         = "STAGING SHIR VALIDATION PAYLOAD - Environment=${var.environment} - ManagedBy=Terraform\n"
}

# Grant staging ADF Managed Identity least-privilege access to validation container
resource "azurerm_role_assignment" "adf_validation_blob_contributor" {
  count                = var.create_validation_pipeline ? 1 : 0
  scope                = azurerm_storage_container.validation[0].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = local.data_factory_principal_id
}
