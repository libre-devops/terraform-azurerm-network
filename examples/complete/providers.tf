provider "azurerm" {
  features {}

  storage_use_azuread = true
  use_oidc            = true

  # azurerm 5 registers no resource providers by default: list the ones this example uses.
  resource_providers_to_register = ["Microsoft.Network"]
}
