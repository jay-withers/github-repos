variable "repos" {
  description = "GitHub repositories to manage, keyed by repo name."
  type = map(object({
    description = optional(string, "")
    topics      = optional(list(string), [])
    # Create-time only.
    generated_from_template = optional(string)
    required_status_checks = optional(list(object({
      context        = string
      integration_id = optional(number)
    })), [])
    # Only for repos that run CodeQL, or every PR waits for results forever.
    code_scanning = optional(bool, false)
  }))
}

variable "location" {
  description = "Azure region for the identities this repo creates. See identities.tf."
  type        = string
  default     = "northeurope"
}

variable "deploy_location" {
  description = "Azure region for the resource groups this repo creates for consumers (`create_resource_groups`). Must be the shared Container Apps environment's region: a container app may sit in a different resource group from its environment, but not a different region."
  type        = string
  default     = "northeurope"
}

variable "resource_group_name" {
  description = "The shared state resource group. Created by scripts/bootstrap-state.ps1, not Terraform - must match that script's hardcoded $ResourceGroupName. Changing this means changing the script and re-running it first."
  type        = string
  default     = "rg-tfstate-shared"
}

variable "storage_account_name" {
  description = "The shared state storage account. Created by scripts/bootstrap-state.ps1, not Terraform - must match that script's hardcoded $StorageAccountName. Changing this means changing the script and re-running it first."
  type        = string
  default     = "sttfsharedjw2"
}

