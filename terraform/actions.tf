# No protection rules: PR plan jobs run here too.
resource "github_repository_environment" "state" {
  for_each = var.state_consumers

  repository  = github_repository.this[split("/", each.value.github_repo)[1]].name
  environment = local.state_environment
}

resource "github_actions_environment_variable" "state" {
  for_each = local.state_github_variables

  repository    = github_repository_environment.state[each.value.consumer].repository
  environment   = github_repository_environment.state[each.value.consumer].environment
  variable_name = each.value.name
  value         = each.value.value
}

resource "github_actions_environment_variable" "events" {
  for_each = local.events_github_variables

  repository    = github_repository_environment.state[each.value.consumer].repository
  environment   = github_repository_environment.state[each.value.consumer].environment
  variable_name = each.value.name
  value         = each.value.value
}

resource "github_actions_environment_secret" "operator" {
  #checkov:skip=CKV_GIT_4:The operator's details are personal, not credentials, and var.operator is in state anyway
  for_each = local.operator_github_secrets

  repository  = github_repository_environment.state[each.value.consumer].repository
  environment = github_repository_environment.state[each.value.consumer].environment
  secret_name = each.value.name
  value       = each.value.value
}

# Main only, so a branch can neither log in as the apply identity nor read
# TF_GITHUB_TOKEN. That secret is set by hand: a value Terraform sets lands in
# state.
resource "github_repository_environment" "apply" {
  repository  = github_repository.this["github-repos"].name
  environment = local.apply_environment

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "apply_main" {
  repository     = github_repository_environment.apply.repository
  environment    = github_repository_environment.apply.environment
  branch_pattern = "main"
}

# TF_VAR_OPERATOR and TF_GITHUB_TOKEN are set by hand (terraform/README.md).
resource "github_actions_environment_variable" "apply" {
  for_each = {
    AZURE_CLIENT_ID           = data.azurerm_user_assigned_identity.apply.client_id
    AZURE_TENANT_ID           = data.azurerm_subscription.current.tenant_id
    AZURE_SUBSCRIPTION_ID     = data.azurerm_subscription.current.subscription_id
    EVENTS_INGESTION_ENDPOINT = data.azurerm_monitor_data_collection_endpoint.events[0].logs_ingestion_endpoint
    EVENTS_DCR_IMMUTABLE_ID   = data.azurerm_monitor_data_collection_rule.events[0].immutable_id
  }

  repository    = github_repository_environment.apply.repository
  environment   = github_repository_environment.apply.environment
  variable_name = each.key
  value         = each.value
}

resource "github_repository_environment" "consumer_apply" {
  for_each = local.apply_consumers

  repository  = github_repository_environment.state[each.key].repository
  environment = local.apply_environment

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "consumer_apply_main" {
  for_each = local.apply_consumers

  repository     = github_repository_environment.consumer_apply[each.key].repository
  environment    = github_repository_environment.consumer_apply[each.key].environment
  branch_pattern = "main"
}

resource "github_actions_environment_variable" "consumer_apply" {
  for_each = {
    for key, v in merge(local.state_github_variables, local.events_github_variables) : key => v
    if contains(local.apply_consumers, v.consumer)
  }

  repository    = github_repository_environment.consumer_apply[each.value.consumer].repository
  environment   = github_repository_environment.consumer_apply[each.value.consumer].environment
  variable_name = each.value.name
  value         = each.value.value
}

resource "github_repository_environment" "pipeline" {
  for_each = var.pipeline_environments

  repository  = github_repository.this[each.key].name
  environment = each.value.environment

  dynamic "deployment_branch_policy" {
    for_each = each.value.main_only ? [1] : []

    content {
      protected_branches     = false
      custom_branch_policies = true
    }
  }
}

resource "github_repository_environment_deployment_policy" "pipeline_main" {
  for_each = { for key, p in var.pipeline_environments : key => p if p.main_only }

  repository     = github_repository_environment.pipeline[each.key].repository
  environment    = github_repository_environment.pipeline[each.key].environment
  branch_pattern = "main"
}

resource "github_actions_environment_secret" "pipeline_operator" {
  #checkov:skip=CKV_GIT_4:The operator's details are personal, not credentials, and var.operator is in state anyway
  for_each = local.pipeline_operator_secrets

  repository  = github_repository_environment.pipeline[each.value.repo].repository
  environment = github_repository_environment.pipeline[each.value.repo].environment
  secret_name = each.value.name
  value       = each.value.value
}

resource "github_actions_environment_variable" "pipeline" {
  for_each = local.pipeline_github_variables

  repository    = github_repository_environment.pipeline[each.value.repo].repository
  environment   = github_repository_environment.pipeline[each.value.repo].environment
  variable_name = each.value.name
  value         = each.value.value
}
