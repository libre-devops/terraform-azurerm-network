# Plan-time tests for the module. The azurerm provider is mocked, so no credentials, no
# features block, and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  vnet_name         = "vnet-ldo-uks-tst-001"
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"
  address_space     = ["10.0.0.0/16"]
  subnets = {
    "snet-app-vnet-ldo-uks-tst-001" = {
      address_prefixes = ["10.0.1.0/24"]
    }
  }
}

run "creates_vnet_and_subnet" {
  command = plan

  assert {
    condition     = azurerm_virtual_network.this.name == "vnet-ldo-uks-tst-001"
    error_message = "The virtual network should use the requested name."
  }

  assert {
    condition     = length(azurerm_subnet.this) == length(var.subnets)
    error_message = "One subnet should be created per entry."
  }

  assert {
    condition     = output.subnet_ids_zipmap["snet-app-vnet-ldo-uks-tst-001"].name == "snet-app-vnet-ldo-uks-tst-001"
    error_message = "subnet_ids_zipmap should map each subnet name to a { name, id } object."
  }
}

run "parses_resource_group_id" {
  command = plan

  assert {
    condition     = output.resource_group_name == "rg-ldo-uks-tst-001"
    error_message = "resource_group_name should be parsed from resource_group_id."
  }

  assert {
    condition     = output.subscription_id == "00000000-0000-0000-0000-000000000000"
    error_message = "subscription_id should be parsed from resource_group_id."
  }
}

run "rejects_non_resource_group_id" {
  command = plan

  variables {
    resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/sa"
  }

  expect_failures = [var.resource_group_id]
}

run "subnet_secure_defaults" {
  command = plan

  assert {
    condition     = azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].private_endpoint_network_policies == "Enabled"
    error_message = "private_endpoint_network_policies should default to Enabled."
  }

  assert {
    condition     = azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].default_outbound_access_enabled == false
    error_message = "default_outbound_access_enabled should default to false."
  }
}

run "no_associations_without_ids" {
  command = plan

  assert {
    condition     = length(azurerm_subnet_network_security_group_association.this) == 0 && length(azurerm_subnet_route_table_association.this) == 0
    error_message = "No NSG or route table associations should be created when no ids are supplied."
  }
}

run "associations_created_when_ids_supplied" {
  command = plan

  variables {
    subnets = {
      "snet-app-vnet-ldo-uks-tst-001" = {
        address_prefixes = ["10.0.1.0/24"]
        delegations      = ["Microsoft.Web/serverFarms"]
      }
    }
    nsg_associations = {
      "snet-app-vnet-ldo-uks-tst-001" = "/subscriptions/0000/resourceGroups/rg/providers/Microsoft.Network/networkSecurityGroups/nsg-app"
    }
    route_table_associations = {
      "snet-app-vnet-ldo-uks-tst-001" = "/subscriptions/0000/resourceGroups/rg/providers/Microsoft.Network/routeTables/rt-app"
    }
  }

  assert {
    condition     = length(azurerm_subnet_network_security_group_association.this) == 1 && length(azurerm_subnet_route_table_association.this) == 1
    error_message = "An NSG and a route table association should be created when association maps are supplied."
  }
}

run "rejects_invalid_private_endpoint_network_policies" {
  command = plan

  variables {
    subnets = {
      "snet-bad" = {
        address_prefixes                  = ["10.0.1.0/24"]
        private_endpoint_network_policies = "Sometimes"
      }
    }
  }

  expect_failures = [var.subnets]
}

run "rejects_address_space_and_ip_address_pools_together" {
  command = plan

  variables {
    ip_address_pools = [{ id = "/subscriptions/0000/resourceGroups/rg/providers/Microsoft.Network/networkManagers/nm/ipamPools/pool", number_of_ip_addresses = "256" }]
  }

  expect_failures = [var.address_space]
}

run "rejects_short_vnet_name" {
  command = plan

  variables {
    vnet_name = "v"
  }

  expect_failures = [var.vnet_name]
}

run "rejects_flow_timeout_out_of_range" {
  command = plan

  variables {
    flow_timeout_in_minutes = 60
  }

  expect_failures = [var.flow_timeout_in_minutes]
}

# azurerm 5 replaced the subnet's service_endpoints list with service_endpoint blocks; the module's
# input follows it, so each entry must reach the resource as a block.
run "service_endpoint_blocks_reach_subnet" {
  command = plan

  variables {
    subnets = {
      "snet-app-vnet-ldo-uks-tst-001" = {
        address_prefixes = ["10.0.1.0/24"]
        service_endpoint = [
          { service = "Microsoft.Storage", network_identifier = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/networkSecurityPerimeters/nsp" },
          { service = "Microsoft.KeyVault" },
        ]
      }
    }
  }

  assert {
    condition     = length(azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].service_endpoint) == 2
    error_message = "Each service_endpoint entry should become a service_endpoint block."
  }

  assert {
    condition     = azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].service_endpoint[0].service == "Microsoft.Storage"
    error_message = "service_endpoint[*].service should reach the subnet."
  }

  assert {
    condition     = azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].service_endpoint[0].network_identifier == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/networkSecurityPerimeters/nsp"
    error_message = "service_endpoint[*].network_identifier should reach the subnet."
  }

  assert {
    condition     = azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].service_endpoint[1].network_identifier == null
    error_message = "network_identifier should stay unset when not given."
  }
}

