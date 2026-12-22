# Approved private management path: Azure Bastion (zero public IP on SHIR VM)
resource "azurerm_public_ip" "bastion" {
  count               = var.create_networking && var.create_bastion ? 1 : 0
  name                = local.names.bastion_pip
  location            = local.location
  resource_group_name = local.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.common_tags
}

resource "azurerm_bastion_host" "staging" {
  count               = var.create_networking && var.create_bastion ? 1 : 0
  name                = local.names.bastion
  location            = local.location
  resource_group_name = local.resource_group_name
  sku                 = "Basic"
  tags                = local.common_tags

  ip_configuration {
    name                 = "configuration"
    subnet_id            = azurerm_subnet.bastion[0].id
    public_ip_address_id = azurerm_public_ip.bastion[0].id
  }
}

resource "azurerm_monitor_diagnostic_setting" "bastion" {
  count                      = var.create_networking && var.create_bastion ? 1 : 0
  name                       = "diag-bastion-${local.env_short}"
  target_resource_id         = azurerm_bastion_host.staging[0].id
  log_analytics_workspace_id = local.log_analytics_workspace_id

  enabled_log {
    category = "BastionAuditLogs"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}
