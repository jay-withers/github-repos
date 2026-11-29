# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo does

A Terraform root module, in `terraform/`, that creates and manages every
repository under `github.com/jay-withers` — including this one — via the
`integrations/github` provider: settings, the "Protect main" ruleset and its
required checks, Actions variables and environments, and the per-repo Azure
identities and state containers the pipelines use. `terraform/terraform.tfvars`
is the estate's canonical catalogue. See `terraform/README.md` for the module
itself. The repo was built from `template-repo-base`, so the tooling sections
below (mise, pre-commit, Conventional Commits, CI naming) follow that
baseline.

## Tools

`mise.toml` pins Terraform, TFLint, terraform-docs, Checkov, pre-commit,
Python and shellcheck. `make install` runs `mise install`, then wires up the
hooks. The shared workflows (v1.26.1+) install the same versions in CI, so a
new tool or version bump goes in `mise.toml`. A machine is set up once with
jay-withers/toolchain. There is no dev container.

## Commands

`make` with no target prints the self-documenting help (the default goal).

```bash
make install           # install pre-commit hooks (run once after cloning)
make lint               # run all pre-commit hooks against every file
make bootstrap          # create/update the shared Terraform state account — see terraform/README.md's Auth section
make init/fmt/validate/plan/apply/destroy  # terraform/ — see terraform/README.md for required auth
```

## Commit messages

