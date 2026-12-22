resource "azurerm_resource_group" "staging" {
  count    = var.create_resource_group ? 1 : 0
  name     = local.names.rg
  location = var.location
  tags     = local.common_tags
}

resource "azurerm_virtual_network" "staging" {
  count               = var.create_networking ? 1 : 0
  name                = local.names.vnet
  location            = local.location
  resource_group_name = local.resource_group_name
  address_space       = var.vnet_address_space
  dns_servers         = length(var.dns_servers) > 0 ? var.dns_servers : null
  tags                = local.common_tags
}

resource "azurerm_subnet" "shir" {
  count                = var.create_networking ? 1 : 0
  name                 = local.names.snet_shir
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.staging[0].name
  address_prefixes     = [var.shir_subnet_cidr]
  service_endpoints = [
    "Microsoft.Storage",
    "Microsoft.KeyVault"
  ]
}

resource "azurerm_subnet" "private_endpoints" {
  count                = var.create_networking ? 1 : 0
  name                 = local.names.snet_pe
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.staging[0].name
  address_prefixes     = [var.private_endpoint_subnet_cidr]
}

resource "azurerm_subnet" "bastion" {
  count                = var.create_networking && var.create_bastion ? 1 : 0
  name                 = "AzureBastionSubnet"
  resource_group_name  = local.resource_group_name
  virtual_network_name = azurerm_virtual_network.staging[0].name
  address_prefixes     = [var.bastion_subnet_cidr]
}

