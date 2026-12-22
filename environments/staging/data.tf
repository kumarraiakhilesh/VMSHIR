data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "existing" {
  count = var.create_resource_group ? 0 : 1
  name  = var.existing_resource_group_name
}

data "azurerm_data_factory" "existing" {
  count               = var.create_data_factory ? 0 : 1
  name                = var.existing_data_factory_name
  resource_group_name = var.existing_data_factory_rg_name
}

data "azurerm_storage_account" "existing" {
  count               = var.create_storage_account ? 0 : 1
  name                = var.existing_storage_account_name
  resource_group_name = var.existing_storage_account_rg_name
}
