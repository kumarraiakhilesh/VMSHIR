resource "azurerm_log_analytics_workspace" "staging" {
  count               = var.create_monitoring ? 1 : 0
  name                = local.names.law
  location            = local.location
  resource_group_name = local.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  tags                = local.common_tags
}

# Audit & telemetry diagnostic settings for Staging Data Factory
resource "azurerm_monitor_diagnostic_setting" "adf" {
  count                      = var.create_data_factory ? 1 : 0
  name                       = "diag-adf-${local.env_short}"
  target_resource_id         = azurerm_data_factory.staging[0].id
  log_analytics_workspace_id = local.log_analytics_workspace_id

  enabled_log {
    category = "PipelineRuns"
  }
  enabled_log {
    category = "ActivityRuns"
  }
  enabled_log {
    category = "TriggerRuns"
  }
  enabled_log {
    category = "IntegrationRuntimeMetrics"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}

# Audit logging diagnostic settings for Staging Key Vault
resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  count                      = var.create_key_vault ? 1 : 0
  name                       = "diag-kv-${local.env_short}"
  target_resource_id         = azurerm_key_vault.staging[0].id
  log_analytics_workspace_id = local.log_analytics_workspace_id

  enabled_log {
    category = "AuditEvent"
  }
  enabled_log {
    category = "AzurePolicyEvaluationDetails"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}

# NSG rule event audit logging
resource "azurerm_monitor_diagnostic_setting" "nsg" {
  count                      = var.create_networking ? 1 : 0
  name                       = "diag-nsg-shir-${local.env_short}"
  target_resource_id         = azurerm_network_security_group.shir[0].id
  log_analytics_workspace_id = local.log_analytics_workspace_id

  enabled_log {
    category = "NetworkSecurityGroupEvent"
  }
  enabled_log {
    category = "NetworkSecurityGroupRuleCounter"
  }
}

# Operational alerting Action Group for Platform/Support team
resource "azurerm_monitor_action_group" "shir_alerts" {
  count               = length(var.alert_email_receivers) > 0 ? 1 : 0
  name                = local.names.action_group
  resource_group_name = local.resource_group_name
  short_name          = "shirstg"
  tags                = local.common_tags

  dynamic "email_receiver" {
    for_each = var.alert_email_receivers
    content {
      name                    = "receiver-${email_receiver.key}"
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }
}

# Alert: Sustained High CPU on Staging SHIR VM
resource "azurerm_monitor_metric_alert" "shir_high_cpu" {
  count               = length(var.alert_email_receivers) > 0 ? 1 : 0
  name                = "alert-shir-high-cpu-${local.env_short}"
  resource_group_name = local.resource_group_name
  scopes              = [module.shir_vm.vm_id]
  description         = "Triggers when staging SHIR VM CPU exceeds 85% for 15 minutes."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.common_tags

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = azurerm_monitor_action_group.shir_alerts[0].id
  }
}

# Alert: Low Available Memory on Staging SHIR VM (< 2 GB)
resource "azurerm_monitor_metric_alert" "shir_low_memory" {
  count               = length(var.alert_email_receivers) > 0 ? 1 : 0
  name                = "alert-shir-low-memory-${local.env_short}"
  resource_group_name = local.resource_group_name
  scopes              = [module.shir_vm.vm_id]
  description         = "Triggers when staging SHIR VM available memory drops below 2 GB."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.common_tags

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Available Memory Bytes"
    aggregation      = "Average"
    operator         = "LessThan"
    threshold        = 2147483648
  }

  action {
    action_group_id = azurerm_monitor_action_group.shir_alerts[0].id
  }
}

# Alert: Staging SHIR VM Availability Drop
resource "azurerm_monitor_metric_alert" "shir_vm_unavailable" {
  count               = length(var.alert_email_receivers) > 0 ? 1 : 0
  name                = "alert-shir-vm-unavailable-${local.env_short}"
  resource_group_name = local.resource_group_name
  scopes              = [module.shir_vm.vm_id]
  description         = "Triggers when staging SHIR VM availability falls below 1."
  severity            = 1
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = local.common_tags

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "VmAvailabilityMetric"
    aggregation      = "Average"
    operator         = "LessThan"
    threshold        = 1
  }

  action {
    action_group_id = azurerm_monitor_action_group.shir_alerts[0].id
  }
}
