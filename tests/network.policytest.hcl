policytest {
  targets = ["network.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "azurerm_virtual_network" "module_defaults" {
  attrs = {
    ddos_protection_plan = []
  }
}

# What the module sends when it is given only the id of a plan.
resource "azurerm_virtual_network" "plan_enabled" {
  attrs = {
    ddos_protection_plan = [{ enable = true }]
  }
}

resource "azurerm_virtual_network" "plan_attached_but_off" {
  expect_failure = true
  attrs = {
    ddos_protection_plan = [{ enable = false }]
  }
}
