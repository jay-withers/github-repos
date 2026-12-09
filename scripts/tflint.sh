#!/usr/bin/env bash
# Adapted from the template's tflint-per-env.sh: one terraform.tfvars, so no
# loop.
set -euo pipefail

repo_root=$(git rev-parse --show-toplevel)
tf_dir="$repo_root/terraform"

tflint --init --chdir="$tf_dir"
tflint --chdir="$tf_dir" --var-file=terraform.tfvars
