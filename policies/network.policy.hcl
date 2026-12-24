# The secure default of this module's DDoS protection plan. In an HCP Terraform or Terraform Enterprise
# policy set it checks every azurerm_virtual_network in a plan, whichever module or resource block it
# comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.14.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_virtual_network" "ddos_plan_enabled" {
  enforcement_level = "advisory"

  enforce {
    # A network with no plan passes: the module leaves the plan to the caller.
    condition     = core::alltrue([for plan in attrs.ddos_protection_plan : plan.enable == true])
    error_message = "Set enable to true in ddos_protection_plan, so that the DDoS plan you attached protects the public IP addresses used in the network. If you do not want the plan, take the block out."
  }
}
