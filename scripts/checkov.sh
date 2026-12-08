#!/usr/bin/env bash
# Runs checkov against terraform/ with terraform.tfvars applied, so checks
# that depend on concrete variable values are evaluated against what's
# actually deployed, not unresolved variables.
#
# Adapted from jay-withers/template-repo-terraform-root's
# scripts/checkov-per-env.sh - that repo loops this over
# terraform/environments/*.tfvars because it deploys the same module to
# several environments; this repo has exactly one deployment and one
# terraform.tfvars, so the loop collapses to a single invocation.
#
# Not passing --download-external-modules: the configuration calls no
# external modules, and the flag costs checkov's own graph-building time.
# Add it if a module with resources of its own comes in.
#
# --skip-check CKV_GIT_1 ("repository should be private"): every repo this
# module manages is deliberately public (repo_defaults.visibility in
# locals.tf) - that's the point of the account, not a gap to fix.
set -euo pipefail

repo_root=$(git rev-parse --show-toplevel)
tf_dir="$repo_root/terraform"

checkov -d "$tf_dir" --var-file "$tf_dir/terraform.tfvars" --quiet --compact --skip-check CKV_GIT_1
