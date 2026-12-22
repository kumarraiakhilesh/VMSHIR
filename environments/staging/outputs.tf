output "resource_group_name" {
  description = "Staging resource group name."
  value       = local.resource_group_name
}

output "data_factory_name" {
  description = "Target staging Azure Data Factory name."
  value       = local.data_factory_name
}

output "data_factory_id" {
  description = "Target staging Azure Data Factory resource ID."
  value       = local.data_factory_id
}

output "shir_name" {
  description = "Self-Hosted Integration Runtime name in staging ADF."
  value       = module.shir_vm.shir_name
}

output "shir_id" {
  description = "Self-Hosted Integration Runtime resource ID."
  value       = module.shir_vm.shir_id
}

output "shir_vm_name" {
  description = "Dedicated staging SHIR VM name."
  value       = module.shir_vm.vm_name
}

output "shir_vm_computer_name" {
  description = "Windows NetBIOS hostname of the SHIR host."
  value       = module.shir_vm.computer_name
}

output "shir_vm_private_ip" {
  description = "Private IP address of the staging SHIR VM (no public IP attached)."
  value       = module.shir_vm.private_ip_address
}

output "shir_vm_id" {
  description = "Resource ID of the staging SHIR VM."
  value       = module.shir_vm.vm_id
}

output "log_analytics_workspace_id" {
  description = "Log Analytics Workspace ID collecting SHIR audit logs and performance telemetry."
  value       = local.log_analytics_workspace_id
}

output "key_vault_id" {
  description = "Staging Key Vault ID storing break-glass credentials and SHIR authorization keys."
  value       = local.key_vault_id
}

output "storage_account_name" {
  description = "Staging Storage Account name hosting bootstrap scripts and validation payloads."
  value       = local.storage_account_name
}

output "validation_pipeline_name" {
  description = "Controlled staging validation ADF pipeline name (null if disabled)."
  value       = var.create_validation_pipeline ? azurerm_data_factory_pipeline.shir_validation[0].name : null
}

output "validation_commands" {
  description = "Quick Azure CLI verification commands to collect Definition of Done evidence."
  value = {
    check_shir_status = "az datafactory integration-runtime get-status --resource-group ${local.resource_group_name} --factory-name ${local.data_factory_name} --name ${module.shir_vm.shir_name}"
    trigger_pipeline  = var.create_validation_pipeline ? "az datafactory pipeline create-run --resource-group ${local.resource_group_name} --factory-name ${local.data_factory_name} --name ${azurerm_data_factory_pipeline.shir_validation[0].name}" : "disabled"
    fetch_report      = "az vm run-command invoke --resource-group ${local.resource_group_name} --name ${module.shir_vm.vm_name} --command-id RunPowerShellScript --scripts 'Get-Content C:\\Logs\\shir-validation-report.json'"
  }
}
