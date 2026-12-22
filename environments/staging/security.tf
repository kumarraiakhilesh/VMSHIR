# Hardened Staging Key Vault with RBAC authorization, soft delete, and purge protection
resource "azurerm_key_vault" "staging" {
  count                         = var.create_key_vault ? 1 : 0
  name                          = local.names.kv
  location                      = local.location
  resource_group_name           = local.resource_group_name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  soft_delete_retention_days    = 90
  purge_protection_enabled      = true
  public_network_access_enabled = var.key_vault_public_network_access_enabled

  network_acls {
    bypass         = "AzureServices"
    default_action = var.key_vault_public_network_access_enabled ? "Allow" : "Deny"
  }

  tags = local.common_tags
}

resource "azurerm_private_endpoint" "key_vault" {
  count               = var.enable_private_endpoints && var.create_key_vault && local.private_endpoint_subnet_id != null ? 1 : 0
  name                = "pe-${local.names.kv}"
  location            = local.location
  resource_group_name = local.resource_group_name
  subnet_id           = local.private_endpoint_subnet_id
  tags                = local.common_tags

  private_service_connection {
    name                           = "psc-${local.names.kv}"
    private_connection_resource_id = azurerm_key_vault.staging[0].id
    is_manual_connection           = false
    subresource_names              = ["vault"]
  }

  private_dns_zone_group {
    name                 = "pdzg-key-vault"
    private_dns_zone_ids = [azurerm_private_dns_zone.this["key_vault"].id]
  }
}

# Allow the deploying principal to write bootstrap secrets (admin password & SHIR auth keys)
resource "azurerm_role_assignment" "deployer_kv_secrets_officer" {
  count                = var.create_key_vault ? 1 : 0
  scope                = azurerm_key_vault.staging[0].id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Least-privilege RBAC for SHIR VM Managed Identity to read Key Vault secrets
resource "azurerm_role_assignment" "shir_vm_kv_secrets_user" {
  count                = var.create_key_vault ? 1 : 0
  scope                = azurerm_key_vault.staging[0].id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = module.shir_vm.vm_principal_id
}

# Least-privilege RBAC for ADF Managed Identity to read Key Vault secrets
resource "azurerm_role_assignment" "adf_kv_secrets_user" {
  count                = var.create_key_vault ? 1 : 0
  scope                = azurerm_key_vault.staging[0].id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = local.data_factory_principal_id
}

# Access Control: Restrict VM administrative access to authorized platform/support group
resource "azurerm_role_assignment" "authorized_vm_admins" {
  count                = var.authorized_admin_group_object_id != null ? 1 : 0
  scope                = module.shir_vm.vm_id
  role_definition_name = "Virtual Machine Administrator Login"
  principal_id         = var.authorized_admin_group_object_id
}

resource "azurerm_role_assignment" "authorized_adf_admins" {
  count                = var.authorized_admin_group_object_id != null ? 1 : 0
  scope                = local.data_factory_id
  role_definition_name = "Data Factory Contributor"
  principal_id         = var.authorized_admin_group_object_id
}

# Access Control: Read-only operational visibility for authorized support/platform readers
resource "azurerm_role_assignment" "authorized_vm_readers" {
  count                = var.authorized_reader_group_object_id != null ? 1 : 0
  scope                = module.shir_vm.vm_id
  role_definition_name = "Reader"
  principal_id         = var.authorized_reader_group_object_id
}
