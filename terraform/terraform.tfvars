# Every repository and what it is for. `required_status_checks` must match the
# exact context each repo's CI reports: a reusable-workflow call reports as
# `<caller job id> / <reusable job name>`; confirm with `gh pr checks`. A
# path-filtered job never reports on some PRs, so require its always-reporting
# gate instead.
repos = {
  # Azure estate. Apply order runs downwards.

  "azure-landingzone" = {
    description = "Terraform for a single-subscription Azure landing zone, built as a home lab on a personal subscription with a £10/month budget"
    topics      = ["azure", "terraform", "landing-zone"]
    # The root of the estate: `connectivity` owns the hub VNet and private DNS,
    # `landingzones` vends resource groups and identities to spokes. Both must
    # be applied before any spoke. No credentialled plan on PRs: only the
    # main-only apply identity can read everything it manages.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
    ]
    code_scanning = true
  }

  "terraform-root-aks" = {
    description = "Private AKS cluster with Flux GitOps, VNet, Key Vault, Loki log storage and a jump box, deployed as an application landing zone spoke"
    # `no-scan` while parked, so repo-agent skips it; drop it when unparked.
    topics = ["azure", "terraform", "aks", "kubernetes", "flux", "no-scan"]
    # A spoke of azure-landingzone: its resource group and identity are vended
    # to it. `changes`/`validate` skip at job level, which reports as passing.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "ci-gitops" },
      { context = "changes" },
      { context = "validate" },
    ]
    code_scanning = true
  }

  "azure-container-apps" = {
    description = "Shared Azure Container Apps environment every project deploys onto, plus the Log Analytics workspace and alerting behind it"
    topics      = ["azure", "terraform", "container-apps"]
    # The one environment every project deploys onto. Consumers resolve it by
    # name with a data source, not remote state. Its Log Analytics daily quota
    # is shared, so exhausting it stops ingestion for every project.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    code_scanning = true
  }

  "cloudflare" = {
    description             = "Terraform for Cloudflare: the jaywithers.uk DNS records, the backup bucket, and the Worker that moves health to its Azure standby"
    topics                  = ["cloudflare", "dns", "terraform"]
    generated_from_template = "template-repo-terraform-root"
    # Each app's custom-domain CNAME and asuid TXT; they must stay DNS only
    # (never proxied) for the managed certificates to validate. Its identity is
    # state-only; Cloudflare auth is an API token on each environment: `dev`'s
    # reads, for plans, and `apply`'s edits.
    # `test / Test` is the failover Worker's suite: a merge uploads the Worker.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    code_scanning = true
  }

  # Google Cloud estate.

  "gcp-landingzone" = {
    description             = "Terraform for the Google Cloud foundations: projects, Workload Identity Federation for GitHub Actions, Terraform state, an Artifact Registry proxy for ghcr.io and per-repo deploy identities"
    topics                  = ["gcp", "terraform", "landing-zone"]
    generated_from_template = "template-repo-terraform-root"
    # The GCP counterpart of azure-landingzone; must be applied before any repo
    # deploys to GCP. Its state is in its own bucket, not sttfsharedjw2, so no
    # state_consumers entry, and like azure-landingzone no PR plan.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
    ]
    code_scanning = true
  }

  # AWS estate.

  "aws-landingzone" = {
    description             = "Terraform for the AWS foundations: the state bucket, GitHub Actions OIDC trust, per-repo deploy roles and the budget"
    topics                  = ["aws", "terraform", "landing-zone"]
    generated_from_template = "template-repo-terraform-root"
    # The AWS counterpart of gcp-landingzone; must be applied before any repo
    # deploys to AWS. Applied by hand only, with its state in its own bucket, so
    # no state_consumers or pipeline_environments entry and no PR plan.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
    ]
    code_scanning = true
  }

  # Workloads: applications with their own Terraform, image and CD.

  "market-agent" = {
    description             = "AI paper-trading experiment: an LLM recommends BUY/SELL/HOLD, a deterministic risk engine decides what is permitted, and simulated trades run against a paper broker. No real money"
    topics                  = ["azure", "terraform", "python", "llm", "fintech"]
    generated_from_template = "template-repo-terraform-root"
    # Infrastructure, Python package and React dashboard in one repo, on the
    # shared Container Apps environment. `terraform / Terraform` sees only the
    # shared workflow's own jobs; `terraform-plan` gates the credentialled plan.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "Layout" },
      { context = "container-build" },
    ]
    code_scanning = true
  }

  "repo-agent" = {
    description = "Scheduled agent that scans every jay-withers repository for improvements and checks Renovate is working, then emails a digest"
    topics      = ["aws", "lambda", "go", "github-app", "renovate"]
    # A Lambda function on AWS, so not a platform tenant, and with no image to
    # build. Reads GitHub as a read-only GitHub App.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    code_scanning = true
  }

  "health" = {
    description = "Health tracker: a twice-weekly full-body training log with progression suggestions, Garmin activity sync and weekly insights, on Google Cloud Run"
    topics      = ["gcp", "cloud-run", "python", "fastapi"]
    # On Google Cloud, with a failover standby on azure-container-apps, so it is
    # also a tenant of that. Its log bucket holds training history nothing
    # reconstructs.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    code_scanning = true
  }

  "gcp-observability" = {
    description             = "Dashboards for the Google Cloud apps: deploys, jobs, errors, requests, costs and security findings, from a central log bucket, on Cloud Run"
    topics                  = ["gcp", "cloud-run", "observability", "python", "fastapi"]
    generated_from_template = "template-repo-base"
    # obsview's Google counterpart, with no Azure dependency, so it still works
    # in an Azure outage.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    code_scanning = true
  }

  "finances" = {
    description             = "Personal finance tracker, on Google Cloud Run"
    topics                  = ["gcp", "cloud-run", "python", "fastapi", "finance"]
    generated_from_template = "template-repo-terraform-root"
    # On Google Cloud, same shape as health.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    code_scanning = true
  }

  "career" = {
    description             = "Career profile, LinkedIn-export import, job-opportunity aggregation and market/advancement insights, on the shared Container Apps environment"
    topics                  = ["azure", "python", "fastapi", "container-apps"]
    generated_from_template = "template-repo-terraform-root"
    # A tenant of azure-container-apps.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    code_scanning = true
  }

  "security-testing" = {
    description             = "Scheduled security scanner that runs DAST and vulnerability checks against every jay-withers app, on the shared Container Apps environment"
    topics                  = ["azure", "container-apps", "security", "pentest"]
    generated_from_template = "template-repo-terraform-root"
    # A tenant of azure-container-apps (a scheduled job) that targets only
    # jay-withers' own apps. Public, so findings never go into git.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    code_scanning = true
  }

  "observability" = {
    description             = "Dashboards over the shared Log Analytics workspace (obsview, an ASP.NET Core app): deploys, health, jobs, spend and security findings for every app on the shared Container Apps environment"
    topics                  = ["azure", "container-apps", "dotnet", "observability"]
    generated_from_template = "template-repo-terraform-root"
    # A tenant of azure-container-apps running obsview, which keeps no state:
    # every view is a query on the shared workspace. The daily estate check
    # reads it over MCP each morning, which wakes it, so it can scale to zero.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "changes" },
      { context = "container-build" },
    ]
    code_scanning = true
  }

  # Shared tooling, consumed by nearly every repo above.

  "github-repos" = {
    description = "Terraform that creates and manages every jay-withers GitHub repository, including this one"
    topics      = ["github", "terraform"]
    # This repo: the repositories, the shared state account and each repo's
    # OIDC identity. Applies as an identity azure-landingzone grants. `make
    # apply` reads local tfvars, so it can unstick a required check that
    # nothing reports without an admin bypass.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    code_scanning = true
  }

  "workflows" = {
    description = "Reusable GitHub Actions workflows - terraform, pre-commit, python, docker and release - called by every other repository via workflow_call"
    topics      = ["github-actions", "ci-cd", "reusable-workflows"]
    # Every ci-/cd- workflow elsewhere calls something here. The go, node,
    # dotnet and terraform checks are self-tests, so a change that breaks a
    # reusable workflow can't merge.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "go / Test" },
      { context = "node / Test" },
      { context = "dotnet / Test" },
      { context = "terraform / Terraform" },
    ]
    code_scanning = true
  }

  "renovate" = {
    description = "Centralised Renovate configuration presets that every repository extends, so dependency-update policy is changed in one place"
    topics      = ["renovate", "dependencies", "automation"]
    # Consumers must extend `github>jay-withers/renovate`: the old name
    # resolves only through GitHub's rename redirect. "validate" is reported by
    # an app integration, not an Actions job.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "validate", integration_id = 15368 },
    ]
    code_scanning = true
  }

  "dev-containers" = {
    description = "Multi-arch container images every app builds from or deploys with - python-app, dotnet-app, their builders and placeholder - published to ghcr.io"
    topics      = ["docker", "ghcr", "azure"]
    # Referenced by tag from each app's Dockerfile and Terraform. Require the
    # `ci-container-build` gate: `changes` passes even when a build fails.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "ci-container-build" },
    ]
    code_scanning = true
  }

  "appkit" = {
    description             = "Shared Python library for the jay-withers apps - security headers, the passcode gate, secret resolution, selfcheck and the backup job - installed from a git tag"
    topics                  = ["python", "fastapi", "library", "azure"]
    generated_from_template = "template-repo-base"
    # Code shared by career, finances and health, installed from a git tag, so
    # public: a Docker build fetches it with no token.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
    ]
    code_scanning = true
  }

  "toolchain" = {
    description = "Bootstrap script that installs mise and the Azure, Kubernetes and Terraform toolchain on a fresh WSL or macOS machine"
    topics      = ["bootstrap", "macos", "wsl", "azure", "mise"]
    # Run on a new machine before any repo is cloned. `linux`/`macos` skip at
    # job level, which reports as passing.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "changes" },
      { context = "linux" },
      { context = "macos" },
    ]
    code_scanning = true
  }

  "factory" = {
    description             = "Front door for working across every jay-withers repository with Claude Code: clones them all on demand and ships each change as a PR in the repo it belongs to"
    topics                  = ["claude-code", "automation", "mise"]
    generated_from_template = "template-repo-base"
    # No application code: clones every repo and ships each change as a PR
    # through that repo's own CI and ruleset.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
    ]
    code_scanning = true
  }

  "developer-portal" = {
    description             = "Terraform and a catalogue sync for the estate's developer portal on Port: every repository, how it meets the repo standard, and request forms"
    topics                  = ["port", "developer-portal", "terraform", "python"]
    generated_from_template = "template-repo-terraform-root"
    # No PR plan: Port's credentials are only on the main-only `apply`
    # environment.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
    ]
    code_scanning = true
  }

  "sentry" = {
    description             = "Terraform for Sentry, which collects every app's errors and page timings: the team, projects, privacy settings and alert rules"
    topics                  = ["sentry", "observability", "terraform"]
    generated_from_template = "template-repo-terraform-root"
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    code_scanning = true
  }

  "template-repo-base" = {
    description = "Language-agnostic repository template: mise-pinned tools, pre-commit hooks, CI workflows, Renovate and Conventional Commits, with no application code"
    topics      = ["template", "scaffolding"]
    # `generated_from_template` applies only at creation, so a template change
    # never reaches repos already made from it.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
    ]
    code_scanning = true
  }

  "template-repo-terraform-root" = {
    description = "Repository template for an Azure Terraform root configuration: template-repo-base plus Terraform pre-commit hooks, tflint, terraform-docs and checkov"
    topics      = ["template", "scaffolding", "terraform", "azure"]
    # The starting point for every Terraform repo.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
    ]
    code_scanning = true
  }

  # Standalone: not part of the estate.

  "git-demo" = {
    description = "A hands-on git walkthrough for someone who has never used it, with pre-commit hooks switched on deliberately so some commits get rejected"
    topics      = ["git", "learning", "tutorial"]
    # No CI or renovate.json on purpose; repo-agent's digest flags both.
  }
}

