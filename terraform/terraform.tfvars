# The set of repositories this module manages, and the catalogue of what each
# one is for. To add a new repo: add an entry here and open a PR - this file is
# the only list of every repository, and Terraform applies `description` and
# `topics` to GitHub, so the catalogue cannot drift from what actually exists.
#
# `required_status_checks` must match the exact status-check context each repo's
# CI reports - see CLAUDE.md's note on this (a reusable-workflow call reports as
# `<caller job id> / <reusable job name>`, not the bare job id), and confirm with
# `gh pr checks` against that repo.
#
# The grouping below is for readers only; a map has no order as far as Terraform
# is concerned.
repos = {
  # ---------------------------------------------------------------------------
  # Azure estate. The landing zone and the shared infrastructure deployed into
  # it. Apply order runs downwards: nothing below stands alone.
  # ---------------------------------------------------------------------------

  "azure-landingzone" = {
    description = "Terraform for a single-subscription Azure landing zone, built as a home lab on a Visual Studio subscription's $150/month credit"
    topics      = ["azure", "terraform", "landing-zone"]
    # The root of the estate. Its `connectivity` component owns the hub VNet and
    # the private DNS zones, and its `landingzones` component vends resource
    # groups and identities to the spokes. Both must be applied before any spoke
    # can deploy. Also the home of the `allowed-locations-dev` policy assignment
    # that confines everything else to westeurope/northeurope.
    # Plans on merge and applies when cd-terraform is run by hand, from the
    # main-only `apply` environment in pipeline_environments below. Like
    # github-repos, pull requests get no credentialled plan: the only identity
    # that can read everything it manages is the apply one, which branch code
    # never gets. Read the real plan in the `terraform-pending` issue.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "terraform-root-aks" = {
    description = "Private AKS cluster with Flux GitOps, VNet, Key Vault, Loki log storage and a jump box, deployed as an application landing zone spoke"
    # `no-scan` while parked (since 2026-11-19): repo-agent skips repos with
    # that topic entirely (only named under "Ignored by topic"), so the digest
    # stops listing its failing Renovate PRs, and its alerts and issues too.
    # Drop the topic when it's unparked.
    topics = ["azure", "terraform", "aks", "kubernetes", "flux", "no-scan"]
    # A spoke of azure-landingzone rather than a standalone root module: the
    # resource group and identity are vended to it, so there is no `location`
    # variable and the cluster's identity cannot create resource groups. It
    # creates both halves of the hub peering, since one side alone stays
    # Initiated.
    #
    # `ci-gitops` is the always-running (`if: always()`) gate over `validate`,
    # same shape as this repo's own `ci-terraform`, and stays required. But
    # `changes`/`validate` are safe to require too, not "pending forever" as
    # previously assumed here: `validate` skips conditionally, but only the
    # *job* is gated (`if: needs.changes.outputs.gitops`) - the workflow's own
    # `on: pull_request` has no path filter, so both jobs are always created
    # and a skip reports a completed "skipped" conclusion, which GitHub's
    # required status checks treat as passing. Confirmed by reading
    # `gh pr checks` on terraform-root-aks#52 rather than inferring it from
    # the YAML.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "ci-gitops" },
      { context = "changes" },
      { context = "validate" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "azure-container-apps" = {
    description = "Shared Azure Container Apps environment every project deploys onto, plus the Log Analytics workspace and alerting behind it"
    topics      = ["azure", "terraform", "container-apps"]
    # One environment for every project, rather than one per project. It holds
    # only what is genuinely shared - the Container Apps environment, the Log
    # Analytics workspace, Application Insights and the job-failure alert - and
    # no Key Vault, identity or workload. Those belong to whichever project needs
    # them. Consumers resolve it by name with a data source rather than
    # `terraform_remote_state`, so no repo needs access to another's state.
    #
    # The environment carries no `workload_profile` block, which is what keeps it
    # free at idle; the Log Analytics daily quota is now shared, so exhausting it
    # stops ingestion for every project at once.
    #
    # Read literally off `gh pr checks` on azure-container-apps#2, not inferred
    # from the workflow files. `terraform-plan` is the always-reporting gate over
    # the local plan legs; it is `if: always()` and treats a skipped plan as
    # success, so a PR touching no Terraform still reports it.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "cloudflare" = {
    description             = "Terraform for the jaywithers.uk DNS records on Cloudflare: every app's custom-domain CNAME and asuid TXT, and mail records"
    topics                  = ["cloudflare", "dns", "terraform"]
    generated_from_template = "template-repo-terraform-root"
    # Not Azure, but the front of it: each app's custom domain is a CNAME and
    # an asuid TXT record here, and its managed certificate validates against
    # them, so they must stay DNS only (never proxied). Owns the zone's DNS
    # records only; the zone's own settings stay manual in the dashboard.
    #
    # Its identity is state-only (state_consumers below): it touches nothing
    # in Azure, and authenticates to Cloudflare with a zone-scoped API token
    # held as an environment secret on its `dev` environment.
    #
    # Read literally off `gh pr checks` on cloudflare#2. `terraform-plan` is
    # the always-reporting gate over the real plan against the zone, so a
    # PR touching no Terraform still reports it.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  # ---------------------------------------------------------------------------
  # Google Cloud estate. The foundations a workload on GCP needs, kept apart
  # from Azure rather than bolted onto it.
  # ---------------------------------------------------------------------------

  "gcp-landingzone" = {
    description             = "Terraform for the Google Cloud foundations: projects, Workload Identity Federation for GitHub Actions, Terraform state, an Artifact Registry proxy for ghcr.io and per-repo deploy identities"
    topics                  = ["gcp", "terraform", "landing-zone"]
    generated_from_template = "template-repo-terraform-root"
    # The GCP counterpart of azure-landingzone, and the first thing on Google
    # Cloud: nothing else in this file uses it yet. health moves here first, to
    # Cloud Run in europe-west1. Must be applied before any repo can deploy to
    # GCP.
    #
    # Its `bootstrap` component (projects, the state bucket, the Workload
    # Identity pool, its own pipeline identity, the budget) is applied by hand,
    # like azure-landingzone's. The rest plans on merge and applies through
    # cd-terraform with workflows' `cloud: gcp` (v1.32.0+), in the main-only
    # `apply` environment pipeline_environments below gives it, holding the
    # GCP_* variables that name what bootstrap created. Its state is in that
    # bootstrap's bucket.
    #
    # That bucket is not sttfsharedjw, so there is no state_consumers entry.
    #
    # The template's two checks, as for azure-landingzone, and for the same
    # reason never `terraform-plan`: its only identity that can read
    # everything is the main-only apply one, so pull requests get no plan and
    # nothing would report that check.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
    ]
    # Runs CodeQL (ci-codeql.yml, from the template), so new high/critical
    # alerts block merges.
    code_scanning = true
  }

  # ---------------------------------------------------------------------------
  # Workloads. Applications with their own Terraform, image and CD.
  # ---------------------------------------------------------------------------

  "market-agent" = {
    description             = "AI paper-trading experiment: an LLM recommends BUY/SELL/HOLD, a deterministic risk engine decides what is permitted, and simulated trades run against a paper broker. No real money"
    topics                  = ["azure", "terraform", "python", "llm", "fintech"]
    generated_from_template = "template-repo-terraform-root"
    # Infrastructure, the Python package behind it and a React dashboard, all in
    # one repo. Dev runs on the shared Container Apps environment, Log Analytics
    # and Application Insights in azure-container-apps; stg/prd would still
    # create their own, but are planned only on paper and never applied.
    #
    # Its database is a DuckDB file in blob storage, so nothing it owns bills
    # meaningfully while idle. It replaced a PostgreSQL Flexible Server (about
    # GBP 13/month), removed on 2026-11-05.
    #
    # Every workflow in that repo is a thin caller of a reusable workflow in
    # jay-withers/workflows, so all but one of these contexts is namespaced
    # `<caller job id> / <reusable job name>` rather than the bare job id -
    # `test / Test` is the Python suite via python.yml, `terraform / Terraform`
    # the credential-free validate via terraform.yml.
    #
    # Terraform takes two contexts, not one. `terraform / Terraform` is the
    # shared workflow's own gate and can only see the jobs inside it.
    # `terraform-plan` is the always-reporting gate over the credentialled dev
    # plan (terraform-deploy.yml, with the identity in state_consumers below).
    # Dropping either context silently stops guarding half of the Terraform CI.
    #
    # ci-container-build's two `build (...)` contexts are deliberately absent:
    # the build is path-filtered (apps/**), so it doesn't run on every PR.
    # `container-build` is that workflow's always-reporting gate instead -
    # passes when the build was skipped, fails when it failed (market-agent#109).
    # `Layout` (ci-dashboard.yml) runs unconditionally on every PR - read off
    # `gh pr checks` on market-agent#68.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "Layout" },
      { context = "container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml), so new high/critical alerts block merges.
    code_scanning = true
  }

  "repo-agent" = {
    # Go since 2026-11-27 (repo-agent#196): the estate's first Go app.
    description = "Scheduled agent that scans every jay-withers repository for improvements and checks Renovate is working, then emails a digest"
    topics      = ["azure", "go", "github-app", "renovate"]
    # The first tenant of azure-container-apps, and the proof that the
    # shared-environment split works: it owns its own resource group, Key Vault,
    # identity and job, and reaches the environment by name.
    #
    # Reads GitHub as a read-only GitHub App. What it remembers between runs
    # (first-seen dates, suppressions) is one JSON blob in its own storage
    # account. Its checks are what keep the entries in this file honest - a
    # missing description or topic list shows up in the weekly digest.
    #
    # Read literally off `gh pr checks` on repo-agent#2, not inferred from the
    # workflow files.
    #
    # ci-container-build's `build / Build repoagent` is deliberately absent: it
    # runs only when the image's paths change (cmd/**, internal/**, go.mod,
    # Dockerfile, ...), so a docs-only PR never reports it. Its always-reporting
    # `container-build` gate is required instead.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml), so new high/critical alerts block merges.
    code_scanning = true
  }

  # Renamed from gym-log on 2026-11-21: the app had grown past a training log
  # (Garmin sync, chat, weekly insights) and was already served at
  # health.jaywithers.uk. Its Azure names keep `gymlog`, and its
  # state_consumers entry keeps the key "gym-log" - see there.
  "health" = {
    description = "Health tracker: a twice-weekly full-body training log with progression suggestions, Garmin activity sync and weekly insights, on the shared Container Apps environment"
    topics      = ["azure", "python", "fastapi", "container-apps"]
    # The second tenant of azure-container-apps, and the first `container app`
    # on it rather than a scheduled job — so it is also the first thing there
    # with ingress, scale-to-zero replicas and a URL. Owns its own resource
    # group, Key Vault, identity and storage account; reaches the environment
    # by name.
    #
    # Its blob holds training history that nothing reconstructs, which is why
    # that storage account is the one resource in the estate carrying
    # `prevent_destroy`.
    #
    # Read literally off `gh pr checks` on health#17, not inferred from the
    # workflow files. `terraform / Validate (...)`/`terraform / Test (...)` and
    # `build / Build health` are deliberately absent, same reasoning as
    # repo-agent's `build` context: the matrix legs only run conditionally and
    # ci-container-build's build job is path-filtered, so a required check that
    # never reports on some PRs would leave those pending for ever.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml), so new high/critical alerts block merges.
    code_scanning = true
  }

  "finances" = {
    description             = "Personal finance tracker, on the shared Container Apps environment"
    topics                  = ["azure", "container-apps", "finance"]
    generated_from_template = "template-repo-terraform-root"
    # A third tenant of azure-container-apps, same shape as health: its own
    # resource group, Key Vault, identity and storage account, reaching the
    # shared environment by name rather than running its own.
    #
    # Read literally off `gh pr checks` on finances#12, not inferred from the
    # workflow files. `terraform / Validate (...)`/`terraform / Test (...)` and
    # `build / Build finances` are deliberately absent, same reasoning as
    # health's: the matrix legs only run conditionally and ci-container-build's
    # build job is path-filtered, so a required check that never reports on
    # some PRs would leave those pending for ever.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml), so new high/critical alerts block merges.
    code_scanning = true
  }

  "career" = {
    description             = "Career profile, LinkedIn-export import, job-opportunity aggregation and market/advancement insights, on the shared Container Apps environment"
    topics                  = ["azure", "python", "fastapi", "container-apps"]
    generated_from_template = "template-repo-terraform-root"
    # A fourth tenant of azure-container-apps, same shape as health/finances:
    # its own resource group, Key Vault, identity and storage account,
    # reaching the shared environment by name rather than running its own.
    #
    # Contexts below are provisional until real CI exists and `gh pr checks`
    # confirms the literal reported strings, same caveat as every other entry
    # in this file.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml), so new high/critical alerts block merges.
    code_scanning = true
  }

  "security-testing" = {
    description             = "Scheduled security scanner that runs DAST and vulnerability checks against every jay-withers app, on the shared Container Apps environment"
    topics                  = ["azure", "container-apps", "security", "pentest"]
    generated_from_template = "template-repo-terraform-root"
    # A fifth tenant of azure-container-apps, and the second scheduled job
    # there after repo-agent: its own resource group, Key Vault, identity and
    # job, reaching the shared environment by name. It only targets
    # jay-withers' own apps.
    #
    # Public like every repo in this file, so it holds tooling and config only.
    # Findings are never committed: they leave the job by some other route
    # (blob storage or a digest), not through git.
    #
    # Contexts below are provisional until real CI exists and `gh pr checks`
    # confirms the literal reported strings, same caveat as career's.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml), so new high/critical alerts block merges.
    code_scanning = true
  }

  "observability" = {
    description             = "Dashboards over the shared Log Analytics workspace (obsview, an ASP.NET Core app): deploys, health, jobs, spend and security findings for every app on the shared Container Apps environment"
    topics                  = ["azure", "container-apps", "dotnet", "observability"]
    generated_from_template = "template-repo-terraform-root"
    # A seventh tenant of azure-container-apps: its own resource group,
    # identity and a scale-to-zero container app running obsview (an ASP.NET
    # Core dashboards app that replaced Grafana, the estate's first .NET app,
    # ported from FastAPI in November 2026), reaching the shared environment
    # by name. It keeps no state: every view is a query on the workspace.
    # Alerting stays in Azure Monitor, so nothing depends on it being awake.
    #
    # Read literally off `gh pr checks` on observability#20 and #23, not
    # inferred from the workflow files. `terraform-plan` and `container-build`
    # are the always-reporting gates over the path-filtered `plan` and `build`
    # jobs, and `changes` (ci-container-build's path filter) always runs.
    # `test / Test` (ci-dotnet.yml, obsview's tests, through workflows'
    # dotnet.yml; ci-python.yml until the .NET port, observability#127) has no
    # path filter and reported on every PR from observability#91 to #99.
    # `build / Build obsview`, `plan / ...` and `terraform / Validate (...)`/
    # `terraform / Test (...)` are deliberately absent: when skipped they report
    # under a different context (`build`, `plan`) or a matrix placeholder, so a
    # required check on those names would leave some PRs pending for ever.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
      { context = "changes" },
      { context = "container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  # ---------------------------------------------------------------------------
  # Shared tooling. Consumed by nearly every repo above, so a change here is a
  # change everywhere - which is the point of them existing.
  # ---------------------------------------------------------------------------

  "github-repos" = {
    description = "Terraform that creates and manages every jay-withers GitHub repository, including this one"
    topics      = ["github", "terraform"]
    # This repo, and the catalogue you are reading. It is the single source of
    # truth for which repositories exist, their descriptions, topics and branch
    # protection, plus the shared Terraform state storage account and the OIDC
    # identities that let each repo plan against it (and, for those with
    # `deploy_resource_groups`, apply on merge).
    #
    # Plans on PRs and merges, applies when cd-terraform is run by hand, as an
    # identity azure-landingzone grants (see terraform/README.md's Auth).
    # `make apply` locally still works as break-glass. Because it reads local
    # tfvars, it can be run from a branch - which is how a required check that
    # nothing reports gets unstuck without an admin bypass.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
      { context = "terraform-plan" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "workflows" = {
    description = "Reusable GitHub Actions workflows - terraform, pre-commit, python, docker and release - called by every other repository via workflow_call"
    topics      = ["github-actions", "ci-cd", "reusable-workflows"]
    # Every ci-/cd- workflow in every repo above is a thin caller of something
    # here, pinned by commit SHA with the tag as a comment. A change to how a job
    # *works* belongs here so every consuming repo picks it up; only what is
    # specific to a repo stays in that repo.
    #
    # This is also why the contexts throughout this file are namespaced: a
    # reusable-workflow call reports as `<caller job id> / <reusable job name>`.
    #
    # The go, node, dotnet and terraform contexts are _self_ci.yml's
    # self-tests: each runs a reusable workflow against a sample under tests/,
    # on every event with no path filter, so none sits pending. Required so a
    # change that breaks a reusable workflow, Renovate's auto-merged ones
    # included, can't merge (v1.41.0 added the terraform one).
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "go / Test" },
      { context = "node / Test" },
      { context = "dotnet / Test" },
      { context = "terraform / Terraform" },
    ]
    # Runs CodeQL (_self_codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "renovate" = {
    description = "Centralised Renovate configuration presets that every repository extends, so dependency-update policy is changed in one place"
    topics      = ["renovate", "dependencies", "automation"]
    # Renamed from `template-renovate`. Consumers must extend
    # `github>jay-withers/renovate`: the old name resolves only through GitHub's
    # rename redirect, which disappears the moment anything is created at the old
    # path, and would break preset resolution in every repo at once with nothing
    # to announce it.
    #
    # "validate" is reported by an app integration rather than a plain
    # Actions job - see gh api repos/jay-withers/renovate/rulesets.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "validate", integration_id = 15368 },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "dev-containers" = {
    description = "Multi-arch container images every app builds from or deploys with - python-app, dotnet-app, their builders and placeholder - published to ghcr.io"
    topics      = ["docker", "ghcr", "azure"]
    # Referenced by tag from each app's Dockerfile and Terraform. It used to
    # build the dev-container images too (base, terraform, k8s); local tools now
    # come from mise (each repo's mise.toml, plus toolchain).
    #
    # `base (...)`/`leaves (...)` (ci-container-build.yml) are deliberately
    # absent: that workflow path-filters them to `images/**`, so a docs-only PR
    # never runs them and a required check on either would be pending for
    # ever. Require its `ci-container-build` gate job instead - it depends on
    # changes/base/leaves and always reports, failing only if one of them
    # actually failed (a path-filtered skip still passes). Requiring the bare
    # `changes` job here (as this used to) didn't catch that: `changes` always
    # succeeds regardless of whether base/leaves themselves passed, which is
    # how dev-containers#81 merged with its arm64 build broken.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "ci-container-build" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "appkit" = {
    description             = "Shared Python library for the jay-withers apps - security headers, the passcode gate, secret resolution, selfcheck and the backup job - installed from a git tag"
    topics                  = ["python", "fastapi", "library", "azure"]
    generated_from_template = "template-repo-base"
    # Replaces the modules career, finances and health each carry a copy of
    # (api/headers.py verbatim in all three, the passcode gate, selfcheck and
    # backup.py adapted from one another), so a fix is made once. The apps
    # install it as `appkit @ git+https://github.com/jay-withers/appkit@vX.Y.Z`,
    # which is why it is public like every repo here: a Docker build fetches
    # it with no token. Renovate bumps the tag.
    #
    # `test / Test` is ci-python (pytest, mypy, diff coverage): every app
    # picks up a release on its next bump, so a red suite must never merge.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "test / Test" },
    ]
    # Runs CodeQL (ci-codeql.yml, from the template), so new high/critical
    # alerts block merges.
    code_scanning = true
  }

  "toolchain" = {
    description = "Bootstrap script that installs mise and the Azure, Kubernetes and Terraform toolchain on a fresh WSL or macOS machine"
    topics      = ["bootstrap", "macos", "wsl", "azure", "mise"]
    # What you run on a new laptop before any repo is cloned: installs mise and
    # the global tools. Each repo's mise.toml pins what that repo needs after
    # that.
    #
    # `linux`/`macos` (test-install.yml) skip conditionally (only when `src/**`
    # changes), but the workflow's own `on: pull_request` trigger has no path
    # filter, so both jobs are always created and report a completed "skipped"
    # conclusion rather than never running at all - GitHub treats a skipped
    # required check as passing, not pending. That's what makes them safe to
    # require directly, unlike career's ci-container-build (a workflow-level
    # `paths:` filter, which never creates the check run on a non-matching PR
    # and would leave a required check pending forever). Confirmed by reading
    # `gh pr checks` on toolchain#40 rather than inferring it from the YAML.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "changes" },
      { context = "linux" },
      { context = "macos" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "factory" = {
    description             = "Front door for working across every jay-withers repository with Claude Code: clones them all on demand and ships each change as a PR in the repo it belongs to"
    topics                  = ["claude-code", "automation", "mise"]
    generated_from_template = "template-repo-base"
    # Holds no application code of its own. It reads this file's repos (via
    # `gh repo list`, which returns the descriptions and topics applied from
    # here) into a gitignored repos/ folder, and does each task in a git
    # worktree of the target repo, so every change still lands through that
    # repo's own CI and "Protect main" ruleset. Merging and `make apply` stay
    # human steps - its .claude/settings.json denies both.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "template-repo-base" = {
    description = "Language-agnostic repository template: mise-pinned tools, pre-commit hooks, CI workflows, Renovate and Conventional Commits, with no application code"
    topics      = ["template", "scaffolding"]
    # The floor every new repo starts from. `generated_from_template` elsewhere
    # in this file records which repos came from a template, but GitHub applies
    # it only at creation - changing it later does nothing, so a template change
    # never propagates to repos already made from it.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  "template-repo-terraform-root" = {
    description = "Repository template for an Azure Terraform root configuration: template-repo-base plus Terraform pre-commit hooks, tflint, terraform-docs and checkov"
    topics      = ["template", "scaffolding", "terraform", "azure"]
    # The starting point for every Terraform repo above; market-agent is the one
    # recorded as generated from it. Note the name is the only thing template
    # about it - it is a plain repo, and its own CI runs against the scaffold.
    required_status_checks = [
      { context = "pre-commit / Pre-commit" },
      { context = "terraform / Terraform" },
    ]
    # Runs CodeQL (ci-codeql.yml) over its GitHub Actions workflows, so new
    # high/critical alerts block merges.
    code_scanning = true
  }

  # ---------------------------------------------------------------------------
  # Standalone. Not part of the estate and not consumed by anything.
  # ---------------------------------------------------------------------------

  "git-demo" = {
    description = "A hands-on git walkthrough for someone who has never used it, with pre-commit hooks switched on deliberately so some commits get rejected"
    topics      = ["git", "learning", "tutorial"]
    # Teaching material rather than infrastructure. It carries no CI workflows
    # and no renovate.json on purpose, so it will show up in repo-agent's digest
    # as missing both - expected, not a defect, and the reason that agent reports
    # rather than enforces.
  }
}

# Environments for repos that apply from their own pipeline with an identity
# azure-landingzone or gcp-landingzone creates, rather than one made here -
# see var.pipeline_environments.
pipeline_environments = {
  # azure-landingzone's own apply identity (its bootstrap component's
  # main.pipeline.tf): Contributor + User Access Administrator on the
  # subscription, so main only. cd-terraform and the nightly drift check run
  # here.
  "azure-landingzone" = {
    environment = "apply"
    identity = {
      name           = "uai-azure-landingzone-apply-dev"
      resource_group = "rg-tfstate-dev"
    }
    main_only   = true
    send_events = true
  }

  # The identity landingzones vends to the AKS spoke: Contributor and RBAC
  # Administrator on its own resource group, plus targeted hub grants.
  # Not main only, as for every consumer's `dev`; its federated credential for
  # this environment is landingzones' `environment-dev`.
  "terraform-root-aks" = {
    environment = "dev"
    identity = {
      name           = "uai-aks-dev"
      resource_group = "rg-aks-dev"
    }
    send_events = true
    # Its vault and Loki grants name the operator by object ID rather than
    # following whoever applies.
    operator_variables = true
  }

  # gcp-landingzone's own apply identity (its bootstrap component's
  # main.pipeline.tf), federated to this environment's subject only. Its
  # roles stop at the apps folder, the platform project and its own state
  # prefix, but it can grant within them, so main only, like
  # azure-landingzone's. cd-terraform will run here once foundation exists.
  "gcp-landingzone" = {
    environment = "apply"
    gcp = {
      workload_identity_provider = "projects/729113118420/locations/global/workloadIdentityPools/github/providers/github-actions"
      service_account            = "gcp-landingzone-apply@jaywithers-platform.iam.gserviceaccount.com"
    }
    main_only = true
  }
}

# The "shared" Terraform state storage account this repo creates access to —
# see state.tf/identities.tf, and scripts/bootstrap-state.ps1 for how the
# account itself is created. To add a consumer, add an entry here: its
# container is created alongside its identity.
state_consumers = {
  # github-repos itself isn't one: it plans and applies only as
  # azure-landingzone's apply identity, in its main-only `apply` environment,
  # and its own container is state.tf's `self`.
  # Every consumer below applies dev from its own pipeline, so each also gets
  # Contributor on its dev resource group - see deploy.tf. With
  # create_resource_groups the group itself is created here and the pipeline
  # also gets conditioned RBAC Administrator on it; each existing group was
  # imported from the one the repo's own first apply made.
  # Deliberately left looking its group up: RBAC Administrator on
  # rg-platform-dev would reach the workspace and the events rule
  # every app shares, for a platform that rarely changes and applies locally.
  # Sends events for its nightly drift check.
  "azure-container-apps" = {
    github_repo            = "jay-withers/azure-container-apps"
    deploy_resource_groups = ["rg-platform-dev"]
    send_events            = true
  }

  # No resource group, no Reader: it applies to Cloudflare, not Azure. Its
  # only Azure rights are its own state container and, for the nightly drift
  # check's OpsEvents_CL row, the events rule.
  "cloudflare" = {
    github_repo = "jay-withers/cloudflare"
    send_events = true
  }

  "repo-agent" = {
    github_repo            = "jay-withers/repo-agent"
    send_events            = true
    deploy_resource_groups = ["rg-repoagent-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  # The repo is jay-withers/health (renamed from gym-log), but the key stays
  # "gym-log": it names the state container (`gym-log`, prevent_destroy, which
  # health's backends/dev.hcl points at) and the deploy identity, named from
  # the key, whose client ID and RBAC on rg-gymlog-dev the pipeline uses.
  # Renaming the key would replace both. Nothing parses the key as a repo
  # name: every repo lookup goes through github_repo.
  "gym-log" = {
    github_repo            = "jay-withers/health"
    send_events            = true
    deploy_resource_groups = ["rg-gymlog-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  "finances" = {
    github_repo            = "jay-withers/finances"
    send_events            = true
    deploy_resource_groups = ["rg-finances-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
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

  "security-testing" = {
    github_repo            = "jay-withers/security-testing"
    send_events            = true
    deploy_resource_groups = ["rg-sectest-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  # Its workspace role assignment is outside its group, so RBAC Administrator
  # doesn't cover it; it stays as applied locally.
  "observability" = {
    github_repo            = "jay-withers/observability"
    send_events            = true
    deploy_resource_groups = ["rg-observability-dev"]
    create_resource_groups = true
    join_container_app_environments = [
      { resource_group = "rg-platform-dev", name = "cae-platform-dev" },
    ]
  }

  # The dashboard's managed certificate lives on cae-platform-dev, which the
  # join role can't write, so an apply that (re)creates it still runs locally.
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
