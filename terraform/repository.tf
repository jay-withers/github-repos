resource "github_repository" "this" {
  for_each = var.repos

  name        = each.key
  description = each.value.description
  topics      = each.value.topics

  has_issues      = local.repo_defaults.has_issues
  has_projects    = local.repo_defaults.has_projects
  has_wiki        = local.repo_defaults.has_wiki
  has_discussions = local.repo_defaults.has_discussions

  visibility = local.repo_defaults.visibility

  is_template = startswith(each.key, "template-repo-")

  dynamic "template" {
    for_each = each.value.generated_from_template != null ? [each.value.generated_from_template] : []
    content {
      owner      = "jay-withers"
      repository = template.value
    }
  }

  allow_squash_merge = local.repo_defaults.allow_squash_merge
  allow_merge_commit = local.repo_defaults.allow_merge_commit
  allow_rebase_merge = local.repo_defaults.allow_rebase_merge
  allow_auto_merge   = local.repo_defaults.allow_auto_merge

  delete_branch_on_merge      = local.repo_defaults.delete_branch_on_merge
  squash_merge_commit_title   = local.repo_defaults.squash_merge_commit_title
  squash_merge_commit_message = local.repo_defaults.squash_merge_commit_message

  # No advanced_security block: GitHub rejects it on a public repo.
  security_and_analysis {
    secret_scanning {
      status = local.repo_defaults.secret_scanning
    }
    secret_scanning_push_protection {
      status = local.repo_defaults.secret_scanning_push_protection
    }
  }

  lifecycle {
    ignore_changes = [
      # Create-time only, but read back on every refresh: a permanent diff
      # on every repo made from a template.
      template,
      # Undeclared, but GitHub still reports it on some older repos.
      security_and_analysis[0].secret_scanning_non_provider_patterns,
    ]
  }
}

# Renovate's security updates are blind to CVEs without these alerts.
resource "github_repository_vulnerability_alerts" "this" {
  for_each = github_repository.this

  repository = each.value.name
  enabled    = true
}

# The provider has no resource for private vulnerability reporting. `gh api`,
# not curl, so it authenticates exactly as the provider does. Turning it off
# is a manual DELETE.
resource "terraform_data" "private_vulnerability_reporting" {
  for_each = github_repository.this

  triggers_replace = [each.value.full_name]

  provisioner "local-exec" {
    command = "gh api --silent --method PUT repos/${each.value.full_name}/private-vulnerability-reporting"
  }
}

# gym-log was renamed to health; without these the provider would destroy it
# and create an empty health.
moved {
  from = github_repository.this["gym-log"]
  to   = github_repository.this["health"]
}

moved {
  from = github_repository_vulnerability_alerts.this["gym-log"]
  to   = github_repository_vulnerability_alerts.this["health"]
}

moved {
  from = terraform_data.private_vulnerability_reporting["gym-log"]
  to   = terraform_data.private_vulnerability_reporting["health"]
}