pipeline_environments = {
  # Subscription-wide Contributor + User Access Administrator, so main only.
  "azure-landingzone" = {
    environment = "apply"
    identity = {
      name           = "uai-azure-landingzone-apply-dev"
      resource_group = "rg-tfstate-dev"
    }
    main_only   = true
    send_events = true
    # Its alerts go to the operator.
    operator_secrets = true
  }

  "terraform-root-aks" = {
    environment = "dev"
    identity = {
      name           = "uai-aks-dev"
      resource_group = "rg-aks-dev"
    }
    send_events = true
    # Its grants name the operator by object ID, not whoever applies.
    operator_secrets = true
  }

  # Can grant within the apps folder and platform project, so main only.
  "gcp-landingzone" = {
    environment = "apply"
    gcp = {
      workload_identity_provider = "projects/729113118420/locations/global/workloadIdentityPools/github/providers/github-actions"
      service_account            = "gcp-landingzone-apply@jaywithers-platform.iam.gserviceaccount.com"
    }
    main_only = true
  }

  "health" = {
    environment      = "dev"
    operator_secrets = true
    gcp = {
      workload_identity_provider = "projects/729113118420/locations/global/workloadIdentityPools/github/providers/github-actions"
      service_account            = "health-deploy@jaywithers-health-dev.iam.gserviceaccount.com"
      events_project             = "jaywithers-observability-dev"
    }
  }

  "gcp-observability" = {
    environment = "dev"
    gcp = {
      workload_identity_provider = "projects/729113118420/locations/global/workloadIdentityPools/github/providers/github-actions"
      service_account            = "observability-deploy@jaywithers-observability-dev.iam.gserviceaccount.com"
      events_project             = "jaywithers-observability-dev"
    }
  }

  "finances" = {
    environment      = "dev"
    operator_secrets = true
    gcp = {
      workload_identity_provider = "projects/729113118420/locations/global/workloadIdentityPools/github/providers/github-actions"
      service_account            = "finances-deploy@jaywithers-finances-dev.iam.gserviceaccount.com"
      events_project             = "jaywithers-observability-dev"
    }
  }

  # aws-landingzone creates the role.
  "repo-agent" = {
    environment      = "dev"
    operator_secrets = true
    aws = {
      role_arn = "arn:aws:iam::346899848944:role/repo-agent-deploy"
      region   = "eu-west-2"
    }
  }
}