run "no_service_endpoints_by_default" {
  command = plan

  assert {
    condition     = length(azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].service_endpoint) == 0
    error_message = "A subnet should have no service_endpoint blocks unless asked."
  }
}

run "rejects_unknown_service_endpoint" {
  command = plan

  variables {
    subnets = {
      "snet-app-vnet-ldo-uks-tst-001" = {
        address_prefixes = ["10.0.1.0/24"]
        service_endpoint = [{ service = "Microsoft.Nonsense" }]
      }
    }
  }

  expect_failures = [var.subnets]
}

run "advertised_gateway_prefixes_reach_vnet" {
  command = plan

  variables {
    advertised_gateway_prefixes = ["10.0.0.0/20"]
  }

  assert {
    condition     = azurerm_virtual_network.this.advertised_gateway_prefixes == toset(["10.0.0.0/20"])
    error_message = "advertised_gateway_prefixes should reach the virtual network."
  }
}

run "advertised_gateway_prefixes_unset_by_default" {
  command = plan

  assert {
    condition     = azurerm_virtual_network.this.advertised_gateway_prefixes == null
    error_message = "advertised_gateway_prefixes should be left unset by default."
  }
}

run "rejects_empty_advertised_gateway_prefixes" {
  command = plan

  variables {
    advertised_gateway_prefixes = []
  }

  expect_failures = [var.advertised_gateway_prefixes]
}

run "timeouts_reach_resources" {
  command = plan

  variables {
    timeouts = { create = "45m", delete = "40m" }
    subnets = {
      "snet-app-vnet-ldo-uks-tst-001" = {
        address_prefixes                 = ["10.0.1.0/24"]
        timeouts                         = { update = "20m" }
        nsg_association_timeouts         = { create = "15m" }
        route_table_association_timeouts = { delete = "25m" }
      }
    }
    nsg_associations = {
      "snet-app-vnet-ldo-uks-tst-001" = "/subscriptions/0000/resourceGroups/rg/providers/Microsoft.Network/networkSecurityGroups/nsg-app"
    }
    route_table_associations = {
      "snet-app-vnet-ldo-uks-tst-001" = "/subscriptions/0000/resourceGroups/rg/providers/Microsoft.Network/routeTables/rt-app"
    }
  }

  assert {
    condition     = azurerm_virtual_network.this.timeouts.create == "45m" && azurerm_virtual_network.this.timeouts.delete == "40m"
    error_message = "The virtual network's timeouts should reach the resource."
  }

  assert {
    condition     = azurerm_virtual_network.this.timeouts.read == null && azurerm_virtual_network.this.timeouts.update == null
    error_message = "Timeouts the caller leaves out should stay unset, so the provider's defaults apply."
  }

  assert {
    condition     = azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].timeouts.update == "20m"
    error_message = "A subnet's timeouts should reach the subnet."
  }

  assert {
    condition     = azurerm_subnet_network_security_group_association.this["snet-app-vnet-ldo-uks-tst-001"].timeouts.create == "15m"
    error_message = "nsg_association_timeouts should reach the NSG association."
  }

  assert {
    condition     = azurerm_subnet_route_table_association.this["snet-app-vnet-ldo-uks-tst-001"].timeouts.delete == "25m"
    error_message = "route_table_association_timeouts should reach the route table association."
  }
}

run "timeouts_unset_by_default" {
  command = plan

  assert {
    condition     = azurerm_virtual_network.this.timeouts.create == null && azurerm_subnet.this["snet-app-vnet-ldo-uks-tst-001"].timeouts.create == null
    error_message = "No timeout should be set unless the caller sets one."
  }
}

run "rejects_the_4x_service_endpoints_key" {
  command = plan

  variables {
    subnets = {
      "snet-app" = {
        address_prefixes  = ["10.0.1.0/24"]
        service_endpoints = ["Microsoft.Storage"]
      }
    }
  }

  expect_failures = [var.subnets]
}

run "allows_two_ip_address_pools" {
  command = plan

  variables {
    address_space = []
    ip_address_pools = [
      { id = "/subscriptions/0000/resourceGroups/rg/providers/Microsoft.Network/networkManagers/nm/ipamPools/v4", number_of_ip_addresses = "256" },
      { id = "/subscriptions/0000/resourceGroups/rg/providers/Microsoft.Network/networkManagers/nm/ipamPools/v6", number_of_ip_addresses = "256" },
    ]
  }

  assert {
    condition     = length(azurerm_virtual_network.this.ip_address_pool) == 2
    error_message = "Both IP address pools should reach the virtual network."
  }
}
