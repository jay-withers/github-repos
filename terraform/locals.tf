locals {
  repo_defaults = {
    has_issues      = true
    has_projects    = true
    has_wiki        = true
    has_discussions = false

    visibility = "public"

    allow_squash_merge = true
    allow_merge_commit = false
    allow_rebase_merge = false
    allow_auto_merge   = true

    delete_branch_on_merge      = true
    squash_merge_commit_title   = "COMMIT_OR_PR_TITLE"
    squash_merge_commit_message = "COMMIT_MESSAGES"

    # Non-provider patterns aren't declared: GitHub doesn't offer them on
    # user-owned repos, so any value is a diff on every plan.
    secret_scanning                 = "enabled"
    secret_scanning_push_protection = "enabled"
  }

  # The live ruleset's require_extra_approval_for_unattributed_changes isn't
  # exposed by the provider, so it's left as GitHub set it.
  ruleset_defaults = {
    allowed_merge_methods             = ["squash"]
    required_approving_review_count   = 0
    dismiss_stale_reviews_on_push     = true
    require_code_owner_review         = false
    require_last_push_approval        = false
    required_review_thread_resolution = true
  }

  # Medium and below would block on too many judgement calls to be a gate.
  code_scanning_thresholds = {
    security_alerts = "high_or_higher"
    alerts          = "errors"
  }

  # Inert on a user-owned account (GitHub honours bypass_actors only for
  # orgs), but kept so it works if the account moves to one.
  admin_role_id   = 5
  renovate_app_id = 2740

  # Plan and apply both, unless a consumer sets `apply_environment`.
  state_environment = "dev"

  # Main only, so branch code never holds subscription-wide rights.
  apply_environment   = "apply"
  apply_identity_name = "uai-github-repos-apply-${local.state_environment}"

  # Credential names can't contain ":" or "/", so the key is the name and the
  # value the subject. Keys are never parsed back apart.
  deploy_resource_groups = merge([
    for key, c in var.state_consumers : {
      for rg in c.deploy_resource_groups : "${key}-${rg}" => {
        consumer       = key
        resource_group = rg
        create         = c.create_resource_groups
      }
    }
  ]...)

  created_resource_groups   = { for k, v in local.deploy_resource_groups : k => v if v.create }
  looked_up_resource_groups = { for k, v in local.deploy_resource_groups : k => v if !v.create }

  deploy_resource_group_ids = merge(
    { for k, _ in local.created_resource_groups : k => azurerm_resource_group.deploy[k].id },
    { for k, _ in local.looked_up_resource_groups : k => data.azurerm_resource_group.deploy[k].id },
  )

  # Microsoft's "Allow most roles, but don't allow others to assign roles"
  # example: anything but Owner, RBAC Administrator and User Access
  # Administrator. `write` is checked on the request and `delete` on the
  # existing assignment, so both halves are needed.
  privileged_role_ids  = "8e3af657-a8ff-443c-a75c-2fe8c4bcb635, f58310d9-a9f6-439a-9e8d-f62e7b41a168, 18d7d88d-d35e-4fb5-a5c3-7773c20a72d9"
  rbac_admin_condition = <<-EOT
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
     )
     OR
     (
      @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAllValues:GuidNotEquals {${local.privileged_role_ids}}
     )
    )
    AND
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})
     )
     OR
     (
      @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAllValues:GuidNotEquals {${local.privileged_role_ids}}
     )
    )
  EOT

  deploy_consumers = toset([for key, c in var.state_consumers : key if length(c.deploy_resource_groups) > 0])

  apply_consumers = toset([for key, c in var.state_consumers : key if c.apply_environment])

  event_consumers = toset([for key, c in var.state_consumers : key if c.send_events])

  pipeline_event_repos = toset([for key, p in var.pipeline_environments : key if p.send_events])

  pipeline_github_variables = merge([
    for key, p in var.pipeline_environments : {
      for name, value in merge(
        p.identity != null ? {
          AZURE_CLIENT_ID       = data.azurerm_user_assigned_identity.pipeline[key].client_id
          AZURE_TENANT_ID       = data.azurerm_subscription.current.tenant_id
          AZURE_SUBSCRIPTION_ID = data.azurerm_subscription.current.subscription_id
        } : {},
        p.gcp != null ? merge(
          { GCP_WORKLOAD_IDENTITY_PROVIDER = p.gcp.workload_identity_provider },
          p.gcp.service_account != null ? { GCP_SERVICE_ACCOUNT = p.gcp.service_account } : {},
          p.gcp.events_project != null ? { GCP_EVENTS_PROJECT = p.gcp.events_project } : {},
        ) : {},
        p.aws != null ? {
          AWS_ROLE_ARN = p.aws.role_arn
          AWS_REGION   = p.aws.region
        } : {},
        p.send_events ? {
          EVENTS_INGESTION_ENDPOINT = data.azurerm_monitor_data_collection_endpoint.events[0].logs_ingestion_endpoint
          EVENTS_DCR_IMMUTABLE_ID   = data.azurerm_monitor_data_collection_rule.events[0].immutable_id
        } : {}
        ) : "${key}-${name}" => {
        repo  = key
        name  = name
        value = value
      }
    }
  ]...)

  pipeline_operator_secrets = merge([
    for key, p in var.pipeline_environments : {
      for name, value in local.operator_values : "${key}-${name}" => {
        repo  = key
        name  = name
        value = value
      }
    } if p.operator_secrets
  ]...)

  join_container_app_environments = merge([
    for key, c in var.state_consumers : {
      for env in c.join_container_app_environments : "${key}-${env.resource_group}-${env.name}" => {
        consumer       = key
        resource_group = env.resource_group
        name           = env.name
      }
    }
  ]...)

  # Every consumer's token carries the immutable subject form; the readable
  # repo:<owner>/<repo> form fails with AADSTS700213.
  state_federated_credentials = merge([
    for key, c in var.state_consumers : {
      for name, subject in coalesce(c.federated_subjects, {
        for environment in concat([local.state_environment], c.apply_environment ? [local.apply_environment] : []) : environment => format(
          "repo:%s@%s/%s@%s:environment:%s",
          data.github_user.owner.login,
          data.github_user.owner.id,
          github_repository.this[split("/", c.github_repo)[1]].name,
          github_repository.this[split("/", c.github_repo)[1]].repo_id,
          environment,
        )
        }) : "${key}-${name}" => {
        consumer = key
        subject  = subject
      }
    }
  ]...)

  state_github_variables = merge([
    for key, c in var.state_consumers : {
      for name, value in {
        AZURE_CLIENT_ID       = azurerm_user_assigned_identity.state[key].client_id
        AZURE_TENANT_ID       = data.azurerm_subscription.current.tenant_id
        AZURE_SUBSCRIPTION_ID = data.azurerm_subscription.current.subscription_id
        } : "${key}-${name}" => {
        consumer = key
        name     = name
        value    = value
      }
    }
  ]...)

  # Apart from the login variables, so a consumer without `send_events` never
  # needs the platform's rule at plan time.
  events_github_variables = merge([
    for key in local.event_consumers : {
      for name, value in {
        EVENTS_INGESTION_ENDPOINT = data.azurerm_monitor_data_collection_endpoint.events[0].logs_ingestion_endpoint
        EVENTS_DCR_IMMUTABLE_ID   = data.azurerm_monitor_data_collection_rule.events[0].immutable_id
        } : "${key}-${name}" => {
        consumer = key
        name     = name
        value    = value
      }
    }
  ]...)

  # Personal, so secrets: Actions prints variables in its logs, which are public.
  # Terraform ignores TF_VAR_* a root doesn't declare, so one set covers every
  # consumer.
  operator_values = {
    TF_VAR_KEY_VAULT_ADMINISTRATOR_OBJECT_IDS = jsonencode([var.operator.object_id])
    TF_VAR_ADMINISTRATOR_OBJECT_ID            = var.operator.object_id
    TF_VAR_ALERT_EMAIL_ADDRESS                = var.operator.email
  }

  # Not where the pipeline entry already sets them: two resources on one secret
  # each make the other look stale, on every plan.
  operator_github_secrets = merge([
    for key, c in var.state_consumers : {
      for name, value in local.operator_values : "${key}-${name}" => {
        consumer = key
        name     = name
        value    = value
      }
    } if length(c.deploy_resource_groups) > 0 && !try(var.pipeline_environments[key].operator_secrets, false)
  ]...)
}
