# Created by scripts/bootstrap-state.ps1, not Terraform: shared keys are off,
# so a resource would need a data-plane role on an account that doesn't exist.
data "azurerm_subscription" "current" {}

data "azurerm_resource_group" "state" {
  name = var.resource_group_name
}

data "azurerm_storage_account" "state" {
  name                = var.storage_account_name
  resource_group_name = data.azurerm_resource_group.state.name
}

data "azurerm_resource_group" "deploy" {
  for_each = local.looked_up_resource_groups

  name = each.value.resource_group
}

data "azurerm_container_app_environment" "join" {
  for_each = local.join_container_app_environments

  name                = each.value.name
  resource_group_name = each.value.resource_group
}

data "github_user" "owner" {
  username = "jay-withers"
}

# Looked up only when needed, so a plan never depends on the platform.
data "azurerm_monitor_data_collection_endpoint" "events" {
  count = length(local.event_consumers) + length(local.pipeline_event_repos) > 0 ? 1 : 0

  name                = var.events_ingestion.endpoint_name
  resource_group_name = var.events_ingestion.resource_group
}

data "azurerm_monitor_data_collection_rule" "events" {
  count = length(local.event_consumers) + length(local.pipeline_event_repos) > 0 ? 1 : 0

  name                = var.events_ingestion.rule_name
  resource_group_name = var.events_ingestion.resource_group
}

# Created by scripts/bootstrap-state.ps1, never here, so an apply can't change
# the rights it applies with.
data "azurerm_user_assigned_identity" "apply" {
  name                = local.apply_identity_name
  resource_group_name = data.azurerm_resource_group.state.name
}

data "azurerm_user_assigned_identity" "pipeline" {
  for_each = { for key, p in var.pipeline_environments : key => p if p.identity != null }

  name                = each.value.identity.name
  resource_group_name = each.value.identity.resource_group
}