variable "state_consumers" {
  description = <<-DESCRIPTION
    One entry per consumer of the shared state storage account - repos that
    need state storage but aren't part of the azure-landingzone landing zone
    (that side has its own equivalent in azure-landingzone/terraform/bootstrap,
    which reuses landingzones' vended identities where one exists). Every
    entry here always gets a brand new identity, since none of these repos
    have one already.

    The map key names the consumer and is also its container name, which
    state.tf creates (prevent_destroy, so removing an entry leaves the
    container and its state behind).

    `apply_environment` adds a main-only `apply` environment that logs in as
    the same identity, for a consumer whose applies need a stronger secret
    than its PR plans. The secret itself is set by hand.

    `deploy_resource_groups` lists the resource groups the consumer's
    pipeline may apply into: Contributor on each, plus Reader on the
    subscription so plans can resolve providers and other repos' resources
    by data source. Empty (the default) keeps the identity state-only.

    `create_resource_groups` says who owns those groups. False (the default,
    for now) looks each one up: the consumer created it with a local first
    apply. True creates each one here, in var.deploy_location, and also
    grants Role Based Access Control Administrator on it, conditioned so the
    pipeline can assign any role except Owner, User Access Administrator and
    RBAC Administrator. The consumer's pipeline can then apply its own role
    assignments, and a new repo needs no local first apply. A consumer that
    created its group itself moves over by an `import` block here, then a
    `removed { lifecycle { destroy = false } }` block in its own repo - in
    that order, so the group is never unmanaged.

    `join_container_app_environments` lists Container Apps environments in
    other repos' resource groups that the consumer's apps and jobs run on.
    Writing a container app or job - a Terraform apply or an image deploy -
    needs `Microsoft.App/managedEnvironments/join/action` on its environment,
    which Contributor on the consumer's own resource group doesn't cover.
    Each entry gets the narrow custom role in deploy.tf on that environment.

    `send_events` lets the consumer's pipeline and workloads write rows to the
    platform's Deployments_CL and OpsEvents_CL tables: Monitoring Metrics
    Publisher on the events data collection rule, plus
    EVENTS_INGESTION_ENDPOINT and EVENTS_DCR_IMMUTABLE_ID on its environment,
    which jay-withers/workflows' container-apps-deploy.yml and
    terraform-deploy.yml's drift check read. The rule must already exist -
    azure-container-apps creates it.
  DESCRIPTION

  type = map(object({
    github_repo            = string
    federated_subjects     = optional(map(string))
    apply_environment      = optional(bool, false)
    deploy_resource_groups = optional(list(string), [])
    create_resource_groups = optional(bool, false)
    join_container_app_environments = optional(list(object({
      resource_group = string
      name           = string
    })), [])
    send_events = optional(bool, false)
  }))

  default = {}
}

variable "pipeline_environments" {
  description = <<-DESCRIPTION
    GitHub environments for repos that apply from their own pipeline but
    aren't `state_consumers`, because their identity and state live
    elsewhere: azure-landingzone's own apply identity (its bootstrap
    component), the identities its landingzones component vends to spokes,
    Google Cloud identities (gcp-landingzone's) and AWS roles
    (aws-landingzone's). Keyed by repo name,
    which must also be in var.repos. A repo on two clouds can be both, with
    the same environment name.

    Exactly one of `identity`, `gcp` or `aws`. `identity` names the existing Azure
    user-assigned identity, looked up by data source to set AZURE_CLIENT_ID;
    nothing here creates or grants it beyond `send_events`. `gcp` sets
    GCP_WORKLOAD_IDENTITY_PROVIDER (the provider's full name) and, if given,
    GCP_SERVICE_ACCOUNT, for jay-withers/workflows' `cloud: gcp` (v1.32.0+);
    `events_project` sets GCP_EVENTS_PROJECT, where its deploys are recorded.
    They're literals: gcp-landingzone's bootstrap creates both, and this repo
    has no Google access. `aws` sets AWS_ROLE_ARN and AWS_REGION, for
    `cloud: aws` (v1.47.0+), as literals for the same reason. `main_only` restricts deployments to main, for an
    environment whose identity can apply. `send_events` grants Monitoring
    Metrics Publisher on the events rule and sets EVENTS_INGESTION_ENDPOINT
    and EVENTS_DCR_IMMUTABLE_ID, as for a consumer; it is Azure's, so it
    needs `identity`. `operator_secrets` sets
    the operator's TF_VAR_* secrets, as for a consumer that applies from its
    pipeline (local.operator_github_secrets).
  DESCRIPTION

  type = map(object({
    environment = string
    identity = optional(object({
      name           = string
      resource_group = string
    }))
    gcp = optional(object({
      workload_identity_provider = string
      service_account            = optional(string)
      events_project             = optional(string)
    }))
    aws = optional(object({
      role_arn = string
      region   = string
    }))
    main_only        = optional(bool, false)
    send_events      = optional(bool, false)
    operator_secrets = optional(bool, false)
  }))

  default = {}

  validation {
    condition     = alltrue([for p in values(var.pipeline_environments) : length([for cloud in [p.identity, p.gcp, p.aws] : true if cloud != null]) == 1])
    error_message = "Each pipeline environment takes exactly one of identity (Azure), gcp or aws."
  }

  validation {
    condition     = alltrue([for p in values(var.pipeline_environments) : !p.send_events || p.identity != null])
    error_message = "send_events records to Azure's events rule, so it needs an Azure identity."
  }

  validation {
    condition = alltrue([
      for p in values(var.pipeline_environments) :
      p.gcp == null ? true : can(regex("^projects/[0-9]+/locations/global/workloadIdentityPools/[^/]+/providers/[^/]+$", p.gcp.workload_identity_provider))
    ])
    error_message = "gcp.workload_identity_provider is the provider's full name: projects/<number>/locations/global/workloadIdentityPools/<pool>/providers/<provider>."
  }

  validation {
    condition = alltrue([
      for p in values(var.pipeline_environments) :
      p.aws == null ? true : can(regex("^arn:aws:iam::[0-9]{12}:role/[\\w+=,.@-]+$", p.aws.role_arn))
    ])
    error_message = "aws.role_arn is the role's full ARN: arn:aws:iam::<account>:role/<name>."
  }
}

variable "events_ingestion" {
  description = "The platform's events data collection endpoint and rule (azure-container-apps' main.events.tf), looked up by name for consumers with `send_events`. Only read when at least one consumer sends events."
  type = object({
    resource_group = string
    endpoint_name  = string
    rule_name      = string
  })
  default = {
    resource_group = "rg-platform-dev"
    endpoint_name  = "dce-platform-dev"
    rule_name      = "dcr-platform-events-dev"
  }
}

variable "operator" {
  description = <<-DESCRIPTION
    The person who runs this estate: Entra user object ID, user principal
    name, and the address platform alerts go to. Set on every consumer that
    applies from its own pipeline as the TF_VAR_* environment secrets in
    local.operator_github_secrets, so no consumer commits them. No default,
    so they aren't committed here either: CI reads TF_VAR_OPERATOR from this
    repo's `apply` environment, set by hand
    (`gh secret set TF_VAR_OPERATOR --env apply`), and a local plan needs
    TF_VAR_operator exported.
  DESCRIPTION
  type = object({
    object_id      = string
    principal_name = string
    email          = string
  })
  # Else a plan prints them in the public run log.
  sensitive = true

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.operator.object_id))
    error_message = "operator.object_id must be a lower-case Entra object ID GUID."
  }
}
