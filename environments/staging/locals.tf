resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

locals {
  env_short = "stg"
  suffix    = random_string.suffix.result

  resource_group_name = var.create_resource_group ? azurerm_resource_group.staging[0].name : data.azurerm_resource_group.existing[0].name
  location            = var.create_resource_group ? azurerm_resource_group.staging[0].location : data.azurerm_resource_group.existing[0].location

  # Plan-time-known booleans for count/for_each (avoids "Invalid count argument")
  has_vnet                    = var.create_networking || var.existing_vnet_id != null
  has_private_endpoint_subnet = var.create_networking || var.existing_private_endpoint_subnet_id != null
  has_key_vault               = var.create_key_vault || var.existing_key_vault_id != null

  vnet_id                    = var.create_networking ? azurerm_virtual_network.staging[0].id : var.existing_vnet_id
  shir_subnet_id             = var.create_networking ? azurerm_subnet.shir[0].id : var.existing_shir_subnet_id
  private_endpoint_subnet_id = var.create_networking ? azurerm_subnet.private_endpoints[0].id : var.existing_private_endpoint_subnet_id
  data_factory_id            = var.create_data_factory ? azurerm_data_factory.staging[0].id : data.azurerm_data_factory.existing[0].id
  data_factory_name          = var.create_data_factory ? azurerm_data_factory.staging[0].name : data.azurerm_data_factory.existing[0].name
  data_factory_principal_id  = var.create_data_factory ? azurerm_data_factory.staging[0].identity[0].principal_id : data.azurerm_data_factory.existing[0].identity[0].principal_id
  key_vault_id               = var.create_key_vault ? azurerm_key_vault.staging[0].id : var.existing_key_vault_id
  log_analytics_workspace_id = var.create_monitoring ? azurerm_log_analytics_workspace.staging[0].id : var.existing_log_analytics_workspace_id
  storage_account_id         = var.create_storage_account ? azurerm_storage_account.staging[0].id : data.azurerm_storage_account.existing[0].id
  storage_account_name       = var.create_storage_account ? azurerm_storage_account.staging[0].name : data.azurerm_storage_account.existing[0].name
  storage_primary_blob_ep    = var.create_storage_account ? azurerm_storage_account.staging[0].primary_blob_endpoint : data.azurerm_storage_account.existing[0].primary_blob_endpoint

  names = {
    rg           = "rg-${var.project}-shir-${local.env_short}"
    vnet         = "vnet-${var.project}-data-${local.env_short}"
    snet_shir    = "snet-shir-${local.env_short}"
    snet_pe      = "snet-pe-${local.env_short}"
    nsg_shir     = "nsg-shir-${local.env_short}"
    rt_shir      = "rt-shir-${local.env_short}"
    bastion      = "bas-${var.project}-${local.env_short}"
    bastion_pip  = "pip-bas-${var.project}-${local.env_short}"
    law          = "law-${var.project}-shir-${local.env_short}-${local.suffix}"
    kv           = substr("kv-${var.project}-shir-${local.env_short}-${local.suffix}", 0, 24)
    sa           = substr(lower(replace("st${var.project}shir${local.env_short}${local.suffix}", "-", "")), 0, 24)
    adf          = "adf-${var.project}-hybrid-${local.env_short}-${local.suffix}"
    shir         = "ir-${var.project}-selfhosted-${local.env_short}"
    vm           = "vm-${var.project}-shir-${local.env_short}-01"
    vm_computer  = substr(upper(replace("${var.project}SHIRSTG01", "-", "")), 0, 15)
    action_group = "ag-${var.project}-shir-${local.env_short}"
  }

  management_cidrs = distinct(compact(concat(
    var.create_networking && var.create_bastion ? [var.bastion_subnet_cidr] : [],
    var.approved_management_cidrs
  )))

  validation_endpoints = distinct(concat(
    [
      "${local.storage_account_name}.blob.core.windows.net",
      "${var.location}.datafactory.azure.net"
    ],
    var.create_key_vault ? ["${local.names.kv}.vault.azure.net"] : [],
    var.extra_validation_endpoints
  ))

  common_tags = merge(
    {
      Environment   = var.environment
      Project       = var.project
      Workload      = "ADF-SelfHosted-IR"
      Owner         = var.owner
      CostCenter    = var.cost_center
      TargetQuarter = var.target_quarter
      ManagedBy     = "Terraform"
      ParallelStory = "staging-environment-infra-setup-and-resource-provisioning"
    },
    var.extra_tags
  )
}