Commits must follow [Conventional Commits](https://www.conventionalcommits.org/) — enforced by commitlint at commit-msg time. Examples: `feat: add health check endpoint`, `fix: correct retry backoff`, `chore: bump dependency`.

## Pre-commit config

Hooks are in `.pre-commit-config.yaml` at the repo root, all pinned by commit
SHA with the tag as a frozen comment. They're intentionally language-agnostic:
`pre-commit/pre-commit-hooks` basics (large-file / case-conflict /
merge-conflict / symlink / YAML / EOF / whitespace / line-ending / shebang
checks, and `no-commit-to-branch` which blocks direct commits to `main`),
`gitleaks` (secret scanning), `actionlint` (GitHub Actions linting),
`shellcheck` (shell scripts), and `commitlint` (Conventional Commits, at the
`commit-msg` stage). When a repo derived from this template gains a language,
add its formatter/linter hooks here rather than replacing these.

On top of that language-agnostic baseline, this repo's own `terraform/`
application adds `antonbabenko/pre-commit-terraform`'s `terraform_fmt`/
`terraform_validate`/`terraform_docs` (the latter appends a generated
Requirements/Providers/Modules/Resources/Inputs/Outputs block to the bottom
of `terraform/README.md`, between `<!-- BEGIN_TF_DOCS -->`/`<!-- END_TF_DOCS
-->` markers, on every hook run - the hand-written prose above those markers
is never touched), plus three local, unpinned hooks aligned with
[jay-withers/template-repo-terraform-root](https://github.com/jay-withers/template-repo-terraform-root/blob/main/.pre-commit-config.yaml)'s
own (see each script's header comment for exactly what's copied vs. adapted):

- `scripts/check-tf-standards.sh` - the file-layout house rules shared across
  every jay-withers Terraform repo: `data`/`locals`/`variable`/`output` blocks
  each live in their own dedicated file (`data.tf`, `locals.tf`,
  `variables.tf`, `outputs.tf`, or a `<block-type>.<name>.tf` variant, e.g.
  `data.state.tf`), and `terraform{}`/`provider{}` blocks share a single
  `versions.tf`. The `data`/`terraform`/`provider` rules started here and are
  now upstream in the template, so this is a verbatim copy of
  `template-repo-terraform-root`'s `scripts/check-tf-standards.sh` -
  re-copy rather than hand-editing if it changes there.
- `scripts/tflint.sh` / `scripts/checkov.sh` - run against `terraform/` with
  `terraform.tfvars` applied (`terraform/.tflint.hcl` enables the `azurerm`
  ruleset plugin), replacing `pre-commit-terraform`'s own
  `terraform_tflint`/`terraform_checkov` hooks entirely. The template repo
  loops this per `terraform/environments/*.tfvars` file since it deploys the
  same module to several environments; this repo has exactly one deployment
  and one `terraform.tfvars`, so the loop collapses to a single invocation.
  `checkov.sh` skips `CKV_GIT_1` ("repository should be private") -
  `repo_defaults.visibility` in `locals.tf` deliberately makes every managed
  repo public, so that finding is by design, not a gap.

## CI

Workflows are prefixed `ci-` (pull-request checks) or `cd-` (post-merge delivery):

- **ci-lint** (`.github/workflows/ci-lint.yml`): runs all linters
  on PRs to `main` via the `pre-commit` job, which calls the reusable workflow
  `jay-withers/workflows/.github/workflows/pre-commit.yml` (pinned by
  commit SHA, with the tag as a comment) rather than inlining the steps. Because
  it's a reusable-workflow call, the status-check context it reports on a PR is
  `pre-commit / Pre-commit` (`<caller job id> / <reusable job name>`), not the
  bare `pre-commit` job id — see the note on `required_status_checks` under
  GitHub repo settings. The reusable workflow's `terraform` input defaults to
  `false` but is set to `true` here, since `.pre-commit-config.yaml` runs
  `terraform_fmt`/`terraform_validate` against `terraform/` and those hooks
  need a real Terraform binary on the runner (without this the job fails with
  "Neither Terraform nor OpenTofu binary could be found").
- **cd-tag** (`.github/workflows/cd-tag.yml`): auto-creates a semver tag (and a
  matching GitHub release) on every merge to `main` from the Conventional
  Commits since the last release, via the shared
  `jay-withers/workflows/.github/workflows/release.yml` reusable
  workflow (default bump: patch).
- **ci-terraform** (`.github/workflows/ci-terraform.yml`): credential-free
  validate only (`terraform / Terraform`, and the `terraform-plan` gate the
  ruleset requires). **No credentialled plan on PRs**, deliberately: the only
  identity and token that can read everything here are the apply ones, kept
  in the main-only `apply` environment. Read the real plan in the
  `terraform-pending` issue a merge opens.
- **cd-terraform** (`.github/workflows/cd-terraform.yml`): the estate's usual
  flow. A merge touching Terraform plans and opens a `terraform-pending`
  issue; **Actions → cd-terraform → Run workflow** applies that plan. Both run
  in the `apply` environment, which only `main` can deploy to, as
  `uai-github-repos-apply-dev` (Contributor + User Access Administrator on the
  subscription, created and granted by `make bootstrap`, run by hand as an
  Owner, never by Terraform here) with an admin `TF_GITHUB_TOKEN` environment secret, the repo's one
  PAT. `apply` is the only environment; `schedule-drift` plans there nightly.
- **manual-remove-lock** (`.github/workflows/manual-remove-lock.yml`): run by
  hand only. Removes one management lock from a consumer's resource group
  (only the groups listed in `deploy_resource_groups`), as the apply identity
  in `apply`. Consumer pipelines can create locks but not delete them (the
  Resource Lock Creator role in `terraform/deploy.tf`), so this is how a
  store-of-record lock comes off. It defaults to a dry run. Afterwards, drop the
  repo's `azurerm_management_lock` or the next plan recreates it. Inline
  rather than a `workflows` call, since only this repo's identity may run it.

## Renovate

`renovate.json` extends the shared preset
`github>jay-withers/renovate` (see that repo for the policy: batched
Monday schedule, automerge of non-major dev deps/pins/digests via
`platformAutomerge` — which needs repo-level auto-merge, set by `terraform/`
(see GitHub repo settings below) — dependency dashboard, semantic commits,
and the `pre-commit` manager that keeps frozen hook revisions in
`.pre-commit-config.yaml` up to date), plus a local `autoApprove: true` so
those low-risk updates can clear the branch-protection review requirement.
Docker/GitHub Actions/Terraform/npm groupings are included in the shared
preset and activate automatically if a derived repo adds those ecosystems.

## GitHub repo settings

`terraform/repository.tf` and `terraform/ruleset.tf` (see `## Terraform`
below) are the sole mechanism for the platform settings that can't live in
files: repo-level auto-merge (required for `renovate.json`'s
`platformAutomerge`), delete-branch-on-merge, and a "Protect main" ruleset on
`main` requiring each repo's status checks (`required_status_checks` in
`terraform/terraform.tfvars`'s `var.repos`) and 0 approving reviews, with the
Renovate GitHub App (looked up via `gh api apps/renovate`) and the repo Admin
role (built-in `RepositoryRole` actor_id 5) exempted as `bypass_mode: always`
bypass actors on the ruleset.

GitHub only honours ruleset `bypass_actors` on repos owned by an
**organisation** — on this personal (User-owned) account those entries are
accepted by the API but silently have no effect. That's fine here:
`required_approving_review_count` is fixed at 0 for every repo, so there's no
review requirement for the (currently inert) bypass actors to unblock in the
first place — a working exemption for the Renovate app only starts to matter
if the account ever moves to an org and reviews get required, which is why
the bypass actors are declared anyway. Status checks are still required and
direct pushes to `main` are still blocked.

Every jay-withers repo, this one included, is already listed in
`terraform/terraform.tfvars`'s `var.repos`, so this is the only mechanism —
there's no separate one-time bootstrap step anymore. A genuinely new repo
(not yet in `var.repos`) simply has GitHub's default settings until it's
added there and `make apply` is run.

## Terraform

`terraform/` creates and manages every jay-withers GitHub repository, this
one included, via the `integrations/github` provider — see
`terraform/README.md` for the module itself (what it manages, state, auth)
and `make init`/`fmt`/`validate`/`plan`/`apply`/`destroy` above. It
normalizes every repo onto the settings `terraform-root-aks` had configured
by hand (squash-only merge methods, delete-branch-on-merge, the same
"Protect main" ruleset shape), overriding only each repo's description,
topics, and required status checks. State is **remote**, in the "shared"
Terraform state storage account this module also manages access to (backend
block in `versions.tf`) — durability comes from that account's blob
versioning and soft-delete, not from any import/recovery mechanism in the
module itself. Changes apply through `cd-terraform` (see CI above); `make apply`
locally is break-glass, for when an apply has broken the `apply` environment
or its identity. See `terraform/README.md` for auth.

## Decisions not to re-litigate

Changes considered and declined, one line each: what, why not, and what
would change the answer. Reviews read this first, so they don't propose
them again.

- None yet.
