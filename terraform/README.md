# terraform

Manages every repository under `github.com/jay-withers` — including this one
— via the [`integrations/github`](https://registry.terraform.io/providers/integrations/github/latest/docs)
provider.

## What it manages

- `github_repository.this` — one per entry in `var.repos` (declared in
  `variables.tf`, populated in `terraform.tfvars`): visibility,
  issues/projects/wiki/discussions, and merge-method settings.
- `github_repository_ruleset.main` — a "Protect main" ruleset per repo,
  requiring a PR (squash-only, no approvals needed on this personal account,
  thread resolution required) and each repo's status checks.
- `azurerm_storage_container.consumer` / `azurerm_user_assigned_identity.state`
  / `azurerm_federated_identity_credential.state` /
  `azurerm_role_assignment.state_access` (`state.tf`, `identities.tf`) — the
  "shared" Terraform state storage account's consumer side: one container
  (`prevent_destroy`) and one container-scoped identity per entry in
  `var.state_consumers`, federated to that repo's GitHub Actions. Adding a
  consumer is one tfvars entry; no script to re-run.
- `github_actions_environment_secret.operator` and `.pipeline_operator`
  (`actions.tf`) — the operator's object ID and alert address as `TF_VAR_*`
  secrets on the `dev` environment of every consumer with
  `deploy_resource_groups`, and every pipeline environment with
  `operator_secrets`. A repo in both maps gets them once, from the pipeline
  entry. Secrets, because Actions prints variables in its public
  logs. A consumer's callers must pass `secrets: inherit` to workflows v1.51.0+.
- `terraform_data.private_vulnerability_reporting` (`repository.tf`) — turns on
  private vulnerability reporting for every repo through the REST API on
  apply, since the provider can't manage it. Uses `gh api`, so it
  authenticates like the provider: `GITHUB_TOKEN`, else the `gh` login (admin).
- `azurerm_role_assignment.deploy` / `azurerm_role_assignment.deploy_reader`
  (`deploy.tf`) — for consumers whose pipeline applies, not just plans:
  Contributor on each of their `deploy_resource_groups`, and Reader on the
  subscription.
- `azurerm_resource_group.deploy` / `azurerm_role_assignment.deploy_rbac_admin`
  (`deploy.tf`) — for consumers with `create_resource_groups`:
  their `deploy_resource_groups` are created here (with `prevent_destroy`)
  rather than by a local first apply in the repo, and their pipeline gets
  Role Based Access Control Administrator on each, conditioned so it can
  assign any role except Owner, User Access Administrator and RBAC
  Administrator (Microsoft's "Allow most roles, but don't allow others to
  assign roles" example). That lets the repo's own pipeline apply the role
  assignments inside its group. A repo that created its group itself moves
  over with an `import` block here first (an `imports.tf`, deleted once
  applied), then `removed { lifecycle { destroy = false } }` in the repo.
- `azurerm_role_definition.container_app_environment_join` /
  `azurerm_role_assignment.deploy_join` (`deploy.tf`) — a custom role holding
  only `Microsoft.App/managedEnvironments/read` and `join/action`, assigned to
  each consumer on its `join_container_app_environments`. Writing a container
  app or job, by Terraform apply or image deploy, checks join on the
  environment, and the shared one belongs to azure-container-apps.
- `azurerm_role_definition.resource_lock_creator` /
  `azurerm_role_assignment.deploy_lock_creator` (`deploy.tf`) — a custom role
  holding only `Microsoft.Authorization/locks/read` and `locks/write`,
  assigned to each consumer on each of its `deploy_resource_groups`. A repo's
  pipeline can put a `CanNotDelete` lock on its store of record but never
  remove one (no `locks/delete`), so lifting a lock stays a human step.
- `github_repository_environment.state` / `github_actions_environment_variable.state`
  (`actions.tf`) — a `dev` environment on each `var.state_consumers` repo,
  holding `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` as
  environment variables. The identity above is federated to that environment
  (`repo:<repo>:environment:dev`), so a job logs in to Azure only if it
  declares `environment: dev` — CI and CD alike. Every consumer must also be
  in `var.repos`.
- `github_repository_environment.consumer_apply` (`actions.tf`) — for a consumer
  with `apply_environment` (cloudflare, developer-portal, sentry), a main-only `apply` environment that
  logs in as the same identity. It holds a secret PR plans must not see, set by
  hand.

  These are the only Azure-facing parts of this module; everything else
  above is GitHub. The account itself, and this repo's own `github-repos`
  container, are created by `make bootstrap` (`../scripts/bootstrap-state.ps1`),
  not Terraform — see its header comment.

Settings common to every repo live once in `locals.tf` (`repo_defaults`,
`ruleset_defaults`), taken from `jay-withers/terraform-root-aks`'s live
configuration — the repo these were originally hand-set on. Only what
actually differs per repo (description, topics, required status checks)
lives in `var.repos`.

`terraform.tfvars` is committed (not gitignored) — unlike the usual
convention of using it for untracked, per-machine or secret values, here it
*is* the desired-state data for `var.repos`, so it belongs in version
control and goes through PR review like everything else.

## State

Remote: the `backend "azurerm"` block lives in `versions.tf` (not a separate
`backend.tf`), pointing at the "shared" storage account this module also
manages access to (see "What it manages" above) — `rg-tfstate-shared` /
`sttfsharedjw2` / the `github-repos` container. That account is created by
`make bootstrap` (`../scripts/bootstrap-state.ps1`), not Terraform — see its
header comment for why. Durability comes from the storage account's blob
versioning and 30-day soft-delete (also set up by that script), not from any
Terraform-side recovery mechanism. An `import` block appears only while
something made outside Terraform moves into it (`imports.tf`, deleted once
applied); otherwise every resource it manages already exists in state, so
plans diff against real state rather than trying to re-derive it from live
GitHub data.

`.terraform/` (the provider plugin cache) is gitignored, same as any local
`terraform.tfstate*` left over from before the backend was wired in.

Applying goes through CI like every other Terraform repo: `ci-terraform`
validates each PR (no credentialled plan, see Auth), `cd-terraform` plans each merge (opening a `terraform-pending`
issue when there are changes), and **Actions → cd-terraform → Run workflow**
applies. `make apply` locally is break-glass only: for an apply that broke the
`apply` environment or its identity, or a required check nothing reports.

## Auth

Two unrelated credentials, because this module now spans two providers:

**GitHub** — the provider reads `GITHUB_TOKEN` from the environment (no
token is ever written into these files). It needs to authenticate as an
account with **Administration: read and write** on every repo in
`var.repos` — in practice, a PAT belonging to `jay-withers`, so it also gets
the ruleset's Admin `bypass_actors` exemption:

- **Local**: create a fine-grained PAT (or classic `repo`-scope PAT), export
  it as `GITHUB_TOKEN` in your shell before running any `make` target below.
- **CI**: one `TF_GITHUB_TOKEN` secret, on the `apply` environment (main
  only), never a repository secret (any branch's run could read that). The
  shared `terraform-deploy.yml` maps it to `GITHUB_TOKEN`. It is a
  fine-grained PAT owned by `jay-withers`, **All repositories**, with
  **Administration**, **Environments** and **Variables** set to read and
  write (Metadata read comes with them). That covers creating repos,
  settings, rulesets, vulnerability alerts and environments. A missing scope
  shows up as a 403 naming the endpoint, in the plan or apply.

  Set it with `gh secret set TF_GITHUB_TOKEN --env apply -R
  jay-withers/github-repos`, which prompts for the value. Never set them from
  Terraform, which would keep the token in state.

**Azure** — needed for `state.tf`/`identities.tf`/`data.tf`, and for
`terraform init` itself (the backend block in `versions.tf` is already active):

- **Local**: Azure CLI, logged in, with Owner or Contributor + User Access
  Administrator on the subscription, and `ARM_SUBSCRIPTION_ID` exported (the
  provider doesn't infer it from the `az` context). That same `az` login is
  also all `make bootstrap` (`../scripts/bootstrap-state.ps1`) needs — it
  shells out to the CLI rather than the Az PowerShell modules — plus
  PowerShell 7+ to run it.
- **CI**: OIDC, no secret, one identity in one environment. Plans on merge,
  applies and the nightly drift check run in `apply`, which only `main` can
  deploy to, as `uai-github-repos-apply-dev`: Contributor + User Access
  Administrator on the subscription, Storage Blob Data Contributor on this
  state container. `make bootstrap` (`../scripts/bootstrap-state.ps1`), run
  by hand as an Owner, creates and grants it, so no apply here can change
  what it can change. It used to come from azure-landingzone's `governance`;
  the platform and apps no longer need the landing zone. `actions.tf` looks it up to set the environment's variables,
  and `deploy.tf` grants it only Monitoring Metrics Publisher on the events
  rule, for the drift row. **Pull requests get no credentialled plan**: the
  only credentials that can read everything here are the apply ones, and
  branch code never holds them. Read the real plan in the `terraform-pending`
  issue a merge opens, before Run workflow.

**The operator** — `var.operator` (object ID, UPN, alert address) has no
default, so it isn't committed. CI reads it from the
`TF_VAR_OPERATOR` secret on `apply`, not a variable, as Actions prints
variables in its public logs. Set it with `gh secret set TF_VAR_OPERATOR
--env apply -R jay-withers/github-repos` and paste it at the prompt, on one
line: `{"object_id":"…","principal_name":"…","email":"…"}`. Locally, export the
same JSON as `TF_VAR_operator`. `actions.tf` passes it on to every consumer
that applies from its pipeline as `TF_VAR_KEY_VAULT_ADMINISTRATOR_OBJECT_IDS`,
`TF_VAR_ADMINISTRATOR_OBJECT_ID` and `TF_VAR_ALERT_EMAIL_ADDRESS`, which jay-withers/workflows'
`terraform-deploy.yml` (v1.51.0+) exports to Terraform.

Never paste either credential into chat, commits, or these files —
`gitleaks` (pre-commit and CI) is only a backstop, not a substitute for care.

## Commands

```bash
make init      # terraform init
make fmt       # terraform fmt -recursive
make validate  # terraform init + validate
make plan      # terraform init + plan
make apply     # terraform init + apply (break-glass: cd-terraform applies)
```

## Adding a repository

Add an entry to `var.repos` in `terraform.tfvars` and open a PR. `ci-terraform`
validates it; after merging, read the plan in the `terraform-pending` issue,
then run `cd-terraform` from the Actions tab to create the repo and its
ruleset.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 4.0 |
| <a name="requirement_github"></a> [github](#requirement\_github) | ~> 6.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 4.0 |
| <a name="provider_github"></a> [github](#provider\_github) | ~> 6.0 |
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_federated_identity_credential.state](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/federated_identity_credential) | resource |
| [azurerm_resource_group.deploy](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_group) | resource |
| [azurerm_role_assignment.apply_events_publisher](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.deploy](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.deploy_join](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.deploy_lock_creator](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.deploy_rbac_admin](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.deploy_reader](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.events_publisher](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.pipeline_events_publisher](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.state_access](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_definition.container_app_environment_join](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_definition) | resource |
| [azurerm_role_definition.resource_lock_creator](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_definition) | resource |
| [azurerm_storage_container.consumer](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container) | resource |
| [azurerm_storage_container.self](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container) | resource |
| [azurerm_user_assigned_identity.state](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/user_assigned_identity) | resource |
| [github_actions_environment_secret.operator](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_environment_secret) | resource |
| [github_actions_environment_secret.pipeline_operator](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_environment_secret) | resource |
| [github_actions_environment_variable.apply](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_environment_variable) | resource |
| [github_actions_environment_variable.consumer_apply](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_environment_variable) | resource |
| [github_actions_environment_variable.events](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_environment_variable) | resource |
| [github_actions_environment_variable.pipeline](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_environment_variable) | resource |
| [github_actions_environment_variable.state](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/actions_environment_variable) | resource |
| [github_repository.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository) | resource |
| [github_repository_environment.apply](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_environment) | resource |
| [github_repository_environment.consumer_apply](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_environment) | resource |
| [github_repository_environment.pipeline](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_environment) | resource |
| [github_repository_environment.state](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_environment) | resource |
| [github_repository_environment_deployment_policy.apply_main](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_environment_deployment_policy) | resource |
| [github_repository_environment_deployment_policy.consumer_apply_main](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_environment_deployment_policy) | resource |
| [github_repository_environment_deployment_policy.pipeline_main](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_environment_deployment_policy) | resource |
| [github_repository_ruleset.main](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_ruleset) | resource |
| [github_repository_vulnerability_alerts.this](https://registry.terraform.io/providers/integrations/github/latest/docs/resources/repository_vulnerability_alerts) | resource |
| [terraform_data.private_vulnerability_reporting](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [azurerm_container_app_environment.join](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/container_app_environment) | data source |
| [azurerm_monitor_data_collection_endpoint.events](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/monitor_data_collection_endpoint) | data source |
| [azurerm_monitor_data_collection_rule.events](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/monitor_data_collection_rule) | data source |
| [azurerm_resource_group.deploy](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/resource_group) | data source |
| [azurerm_resource_group.state](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/resource_group) | data source |
| [azurerm_storage_account.state](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/storage_account) | data source |
| [azurerm_subscription.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/subscription) | data source |
| [azurerm_user_assigned_identity.apply](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/user_assigned_identity) | data source |
| [azurerm_user_assigned_identity.pipeline](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/user_assigned_identity) | data source |
| [github_user.owner](https://registry.terraform.io/providers/integrations/github/latest/docs/data-sources/user) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deploy_location"></a> [deploy\_location](#input\_deploy\_location) | Azure region for the resource groups this repo creates for consumers (`create_resource_groups`). Must be the shared Container Apps environment's region: a container app may sit in a different resource group from its environment, but not a different region. | `string` | `"northeurope"` | no |
| <a name="input_events_ingestion"></a> [events\_ingestion](#input\_events\_ingestion) | The platform's events data collection endpoint and rule (azure-container-apps' main.events.tf), looked up by name for consumers with `send_events`. Only read when at least one consumer sends events. | <pre>object({<br/>    resource_group = string<br/>    endpoint_name  = string<br/>    rule_name      = string<br/>  })</pre> | <pre>{<br/>  "endpoint_name": "dce-platform-dev",<br/>  "resource_group": "rg-platform-dev",<br/>  "rule_name": "dcr-platform-events-dev"<br/>}</pre> | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the identities this repo creates. See identities.tf. | `string` | `"northeurope"` | no |
| <a name="input_operator"></a> [operator](#input\_operator) | The person who runs this estate: Entra user object ID, user principal<br/>name, and the address platform alerts go to. Set on every consumer that<br/>applies from its own pipeline as the TF\_VAR\_* environment secrets in<br/>local.operator\_github\_secrets, so no consumer commits them. No default,<br/>so they aren't committed here either: CI reads TF\_VAR\_OPERATOR from this<br/>repo's `apply` environment, set by hand<br/>(`gh secret set TF_VAR_OPERATOR --env apply`), and a local plan needs<br/>TF\_VAR\_operator exported. | <pre>object({<br/>    object_id      = string<br/>    principal_name = string<br/>    email          = string<br/>  })</pre> | n/a | yes |
| <a name="input_pipeline_environments"></a> [pipeline\_environments](#input\_pipeline\_environments) | GitHub environments for repos that apply from their own pipeline but<br/>aren't `state_consumers`, because their identity and state live<br/>elsewhere: azure-landingzone's own apply identity (its bootstrap<br/>component), the identities its landingzones component vends to spokes,<br/>Google Cloud identities (gcp-landingzone's) and AWS roles<br/>(aws-landingzone's). Keyed by repo name,<br/>which must also be in var.repos. A repo on two clouds can be both, with<br/>the same environment name.<br/><br/>Exactly one of `identity`, `gcp` or `aws`. `identity` names the existing Azure<br/>user-assigned identity, looked up by data source to set AZURE\_CLIENT\_ID;<br/>nothing here creates or grants it beyond `send_events`. `gcp` sets<br/>GCP\_WORKLOAD\_IDENTITY\_PROVIDER (the provider's full name) and, if given,<br/>GCP\_SERVICE\_ACCOUNT, for jay-withers/workflows' `cloud: gcp` (v1.32.0+);<br/>`events_project` sets GCP\_EVENTS\_PROJECT, where its deploys are recorded.<br/>They're literals: gcp-landingzone's bootstrap creates both, and this repo<br/>has no Google access. `aws` sets AWS\_ROLE\_ARN and AWS\_REGION, for<br/>`cloud: aws` (v1.47.0+), as literals for the same reason. `main_only` restricts deployments to main, for an<br/>environment whose identity can apply. `send_events` grants Monitoring<br/>Metrics Publisher on the events rule and sets EVENTS\_INGESTION\_ENDPOINT<br/>and EVENTS\_DCR\_IMMUTABLE\_ID, as for a consumer; it is Azure's, so it<br/>needs `identity`. `operator_secrets` sets<br/>the operator's TF\_VAR\_* secrets, as for a consumer that applies from its<br/>pipeline (local.operator\_github\_secrets). | <pre>map(object({<br/>    environment = string<br/>    identity = optional(object({<br/>      name           = string<br/>      resource_group = string<br/>    }))<br/>    gcp = optional(object({<br/>      workload_identity_provider = string<br/>      service_account            = optional(string)<br/>      events_project             = optional(string)<br/>    }))<br/>    aws = optional(object({<br/>      role_arn = string<br/>      region   = string<br/>    }))<br/>    main_only        = optional(bool, false)<br/>    send_events      = optional(bool, false)<br/>    operator_secrets = optional(bool, false)<br/>  }))</pre> | `{}` | no |
| <a name="input_repos"></a> [repos](#input\_repos) | GitHub repositories to manage, keyed by repo name. | <pre>map(object({<br/>    description = optional(string, "")<br/>    topics      = optional(list(string), [])<br/>    # Create-time only.<br/>    generated_from_template = optional(string)<br/>    required_status_checks = optional(list(object({<br/>      context        = string<br/>      integration_id = optional(number)<br/>    })), [])<br/>    # Only for repos that run CodeQL, or every PR waits for results forever.<br/>    code_scanning = optional(bool, false)<br/>  }))</pre> | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | The shared state resource group. Created by scripts/bootstrap-state.ps1, not Terraform - must match that script's hardcoded $ResourceGroupName. Changing this means changing the script and re-running it first. | `string` | `"rg-tfstate-shared"` | no |
| <a name="input_state_consumers"></a> [state\_consumers](#input\_state\_consumers) | One entry per consumer of the shared state storage account - repos that<br/>need state storage but aren't part of the azure-landingzone landing zone<br/>(that side has its own equivalent in azure-landingzone/terraform/bootstrap,<br/>which reuses landingzones' vended identities where one exists). Every<br/>entry here always gets a brand new identity, since none of these repos<br/>have one already.<br/><br/>The map key names the consumer and is also its container name, which<br/>state.tf creates (prevent\_destroy, so removing an entry leaves the<br/>container and its state behind).<br/><br/>`apply_environment` adds a main-only `apply` environment that logs in as<br/>the same identity, for a consumer whose applies need a stronger secret<br/>than its PR plans. The secret itself is set by hand.<br/><br/>`deploy_resource_groups` lists the resource groups the consumer's<br/>pipeline may apply into: Contributor on each, plus Reader on the<br/>subscription so plans can resolve providers and other repos' resources<br/>by data source. Empty (the default) keeps the identity state-only.<br/><br/>`create_resource_groups` says who owns those groups. False (the default,<br/>for now) looks each one up: the consumer created it with a local first<br/>apply. True creates each one here, in var.deploy\_location, and also<br/>grants Role Based Access Control Administrator on it, conditioned so the<br/>pipeline can assign any role except Owner, User Access Administrator and<br/>RBAC Administrator. The consumer's pipeline can then apply its own role<br/>assignments, and a new repo needs no local first apply. A consumer that<br/>created its group itself moves over by an `import` block here, then a<br/>`removed { lifecycle { destroy = false } }` block in its own repo - in<br/>that order, so the group is never unmanaged.<br/><br/>`join_container_app_environments` lists Container Apps environments in<br/>other repos' resource groups that the consumer's apps and jobs run on.<br/>Writing a container app or job - a Terraform apply or an image deploy -<br/>needs `Microsoft.App/managedEnvironments/join/action` on its environment,<br/>which Contributor on the consumer's own resource group doesn't cover.<br/>Each entry gets the narrow custom role in deploy.tf on that environment.<br/><br/>`send_events` lets the consumer's pipeline and workloads write rows to the<br/>platform's Deployments\_CL and OpsEvents\_CL tables: Monitoring Metrics<br/>Publisher on the events data collection rule, plus<br/>EVENTS\_INGESTION\_ENDPOINT and EVENTS\_DCR\_IMMUTABLE\_ID on its environment,<br/>which jay-withers/workflows' container-apps-deploy.yml and<br/>terraform-deploy.yml's drift check read. The rule must already exist -<br/>azure-container-apps creates it. | <pre>map(object({<br/>    github_repo            = string<br/>    federated_subjects     = optional(map(string))<br/>    apply_environment      = optional(bool, false)<br/>    deploy_resource_groups = optional(list(string), [])<br/>    create_resource_groups = optional(bool, false)<br/>    join_container_app_environments = optional(list(object({<br/>      resource_group = string<br/>      name           = string<br/>    })), [])<br/>    send_events = optional(bool, false)<br/>  }))</pre> | `{}` | no |
| <a name="input_storage_account_name"></a> [storage\_account\_name](#input\_storage\_account\_name) | The shared state storage account. Created by scripts/bootstrap-state.ps1, not Terraform - must match that script's hardcoded $StorageAccountName. Changing this means changing the script and re-running it first. | `string` | `"sttfsharedjw2"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_repository_urls"></a> [repository\_urls](#output\_repository\_urls) | HTML URL of every managed repository, keyed by name. |
| <a name="output_state_backend_config"></a> [state\_backend\_config](#output\_state\_backend\_config) | Per consumer: the azurerm backend block values for its own backend.tf. |
| <a name="output_state_github_secrets"></a> [state\_github\_secrets](#output\_state\_github\_secrets) | Environment variables set on each state consumer's dev environment by actions.tf. |
<!-- END_TF_DOCS -->
