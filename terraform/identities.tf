# A managed identity, not an app registration: needs no Entra app rights.
resource "azurerm_user_assigned_identity" "state" {
  for_each = var.state_consumers

  name                = local.names.user_assigned_identity[each.key]
  location            = var.location
  resource_group_name = data.azurerm_resource_group.state.name
  tags = {
    owner     = "jay"
    component = "identity"
  }
}

resource "azurerm_federated_identity_credential" "state" {
  for_each = local.state_federated_credentials

  name      = each.key
  parent_id = azurerm_user_assigned_identity.state[each.value.consumer].id

  resource_group_name = data.azurerm_resource_group.state.name
  audience            = ["api://AzureADTokenExchange"]
  issuer              = "https://token.actions.githubusercontent.com"
  subject             = each.value.subject
}
