terraform {
  required_version = ">= 1.9"

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-shared"
    storage_account_name = "sttfsharedjw"
    container_name       = "github-repos"
    key                  = "terraform.tfstate"
    use_azuread_auth     = true
  }
  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    # Used only by data.tf/identities.tf/state.tf, for the "shared" Terraform
    # state storage account this repo creates access to (not the account
    # itself — see scripts/bootstrap-state.ps1). Every other resource here is
    # GitHub, not Azure.
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    # Nothing here uses it any more: the archived Azure/naming module pulled
    # it in, and its random_string resources are still in state until the
    # plan that removes the module is applied, which needs this provider to
    # destroy them. The constraint is the module's own, so the committed lock
    # file stays as it is (HashiCorp provider freeze). Drop it, and its lock
    # entry, once that apply has run.
    random = {
      source  = "hashicorp/random"
      version = ">= 3.3.2"
    }
  }
}

# Token comes from the GITHUB_TOKEN env var (the provider's default) - never
# hardcode it here. Locally that's a personal PAT with admin rights on every
# repo below; in CI it's the TF_GITHUB_TOKEN secret on the job's GitHub
# environment, `apply`, an admin PAT. See
# terraform/README.md for how to create and scope it.
provider "github" {
  owner = "jay-withers"
}

# Subscription comes from ARM_SUBSCRIPTION_ID in the environment — azurerm
# 4.x requires it explicitly, it does not infer it from the az CLI context.
provider "azurerm" {
  features {}
}
