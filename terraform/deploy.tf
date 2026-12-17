# Reader on the subscription lets a plan resolve other repos' resources by
# data source. Contributor can't assign roles, so a looked-up group's role
# assignments still need a local apply.
resource "azurerm_role_assignment" "deploy" {
  for_each = local.deploy_resource_groups

  scope                = local.deploy_resource_group_ids[each.key]
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.state[each.value.consumer].principal_id
  principal_type       = "ServicePrincipal"
}

# prevent_destroy: deleting a group deletes everything in it.
resource "azurerm_resource_group" "deploy" {
  for_each = local.created_resource_groups

  name     = each.value.resource_group
  location = var.deploy_location
  tags = {
    environment = local.state_environment
    managed-by  = "terraform"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# repo-agent never deployed to this subscription, so its group is empty. The
# provider refuses to delete a group that isn't.
moved {
  from = azurerm_resource_group.deploy["repo-agent-rg-repoagent-dev"]
  to   = azurerm_resource_group.retired_repo_agent
}

removed {
  from = azurerm_resource_group.retired_repo_agent

  lifecycle {
    destroy = true
  }
}

# Can grant any role but those that grant roles; see local.rbac_admin_condition.
resource "azurerm_role_assignment" "deploy_rbac_admin" {
  for_each = local.created_resource_groups

  scope                = azurerm_resource_group.deploy[each.key].id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.state[each.value.consumer].principal_id
  principal_type       = "ServicePrincipal"
  condition_version    = "2.0"
  condition            = local.rbac_admin_condition
}

resource "azurerm_role_assignment" "deploy_reader" {
  for_each = local.deploy_consumers

  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.state[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Writing a container app also checks `join/action` on its environment, and
# no built-in role grants join without write on the environment itself.
resource "azurerm_role_definition" "container_app_environment_join" {
  count = length(local.join_container_app_environments) > 0 ? 1 : 0

  name        = "Container Apps Environment Joiner"
  scope       = data.azurerm_subscription.current.id
  description = "Run container apps and jobs on a Container Apps environment without changing it. Managed by jay-withers/github-repos."

  permissions {
    actions = [
      "Microsoft.App/managedEnvironments/read",
      "Microsoft.App/managedEnvironments/join/action",
    ]
  }

  assignable_scopes = [data.azurerm_subscription.current.id]
}

resource "azurerm_role_assignment" "deploy_join" {
  for_each = local.join_container_app_environments

  scope              = data.azurerm_container_app_environment.join[each.key].id
  role_definition_id = azurerm_role_definition.container_app_environment_join[0].role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.state[each.value.consumer].principal_id
  principal_type     = "ServicePrincipal"
}

# Write but not delete: the pipeline can create a lock but never remove one.
resource "azurerm_role_definition" "resource_lock_creator" {
  count = length(local.deploy_resource_groups) > 0 ? 1 : 0

  name        = "Resource Lock Creator"
  scope       = data.azurerm_subscription.current.id
  description = "Create management locks but never delete them. Managed by jay-withers/github-repos."

  permissions {
    actions = [
      "Microsoft.Authorization/locks/read",
      "Microsoft.Authorization/locks/write",
    ]
  }

  assignable_scopes = [data.azurerm_subscription.current.id]
}

resource "azurerm_role_assignment" "deploy_lock_creator" {
  for_each = local.deploy_resource_groups

  scope              = local.deploy_resource_group_ids[each.key]
  role_definition_id = azurerm_role_definition.resource_lock_creator[0].role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.state[each.value.consumer].principal_id
  principal_type     = "ServicePrincipal"
}

# Granted here because no pipeline identity may create role assignments.
resource "azurerm_role_assignment" "events_publisher" {
  for_each = local.event_consumers

  scope                = data.azurerm_monitor_data_collection_rule.events[0].id
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id         = azurerm_user_assigned_identity.state[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# The one grant to this repo's own apply identity: a data-plane right on one
# rule, nothing that widens what it can change.
resource "azurerm_role_assignment" "apply_events_publisher" {
  scope                = data.azurerm_monitor_data_collection_rule.events[0].id
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id         = data.azurerm_user_assigned_identity.apply.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "pipeline_events_publisher" {
  for_each = local.pipeline_event_repos

  scope                = data.azurerm_monitor_data_collection_rule.events[0].id
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id         = data.azurerm_user_assigned_identity.pipeline[each.key].principal_id
  principal_type       = "ServicePrincipal"
}
