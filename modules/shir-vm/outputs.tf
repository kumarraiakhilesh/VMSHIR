output "vm_id" {
  description = "Resource ID of the dedicated SHIR staging VM."
  value       = azurerm_windows_virtual_machine.this.id
}

output "vm_name" {
  description = "Azure resource name of the SHIR VM."
  value       = azurerm_windows_virtual_machine.this.name
}

output "computer_name" {
  description = "Windows NetBIOS hostname of the SHIR host."
  value       = azurerm_windows_virtual_machine.this.computer_name
}

output "private_ip_address" {
  description = "Private IP address assigned to the SHIR VM NIC."
  value       = azurerm_network_interface.this.private_ip_address
}

output "vm_principal_id" {
  description = "System-assigned Managed Identity principal ID of the SHIR VM."
  value       = azurerm_windows_virtual_machine.this.identity[0].principal_id
}

output "shir_id" {
  description = "Resource ID of the Azure Data Factory Self-Hosted Integration Runtime."
  value       = azurerm_data_factory_integration_runtime_self_hosted.this.id
}

output "shir_name" {
  description = "Name of the Self-Hosted Integration Runtime."
  value       = azurerm_data_factory_integration_runtime_self_hosted.this.name
}

output "shir_primary_auth_key_secret_id" {
  description = "Key Vault Secret ID storing the SHIR primary authorization key (null if Key Vault secrets disabled)."
  value       = var.enable_key_vault_secrets ? azurerm_key_vault_secret.shir_primary_key[0].id : null
}

output "shir_secondary_auth_key_secret_id" {
  description = "Key Vault Secret ID storing the SHIR secondary authorization key (null if Key Vault secrets disabled)."
  value       = var.enable_key_vault_secrets ? azurerm_key_vault_secret.shir_secondary_key[0].id : null
}

output "dcr_id" {
  description = "Resource ID of the Azure Monitor Data Collection Rule attached to the SHIR VM."
  value       = azurerm_monitor_data_collection_rule.this.id
}
