terraform {
  required_version = ">= 1.9"

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-shared"
    storage_account_name = "sttfsharedjw2"
    container_name       = "github-repos"
    key                  = "terraform.tfstate"
    use_azuread_auth     = true
  }
  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    # Unused; kept until the apply that destroys the orphaned random_string
    # resources has run, then remove it and its lock entry.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "github" {
  owner = "jay-withers"
}

# azurerm 4.x needs ARM_SUBSCRIPTION_ID; it doesn't infer it from az.
provider "azurerm" {
  features {}
}