state_consumers = {
  # Looks its group up rather than creating it: RBAC Administrator on
  # rg-platform-dev would reach the workspace every app shares.
  "azure-container-apps" = {
    github_repo            = "jay-withers/azure-container-apps"
    deploy_resource_groups = ["rg-platform-dev"]
    send_events            = true
  }

  # Applies to Cloudflare, not Azure: no resource group. Its edit token is on
  # `apply`, so a branch's plan never holds it.
  "cloudflare" = {
    github_repo       = "jay-withers/cloudflare"
    apply_environment = true
    send_events       = true
  }

  # Applies to Port, not Azure: no resource group. Its credentials are on
  # `apply`, so a branch never holds them.
  "developer-portal" = {
    github_repo       = "jay-withers/developer-portal"
    apply_environment = true
    send_events       = true
  }

  # Applies to Sentry, not Azure: no resource group. Its edit token is on
  # `apply`, so a branch's plan never holds it.
  "sentry" = {
    github_repo       = "jay-withers/sentry"
    apply_environment = true
    send_events       = true
  }

  "career" = {
    github_repo            = "jay-withers/career"
    send_events            = true
    deploy_resource_groups = ["rg-career-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  # Only its failover standby is on Azure. Its Google identity is in
  # pipeline_environments, on the same `dev` environment. Removing either entry
  # deletes that environment and the other's variables: forget it first with
  # `moved` and `removed { destroy = false }`, as #190 did.
  "health" = {
    github_repo            = "jay-withers/health"
    send_events            = true
    deploy_resource_groups = ["rg-health-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  "security-testing" = {
    github_repo            = "jay-withers/security-testing"
    send_events            = true
    deploy_resource_groups = ["rg-sectest-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  # Its workspace role assignment is outside its group, so it applies locally.
  "observability" = {
    github_repo            = "jay-withers/observability"
    send_events            = true
    deploy_resource_groups = ["rg-observability-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  # Its certificate is on cae-platform-dev, which the join role can't write,
  # so an apply that recreates it runs locally.
  "market-agent" = {
    github_repo            = "jay-withers/market-agent"
    send_events            = true
    deploy_resource_groups = ["rg-marketagent-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }
}