# Strict least-privilege NSG for SHIR VM subnet
resource "azurerm_network_security_group" "shir" {
  count               = var.create_networking ? 1 : 0
  name                = local.names.nsg_shir
  location            = local.location
  resource_group_name = local.resource_group_name
  tags                = local.common_tags

  # Inbound: Allow RDP ONLY from approved management paths (Bastion / jumpbox CIDRs)
  dynamic "security_rule" {
    for_each = length(local.management_cidrs) > 0 ? [1] : []
    content {
      name                       = "Allow-RDP-Approved-Mgmt"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "3389"
      source_address_prefixes    = local.management_cidrs
      destination_address_prefix = var.shir_subnet_cidr
      description                = "Restrict RDP strictly to Azure Bastion and approved management CIDRs."
    }
  }

  # Inbound: Deny all other inbound traffic explicitly
  security_rule {
    name                       = "Deny-All-Other-Inbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
    description                = "Block all unapproved inbound traffic to the SHIR host."
  }

  # Outbound: Required Azure Data Factory control plane
  security_rule {
    name                       = "Allow-Outbound-DataFactory-443"
    priority                   = 100
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "DataFactory"
    description                = "Allow SHIR communication to Azure Data Factory control plane."
  }

  # Outbound: Azure Service Bus / Relay for ADF SHIR command channel
  security_rule {
    name                       = "Allow-Outbound-ServiceBus-443"
    priority                   = 110
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "ServiceBus"
    description                = "Allow SHIR HTTPS relay communication to Azure Service Bus."
  }

  # Outbound: Azure Key Vault
  security_rule {
    name                       = "Allow-Outbound-KeyVault-443"
    priority                   = 120
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "AzureKeyVault"
    description                = "Allow SHIR access to Azure Key Vault."
  }

  # Outbound: Azure Storage targets & bootstrap scripts
  security_rule {
    name                       = "Allow-Outbound-Storage-443"
    priority                   = 130
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "Storage"
    description                = "Allow SHIR access to approved Azure Storage targets."
  }

  # Outbound: Azure Monitor & Log Analytics endpoints
  security_rule {
    name                       = "Allow-Outbound-AzureMonitor-443"
    priority                   = 140
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "AzureMonitor"
    description                = "Allow Azure Monitor Agent telemetry and audit log upload."
  }

  # Outbound: Microsoft Entra ID authentication
  security_rule {
    name                       = "Allow-Outbound-EntraID-443"
    priority                   = 150
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "AzureActiveDirectory"
    description                = "Allow Managed Identity and Entra ID authentication."
  }

  # Outbound: Azure Resource Manager & Front Door (SHIR download/updates/diagnostics)
  security_rule {
    name                       = "Allow-Outbound-AzureResourceManager-443"
    priority                   = 160
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "AzureResourceManager"
    description                = "Allow Azure management control plane calls."
  }

  # Outbound: DNS resolution
  security_rule {
    name                       = "Allow-Outbound-DNS-53"
    priority                   = 170
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "53"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
    description                = "Allow DNS resolution to Azure or custom corporate DNS servers."
  }

  # Optional corporate proxy egress rule
  dynamic "security_rule" {
    for_each = var.proxy_cidr != null ? [1] : []
    content {
      name                       = "Allow-Outbound-CorpProxy"
      priority                   = 180
      direction                  = "Outbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "*"
      source_address_prefix      = "*"
      destination_address_prefix = var.proxy_cidr
      description                = "Allow outbound egress via approved corporate HTTP/HTTPS proxy."
    }
  }

  # Optional custom outbound rules for hybrid/on-prem sources (SQL, Oracle, SFTP, SMB)
  dynamic "security_rule" {
    for_each = var.additional_outbound_rules
    content {
      name                       = security_rule.value.name
      priority                   = security_rule.value.priority
      direction                  = "Outbound"
      access                     = "Allow"
      protocol                   = security_rule.value.protocol
      source_port_range          = "*"
      destination_port_range     = security_rule.value.destination_port_range
      source_address_prefix      = "*"
      destination_address_prefix = security_rule.value.destination_address_prefix
      description                = "Approved hybrid integration outbound dependency."
    }
  }

  # Optional strict deny-all egress (enable when UDR/Firewall or explicit proxy allows all required FQDNs)
  dynamic "security_rule" {
    for_each = var.strict_egress_firewall ? [1] : []
    content {
      name                       = "Deny-All-Other-Outbound"
      priority                   = 4096
      direction                  = "Outbound"
      access                     = "Deny"
      protocol                   = "*"
      source_port_range          = "*"
      destination_port_range     = "*"
      source_address_prefix      = "*"
      destination_address_prefix = "*"
      description                = "Enforce strict outbound allowlist for staging SHIR host."
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "shir" {
  count                     = var.create_networking ? 1 : 0
  subnet_id                 = azurerm_subnet.shir[0].id
  network_security_group_id = azurerm_network_security_group.shir[0].id
}

# Optional User-Defined Route (UDR) forcing outbound traffic through central Azure Firewall / NVA
resource "azurerm_route_table" "shir" {
  count               = var.create_networking && var.firewall_private_ip != null ? 1 : 0
  name                = local.names.rt_shir
  location            = local.location
  resource_group_name = local.resource_group_name
  tags                = local.common_tags

  route {
    name                   = "DefaultRoute-To-Firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.firewall_private_ip
  }
}

resource "azurerm_subnet_route_table_association" "shir" {
  count          = var.create_networking && var.firewall_private_ip != null ? 1 : 0
  subnet_id      = azurerm_subnet.shir[0].id
  route_table_id = azurerm_route_table.shir[0].id
}

# ---------------------------------------------------------------------------
# Private DNS Zones & Links (production-parity private name resolution)
# ---------------------------------------------------------------------------


locals {
  private_dns_zones = var.enable_private_endpoints ? {
    adf_portal = "privatelink.adf.azure.com"
    adf        = "privatelink.datafactory.azure.net"
    key_vault  = "privatelink.vaultcore.azure.net"
    blob       = "privatelink.blob.core.windows.net"
  } : {}
}

resource "azurerm_private_dns_zone" "this" {
  for_each            = local.private_dns_zones
  name                = each.value
  resource_group_name = local.resource_group_name
  tags                = local.common_tags
}


resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  for_each              = local.private_dns_zones
  name                  = "pdnslink-${each.key}-${local.env_short}"
  resource_group_name   = local.resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.this[each.key].name
  virtual_network_id    = local.vnet_id
  registration_enabled  = false
  tags                  = local.common_tags
}


resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  for_each              = local.private_dns_zones
  name                  = "pdnslink-${each.key}-${local.env_short}"
  resource_group_name   = local.resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.this[each.key].name
  virtual_network_id    = local.vnet_id
  registration_enabled  = false
  tags                  = local.common_tags
}

