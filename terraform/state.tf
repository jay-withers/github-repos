resource "azurerm_storage_container" "self" {
  #checkov:skip=CKV2_AZURE_21:Blob logging is an account setting, and the account is scripts/bootstrap-state.ps1's, not this module's.
  name                  = "github-repos"
  storage_account_id    = data.azurerm_storage_account.state.id
  container_access_type = "private"

  lifecycle {
    prevent_destroy = true
  }
}

moved {
  from = azurerm_storage_container.consumer["github-repos"]
  to   = azurerm_storage_container.self
}

# Through the control plane (storage_account_id), so Contributor is enough.
# prevent_destroy: each holds another repo's state; remove it from state and
# delete it by hand if that is really meant.
resource "azurerm_storage_container" "consumer" {
  #checkov:skip=CKV2_AZURE_21:Blob logging is an account setting, and the account is scripts/bootstrap-state.ps1's, not this module's.
  for_each = var.state_consumers

  name                  = each.key
  storage_account_id    = data.azurerm_storage_account.state.id
  container_access_type = "private"

  lifecycle {
    prevent_destroy = true
  }
}

# Forgotten, not deleted: deleting a container deletes any state in it.
moved {
  from = azurerm_storage_container.consumer["repo-agent"]
  to   = azurerm_storage_container.retired_repo_agent
}

removed {
  from = azurerm_storage_container.retired_repo_agent

  lifecycle {
    destroy = false
  }
}

# principal_type set explicitly: looking a just-created identity up in Entra
# fails intermittently.
resource "azurerm_role_assignment" "state_access" {
  for_each = var.state_consumers

  scope                = azurerm_storage_container.consumer[each.key].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.state[each.key].principal_id
  principal_type       = "ServicePrincipal"
}
