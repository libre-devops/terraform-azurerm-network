terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    azurerm = {
      source = "hashicorp/azurerm"
      # 5.14.0 added advertised_gateway_prefixes to the virtual network.
      version = ">= 5.14.0, < 6.0.0"
    }
  }
}
