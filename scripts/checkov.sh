#!/usr/bin/env bash
# Adapted from the template's checkov-per-env.sh: one terraform.tfvars, so no
# loop. CKV_GIT_1 is skipped because every repo here is public on purpose.
set -euo pipefail

repo_root=$(git rev-parse --show-toplevel)
tf_dir="$repo_root/terraform"

checkov -d "$tf_dir" --var-file "$tf_dir/terraform.tfvars" --quiet --compact --skip-check CKV_GIT_1
